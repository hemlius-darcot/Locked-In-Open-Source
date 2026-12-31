import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../routine_template.dart';
import 'arena_live_service.dart';
import 'arena_owner_config.dart';
import 'arena_theme.dart';
import 'community_profile_service.dart';

/// Encodes, sanitizes, and decodes DayAura routine templates shared inside
/// Arena DM and Study Circle chats without using Supabase File Storage.
class ArenaRoutineCodec {
  ArenaRoutineCodec._();

  static const String messagePrefix = 'DAYAURA_ROUTINE_V1:';
  static const int maxPayloadBytes = 64 * 1024;
  static const int maxTaskNodes = 250;

  /// Strips local-only state (e.g., completion flags) and whitelists strictly
  /// routine schedule fields so no personal/account metadata is ever sent.
  static List<Map<String, dynamic>> sanitizeTasks(
    List<dynamic> rawTasks, {
    bool resetDone = true,
    int? remainingBudget,
  }) {
    final budget = remainingBudget != null ? [remainingBudget] : [maxTaskNodes];
    return _sanitizeTaskListInternal(rawTasks, resetDone, budget);
  }

  static List<Map<String, dynamic>> _sanitizeTaskListInternal(
    List<dynamic> rawTasks,
    bool resetDone,
    List<int> budget,
  ) {
    final cleaned = <Map<String, dynamic>>[];
    for (final item in rawTasks) {
      if (budget[0] <= 0) break;
      if (item is! Map) continue;
      budget[0]--;

      final title = item['title']?.toString().trim() ?? '';
      final startMinute =
          ((item['startMinute'] as num?)?.toInt() ?? 0).clamp(0, 1440);
      final rawEnd = (item['endMinute'] as num?)?.toInt() ?? 60;
      final endMinute = rawEnd.clamp(startMinute, 1440);
      final alarmEnabled = item['alarmEnabled'] == true;
      final alarmLeadSeconds =
          ((item['alarmLeadSeconds'] as num?)?.toInt() ?? 300).clamp(0, 3600);
      final rawChildren = item['children'];
      final children = rawChildren is List
          ? _sanitizeTaskListInternal(rawChildren, resetDone, budget)
          : <Map<String, dynamic>>[];

      cleaned.add(<String, dynamic>{
        'title': title.isEmpty ? 'Untitled task' : title,
        'startMinute': startMinute,
        'endMinute': endMinute,
        'done': resetDone ? false : (item['done'] == true),
        'alarmEnabled': alarmEnabled,
        'alarmLeadSeconds': alarmLeadSeconds,
        'children': children,
      });
    }
    return cleaned;
  }

  /// Creates a sanitized RoutineTemplate ready for sharing.
  static RoutineTemplate sanitizeTemplate(
    RoutineTemplate source, {
    bool resetDone = true,
  }) {
    final cleanTitle =
        source.title.trim().isEmpty ? 'Shared Routine' : source.title.trim();
    final mode = source.mode == 'Manual' ? 'Manual' : 'Auto';
    return RoutineTemplate(
      id: source.id,
      title: cleanTitle,
      createdAt: source.createdAt,
      mode: mode,
      tasks: sanitizeTasks(source.tasks, resetDone: resetDone),
    );
  }

  /// Serializes a sanitized RoutineTemplate into the compact chat wire payload.
  /// Throws [FormatException] if the template exceeds [maxPayloadBytes].
  static String encodeTemplate(RoutineTemplate source) {
    final clean = sanitizeTemplate(source);
    final payload = <String, dynamic>{
      'v': 1,
      'id': clean.id,
      'title': clean.title,
      'mode': clean.mode,
      'createdAt': clean.createdAt.toIso8601String(),
      'tasks': clean.tasks,
    };
    final encoded = '$messagePrefix${jsonEncode(payload)}';
    if (utf8.encode(encoded).length > maxPayloadBytes) {
      throw const FormatException(
        'Routine is too large to share in a chat message (64 KB limit).',
      );
    }
    return encoded;
  }

  static bool isEncodedRoutineMessage(String text) =>
      text.startsWith(messagePrefix);

  /// Parses an incoming/local message text if it is a valid shared routine.
  static RoutineTemplate? tryDecodeMessage(String text) {
    if (!text.startsWith(messagePrefix)) return null;
    if (utf8.encode(text).length > maxPayloadBytes * 2) return null;
    try {
      final rawJson = text.substring(messagePrefix.length);
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);
      if (map.containsKey('ownerToken') ||
          map.containsKey('communityProfile') ||
          map.containsKey('p2pChats') ||
          map['format'] == 'DayAuraAccountVault') {
        return null;
      }
      final rawTasks = map['tasks'];
      if (rawTasks is! List) return null;
      final cleanTasks = sanitizeTasks(rawTasks, resetDone: true);
      if (cleanTasks.isEmpty) return null;

      final title = map['title']?.toString().trim() ?? '';
      return RoutineTemplate(
        id: map['id']?.toString() ??
            DateTime.now().millisecondsSinceEpoch.toString(),
        title: title.isEmpty ? 'Shared Routine' : title,
        createdAt: DateTime.tryParse(map['createdAt']?.toString() ?? '') ??
            DateTime.now(),
        mode: map['mode']?.toString() == 'Manual' ? 'Manual' : 'Auto',
        tasks: cleanTasks,
      );
    } catch (_) {
      return null;
    }
  }

  /// Human-readable preview for Inbox chat lists, Reply quotes, and Pins.
  static String formatPreviewText(String rawText) {
    final tpl = tryDecodeMessage(rawText);
    if (tpl != null) {
      return '📋 Routine: ${tpl.title} (${tpl.totalTasksCount} tasks)';
    }
    if (rawText.startsWith(messagePrefix)) {
      return '📋 Shared Routine';
    }
    return rawText;
  }
}

class ArenaChatTarget {
  final String peerId;
  final String name;
  final String avatar;
  final String category;
  final bool isGroup;
  final int lastTimeMs;

  const ArenaChatTarget({
    required this.peerId,
    required this.name,
    required this.avatar,
    required this.category,
    required this.isGroup,
    this.lastTimeMs = 0,
  });
}

class ArenaLiveDayRoutines {
  final RoutineTemplate? today;
  final RoutineTemplate? tomorrow;

  const ArenaLiveDayRoutines({this.today, this.tomorrow});
}

class ArenaRoutineShareService {
  ArenaRoutineShareService._();

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static String _shortDate(DateTime dt) => '${_months[dt.month - 1]} ${dt.day}';

  /// Loads current Today Routine & Tomorrow Tasks snapshots from local disk.
  static Future<ArenaLiveDayRoutines> loadLiveDayRoutines() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/routine_tasks.json');
      if (!await file.exists()) {
        return const ArenaLiveDayRoutines();
      }
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return const ArenaLiveDayRoutines();
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final mode = map['activeMode']?.toString() == 'Manual' ? 'Manual' : 'Auto';
      final rawToday = mode == 'Manual'
          ? (map['manualTasks'] as List<dynamic>? ?? const [])
          : (map['autoTasks'] as List<dynamic>? ?? const []);
      final rawTomorrow = map['tomorrowTasks'] as List<dynamic>? ?? const [];

      final now = DateTime.now();
      final cleanToday = ArenaRoutineCodec.sanitizeTasks(rawToday);
      final cleanTomorrow = ArenaRoutineCodec.sanitizeTasks(rawTomorrow);

      return ArenaLiveDayRoutines(
        today: cleanToday.isEmpty
            ? null
            : RoutineTemplate(
                id: 'live_today_${now.year}_${now.month}_${now.day}',
                title: 'Today Routine (${_shortDate(now)})',
                createdAt: now,
                mode: mode,
                tasks: cleanToday,
              ),
        tomorrow: cleanTomorrow.isEmpty
            ? null
            : RoutineTemplate(
                id: 'live_tomorrow_${now.year}_${now.month}_${now.day}',
                title:
                    'Tomorrow Routine (${_shortDate(now.add(const Duration(days: 1)))})',
                createdAt: now,
                mode: mode,
                tasks: cleanTomorrow,
              ),
      );
    } catch (e) {
      debugPrint('[RoutineShare] Error loading live routines: $e');
      return const ArenaLiveDayRoutines();
    }
  }

  /// Loads all active 1-on-1 DM peers & joined Study Circle groups locally.
  static Future<List<ArenaChatTarget>> loadShareTargets() async {
    final profile = await CommunityProfileService.instance.loadProfile();
    final joinedGroups =
        await CommunityProfileService.instance.getJoinedGroups();
    final blocked = profile.blockedUsers.toSet();
    final dir = await getApplicationDocumentsDirectory();

    final profilesCache = <String, Map<String, dynamic>>{};
    try {
      final cacheFile = File('${dir.path}/profiles_cache.json');
      if (await cacheFile.exists()) {
        final decoded = jsonDecode(await cacheFile.readAsString()) as Map;
        for (final entry in decoded.entries) {
          if (entry.value is Map) {
            profilesCache[entry.key.toString()] =
                Map<String, dynamic>.from(entry.value as Map);
          }
        }
      }
    } catch (_) {}

    final chatLastTimeMs = <String, int>{};
    try {
      final chatDir = Directory('${dir.path}/dayaura_p2p_chats');
      if (await chatDir.exists()) {
        for (final entity in chatDir.listSync().whereType<File>()) {
          final fname = entity.uri.pathSegments.last;
          if (!fname.startsWith('chat_') || !fname.endsWith('.json')) continue;
          final targetId = fname.substring(5, fname.length - 5);
          try {
            final msgs = jsonDecode(await entity.readAsString()) as List;
            if (msgs.isNotEmpty) {
              final last = msgs.last as Map;
              final ts =
                  DateTime.tryParse(last['timestamp']?.toString() ?? '');
              chatLastTimeMs[targetId] = ts?.millisecondsSinceEpoch ?? 0;
            } else {
              chatLastTimeMs[targetId] = 0;
            }
          } catch (_) {
            chatLastTimeMs[targetId] = 0;
          }
        }
      }
    } catch (_) {}

    final targets = <ArenaChatTarget>[];
    final seen = <String>{};

    // 1. Joined Groups
    for (final g in joinedGroups) {
      final gid = g['gid'] as String? ?? g['peerId'] as String? ?? '';
      if (gid.isEmpty || blocked.contains(gid) || !seen.add(gid)) continue;
      targets.add(
        ArenaChatTarget(
          peerId: gid,
          name: g['name'] as String? ?? 'Study Circle',
          avatar: g['avatar'] as String? ?? '👥',
          category: g['cat'] as String? ?? profile.categoryId,
          isGroup: true,
          lastTimeMs: chatLastTimeMs[gid] ?? 0,
        ),
      );
    }

    String fallbackNameFor(String pid) =>
        'DA-${pid.replaceAll('peer_', '').toUpperCase()}';

    // 2. Friends
    for (final fid in profile.friends) {
      if (fid.isEmpty || blocked.contains(fid) || !seen.add(fid)) continue;
      final info = profilesCache[fid];
      targets.add(
        ArenaChatTarget(
          peerId: fid,
          name: info?['nickname'] as String? ?? fallbackNameFor(fid),
          avatar: info?['avatar'] as String? ?? '🎯',
          category: info?['category_id'] as String? ?? profile.categoryId,
          isGroup: false,
          lastTimeMs: chatLastTimeMs[fid] ?? 0,
        ),
      );
    }

    // 3. Any remaining DM conversations with local files
    for (final entry in chatLastTimeMs.entries) {
      final pid = entry.key;
      if (pid.startsWith('group_') ||
          pid == profile.peerId ||
          blocked.contains(pid) ||
          !seen.add(pid)) {
        continue;
      }
      final info = profilesCache[pid];
      targets.add(
        ArenaChatTarget(
          peerId: pid,
          name: info?['nickname'] as String? ?? fallbackNameFor(pid),
          avatar: info?['avatar'] as String? ?? '💬',
          category: info?['category_id'] as String? ?? profile.categoryId,
          isGroup: false,
          lastTimeMs: entry.value,
        ),
      );
    }

    targets.sort((a, b) {
      final cmp = b.lastTimeMs.compareTo(a.lastTimeMs);
      if (cmp != 0) return cmp;
      if (a.isGroup != b.isGroup) return a.isGroup ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return targets;
  }

  /// Sends each routine to each target chat (saves locally & broadcasts live).
  static Future<int> sendRoutinesToTargets({
    required List<RoutineTemplate> routines,
    required List<ArenaChatTarget> targets,
  }) async {
    if (routines.isEmpty || targets.isEmpty) return 0;
    final profile = await CommunityProfileService.instance.loadProfile();
    final dir = await getApplicationDocumentsDirectory();
    final chatDir = Directory('${dir.path}/dayaura_p2p_chats');
    if (!await chatDir.exists()) {
      await chatDir.create(recursive: true);
    }

    int sentCount = 0;
    int seq = 0;
    final baseMs = DateTime.now().millisecondsSinceEpoch;

    for (final target in targets) {
      final chatFile = File('${chatDir.path}/chat_${target.peerId}.json');
      final existingList = <Map<String, dynamic>>[];
      bool wasEmptyBefore = true;
      if (await chatFile.exists()) {
        try {
          final parsed = jsonDecode(await chatFile.readAsString()) as List;
          for (final item in parsed) {
            if (item is Map) {
              final map = Map<String, dynamic>.from(item);
              existingList.add(map);
              if (map['id'] != 'msg_welcome' && map['senderId'] != 'system') {
                wasEmptyBefore = false;
              }
            }
          }
        } catch (_) {}
      }

      final roomId = target.isGroup
          ? target.peerId
          : ArenaLiveService.buildRoomId(profile.peerId, target.peerId);

      for (final routine in routines) {
        final encoded = ArenaRoutineCodec.encodeTemplate(routine);
        final msgTime = DateTime.fromMillisecondsSinceEpoch(baseMs + seq);
        final msgId = 'msg_${baseMs + seq}';
        seq++;

        existingList.add(<String, dynamic>{
          'id': msgId,
          'senderId': profile.peerId,
          'isMe': true,
          'text': encoded,
          'replyToId': null,
          'replyToText': null,
          'replyToSender': null,
          'timestamp': msgTime.toIso8601String(),
          'isPinned': false,
          'reactions': const <String>[],
        });

        await ArenaLiveService.instance.postMessage(
          messageId: msgId,
          roomId: roomId,
          senderId: profile.peerId,
          receiverId: target.isGroup ? null : target.peerId,
          text: encoded,
        );

        if (target.isGroup && wasEmptyBefore) {
          wasEmptyBefore = false;
          unawaited(
            ArenaLiveService.instance.ensureGroupFirstMessageMeta(
              groupId: target.peerId,
              senderId: profile.peerId,
              firstMsgId: msgId,
              firstAt: msgTime,
            ),
          );
        }
        sentCount++;
      }

      await chatFile.writeAsString(jsonEncode(existingList), flush: true);
    }

    return sentCount;
  }

  /// Saves a received/shared routine into Favorite Routines using a fresh ID
  /// so the receiver's own saved routines are never overwritten.
  static Future<RoutineTemplate> saveSharedToFavorites(
    RoutineTemplate shared,
  ) async {
    final clean = ArenaRoutineCodec.sanitizeTemplate(shared);
    final fresh = RoutineTemplate(
      id: 'fav_${DateTime.now().millisecondsSinceEpoch}_${clean.title.hashCode.abs()}',
      title: clean.title,
      createdAt: DateTime.now(),
      mode: clean.mode,
      tasks: clean.tasks,
    );
    await RoutineTemplateStore().save(fresh);
    return fresh;
  }
}

String formatRoutineMinute(int minute, {bool isEnd = false}) {
  final normalized = (minute == 1440 && isEnd) ? 1440 : minute.clamp(0, 1440);
  if (normalized == 1440) return '12:00 AM';
  final h24 = normalized ~/ 60;
  final m = normalized % 60;
  final period = h24 >= 12 ? 'PM' : 'AM';
  final h12 = h24 == 0 ? 12 : (h24 > 12 ? h24 - 12 : h24);
  return '${h12.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')} $period';
}

/// Shows a read-only preview modal of all tasks and timings inside [template].
Future<void> showRoutinePreviewDialog(
  BuildContext context,
  RoutineTemplate template,
) {
  return showDialog<void>(
    context: context,
    builder: (ctx) {
      final ac = ArenaColors.of(ctx);

      Widget buildTaskRow(Map<String, dynamic> taskMap, int depth) {
        final title = taskMap['title']?.toString() ?? 'Untitled';
        final startMin = (taskMap['startMinute'] as num?)?.toInt() ?? 0;
        final endMin = (taskMap['endMinute'] as num?)?.toInt() ?? 60;
        final dur = (endMin - startMin).clamp(0, 1440);
        final h = dur ~/ 60;
        final m = dur % 60;
        final durLabel = h == 0 ? '${m}m' : (m == 0 ? '${h}h' : '${h}h ${m}m');
        final rawChildren = taskMap['children'];
        final children = rawChildren is List
            ? rawChildren
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
            : <Map<String, dynamic>>[];

        return Padding(
          padding: EdgeInsets.only(left: depth * 14.0, top: 4, bottom: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Icon(
                      depth == 0
                          ? Icons.circle_outlined
                          : Icons.subdirectory_arrow_right_rounded,
                      size: depth == 0 ? 11 : 13,
                      color: depth == 0 ? ac.green : ac.captionSubtle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: depth == 0 ? 13 : 12,
                            fontWeight:
                                depth == 0 ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                        Text(
                          '${formatRoutineMinute(startMin)} - ${formatRoutineMinute(endMin, isEnd: true)} ($durLabel)',
                          style: TextStyle(
                            fontSize: 11,
                            color: ac.captionSubtle,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              ...children.map((c) => buildTaskRow(c, depth + 1)),
            ],
          ),
        );
      }

      return AlertDialog(
        title: Row(
          children: [
            Icon(Icons.event_note_rounded, color: ac.green),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                template.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  children: [
                    Chip(
                      label: Text(
                        '${template.mode} Mode',
                        style: const TextStyle(fontSize: 11),
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                    Chip(
                      label: Text(
                        '${template.totalTasksCount} tasks',
                        style: const TextStyle(fontSize: 11),
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const Divider(),
                if (template.tasks.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('No tasks in this routine.'),
                  )
                else
                  ...template.tasks.map((t) => buildTaskRow(t, 0)),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      );
    },
  );
}

/// Interactive Routine Card displayed inside chat message bubbles.
class SharedRoutineMessageCard extends StatefulWidget {
  final RoutineTemplate template;
  final bool isMe;

  const SharedRoutineMessageCard({
    super.key,
    required this.template,
    required this.isMe,
  });

  @override
  State<SharedRoutineMessageCard> createState() =>
      _SharedRoutineMessageCardState();
}

class _SharedRoutineMessageCardState extends State<SharedRoutineMessageCard> {
  bool _saved = false;
  bool _saving = false;

  Future<void> _handleSave() async {
    if (_saving || _saved) return;
    setState(() => _saving = true);
    try {
      await ArenaRoutineShareService.saveSharedToFavorites(widget.template);
      if (!mounted) return;
      setState(() {
        _saved = true;
        _saving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Saved "${widget.template.title}" to Favorite Routines!'),
          backgroundColor: Colors.green.shade700,
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ac = ArenaColors.of(context);
    final tpl = widget.template;
    final fgPrimary = widget.isMe ? Colors.black : ac.titleOnBanner;
    final fgMuted = widget.isMe ? Colors.black87 : ac.bodySubtle;
    final cardBg = widget.isMe
        ? Colors.black.withValues(alpha: 0.10)
        : ac.darkContainerBg;

    return Container(
      width: 248,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: widget.isMe
              ? Colors.black.withValues(alpha: 0.22)
              : ac.green.withValues(alpha: 0.40),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.event_note_rounded,
                size: 15,
                color: widget.isMe ? Colors.black : ac.green,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'SHARED ROUTINE',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                    color: widget.isMe ? Colors.black87 : ac.green,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: widget.isMe
                      ? Colors.black.withValues(alpha: 0.12)
                      : ac.green.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  tpl.mode,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: fgPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            tpl.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: fgPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${tpl.totalTasksCount} tasks scheduled',
            style: TextStyle(fontSize: 11, color: fgMuted),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: fgPrimary,
                    side: BorderSide(
                      color: widget.isMe
                          ? Colors.black45
                          : ac.borderSubtle,
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => showRoutinePreviewDialog(context, tpl),
                  icon: const Icon(Icons.visibility_outlined, size: 15),
                  label: const Text('Preview', style: TextStyle(fontSize: 11)),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: _saved
                        ? Colors.teal
                        : (widget.isMe ? Colors.black : ac.greenStrong),
                    foregroundColor:
                        _saved || widget.isMe ? Colors.white : Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: _saving || _saved ? null : _handleSave,
                  icon: Icon(
                    _saved ? Icons.check_rounded : Icons.favorite_rounded,
                    size: 15,
                  ),
                  label: Text(
                    _saved ? 'Saved' : 'Save',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 3-Tab picker sheet: Favorite | Today | Tomorrow.
/// Returns the selected routines (one or more) when the user taps Share.
Future<List<RoutineTemplate>?> showRoutineSourcePickerSheet(
  BuildContext context, {
  String actionLabel = 'Share Selected',
  RoutineTemplate? todayOverride,
  RoutineTemplate? tomorrowOverride,
}) async {
  final favoritesFuture = RoutineTemplateStore().load();
  final liveDayFuture = (todayOverride != null || tomorrowOverride != null)
      ? Future.value(
          ArenaLiveDayRoutines(
            today: todayOverride,
            tomorrow: tomorrowOverride,
          ),
        )
      : ArenaRoutineShareService.loadLiveDayRoutines();

  final results = await Future.wait<Object?>([favoritesFuture, liveDayFuture]);
  if (!context.mounted) return null;

  final favorites = results[0] as List<RoutineTemplate>;
  final liveDay = results[1] as ArenaLiveDayRoutines;
  final selectedByKey = <String, RoutineTemplate>{};

  return showModalBottomSheet<List<RoutineTemplate>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetCtx) {
      final ac = ArenaColors.of(sheetCtx);
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          Widget buildSelectableCard(String keyId, RoutineTemplate tpl) {
            final isSelected = selectedByKey.containsKey(keyId);
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(
                  color: isSelected ? ac.green : ac.borderSubtle,
                  width: isSelected ? 1.6 : 1.0,
                ),
              ),
              child: CheckboxListTile(
                value: isSelected,
                activeColor: ac.greenStrong,
                checkColor: Colors.black,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(
                  tpl.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
                subtitle: Text(
                  '${tpl.mode} Mode • ${tpl.totalTasksCount} tasks',
                  style: TextStyle(fontSize: 12, color: ac.captionSubtle),
                ),
                secondary: IconButton(
                  tooltip: 'Preview tasks',
                  icon: const Icon(Icons.visibility_outlined, size: 20),
                  onPressed: () => showRoutinePreviewDialog(ctx, tpl),
                ),
                onChanged: (checked) {
                  setSheetState(() {
                    if (checked == true) {
                      selectedByKey[keyId] = tpl;
                    } else {
                      selectedByKey.remove(keyId);
                    }
                  });
                },
              ),
            );
          }

          return DefaultTabController(
            length: 3,
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.68,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                    child: Row(
                      children: [
                        Icon(Icons.playlist_add_check_rounded, color: ac.green),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Share Routine',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  TabBar(
                    labelColor: ac.green,
                    indicatorColor: ac.green,
                    tabs: const [
                      Tab(text: 'Favorite'),
                      Tab(text: 'Today'),
                      Tab(text: 'Tomorrow'),
                    ],
                  ),
                  Expanded(
                    child: TabBarView(
                      children: [
                        // 1. Favorite Tab
                        favorites.isEmpty
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Text(
                                    'No favorite routines saved yet.\nSave a routine to Favorites from Today Setup first.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: ac.captionSubtle,
                                    ),
                                  ),
                                ),
                              )
                            : ListView.builder(
                                padding: const EdgeInsets.all(14),
                                itemCount: favorites.length,
                                itemBuilder: (_, idx) => buildSelectableCard(
                                  'fav_${favorites[idx].id}',
                                  favorites[idx],
                                ),
                              ),

                        // 2. Today Tab
                        liveDay.today == null
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Text(
                                    'No tasks scheduled for Today yet.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: ac.captionSubtle,
                                    ),
                                  ),
                                ),
                              )
                            : ListView(
                                padding: const EdgeInsets.all(14),
                                children: [
                                  buildSelectableCard(
                                    'live_today',
                                    liveDay.today!,
                                  ),
                                ],
                              ),

                        // 3. Tomorrow Tab
                        liveDay.tomorrow == null
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Text(
                                    'No tasks planned for Tomorrow yet.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: ac.captionSubtle,
                                    ),
                                  ),
                                ),
                              )
                            : ListView(
                                padding: const EdgeInsets.all(14),
                                children: [
                                  buildSelectableCard(
                                    'live_tomorrow',
                                    liveDay.tomorrow!,
                                  ),
                                ],
                              ),
                      ],
                    ),
                  ),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: ac.greenStrong,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          onPressed: selectedByKey.isEmpty
                              ? null
                              : () => Navigator.pop(
                                    sheetCtx,
                                    selectedByKey.values.toList(),
                                  ),
                          icon: const Icon(Icons.send_rounded, size: 18),
                          label: Text(
                            selectedByKey.isEmpty
                                ? actionLabel
                                : '$actionLabel (${selectedByKey.length})',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

/// Multi-select sheet to send [routines] to one or more Arena DMs & Groups.
Future<int> showArenaTargetsPickerSheet(
  BuildContext context, {
  required List<RoutineTemplate> routines,
  VoidCallback? onExportJsonFallback,
}) async {
  if (routines.isEmpty) return 0;

  final profile = await CommunityProfileService.instance.loadProfile();
  if (!context.mounted) return 0;

  if (!profile.onboardingDone) {
    await showDialog<void>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('Arena Profile Required'),
        content: const Text(
          'Please open DayAura Arena once to create your profile before sharing routines with partners or groups.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    return 0;
  }

  final targets = await ArenaRoutineShareService.loadShareTargets();
  if (!context.mounted) return 0;

  final selectedIds = <String>{};
  String query = '';
  bool sending = false;

  final sentTotal = await showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetCtx) {
      final ac = ArenaColors.of(sheetCtx);
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          final filtered = targets.where((t) {
            if (query.trim().isEmpty) return true;
            return t.name.toLowerCase().contains(query.toLowerCase().trim());
          }).toList();

          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.70,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 14, 6),
                    child: Row(
                      children: [
                        Icon(Icons.send_rounded, color: ac.green),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Send to Arena Chats',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                routines.length == 1
                                    ? 'Sharing "${routines.first.title}"'
                                    : 'Sharing ${routines.length} routines',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: ac.captionSubtle,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (onExportJsonFallback != null)
                          TextButton.icon(
                            onPressed: () {
                              Navigator.pop(sheetCtx, 0);
                              onExportJsonFallback();
                            },
                            icon: const Icon(Icons.file_upload_outlined,
                                size: 16),
                            label: const Text('.json',
                                style: TextStyle(fontSize: 12)),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 6),
                    child: TextField(
                      decoration: InputDecoration(
                        hintText: 'Search chats or groups...',
                        prefixIcon: const Icon(Icons.search_rounded, size: 20),
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onChanged: (v) => setSheetState(() => query = v),
                    ),
                  ),
                  Expanded(
                    child: targets.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                'No Arena chats or study circles yet.\nConnect with partners or join a group in DayAura Arena first.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: ac.captionSubtle,
                                ),
                              ),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 4),
                            itemCount: filtered.length,
                            itemBuilder: (_, idx) {
                              final t = filtered[idx];
                              final isSel = selectedIds.contains(t.peerId);
                              return Card(
                                margin: const EdgeInsets.only(bottom: 6),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  side: BorderSide(
                                    color: isSel ? ac.green : ac.borderSubtle,
                                    width: isSel ? 1.5 : 1.0,
                                  ),
                                ),
                                child: CheckboxListTile(
                                  value: isSel,
                                  activeColor: ac.greenStrong,
                                  checkColor: Colors.black,
                                  title: Text(
                                    t.isGroup ? '🎓 ${t.name}' : t.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                    ),
                                  ),
                                  subtitle: Text(
                                    t.isGroup
                                        ? 'Study Circle • ${t.category}'
                                        : 'Direct Message • ${t.category}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: ac.captionSubtle,
                                    ),
                                  ),
                                  secondary: ArenaAvatar(
                                    peerId: t.peerId,
                                    emoji: t.avatar,
                                    radius: 18,
                                    backgroundColor: ac.avatarTrackBg,
                                  ),
                                  onChanged: sending
                                      ? null
                                      : (val) {
                                          setSheetState(() {
                                            if (val == true) {
                                              selectedIds.add(t.peerId);
                                            } else {
                                              selectedIds.remove(t.peerId);
                                            }
                                          });
                                        },
                                ),
                              );
                            },
                          ),
                  ),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: ac.greenStrong,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          onPressed: (selectedIds.isEmpty || sending)
                              ? null
                              : () async {
                                  setSheetState(() => sending = true);
                                  final pickedTargets = targets
                                      .where(
                                        (t) => selectedIds.contains(t.peerId),
                                      )
                                      .toList();
                                  try {
                                    final count = await ArenaRoutineShareService
                                        .sendRoutinesToTargets(
                                      routines: routines,
                                      targets: pickedTargets,
                                    );
                                    if (sheetCtx.mounted) {
                                      Navigator.pop(sheetCtx, count);
                                    }
                                  } catch (e) {
                                    if (sheetCtx.mounted) {
                                      setSheetState(() => sending = false);
                                      ScaffoldMessenger.of(sheetCtx)
                                          .showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            'Could not send routine: $e',
                                          ),
                                        ),
                                      );
                                    }
                                  }
                                },
                          icon: sending
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.black,
                                  ),
                                )
                              : const Icon(Icons.send_rounded, size: 18),
                          label: Text(
                            selectedIds.isEmpty
                                ? 'Select Chats or Groups'
                                : 'Send to ${selectedIds.length} Chat${selectedIds.length > 1 ? 's' : ''}',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );

  final count = sentTotal ?? 0;
  if (count > 0 && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          routines.length == 1
              ? 'Shared "${routines.first.title}"!'
              : 'Shared ${routines.length} routines!',
        ),
        backgroundColor: Colors.green.shade700,
      ),
    );
  }
  return count;
}
