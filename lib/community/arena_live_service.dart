import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'arena_owner_config.dart';
import 'community_profile_service.dart';
import 'community_world_screen.dart';
import 'p2p_chat_screen.dart';

class ArenaLiveService {
  static ArenaLiveService? _instance;
  static ArenaLiveService get instance => _instance ??= ArenaLiveService._();

  ArenaLiveService._();

  static const String _url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://your-project.supabase.co',
  );
  static const String _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  late final SupabaseClient client = SupabaseClient(_url, _anonKey);

  Future<String?>? _authInFlight;
  bool _authListenerAttached = false;
  final Set<String> _claimedPeers = <String>{};
  final Set<String> _secretRegisteredPeers = <String>{};

  void resetOwnershipCache() {
    _claimedPeers.clear();
    _secretRegisteredPeers.clear();
  }

  Future<File> _getAuthSessionFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/dayaura_arena_auth_session.json');
  }

  void _attachAuthListener() {
    if (_authListenerAttached) return;
    _authListenerAttached = true;
    client.auth.onAuthStateChange.listen((data) {
      final session = data.session;
      if (session != null &&
          (data.event == AuthChangeEvent.signedIn ||
              data.event == AuthChangeEvent.tokenRefreshed ||
              data.event == AuthChangeEvent.initialSession)) {
        unawaited(_persistSession(session));
      }
    });
  }

  Future<void> _persistSession(Session session) async {
    try {
      final file = await _getAuthSessionFile();
      await file.writeAsString(jsonEncode(session.toJson()), flush: true);
    } catch (e) {
      debugPrint('[Arena Live] Error persisting auth session: $e');
    }
  }

  /// Ensures this device holds a persisted anonymous Supabase Auth session
  /// so RLS rules can verify row ownership without showing a login screen.
  Future<String?> ensureAuthenticated() async {
    _attachAuthListener();
    final existing = client.auth.currentSession;
    if (existing != null && !existing.isExpired) {
      return client.auth.currentUser?.id;
    }
    if (_authInFlight != null) {
      return _authInFlight;
    }
    final future = _ensureAuthenticatedInternal();
    _authInFlight = future;
    try {
      return await future;
    } finally {
      if (identical(_authInFlight, future)) {
        _authInFlight = null;
      }
    }
  }

  Future<String?> _ensureAuthenticatedInternal() async {
    try {
      final existing = client.auth.currentSession;
      if (existing != null) {
        if (!existing.isExpired) {
          return client.auth.currentUser?.id;
        }
        try {
          final refreshed = await client.auth.refreshSession();
          if (refreshed.session != null) {
            await _persistSession(refreshed.session!);
            return refreshed.user?.id ?? client.auth.currentUser?.id;
          }
        } catch (_) {}
      }

      final file = await _getAuthSessionFile();
      if (await file.exists()) {
        final raw = (await file.readAsString()).trim();
        if (raw.isNotEmpty) {
          try {
            final recovered = await client.auth.recoverSession(raw);
            if (recovered.session != null) {
              await _persistSession(recovered.session!);
              return recovered.user?.id ?? client.auth.currentUser?.id;
            }
          } catch (e) {
            debugPrint('[Arena Live] Stored session invalid, creating fresh session: $e');
          }
        }
      }

      final response = await client.auth.signInAnonymously();
      if (response.session != null) {
        await _persistSession(response.session!);
      }
      return response.user?.id ?? client.auth.currentUser?.id;
    } catch (e) {
      debugPrint('[Arena Live] Anonymous auth unavailable (offline?): $e');
      return null;
    }
  }

  Future<String?> ensureAccessToken() async {
    await ensureAuthenticated();
    return client.auth.currentSession?.accessToken;
  }

  Future<String?> _resolveOwnerToken(String peerId, String? provided) async {
    if (provided != null && provided.trim().isNotEmpty) {
      return provided.trim();
    }
    final local = await CommunityProfileService.instance.loadProfile();
    if (local.peerId == peerId && local.ownerToken.isNotEmpty) {
      return local.ownerToken;
    }
    return null;
  }

  Future<bool> _claimOwnershipIfPossible(String peerId, String? ownerToken) async {
    if (_claimedPeers.contains(peerId)) return true;
    final token = await _resolveOwnerToken(peerId, ownerToken);
    if (token == null || token.length < 16) return false;
    try {
      final res = await client.rpc(
        'claim_arena_profile_ownership',
        params: {'p_peer_id': peerId, 'p_owner_token': token},
      );
      final ok = res == true;
      if (ok) {
        _claimedPeers.add(peerId);
      }
      return ok;
    } catch (e) {
      debugPrint('[Arena Live] Ownership claim RPC skipped/error: $e');
      return false;
    }
  }

  Future<void> _registerSecretOnce(String peerId, String? ownerToken) async {
    if (_secretRegisteredPeers.contains(peerId)) return;
    final token = await _resolveOwnerToken(peerId, ownerToken);
    if (token == null || token.length < 16) return;
    try {
      await client.rpc(
        'register_arena_profile_secret',
        params: {'p_peer_id': peerId, 'p_owner_token': token},
      );
      _secretRegisteredPeers.add(peerId);
      _claimedPeers.add(peerId);
    } catch (e) {
      debugPrint('[Arena Live] Secret registration error: $e');
    }
  }

  /// Ensures caller is authenticated and owns their `arena_profiles` row
  /// before executing friend-request or chat RLS-protected operations.
  Future<void> ensureProfileRegisteredForAuth(String peerId) async {
    if (peerId.isEmpty) return;
    final authUid = await ensureAuthenticated();
    if (authUid == null) return;
    if (_claimedPeers.contains(peerId)) return;
    final local = await CommunityProfileService.instance.loadProfile();
    if (local.peerId != peerId) return;
    final claimed = await _claimOwnershipIfPossible(peerId, local.ownerToken);
    if (claimed) return;
    try {
      await client.from('arena_profiles').upsert({
        'peer_id': local.peerId,
        'auth_uid': authUid,
        'nickname': local.nickname,
        'avatar': local.avatar,
        'category_id': local.categoryId,
        'last_active_at': DateTime.now().toUtc().toIso8601String(),
      });
      await _registerSecretOnce(local.peerId, local.ownerToken);
    } catch (e) {
      debugPrint('[Arena Live] Lazy profile auth registration skipped: $e');
    }
  }

  // -------------------------------------------------------------
  // 1. Profile & Real-time Live Stats Sync
  // -------------------------------------------------------------
  Future<void> syncMyProfile({
    required String peerId,
    required String nickname,
    required String avatar,
    required String categoryId,
    required int todaySeconds,
    required int sevenDaysSeconds,
    required int monthSeconds,
    required int yearSeconds,
    required int streakDays,
    required int distractionsCount,
    required List<double> recentProgress,
    String? ownerToken,
    bool preserveServerLockedIn = false,
  }) async {
    try {
      final authUid = await ensureAuthenticated();
      if (authUid == null) return;
      await _claimOwnershipIfPossible(peerId, ownerToken);

      var finalProgress = List<double>.from(recentProgress);
      if (preserveServerLockedIn &&
          finalProgress.length >= ArenaProgressCodec.packedLengthWithMeta) {
        try {
          final existingRow = await client
              .from('arena_profiles')
              .select('recent_progress')
              .eq('peer_id', peerId)
              .maybeSingle();
          if (existingRow != null && existingRow['recent_progress'] is List) {
            final serverUnpacked = ArenaProgressCodec.unpack(
              (existingRow['recent_progress'] as List<dynamic>)
                  .map((e) => (e as num).toDouble())
                  .toList(),
            );
            final metaIndex = ArenaProgressCodec.monthsCount +
                ArenaProgressCodec.yearsCount +
                ArenaProgressCodec.taskCountsCount;
            finalProgress[metaIndex] = serverUnpacked.isLockedIn ? 1.0 : 0.0;
          }
        } catch (_) {}
      }

      await client.from('arena_profiles').upsert({
        'peer_id': peerId,
        'auth_uid': authUid,
        'nickname': nickname,
        'avatar': avatar,
        'category_id': categoryId,
        'today_seconds': todaySeconds,
        'seven_days_seconds': sevenDaysSeconds,
        'month_seconds': monthSeconds,
        'year_seconds': yearSeconds,
        'streak_days': streakDays,
        'distractions_count': distractionsCount,
        'recent_progress': finalProgress,
        'last_active_at': DateTime.now().toUtc().toIso8601String(),
      });
      await _registerSecretOnce(peerId, ownerToken);
      debugPrint('[Arena Live] Synced profile & stats for $peerId ($nickname)');
    } catch (e) {
      debugPrint('[Arena Live] Error syncing profile: $e');
    }
  }

  static const String avatarBucket = 'arena-avatars';

  /// Compresses and uploads a user's 160x160 (~10 KB) profile photo to
  /// Supabase Storage (`arena-avatars/<peer_id>.jpg`), overwriting in place
  /// so zero orphaned storage accumulates.
  Future<String?> uploadMyAvatarBytes({
    required String peerId,
    required Uint8List bytes,
    String? ownerToken,
  }) async {
    final cleanPeer = peerId.trim();
    if (cleanPeer.isEmpty || bytes.isEmpty) return null;
    try {
      final authUid = await ensureAuthenticated();
      if (authUid == null) return null;
      await _claimOwnershipIfPossible(cleanPeer, ownerToken);
      await ensureProfileRegisteredForAuth(cleanPeer);

      final objectPath = '$cleanPeer.jpg';
      await client.storage.from(avatarBucket).uploadBinary(
            objectPath,
            bytes,
            fileOptions: const FileOptions(
              upsert: true,
              contentType: 'image/jpeg',
              cacheControl: '3600',
            ),
          );

      final baseUrl = client.storage.from(avatarBucket).getPublicUrl(objectPath);
      final cacheBustedUrl = '$baseUrl?v=${DateTime.now().millisecondsSinceEpoch}';
      await ArenaAvatarCache.instance.put(cacheBustedUrl, bytes);
      try {
        await client
            .from('arena_profiles')
            .update({'avatar': cacheBustedUrl})
            .eq('peer_id', cleanPeer);
      } catch (_) {}
      return cacheBustedUrl;
    } catch (e) {
      debugPrint('[Arena Live] Error uploading avatar: $e');
      return null;
    }
  }

  Future<void> deleteMyAvatar(String peerId) async {
    final cleanPeer = peerId.trim();
    if (cleanPeer.isEmpty) return;
    try {
      await ensureAuthenticated();
      await client.storage.from(avatarBucket).remove(['$cleanPeer.jpg']);
    } catch (_) {}
  }

  /// Updates ONLY the boolean Locked In flag via owner_token RPC so companion
  /// Locked In app never steals `arena_profiles.auth_uid` from DayAura.
  Future<bool> syncLockedInFlagViaToken({
    required String peerId,
    required String ownerToken,
    required bool isLockedIn,
  }) async {
    if (peerId.isEmpty || ownerToken.trim().length < 16) return false;
    try {
      await ensureAuthenticated();
      final res = await client.rpc(
        'set_arena_locked_in_flag',
        params: {
          'p_peer_id': peerId,
          'p_owner_token': ownerToken.trim(),
          'p_is_locked_in': isLockedIn,
        },
      );
      return res == true;
    } catch (e) {
      debugPrint('[Arena Live] Token locked-in flag sync error: $e');
      return false;
    }
  }

  /// Updates ONLY the boolean Locked In flag inside `recent_progress`
  /// (never exposing duration) without adding Supabase schema/tables.
  Future<void> syncLockedInFlag({
    required String peerId,
    required bool isLockedIn,
    String? ownerToken,
  }) async {
    if (peerId.isEmpty) return;
    try {
      final authUid = await ensureAuthenticated();
      if (authUid == null) return;
      await _claimOwnershipIfPossible(peerId, ownerToken);
      final row = await client
          .from('arena_profiles')
          .select('recent_progress')
          .eq('peer_id', peerId)
          .maybeSingle();
      if (row == null) return;
      final recentRaw = row['recent_progress'] as List<dynamic>? ?? const [];
      final unpacked = ArenaProgressCodec.unpack(
        recentRaw.map((e) => (e as num).toDouble()).toList(),
      );
      if (unpacked.isLockedIn == isLockedIn) return;
      final nextProgress = ArenaProgressCodec.pack(
        days7: unpacked.days7,
        months12: unpacked.months12,
        years5: unpacked.years5,
        taskCounts4: unpacked.tasks4,
        isLockedIn: isLockedIn,
      );
      await client
          .from('arena_profiles')
          .update({'recent_progress': nextProgress})
          .eq('peer_id', peerId);
    } catch (e) {
      debugPrint('[Arena Live] Error syncing locked-in flag: $e');
    }
  }

  /// Updates ONLY the Arena/Chat activity timestamp on Supabase whenever
  /// a network call is sent from DayAura Arena or Chat (never from Main Routine).
  Future<void> touchArenaActivity(String peerId) async {
    if (peerId.isEmpty) return;
    try {
      final authUid = await ensureAuthenticated();
      if (authUid == null) return;
      await client
          .from('arena_profiles')
          .update({'last_active_at': DateTime.now().toUtc().toIso8601String()})
          .eq('peer_id', peerId);
    } catch (_) {}
  }

  /// Permanently removes this account from Supabase leaderboard & friend requests.
  Future<void> deleteAccountRemote(String myPeerId) async {
    if (myPeerId.isEmpty) return;
    try {
      await ensureProfileRegisteredForAuth(myPeerId);
      await deleteMyAvatar(myPeerId);
      await client
          .from('arena_friend_requests')
          .delete()
          .or('sender_id.eq.$myPeerId,receiver_id.eq.$myPeerId');
      await client
          .from('arena_profiles')
          .delete()
          .eq('peer_id', myPeerId);
      resetOwnershipCache();
    } catch (e) {
      debugPrint('[Arena Live] Error deleting remote profile: $e');
    }
  }

  // -------------------------------------------------------------
  // 2. Fetch Live Leaderboard Peers
  // -------------------------------------------------------------
  Future<List<CommunityPeerUser>> fetchLeaderboardPeers({
    required String categoryId,
    required bool isUniversal,
    required String currentUserId,
  }) async {
    try {
      await ensureAuthenticated();
      touchArenaActivity(currentUserId);
      var query = client.from('arena_profiles').select();
      if (!isUniversal) {
        query = query.eq('category_id', categoryId);
      }
      final data = await query.order('year_seconds', ascending: false).limit(100);
      final List<dynamic> rows = data as List<dynamic>;

      final peers = <CommunityPeerUser>[];
      for (final row in rows) {
        final pId = row['peer_id'] as String;
        if (pId == currentUserId) continue; // Skip myself

        final pNick = row['nickname'] as String? ?? 'Student';
        final pAv = row['avatar'] as String? ?? '🎯';
        final pCat = row['category_id'] as String? ?? categoryId;
        final todaySec = (row['today_seconds'] as num?)?.toInt() ?? 0;
        final sevenDaysSec = (row['seven_days_seconds'] as num?)?.toInt() ?? 0;
        final monthSec = (row['month_seconds'] as num?)?.toInt() ?? 0;
        final yearSec = (row['year_seconds'] as num?)?.toInt() ?? 0;
        final streak = (row['streak_days'] as num?)?.toInt() ?? 1;
        final distractions = (row['distractions_count'] as num?)?.toInt() ?? 0;
        final recentRaw = row['recent_progress'] as List<dynamic>? ?? [];
        final unpacked = ArenaProgressCodec.unpack(
          recentRaw.map((e) => (e as num).toDouble()).toList(),
        );
        final recentList = unpacked.days7;
        final tasks4 = unpacked.tasks4;
        final lastActiveAt = DateTime.tryParse(row['last_active_at']?.toString() ?? '');

        final todayH = todaySec ~/ 3600;
        final todayM = (todaySec % 3600) ~/ 60;
        final todayStr = todayM > 0 ? '${todayH}h ${todayM}m' : '${todayH}h';

        final yearH = yearSec ~/ 3600;
        final yearM = (yearSec % 3600) ~/ 60;

        peers.add(
          CommunityPeerUser(
            peerId: pId,
            nickname: pNick,
            avatar: pAv,
            categoryId: pCat,
            startDate: DateTime.now().subtract(Duration(days: streak + 5)),
            trackedHours: yearH,
            trackedMinutes: yearM,
            elapsedHours: (streak + 5) * 24,
            distractionsCount: distractions,
            lockedInDays: streak ~/ 2 + 1,
            streakDays: streak,
            streakStatus: streak >= 7 ? 'green' : (streak >= 3 ? 'yellow' : 'red'),
            todayTrackedStr: todayStr,
            recentProgressList: recentList.isNotEmpty ? recentList : [60, 70, 75, 80, 85, 90, 85],
            todaySeconds: todaySec,
            sevenDaysSeconds: sevenDaysSec,
            monthSeconds: monthSec,
            yearSeconds: yearSec,
            todayTasksCount: tasks4[0],
            sevenDaysTasksCount: tasks4[1],
            monthTasksCount: tasks4[2],
            yearTasksCount: tasks4[3],
            isLockedIn: unpacked.isLockedIn,
            lastActiveAt: lastActiveAt,
          ),
        );
      }
      return peers;
    } catch (e) {
      debugPrint('[Arena Live] Error fetching leaderboard peers: $e');
      return [];
    }
  }

  // -------------------------------------------------------------
  // 3. Real Friend Requests
  // -------------------------------------------------------------
  Future<bool> sendFriendRequest({
    required String senderId,
    required String receiverId,
  }) async {
    try {
      await ensureProfileRegisteredForAuth(senderId);
      await client.from('arena_friend_requests').upsert({
        'sender_id': senderId,
        'receiver_id': receiverId,
        'status': 'pending',
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
      touchArenaActivity(senderId);
      return true;
    } catch (e) {
      debugPrint('[Arena Live] Error sending friend request: $e');
      return false;
    }
  }

  Future<bool> cancelFriendRequest({
    required String senderId,
    required String receiverId,
  }) async {
    try {
      final local = await CommunityProfileService.instance.loadProfile();
      await ensureProfileRegisteredForAuth(local.peerId);
      await client
          .from('arena_friend_requests')
          .delete()
          .eq('sender_id', senderId)
          .eq('receiver_id', receiverId);
      touchArenaActivity(local.peerId);
      return true;
    } catch (e) {
      debugPrint('[Arena Live] Error cancelling friend request: $e');
      return false;
    }
  }

  Future<bool> acceptFriendRequest({
    required String myId,
    required String senderId,
  }) async {
    try {
      await ensureProfileRegisteredForAuth(myId);
      await client
          .from('arena_friend_requests')
          .update({'status': 'accepted', 'updated_at': DateTime.now().toUtc().toIso8601String()})
          .eq('receiver_id', myId)
          .eq('sender_id', senderId);
      touchArenaActivity(myId);
      return true;
    } catch (e) {
      debugPrint('[Arena Live] Error accepting friend request: $e');
      return false;
    }
  }

  Future<List<String>> fetchPendingReceivedRequests(String myId) async {
    try {
      await ensureProfileRegisteredForAuth(myId);
      final data = await client
          .from('arena_friend_requests')
          .select('sender_id')
          .eq('receiver_id', myId)
          .eq('status', 'pending');
      return (data as List<dynamic>).map((e) => e['sender_id'] as String).toList();
    } catch (e) {
      debugPrint('[Arena Live] Error fetching received requests: $e');
      return [];
    }
  }

  Future<List<String>> fetchPendingSentRequests(String myId) async {
    try {
      await ensureProfileRegisteredForAuth(myId);
      final data = await client
          .from('arena_friend_requests')
          .select('receiver_id')
          .eq('sender_id', myId)
          .eq('status', 'pending');
      return (data as List<dynamic>).map((e) => e['receiver_id'] as String).toList();
    } catch (e) {
      debugPrint('[Arena Live] Error fetching sent requests: $e');
      return [];
    }
  }

  Future<List<String>> fetchAcceptedFriends(String myId) async {
    final snap = await fetchFriendRelationshipSnapshot(myId);
    return snap?.friends ?? [];
  }

  /// Single-query snapshot returning live {friends, received, sent} from Supabase,
  /// or `null` if offline/network error (so callers never wipe local cache offline).
  Future<({List<String> friends, List<String> received, List<String> sent})?>
      fetchFriendRelationshipSnapshot(String myId) async {
    try {
      await ensureProfileRegisteredForAuth(myId);
      final data = await client
          .from('arena_friend_requests')
          .select('sender_id, receiver_id, status')
          .or('sender_id.eq.$myId,receiver_id.eq.$myId');
      final friends = <String>{};
      final received = <String>{};
      final sent = <String>{};

      for (final row in data as List<dynamic>) {
        final sId = row['sender_id'] as String? ?? '';
        final rId = row['receiver_id'] as String? ?? '';
        final status = row['status'] as String? ?? '';
        final other = sId == myId ? rId : sId;
        if (other.isEmpty || other == myId) continue;
        if (status == 'accepted') {
          friends.add(other);
        } else if (status == 'pending') {
          if (rId == myId) {
            received.add(other);
          } else if (sId == myId) {
            sent.add(other);
          }
        }
      }
      // Friends always supersede any stale pending/sent entries in opposite direction
      received.removeAll(friends);
      sent.removeAll(friends);
      return (
        friends: friends.toList(),
        received: received.toList(),
        sent: sent.toList(),
      );
    } catch (e) {
      debugPrint('[Arena Live] Error fetching friend relationship snapshot: $e');
      return null;
    }
  }

  Future<Map<String, Map<String, dynamic>>> fetchProfilesByIds(List<String> peerIds) async {
    if (peerIds.isEmpty) return {};
    try {
      await ensureAuthenticated();
      final data = await client
          .from('arena_profiles')
          .select()
          .inFilter('peer_id', peerIds);
      final map = <String, Map<String, dynamic>>{};
      for (final row in data as List<dynamic>) {
        final pId = row['peer_id'] as String?;
        if (pId != null) {
          map[pId] = row as Map<String, dynamic>;
        }
      }
      return map;
    } catch (e) {
      debugPrint('[Arena Live] Error fetching profiles by IDs: $e');
      return {};
    }
  }

  Future<Map<String, dynamic>?> fetchProfile(String peerId) async {
    try {
      await ensureAuthenticated();
      final data = await client
          .from('arena_profiles')
          .select()
          .eq('peer_id', peerId)
          .maybeSingle();
      return data;
    } catch (e) {
      debugPrint('[Arena Live] Error fetching profile: $e');
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> searchProfiles(String query) async {
    final clean = query.trim().replaceAll('DA-', '').toLowerCase();
    if (clean.isEmpty) return [];
    try {
      await ensureAuthenticated();
      final data = await client
          .from('arena_profiles')
          .select()
          .or('peer_id.ilike.%$clean%,nickname.ilike.%$clean%')
          .limit(10);
      return (data as List<dynamic>).cast<Map<String, dynamic>>();
    } catch (e) {
      debugPrint('[Arena Live] Error searching profiles: $e');
      return [];
    }
  }

  // -------------------------------------------------------------
  // 4. Real-time Messages & Study Circles
  // -------------------------------------------------------------
  static String buildRoomId(String idA, String idB) {
    final sorted = [idA, idB]..sort();
    return 'dm_${sorted[0]}_${sorted[1]}';
  }

  Future<bool> postMessage({
    required String messageId,
    required String roomId,
    required String senderId,
    String? receiverId,
    required String text,
    String? replyToId,
  }) async {
    try {
      await ensureProfileRegisteredForAuth(senderId);
      await client.from('arena_messages').insert({
        'id': messageId,
        'room_id': roomId,
        'sender_id': senderId,
        'receiver_id': receiverId,
        'text': text,
        'reply_to_id': replyToId,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
      touchArenaActivity(senderId);
      return true;
    } catch (e) {
      debugPrint('[Arena Live] Error posting message: $e');
      return false;
    }
  }

  static const String reactionPrefix = '__REACT__|';
  static const String metaFirstPrefix = '__META_FIRST__|';
  static const String histReqPrefix = '__HISTREQ__|';

  static bool isControlMessageText(String text) =>
      text.startsWith(reactionPrefix) ||
      text.startsWith(metaFirstPrefix) ||
      text.startsWith(histReqPrefix);

  static Map<String, dynamic> unwrapBroadcastPayload(Map<String, dynamic> raw) {
    final inner = raw['payload'];
    if (inner is Map) {
      return Map<String, dynamic>.from(inner);
    }
    return raw;
  }

  Future<bool> upsertMessageReaction({
    required String roomId,
    required String targetMessageId,
    required String senderId,
    String? receiverId,
    required List<String> emojis,
  }) async {
    try {
      await ensureProfileRegisteredForAuth(senderId);
      final reactId = 'react_${targetMessageId}_$senderId';
      await client.from('arena_messages').upsert({
        'id': reactId,
        'room_id': roomId,
        'sender_id': senderId,
        'receiver_id': receiverId,
        'text': '$reactionPrefix$targetMessageId|${emojis.join(',')}',
        'reply_to_id': targetMessageId,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
      touchArenaActivity(senderId);
      return true;
    } catch (e) {
      debugPrint('[Arena Live] Error syncing reaction: $e');
      return false;
    }
  }

  /// Structured fetch returning newest 200 messages + all pinned messages,
  /// group genesis first-message metadata, pending history requests, and DM row IDs
  /// eligible for immediate deletion once saved locally.
  Future<({
    List<P2pMessage> messages,
    List<String> dmIncomingRowIds,
    String? groupFirstMessageId,
    DateTime? groupFirstMessageAt,
    Map<String, ({String nickname, DateTime requestedAt})> pendingHistoryRequests,
  })> fetchRoomSyncData(String roomId, {String? myPeerId}) async {
    try {
      if (roomId.startsWith('dm_')) {
        final local = await CommunityProfileService.instance.loadProfile();
        await ensureProfileRegisteredForAuth(local.peerId);
        myPeerId ??= local.peerId;
      } else {
        await ensureAuthenticated();
      }

      // 1. Fetch newest 200 rows in the room (not oldest 200!)
      final recentData = await client
          .from('arena_messages')
          .select()
          .eq('room_id', roomId)
          .order('created_at', ascending: false)
          .limit(200);

      // 2. Also fetch pinned messages, group first-message marker, & active history requests
      final pinnedData = await client
          .from('arena_messages')
          .select()
          .eq('room_id', roomId)
          .eq('is_pinned', true);

      final controlData = await client
          .from('arena_messages')
          .select()
          .eq('room_id', roomId)
          .or('text.like.$metaFirstPrefix%,text.like.$histReqPrefix%');

      final mergedById = <String, Map<String, dynamic>>{};
      for (final source in [recentData, pinnedData, controlData]) {
        for (final raw in (source as List<dynamic>)) {
          final row = Map<String, dynamic>.from(raw as Map);
          final id = row['id'] as String?;
          if (id != null && id.isNotEmpty) {
            mergedById[id] = row;
          }
        }
      }

      final rows = mergedById.values.toList()
        ..sort((a, b) {
          final ta = DateTime.tryParse(a['created_at']?.toString() ?? '') ?? DateTime(1970);
          final tb = DateTime.tryParse(b['created_at']?.toString() ?? '') ?? DateTime(1970);
          return ta.compareTo(tb);
        });

      final byId = <String, Map<String, dynamic>>{};
      final messageRows = <Map<String, dynamic>>[];
      final reactionsByMsg = <String, Map<String, List<String>>>{};
      final dmIncomingIds = <String>[];
      String? groupFirstMsgId;
      DateTime? groupFirstAt;
      final pendingReqs = <String, ({String nickname, DateTime requestedAt})>{};

      for (final r in rows) {
        final id = r['id'] as String? ?? '';
        final text = r['text'] as String? ?? '';
        final sId = r['sender_id'] as String? ?? '';

        if (text.startsWith(metaFirstPrefix)) {
          final parts = text.split('|');
          if (parts.length >= 2 && parts[1].trim().isNotEmpty) {
            groupFirstMsgId = parts[1].trim();
            if (parts.length >= 3) {
              groupFirstAt = DateTime.tryParse(parts[2].trim());
            }
          }
          continue;
        }

        if (text.startsWith(histReqPrefix)) {
          final parts = text.split('|');
          if (parts.length >= 3) {
            final reqId = parts[1].trim();
            final reqNick = parts[2].trim().isEmpty ? 'Member' : parts[2].trim();
            final reqAt = parts.length >= 4
                ? (DateTime.tryParse(parts[3].trim()) ?? DateTime.now())
                : DateTime.now();
            if (reqId.isNotEmpty) {
              pendingReqs[reqId] = (nickname: reqNick, requestedAt: reqAt);
            }
          }
          continue;
        }

        if (text.startsWith(reactionPrefix)) {
          final parts = text.split('|');
          if (parts.length >= 2) {
            final targetId = parts[1];
            final emojis = parts.length >= 3 && parts[2].trim().isNotEmpty
                ? parts[2].split(',').where((e) => e.trim().isNotEmpty).toList()
                : <String>[];
            if (targetId.isNotEmpty && sId.isNotEmpty) {
              reactionsByMsg.putIfAbsent(targetId, () => {});
              if (emojis.isEmpty) {
                reactionsByMsg[targetId]!.remove(sId);
              } else {
                reactionsByMsg[targetId]![sId] = emojis;
              }
            }
          }
          if (roomId.startsWith('dm_') && myPeerId != null && sId.isNotEmpty && sId != myPeerId && id.isNotEmpty) {
            dmIncomingIds.add(id);
          }
          continue;
        }

        if (id.isNotEmpty) byId[id] = r;
        messageRows.add(r);
        if (roomId.startsWith('dm_') && myPeerId != null && sId.isNotEmpty && sId != myPeerId && id.isNotEmpty) {
          dmIncomingIds.add(id);
        }
      }

      final messages = messageRows.map((r) {
        final id = r['id'] as String;
        final replyId = r['reply_to_id'] as String?;
        final parentRow = replyId != null ? byId[replyId] : null;
        final userReactMap = reactionsByMsg[id] ?? const <String, List<String>>{};
        final combinedReactions = <String>[];
        for (final list in userReactMap.values) {
          for (final em in list) {
            if (!combinedReactions.contains(em)) {
              combinedReactions.add(em);
            }
          }
        }
        return P2pMessage(
          id: id,
          senderId: r['sender_id'] as String,
          text: r['text'] as String,
          timestamp: DateTime.tryParse(r['created_at']?.toString() ?? '') ?? DateTime.now(),
          isMe: false, // Computed at render time
          replyToId: replyId,
          replyToText: parentRow?['text'] as String?,
          replyToSender: parentRow?['sender_id'] as String?,
          isPinned: r['is_pinned'] as bool? ?? false,
          reactions: combinedReactions,
          userReactions: userReactMap,
        );
      }).toList();

      return (
        messages: messages,
        dmIncomingRowIds: dmIncomingIds,
        groupFirstMessageId: groupFirstMsgId,
        groupFirstMessageAt: groupFirstAt,
        pendingHistoryRequests: pendingReqs,
      );
    } catch (e) {
      debugPrint('[Arena Live] Error fetching room sync data: $e');
      return (
        messages: <P2pMessage>[],
        dmIncomingRowIds: <String>[],
        groupFirstMessageId: null,
        groupFirstMessageAt: null,
        pendingHistoryRequests: <String, ({String nickname, DateTime requestedAt})>{},
      );
    }
  }

  Future<List<P2pMessage>> fetchMessages(String roomId) async {
    final res = await fetchRoomSyncData(roomId);
    return res.messages;
  }

  /// Deletes received DM messages & DM reaction rows from Supabase once saved locally.
  Future<void> deleteReceivedDirectMessages(String myPeerId, List<String> rowIds) async {
    final clean = rowIds.where((id) => id.trim().isNotEmpty).toSet().toList();
    if (clean.isEmpty || myPeerId.isEmpty) return;
    try {
      await ensureProfileRegisteredForAuth(myPeerId);
      for (int i = 0; i < clean.length; i += 40) {
        final chunk = clean.sublist(i, (i + 40).clamp(0, clean.length));
        await client
            .from('arena_messages')
            .delete()
            .inFilter('id', chunk)
            .neq('sender_id', myPeerId);
      }
    } catch (e) {
      debugPrint('[Arena Live] Error clearing delivered DMs: $e');
    }
  }

  Future<bool> setMessagePinned({
    required String messageId,
    required bool isPinned,
  }) async {
    try {
      await ensureAuthenticated();
      await client.rpc(
        'set_arena_message_pinned',
        params: {
          'p_message_id': messageId,
          'p_is_pinned': isPinned,
        },
      );
      return true;
    } catch (e) {
      debugPrint('[Arena Live] Error syncing pin state: $e');
      return false;
    }
  }

  Future<void> ensureGroupFirstMessageMeta({
    required String groupId,
    required String senderId,
    required String firstMsgId,
    required DateTime firstAt,
  }) async {
    if (!groupId.startsWith('group_') || firstMsgId.isEmpty) return;
    try {
      await ensureProfileRegisteredForAuth(senderId);
      final metaId = 'meta_first_$groupId';
      await client.from('arena_messages').insert({
        'id': metaId,
        'room_id': groupId,
        'sender_id': senderId,
        'receiver_id': null,
        'text': '$metaFirstPrefix$firstMsgId|${firstAt.toUtc().toIso8601String()}',
        'created_at': firstAt.toUtc().toIso8601String(),
      });
    } catch (_) {
      // Conflict means earliest group genesis marker already exists — preserve it.
    }
  }

  Future<bool> sendGroupHistoryRequest({
    required String groupId,
    required String requesterId,
    required String requesterNickname,
    RealtimeChannel? liveChannel,
  }) async {
    try {
      await ensureProfileRegisteredForAuth(requesterId);
      final reqRowId = 'histreq_${groupId}_$requesterId';
      final nowIso = DateTime.now().toUtc().toIso8601String();
      await client.from('arena_messages').upsert({
        'id': reqRowId,
        'room_id': groupId,
        'sender_id': requesterId,
        'receiver_id': null,
        'text': '$histReqPrefix$requesterId|$requesterNickname|$nowIso',
        'created_at': nowIso,
      });
      await liveChannel?.sendBroadcastMessage(
        event: 'history_request',
        payload: {
          'requesterId': requesterId,
          'nickname': requesterNickname,
          'requestedAt': nowIso,
        },
      );
      return true;
    } catch (e) {
      debugPrint('[Arena Live] Error sending history request: $e');
      return false;
    }
  }

  Future<void> claimAndClearHistoryRequests({
    required String groupId,
    required List<String> requesterIds,
    required String byPeerId,
    required String byNickname,
    RealtimeChannel? liveChannel,
  }) async {
    if (requesterIds.isEmpty) return;
    try {
      await ensureAuthenticated();
      final rowIds = requesterIds.map((id) => 'histreq_${groupId}_$id').toList();
      await client.from('arena_messages').delete().inFilter('id', rowIds);
      await liveChannel?.sendBroadcastMessage(
        event: 'history_claimed',
        payload: {
          'claimedBy': byPeerId,
          'claimedName': byNickname,
          'requesterIds': requesterIds,
        },
      );
    } catch (e) {
      debugPrint('[Arena Live] Error claiming history requests: $e');
    }
  }

  Future<Map<String, dynamic>?> fetchMessageById(String msgId) async {
    try {
      final local = await CommunityProfileService.instance.loadProfile();
      await ensureProfileRegisteredForAuth(local.peerId);
      return await client
          .from('arena_messages')
          .select()
          .eq('id', msgId)
          .maybeSingle();
    } catch (e) {
      debugPrint('[Arena Live] Error fetching message by id: $e');
      return null;
    }
  }

  /// Fetches all incoming 1-on-1 direct messages sent to [myPeerId] (for Message Requests & chat previews).
  Future<List<Map<String, dynamic>>> fetchIncomingDirectMessages(String myPeerId) async {
    try {
      await ensureProfileRegisteredForAuth(myPeerId);
      final data = await client
          .from('arena_messages')
          .select()
          .eq('receiver_id', myPeerId)
          .not('text', 'like', '$reactionPrefix%')
          .not('text', 'like', '$metaFirstPrefix%')
          .not('text', 'like', '$histReqPrefix%')
          .order('created_at', ascending: false)
          .limit(120);
      return (data as List<dynamic>).cast<Map<String, dynamic>>();
    } catch (e) {
      debugPrint('[Arena Live] Error fetching incoming DMs: $e');
      return [];
    }
  }

  /// Fetches the latest message in a DM or group room to sort active chats newest-first.
  Future<Map<String, dynamic>?> fetchLatestRoomMessage(String roomId) async {
    try {
      if (roomId.startsWith('dm_')) {
        final local = await CommunityProfileService.instance.loadProfile();
        await ensureProfileRegisteredForAuth(local.peerId);
      } else {
        await ensureAuthenticated();
      }
      final data = await client
          .from('arena_messages')
          .select()
          .eq('room_id', roomId)
          .not('text', 'like', '$reactionPrefix%')
          .not('text', 'like', '$metaFirstPrefix%')
          .not('text', 'like', '$histReqPrefix%')
          .order('created_at', ascending: false)
          .limit(1);
      final list = data as List<dynamic>;
      if (list.isNotEmpty) return Map<String, dynamic>.from(list.first as Map);
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Fetches distinct member peerIds participating in a Study Circle room.
  Future<List<String>> fetchRoomParticipantIds(String roomId) async {
    try {
      await ensureAuthenticated();
      final data = await client
          .from('arena_messages')
          .select('sender_id, text')
          .eq('room_id', roomId);
      final set = <String>{};
      for (final row in data as List<dynamic>) {
        final text = row['text'] as String? ?? '';
        if (text.startsWith(metaFirstPrefix) || text.startsWith(histReqPrefix)) continue;
        final sid = row['sender_id'] as String?;
        if (sid != null && sid.isNotEmpty && sid != 'system') {
          set.add(sid);
        }
      }
      return set.toList();
    } catch (e) {
      debugPrint('[Arena Live] Error fetching room participants: $e');
      return [];
    }
  }

  /// Records a group join event in the room so member count & member list sync cleanly.
  Future<void> announceGroupJoin({
    required String groupId,
    required String peerId,
    required String nickname,
  }) async {
    try {
      await ensureProfileRegisteredForAuth(peerId);
      final joinId = 'join_${groupId}_$peerId';
      await client.from('arena_messages').upsert({
        'id': joinId,
        'room_id': groupId,
        'sender_id': peerId,
        'receiver_id': null,
        'text': '👋 $nickname joined the study circle!',
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
      touchArenaActivity(peerId);
    } catch (_) {}
  }

  RealtimeChannel subscribeToRoom(
    String roomId,
    void Function(Map<String, dynamic> payload) onEvent, {
    void Function(Map<String, dynamic> oldRecord)? onDeleteEvent,
    void Function(Map<String, dynamic> payload)? onHistoryRequest,
    void Function(Map<String, dynamic> payload)? onHistoryClaimed,
    void Function(Map<String, dynamic> payload)? onHistoryChunk,
    void Function(Set<String> onlinePeerIds)? onPresenceChanged,
    String? trackPeerId,
  }) {
    final channel = client.channel('room:$roomId');
    final filter = PostgresChangeFilter(
      type: PostgresChangeFilterType.eq,
      column: 'room_id',
      value: roomId,
    );
    channel
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'arena_messages',
          filter: filter,
          callback: (payload) => onEvent(payload.newRecord),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'arena_messages',
          filter: filter,
          callback: (payload) => onEvent(payload.newRecord),
        );
    if (onDeleteEvent != null) {
      channel.onPostgresChanges(
        event: PostgresChangeEvent.delete,
        schema: 'public',
        table: 'arena_messages',
        filter: filter,
        callback: (payload) => onDeleteEvent(payload.oldRecord),
      );
    }
    if (onHistoryRequest != null) {
      channel.onBroadcast(
        event: 'history_request',
        callback: (payload) => onHistoryRequest(unwrapBroadcastPayload(payload)),
      );
    }
    if (onHistoryClaimed != null) {
      channel.onBroadcast(
        event: 'history_claimed',
        callback: (payload) => onHistoryClaimed(unwrapBroadcastPayload(payload)),
      );
    }
    if (onHistoryChunk != null) {
      channel.onBroadcast(
        event: 'history_chunk',
        callback: (payload) => onHistoryChunk(unwrapBroadcastPayload(payload)),
      );
    }
    if (onPresenceChanged != null) {
      channel.onPresenceSync((_) {
        final online = <String>{};
        for (final entry in channel.presenceState()) {
          for (final p in entry.presences) {
            final pid = p.payload['peer_id']?.toString();
            if (pid != null && pid.isNotEmpty) {
              online.add(pid);
            }
          }
        }
        onPresenceChanged(online);
      });
    }
    channel.subscribe((status, error) {
      if (status == RealtimeSubscribeStatus.subscribed &&
          trackPeerId != null &&
          trackPeerId.isNotEmpty) {
        unawaited(channel.track({'peer_id': trackPeerId}));
      }
    });
    return channel;
  }

  // -------------------------------------------------------------
  // 5. Offline Persistent Caching (Local-First Architecture)
  // -------------------------------------------------------------
  Future<File> _getPeersCacheFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/arena_peers_cache.json');
  }

  Future<List<CommunityPeerUser>> loadCachedPeers() async {
    try {
      final file = await _getPeersCacheFile();
      if (await file.exists()) {
        final content = await file.readAsString();
        final list = jsonDecode(content) as List<dynamic>;
        return list
            .map((e) => CommunityPeerUser.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      }
    } catch (e) {
      debugPrint('[Arena Live] Error loading cached peers: $e');
    }
    return [];
  }

  Future<void> saveCachedPeers(List<CommunityPeerUser> peers) async {
    try {
      final file = await _getPeersCacheFile();
      final existing = await loadCachedPeers();
      final map = <String, CommunityPeerUser>{};
      for (final p in existing) {
        map[p.peerId] = p;
      }
      for (final p in peers) {
        map[p.peerId] = p;
      }
      final jsonList = map.values.map((p) => p.toJson()).toList();
      await file.writeAsString(jsonEncode(jsonList), flush: true);
    } catch (e) {
      debugPrint('[Arena Live] Error saving cached peers: $e');
    }
  }

  Future<void> replaceCachedPeers(List<CommunityPeerUser> peers) async {
    try {
      final file = await _getPeersCacheFile();
      final jsonList = peers.map((p) => p.toJson()).toList();
      await file.writeAsString(jsonEncode(jsonList), flush: true);
    } catch (e) {
      debugPrint('[Arena Live] Error replacing cached peers: $e');
    }
  }

  Future<List<String>> fetchAllActiveCategories() async {
    try {
      await ensureAuthenticated();
      final data = await client.from('arena_profiles').select('category_id');
      final set = <String>{};
      for (final row in data as List<dynamic>) {
        final cat = row['category_id'] as String?;
        if (cat != null && cat.trim().isNotEmpty && cat != 'Universal') {
          set.add(cat.trim());
        }
      }
      return set.toList();
    } catch (e) {
      debugPrint('[Arena Live] Error fetching active categories: $e');
      return [];
    }
  }
}
