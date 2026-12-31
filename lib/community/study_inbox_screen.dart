import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'arena_theme.dart';
import 'arena_owner_config.dart';
import 'arena_routine_share_helper.dart';
import 'community_profile_service.dart';
import 'horizontal_swipe_region.dart';
import 'p2p_chat_screen.dart';
import 'peer_profile_screen.dart';
import 'arena_live_service.dart';

class StudyInboxScreen extends StatefulWidget {
  final CommunityProfile? profile;
  final String userCategory;
  final List<double>? userRecentProgressList;
  final int? controlledTab; // When non-null: 0=Profile, 1=Chats, 2=Requests (embedded in Arena)
  final SwipeExclusionController? horizScrollExclusion;
  final VoidCallback? onEditProfile;
  final VoidCallback? onDeleteProfile;
  final void Function(int totalRequests, int messageRequests)? onBadgeChanged;
  final void Function(int arenaSectionIndex)? onSwitchArenaSection;
  final void Function(int subTab)? onRequestsSubTabChanged;

  const StudyInboxScreen({
    super.key,
    required this.profile,
    required this.userCategory,
    this.userRecentProgressList,
    this.controlledTab,
    this.horizScrollExclusion,
    this.onEditProfile,
    this.onDeleteProfile,
    this.onBadgeChanged,
    this.onSwitchArenaSection,
    this.onRequestsSubTabChanged,
  });

  @override
  State<StudyInboxScreen> createState() => StudyInboxScreenState();
}

class StudyInboxScreenState extends State<StudyInboxScreen> {
  int _currentTab = 1; // 0: Profile, 1: Chats, 2: Requests
  int _requestsSubTab = 0; // 0: Friend Requests, 1: Message Requests
  int _friendRequestsFilter = 0; // 0: Received, 1: Sent
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _addFriendCtrl = TextEditingController();

  List<String> _pendingFriends = [];
  List<String> _sentRequests = [];
  List<String> _acceptedFriends = [];
  final List<Map<String, String>> _activeChats = [];
  final List<Map<String, String>> _messageRequests = [];
  final Map<String, Map<String, dynamic>> _profilesCache = {};
  Set<String> _pinnedChats = {};
  Set<String> _mutedChats = {};
  Set<String> _blockedChats = {};
  Map<String, int> _deletedChatAtMs = {};

  Future<File> _getProfilesCacheFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/profiles_cache.json');
  }

  Future<void> _loadLocalProfilesCache() async {
    try {
      final file = await _getProfilesCacheFile();
      if (await file.exists()) {
        final content = await file.readAsString();
        final map = jsonDecode(content) as Map<String, dynamic>;
        for (final entry in map.entries) {
          _profilesCache[entry.key] = Map<String, dynamic>.from(entry.value as Map);
        }
      }
    } catch (e) {
      debugPrint('[StudyInbox] Error reading profiles cache: $e');
    }
  }

  Future<void> _saveLocalProfilesCache() async {
    try {
      final file = await _getProfilesCacheFile();
      await file.writeAsString(jsonEncode(_profilesCache), flush: true);
    } catch (e) {
      debugPrint('[StudyInbox] Error saving profiles cache: $e');
    }
  }

  @override
  void initState() {
    super.initState();
    _loadFriendData();
  }

  void openSearchDialog() => _openSearchDialog();

  Future<void> reloadData() => _loadFriendData();

  void setRequestsSubTab(int subTab) {
    if (mounted && _requestsSubTab != subTab) {
      setState(() => _requestsSubTab = subTab);
    }
  }

  Future<File> _getAcceptedMsgReqsFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/dayaura_accepted_msg_reqs.json');
  }

  Future<Set<String>> _loadAcceptedMsgReqs() async {
    try {
      final f = await _getAcceptedMsgReqsFile();
      if (await f.exists()) {
        final raw = jsonDecode(await f.readAsString()) as List<dynamic>;
        return raw.map((e) => e.toString()).toSet();
      }
    } catch (_) {}
    return {};
  }

  Future<File> _getPendingMsgReqsFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/dayaura_pending_msg_reqs.json');
  }

  Future<Set<String>> _loadPendingMsgReqs() async {
    try {
      final f = await _getPendingMsgReqsFile();
      if (await f.exists()) {
        final raw = jsonDecode(await f.readAsString()) as List<dynamic>;
        return raw.map((e) => e.toString()).toSet();
      }
    } catch (_) {}
    return {};
  }

  Future<void> _savePendingMsgReqs(Set<String> ids) async {
    try {
      final f = await _getPendingMsgReqsFile();
      await f.writeAsString(jsonEncode(ids.toList()), flush: true);
    } catch (_) {}
  }

  Future<void> _markMsgReqHandled(String peerId) async {
    try {
      final set = await _loadAcceptedMsgReqs();
      set.add(peerId);
      final f = await _getAcceptedMsgReqsFile();
      await f.writeAsString(jsonEncode(set.toList()), flush: true);
      final pending = await _loadPendingMsgReqs();
      if (pending.remove(peerId)) {
        await _savePendingMsgReqs(pending);
      }
    } catch (_) {}
  }

  /// Persists newly received DM rows to `chat_<senderId>.json` BEFORE deleting
  /// them from Supabase so zero incoming DMs or message requests are ever lost.
  Future<bool> _persistIncomingDirectMessagesToDisk(
    String senderPeerId,
    List<Map<String, dynamic>> incomingRows,
  ) async {
    if (incomingRows.isEmpty) return false;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final chatDir = Directory('${dir.path}/dayaura_p2p_chats');
      if (!await chatDir.exists()) await chatDir.create(recursive: true);
      final file = File('${chatDir.path}/chat_$senderPeerId.json');

      final list = <P2pMessage>[];
      if (await file.exists()) {
        final raw = await file.readAsString();
        if (raw.trim().isNotEmpty) {
          final decoded = jsonDecode(raw) as List<dynamic>;
          for (final item in decoded) {
            list.add(P2pMessage.fromJson(Map<String, dynamic>.from(item as Map)));
          }
        }
      }

      final existingIds = list.map((m) => m.id).toSet();
      bool changed = false;
      for (final row in incomingRows) {
        final id = row['id'] as String? ?? '';
        final text = row['text'] as String? ?? '';
        final sId = row['sender_id'] as String? ?? '';
        if (id.isEmpty || text.isEmpty || ArenaLiveService.isControlMessageText(text)) {
          continue;
        }
        if (existingIds.contains(id)) continue;
        existingIds.add(id);
        list.add(
          P2pMessage(
            id: id,
            senderId: sId,
            isMe: false,
            text: text,
            replyToId: row['reply_to_id'] as String?,
            timestamp: DateTime.tryParse(row['created_at']?.toString() ?? '') ?? DateTime.now(),
            isPinned: row['is_pinned'] as bool? ?? false,
          ),
        );
        changed = true;
      }

      if (changed) {
        list.sort((a, b) => a.timestamp.compareTo(b.timestamp));
        await file.writeAsString(jsonEncode(list.map((m) => m.toJson()).toList()), flush: true);
      }
      return true;
    } catch (e) {
      debugPrint('[StudyInbox] Error saving incoming DM locally: $e');
      return false;
    }
  }

  Future<File> _getPinnedChatsFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/dayaura_pinned_chats.json');
  }

  Future<File> _getDeletedChatsFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/dayaura_deleted_chats.json');
  }

  Future<void> _loadChatPreferences() async {
    try {
      final pFile = await _getPinnedChatsFile();
      if (await pFile.exists()) {
        final raw = jsonDecode(await pFile.readAsString()) as List<dynamic>;
        _pinnedChats = raw.map((e) => e.toString()).toSet();
      }
      final dFile = await _getDeletedChatsFile();
      if (await dFile.exists()) {
        final raw = jsonDecode(await dFile.readAsString()) as Map<String, dynamic>;
        _deletedChatAtMs = raw.map((k, v) => MapEntry(k, (v as num).toInt()));
      }
    } catch (_) {}
  }

  Future<void> _savePinnedChats() async {
    try {
      final pFile = await _getPinnedChatsFile();
      await pFile.writeAsString(jsonEncode(_pinnedChats.toList()), flush: true);
    } catch (_) {}
  }

  Future<void> _saveDeletedChats() async {
    try {
      final dFile = await _getDeletedChatsFile();
      await dFile.writeAsString(jsonEncode(_deletedChatAtMs), flush: true);
    } catch (_) {}
  }

  void _emitBadgeCounts() {
    widget.onBadgeChanged?.call(
      _pendingFriends.length + _messageRequests.length,
      _messageRequests.length,
    );
  }

  Future<void> _loadFriendData() async {
    // 1. Load local profiles cache & chat preferences immediately (Offline Hibernation)
    await _loadLocalProfilesCache();
    await _loadChatPreferences();

    final prof = await CommunityProfileService.instance.loadProfile();
    _mutedChats = Set<String>.from(prof.mutedUsers);
    _blockedChats = Set<String>.from(prof.blockedUsers);
    final localJoinedGroups = await CommunityProfileService.instance.getJoinedGroups();
    final acceptedMsgReqIds = await _loadAcceptedMsgReqs();
    final pendingMsgReqIds = await _loadPendingMsgReqs();

    List<String> friends = List<String>.from(prof.friends);
    List<String> pending = List<String>.from(prof.friendRequests);
    List<String> sent = List<String>.from(prof.sentFriendRequests);

    // 2. Scan local dayaura_p2p_chats folder for conversations (Zero-Server / Local-First)
    final localChatFiles = <String, Map<String, dynamic>>{};
    final repliedPeerIds = <String>{};
    try {
      final dir = await getApplicationDocumentsDirectory();
      final chatDir = Directory('${dir.path}/dayaura_p2p_chats');
      if (await chatDir.exists()) {
        final list = chatDir.listSync().whereType<File>();
        for (final f in list) {
          final fname = f.uri.pathSegments.last;
          if (fname.startsWith('chat_') && fname.endsWith('.json')) {
            final targetId = fname.substring(5, fname.length - 5);
            try {
              final content = await f.readAsString();
              final messages = jsonDecode(content) as List<dynamic>;
              if (messages.isNotEmpty) {
                if (messages.any((m) => (m as Map)['isMe'] == true)) {
                  repliedPeerIds.add(targetId);
                }
                final last = messages.last as Map<String, dynamic>;
                final tsStr = last['timestamp'] as String? ?? '';
                final tsDt = DateTime.tryParse(tsStr);
                localChatFiles[targetId] = {
                  'lastMessage': last['text'] as String? ?? 'Active conversation',
                  'timestamp': tsStr,
                  'timeMs': tsDt?.millisecondsSinceEpoch ?? 0,
                };
              }
            } catch (_) {}
          }
        }
      }
    } catch (e) {
      debugPrint('[StudyInbox] Error scanning local chats: $e');
    }

    // 3. Render initial chats from local disk immediately before network call!
    final initialOfflineMsgReqs = <Map<String, String>>[];
    for (final sId in pendingMsgReqIds) {
      if (friends.contains(sId) ||
          acceptedMsgReqIds.contains(sId) ||
          repliedPeerIds.contains(sId) ||
          prof.blockedUsers.contains(sId)) {
        continue;
      }
      final localPreview = localChatFiles[sId];
      if (localPreview == null) continue;
      final ms = (localPreview['timeMs'] as int?) ?? 0;
      if (ms <= (_deletedChatAtMs[sId] ?? 0)) continue;
      final dt = DateTime.tryParse(localPreview['timestamp']?.toString() ?? '');
      final info = _profilesCache[sId];
      initialOfflineMsgReqs.add({
        'peerId': sId,
        'nickname': info?['nickname'] as String? ?? _resolveNickname(sId),
        'avatar': info?['avatar'] as String? ?? _resolveAvatar(sId),
        'category': info?['category_id'] as String? ?? widget.userCategory,
        'message': ArenaRoutineCodec.formatPreviewText(
          localPreview['lastMessage'] as String? ?? '',
        ),
        'time': ArenaOwnerConfig.formatChatListTime(dt),
        'timeMs': ms.toString(),
      });
    }
    initialOfflineMsgReqs.sort((a, b) =>
        (int.tryParse(b['timeMs'] ?? '0') ?? 0).compareTo(int.tryParse(a['timeMs'] ?? '0') ?? 0));

    void renderChats({List<Map<String, String>>? updatedMsgRequests}) {
      final chats = <Map<String, String>>[];
      final addedIds = <String>{};

      bool isSuppressedByDelete(String id, int timeMs) {
        final delMs = _deletedChatAtMs[id];
        if (delMs == null) return false;
        return timeMs <= delMs;
      }

      // A. Joined Groups
      for (final g in localJoinedGroups) {
        final gid = g['gid'] as String? ?? g['peerId'] as String? ?? '';
        if (gid.isEmpty) continue;
        final name = g['name'] as String? ?? 'Study Circle';
        final av = g['avatar'] as String? ?? '👥';
        final cat = g['cat'] as String? ?? widget.userCategory;
        final localChat = localChatFiles[gid];
        final fallbackDt = DateTime.tryParse((g['joinedAt'] ?? g['createdAt'])?.toString() ?? '');
        final timeMs = (localChat?['timeMs'] as int?) ?? fallbackDt?.millisecondsSinceEpoch ?? 0;
        if (isSuppressedByDelete(gid, timeMs)) continue;
        final timeLabel = timeMs > 0
            ? ArenaOwnerConfig.formatChatListTime(DateTime.fromMillisecondsSinceEpoch(timeMs))
            : 'Active';
        addedIds.add(gid);
        chats.add({
          'peerId': gid,
          'nickname': name,
          'avatar': av,
          'category': cat,
          'isGroup': 'true',
          'lastMessage': localChat?['lastMessage'] as String? ?? 'Study circle active 🎓',
          'time': timeLabel,
          'lastMsgTimeMs': timeMs.toString(),
          'isPinned': _pinnedChats.contains(gid) ? 'true' : 'false',
          'isMuted': _mutedChats.contains(gid) ? 'true' : 'false',
          'isBlocked': _blockedChats.contains(gid) ? 'true' : 'false',
        });
      }

      // B. Accepted Friends
      for (final fid in friends) {
        final localChat = localChatFiles[fid];
        final timeMs = (localChat?['timeMs'] as int?) ?? 0;
        if (isSuppressedByDelete(fid, timeMs)) continue;
        addedIds.add(fid);
        final info = _profilesCache[fid];
        final nick = info?['nickname'] as String? ?? _resolveNickname(fid);
        final av = info?['avatar'] as String? ?? _resolveAvatar(fid);
        final cat = info?['category_id'] as String? ?? widget.userCategory;
        final timeLabel = timeMs > 0
            ? ArenaOwnerConfig.formatChatListTime(DateTime.fromMillisecondsSinceEpoch(timeMs))
            : 'Connected';
        chats.add({
          'peerId': fid,
          'nickname': nick,
          'avatar': av,
          'category': cat,
          'lastMessage': localChat?['lastMessage'] as String? ?? 'Focus partnership active 🤝',
          'time': timeLabel,
          'lastMsgTimeMs': timeMs.toString(),
          'isPinned': _pinnedChats.contains(fid) ? 'true' : 'false',
          'isMuted': _mutedChats.contains(fid) ? 'true' : 'false',
          'isBlocked': _blockedChats.contains(fid) ? 'true' : 'false',
        });
      }

      // C. Any peer chats stored locally or accepted message requests
      for (final entry in localChatFiles.entries) {
        final cid = entry.key;
        if (pendingMsgReqIds.contains(cid) &&
            !friends.contains(cid) &&
            !acceptedMsgReqIds.contains(cid) &&
            !repliedPeerIds.contains(cid)) {
          continue;
        }
        if (!addedIds.contains(cid) && !cid.startsWith('group_')) {
          final timeMs = (entry.value['timeMs'] as int?) ?? 0;
          if (isSuppressedByDelete(cid, timeMs)) continue;
          addedIds.add(cid);
          final info = _profilesCache[cid];
          final nick = info?['nickname'] as String? ?? _resolveNickname(cid);
          final av = info?['avatar'] as String? ?? _resolveAvatar(cid);
          final cat = info?['category_id'] as String? ?? widget.userCategory;
          final timeLabel = timeMs > 0
              ? ArenaOwnerConfig.formatChatListTime(DateTime.fromMillisecondsSinceEpoch(timeMs))
              : 'Chat';
          chats.add({
            'peerId': cid,
            'nickname': nick,
            'avatar': av,
            'category': cat,
            'lastMessage': entry.value['lastMessage'] as String? ?? 'Focus conversation',
            'time': timeLabel,
            'lastMsgTimeMs': timeMs.toString(),
            'isPinned': _pinnedChats.contains(cid) ? 'true' : 'false',
            'isMuted': _mutedChats.contains(cid) ? 'true' : 'false',
            'isBlocked': _blockedChats.contains(cid) ? 'true' : 'false',
          });
        }
      }

      // Sort pinned chats first, then newest-first by latest message timestamp!
      chats.sort((a, b) {
        final aPin = a['isPinned'] == 'true' ? 1 : 0;
        final bPin = b['isPinned'] == 'true' ? 1 : 0;
        if (bPin != aPin) return bPin.compareTo(aPin);
        final ta = int.tryParse(a['lastMsgTimeMs'] ?? '0') ?? 0;
        final tb = int.tryParse(b['lastMsgTimeMs'] ?? '0') ?? 0;
        return tb.compareTo(ta);
      });

      if (mounted) {
        setState(() {
          _acceptedFriends = friends;
          _pendingFriends = pending;
          _sentRequests = sent;
          _activeChats.clear();
          _activeChats.addAll(chats);
          if (updatedMsgRequests != null) {
            _messageRequests.clear();
            _messageRequests.addAll(updatedMsgRequests);
          }
        });
        _emitBadgeCounts();
      }
    }

    // Render immediately from local disk (zero waiting)
    renderChats(updatedMsgRequests: initialOfflineMsgReqs);

    // 4. Remote Sync (silent if offline)
    try {
      final snapshot = await ArenaLiveService.instance.fetchFriendRelationshipSnapshot(prof.peerId);
      if (snapshot != null) {
        for (final f in snapshot.friends) {
          if (!friends.contains(f)) friends.add(f);
        }
        // Authoritative reconciliation: replace sent & received with server state,
        // and ensure accepted friends never remain in sent/pending lists.
        pending = snapshot.received.where((id) => !friends.contains(id)).toList();
        sent = snapshot.sent.where((id) => !friends.contains(id)).toList();

        await CommunityProfileService.instance.saveProfile(
          prof.copyWith(
            friends: friends,
            friendRequests: pending,
            sentFriendRequests: sent,
          ),
        );
      } else {
        // Offline safety: at least strip local accepted friends from sent/pending
        pending.removeWhere((id) => friends.contains(id));
        sent.removeWhere((id) => friends.contains(id));
      }

      // 4b. Fetch incoming DMs from Supabase, persist locally, and clear from Supabase
      final incomingDms = await ArenaLiveService.instance.fetchIncomingDirectMessages(prof.peerId);
      final rowsBySender = <String, List<Map<String, dynamic>>>{};
      final latestBySender = <String, Map<String, dynamic>>{};
      for (final row in incomingDms) {
        final sId = row['sender_id'] as String? ?? '';
        if (sId.isEmpty || sId == prof.peerId || sId == 'system') continue;
        rowsBySender.putIfAbsent(sId, () => []).add(row);
        if (!latestBySender.containsKey(sId)) {
          latestBySender[sId] = row; // already ordered descending by created_at
        }
      }

      final deliveredDmIdsToClear = <String>[];
      final msgReqSenders = <String>{...pendingMsgReqIds};
      msgReqSenders.removeWhere(
        (id) => friends.contains(id) || acceptedMsgReqIds.contains(id) || repliedPeerIds.contains(id),
      );
      bool pendingFileDirty = msgReqSenders.length != pendingMsgReqIds.length;

      for (final entry in latestBySender.entries) {
        final sId = entry.key;
        if (prof.blockedUsers.contains(sId)) continue;
        final row = entry.value;
        final createdAt = DateTime.tryParse(row['created_at']?.toString() ?? '');
        final ms = createdAt?.millisecondsSinceEpoch ?? 0;
        final existingMs = (localChatFiles[sId]?['timeMs'] as int?) ?? 0;
        final delMs = _deletedChatAtMs[sId] ?? 0;
        final wasKnownChat = localChatFiles.containsKey(sId) && !pendingMsgReqIds.contains(sId);

        final savedOk = await _persistIncomingDirectMessagesToDisk(
          sId,
          rowsBySender[sId] ?? const [],
        );
        if (savedOk) {
          for (final r in rowsBySender[sId] ?? const []) {
            final rid = r['id'] as String?;
            if (rid != null && rid.isNotEmpty) deliveredDmIdsToClear.add(rid);
          }
        }

        if (friends.contains(sId) ||
            acceptedMsgReqIds.contains(sId) ||
            repliedPeerIds.contains(sId) ||
            wasKnownChat) {
          if (ms > existingMs && ms > delMs) {
            localChatFiles[sId] = {
              'lastMessage': row['text'] as String? ?? 'New message',
              'timestamp': createdAt?.toIso8601String() ?? '',
              'timeMs': ms,
            };
          }
          if (msgReqSenders.remove(sId)) pendingFileDirty = true;
        } else if (ms > delMs) {
          localChatFiles[sId] = {
            'lastMessage': row['text'] as String? ?? 'New message',
            'timestamp': createdAt?.toIso8601String() ?? '',
            'timeMs': ms,
          };
          if (msgReqSenders.add(sId)) pendingFileDirty = true;
        }
      }

      if (pendingFileDirty) {
        pendingMsgReqIds
          ..clear()
          ..addAll(msgReqSenders);
        await _savePendingMsgReqs(pendingMsgReqIds);
      }
      if (deliveredDmIdsToClear.isNotEmpty) {
        unawaited(
          ArenaLiveService.instance.deleteReceivedDirectMessages(
            prof.peerId,
            deliveredDmIdsToClear,
          ),
        );
      }

      // 4c. Fetch latest message in each active group & friend room so Chats sort newest-first globally
      final roomTargets = <String, String>{}; // targetId -> roomId
      for (final g in localJoinedGroups) {
        final gid = g['gid'] as String? ?? g['peerId'] as String? ?? '';
        if (gid.isNotEmpty) roomTargets[gid] = gid;
      }
      for (final fid in friends) {
        roomTargets[fid] = ArenaLiveService.buildRoomId(prof.peerId, fid);
      }
      await Future.wait(roomTargets.entries.map((e) async {
        final latest = await ArenaLiveService.instance.fetchLatestRoomMessage(e.value);
        if (latest != null) {
          final dt = DateTime.tryParse(latest['created_at']?.toString() ?? '');
          final ms = dt?.millisecondsSinceEpoch ?? 0;
          final curMs = (localChatFiles[e.key]?['timeMs'] as int?) ?? 0;
          final delMs = _deletedChatAtMs[e.key] ?? 0;
          if (ms > curMs && ms > delMs) {
            localChatFiles[e.key] = {
              'lastMessage': latest['text'] as String? ?? 'Active conversation',
              'timestamp': dt?.toIso8601String() ?? '',
              'timeMs': ms,
            };
          }
        }
      }));

      final allPeerIds = {...friends, ...pending, ...sent, ...localChatFiles.keys, ...msgReqSenders}
          .where((id) => !id.startsWith('group_'))
          .toList();
      Map<String, Map<String, dynamic>> activeRemoteProfiles = {};
      if (allPeerIds.isNotEmpty) {
        activeRemoteProfiles = await ArenaLiveService.instance.fetchProfilesByIds(allPeerIds);
        _profilesCache.addAll(activeRemoteProfiles);
        await _saveLocalProfilesCache();
      }

      // Build populated Message Requests list ONLY for active profiles (ignore deleted ghost accounts)
      final rebuiltMsgReqs = <Map<String, String>>[];
      for (final sId in msgReqSenders) {
        if (!activeRemoteProfiles.containsKey(sId)) continue;
        final row = latestBySender[sId];
        final localPreview = localChatFiles[sId];
        final msgText = (row?['text'] as String?) ?? (localPreview?['lastMessage'] as String?) ?? '';
        final dt = row != null
            ? DateTime.tryParse(row['created_at']?.toString() ?? '')
            : DateTime.tryParse(localPreview?['timestamp']?.toString() ?? '');
        final ms = dt?.millisecondsSinceEpoch ?? (localPreview?['timeMs'] as int? ?? 0);
        if (ms <= (_deletedChatAtMs[sId] ?? 0)) continue;
        final info = activeRemoteProfiles[sId]!;
        rebuiltMsgReqs.add({
          'peerId': sId,
          'nickname': info['nickname'] as String? ?? _resolveNickname(sId),
          'avatar': info['avatar'] as String? ?? _resolveAvatar(sId),
          'category': info['category_id'] as String? ?? widget.userCategory,
          'message': msgText,
          'time': ArenaOwnerConfig.formatChatListTime(dt),
          'timeMs': ms.toString(),
        });
      }
      rebuiltMsgReqs.sort((a, b) => (int.tryParse(b['timeMs'] ?? '0') ?? 0).compareTo(int.tryParse(a['timeMs'] ?? '0') ?? 0));

      // Re-render with newly synced chats + Message Requests
      renderChats(updatedMsgRequests: rebuiltMsgReqs);
    } catch (e) {
      debugPrint('Error syncing live friend data (operating 100% offline): $e');
    }
  }

  void _sendFriendRequest(String peerId) async {
    final prof = await CommunityProfileService.instance.loadProfile();
    await CommunityProfileService.instance.sendFriendRequest(peerId);
    await ArenaLiveService.instance.sendFriendRequest(senderId: prof.peerId, receiverId: peerId);
    setState(() {
      if (!_sentRequests.contains(peerId)) {
        _sentRequests.add(peerId);
      }
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Friend request sent to ${_resolveNickname(peerId)}! 🤝'),
          backgroundColor: Colors.green.shade800,
        ),
      );
    }
  }

  void _cancelSentRequest(String peerId) async {
    final prof = await CommunityProfileService.instance.loadProfile();
    await CommunityProfileService.instance.cancelSentFriendRequest(peerId);
    await ArenaLiveService.instance.cancelFriendRequest(senderId: prof.peerId, receiverId: peerId);
    setState(() {
      _sentRequests.remove(peerId);
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Cancelled request to ${_resolveNickname(peerId)}')),
      );
    }
  }

  String _resolveNickname(String peerId) {
    if (_profilesCache.containsKey(peerId)) {
      return _profilesCache[peerId]!['nickname'] as String? ?? 'Student';
    }
    return 'Peer_${peerId.replaceAll('peer_', '').toUpperCase()}';
  }

  String _resolveAvatar(String peerId) {
    if (_profilesCache.containsKey(peerId)) {
      return _profilesCache[peerId]!['avatar'] as String? ?? '🎯';
    }
    return '🎯';
  }

  void _acceptFriend(String peerId) async {
    final prof = await CommunityProfileService.instance.loadProfile();
    await CommunityProfileService.instance.addFriend(peerId);
    await ArenaLiveService.instance.acceptFriendRequest(myId: prof.peerId, senderId: peerId);
    final nick = _resolveNickname(peerId);
    await _loadFriendData();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Focus partner accepted: $nick! 🤝'),
          backgroundColor: Colors.green.shade800,
          action: SnackBarAction(
            label: 'Open Chats',
            textColor: Colors.white,
            onPressed: () {
              if (widget.onSwitchArenaSection != null) {
                widget.onSwitchArenaSection!(2);
              } else {
                setState(() {
                  _currentTab = 1;
                });
              }
            },
          ),
        ),
      );
    }
  }

  Future<void> _acceptMessageRequest(int idx) async {
    final req = _messageRequests[idx];
    final pId = req['peerId']!;
    final pName = req['nickname']!;
    final pAv = req['avatar']!;
    final pCat = req['category']!;
    final lastMsg = req['message']!;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await _markMsgReqHandled(pId);
    if (!mounted) return;
    setState(() {
      _messageRequests.removeAt(idx);
      _activeChats.removeWhere((c) => c['peerId'] == pId);
      _activeChats.insert(0, {
        'peerId': pId,
        'nickname': pName,
        'avatar': pAv,
        'category': pCat,
        'lastMessage': lastMsg,
        'time': req['time'] ?? 'Just now',
        'lastMsgTimeMs': nowMs.toString(),
      });
    });
    _emitBadgeCounts();
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => P2pChatScreen(
          peerId: pId,
          peerName: pName,
          peerAvatar: pAv,
          peerCategory: pCat,
        ),
      ),
    );
    _loadFriendData();
  }

  Future<void> _showPeerProfile(String peerId, String nickname, String avatar, String category) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PeerProfileScreen(
          peerId: peerId,
          peerName: nickname,
          peerAvatar: avatar,
          peerCategory: category,
        ),
      ),
    );
    await _loadFriendData();
  }

  Future<List<Map<String, dynamic>>> _loadModalGroupMembers(String groupId, String category) async {
    final prof = await CommunityProfileService.instance.loadProfile();
    final memberIds = <String>{prof.peerId};
    String creatorId = '';
    final groups = await CommunityProfileService.instance.getJoinedGroups();
    for (final g in groups) {
      if ((g['gid'] ?? g['peerId']) == groupId) {
        final c = g['creator'] as String? ?? '';
        creatorId = c;
        if (c.startsWith('peer_')) memberIds.add(c);
        break;
      }
    }
    try {
      final remoteIds = await ArenaLiveService.instance.fetchRoomParticipantIds(groupId);
      memberIds.addAll(remoteIds);
      if (memberIds.isNotEmpty) {
        final remoteProfiles = await ArenaLiveService.instance.fetchProfilesByIds(memberIds.toList());
        _profilesCache.addAll(remoteProfiles);
      }
    } catch (_) {}

    final list = <Map<String, dynamic>>[];
    for (final id in memberIds) {
      final isSelf = id == prof.peerId;
      final cached = _profilesCache[id];
      list.add({
        'peer_id': id,
        'nickname': isSelf ? prof.nickname : (cached?['nickname'] as String? ?? _resolveNickname(id)),
        'avatar': isSelf ? prof.avatar : (cached?['avatar'] as String? ?? _resolveAvatar(id)),
        'category_id': isSelf ? prof.categoryId : (cached?['category_id'] as String? ?? category),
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

  void _showGroupDetailsModal(String groupId, String name, String avatar, String category) {
    final ac = ArenaColors.of(context);
    final encLink = CommunityProfileService.encryptGroupLink(
      groupId: groupId,
      name: name,
      avatar: avatar,
      category: category,
      creatorId: widget.profile?.peerId ?? '',
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.68,
          minChildSize: 0.45,
          maxChildSize: 0.9,
          builder: (_, scrollCtrl) => FutureBuilder<List<Map<String, dynamic>>>(
            future: _loadModalGroupMembers(groupId, category),
            builder: (context, snap) {
              final members = snap.data ?? [];
              return ListView(
                controller: scrollCtrl,
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(color: Colors.grey.shade600, borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: CircleAvatar(
                      radius: 34,
                      backgroundColor: ac.cyan.withValues(alpha: 0.2),
                      child: Text(avatar, style: const TextStyle(fontSize: 34)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(name, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: ac.cyan.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: ac.cyan.withValues(alpha: 0.4)),
                      ),
                      child: Text('Study Circle • $category', style: TextStyle(fontSize: 12, color: ac.cyan, fontWeight: FontWeight.bold)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'End-to-End Encrypted Group Chat.\nMessages and study discussions are shared privately among circle members.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  const SizedBox(height: 16),
                  ListTile(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: ac.borderSubtle)),
                    leading: Icon(Icons.share_rounded, color: ac.cyan),
                    title: const Text('Share Encrypted Invite Link', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                    subtitle: const Text('Copy link to invite classmates or study partners', style: TextStyle(fontSize: 11)),
                    trailing: const Icon(Icons.copy_rounded, size: 18),
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: encLink));
                      Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Study circle invite link copied! 📋')),
                      );
                    },
                  ),
                  const SizedBox(height: 14),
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
                    const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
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
                        leading: ArenaAvatar(peerId: mId, emoji: mAv, radius: 18),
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
                                ),
                                child: Text('Creator', style: TextStyle(fontSize: 9, color: ac.amber, fontWeight: FontWeight.bold)),
                              ),
                            ],
                          ],
                        ),
                        subtitle: Text('ID: DA-${mId.replaceAll('peer_', '').toUpperCase()} • $mCat', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                        trailing: isSelf ? null : const Icon(Icons.arrow_forward_ios_rounded, size: 13),
                        onTap: isSelf
                            ? null
                            : () {
                                Navigator.pop(ctx);
                                _showPeerProfile(mId, mNick, mAv, mCat);
                              },
                      );
                    }),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.redAccent,
                            side: const BorderSide(color: Colors.redAccent),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _confirmLeaveGroup(groupId, name);
                          },
                          icon: const Icon(Icons.exit_to_app_rounded, size: 18),
                          label: const Text('Leave Circle'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: ac.cyanFilled,
                            foregroundColor: ac.cyanFilledForeground,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          onPressed: () async {
                            Navigator.pop(ctx);
                            await Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => P2pChatScreen(
                                  peerId: groupId,
                                  peerName: name,
                                  peerAvatar: avatar,
                                  peerCategory: category,
                                ),
                              ),
                            );
                            _loadFriendData();
                          },
                          icon: const Icon(Icons.chat_bubble_rounded, size: 18),
                          label: const Text('Open Chat', style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  void _confirmLeaveGroup(String groupId, String name) {
    showDialog(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('Leave Study Circle?'),
        content: Text('Are you sure you want to leave "$name"? You can rejoin later using the invite link.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dCtx), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () async {
              Navigator.pop(dCtx);
              await CommunityProfileService.instance.removeJoinedGroup(groupId);
              setState(() {
                _activeChats.removeWhere((c) => c['peerId'] == groupId);
              });
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Left "$name" Study Circle.')),
                );
              }
            },
            child: const Text('Leave', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _openSearchDialog() {
    final ac = ArenaColors.of(context);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(Icons.search_rounded, color: ac.green),
            const SizedBox(width: 8),
            const Text('Search & Connect', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _searchCtrl,
              autofocus: true,
              decoration: InputDecoration(
                hintText: 'Enter User ID (e.g. DA-LISA) or Group link...',
                hintStyle: const TextStyle(fontSize: 12),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                filled: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              ),
              onSubmitted: (q) {
                Navigator.pop(ctx);
                _handleSearch(q);
              },
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.greenAccent.shade700),
            onPressed: () {
              Navigator.pop(ctx);
              _handleSearch(_searchCtrl.text);
            },
            child: const Text('Search', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Future<void> _handleSearch(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;

    if (trimmed.toLowerCase().contains('dayaura://group/')) {
      _joinGroupDialog(trimmed);
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    final results = await ArenaLiveService.instance.searchProfiles(trimmed);
    if (!mounted) return;

    if (results.isEmpty) {
      messenger.showSnackBar(
        SnackBar(content: Text('No user found matching "$trimmed" in DayAura Arena')),
      );
      return;
    }

    final target = results.first;
    final targetPeerId = target['peer_id'] as String;
    final targetNickname = target['nickname'] as String? ?? 'Student';
    final targetAvatar = target['avatar'] as String? ?? '🎯';
    final targetCategory = target['category_id'] as String? ?? 'General';
    final targetDisplayId = 'DA-${targetPeerId.replaceAll('peer_', '').toUpperCase()}';

    _profilesCache[targetPeerId] = target;

    final ac = ArenaColors.of(context);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(Icons.person_search_rounded, color: ac.green),
            const SizedBox(width: 8),
            const Text('User Found!', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ArenaAvatar(peerId: targetPeerId, emoji: targetAvatar, radius: 30),
            const SizedBox(height: 10),
            Text(targetNickname, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 2),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: ac.green.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'ID: $targetDisplayId • $targetCategory',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: ac.green),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Connect as mutual Focus Partner to share Candlestick consistency, or message directly.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: ac.bodySubtle),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.person_rounded, size: 16),
            label: const Text('Profile'),
            onPressed: () {
              Navigator.pop(ctx);
              _showPeerProfile(targetPeerId, targetNickname, targetAvatar, targetCategory);
            },
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.greenAccent.shade700,
              foregroundColor: Colors.black,
            ),
            icon: const Icon(Icons.person_add_rounded, size: 16),
            label: const Text('Add Friend', style: TextStyle(fontWeight: FontWeight.bold)),
            onPressed: () {
              Navigator.pop(ctx);
              _sendFriendRequest(targetPeerId);
            },
          ),
        ],
      ),
    );
  }

  void _createNewGroupDialog() {
    final ac = ArenaColors.of(context);
    final nameController = TextEditingController();
    String selectedAvatar = '🏛️';
    const avatars = ['🏛️', '🚀', '📚', '⚡', '🎯', '🔬', '💡', '👥', '🏆', '🔥'];

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              Icon(Icons.group_add_rounded, color: ac.cyan),
              const SizedBox(width: 8),
              const Text('Create Study Group'),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Choose Group Icon:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: ac.cyan)),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: avatars.map((av) {
                      final isSelected = av == selectedAvatar;
                      return GestureDetector(
                        onTap: () => setDialogState(() => selectedAvatar = av),
                        child: Container(
                          margin: const EdgeInsets.only(right: 6),
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: isSelected ? ac.cyan.withValues(alpha: 0.25) : ac.subtleContainerBg,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: isSelected ? ac.cyan : Colors.transparent,
                              width: 2,
                            ),
                          ),
                          child: Text(av, style: const TextStyle(fontSize: 22)),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 16),
                Text('Group Name:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: ac.cyan)),
                const SizedBox(height: 6),
                TextField(
                  controller: nameController,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: 'e.g. HSC 27 Physics Olympiad',
                    filled: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Creating this group will generate a secure encrypted invite link.',
                  style: TextStyle(fontSize: 11, color: ac.hintMuted),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: ac.cyanFilled,
                foregroundColor: ac.cyanFilledForeground,
              ),
              onPressed: () async {
                final groupName = nameController.text.trim();
                if (groupName.isEmpty) return;

                Navigator.pop(ctx);
                final prof = await CommunityProfileService.instance.loadProfile();
                final groupId = 'group_${DateTime.now().millisecondsSinceEpoch}_${math.Random().nextInt(9999)}';
                final encryptedLink = CommunityProfileService.encryptGroupLink(
                  groupId: groupId,
                  name: groupName,
                  avatar: selectedAvatar,
                  category: widget.userCategory,
                  creatorId: prof.peerId,
                );

                // Save locally
                final nowMs = DateTime.now().millisecondsSinceEpoch;
                final groupData = {
                  'gid': groupId,
                  'name': groupName,
                  'avatar': selectedAvatar,
                  'cat': widget.userCategory,
                  'creator': prof.peerId,
                  'createdAt': DateTime.now().toIso8601String(),
                };
                await CommunityProfileService.instance.saveJoinedGroup(groupData);
                await ArenaLiveService.instance.announceGroupJoin(
                  groupId: groupId,
                  peerId: prof.peerId,
                  nickname: prof.nickname,
                );

                // Add to active chats
                if (!mounted) return;
                setState(() {
                  _activeChats.removeWhere((c) => c['peerId'] == groupId);
                  _activeChats.insert(0, {
                    'peerId': groupId,
                    'nickname': groupName,
                    'avatar': selectedAvatar,
                    'category': widget.userCategory,
                    'isGroup': 'true',
                    'lastMessage': 'Group created! Invite study partners with your encrypted link.',
                    'time': 'Just now',
                    'lastMsgTimeMs': nowMs.toString(),
                  });
                });

                // Show share dialog
                if (mounted) {
                  _showCreatedGroupShareDialog(groupId, groupName, selectedAvatar, encryptedLink);
                }
              },
              icon: const Icon(Icons.check_rounded, size: 16),
              label: const Text('Create & Encrypt', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  void _showCreatedGroupShareDialog(String groupId, String name, String avatar, String link) {
    final ac = ArenaColors.of(context);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Text(avatar, style: const TextStyle(fontSize: 22)),
            const SizedBox(width: 8),
            Expanded(child: Text(name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Your encrypted study circle link has been generated! Share it with your friends:',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: ac.codeContainerBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: ac.cyan.withValues(alpha: 0.3)),
              ),
              child: SelectableText(
                link,
                style: TextStyle(color: ac.cyan, fontFamily: 'monospace', fontSize: 11),
              ),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.copy_rounded, size: 15),
            label: const Text('Copy Link'),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: link));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Encrypted link copied to clipboard! 📋')),
              );
            },
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: ac.cyanFilled, foregroundColor: ac.cyanFilledForeground),
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => P2pChatScreen(
                    peerId: groupId,
                    peerName: name,
                    peerAvatar: avatar,
                    peerCategory: widget.userCategory,
                  ),
                ),
              );
            },
            icon: const Icon(Icons.chat_rounded, size: 16),
            label: const Text('Open Group Chat', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _joinGroupDialog([String? prefill]) {
    final ac = ArenaColors.of(context);
    final controller = TextEditingController(text: prefill ?? '');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(Icons.vpn_key_rounded, color: ac.green),
            const SizedBox(width: 8),
            const Text('Join Study Group'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Paste the encrypted study circle invitation link:', style: TextStyle(fontSize: 13)),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              maxLines: 2,
              decoration: InputDecoration(
                hintText: 'e.g. dayaura://group/ChALBhUAFwsEBhs...',
                hintStyle: const TextStyle(fontSize: 11),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                filled: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.greenAccent.shade700, foregroundColor: Colors.black),
            onPressed: () async {
              final rawInput = controller.text.trim();
              Navigator.pop(ctx);
              if (rawInput.isEmpty) return;

              final decrypted = CommunityProfileService.decryptGroupLink(rawInput);
              if (decrypted == null) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Invalid or unrecognized study circle invitation link! ❌'),
                    backgroundColor: Colors.redAccent,
                  ),
                );
                return;
              }

              final gid = decrypted['gid'] as String;
              final name = decrypted['name'] as String;
              final avatar = decrypted['avatar'] as String? ?? '👥';
              final cat = decrypted['cat'] as String? ?? widget.userCategory;
              final creator = decrypted['creator'] as String? ?? '';
              final prof = await CommunityProfileService.instance.loadProfile();

              // Save group & announce join on Supabase so members sync cleanly
              await CommunityProfileService.instance.saveJoinedGroup({
                'gid': gid,
                'name': name,
                'avatar': avatar,
                'cat': cat,
                'creator': creator,
                'joinedAt': DateTime.now().toIso8601String(),
              });
              await ArenaLiveService.instance.announceGroupJoin(
                groupId: gid,
                peerId: prof.peerId,
                nickname: prof.nickname,
              );

              // Add to active chats
              if (!mounted) return;
              final nowMs = DateTime.now().millisecondsSinceEpoch;
              setState(() {
                _activeChats.removeWhere((c) => c['peerId'] == gid);
                _activeChats.insert(0, {
                  'peerId': gid,
                  'nickname': name,
                  'avatar': avatar,
                  'category': cat,
                  'isGroup': 'true',
                  'lastMessage': 'You joined this study group 🎉',
                  'time': 'Just now',
                  'lastMsgTimeMs': nowMs.toString(),
                });
              });

              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Successfully joined "$name"! 🎓'),
                  backgroundColor: Colors.green.shade800,
                ),
              );

              // IMMEDIATELY OPEN GROUP CHAT!
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => P2pChatScreen(
                    peerId: gid,
                    peerName: name,
                    peerAvatar: avatar,
                    peerCategory: cat,
                  ),
                ),
              );
              _loadFriendData();
            },
            child: const Text('Join & Open', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final myUserId = widget.profile?.displayUserId ?? 'DA-8F2C4A9D';

    if (widget.controlledTab != null) {
      final t = widget.controlledTab!;
      if (t == 0) return _buildProfileTab(theme, myUserId);
      if (t == 1) return _buildChatsTab(theme);
      return _buildRequestsTab(theme);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Study Inbox & Connections'),
        actions: [
          IconButton(
            icon: const Icon(Icons.search_rounded),
            tooltip: 'Search User or Group',
            onPressed: _openSearchDialog,
          ),
        ],
      ),
      body: Column(
        children: [
          // Segmented 3 Tabs: Profile, Chats, Requests
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: _buildTabButton(
                    index: 0,
                    icon: Icons.person_rounded,
                    label: 'Profile',
                    badgeCount: 0,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _buildTabButton(
                    index: 1,
                    icon: Icons.chat_bubble_rounded,
                    label: 'Chats',
                    badgeCount: _messageRequests.length,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _buildTabButton(
                    index: 2,
                    icon: Icons.person_add_rounded,
                    label: 'Requests',
                    badgeCount: _pendingFriends.length + _messageRequests.length,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),

          // Tab Body
          Expanded(
            child: _currentTab == 0
                ? _buildProfileTab(theme, myUserId)
                : (_currentTab == 1 ? _buildChatsTab(theme) : _buildRequestsTab(theme)),
          ),
        ],
      ),
    );
  }

  Widget _buildTabButton({
    required int index,
    required IconData icon,
    required String label,
    required int badgeCount,
  }) {
    final ac = ArenaColors.of(context);
    final isSelected = _currentTab == index;
    return InkWell(
      onTap: () => setState(() => _currentTab = index),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? ac.green.withValues(alpha: ac.isDark ? 0.15 : 0.12) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: isSelected ? ac.green : ac.borderSubtle),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 16, color: isSelected ? ac.green : ac.captionSubtle),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                color: isSelected ? ac.green : ac.captionSubtle,
              ),
            ),
            if (badgeCount > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: const BoxDecoration(color: Colors.redAccent, shape: BoxShape.circle),
                child: Text('$badgeCount', style: const TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.bold)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildProfileTab(ThemeData theme, String myUserId) {
    final ac = ArenaColors.of(context);
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      children: [
        // My Encrypted User ID Banner
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: ac.bannerSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: ac.green.withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: ac.green.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.vpn_key_rounded, color: ac.green, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'MY ENCRYPTED USER ID',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: ac.green, letterSpacing: 1.1),
                    ),
                    Text(
                      myUserId,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                        color: ac.titleOnBanner,
                      ),
                    ),
                    Text(
                      'Share with friends so they can easily find and add you.',
                      style: TextStyle(fontSize: 10, color: ac.bodySubtle),
                    ),
                  ],
                ),
              ),
              IconButton.filledTonal(
                tooltip: 'Copy User ID',
                icon: const Icon(Icons.copy_rounded, size: 16),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: myUserId));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Copied User ID: $myUserId'), duration: const Duration(milliseconds: 1500)),
                  );
                },
              ),
            ],
          ),
        ),

        // User Info Card (Tap to edit Nickname, Emoji & Category)
        InkWell(
          onTap: widget.onEditProfile,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: ac.green.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                ArenaAvatar(
                  peerId: widget.profile?.peerId,
                  emoji: widget.profile?.avatar ?? '🎯',
                  radius: 24,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.profile?.nickname ?? 'Focus Warrior',
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Category: ${widget.userCategory}',
                        style: TextStyle(fontSize: 12, color: ac.green, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
                if (widget.onEditProfile != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: ac.green.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: ac.green.withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.edit_rounded, size: 14, color: ac.green),
                        const SizedBox(width: 4),
                        Text('Edit', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: ac.green)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // User's Own Candlestick Discipline Trend (7 Days | Month | Year)
        Builder(
          builder: (context) {
            final raw = (widget.userRecentProgressList != null && widget.userRecentProgressList!.isNotEmpty)
                ? widget.userRecentProgressList!
                : (CommunityProfileService.instance.ownDisciplineProgress.isNotEmpty
                    ? CommunityProfileService.instance.ownDisciplineProgress
                    : const <double>[0, 0, 0, 0, 0, 0, 0]);
            final unpacked = ArenaProgressCodec.unpack(raw);
            return InteractiveCandlestickCard(
              progressList: unpacked.days7,
              monthlyProgress: unpacked.months12,
              yearlyProgress: unpacked.years5,
              lockExtendedTrends: false,
              title: 'MY CANDLESTICK DISCIPLINE TREND',
              subtitle: 'Shared with Focus Partners • Arena Activity Synced',
              isOwn: true,
              exclusionController: widget.horizScrollExclusion,
            );
          },
        ),
        const SizedBox(height: 10),

        // Task & Journal Privacy Notice
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: ac.subtleContainerBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: ac.borderVerySubtle),
          ),
          child: Row(
            children: [
              Icon(Icons.privacy_tip_rounded, size: 18, color: ac.green),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Your daily task items and memory journal notes are 100% private. Mutual accountability is shared through Candlestick discipline trends.',
                  style: TextStyle(fontSize: 11, color: ac.bodySubtle),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Confirmed Focus Partners Section
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'CONFIRMED FOCUS PARTNERS (${_acceptedFriends.length})',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: ac.green, letterSpacing: 1.1),
            ),
          ],
        ),
        const SizedBox(height: 8),

        if (_acceptedFriends.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: ac.emptyStateSurface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                Icon(Icons.people_outline_rounded, size: 36, color: ac.captionSubtle),
                const SizedBox(height: 8),
                Text('No confirmed focus partners yet.', style: TextStyle(color: ac.captionSubtle, fontSize: 13)),
                const SizedBox(height: 4),
                Text('Add friends using their User ID in the Requests tab!', style: TextStyle(color: ac.captionSubtle, fontSize: 11)),
              ],
            ),
          )
        else
          ..._acceptedFriends.map((fid) {
            final nick = _resolveNickname(fid);
            final av = _resolveAvatar(fid);
            final displayId = 'DA-${fid.replaceAll('peer_', '').toUpperCase()}';
            final rawLast = _profilesCache[fid]?['last_active_at']?.toString();
            final lastActive = rawLast != null ? DateTime.tryParse(rawLast)?.toLocal() : null;
            return Container(
              margin: const EdgeInsets.symmetric(vertical: 4),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: ac.borderSubtle),
              ),
              child: ListTile(
                onTap: () => _showPeerProfile(fid, nick, av, widget.userCategory),
                leading: ArenaAvatar(peerId: fid, emoji: av, radius: 20),
                title: Text(nick, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                subtitle: Text(
                  lastActive != null
                      ? 'ID: $displayId • ${ArenaOwnerConfig.formatArenaLastActive(lastActive)}'
                      : 'ID: $displayId • ${widget.userCategory}',
                  style: TextStyle(fontSize: 11, color: ac.green),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton.filledTonal(
                      icon: const Icon(Icons.person_rounded, size: 16),
                      tooltip: 'View Profile',
                      onPressed: () => _showPeerProfile(fid, nick, av, widget.userCategory),
                    ),
                    const SizedBox(width: 6),
                    IconButton.filled(
                      style: IconButton.styleFrom(backgroundColor: Colors.greenAccent.shade700, foregroundColor: Colors.black),
                      icon: const Icon(Icons.chat_bubble_rounded, size: 16),
                      tooltip: 'Chat',
                      onPressed: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => P2pChatScreen(
                              peerId: fid,
                              peerName: nick,
                              peerAvatar: av,
                              peerCategory: widget.userCategory,
                            ),
                          ),
                        );
                        _loadFriendData();
                      },
                    ),
                  ],
                ),
              ),
            );
          }),
        if (widget.onDeleteProfile != null) ...[
          const SizedBox(height: 22),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.redAccent.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.redAccent.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Leave DayAura Arena',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.redAccent),
                ),
                const SizedBox(height: 4),
                Text(
                  'Removes your Arena profile from the leaderboard and clears local Arena data so you can start fresh.',
                  style: TextStyle(fontSize: 11, color: ac.bodySubtle),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.redAccent,
                      side: const BorderSide(color: Colors.redAccent),
                    ),
                    onPressed: widget.onDeleteProfile,
                    icon: const Icon(Icons.delete_forever_rounded, size: 18),
                    label: const Text('Delete Arena Profile', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  void _showChatOptionsSheet(Map<String, String> chat) {
    final ac = ArenaColors.of(context);
    final pId = chat['peerId'] ?? '';
    final pNick = chat['nickname'] ?? 'Chat';
    final pAv = chat['avatar'] ?? '🎯';
    final isGroup = pId.startsWith('group_') || chat['isGroup'] == 'true';
    final isPinned = _pinnedChats.contains(pId);
    final isMuted = _mutedChats.contains(pId);
    final isBlocked = _blockedChats.contains(pId);

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: ArenaAvatar(peerId: pId, emoji: pAv, radius: 20),
                title: Text(pNick, style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(isGroup ? 'Study Circle Options' : 'Chat Options'),
              ),
              const Divider(),
              ListTile(
                leading: Icon(
                  isPinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
                  color: ac.green,
                ),
                title: Text(isPinned ? 'Unpin Chat' : 'Pin Chat'),
                subtitle: Text(isPinned ? 'Remove from top of Chats' : 'Keep this conversation pinned at top'),
                onTap: () async {
                  Navigator.pop(ctx);
                  if (isPinned) {
                    _pinnedChats.remove(pId);
                  } else {
                    _pinnedChats.add(pId);
                  }
                  await _savePinnedChats();
                  await _loadFriendData();
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(isPinned ? 'Unpinned $pNick' : 'Pinned $pNick 📌')),
                  );
                },
              ),
              ListTile(
                leading: Icon(
                  isMuted ? Icons.notifications_active_rounded : Icons.notifications_off_rounded,
                  color: ac.cyan,
                ),
                title: Text(isMuted ? 'Unmute Notifications' : 'Mute Notifications'),
                subtitle: Text(isMuted ? 'Resume alerts for this chat' : 'Silence alerts from $pNick'),
                onTap: () async {
                  Navigator.pop(ctx);
                  if (isMuted) {
                    await CommunityProfileService.instance.unmuteUser(pId);
                  } else {
                    await CommunityProfileService.instance.muteUser(pId);
                  }
                  await _loadFriendData();
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(isMuted ? 'Unmuted $pNick' : 'Muted $pNick 🔕')),
                  );
                },
              ),
              ListTile(
                leading: Icon(
                  isBlocked ? Icons.lock_open_rounded : Icons.block_rounded,
                  color: Colors.orangeAccent,
                ),
                title: Text(isBlocked ? 'Unblock $pNick' : 'Block $pNick'),
                subtitle: Text(
                  isBlocked
                      ? 'Allow incoming messages again'
                      : (isGroup ? 'Block notifications & leave circle' : 'Stop incoming messages & requests'),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  if (isBlocked) {
                    await CommunityProfileService.instance.unblockUser(pId);
                    await _loadFriendData();
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Unblocked $pNick')),
                      );
                    }
                    return;
                  }
                  final confirm = await showDialog<bool>(
                    context: context,
                    builder: (dCtx) => AlertDialog(
                      title: Text('Block $pNick?'),
                      content: Text(
                        isGroup
                            ? 'Blocking "$pNick" will silence it and prevent circle messages from appearing.'
                            : 'You will no longer receive messages or requests from $pNick.',
                      ),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(dCtx, false), child: const Text('Cancel')),
                        FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
                          onPressed: () => Navigator.pop(dCtx, true),
                          child: const Text('Block', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  );
                  if (confirm == true) {
                    await CommunityProfileService.instance.blockUser(pId);
                    if (isGroup) {
                      await CommunityProfileService.instance.removeJoinedGroup(pId);
                    }
                    await _loadFriendData();
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Blocked $pNick 🚫'), backgroundColor: Colors.red.shade800),
                      );
                    }
                  }
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
                title: const Text('Delete Chat', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w600)),
                subtitle: Text(isGroup ? 'Clear chat & leave this study circle' : 'Remove local chat history from Chats list'),
                onTap: () async {
                  Navigator.pop(ctx);
                  final confirm = await showDialog<bool>(
                    context: context,
                    builder: (dCtx) => AlertDialog(
                      title: const Text('Delete Chat?'),
                      content: Text(
                        isGroup
                            ? 'Delete local chat history and leave "$pNick"?'
                            : 'Delete chat history with "$pNick" from this device?',
                      ),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(dCtx, false), child: const Text('Cancel')),
                        FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
                          onPressed: () => Navigator.pop(dCtx, true),
                          child: const Text('Delete', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  );
                  if (confirm != true) return;

                  try {
                    final dir = await getApplicationDocumentsDirectory();
                    final chatFile = File('${dir.path}/dayaura_p2p_chats/chat_$pId.json');
                    if (await chatFile.exists()) {
                      await chatFile.delete();
                    }
                  } catch (_) {}

                  if (isGroup) {
                    await CommunityProfileService.instance.removeJoinedGroup(pId);
                  }
                  _pinnedChats.remove(pId);
                  _deletedChatAtMs[pId] = DateTime.now().millisecondsSinceEpoch;
                  await _savePinnedChats();
                  await _saveDeletedChats();
                  await _markMsgReqHandled(pId);
                  await _loadFriendData();

                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Deleted chat with $pNick')),
                    );
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildChatsTab(ThemeData theme) {
    final ac = ArenaColors.of(context);
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      children: [
        // Message Requests Top Banner (if pending)
        if (_messageRequests.isNotEmpty) ...[
          InkWell(
            onTap: () {
              setState(() {
                _requestsSubTab = 1; // Direct jump to Message Requests sub-tab!
                if (widget.onSwitchArenaSection == null) {
                  _currentTab = 2; // Jump to Requests tab
                }
              });
              widget.onRequestsSubTabChanged?.call(1);
              widget.onSwitchArenaSection?.call(3);
            },
            borderRadius: BorderRadius.circular(12),
            child: Container(
              margin: const EdgeInsets.only(top: 8, bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: ac.amber.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: ac.amber.withValues(alpha: 0.4)),
              ),
              child: Row(
                children: [
                  Icon(Icons.mark_email_unread_rounded, color: ac.amber, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${_messageRequests.length} Message Request${_messageRequests.length > 1 ? 's' : ''}',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: ac.amber),
                    ),
                  ),
                  Text('Review', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: ac.amber)),
                  const SizedBox(width: 4),
                  Icon(Icons.arrow_forward_ios_rounded, size: 12, color: ac.amber),
                ],
              ),
            ),
          ),
        ],

        // Private Study Circles Card
        Container(
          margin: const EdgeInsets.symmetric(vertical: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: ac.bannerSurface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: ac.green.withValues(alpha: 0.25)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.groups_rounded, color: ac.green, size: 18),
                  const SizedBox(width: 8),
                  Text('Private Study Circles', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: ac.green)),
                ],
              ),
              const SizedBox(height: 4),
              Text('Create an encrypted circle with friends or paste an invitation link.', style: TextStyle(fontSize: 11, color: ac.bodySubtle)),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: ac.greenStrong,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                      ),
                      onPressed: _createNewGroupDialog,
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text('Create Group', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: ac.green),
                        foregroundColor: ac.green,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                      ),
                      onPressed: () => _joinGroupDialog(),
                      icon: const Icon(Icons.link_rounded, size: 16),
                      label: const Text('Join via Link', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'ACTIVE CONVERSATIONS',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey,
                    letterSpacing: 1.1,
                  ),
                ),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: ac.green,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                ),
                onPressed: () async {
                  final picked = await showRoutineSourcePickerSheet(
                    context,
                    actionLabel: 'Next: Pick Chats',
                  );
                  if (picked == null || picked.isEmpty || !mounted) return;
                  final sent = await showArenaTargetsPickerSheet(
                    context,
                    routines: picked,
                  );
                  if (sent > 0 && mounted) {
                    _loadFriendData();
                  }
                },
                icon: const Icon(Icons.attach_file_rounded, size: 16),
                label: const Text(
                  'Share Routine',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ),

        if (_activeChats.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
            alignment: Alignment.center,
            child: Column(
              children: [
                const Icon(Icons.forum_outlined, size: 48, color: Colors.grey),
                const SizedBox(height: 12),
                const Text(
                  'No active chats yet',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const SizedBox(height: 6),
                Text(
                  'Connect with focus partners from DayAura Arena, create a study circle, or accept friend requests to start chatting! 💬',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: ac.hintMuted),
                ),
              ],
            ),
          )
        else
          ..._activeChats.map((chat) {
          final pId = chat['peerId']!;
          final pNick = chat['nickname']!;
          final pAv = chat['avatar'] ?? '👩‍🎓';
          final pCat = chat['category'] ?? widget.userCategory;
          final isGroup = pId.startsWith('group_') || chat['isGroup'] == 'true';
          final isPinned = _pinnedChats.contains(pId) || chat['isPinned'] == 'true';
          final isMuted = _mutedChats.contains(pId) || chat['isMuted'] == 'true';
          final isBlocked = _blockedChats.contains(pId) || chat['isBlocked'] == 'true';
          final pDisplayId = isGroup ? 'CIRCLE' : 'DA-${pId.replaceAll('peer_', '').toUpperCase()}';
          return Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: isPinned ? 0.65 : 0.4),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isPinned ? ac.green.withValues(alpha: 0.55) : ac.borderSubtle,
                width: isPinned ? 1.4 : 1.0,
              ),
            ),
            child: ListTile(
              leading: InkWell(
                onTap: isGroup
                    ? () => _showGroupDetailsModal(pId, pNick, pAv, pCat)
                    : () => _showPeerProfile(pId, pNick, pAv, pCat),
                borderRadius: BorderRadius.circular(20),
                child: ArenaAvatar(peerId: pId, emoji: pAv, radius: 20),
              ),
              title: Row(
                children: [
                  Flexible(
                    child: Text(
                      isGroup ? '🎓 $pNick' : '$pNick ($pCat)',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (isPinned) ...[
                    const SizedBox(width: 5),
                    Icon(Icons.push_pin_rounded, size: 13, color: ac.green),
                  ],
                  if (isMuted) ...[
                    const SizedBox(width: 4),
                    const Icon(Icons.notifications_off_rounded, size: 13, color: Colors.grey),
                  ],
                  if (isBlocked) ...[
                    const SizedBox(width: 4),
                    const Icon(Icons.block_rounded, size: 13, color: Colors.redAccent),
                  ],
                ],
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isGroup ? 'Encrypted Study Circle • $pCat' : 'ID: $pDisplayId',
                    style: TextStyle(
                      fontSize: 11,
                      color: isBlocked ? Colors.redAccent : (isGroup ? ac.cyan : ac.green),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    ArenaRoutineCodec.formatPreviewText(
                      chat['lastMessage'] ?? (isGroup ? 'Study circle active' : 'Active chat'),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isGroup)
                    IconButton(
                      icon: Icon(Icons.info_outline_rounded, size: 20, color: ac.cyan),
                      tooltip: 'Group Details',
                      onPressed: () => _showGroupDetailsModal(pId, pNick, pAv, pCat),
                    )
                  else
                    IconButton(
                      icon: Icon(Icons.account_circle_outlined, size: 20, color: ac.green),
                      tooltip: 'View Profile',
                      onPressed: () => _showPeerProfile(pId, pNick, pAv, pCat),
                    ),
                  Text(chat['time'] ?? '', style: TextStyle(fontSize: 11, color: ac.captionSubtle)),
                ],
              ),
              onLongPress: () => _showChatOptionsSheet(chat),
              onTap: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => P2pChatScreen(
                      peerId: pId,
                      peerName: pNick,
                      peerAvatar: pAv,
                      peerCategory: pCat,
                    ),
                  ),
                );
                _loadFriendData();
              },
            ),
          );
        }),
      ],
    );
  }

  Widget _buildRequestsTab(ThemeData theme) {
    final ac = ArenaColors.of(context);
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      children: [
        // Sub-segmented Navigation: Friend Requests vs Message Requests
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          width: double.infinity,
          child: SegmentedButton<int>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: 0,
                label: Text('Friend Requests (${_pendingFriends.length})'),
                icon: const Icon(Icons.person_add_rounded, size: 15),
              ),
              ButtonSegment(
                value: 1,
                label: Text('Message Requests (${_messageRequests.length})'),
                icon: const Icon(Icons.mark_email_unread_rounded, size: 15),
              ),
            ],
            selected: {_requestsSubTab},
            onSelectionChanged: (set) {
              final next = set.first;
              setState(() => _requestsSubTab = next);
              widget.onRequestsSubTabChanged?.call(next);
            },
          ),
        ),

        if (_requestsSubTab == 0) ...[
          // Add Friend by ID Input
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: ac.borderSubtle),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('ADD FOCUS PARTNER BY USER ID', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: ac.green)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _addFriendCtrl,
                        decoration: InputDecoration(
                          hintText: 'Enter User ID (e.g. DA-LISA123)',
                          hintStyle: const TextStyle(fontSize: 12),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          filled: true,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                        ),
                        onSubmitted: _handleSearch,
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: ac.greenStrong, foregroundColor: Colors.black),
                      onPressed: () => _handleSearch(_addFriendCtrl.text),
                      icon: const Icon(Icons.send_rounded, size: 14),
                      label: const Text('Search'),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Sub-Filter: Received vs Sent
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                ChoiceChip(
                  showCheckmark: false,
                  avatar: const Icon(Icons.move_to_inbox_rounded, size: 16),
                  label: Text('Received (${_pendingFriends.length})'),
                  selected: _friendRequestsFilter == 0,
                  onSelected: (val) {
                    if (val) setState(() => _friendRequestsFilter = 0);
                  },
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  showCheckmark: false,
                  avatar: const Icon(Icons.outbox_rounded, size: 16),
                  label: Text('Sent (${_sentRequests.length})'),
                  selected: _friendRequestsFilter == 1,
                  onSelected: (val) {
                    if (val) setState(() => _friendRequestsFilter = 1);
                  },
                ),
              ],
            ),
          ),

          if (_friendRequestsFilter == 0) ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: Text('PENDING RECEIVED REQUESTS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey, letterSpacing: 1.1)),
            ),

            if (_pendingFriends.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: Text('No pending received friend requests.', style: TextStyle(color: Colors.grey, fontSize: 13))),
              )
            else
              ..._pendingFriends.map((peerId) {
                final nick = _resolveNickname(peerId);
                final av = _resolveAvatar(peerId);
                final displayId = 'DA-${peerId.replaceAll('peer_', '').toUpperCase()}';
                return Container(
                  margin: const EdgeInsets.symmetric(vertical: 6),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: ac.borderSubtle),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        onTap: () => _showPeerProfile(peerId, nick, av, widget.userCategory),
                        borderRadius: BorderRadius.circular(10),
                        child: Row(
                          children: [
                            ArenaAvatar(peerId: peerId, emoji: av, radius: 20),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(nick, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                                      const SizedBox(width: 6),
                                      const Icon(Icons.arrow_forward_ios_rounded, size: 11, color: Colors.grey),
                                    ],
                                  ),
                                  Text('ID: $displayId • ${widget.userCategory}', style: TextStyle(fontSize: 11, color: ac.green)),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: Icon(Icons.account_circle_outlined, color: ac.green),
                              tooltip: 'View Profile',
                              onPressed: () => _showPeerProfile(peerId, nick, av, widget.userCategory),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text('Wants to connect as mutual Focus Partner to share Candlestick consistency.', style: TextStyle(fontSize: 12, color: ac.bodySubtle)),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => setState(() => _pendingFriends.remove(peerId)),
                              child: const Text('Decline'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton(
                              style: FilledButton.styleFrom(backgroundColor: ac.greenStrong, foregroundColor: Colors.black),
                              onPressed: () => _acceptFriend(peerId),
                              child: const Text('Accept Partner', style: TextStyle(fontWeight: FontWeight.bold)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              }),
          ] else ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: Text('OUTGOING SENT REQUESTS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey, letterSpacing: 1.1)),
            ),

            if (_sentRequests.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(
                  child: Text(
                    'No outgoing sent friend requests.\nSearch a User ID above or visit a peer profile to send requests.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey, fontSize: 13),
                  ),
                ),
              )
            else
              ..._sentRequests.map((peerId) {
                final nick = _resolveNickname(peerId);
                final av = _resolveAvatar(peerId);
                final displayId = 'DA-${peerId.replaceAll('peer_', '').toUpperCase()}';
                return Container(
                  margin: const EdgeInsets.symmetric(vertical: 6),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: ac.borderSubtle),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        onTap: () => _showPeerProfile(peerId, nick, av, widget.userCategory),
                        borderRadius: BorderRadius.circular(10),
                        child: Row(
                          children: [
                            ArenaAvatar(peerId: peerId, emoji: av, radius: 20),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(nick, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                                      const SizedBox(width: 6),
                                      const Icon(Icons.arrow_forward_ios_rounded, size: 11, color: Colors.grey),
                                    ],
                                  ),
                                  Text('ID: $displayId • ${widget.userCategory}', style: TextStyle(fontSize: 11, color: ac.green)),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: ac.amber.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: ac.amber.withValues(alpha: 0.4)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.hourglass_top_rounded, size: 12, color: ac.amber),
                                  const SizedBox(width: 4),
                                  Text('Pending', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: ac.amber)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Friend request sent. Waiting for peer to accept mutual focus partnership.',
                        style: TextStyle(fontSize: 12, color: ac.bodySubtle),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: Colors.redAccent.withValues(alpha: 0.5)),
                            foregroundColor: Colors.redAccent,
                          ),
                          onPressed: () => _cancelSentRequest(peerId),
                          icon: const Icon(Icons.close_rounded, size: 16),
                          label: const Text('Cancel Request'),
                        ),
                      ),
                    ],
                  ),
                );
              }),
          ],
        ] else ...[
          // Message Requests Sub-tab
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 4),
            child: Text('PENDING MESSAGE REQUESTS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey, letterSpacing: 1.1)),
          ),

          if (_messageRequests.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('No pending message requests.', style: TextStyle(color: Colors.grey, fontSize: 13))),
            )
          else
            ...List.generate(_messageRequests.length, (idx) {
              final req = _messageRequests[idx];
              final pId = req['peerId']!;
              final pNick = req['nickname']!;
              final pAv = req['avatar']!;
              final pCat = req['category']!;
              final pDisplayId = 'DA-${pId.replaceAll('peer_', '').toUpperCase()}';
              return Container(
                margin: const EdgeInsets.symmetric(vertical: 6),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: ac.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InkWell(
                      onTap: () => _showPeerProfile(pId, pNick, pAv, pCat),
                      borderRadius: BorderRadius.circular(10),
                      child: Row(
                        children: [
                          ArenaAvatar(peerId: pId, emoji: pAv, radius: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(pNick, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                                    const SizedBox(width: 6),
                                    const Icon(Icons.arrow_forward_ios_rounded, size: 11, color: Colors.grey),
                                  ],
                                ),
                                Text('ID: $pDisplayId • $pCat • ${req['time']}', style: TextStyle(fontSize: 11, color: ac.green)),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: Icon(Icons.account_circle_outlined, color: ac.green),
                            tooltip: 'View Profile',
                            onPressed: () => _showPeerProfile(pId, pNick, pAv, pCat),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: ac.subtleContainerBg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text('"${req['message']}"', style: const TextStyle(fontSize: 13, fontStyle: FontStyle.italic)),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        TextButton(
                          onPressed: () async {
                            await CommunityProfileService.instance.blockUser(pId);
                            await _markMsgReqHandled(pId);
                            if (!mounted) return;
                            setState(() => _messageRequests.removeAt(idx));
                            _emitBadgeCounts();
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Blocked $pNick'), backgroundColor: Colors.red.shade800),
                            );
                          },
                          child: const Text('Block', style: TextStyle(color: Colors.redAccent)),
                        ),
                        const Spacer(),
                        OutlinedButton(
                          onPressed: () async {
                            await _markMsgReqHandled(pId);
                            if (!mounted) return;
                            setState(() => _messageRequests.removeAt(idx));
                            _emitBadgeCounts();
                          },
                          child: const Text('Delete'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(backgroundColor: ac.greenStrong, foregroundColor: Colors.black),
                          onPressed: () => _acceptMessageRequest(idx),
                          icon: const Icon(Icons.chat_bubble_outline_rounded, size: 16),
                          label: const Text('Accept & Chat', style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
        ],
      ],
    );
  }
}
