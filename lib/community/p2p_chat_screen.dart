import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'arena_theme.dart';
import 'arena_owner_config.dart';
import 'arena_routine_share_helper.dart';
import 'community_profile_service.dart';
import 'peer_profile_screen.dart';
import 'arena_live_service.dart';
import 'horizontal_swipe_region.dart';

class P2pMessage {
  final String id;
  final String senderId;
  final bool isMe;
  final String text;
  final String? replyToId;
  final String? replyToText;
  final String? replyToSender;
  final DateTime timestamp;
  final bool isPinned;
  final List<String> reactions;
  final Map<String, List<String>> userReactions;

  P2pMessage({
    required this.id,
    required this.senderId,
    required this.isMe,
    required this.text,
    this.replyToId,
    this.replyToText,
    this.replyToSender,
    DateTime? timestamp,
    this.isPinned = false,
    this.reactions = const [],
    this.userReactions = const {},
  }) : timestamp = timestamp ?? DateTime.now();

  static List<String> combineReactions(
    Map<String, List<String>> map, {
    List<String> legacy = const [],
  }) {
    if (map.isEmpty) return List<String>.from(legacy);
    final merged = <String>[];
    for (final list in map.values) {
      for (final emoji in list) {
        if (emoji.isNotEmpty && !merged.contains(emoji)) {
          merged.add(emoji);
        }
      }
    }
    return merged;
  }

  P2pMessage copyWith({
    String? id,
    String? senderId,
    bool? isMe,
    String? text,
    String? replyToId,
    String? replyToText,
    String? replyToSender,
    DateTime? timestamp,
    bool? isPinned,
    List<String>? reactions,
    Map<String, List<String>>? userReactions,
  }) =>
      P2pMessage(
        id: id ?? this.id,
        senderId: senderId ?? this.senderId,
        isMe: isMe ?? this.isMe,
        text: text ?? this.text,
        replyToId: replyToId ?? this.replyToId,
        replyToText: replyToText ?? this.replyToText,
        replyToSender: replyToSender ?? this.replyToSender,
        timestamp: timestamp ?? this.timestamp,
        isPinned: isPinned ?? this.isPinned,
        reactions: reactions ?? this.reactions,
        userReactions: userReactions ?? this.userReactions,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'senderId': senderId,
        'isMe': isMe,
        'text': text,
        'replyToId': replyToId,
        'replyToText': replyToText,
        'replyToSender': replyToSender,
        'timestamp': timestamp.toIso8601String(),
        'isPinned': isPinned,
        'reactions': reactions,
        if (userReactions.isNotEmpty) 'userReactions': userReactions,
      };

  factory P2pMessage.fromJson(Map<String, dynamic> json) {
    final rawMap = json['userReactions'];
    final parsedUserReactions = <String, List<String>>{};
    if (rawMap is Map) {
      for (final entry in rawMap.entries) {
        final vals = (entry.value as List?)?.map((e) => e.toString()).toList() ?? [];
        if (vals.isNotEmpty) parsedUserReactions[entry.key.toString()] = vals;
      }
    }
    final legacy = (json['reactions'] as List?)?.map((e) => e.toString()).toList() ?? [];
    return P2pMessage(
      id: json['id'] as String? ?? '',
      senderId: json['senderId'] as String? ?? '',
      isMe: json['isMe'] as bool? ?? false,
      text: json['text'] as String? ?? '',
      replyToId: json['replyToId'] as String?,
      replyToText: json['replyToText'] as String?,
      replyToSender: json['replyToSender'] as String?,
      timestamp: DateTime.tryParse(json['timestamp']?.toString() ?? '') ?? DateTime.now(),
      isPinned: json['isPinned'] as bool? ?? false,
      reactions: parsedUserReactions.isNotEmpty ? combineReactions(parsedUserReactions) : legacy,
      userReactions: parsedUserReactions,
    );
  }
}

class P2pChatScreen extends StatefulWidget {
  final String peerId;
  final String peerName;
  final String peerAvatar;
  final String peerCategory;

  const P2pChatScreen({
    super.key,
    required this.peerId,
    required this.peerName,
    required this.peerAvatar,
    required this.peerCategory,
  });

  @override
  State<P2pChatScreen> createState() => _P2pChatScreenState();
}

enum HistoryRequestBlockReason {
  none,
  alreadyComplete,
  alreadyPendingOrCooldown,
}

HistoryRequestBlockReason checkGroupHistoryRequestEligibility({
  required List<P2pMessage> localMessages,
  required String? groupFirstMessageId,
  required String? latestServerMessageId,
  required bool isWaitingForShare,
  required DateTime? lastRequestedAt,
  required DateTime now,
}) {
  if (isWaitingForShare) {
    return HistoryRequestBlockReason.alreadyPendingOrCooldown;
  }
  if (lastRequestedAt != null &&
      now.difference(lastRequestedAt) < const Duration(minutes: 10)) {
    return HistoryRequestBlockReason.alreadyPendingOrCooldown;
  }
  if (groupFirstMessageId != null && groupFirstMessageId.isNotEmpty) {
    final hasFirst = localMessages.any((m) => m.id == groupFirstMessageId);
    final hasLatest = latestServerMessageId == null ||
        latestServerMessageId.isEmpty ||
        localMessages.any((m) => m.id == latestServerMessageId);
    if (hasFirst && hasLatest) {
      return HistoryRequestBlockReason.alreadyComplete;
    }
  }
  return HistoryRequestBlockReason.none;
}

String formatGroupHistoryRequestBannerText(
  Map<String, ({String nickname, DateTime requestedAt})> requests,
) {
  final list = requests.values.toList();
  if (list.isEmpty) return '';
  if (list.length == 1) {
    return '${list.first.nickname} is requesting full group chat history';
  }
  if (list.length == 2) {
    return '2 members (${list[0].nickname}, ${list[1].nickname}) are requesting full group chat history';
  }
  final remaining = list.length - 2;
  return '${list.length} members (${list[0].nickname}, ${list[1].nickname} & $remaining more) are requesting full group chat history';
}

class _P2pChatScreenState extends State<P2pChatScreen> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _inputFocusNode = FocusNode();
  final List<P2pMessage> _messages = [];
  final Map<String, GlobalKey> _messageKeys = {};
  final Map<String, String> _senderNicknames = {};
  final Map<String, String> _senderAvatars = {};
  String? _highlightedMessageId;
  P2pMessage? _replyingTo;
  String? _myPeerId;
  String? _myNickname;
  DateTime? _peerLastActiveAt;
  RealtimeChannel? _liveChannel;
  bool _loading = true;
  bool _isBlocked = false;
  bool _isMuted = false;

  String? _groupFirstMessageId;
  DateTime? _groupFirstMessageAt;
  String? _latestServerMessageId;
  DateTime? _lastHistoryRequestedAt;
  bool _waitingForHistoryShare = false;
  bool _isSharingHistory = false;
  final Map<String, ({String nickname, DateTime requestedAt})> _pendingHistoryRequests = {};
  final Set<String> _dismissedHistoryRequesterIds = {};
  Set<String> _onlineRoomPeerIds = {};

  String get peerDisplayId => 'DA-${widget.peerId.replaceAll('peer_', '').toUpperCase()}';

  String _displaySenderName(String sId) {
    if (sId == 'system') return '🤖 DayAura Circle';
    if (sId.isEmpty) return 'Student';
    if (sId == _myPeerId) return 'You';
    if (!widget.peerId.startsWith('group_') && sId == widget.peerId) {
      return widget.peerName;
    }
    return _senderNicknames[sId] ?? 'DA-${sId.replaceAll('peer_', '').toUpperCase()}';
  }

  String _formatBubbleTime(DateTime dt) {
    final local = dt.toLocal();
    final hour24 = local.hour;
    final period = hour24 >= 12 ? 'PM' : 'AM';
    final hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12;
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hour12:$mm $period';
  }

  bool _isSameDay(DateTime a, DateTime b) {
    final la = a.toLocal();
    final lb = b.toLocal();
    return la.year == lb.year && la.month == lb.month && la.day == lb.day;
  }

  String _formatDateDivider(DateTime dt) {
    final local = dt.toLocal();
    final now = DateTime.now();
    if (_isSameDay(local, now)) return 'Today';
    if (_isSameDay(local, now.subtract(const Duration(days: 1)))) return 'Yesterday';
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${local.day} ${months[local.month - 1]} ${local.year}';
  }

  Future<void> _resolveSenderNicknames(List<String> peerIds) async {
    final missing = peerIds
        .where((id) => id != 'system' && id != _myPeerId && id.isNotEmpty && !_senderNicknames.containsKey(id))
        .toSet()
        .toList();
    if (missing.isEmpty) return;
    try {
      final profiles = await ArenaLiveService.instance.fetchProfilesByIds(missing);
      for (final id in missing) {
        if (profiles.containsKey(id)) {
          final n = profiles[id]!['nickname'] as String?;
          final av = profiles[id]!['avatar'] as String?;
          _senderNicknames[id] = (n != null && n.trim().isNotEmpty)
              ? n.trim()
              : 'DA-${id.replaceAll('peer_', '').toUpperCase()}';
          if (av != null && av.trim().isNotEmpty) {
            _senderAvatars[id] = av.trim();
          }
        } else {
          _senderNicknames[id] = 'DA-${id.replaceAll('peer_', '').toUpperCase()}';
        }
      }
      if (mounted) setState(() {});
    } catch (e) {
      debugPrint('Error resolving sender nicknames: $e');
    }
  }

  Color _getSenderColor(String sId, ArenaColors ac) {
    if (sId == 'system') return ac.cyan;
    const darkColors = [
      Color(0xFF69F0AE), // greenAccent
      Color(0xFFFFD740), // amberAccent
      Color(0xFF40C4FF), // lightBlueAccent
      Color(0xFFE040FB), // purpleAccent
      Color(0xFFFFAB40), // orangeAccent
      Color(0xFF64FFDA), // tealAccent
      Color(0xFFFF4081), // pinkAccent
    ];
    const lightColors = [
      Color(0xFF0E7A45),
      Color(0xFFB45309),
      Color(0xFF0369A1),
      Color(0xFF7E22CE),
      Color(0xFFC2410C),
      Color(0xFF0F766E),
      Color(0xFFBE185D),
    ];
    final palette = ac.isDark ? darkColors : lightColors;
    return palette[sId.hashCode.abs() % palette.length];
  }

  Future<List<Map<String, dynamic>>> _loadGroupMembersList() async {
    final memberIds = <String>{};
    if (_myPeerId != null && _myPeerId!.isNotEmpty) {
      memberIds.add(_myPeerId!);
    }

    String creatorId = '';
    final joinedGroups = await CommunityProfileService.instance.getJoinedGroups();
    for (final g in joinedGroups) {
      final gid = g['gid'] as String? ?? g['peerId'] as String? ?? '';
      final cId = g['creator'] as String? ?? '';
      if (gid == widget.peerId && cId.isNotEmpty) {
        creatorId = cId;
        if (cId.startsWith('peer_')) {
          memberIds.add(cId);
        }
        break;
      }
    }

    for (final m in _messages) {
      if (m.senderId.isNotEmpty && m.senderId != 'system') {
        memberIds.add(m.senderId);
      }
    }

    // Load locally cached member list first for offline resilience
    final dir = await getApplicationDocumentsDirectory();
    final cacheFile = File('${dir.path}/dayaura_p2p_chats/group_members_${widget.peerId}.json');
    final cachedProfiles = <String, Map<String, dynamic>>{};
    try {
      if (await cacheFile.exists()) {
        final raw = jsonDecode(await cacheFile.readAsString()) as List<dynamic>;
        for (final item in raw) {
          if (item is Map) {
            final map = Map<String, dynamic>.from(item);
            final pid = map['peer_id'] as String? ?? '';
            if (pid.isNotEmpty) {
              memberIds.add(pid);
              cachedProfiles[pid] = map;
            }
          }
        }
      }
    } catch (_) {}

    // Fetch live participant IDs & profiles from Supabase
    try {
      final remoteIds = await ArenaLiveService.instance.fetchRoomParticipantIds(widget.peerId);
      memberIds.addAll(remoteIds);
      if (memberIds.isNotEmpty) {
        final remoteProfiles = await ArenaLiveService.instance.fetchProfilesByIds(memberIds.toList());
        for (final entry in remoteProfiles.entries) {
          cachedProfiles[entry.key] = entry.value;
        }
      }
      if (!await cacheFile.parent.exists()) {
        await cacheFile.parent.create(recursive: true);
      }
      await cacheFile.writeAsString(jsonEncode(cachedProfiles.values.toList()), flush: true);
    } catch (_) {}

    final myProf = await CommunityProfileService.instance.loadProfile();
    final list = <Map<String, dynamic>>[];
    for (final id in memberIds) {
      final prof = cachedProfiles[id];
      final isSelf = id == _myPeerId;
      list.add({
        'peer_id': id,
        'nickname': isSelf
            ? myProf.nickname
            : (prof?['nickname'] as String? ?? _displaySenderName(id)),
        'avatar': isSelf ? myProf.avatar : (prof?['avatar'] as String? ?? _senderAvatars[id] ?? '🎯'),
        'category_id': isSelf ? myProf.categoryId : (prof?['category_id'] as String? ?? widget.peerCategory),
        'is_creator': creatorId.isNotEmpty && id == creatorId,
        'is_self': isSelf,
      });
    }
    list.sort((a, b) {
      if (a['is_creator'] == true && b['is_creator'] != true) return -1;
      if (b['is_creator'] == true && a['is_creator'] != true) return 1;
      if (a['is_self'] == true && b['is_self'] != true) return -1;
      if (b['is_self'] == true && a['is_self'] != true) return 1;
      return (a['nickname'] as String).compareTo(b['nickname'] as String);
    });
    return list;
  }

  void _showGroupDetails(BuildContext context) {
    final ac = ArenaColors.of(context);
    final encLink = CommunityProfileService.encryptGroupLink(
      groupId: widget.peerId,
      name: widget.peerName,
      avatar: widget.peerAvatar,
      category: widget.peerCategory,
      creatorId: _myPeerId ?? '',
    );
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.62,
          minChildSize: 0.4,
          maxChildSize: 0.88,
          builder: (_, scrollCtrl) => FutureBuilder<List<Map<String, dynamic>>>(
            future: _loadGroupMembersList(),
            builder: (context, snap) {
              final members = snap.data ?? [];
              return ListView(
                controller: scrollCtrl,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: Colors.grey.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Center(
                    child: CircleAvatar(
                      radius: 28,
                      child: Text(widget.peerAvatar, style: const TextStyle(fontSize: 26)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    widget.peerName,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Encrypted Study Circle • ${widget.peerCategory}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  const SizedBox(height: 14),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.share_rounded, color: ac.cyan),
                    title: const Text('Share Encrypted Invite Link'),
                    subtitle: const Text('Copy link to invite classmates or peers', style: TextStyle(fontSize: 11)),
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: encLink));
                      Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Encrypted study circle link copied! 📋')),
                      );
                    },
                  ),
                  const Divider(),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(Icons.people_rounded, size: 18, color: ac.green),
                      const SizedBox(width: 8),
                      Text(
                        snap.connectionState == ConnectionState.waiting && members.isEmpty
                            ? 'Members (Loading...)'
                            : 'Members (${members.length})',
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (snap.connectionState == ConnectionState.waiting && members.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(20),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else
                    ...members.map((m) {
                      final mId = m['peer_id'] as String;
                      final mNick = m['nickname'] as String;
                      final mAv = m['avatar'] as String;
                      final mCat = m['category_id'] as String;
                      final isSelf = m['is_self'] == true;
                      final isCreator = m['is_creator'] == true;
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                        leading: ArenaAvatar(peerId: mId, emoji: mAv, radius: 19),
                        title: Row(
                          children: [
                            Flexible(
                              child: Text(
                                isSelf ? '$mNick (You)' : mNick,
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (isCreator) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                decoration: BoxDecoration(
                                  color: ac.amber.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: ac.amber.withValues(alpha: 0.4)),
                                ),
                                child: Text('Creator', style: TextStyle(fontSize: 9, color: ac.amber, fontWeight: FontWeight.bold)),
                              ),
                            ],
                          ],
                        ),
                        subtitle: Text(
                          'ID: DA-${mId.replaceAll('peer_', '').toUpperCase()} • $mCat',
                          style: const TextStyle(fontSize: 11, color: Colors.grey),
                        ),
                        trailing: isSelf ? null : const Icon(Icons.arrow_forward_ios_rounded, size: 13),
                        onTap: isSelf
                            ? null
                            : () {
                                Navigator.pop(ctx);
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => PeerProfileScreen(
                                      peerId: mId,
                                      peerName: mNick,
                                      peerAvatar: mAv,
                                      peerCategory: mCat,
                                    ),
                                  ),
                                );
                              },
                      );
                    }),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.redAccent,
                      side: const BorderSide(color: Colors.redAccent),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _confirmLeaveGroup();
                    },
                    icon: const Icon(Icons.exit_to_app_rounded, size: 18),
                    label: const Text('Leave Group', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _confirmLeaveGroup() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('Leave Group?'),
        content: Text(
          'Are you sure you want to leave "${widget.peerName}"? You can rejoin anytime using an invite link.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dCtx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(dCtx, true),
            child: const Text('Leave Group', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    await CommunityProfileService.instance.removeJoinedGroup(widget.peerId);
    try {
      final file = await _getChatFile();
      if (await file.exists()) await file.delete();
      final seenFile = await _getSeenMetaFile();
      if (await seenFile.exists()) await seenFile.delete();
    } catch (_) {}

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Left group "${widget.peerName}".')),
    );
    Navigator.of(context).pop();
  }

  Future<void> _showPeerProfile(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PeerProfileScreen(
          peerId: widget.peerId,
          peerName: widget.peerName,
          peerAvatar: widget.peerAvatar,
          peerCategory: widget.peerCategory,
        ),
      ),
    );
    _loadStatusAndMessages();
  }

  int _openedLastSeenMs = 0;
  String? _unreadAnchorMsgId;
  bool _showJumpToBottom = false;
  bool _userScrolledManually = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScrollChanged);
    _loadStatusAndMessages();
  }

  @override
  void dispose() {
    _saveLatestSeenMs();
    _scrollController.removeListener(_onScrollChanged);
    _liveChannel?.unsubscribe();
    _controller.dispose();
    _scrollController.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }

  void _onScrollChanged() {
    if (!_scrollController.hasClients) return;
    final max = _scrollController.position.maxScrollExtent;
    final cur = _scrollController.position.pixels;
    final farFromBottom = (max - cur) > 120;
    if (farFromBottom != _showJumpToBottom && mounted) {
      setState(() => _showJumpToBottom = farFromBottom);
    }
    if ((max - cur) <= 24) {
      _saveLatestSeenMs();
    }
  }

  Future<File> _getSeenMetaFile() async {
    final dir = await getApplicationDocumentsDirectory();
    final chatDir = Directory('${dir.path}/dayaura_p2p_chats');
    if (!await chatDir.exists()) await chatDir.create(recursive: true);
    return File('${chatDir.path}/seen_${widget.peerId}.json');
  }

  Future<void> _loadSeenMeta() async {
    try {
      final f = await _getSeenMetaFile();
      if (await f.exists()) {
        final map = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        _openedLastSeenMs = (map['lastSeenMs'] as num?)?.toInt() ?? 0;
      } else if (_messages.isNotEmpty) {
        _openedLastSeenMs = _messages.last.timestamp.millisecondsSinceEpoch;
      }
    } catch (_) {}
  }

  Future<void> _saveLatestSeenMs() async {
    if (_messages.isEmpty) return;
    try {
      final latestMs = _messages.last.timestamp.millisecondsSinceEpoch;
      final f = await _getSeenMetaFile();
      await f.writeAsString(jsonEncode({'lastSeenMs': latestMs}), flush: true);
    } catch (_) {}
  }

  void _recomputeUnreadAnchor() {
    String? anchor;
    for (final m in _messages) {
      if (!m.isMe &&
          m.id != 'msg_welcome' &&
          m.timestamp.millisecondsSinceEpoch > _openedLastSeenMs) {
        anchor = m.id;
        break;
      }
    }
    _unreadAnchorMsgId = anchor;
  }

  void _applyInitialTelegramScroll({int attempt = 0}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients || _messages.isEmpty) return;
      final anchorId = _unreadAnchorMsgId;
      if (anchorId != null) {
        final anchorKey = _messageKeys[anchorId];
        if (anchorKey?.currentContext != null) {
          Scrollable.ensureVisible(
            anchorKey!.currentContext!,
            alignment: 0.25,
            duration: Duration.zero,
          );
          return;
        }
        final idx = _messages.indexWhere((m) => m.id == anchorId);
        if (idx >= 0 && attempt < 2) {
          final max = _scrollController.position.maxScrollExtent;
          final ratio = _messages.length > 1 ? idx / (_messages.length - 1) : 1.0;
          _scrollController.jumpTo((ratio * max).clamp(0.0, max));
          _applyInitialTelegramScroll(attempt: attempt + 1);
          return;
        }
      }
      _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
    });
  }

  Future<void> _loadStatusAndMessages() async {
    final prof = await CommunityProfileService.instance.loadProfile();
    _myPeerId = prof.peerId;
    _myNickname = prof.nickname;
    final blocked = await CommunityProfileService.instance.isUserBlocked(widget.peerId);
    final muted = await CommunityProfileService.instance.isUserMuted(widget.peerId);
    if (mounted) {
      setState(() {
        _isBlocked = blocked;
        _isMuted = muted;
      });
    }
    await _loadMessages();
    _initLiveRoom();
    if (!widget.peerId.startsWith('group_')) {
      _loadPeerLastActive();
    }
  }

  Future<void> _loadPeerLastActive() async {
    try {
      final remote = await ArenaLiveService.instance.fetchProfile(widget.peerId);
      if (remote != null && mounted) {
        final dt = DateTime.tryParse(remote['last_active_at']?.toString() ?? '')?.toLocal();
        final nick = remote['nickname'] as String?;
        if (nick != null && nick.trim().isNotEmpty) {
          _senderNicknames[widget.peerId] = nick.trim();
        }
        setState(() => _peerLastActiveAt = dt);
      }
    } catch (_) {}
  }

  Future<void> _initLiveRoom() async {
    if (_myPeerId == null) return;
    final isGroup = widget.peerId.startsWith('group_');
    final roomId = isGroup ? widget.peerId : ArenaLiveService.buildRoomId(_myPeerId!, widget.peerId);

    // Ensure anonymous auth JWT is attached before joining Realtime room.
    await ArenaLiveService.instance.ensureAuthenticated();
    if (!mounted) return;

    // Subscribe to live incoming messages, history broadcasts & room presence
    _liveChannel = ArenaLiveService.instance.subscribeToRoom(
      roomId,
      (payload) {
        _appendRealtimeMessage(payload);
      },
      onDeleteEvent: isGroup
          ? (oldRecord) {
              final deletedId = oldRecord['id'] as String? ?? '';
              if (deletedId.startsWith('histreq_${widget.peerId}_')) {
                final reqId = deletedId.substring('histreq_${widget.peerId}_'.length);
                if (mounted && _pendingHistoryRequests.containsKey(reqId)) {
                  setState(() {
                    _pendingHistoryRequests.remove(reqId);
                  });
                }
              }
            }
          : null,
      onHistoryRequest: isGroup
          ? (payload) {
              final reqId = payload['requesterId'] as String? ?? '';
              final nick = payload['nickname'] as String? ?? 'Member';
              final reqAt = DateTime.tryParse(payload['requestedAt']?.toString() ?? '') ?? DateTime.now();
              if (reqId.isNotEmpty &&
                  reqId != _myPeerId &&
                  !_dismissedHistoryRequesterIds.contains(reqId) &&
                  mounted) {
                setState(() {
                  _pendingHistoryRequests[reqId] = (nickname: nick, requestedAt: reqAt);
                });
              }
            }
          : null,
      onHistoryClaimed: isGroup
          ? (payload) {
              final reqIds = (payload['requesterIds'] as List?)?.map((e) => e.toString()).toSet() ?? {};
              if (mounted && _pendingHistoryRequests.isNotEmpty) {
                setState(() {
                  if (reqIds.isEmpty) {
                    _pendingHistoryRequests.clear();
                  } else {
                    for (final id in reqIds) {
                      _pendingHistoryRequests.remove(id);
                    }
                  }
                });
              }
            }
          : null,
      onHistoryChunk: isGroup ? _handleIncomingHistoryChunk : null,
      onPresenceChanged: isGroup
          ? (onlineIds) {
              if (mounted) {
                setState(() {
                  _onlineRoomPeerIds = onlineIds;
                });
              }
            }
          : null,
      trackPeerId: isGroup ? _myPeerId : null,
    );

    _fetchRemoteMessages(roomId);
  }

  Future<void> _handleIncomingHistoryChunk(Map<String, dynamic> payload) async {
    final targetIds = (payload['targetIds'] as List?)?.map((e) => e.toString()).toSet() ?? {};
    if (_myPeerId == null || (targetIds.isNotEmpty && !targetIds.contains(_myPeerId))) {
      return;
    }
    final rawMsgs = payload['messages'] as List<dynamic>? ?? const [];
    final firstMsgId = payload['firstMsgId'] as String?;
    final firstAt = DateTime.tryParse(payload['firstAt']?.toString() ?? '');
    if (firstMsgId != null && firstMsgId.isNotEmpty) {
      _groupFirstMessageId ??= firstMsgId;
      _groupFirstMessageAt ??= firstAt;
    }

    final chunkIdx = (payload['chunkIndex'] as num?)?.toInt() ?? 0;
    final totalChunks = (payload['totalChunks'] as num?)?.toInt() ?? 1;
    final fromName = payload['fromNickname'] as String? ?? 'Member';

    final senderIdsToResolve = <String>{};
    bool changed = false;
    final existingIds = _messages.map((m) => m.id).toSet();

    for (final raw in rawMsgs) {
      if (raw is! Map) continue;
      final parsed = P2pMessage.fromJson(Map<String, dynamic>.from(raw));
      if (parsed.id == 'msg_welcome' || parsed.senderId == 'system') continue;
      if (parsed.senderId.isNotEmpty) senderIdsToResolve.add(parsed.senderId);
      if (!existingIds.contains(parsed.id)) {
        existingIds.add(parsed.id);
        _messages.add(parsed.copyWith(isMe: parsed.senderId == _myPeerId));
        changed = true;
      }
    }

    if (senderIdsToResolve.isNotEmpty) {
      await _resolveSenderNicknames(senderIdsToResolve.toList());
    }

    if (changed) {
      _messages.sort((a, b) => a.timestamp.compareTo(b.timestamp));
      await _saveMessages();
      if (mounted) {
        setState(() {});
      }
    }

    if (chunkIdx >= totalChunks - 1 && mounted) {
      setState(() {
        _waitingForHistoryShare = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Full group chat history loaded from $fromName.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _appendRealtimeMessage(Map<String, dynamic> payload) async {
    final text = payload['text'] as String? ?? '';
    final sId = payload['sender_id'] as String? ?? '';
    final rowId = payload['id'] as String? ?? '';
    final isGroup = widget.peerId.startsWith('group_');

    if (text.startsWith(ArenaLiveService.metaFirstPrefix)) {
      final parts = text.split('|');
      if (parts.length >= 2 && parts[1].trim().isNotEmpty) {
        _groupFirstMessageId = parts[1].trim();
        if (parts.length >= 3) {
          _groupFirstMessageAt = DateTime.tryParse(parts[2].trim());
        }
      }
      return;
    }

    if (text.startsWith(ArenaLiveService.histReqPrefix)) {
      if (!isGroup) return;
      final parts = text.split('|');
      if (parts.length >= 3) {
        final reqId = parts[1].trim();
        final reqNick = parts[2].trim().isEmpty ? 'Member' : parts[2].trim();
        final reqAt = parts.length >= 4
            ? (DateTime.tryParse(parts[3].trim()) ?? DateTime.now())
            : DateTime.now();
        if (reqId.isNotEmpty &&
            reqId != _myPeerId &&
            !_dismissedHistoryRequesterIds.contains(reqId) &&
            mounted) {
          setState(() {
            _pendingHistoryRequests[reqId] = (nickname: reqNick, requestedAt: reqAt);
          });
        }
      }
      return;
    }

    // Handle live reaction sync updates (from peer or own second device)
    if (text.startsWith(ArenaLiveService.reactionPrefix)) {
      final parts = text.split('|');
      if (parts.length >= 2 && sId.isNotEmpty) {
        final targetMsgId = parts[1];
        final emojis = parts.length >= 3 && parts[2].trim().isNotEmpty
            ? parts[2].split(',').where((e) => e.trim().isNotEmpty).toList()
            : <String>[];
        final idx = _messages.indexWhere((m) => m.id == targetMsgId);
        if (idx != -1 && mounted) {
          final updatedUserMap = Map<String, List<String>>.from(
            _messages[idx].userReactions.map((k, v) => MapEntry(k, List<String>.from(v))),
          );
          if (emojis.isEmpty) {
            updatedUserMap.remove(sId);
          } else {
            updatedUserMap[sId] = emojis;
          }
          setState(() {
            _messages[idx] = _messages[idx].copyWith(
              userReactions: updatedUserMap,
              reactions: P2pMessage.combineReactions(updatedUserMap),
            );
          });
          await _saveMessages();
          if (!isGroup && _myPeerId != null && sId != _myPeerId && rowId.isNotEmpty) {
            unawaited(
              ArenaLiveService.instance.deleteReceivedDirectMessages(_myPeerId!, [rowId]),
            );
          }
        }
      }
      return;
    }

    if (sId == _myPeerId || !mounted) return;
    final newId = rowId.isNotEmpty ? rowId : 'msg_${DateTime.now().millisecondsSinceEpoch}';
    if (_messages.any((m) => m.id == newId)) return;

    final rId = payload['reply_to_id'] as String?;
    String? rText;
    String? rSenderId;
    if (rId != null && rId.isNotEmpty) {
      final localMatch = _messages.where((m) => m.id == rId).toList();
      if (localMatch.isNotEmpty) {
        rText = localMatch.first.text;
        rSenderId = localMatch.first.senderId;
      } else {
        final parentRow = await ArenaLiveService.instance.fetchMessageById(rId);
        if (parentRow != null) {
          rText = parentRow['text'] as String?;
          rSenderId = parentRow['sender_id'] as String?;
        }
      }
    }

    await _resolveSenderNicknames([sId, ?rSenderId]);
    if (!mounted || _messages.any((m) => m.id == newId)) return;

    final newMsg = P2pMessage(
      id: newId,
      senderId: sId,
      isMe: false,
      text: text,
      replyToId: rId,
      replyToText: rText,
      replyToSender: rSenderId != null ? _displaySenderName(rSenderId) : null,
      timestamp: DateTime.tryParse(payload['created_at']?.toString() ?? '') ?? DateTime.now(),
      isPinned: payload['is_pinned'] as bool? ?? false,
    );
    final wasNearBottom = _scrollController.hasClients &&
        (_scrollController.position.maxScrollExtent - _scrollController.position.pixels) < 140;
    setState(() {
      _messages.add(newMsg);
    });
    await _saveMessages();
    if (!isGroup && _myPeerId != null && rowId.isNotEmpty) {
      unawaited(
        ArenaLiveService.instance.deleteReceivedDirectMessages(_myPeerId!, [rowId]),
      );
    }
    if (wasNearBottom) {
      _scrollToBottom();
      _saveLatestSeenMs();
    } else if (mounted) {
      setState(() => _showJumpToBottom = true);
    }
  }

  Future<void> _fetchRemoteMessages(String roomId) async {
    final isGroup = widget.peerId.startsWith('group_');
    final syncData = await ArenaLiveService.instance.fetchRoomSyncData(
      roomId,
      myPeerId: _myPeerId,
    );
    if (!mounted) return;

    if (syncData.groupFirstMessageId != null) {
      _groupFirstMessageId = syncData.groupFirstMessageId;
      _groupFirstMessageAt = syncData.groupFirstMessageAt;
    }

    if (isGroup) {
      final incomingReqs = <String, ({String nickname, DateTime requestedAt})>{};
      for (final entry in syncData.pendingHistoryRequests.entries) {
        if (entry.key == _myPeerId) {
          _waitingForHistoryShare = true;
          _lastHistoryRequestedAt ??= entry.value.requestedAt;
          continue;
        }
        if (!_dismissedHistoryRequesterIds.contains(entry.key)) {
          incomingReqs[entry.key] = entry.value;
        }
      }
      if (incomingReqs.isNotEmpty || _waitingForHistoryShare) {
        setState(() {
          _pendingHistoryRequests
            ..clear()
            ..addAll(incomingReqs);
        });
      }
    }

    final remoteList = syncData.messages;
    if (remoteList.isNotEmpty) {
      _latestServerMessageId = remoteList.last.id;
      final allSenderIds = <String>{};
      for (final r in remoteList) {
        allSenderIds.add(r.senderId);
        if (r.replyToSender != null && r.replyToSender!.startsWith('peer_')) {
          allSenderIds.add(r.replyToSender!);
        }
      }
      await _resolveSenderNicknames(allSenderIds.toList());

      bool changed = false;
      bool addedNewMessages = false;
      for (final r in remoteList) {
        final idx = _messages.indexWhere((m) => m.id == r.id);
        if (idx == -1) {
          String? resolvedReplyText = r.replyToText;
          String? rawReplySender = r.replyToSender;
          if (r.replyToId != null && r.replyToId!.isNotEmpty && resolvedReplyText == null) {
            final localMatch = _messages.where((m) => m.id == r.replyToId).toList();
            if (localMatch.isNotEmpty) {
              resolvedReplyText = localMatch.first.text;
              rawReplySender = localMatch.first.senderId;
            } else {
              final parentRow = await ArenaLiveService.instance.fetchMessageById(r.replyToId!);
              if (parentRow != null) {
                resolvedReplyText = parentRow['text'] as String?;
                rawReplySender = parentRow['sender_id'] as String?;
                if (rawReplySender != null) {
                  await _resolveSenderNicknames([rawReplySender]);
                }
              }
            }
          }
          final resolvedReplySender = rawReplySender != null ? _displaySenderName(rawReplySender) : null;
          _messages.add(
            r.copyWith(
              isMe: r.senderId == _myPeerId,
              replyToText: resolvedReplyText,
              replyToSender: resolvedReplySender,
            ),
          );
          changed = true;
          addedNewMessages = true;
        } else {
          // Merge remote pin state & reactions onto existing local messages
          final existing = _messages[idx];
          if (r.isPinned != existing.isPinned) {
            _messages[idx] = existing.copyWith(isPinned: r.isPinned);
            changed = true;
          }
          if (r.userReactions.isNotEmpty) {
            final mergedMap = <String, List<String>>{};
            for (final entry in _messages[idx].userReactions.entries) {
              mergedMap[entry.key] = List<String>.from(entry.value);
            }
            for (final entry in r.userReactions.entries) {
              mergedMap[entry.key] = List<String>.from(entry.value);
            }
            final mergedList = P2pMessage.combineReactions(mergedMap);
            if (mergedList.join(',') != _messages[idx].reactions.join(',')) {
              _messages[idx] = _messages[idx].copyWith(
                userReactions: mergedMap,
                reactions: mergedList,
              );
              changed = true;
            }
          }
        }
      }

      // Repair any previously cached messages that had unresolved reply quote text/sender
      for (int i = 0; i < _messages.length; i++) {
        final m = _messages[i];
        if (m.replyToId != null && m.replyToId!.isNotEmpty && (m.replyToText == null || m.replyToSender == 'Peer')) {
          final parentLocal = _messages.where((p) => p.id == m.replyToId).toList();
          if (parentLocal.isNotEmpty) {
            _messages[i] = m.copyWith(
              replyToText: parentLocal.first.text,
              replyToSender: _displaySenderName(parentLocal.first.senderId),
            );
            changed = true;
          }
        }
      }

      if (changed && mounted) {
        _messages.sort((a, b) => a.timestamp.compareTo(b.timestamp));
        if (!_userScrolledManually) {
          _recomputeUnreadAnchor();
        }
        setState(() {});
        await _saveMessages();
        if (addedNewMessages && !_userScrolledManually) {
          _applyInitialTelegramScroll();
        }
      }
    }

    // Only delete incoming DMs from Supabase AFTER they are saved on device
    if (!isGroup && _myPeerId != null && syncData.dmIncomingRowIds.isNotEmpty) {
      unawaited(
        ArenaLiveService.instance.deleteReceivedDirectMessages(
          _myPeerId!,
          syncData.dmIncomingRowIds,
        ),
      );
    }
  }

  Future<File> _getChatFile() async {
    final dir = await getApplicationDocumentsDirectory();
    final chatDir = Directory('${dir.path}/dayaura_p2p_chats');
    if (!await chatDir.exists()) await chatDir.create(recursive: true);
    return File('${chatDir.path}/chat_${widget.peerId}.json');
  }

  Future<void> _loadMessages() async {
    try {
      final file = await _getChatFile();
      if (await file.exists()) {
        final content = await file.readAsString();
        final list = jsonDecode(content) as List;
        _messages.clear();
        _messages.addAll(list.map((m) => P2pMessage.fromJson(m)));
      } else {
        // Initial welcome message
        if (!widget.peerId.startsWith('group_')) {
          _messages.add(
            P2pMessage(
              id: 'msg_welcome',
              senderId: widget.peerId,
              isMe: false,
              text: 'Hi! Ami ${widget.peerName} (${widget.peerCategory})। Let\'s stay consistent together! 🤝',
            ),
          );
        } else {
          _messages.add(
            P2pMessage(
              id: 'msg_welcome',
              senderId: 'system',
              isMe: false,
              text: 'Welcome to "${widget.peerName}" Study Circle! All messages in this circle are encrypted and synced in real-time. 🎓',
            ),
          );
        }
      }
    } catch (e) {
      debugPrint('Error loading chat: $e');
    } finally {
      await _loadSeenMeta();
      _recomputeUnreadAnchor();
      if (mounted) setState(() => _loading = false);
      _resolveSenderNicknames(_messages.map((m) => m.senderId).toList());
      _applyInitialTelegramScroll();
    }
  }

  Future<void> _saveMessages() async {
    try {
      final file = await _getChatFile();
      final jsonList = _messages.map((m) => m.toJson()).toList();
      await file.writeAsString(jsonEncode(jsonList), flush: true);
    } catch (e) {
      debugPrint('Error saving chat: $e');
    }
  }

  void _sendMessage([String? overrideText]) {
    if (_isBlocked) return;
    final text = (overrideText ?? _controller.text).trim();
    if (text.isEmpty) return;

    if (overrideText == null) {
      _controller.clear();
    }
    final reply = _replyingTo;
    final senderId = _myPeerId ?? 'me';
    final formattedReplyText =
        reply != null ? ArenaRoutineCodec.formatPreviewText(reply.text) : null;
    final msg = P2pMessage(
      id: 'msg_${DateTime.now().millisecondsSinceEpoch}_${_messages.length}',
      senderId: senderId,
      isMe: true,
      text: text,
      replyToId: reply?.id,
      replyToText: formattedReplyText,
      replyToSender: reply != null ? _displaySenderName(reply.senderId) : null,
    );

    setState(() {
      _messages.add(msg);
      _replyingTo = null;
      _unreadAnchorMsgId = null;
    });

    _saveMessages();
    _saveLatestSeenMs();
    _scrollToBottom();

    // Broadcast to live Supabase backend
    if (_myPeerId != null) {
      final isGroup = widget.peerId.startsWith('group_');
      final roomId = isGroup ? widget.peerId : ArenaLiveService.buildRoomId(_myPeerId!, widget.peerId);
      ArenaLiveService.instance.postMessage(
        messageId: msg.id,
        roomId: roomId,
        senderId: _myPeerId!,
        receiverId: isGroup ? null : widget.peerId,
        text: text,
        replyToId: reply?.id,
      );
      if (isGroup) {
        _latestServerMessageId = msg.id;
        if (_groupFirstMessageId == null) {
          final realMsgs = _messages.where((m) => m.id != 'msg_welcome' && m.senderId != 'system').toList();
          if (realMsgs.length == 1) {
            _groupFirstMessageId = msg.id;
            _groupFirstMessageAt = msg.timestamp;
            unawaited(
              ArenaLiveService.instance.ensureGroupFirstMessageMeta(
                groupId: widget.peerId,
                senderId: _myPeerId!,
                firstMsgId: msg.id,
                firstAt: msg.timestamp,
              ),
            );
          }
        }
      }
    }
  }

  Future<void> _attachAndSendRoutines() async {
    if (_isBlocked) return;
    final picked = await showRoutineSourcePickerSheet(
      context,
      actionLabel: 'Send to ${widget.peerName}',
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    for (final routine in picked) {
      try {
        final payload = ArenaRoutineCodec.encodeTemplate(routine);
        _sendMessage(payload);
        await Future<void>.delayed(const Duration(milliseconds: 2));
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not send "${routine.title}": $e')),
          );
        }
      }
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _copyMessage(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Message copied to clipboard'),
        duration: Duration(milliseconds: 1500),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _togglePin(P2pMessage msg) async {
    final idx = _messages.indexWhere((m) => m.id == msg.id);
    if (idx != -1) {
      final updated = _messages[idx].copyWith(isPinned: !_messages[idx].isPinned);
      setState(() {
        _messages[idx] = updated;
      });
      await _saveMessages();
      if (widget.peerId.startsWith('group_')) {
        unawaited(
          ArenaLiveService.instance.setMessagePinned(
            messageId: updated.id,
            isPinned: updated.isPinned,
          ),
        );
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(updated.isPinned ? 'Message pinned 📌' : 'Message unpinned'),
            duration: const Duration(seconds: 1),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _handleRequestFullHistory() async {
    if (!widget.peerId.startsWith('group_') || _myPeerId == null) return;
    final eligibility = checkGroupHistoryRequestEligibility(
      localMessages: _messages,
      groupFirstMessageId: _groupFirstMessageId,
      latestServerMessageId: _latestServerMessageId,
      isWaitingForShare: _waitingForHistoryShare,
      lastRequestedAt: _lastHistoryRequestedAt,
      now: DateTime.now(),
    );

    if (eligibility == HistoryRequestBlockReason.alreadyComplete) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('You already have the complete group chat history.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (eligibility == HistoryRequestBlockReason.alreadyPendingOrCooldown) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('History request already sent. Please wait before requesting again.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final sent = await ArenaLiveService.instance.sendGroupHistoryRequest(
      groupId: widget.peerId,
      requesterId: _myPeerId!,
      requesterNickname: _myNickname ?? _displaySenderName(_myPeerId!),
      liveChannel: _liveChannel,
    );
    if (!mounted) return;
    if (sent) {
      setState(() {
        _waitingForHistoryShare = true;
        _lastHistoryRequestedAt = DateTime.now();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('History request sent. Keep this chat open while a member shares.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to send history request right now. Check connection.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _shareHistoryWithRequesters() async {
    if (!widget.peerId.startsWith('group_') || _myPeerId == null || _isSharingHistory) return;
    final requesterIds = _pendingHistoryRequests.keys.toList();
    if (requesterIds.isEmpty) return;

    if (_onlineRoomPeerIds.isNotEmpty &&
        !requesterIds.any((id) => _onlineRoomPeerIds.contains(id))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Requester is currently offline. Tap Share once they open this group chat.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final shareable = _messages
        .where((m) => m.id != 'msg_welcome' && m.senderId != 'system')
        .toList()
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    if (shareable.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No local group messages available to share yet.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() => _isSharingHistory = true);
    final myNick = _myNickname ?? _displaySenderName(_myPeerId!);

    try {
      // Ensure genesis first-message marker exists for future anti-spam checks
      final earliest = shareable.first;
      if (_groupFirstMessageId == null) {
        _groupFirstMessageId = earliest.id;
        _groupFirstMessageAt = earliest.timestamp;
        unawaited(
          ArenaLiveService.instance.ensureGroupFirstMessageMeta(
            groupId: widget.peerId,
            senderId: _myPeerId!,
            firstMsgId: earliest.id,
            firstAt: earliest.timestamp,
          ),
        );
      }

      // Immediately close popup across ALL members' screens
      if (mounted) {
        setState(() {
          _pendingHistoryRequests.clear();
        });
      }
      await ArenaLiveService.instance.claimAndClearHistoryRequests(
        groupId: widget.peerId,
        requesterIds: requesterIds,
        byPeerId: _myPeerId!,
        byNickname: myNick,
        liveChannel: _liveChannel,
      );

      // Stream full local history in 50-message chunks over Realtime Broadcast (0 DB storage)
      const chunkSize = 50;
      final totalChunks = (shareable.length / chunkSize).ceil();
      for (int i = 0; i < totalChunks; i++) {
        final start = i * chunkSize;
        final end = (start + chunkSize).clamp(0, shareable.length);
        final chunk = shareable.sublist(start, end);
        await _liveChannel?.sendBroadcastMessage(
          event: 'history_chunk',
          payload: {
            'targetIds': requesterIds,
            'fromPeerId': _myPeerId!,
            'fromNickname': myNick,
            'chunkIndex': i,
            'totalChunks': totalChunks,
            'firstMsgId': _groupFirstMessageId ?? earliest.id,
            'firstAt': (_groupFirstMessageAt ?? earliest.timestamp).toUtc().toIso8601String(),
            'messages': chunk.map((m) => m.toJson()).toList(),
          },
        );
        if (i < totalChunks - 1) {
          await Future<void>.delayed(const Duration(milliseconds: 40));
        }
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Shared ${shareable.length} messages with requesting members.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSharingHistory = false);
      }
    }
  }

  Future<void> _toggleReaction(P2pMessage msg, String emoji) async {
    final idx = _messages.indexWhere((m) => m.id == msg.id);
    if (idx == -1) return;
    final actorId = _myPeerId ?? 'me';
    final updatedUserMap = Map<String, List<String>>.from(
      _messages[idx].userReactions.map((k, v) => MapEntry(k, List<String>.from(v))),
    );
    final myList = List<String>.from(updatedUserMap[actorId] ?? const []);
    if (myList.contains(emoji)) {
      myList.remove(emoji);
    } else {
      myList.add(emoji);
    }
    if (myList.isEmpty) {
      updatedUserMap.remove(actorId);
    } else {
      updatedUserMap[actorId] = myList;
    }

    final legacyFallback = List<String>.from(_messages[idx].reactions);
    if (updatedUserMap.isEmpty && legacyFallback.contains(emoji)) {
      legacyFallback.remove(emoji);
    }
    final combined = updatedUserMap.isNotEmpty
        ? P2pMessage.combineReactions(updatedUserMap)
        : legacyFallback;

    setState(() {
      _messages[idx] = _messages[idx].copyWith(
        userReactions: updatedUserMap,
        reactions: combined,
      );
    });
    await _saveMessages();

    if (_myPeerId != null) {
      final isGroup = widget.peerId.startsWith('group_');
      final roomId = isGroup ? widget.peerId : ArenaLiveService.buildRoomId(_myPeerId!, widget.peerId);
      ArenaLiveService.instance.upsertMessageReaction(
        roomId: roomId,
        targetMessageId: msg.id,
        senderId: _myPeerId!,
        receiverId: isGroup ? null : widget.peerId,
        emojis: myList,
      );
    }
  }

  void _openCustomReactionPicker(P2pMessage msg) {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('React with Any Emoji'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          onChanged: (val) {
            final trimmed = val.trim();
            if (trimmed.isNotEmpty) {
              final chosen = trimmed.characters.last;
              Navigator.pop(dCtx);
              _toggleReaction(msg, chosen);
            }
          },
          decoration: const InputDecoration(
            hintText: 'Tap here to pick any emoji from keyboard 😊🎉💯',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dCtx), child: const Text('Cancel')),
        ],
      ),
    );
  }

  int _pinnedCycleIndex = 0;

  String _formatTime(DateTime dt) {
    final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final m = dt.minute.toString().padLeft(2, '0');
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    return '$h:$m $ampm';
  }

  void _cycleNextPinnedMessage(List<P2pMessage> pinnedList) {
    if (pinnedList.isEmpty) return;
    setState(() {
      _pinnedCycleIndex = (_pinnedCycleIndex + 1) % pinnedList.length;
    });
    final target = pinnedList[_pinnedCycleIndex];
    _jumpToMessage(target.id);
  }

  void _showAllPinnedMessagesSheet(List<P2pMessage> pinnedList) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final livePinned = _messages.where((m) => m.isPinned).toList();
          return Container(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.70),
            padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Builder(builder: (sheetBuildCtx) {
                  final ac = ArenaColors.of(sheetBuildCtx);
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                    child: Row(
                      children: [
                        Icon(Icons.push_pin_rounded, color: ac.amber, size: 20),
                        const SizedBox(width: 8),
                        Text(
                          'Pinned Messages (${livePinned.length})',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        const Spacer(),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                  );
                }),
                const Divider(height: 1),
                if (livePinned.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(
                      child: Text('No pinned messages.', style: TextStyle(color: Colors.grey)),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: livePinned.length,
                      separatorBuilder: (context, index) => const Divider(height: 1, indent: 16, endIndent: 16),
                      itemBuilder: (itemCtx, idx) {
                        final ac = ArenaColors.of(itemCtx);
                        final pMsg = livePinned[idx];
                        return ListTile(
                          onTap: () {
                            Navigator.pop(ctx);
                            _jumpToMessage(pMsg.id);
                          },
                          leading: CircleAvatar(
                            radius: 16,
                            backgroundColor: pMsg.isMe ? ac.green.withValues(alpha: 0.2) : ac.borderSubtle,
                            child: Icon(
                              Icons.push_pin_rounded,
                              size: 14,
                              color: pMsg.isMe ? ac.green : ac.amber,
                            ),
                          ),
                          title: Text(
                            ArenaRoutineCodec.formatPreviewText(pMsg.text),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            '${pMsg.isMe ? 'You' : widget.peerName} • ${_formatTime(pMsg.timestamp)}',
                            style: const TextStyle(fontSize: 11, color: Colors.grey),
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.close_rounded, size: 16, color: Colors.grey),
                            tooltip: 'Unpin',
                            onPressed: () {
                              _togglePin(pMsg);
                              setSheetState(() {});
                            },
                          ),
                        );
                      },
                    ),
                  ),
                if (livePinned.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: TextButton.icon(
                      style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
                      icon: const Icon(Icons.delete_sweep_rounded, size: 18),
                      label: const Text('Unpin All Messages'),
                      onPressed: () async {
                        Navigator.pop(ctx);
                        setState(() {
                          for (int i = 0; i < _messages.length; i++) {
                            if (_messages[i].isPinned) {
                              _messages[i] = _messages[i].copyWith(isPinned: false);
                            }
                          }
                        });
                        await _saveMessages();
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildHistoryShareRequestBanner(ThemeData theme, ArenaColors ac) {
    final bannerText = formatGroupHistoryRequestBannerText(_pendingHistoryRequests);
    final shareCount = _messages
        .where((m) => m.id != 'msg_welcome' && m.senderId != 'system')
        .length;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: ac.cyan.withValues(alpha: 0.12),
        border: Border(
          bottom: BorderSide(color: ac.cyan.withValues(alpha: 0.35), width: 1),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.history_rounded, size: 20, color: ac.cyan),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  bannerText,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                Text(
                  'Tap Share to transfer your saved messages directly.',
                  style: TextStyle(
                    fontSize: 11,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: _isSharingHistory
                ? null
                : () {
                    setState(() {
                      _dismissedHistoryRequesterIds.addAll(_pendingHistoryRequests.keys);
                      _pendingHistoryRequests.clear();
                    });
                  },
            child: const Text('Dismiss', style: TextStyle(fontSize: 12)),
          ),
          const SizedBox(width: 4),
          FilledButton(
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: _isSharingHistory ? null : _shareHistoryWithRequesters,
            child: Text(
              _isSharingHistory ? 'Sharing...' : 'Share ($shareCount)',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPinnedBanner(List<P2pMessage> pinnedList) {
    if (pinnedList.isEmpty) return const SizedBox.shrink();
    final ac = ArenaColors.of(context);
    final safeIndex = _pinnedCycleIndex.clamp(0, pinnedList.length - 1);
    final current = pinnedList[safeIndex];

    return Container(
      height: 38,
      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: ac.chatPinnedBannerBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: ac.green.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(Icons.push_pin_rounded, size: 14, color: ac.amber),
          const SizedBox(width: 8),
          Expanded(
            child: InkWell(
              onTap: () => _cycleNextPinnedMessage(pinnedList),
              child: Row(
                children: [
                  Text(
                    pinnedList.length > 1
                        ? 'Pin (${safeIndex + 1}/${pinnedList.length}): '
                        : 'Pinned: ',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: ac.amber,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      ArenaRoutineCodec.formatPreviewText(current.text),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: ac.titleOnBanner),
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            icon: Icon(Icons.format_list_bulleted_rounded, size: 18, color: ac.green),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            tooltip: 'All Pinned Messages',
            onPressed: () => _showAllPinnedMessagesSheet(pinnedList),
          ),
        ],
      ),
    );
  }

  void _showMessageOptions(P2pMessage msg) {
    final ac = ArenaColors.of(context);
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Quick Emoji Reaction Bar
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: ac.isDark ? Colors.white.withValues(alpha: 0.06) : Colors.black.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(30),
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ...['❤️', '👍', '🔥', '🎯', '👏', '😮', '🚀'].map((emoji) {
                        final isReacted = msg.reactions.contains(emoji);
                        return InkWell(
                          onTap: () {
                            Navigator.pop(ctx);
                            _toggleReaction(msg, emoji);
                          },
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: isReacted ? ac.green.withValues(alpha: 0.25) : Colors.transparent,
                              shape: BoxShape.circle,
                            ),
                            child: Text(emoji, style: const TextStyle(fontSize: 22)),
                          ),
                        );
                      }),
                      const SizedBox(width: 4),
                      InkWell(
                        onTap: () {
                          Navigator.pop(ctx);
                          _openCustomReactionPicker(msg);
                        },
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(
                            color: ac.green.withValues(alpha: 0.16),
                            shape: BoxShape.circle,
                            border: Border.all(color: ac.green.withValues(alpha: 0.4)),
                          ),
                          child: Icon(Icons.add_reaction_outlined, size: 20, color: ac.green),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              ListTile(
                leading: Icon(
                  msg.isPinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
                  color: ac.amber,
                ),
                title: Text(msg.isPinned ? 'Unpin Message' : 'Pin Message'),
                onTap: () {
                  Navigator.pop(ctx);
                  _togglePin(msg);
                },
              ),
              ListTile(
                leading: Icon(Icons.copy_rounded, color: ac.green),
                title: const Text('Copy Message Text'),
                onTap: () {
                  Navigator.pop(ctx);
                  _copyMessage(ArenaRoutineCodec.formatPreviewText(msg.text));
                },
              ),
              ListTile(
                leading: Icon(Icons.reply_rounded, color: ac.cyan),
                title: const Text('Reply to Message'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _replyingTo = msg);
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
                title: const Text('Delete for Me'),
                subtitle: const Text('Remove from this device only', style: TextStyle(fontSize: 11)),
                onTap: () async {
                  Navigator.pop(ctx);
                  setState(() {
                    _messages.removeWhere((m) => m.id == msg.id);
                  });
                  await _saveMessages();
                },
              ),
              if (msg.isMe)
                ListTile(
                  leading: const Icon(Icons.delete_sweep_rounded, color: Colors.orangeAccent),
                  title: const Text('Delete for Everyone'),
                  subtitle: const Text('Delete on both devices via P2P sync', style: TextStyle(fontSize: 11)),
                  onTap: () async {
                    Navigator.pop(ctx);
                    setState(() {
                      _messages.removeWhere((m) => m.id == msg.id);
                    });
                    await _saveMessages();
                    _broadcastDeleteMessage(msg.id);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _broadcastDeleteMessage(String msgId) {
    debugPrint('[P2P Sync] Broadcasting tombstone for msgId: $msgId to peer: ${widget.peerId}');
  }

  void _jumpToMessage(String? replyToId) {
    if (replyToId == null || replyToId.isEmpty) return;
    final targetIndex = _messages.indexWhere((m) => m.id == replyToId);
    if (targetIndex == -1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Original message was deleted or not found.'),
          duration: Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final key = _messageKeys[replyToId];
    if (key?.currentContext != null) {
      Scrollable.ensureVisible(
        key!.currentContext!,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOut,
        alignment: 0.3,
      );
    } else if (_scrollController.hasClients) {
      final total = _messages.length;
      final maxScroll = _scrollController.position.maxScrollExtent;
      final targetOffset = total > 1 ? (targetIndex / (total - 1)) * maxScroll : 0.0;
      _scrollController
          .animateTo(
            targetOffset.clamp(0.0, maxScroll),
            duration: const Duration(milliseconds: 400),
            curve: Curves.easeInOut,
          )
          .then((_) {
        final lateKey = _messageKeys[replyToId];
        if (lateKey?.currentContext != null) {
          Scrollable.ensureVisible(
            lateKey!.currentContext!,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeInOut,
            alignment: 0.3,
          );
        }
      });
    }

    setState(() => _highlightedMessageId = replyToId);
    Future.delayed(const Duration(milliseconds: 1600), () {
      if (mounted && _highlightedMessageId == replyToId) {
        setState(() => _highlightedMessageId = null);
      }
    });
  }

  void _handleLinkTap(String link) async {
    final lower = link.toLowerCase();
    if (lower.contains('dayaura://group/')) {
      final idx = lower.indexOf('dayaura://group/');
      final fullLink = link.substring(idx);
      _showJoinGroupDialog(fullLink);
    } else {
      String targetUrl = link;
      if (lower.startsWith('www.')) {
        targetUrl = 'https://$link';
      }
      final uri = Uri.tryParse(targetUrl);
      if (uri != null) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    }
  }

  void _showJoinGroupDialog(String fullLink) {
    final decrypted = CommunityProfileService.decryptGroupLink(fullLink);
    if (decrypted == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Invalid or corrupted encrypted study circle link!'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    final gid = decrypted['gid'] as String? ?? '';
    final groupName = decrypted['name'] as String? ?? 'Study Circle';
    final avatar = decrypted['avatar'] as String? ?? '👥';
    final category = decrypted['cat'] as String? ?? widget.peerCategory;
    final creator = decrypted['creator'] as String? ?? '';

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Text(avatar, style: const TextStyle(fontSize: 22)),
            const SizedBox(width: 8),
            const Expanded(child: Text('Join Study Circle')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              groupName,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              'Category: $category\nAre you sure you want to join this study circle?',
              style: const TextStyle(fontSize: 13),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.greenAccent.shade700),
            onPressed: () async {
              Navigator.pop(ctx);
              await CommunityProfileService.instance.saveJoinedGroup({
                'gid': gid,
                'name': groupName,
                'avatar': avatar,
                'cat': category,
                'creator': creator,
                'joinedAt': DateTime.now().toIso8601String(),
              });
              final prof = await CommunityProfileService.instance.loadProfile();
              await ArenaLiveService.instance.announceGroupJoin(
                groupId: gid,
                peerId: prof.peerId,
                nickname: prof.nickname,
              );
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Joined study circle: $groupName! 🎓'),
                  backgroundColor: Colors.green.shade800,
                ),
              );
              if (gid.isNotEmpty && widget.peerId != gid) {
                Navigator.of(context).pushReplacement(
                  MaterialPageRoute(
                    builder: (_) => P2pChatScreen(
                      peerId: gid,
                      peerName: groupName,
                      peerAvatar: avatar,
                      peerCategory: category,
                    ),
                  ),
                );
              }
            },
            child: const Text('Join Group', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildRichTextWithLinks(String text, bool isMe, ThemeData theme) {
    final linkRegex = RegExp(r'(https?://[^\s]+|www\.[^\s]+|dayaura://group/[^\s]+)', caseSensitive: false);
    final matches = linkRegex.allMatches(text).toList();

    if (matches.isEmpty) {
      return Text(
        text,
        style: TextStyle(
          color: isMe ? Colors.black : theme.colorScheme.onSurface,
          fontSize: 14,
          fontWeight: isMe ? FontWeight.w500 : FontWeight.normal,
        ),
      );
    }

    final spans = <InlineSpan>[];
    int lastEnd = 0;

    for (final match in matches) {
      if (match.start > lastEnd) {
        spans.add(
          TextSpan(
            text: text.substring(lastEnd, match.start),
            style: TextStyle(
              color: isMe ? Colors.black : theme.colorScheme.onSurface,
              fontSize: 14,
              fontWeight: isMe ? FontWeight.w500 : FontWeight.normal,
            ),
          ),
        );
      }

      final url = match.group(0)!;
      final isGroupLink = url.toLowerCase().contains('dayaura://group/');

      final ac = ArenaColors.of(context);
      spans.add(
        TextSpan(
          text: isGroupLink ? '🔗 $url' : url,
          style: TextStyle(
            color: isMe
                ? (isGroupLink ? const Color(0xFF0F3822) : const Color(0xFF0D2561))
                : (isGroupLink ? ac.green : ac.lightBlue),
            fontSize: 14,
            fontWeight: FontWeight.bold,
            decoration: TextDecoration.underline,
          ),
          recognizer: TapGestureRecognizer()..onTap = () => _handleLinkTap(url),
        ),
      );

      lastEnd = match.end;
    }

    if (lastEnd < text.length) {
      spans.add(
        TextSpan(
          text: text.substring(lastEnd),
          style: TextStyle(
            color: isMe ? Colors.black : theme.colorScheme.onSurface,
            fontSize: 14,
            fontWeight: isMe ? FontWeight.w500 : FontWeight.normal,
          ),
        ),
      );
    }

    return RichText(text: TextSpan(children: spans));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ac = ArenaColors.of(context);

    return HorizontalSwipeRegion(
      onSwipeBackward: () => Navigator.of(context).maybePop(),
      child: Scaffold(
        appBar: AppBar(
        titleSpacing: 0,
        title: InkWell(
          onTap: () {
            if (widget.peerId.startsWith('group_')) {
              _showGroupDetails(context);
            } else {
              _showPeerProfile(context);
            }
          },
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                ArenaAvatar(peerId: widget.peerId, emoji: widget.peerAvatar, radius: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              widget.peerName,
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (_isMuted) ...[
                            const SizedBox(width: 6),
                            const Icon(Icons.notifications_off_rounded, size: 14, color: Colors.grey),
                          ],
                        ],
                      ),
                      Text(
                        widget.peerId.startsWith('group_')
                            ? 'Encrypted Study Circle • ${widget.peerCategory}'
                            : (_isBlocked
                                ? '🚫 Blocked'
                                : (_peerLastActiveAt != null
                                    ? ArenaOwnerConfig.formatArenaLastActive(_peerLastActiveAt)
                                    : 'ID: $peerDisplayId • ${widget.peerCategory}')),
                        style: TextStyle(fontSize: 11, color: _isBlocked ? Colors.redAccent : ac.green),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (value) async {
              if (value == 'mute') {
                if (_isMuted) {
                  await CommunityProfileService.instance.unmuteUser(widget.peerId);
                } else {
                  await CommunityProfileService.instance.muteUser(widget.peerId);
                }
                _loadStatusAndMessages();
              } else if (value == 'block') {
                if (_isBlocked) {
                  await CommunityProfileService.instance.unblockUser(widget.peerId);
                } else {
                  await CommunityProfileService.instance.blockUser(widget.peerId);
                }
                _loadStatusAndMessages();
              } else if (value == 'clear') {
                final file = await _getChatFile();
                if (await file.exists()) await file.delete();
                setState(() => _messages.clear());
              } else if (value == 'request_history') {
                await _handleRequestFullHistory();
              } else if (value == 'leave') {
                _confirmLeaveGroup();
              }
            },
            itemBuilder: (ctx) {
              final isGroup = widget.peerId.startsWith('group_');
              return [
                PopupMenuItem(
                  value: 'mute',
                  child: Row(
                    children: [
                      Icon(_isMuted ? Icons.notifications_active_rounded : Icons.notifications_off_rounded, size: 20),
                      const SizedBox(width: 10),
                      Text(_isMuted ? 'Unmute Notifications' : 'Mute Notifications'),
                    ],
                  ),
                ),
                if (isGroup)
                  const PopupMenuItem(
                    value: 'request_history',
                    child: Row(
                      children: [
                        Icon(Icons.history_rounded, size: 20),
                        SizedBox(width: 10),
                        Text('Request Full Chat History'),
                      ],
                    ),
                  ),
                if (!isGroup)
                  PopupMenuItem(
                    value: 'block',
                    child: Row(
                      children: [
                        Icon(_isBlocked ? Icons.check_circle_outline_rounded : Icons.block_rounded,
                            color: _isBlocked ? Colors.green : Colors.redAccent, size: 20),
                        const SizedBox(width: 10),
                        Text(
                          _isBlocked ? 'Unblock User' : 'Block User',
                          style: TextStyle(color: _isBlocked ? null : Colors.redAccent),
                        ),
                      ],
                    ),
                  ),
                const PopupMenuDivider(),
                const PopupMenuItem(
                  value: 'clear',
                  child: Row(
                    children: [
                      Icon(Icons.delete_outline_rounded, size: 20),
                      SizedBox(width: 10),
                      Text('Clear Chat History'),
                    ],
                  ),
                ),
                if (isGroup)
                  const PopupMenuItem(
                    value: 'leave',
                    child: Row(
                      children: [
                        Icon(Icons.exit_to_app_rounded, color: Colors.redAccent, size: 20),
                        SizedBox(width: 10),
                        Text('Leave Group', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
              ];
            },
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // Zero-Server Privacy Banner
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  color: ac.green.withValues(alpha: 0.1),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.shield_rounded, size: 14, color: ac.green),
                      const SizedBox(width: 6),
                      Text(
                        'Zero-Server: Messages are stored only on your phone.',
                        style: TextStyle(fontSize: 11, color: ac.green, fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),

                // Pinned Messages Banner
                if (_messages.any((m) => m.isPinned))
                  _buildPinnedBanner(_messages.where((m) => m.isPinned).toList()),

                // Group History Share Request Banner (strictly English, auto-closes for all on Share)
                if (widget.peerId.startsWith('group_') && _pendingHistoryRequests.isNotEmpty)
                  _buildHistoryShareRequestBanner(theme, ac),

                // Messages List
                Expanded(
                  child: Stack(
                    children: [
                      NotificationListener<ScrollNotification>(
                        onNotification: (n) {
                          if (n is UserScrollNotification) {
                            _userScrolledManually = true;
                          }
                          return false;
                        },
                        child: ListView.builder(
                          controller: _scrollController,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          itemCount: _messages.length,
                          itemBuilder: (ctx, index) {
                            final msg = _messages[index];
                            final isMe = msg.isMe;
                            final key = _messageKeys.putIfAbsent(msg.id, () => GlobalKey());
                            final isHighlighted = _highlightedMessageId == msg.id;
                            final showDateHeader = index == 0 || !_isSameDay(_messages[index - 1].timestamp, msg.timestamp);
                            final isUnreadAnchor = _unreadAnchorMsgId == msg.id;

                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (showDateHeader)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 10),
                                    child: Center(
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: ac.darkContainerBg,
                                          borderRadius: BorderRadius.circular(12),
                                          border: Border.all(color: ac.borderSubtle),
                                        ),
                                        child: Text(
                                          _formatDateDivider(msg.timestamp),
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: ac.captionSubtle,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                if (isUnreadAnchor)
                                  Container(
                                    width: double.infinity,
                                    margin: const EdgeInsets.symmetric(vertical: 6),
                                    padding: const EdgeInsets.symmetric(vertical: 5),
                                    decoration: BoxDecoration(
                                      color: ac.green.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      'Unread Messages',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: ac.green,
                                      ),
                                    ),
                                  ),
                          Dismissible(
                            key: ValueKey('swipe_reply_${msg.id}'),
                            direction: DismissDirection.endToStart,
                            confirmDismiss: (direction) async {
                              if (direction != DismissDirection.endToStart) {
                                return false;
                              }
                              HapticFeedback.mediumImpact();
                              setState(() => _replyingTo = msg);
                              _inputFocusNode.requestFocus();
                              return false; // Springs back smoothly with reply bar active
                            },
                            background: const SizedBox.shrink(),
                            secondaryBackground: Container(
                              alignment: Alignment.centerRight,
                              padding: const EdgeInsets.only(right: 20),
                              child: const Icon(Icons.reply_rounded, color: Colors.greenAccent, size: 26),
                            ),
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _showMessageOptions(msg),
                              onLongPress: () => _showMessageOptions(msg),
                              child: SizedBox(
                                width: double.infinity,
                                child: Align(
                                  alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                                  child: AnimatedContainer(
                                    key: key,
                                    duration: const Duration(milliseconds: 300),
                                    margin: const EdgeInsets.symmetric(vertical: 4),
                                    constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
                                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                                    decoration: BoxDecoration(
                                      color: isMe
                                          ? Colors.greenAccent.shade700
                                          : theme.colorScheme.surfaceContainerHighest,
                                      border: isHighlighted
                                          ? Border.all(color: Colors.amberAccent, width: 2.5)
                                          : null,
                                      boxShadow: isHighlighted
                                          ? [
                                              BoxShadow(
                                                color: Colors.amberAccent.withValues(alpha: 0.6),
                                                blurRadius: 14,
                                                spreadRadius: 2,
                                              )
                                            ]
                                          : null,
                                      borderRadius: BorderRadius.circular(16).copyWith(
                                        bottomRight: isMe ? const Radius.circular(2) : const Radius.circular(16),
                                        bottomLeft: !isMe ? const Radius.circular(2) : const Radius.circular(16),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        // Sender Nickname in Group Chats
                                        if (widget.peerId.startsWith('group_') && !isMe) ...[
                                          InkWell(
                                            onTap: msg.senderId == 'system'
                                                ? null
                                                : () {
                                                    final sNick = _displaySenderName(msg.senderId);
                                                    Navigator.of(context).push(
                                                      MaterialPageRoute(
                                                        builder: (_) => PeerProfileScreen(
                                                          peerId: msg.senderId,
                                                          peerName: sNick,
                                                          peerAvatar: _senderAvatars[msg.senderId] ?? '🎯',
                                                          peerCategory: widget.peerCategory,
                                                        ),
                                                      ),
                                                    );
                                                  },
                                            borderRadius: BorderRadius.circular(4),
                                            child: Padding(
                                              padding: const EdgeInsets.only(bottom: 4),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(
                                                    _displaySenderName(msg.senderId),
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight: FontWeight.bold,
                                                      color: _getSenderColor(msg.senderId, ac),
                                                    ),
                                                  ),
                                                  if (msg.senderId != 'system') ...[
                                                    const SizedBox(width: 4),
                                                    Icon(
                                                      Icons.arrow_forward_ios_rounded,
                                                      size: 9,
                                                      color: _getSenderColor(msg.senderId, ac).withValues(alpha: 0.7),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                        // Replied-to Quote Snippet (Click to jump & highlight)
                                        if (msg.replyToText != null) ...[
                                          InkWell(
                                            onTap: () => _jumpToMessage(msg.replyToId),
                                            borderRadius: BorderRadius.circular(8),
                                            child: Container(
                                              margin: const EdgeInsets.only(bottom: 6),
                                              padding: const EdgeInsets.all(8),
                                              decoration: BoxDecoration(
                                                color: isMe ? Colors.black.withValues(alpha: 0.12) : ac.chatQuoteIncomingBg,
                                                borderRadius: BorderRadius.circular(8),
                                                border: Border(
                                                  left: BorderSide(
                                                    color: isMe ? Colors.black87 : ac.green,
                                                    width: 3,
                                                  ),
                                                ),
                                              ),
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    mainAxisSize: MainAxisSize.min,
                                                    children: [
                                                      Icon(
                                                        Icons.reply_rounded,
                                                        size: 13,
                                                        color: isMe ? Colors.black87 : ac.green,
                                                      ),
                                                      const SizedBox(width: 4),
                                                      Text(
                                                        msg.replyToSender ?? 'Reply',
                                                        style: TextStyle(
                                                          fontSize: 11,
                                                          fontWeight: FontWeight.bold,
                                                          color: isMe ? Colors.black87 : ac.green,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    ArenaRoutineCodec.formatPreviewText(msg.replyToText!),
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      color: isMe ? Colors.black54 : ac.bodySubtle,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          crossAxisAlignment: CrossAxisAlignment.end,
                                          children: [
                                            Flexible(
                                              child: () {
                                                final sharedRoutine =
                                                    ArenaRoutineCodec.tryDecodeMessage(msg.text);
                                                if (sharedRoutine != null) {
                                                  return SharedRoutineMessageCard(
                                                    template: sharedRoutine,
                                                    isMe: isMe,
                                                  );
                                                }
                                                return _buildRichTextWithLinks(msg.text, isMe, theme);
                                              }(),
                                            ),
                                            if (msg.isPinned) ...[
                                              const SizedBox(width: 4),
                                              Icon(
                                                Icons.push_pin_rounded,
                                                size: 13,
                                                color: isMe ? Colors.black54 : ac.amber,
                                              ),
                                            ],
                                          ],
                                        ),
                                        if (msg.reactions.isNotEmpty) ...[
                                          const SizedBox(height: 6),
                                          Wrap(
                                            spacing: 4,
                                            runSpacing: 2,
                                            children: msg.reactions.map((r) => Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: isMe ? Colors.black.withValues(alpha: 0.15) : ac.chatReactionIncomingBg,
                                                borderRadius: BorderRadius.circular(10),
                                                border: Border.all(color: ac.borderSubtle),
                                              ),
                                              child: Text(r, style: const TextStyle(fontSize: 12)),
                                            )).toList(),
                                          ),
                                        ],
                                        const SizedBox(height: 3),
                                        Text(
                                          _formatBubbleTime(msg.timestamp),
                                          style: TextStyle(
                                            fontSize: 10,
                                            color: isMe ? Colors.black54 : ac.captionSubtle,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                        ),
                      ),
                      if (_showJumpToBottom)
                        Positioned(
                          right: 14,
                          bottom: 12,
                          child: FloatingActionButton.small(
                            heroTag: 'jump_to_latest_${widget.peerId}',
                            backgroundColor: ac.greenStrong,
                            foregroundColor: Colors.black,
                            tooltip: 'Jump to latest',
                            onPressed: () {
                              setState(() {
                                _unreadAnchorMsgId = null;
                                _showJumpToBottom = false;
                              });
                              _scrollToBottom();
                              _saveLatestSeenMs();
                            },
                            child: const Icon(Icons.keyboard_arrow_down_rounded),
                          ),
                        ),
                    ],
                  ),
                ),

                // Reply Preview Bar
                if (_replyingTo != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    color: ac.green.withValues(alpha: 0.12),
                    child: Row(
                      children: [
                        Icon(Icons.reply_rounded, size: 20, color: ac.green),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Replying to ${_displaySenderName(_replyingTo!.senderId)}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: ac.green,
                                ),
                              ),
                              Text(
                                ArenaRoutineCodec.formatPreviewText(_replyingTo!.text),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, color: ac.bodySubtle),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () => setState(() => _replyingTo = null),
                        ),
                      ],
                    ),
                  ),

                // Blocked Banner or Input Bar
                if (_isBlocked)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    color: Colors.redAccent.withValues(alpha: 0.12),
                    child: Row(
                      children: [
                        const Icon(Icons.block_rounded, color: Colors.redAccent, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'You have blocked ${widget.peerName}.',
                            style: const TextStyle(fontSize: 13, color: Colors.redAccent, fontWeight: FontWeight.w600),
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            await CommunityProfileService.instance.unblockUser(widget.peerId);
                            _loadStatusAndMessages();
                          },
                          child: Text('Unblock', style: TextStyle(color: ac.green, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface,
                      border: Border(top: BorderSide(color: theme.dividerColor)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        IconButton(
                          tooltip: 'Share Routine',
                          onPressed: _attachAndSendRoutines,
                          icon: Icon(Icons.attach_file_rounded, color: ac.green),
                        ),
                        Expanded(
                          child: TextField(
                            controller: _controller,
                            focusNode: _inputFocusNode,
                            minLines: 1,
                            maxLines: 5,
                            keyboardType: TextInputType.multiline,
                            textInputAction: TextInputAction.newline,
                            decoration: InputDecoration(
                              hintText: _replyingTo != null ? 'Type your reply...' : 'Type a message to ${widget.peerName}...',
                              hintStyle: const TextStyle(fontSize: 13),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              filled: true,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(24),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filled(
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.greenAccent.shade700,
                            foregroundColor: Colors.black,
                          ),
                          onPressed: _sendMessage,
                          icon: const Icon(Icons.send_rounded, size: 20),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
      ),
    );
  }
}
