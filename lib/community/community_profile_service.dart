import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

class CommunityProfile {
  final String peerId;
  final String nickname;
  final String avatar;
  final String categoryId;
  final bool onboardingDone;
  final bool privacyHideTasks;
  final bool privacyHideJournal;
  final List<String> friends;
  final List<String> friendRequests;
  final List<String> sentFriendRequests;
  final List<String> messageRequests;
  final List<String> blockedUsers;
  final List<String> mutedUsers;
  final DateTime createdAt;
  final String ownerToken;

  String get displayUserId => 'DA-${peerId.replaceAll('peer_', '').toUpperCase()}';

  const CommunityProfile({
    required this.peerId,
    required this.nickname,
    required this.avatar,
    required this.categoryId,
    this.onboardingDone = false,
    this.privacyHideTasks = true,
    this.privacyHideJournal = true,
    this.friends = const [],
    this.friendRequests = const [],
    this.sentFriendRequests = const [],
    this.messageRequests = const [],
    this.blockedUsers = const [],
    this.mutedUsers = const [],
    required this.createdAt,
    this.ownerToken = '',
  });

  CommunityProfile copyWith({
    String? peerId,
    String? nickname,
    String? avatar,
    String? categoryId,
    bool? onboardingDone,
    bool? privacyHideTasks,
    bool? privacyHideJournal,
    List<String>? friends,
    List<String>? friendRequests,
    List<String>? sentFriendRequests,
    List<String>? messageRequests,
    List<String>? blockedUsers,
    List<String>? mutedUsers,
    DateTime? createdAt,
    String? ownerToken,
  }) {
    return CommunityProfile(
      peerId: peerId ?? this.peerId,
      nickname: nickname ?? this.nickname,
      avatar: avatar ?? this.avatar,
      categoryId: categoryId ?? this.categoryId,
      onboardingDone: onboardingDone ?? this.onboardingDone,
      privacyHideTasks: privacyHideTasks ?? this.privacyHideTasks,
      privacyHideJournal: privacyHideJournal ?? this.privacyHideJournal,
      friends: friends ?? this.friends,
      friendRequests: friendRequests ?? this.friendRequests,
      sentFriendRequests: sentFriendRequests ?? this.sentFriendRequests,
      messageRequests: messageRequests ?? this.messageRequests,
      blockedUsers: blockedUsers ?? this.blockedUsers,
      mutedUsers: mutedUsers ?? this.mutedUsers,
      createdAt: createdAt ?? this.createdAt,
      ownerToken: ownerToken ?? this.ownerToken,
    );
  }

  Map<String, dynamic> toJson() => {
        'peerId': peerId,
        'nickname': nickname,
        'avatar': avatar,
        'categoryId': categoryId,
        'onboardingDone': onboardingDone,
        'privacyHideTasks': privacyHideTasks,
        'privacyHideJournal': privacyHideJournal,
        'friends': friends,
        'friendRequests': friendRequests,
        'sentFriendRequests': sentFriendRequests,
        'messageRequests': messageRequests,
        'blockedUsers': blockedUsers,
        'mutedUsers': mutedUsers,
        'createdAt': createdAt.toIso8601String(),
        if (ownerToken.isNotEmpty) 'ownerToken': ownerToken,
      };

  factory CommunityProfile.fromJson(Map<String, dynamic> json) {
    return CommunityProfile(
      peerId: json['peerId'] as String? ?? _generateRandomPeerId(),
      nickname: json['nickname'] as String? ?? 'FocusWarrior_${100 + math.Random().nextInt(900)}',
      avatar: json['avatar'] as String? ?? '🎯',
      categoryId: json['categoryId'] as String? ?? 'HSC-27',
      onboardingDone: json['onboardingDone'] as bool? ?? false,
      privacyHideTasks: json['privacyHideTasks'] as bool? ?? true,
      privacyHideJournal: json['privacyHideJournal'] as bool? ?? true,
      friends: (json['friends'] as List?)?.map((e) => e.toString()).toList() ?? [],
      friendRequests: (json['friendRequests'] as List?)?.map((e) => e.toString()).toList() ?? [],
      sentFriendRequests: (json['sentFriendRequests'] as List?)?.map((e) => e.toString()).toList() ?? [],
      messageRequests: (json['messageRequests'] as List?)?.map((e) => e.toString()).toList() ?? [],
      blockedUsers: (json['blockedUsers'] as List?)?.map((e) => e.toString()).toList() ?? [],
      mutedUsers: (json['mutedUsers'] as List?)?.map((e) => e.toString()).toList() ?? [],
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ?? DateTime.now(),
      ownerToken: (json['ownerToken'] as String?)?.trim() ?? '',
    );
  }

  static String generateOwnerToken() {
    final rand = math.Random.secure();
    const hex = '0123456789abcdef';
    return List.generate(32, (_) => hex[rand.nextInt(hex.length)]).join();
  }

  static String _generateRandomPeerId() {
    final rand = math.Random();
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return List.generate(12, (_) => chars[rand.nextInt(chars.length)]).join();
  }
}

class CommunityProfileService {
  static CommunityProfileService? _instance;
  static CommunityProfileService get instance =>
      _instance ??= CommunityProfileService._();

  CommunityProfileService._();

  CommunityProfile? _currentProfile;

  void resetMemoryCache() {
    _currentProfile = null;
  }

  /// Completely wipes local Arena identity, groups, caches & chat logs on this phone
  /// while leaving main DayAura routine tasks/history untouched.
  Future<void> deleteLocalArenaData() async {
    _currentProfile = null;
    _ownDisciplineProgress = const [];
    try {
      final dir = await getApplicationDocumentsDirectory();
      final filesToDelete = [
        'dayaura_community_profile.json',
        'dayaura_joined_groups.json',
        'arena_peers_cache.json',
        'profiles_cache.json',
        'custom_categories.json',
      ];
      for (final name in filesToDelete) {
        final f = File('${dir.path}/$name');
        if (await f.exists()) await f.delete();
      }
      final chatDir = Directory('${dir.path}/dayaura_p2p_chats');
      if (await chatDir.exists()) {
        await chatDir.delete(recursive: true);
      }
    } catch (e) {
      debugPrint('Error deleting local Arena data: $e');
    }
  }

  Future<File> _getProfileFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/dayaura_community_profile.json');
  }

  Future<CommunityProfile> loadProfile() async {
    if (_currentProfile != null) {
      if (_currentProfile!.ownerToken.isEmpty) {
        final patched = _currentProfile!.copyWith(
          ownerToken: CommunityProfile.generateOwnerToken(),
        );
        await saveProfile(patched);
        return patched;
      }
      return _currentProfile!;
    }
    try {
      final file = await _getProfileFile();
      if (await file.exists()) {
        final content = await file.readAsString();
        final map = jsonDecode(content) as Map<String, dynamic>;
        var loaded = CommunityProfile.fromJson(map);
        if (loaded.ownerToken.isEmpty) {
          loaded = loaded.copyWith(
            ownerToken: CommunityProfile.generateOwnerToken(),
          );
          await saveProfile(loaded);
          return loaded;
        }
        _currentProfile = loaded;
        return _currentProfile!;
      }
    } catch (e) {
      debugPrint('Error loading community profile: $e');
    }

    final newProfile = CommunityProfile(
      peerId: CommunityProfile._generateRandomPeerId(),
      nickname: 'FocusWarrior_${100 + math.Random().nextInt(900)}',
      avatar: '🎯',
      categoryId: 'HSC-27',
      onboardingDone: false,
      createdAt: DateTime.now(),
      ownerToken: CommunityProfile.generateOwnerToken(),
    );
    await saveProfile(newProfile);
    return newProfile;
  }

  Future<void> saveProfile(CommunityProfile profile) async {
    _currentProfile = profile;
    try {
      final file = await _getProfileFile();
      await file.writeAsString(jsonEncode(profile.toJson()), flush: true);
    } catch (e) {
      debugPrint('Error saving community profile: $e');
    }
  }

  Future<void> updateCategory(String categoryId) async {
    final current = await loadProfile();
    final updated = current.copyWith(categoryId: categoryId);
    await saveProfile(updated);
  }

  Future<void> updateNicknameAndAvatar(String nickname, String avatar) async {
    final current = await loadProfile();
    final updated = current.copyWith(
      nickname: nickname.trim().isEmpty ? current.nickname : nickname.trim(),
      avatar: avatar.trim().isEmpty ? current.avatar : avatar.trim(),
    );
    await saveProfile(updated);
  }

  Future<void> completeOnboarding(String categoryId, {String? nickname}) async {
    final current = await loadProfile();
    final updated = current.copyWith(
      categoryId: categoryId,
      onboardingDone: true,
      nickname: (nickname != null && nickname.trim().isNotEmpty)
          ? nickname.trim()
          : current.nickname,
    );
    await saveProfile(updated);
  }

  Future<void> sendFriendRequest(String peerId) async {
    final current = await loadProfile();
    if (!current.sentFriendRequests.contains(peerId) && !current.friends.contains(peerId)) {
      final newSent = List<String>.from(current.sentFriendRequests)..add(peerId);
      await saveProfile(current.copyWith(sentFriendRequests: newSent));
    }
  }

  Future<void> cancelSentFriendRequest(String peerId) async {
    final current = await loadProfile();
    final newSent = List<String>.from(current.sentFriendRequests)..remove(peerId);
    await saveProfile(current.copyWith(sentFriendRequests: newSent));
  }

  Future<bool> isFriendRequestSent(String peerId) async {
    final current = await loadProfile();
    return current.sentFriendRequests.contains(peerId);
  }

  Future<void> addFriend(String peerId) async {
    final current = await loadProfile();
    if (!current.friends.contains(peerId)) {
      final newFriends = List<String>.from(current.friends)..add(peerId);
      final newRequests = List<String>.from(current.friendRequests)..remove(peerId);
      final newSent = List<String>.from(current.sentFriendRequests)..remove(peerId);
      await saveProfile(current.copyWith(
        friends: newFriends,
        friendRequests: newRequests,
        sentFriendRequests: newSent,
      ));
    }
  }

  Future<void> removeFriend(String peerId) async {
    final current = await loadProfile();
    final newFriends = List<String>.from(current.friends)..remove(peerId);
    await saveProfile(current.copyWith(friends: newFriends));
  }

  Future<void> addMessageRequest(String peerId) async {
    final current = await loadProfile();
    if (!current.messageRequests.contains(peerId)) {
      final newRequests = List<String>.from(current.messageRequests)..add(peerId);
      await saveProfile(current.copyWith(messageRequests: newRequests));
    }
  }

  Future<void> removeMessageRequest(String peerId) async {
    final current = await loadProfile();
    final newRequests = List<String>.from(current.messageRequests)..remove(peerId);
    await saveProfile(current.copyWith(messageRequests: newRequests));
  }

  Future<void> blockUser(String peerId) async {
    final current = await loadProfile();
    if (!current.blockedUsers.contains(peerId)) {
      final newBlocked = List<String>.from(current.blockedUsers)..add(peerId);
      final newFriends = List<String>.from(current.friends)..remove(peerId);
      await saveProfile(current.copyWith(
        blockedUsers: newBlocked,
        friends: newFriends,
      ));
    }
  }

  Future<void> unblockUser(String peerId) async {
    final current = await loadProfile();
    final newBlocked = List<String>.from(current.blockedUsers)..remove(peerId);
    await saveProfile(current.copyWith(blockedUsers: newBlocked));
  }

  Future<void> muteUser(String peerId) async {
    final current = await loadProfile();
    if (!current.mutedUsers.contains(peerId)) {
      final newMuted = List<String>.from(current.mutedUsers)..add(peerId);
      await saveProfile(current.copyWith(mutedUsers: newMuted));
    }
  }

  Future<void> unmuteUser(String peerId) async {
    final current = await loadProfile();
    final newMuted = List<String>.from(current.mutedUsers)..remove(peerId);
    await saveProfile(current.copyWith(mutedUsers: newMuted));
  }

  Future<bool> isUserBlocked(String peerId) async {
    final current = await loadProfile();
    return current.blockedUsers.contains(peerId);
  }

  Future<bool> isUserMuted(String peerId) async {
    final current = await loadProfile();
    return current.mutedUsers.contains(peerId);
  }

  List<double> _ownDisciplineProgress = const [];
  List<double> get ownDisciplineProgress => _ownDisciplineProgress;

  Future<void> syncLiveProgress(double livePct, List<double> recent7Days) async {
    _ownDisciplineProgress = List<double>.from(recent7Days);
    debugPrint('[DayAura Live Sync] Discipline updated to ${livePct.toStringAsFixed(1)}%. Syncing live candle to server: $_ownDisciplineProgress');
  }

  // -------------------------------------------------------------
  // Group Persistence & Cryptography
  // -------------------------------------------------------------
  Future<File> _getJoinedGroupsFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/dayaura_joined_groups.json');
  }

  Future<List<Map<String, dynamic>>> getJoinedGroups() async {
    try {
      final file = await _getJoinedGroupsFile();
      if (await file.exists()) {
        final content = await file.readAsString();
        final list = jsonDecode(content) as List<dynamic>;
        return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
    } catch (e) {
      debugPrint('Error loading joined groups: $e');
    }
    return [];
  }

  Future<void> saveJoinedGroup(Map<String, dynamic> group) async {
    try {
      final groups = await getJoinedGroups();
      final gid = group['gid'] as String? ?? group['peerId'] as String? ?? '';
      groups.removeWhere((g) => (g['gid'] ?? g['peerId']) == gid);
      groups.insert(0, group);
      final file = await _getJoinedGroupsFile();
      await file.writeAsString(jsonEncode(groups), flush: true);
    } catch (e) {
      debugPrint('Error saving joined group: $e');
    }
  }

  Future<void> removeJoinedGroup(String groupId) async {
    try {
      final groups = await getJoinedGroups();
      groups.removeWhere((g) => (g['gid'] ?? g['peerId']) == groupId);
      final file = await _getJoinedGroupsFile();
      await file.writeAsString(jsonEncode(groups), flush: true);
    } catch (e) {
      debugPrint('Error removing joined group: $e');
    }
  }

  static String encryptGroupLink({
    required String groupId,
    required String name,
    required String avatar,
    required String category,
    required String creatorId,
  }) {
    final payload = {
      'gid': groupId,
      'name': name,
      'avatar': avatar,
      'cat': category,
      'creator': creatorId,
      't': DateTime.now().millisecondsSinceEpoch,
    };
    final jsonStr = jsonEncode(payload);
    final bytes = utf8.encode(jsonStr);
    const key = [0x44, 0x61, 0x79, 0x41, 0x75, 0x72, 0x61, 0x5F, 0x47, 0x72, 0x6F, 0x75, 0x70];
    final encrypted = List<int>.generate(bytes.length, (i) => bytes[i] ^ key[i % key.length]);
    final token = base64UrlEncode(encrypted);
    return 'dayaura://group/$token';
  }

  static Map<String, dynamic>? decryptGroupLink(String rawInput) {
    try {
      String token = rawInput.trim();
      const prefix = 'dayaura://group/';
      final lower = token.toLowerCase();
      if (lower.contains(prefix)) {
        final idx = lower.indexOf(prefix);
        token = token.substring(idx + prefix.length).trim();
      }
      final encrypted = base64Url.decode(token);
      const key = [0x44, 0x61, 0x79, 0x41, 0x75, 0x72, 0x61, 0x5F, 0x47, 0x72, 0x6F, 0x75, 0x70];
      final decrypted = List<int>.generate(encrypted.length, (i) => encrypted[i] ^ key[i % key.length]);
      final jsonStr = utf8.decode(decrypted);
      final map = jsonDecode(jsonStr);
      if (map is Map<String, dynamic> && map['gid'] != null && map['name'] != null) {
        return map;
      }
    } catch (e) {
      debugPrint('Failed to decrypt group link: $e');
    }
    return null;
  }
}
