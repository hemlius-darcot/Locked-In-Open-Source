import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../distraction_service.dart';
import 'arena_theme.dart';
import 'arena_owner_config.dart';
import 'community_categories.dart';
import 'community_profile_service.dart';
import 'ai_onboarding_dialog.dart';
import 'horizontal_swipe_region.dart';
import 'study_inbox_screen.dart';
import 'peer_profile_screen.dart';
import 'arena_live_service.dart';

class CommunityPeerUser {
  final String peerId;
  final String nickname;
  final String avatar;
  final String categoryId;
  final DateTime startDate;
  final int trackedHours;
  final int trackedMinutes;
  final int elapsedHours;
  final int distractionsCount;
  final int lockedInDays;
  final int streakDays;
  final String streakStatus; // 'green', 'yellow', 'red'
  final String todayTrackedStr;
  final List<double> recentProgressList; // For rendering visual mini-candles
  final int todaySeconds;
  final int sevenDaysSeconds;
  final int monthSeconds;
  final int yearSeconds;
  final int todayTasksCount;
  final int sevenDaysTasksCount;
  final int monthTasksCount;
  final int yearTasksCount;
  final bool isLockedIn;
  final DateTime? lastActiveAt;

  const CommunityPeerUser({
    required this.peerId,
    required this.nickname,
    required this.avatar,
    required this.categoryId,
    required this.startDate,
    required this.trackedHours,
    required this.trackedMinutes,
    required this.elapsedHours,
    required this.distractionsCount,
    required this.lockedInDays,
    required this.streakDays,
    required this.streakStatus,
    required this.todayTrackedStr,
    required this.recentProgressList,
    required this.todaySeconds,
    required this.sevenDaysSeconds,
    required this.monthSeconds,
    required this.yearSeconds,
    this.todayTasksCount = 0,
    this.sevenDaysTasksCount = 0,
    this.monthTasksCount = 0,
    this.yearTasksCount = 0,
    this.isLockedIn = false,
    this.lastActiveAt,
  });

  int secondsFor(String timeframe) {
    switch (timeframe) {
      case 'Today':
        return todaySeconds;
      case '7 Days':
        return sevenDaysSeconds;
      case '1 Month':
        return monthSeconds;
      case '1 Year':
      default:
        return yearSeconds;
    }
  }

  int tasksCountFor(String timeframe) {
    switch (timeframe) {
      case 'Today':
        return todayTasksCount;
      case '7 Days':
        return sevenDaysTasksCount;
      case '1 Month':
        return monthTasksCount;
      case '1 Year':
      default:
        return yearTasksCount;
    }
  }

  /// Bucket used to group peers with equal displayed progress before
  /// applying completed task + subtask tie-breaking.
  int progressBucketFor(String timeframe) {
    if (timeframe == 'Today') {
      return (todaySeconds / 86400.0 * 100.0).round().clamp(0, 100);
    }
    return secondsFor(timeframe) ~/ 3600;
  }

  String formattedFor(String timeframe) {
    final secs = secondsFor(timeframe);
    final h = secs ~/ 3600;
    final m = (secs % 3600) ~/ 60;
    if (timeframe == '1 Year') {
      return '${trackedHours}h, ${trackedMinutes}min / ${elapsedHours}h';
    }
    if (h > 0 && m > 0) return '${h}h ${m}m';
    if (h > 0) return '${h}h';
    return '${m}m';
  }

  String get trackedDisplay => '${trackedHours}h, ${trackedMinutes}min / ${elapsedHours}h';

  Map<String, dynamic> toJson() => {
        'peerId': peerId,
        'nickname': nickname,
        'avatar': avatar,
        'categoryId': categoryId,
        'startDate': startDate.toIso8601String(),
        'trackedHours': trackedHours,
        'trackedMinutes': trackedMinutes,
        'elapsedHours': elapsedHours,
        'distractionsCount': distractionsCount,
        'lockedInDays': lockedInDays,
        'streakDays': streakDays,
        'streakStatus': streakStatus,
        'todayTrackedStr': todayTrackedStr,
        'recentProgressList': recentProgressList,
        'todaySeconds': todaySeconds,
        'sevenDaysSeconds': sevenDaysSeconds,
        'monthSeconds': monthSeconds,
        'yearSeconds': yearSeconds,
        'todayTasksCount': todayTasksCount,
        'sevenDaysTasksCount': sevenDaysTasksCount,
        'monthTasksCount': monthTasksCount,
        'yearTasksCount': yearTasksCount,
        'isLockedIn': isLockedIn,
        if (lastActiveAt != null) 'lastActiveAt': lastActiveAt!.toIso8601String(),
      };

  factory CommunityPeerUser.fromJson(Map<String, dynamic> json) => CommunityPeerUser(
        peerId: json['peerId'] as String? ?? '',
        nickname: json['nickname'] as String? ?? 'Student',
        avatar: json['avatar'] as String? ?? '🎯',
        categoryId: json['categoryId'] as String? ?? 'Universal',
        startDate: DateTime.tryParse(json['startDate']?.toString() ?? '') ?? DateTime.now(),
        trackedHours: (json['trackedHours'] as num?)?.toInt() ?? 0,
        trackedMinutes: (json['trackedMinutes'] as num?)?.toInt() ?? 0,
        elapsedHours: (json['elapsedHours'] as num?)?.toInt() ?? 24,
        distractionsCount: (json['distractionsCount'] as num?)?.toInt() ?? 0,
        lockedInDays: (json['lockedInDays'] as num?)?.toInt() ?? 1,
        streakDays: (json['streakDays'] as num?)?.toInt() ?? 1,
        streakStatus: json['streakStatus'] as String? ?? 'green',
        todayTrackedStr: json['todayTrackedStr'] as String? ?? '0h',
        recentProgressList: (json['recentProgressList'] as List<dynamic>?)
                ?.map((e) => (e as num).toDouble())
                .toList() ??
            const [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
        todaySeconds: (json['todaySeconds'] as num?)?.toInt() ?? 0,
        sevenDaysSeconds: (json['sevenDaysSeconds'] as num?)?.toInt() ?? 0,
        monthSeconds: (json['monthSeconds'] as num?)?.toInt() ?? 0,
        yearSeconds: (json['yearSeconds'] as num?)?.toInt() ?? 0,
        todayTasksCount: (json['todayTasksCount'] as num?)?.toInt() ?? 0,
        sevenDaysTasksCount: (json['sevenDaysTasksCount'] as num?)?.toInt() ?? 0,
        monthTasksCount: (json['monthTasksCount'] as num?)?.toInt() ?? 0,
        yearTasksCount: (json['yearTasksCount'] as num?)?.toInt() ?? 0,
        isLockedIn: json['isLockedIn'] as bool? ?? false,
        lastActiveAt: DateTime.tryParse(json['lastActiveAt']?.toString() ?? ''),
      );
}

/// Deterministic leaderboard comparator:
/// 1. Progress bucket (rounded % on Today; whole tracked hours on multi-day tabs)
/// 2. Completed tasks + subtasks count for the selected timeframe
/// 3. Streak consistency (prioritized before exact seconds on 7d/1m/1y tabs)
/// 4. Exact tracked seconds -> Year seconds -> Peer ID
int compareArenaLeaderboardPeers(
  CommunityPeerUser a,
  CommunityPeerUser b,
  String timeframe,
) {
  final aBucket = a.progressBucketFor(timeframe);
  final bBucket = b.progressBucketFor(timeframe);
  if (bBucket != aBucket) return bBucket.compareTo(aBucket);

  final aTasks = a.tasksCountFor(timeframe);
  final bTasks = b.tasksCountFor(timeframe);
  if (bTasks != aTasks) return bTasks.compareTo(aTasks);

  if (timeframe != 'Today' && b.streakDays != a.streakDays) {
    return b.streakDays.compareTo(a.streakDays);
  }

  final aSec = a.secondsFor(timeframe);
  final bSec = b.secondsFor(timeframe);
  if (bSec != aSec) return bSec.compareTo(aSec);

  if (b.streakDays != a.streakDays) return b.streakDays.compareTo(a.streakDays);
  if (b.yearSeconds != a.yearSeconds) return b.yearSeconds.compareTo(a.yearSeconds);
  return a.peerId.compareTo(b.peerId);
}

class CommunityWorldScreen extends StatefulWidget {
  final int userTrackedSeconds;
  final int userElapsedHours;
  final DateTime? userInstallDate;
  final List<double>? userRecentProgressList;
  final int? userTodaySeconds;
  final int? user7DaysSeconds;
  final int? userMonthSeconds;
  final bool enteredFromTaskPage;
  final String? returnRouteResult;

  const CommunityWorldScreen({
    super.key,
    required this.userTrackedSeconds,
    required this.userElapsedHours,
    this.userInstallDate,
    this.userRecentProgressList,
    this.userTodaySeconds,
    this.user7DaysSeconds,
    this.userMonthSeconds,
    this.enteredFromTaskPage = false,
    this.returnRouteResult,
  });

  @override
  State<CommunityWorldScreen> createState() => _CommunityWorldScreenState();
}

class _CommunityWorldScreenState extends State<CommunityWorldScreen> {
  CommunityProfile? _profile;
  int _swipeStep = 0; // 0: Arena, 1: Profile, 2: Chats, 3: Friend Requests, 4: Message Requests
  int get _selectedSection => _swipeStep <= 2 ? _swipeStep : 3;
  final GlobalKey<StudyInboxScreenState> _inboxKey = GlobalKey<StudyInboxScreenState>();
  final SwipeExclusionController _horizScrollExclusion = SwipeExclusionController();
  int _requestsBadge = 0;
  int _msgRequestsBadge = 0;
  String _activeTab = 'Universal'; // 'Universal' or Category ID
  String _selectedTimeframe = 'Today'; // 'Today', '7 Days', '1 Month', '1 Year'
  bool _loading = true;
  bool _loadingLivePeers = true;
  List<CommunityPeerUser> _livePeers = [];

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    try {
      // 1. Load local custom categories from disk (Local-First)
      await StandardCategories.loadCustomCategories();

      // 2. Load cached peers offline immediately from disk (Offline Hibernation)
      final cached = await ArenaLiveService.instance.loadCachedPeers();
      if (cached.isNotEmpty && mounted) {
        setState(() {
          _livePeers = cached;
          _loadingLivePeers = false;
        });
      }

      final p = await CommunityProfileService.instance.loadProfile();
      if (mounted) {
        setState(() {
          _profile = p;
          _loading = false;
        });
      }

      final todaySec = _getUserSecondsForTimeframe('Today');
      final sevenDaysSec = _getUserSecondsForTimeframe('7 Days');
      final monthSec = _getUserSecondsForTimeframe('1 Month');
      final yearSec = _getUserSecondsForTimeframe('1 Year');
      final unpackedSelf = ArenaProgressCodec.unpack(
        widget.userRecentProgressList ?? const [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
      );

      // 3. Sync my real profile & stats to Supabase arena_profiles (silent if offline)
      try {
        await ArenaLiveService.instance.syncMyProfile(
          peerId: p.peerId,
          nickname: p.nickname,
          avatar: p.avatar,
          categoryId: p.categoryId,
          todaySeconds: todaySec,
          sevenDaysSeconds: sevenDaysSec,
          monthSeconds: monthSec,
          yearSeconds: yearSec,
          streakDays: unpackedSelf.days7.where((x) => x >= 40).length.clamp(1, 30),
          distractionsCount: 0,
          recentProgress: widget.userRecentProgressList ?? const [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
          preserveServerLockedIn: true,
        );
      } catch (e) {
        debugPrint('Error syncing profile to Supabase: $e');
      }

      // 4. Fetch active global categories from Supabase (silent if offline)
      try {
        final activeCats = await ArenaLiveService.instance.fetchAllActiveCategories();
        for (final catId in activeCats) {
          StandardCategories.findById(catId);
        }
      } catch (e) {
        debugPrint('Error syncing active categories: $e');
      }

      // 5. Fetch live peers from Supabase in background
      await _fetchLivePeers(p);
    } catch (e) {
      debugPrint('Error loading profile in Arena: $e');
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingLivePeers = false;
        });
      }
    }
  }

  Future<void> _fetchLivePeers(CommunityProfile p) async {
    if (_livePeers.isEmpty && mounted) {
      setState(() {
        _loadingLivePeers = true;
      });
    }
    try {
      final isUniversal = _activeTab == 'Universal';
      final targetCat = isUniversal ? p.categoryId : _activeTab;
      final realPeers = await ArenaLiveService.instance.fetchLeaderboardPeers(
        categoryId: targetCat,
        isUniversal: isUniversal,
        currentUserId: p.peerId,
      );

      if (mounted) {
        if (realPeers.isNotEmpty) {
          if (isUniversal) {
            await ArenaLiveService.instance.replaceCachedPeers(realPeers);
          } else {
            await ArenaLiveService.instance.saveCachedPeers(realPeers);
          }
          final updated = await ArenaLiveService.instance.loadCachedPeers();
          setState(() {
            _livePeers = updated;
            _loadingLivePeers = false;
          });
        } else {
          // If network failed or 0 peers, DO NOT wipe existing cached peers!
          setState(() {
            _loadingLivePeers = false;
          });
        }
      }
    } catch (e) {
      debugPrint('Error fetching live peers: $e');
      if (mounted) {
        setState(() {
          _loadingLivePeers = false;
        });
      }
    }
  }

  int _getUserSecondsForTimeframe(String tf) {
    switch (tf) {
      case 'Today':
        return widget.userTodaySeconds ??
            (widget.userRecentProgressList?.isNotEmpty == true
                ? (widget.userRecentProgressList!.last / 100.0 * 86400).round()
                : 0);
      case '7 Days':
        return widget.user7DaysSeconds ??
            (widget.userRecentProgressList?.isNotEmpty == true
                ? (widget.userRecentProgressList!.fold(0.0, (a, b) => a + b) / 100.0 * 86400).round()
                : 0);
      case '1 Month':
        return widget.userMonthSeconds ?? widget.userTrackedSeconds;
      case '1 Year':
      default:
        return widget.userTrackedSeconds;
    }
  }

  String _formatUserTime(int totalSeconds, String tf) {
    final h = totalSeconds ~/ 3600;
    final m = (totalSeconds % 3600) ~/ 60;
    final timeStr = m > 0 ? '${h}h ${m}m' : '${h}h';
    switch (tf) {
      case 'Today':
        return 'Today: $timeStr / 24h';
      case '7 Days':
        return 'Last 7 Days: $timeStr / 168h';
      case '1 Month':
        return 'This Month: $timeStr / 720h';
      case '1 Year':
      default:
        return 'Total: $timeStr / ${widget.userElapsedHours}h';
    }
  }

  List<CommunityPeerUser> _getPeersForTab(String tab) {
    if (tab == 'Universal') {
      return List<CommunityPeerUser>.from(_livePeers);
    }
    return _livePeers
        .where((p) => p.categoryId.toLowerCase().trim() == tab.toLowerCase().trim())
        .toList();
  }

  void _openProfileSettings() {
    final ac = ArenaColors.of(context);
    final myPeerId = _profile?.peerId ?? '';
    final isOwner = ArenaOwnerConfig.isOwnerPeer(myPeerId);
    final nickCtrl = TextEditingController(text: _profile?.nickname);
    String selectedEmoji = _profile?.avatar ?? '🎯';
    final isPresetEmoji = ArenaOwnerConfig.presetEmojis.contains(selectedEmoji);
    final customEmojiCtrl = TextEditingController(
      text: (isPresetEmoji || ArenaOwnerConfig.isAvatarImageUrl(selectedEmoji))
          ? ''
          : selectedEmoji,
    );
    Uint8List? pendingAvatarBytes;
    bool processingImage = false;
    bool uploading = false;
    String? errorText;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) {
          final hasCustomPhoto = pendingAvatarBytes != null ||
              ArenaOwnerConfig.isAvatarImageUrl(selectedEmoji);
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        InkWell(
                          borderRadius: BorderRadius.circular(32),
                          onTap: (processingImage || uploading)
                              ? null
                              : () async {
                                  try {
                                    final picked = await DistractionService.instance
                                        .pickGalleryImageForCrop();
                                    if (picked == null || !modalCtx.mounted) return;
                                    final croppedBytes = await showDialog<Uint8List>(
                                      context: modalCtx,
                                      barrierDismissible: false,
                                      builder: (_) => _ArenaAvatarCropDialog(
                                        imagePath: picked.path,
                                        imageWidth: picked.width,
                                        imageHeight: picked.height,
                                      ),
                                    );
                                    if (croppedBytes == null || !modalCtx.mounted) return;
                                    setModalState(() {
                                      processingImage = false;
                                      if (croppedBytes.isNotEmpty) {
                                        pendingAvatarBytes = croppedBytes;
                                        errorText = null;
                                      } else {
                                        errorText = 'Could not process selected image.';
                                      }
                                    });
                                  } catch (_) {
                                    if (modalCtx.mounted) {
                                      setModalState(() {
                                        processingImage = false;
                                        errorText = 'Could not open Gallery.';
                                      });
                                    }
                                  }
                                },
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              ArenaAvatar(
                                peerId: myPeerId,
                                emoji: selectedEmoji,
                                radius: 28,
                                previewBytes: pendingAvatarBytes,
                              ),
                              if (processingImage)
                                Positioned.fill(
                                  child: Container(
                                    decoration: const BoxDecoration(
                                      color: Colors.black54,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Padding(
                                      padding: EdgeInsets.all(14),
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    ),
                                  ),
                                ),
                              Positioned(
                                right: -2,
                                bottom: -2,
                                child: Container(
                                  width: 22,
                                  height: 22,
                                  decoration: BoxDecoration(
                                    color: ac.green,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: Colors.black, width: 1.5),
                                  ),
                                  child: const Icon(
                                    Icons.camera_alt_rounded,
                                    size: 12,
                                    color: Colors.black,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Edit Arena Profile', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                              Text(
                                pendingAvatarBytes != null
                                    ? 'New photo ready (${(pendingAvatarBytes!.length / 1024).toStringAsFixed(1)} KB) — tap Save'
                                    : (isOwner
                                        ? 'Tap profile photo to upload custom pic'
                                        : 'Tap profile pic to upload photo (auto-compressed)'),
                                style: TextStyle(fontSize: 11, color: ac.captionSubtle),
                              ),
                              if (hasCustomPhoto)
                                GestureDetector(
                                  onTap: uploading
                                      ? null
                                      : () => setModalState(() {
                                            pendingAvatarBytes = null;
                                            selectedEmoji = '🎯';
                                            customEmojiCtrl.clear();
                                          }),
                                  child: Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      isOwner ? 'Reset to default photo' : 'Remove photo & use emoji',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: ac.amber,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: nickCtrl,
                      maxLength: 24,
                      onChanged: (_) {
                        if (errorText != null) setModalState(() => errorText = null);
                      },
                      decoration: InputDecoration(
                        labelText: 'Arena Nickname',
                        border: const OutlineInputBorder(),
                        errorText: errorText,
                        errorMaxLines: 2,
                      ),
                    ),
                    if (!isOwner) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Or Choose Avatar Emoji',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: ac.green),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: ArenaOwnerConfig.presetEmojis.map((emoji) {
                          final selected = pendingAvatarBytes == null && selectedEmoji == emoji;
                          return InkWell(
                            onTap: () => setModalState(() {
                              pendingAvatarBytes = null;
                              selectedEmoji = emoji;
                              customEmojiCtrl.clear();
                            }),
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              width: 42,
                              height: 42,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: selected ? ac.green.withValues(alpha: 0.2) : ac.subtleContainerBg,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: selected ? ac.green : ac.borderSubtle,
                                  width: selected ? 1.8 : 1,
                                ),
                              ),
                              child: Text(emoji, style: const TextStyle(fontSize: 20)),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: customEmojiCtrl,
                        onChanged: (val) {
                          final trimmed = val.trim();
                          if (trimmed.isNotEmpty) {
                            final lastChar = trimmed.characters.last;
                            setModalState(() {
                              pendingAvatarBytes = null;
                              selectedEmoji = lastChar;
                            });
                          }
                        },
                        decoration: InputDecoration(
                          labelText: 'Or type any emoji from keyboard',
                          hintText: 'Tap here to pick any emoji 😊🚀📚',
                          prefixIcon: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Text(
                              ArenaOwnerConfig.isAvatarImageUrl(selectedEmoji)
                                  ? '🎯'
                                  : selectedEmoji,
                              style: const TextStyle(fontSize: 20),
                            ),
                          ),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          isDense: true,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.category_rounded, color: ac.green),
                      title: Text('Current Category: ${_profile?.categoryId}'),
                      subtitle: const Text('Tap to switch or chat with AI to re-classify'),
                      trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
                      onTap: () {
                        Navigator.pop(ctx);
                        _openMoreCategoriesSheet();
                      },
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: Colors.greenAccent.shade700),
                        onPressed: (processingImage || uploading)
                            ? null
                            : () async {
                                final trimmed = nickCtrl.text.trim();
                                if (ArenaOwnerConfig.isNameBlockedForUser(trimmed, myPeerId)) {
                                  setModalState(() {
                                    errorText = 'The name "Arolas Misham" is reserved for the owner of DayAura.';
                                  });
                                  return;
                                }

                                String finalAvatar = selectedEmoji;
                                if (pendingAvatarBytes != null) {
                                  setModalState(() {
                                    uploading = true;
                                    errorText = null;
                                  });
                                  final uploadedUrl = await ArenaLiveService.instance
                                      .uploadMyAvatarBytes(
                                    peerId: myPeerId,
                                    bytes: pendingAvatarBytes!,
                                    ownerToken: _profile?.ownerToken,
                                  );
                                  if (!modalCtx.mounted) return;
                                  if (uploadedUrl == null) {
                                    setModalState(() {
                                      uploading = false;
                                      errorText = 'Photo upload failed. Check internet & retry.';
                                    });
                                    return;
                                  }
                                  finalAvatar = uploadedUrl;
                                } else if (ArenaOwnerConfig.isAvatarImageUrl(_profile?.avatar) &&
                                    !ArenaOwnerConfig.isAvatarImageUrl(finalAvatar)) {
                                  ArenaLiveService.instance.deleteMyAvatar(myPeerId);
                                }

                                if (ctx.mounted) Navigator.pop(ctx);
                                await CommunityProfileService.instance.updateNicknameAndAvatar(
                                  trimmed.isNotEmpty ? trimmed : (_profile?.nickname ?? 'FocusWarrior'),
                                  finalAvatar,
                                );
                                await _loadProfile();
                                _inboxKey.currentState?.reloadData();
                              },
                        child: uploading
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                              )
                            : const Text('Save Profile', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _confirmDeleteProfile() async {
    final confirm1 = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.redAccent),
            SizedBox(width: 8),
            Text('Delete Arena Profile?'),
          ],
        ),
        content: const Text(
          'Your DayAura Arena account will be removed from the leaderboard and friend requests.\n\n'
          'Note: Messages already delivered to other users cannot be removed from their phones.\n\n'
          'After deleting, you will return to DayAura Home and can set up a fresh Arena profile anytime.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Continue', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (confirm1 != true || !mounted) return;

    final confirm2 = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Final Confirmation'),
        content: const Text('Are you 100% sure you want to permanently delete your current Arena profile?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep Profile')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Yes, Delete Forever', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (confirm2 != true || !mounted) return;

    final pId = _profile?.peerId;
    if (pId != null && pId.isNotEmpty) {
      await ArenaLiveService.instance.deleteAccountRemote(pId);
    }
    await CommunityProfileService.instance.deleteLocalArenaData();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Your DayAura Arena profile has been removed.')),
    );
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  void _openMoreCategoriesSheet() {
    final ac = ArenaColors.of(context);
    final grouped = StandardCategories.groupedCategories();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Container(
        height: MediaQuery.of(context).size.height * 0.80,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () {
                      Navigator.pop(ctx);
                      AiOnboardingDialog.show(
                        context,
                        isCategorySwitch: true,
                        onCompleted: () async {
                          final updated = await CommunityProfileService.instance.loadProfile();
                          if (mounted) {
                            setState(() => _activeTab = updated.categoryId);
                          }
                          _loadProfile();
                        },
                      );
                    },
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Ask AI to switch or create new category',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                          ),
                          Text(
                            'Or tap any standard category below',
                            style: TextStyle(
                              fontSize: 11,
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: () {
                    Navigator.pop(ctx);
                    AiOnboardingDialog.show(
                      context,
                      isCategorySwitch: true,
                      onCompleted: () async {
                        final updated = await CommunityProfileService.instance.loadProfile();
                        if (mounted) {
                          setState(() => _activeTab = updated.categoryId);
                        }
                        _loadProfile();
                      },
                    );
                  },
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: ac.green.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: ac.green.withValues(alpha: 0.4)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.psychology_rounded, size: 18, color: ac.green),
                        const SizedBox(width: 4),
                        Text(
                          'AI',
                          style: TextStyle(
                            color: ac.green,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const Divider(),
            Expanded(
              child: ListView(
                children: grouped.entries.map((entry) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text(
                          entry.key.toUpperCase(),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: ac.green,
                          ),
                        ),
                      ),
                      ...entry.value.map((cat) {
                        final isCurrent = _profile?.categoryId == cat.id;
                        return ListTile(
                          leading: Text(cat.icon, style: const TextStyle(fontSize: 20)),
                          title: Text(cat.name, style: TextStyle(fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal)),
                          trailing: isCurrent
                              ? Icon(Icons.check_circle_rounded, color: ac.green)
                              : Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                      ),
                                      onPressed: () {
                                        final catId = cat.id;
                                        Navigator.pop(ctx);
                                        if (mounted) {
                                          setState(() {
                                            _activeTab = catId;
                                          });
                                        }
                                        if (_profile != null) _fetchLivePeers(_profile!);
                                      },
                                      child: const Text('View Tab', style: TextStyle(fontSize: 12)),
                                    ),
                                    const SizedBox(width: 6),
                                    FilledButton(
                                      style: FilledButton.styleFrom(
                                        backgroundColor: Colors.greenAccent.shade700,
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                      ),
                                      onPressed: () async {
                                        final catId = cat.id;
                                        Navigator.pop(ctx);
                                        await CommunityProfileService.instance.updateCategory(catId);
                                        if (mounted) {
                                          setState(() {
                                            _activeTab = catId;
                                          });
                                        }
                                        _loadProfile();
                                      },
                                      child: const Text('Switch Cat', style: TextStyle(fontSize: 12, color: Colors.black, fontWeight: FontWeight.bold)),
                                    ),
                                  ],
                                ),
                        );
                      }),
                    ],
                  );
                }).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openPeerDetailModal(CommunityPeerUser peer) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PeerProfileScreen(
          peerId: peer.peerId,
          peerName: peer.nickname,
          peerAvatar: peer.avatar,
          peerCategory: peer.categoryId,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final ac = ArenaColors.of(context);
    final userCat = _profile?.categoryId ?? 'HSC-27';
    final userSeconds = _getUserSecondsForTimeframe(_selectedTimeframe);
    final todaySec = _getUserSecondsForTimeframe('Today');
    final sevenDaysSec = _getUserSecondsForTimeframe('7 Days');
    final monthSec = _getUserSecondsForTimeframe('1 Month');
    final yearSec = _getUserSecondsForTimeframe('1 Year');

    final unpackedUser = ArenaProgressCodec.unpack(
      widget.userRecentProgressList ?? const [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
    );

    final currentUserAsPeer = CommunityPeerUser(
      peerId: _profile?.peerId ?? 'me',
      nickname: _profile?.nickname ?? 'My Focus',
      avatar: _profile?.avatar ?? '🎯',
      categoryId: userCat,
      startDate: widget.userInstallDate ?? DateTime.now(),
      trackedHours: yearSec ~/ 3600,
      trackedMinutes: (yearSec % 3600) ~/ 60,
      elapsedHours: widget.userElapsedHours,
      distractionsCount: 0,
      lockedInDays: unpackedUser.days7.where((x) => x >= 40).length.clamp(1, 30),
      streakDays: unpackedUser.days7.where((x) => x >= 40).length.clamp(1, 30),
      streakStatus: 'green',
      todayTrackedStr: '${todaySec ~/ 3600}h ${(todaySec % 3600) ~/ 60}m',
      recentProgressList: unpackedUser.days7,
      todaySeconds: todaySec,
      sevenDaysSeconds: sevenDaysSec,
      monthSeconds: monthSec,
      yearSeconds: yearSec,
      todayTasksCount: unpackedUser.tasks4[0],
      sevenDaysTasksCount: unpackedUser.tasks4[1],
      monthTasksCount: unpackedUser.tasks4[2],
      yearTasksCount: unpackedUser.tasks4[3],
      isLockedIn: unpackedUser.isLockedIn,
    );

    // Filter peers for this tab, excluding any duplicate matching the current user
    final peersForTab = _getPeersForTab(_activeTab).where((p) => p.peerId != currentUserAsPeer.peerId).toList();
    final List<CommunityPeerUser> allRanked = List<CommunityPeerUser>.from(peersForTab);
    final userBelongsToTab = _activeTab == 'Universal' || _activeTab.toLowerCase().trim() == userCat.toLowerCase().trim();
    if (userBelongsToTab) {
      allRanked.add(currentUserAsPeer);
    }

    allRanked.sort((a, b) => compareArenaLeaderboardPeers(a, b, _selectedTimeframe));

    int userRank = 1;
    if (userBelongsToTab) {
      final idx = allRanked.indexWhere((p) => p.peerId == currentUserAsPeer.peerId);
      userRank = idx >= 0 ? idx + 1 : 1;
    }

    void goToSwipeStep(int step) {
      final target = step.clamp(0, 4);
      setState(() => _swipeStep = target);
      if (target == 3) {
        _inboxKey.currentState?.setRequestsSubTab(0);
      } else if (target == 4) {
        _inboxKey.currentState?.setRequestsSubTab(1);
      }
      if (target > 0) {
        _inboxKey.currentState?.reloadData();
      }
    }

    final String arenaReturnTarget = widget.returnRouteResult ??
        (widget.enteredFromTaskPage ? 'back_to_today' : 'back_to_home');

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          if (_swipeStep != 0) {
            goToSwipeStep(0);
          } else {
            Navigator.of(context).pop(arenaReturnTarget);
          }
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: _swipeStep != 0
              ? IconButton(
                  icon: const Icon(Icons.arrow_back),
                  tooltip: 'Back to Arena Leaderboard',
                  onPressed: () => goToSwipeStep(0),
                )
              : IconButton(
                  icon: const Icon(Icons.arrow_back),
                  tooltip: arenaReturnTarget == 'back_to_tomorrow'
                      ? 'Back to Tomorrow Tasks'
                      : (arenaReturnTarget == 'back_to_today'
                          ? 'Back to Today Routine'
                          : 'Back to DayAura Home'),
                  onPressed: () => Navigator.of(context).pop(arenaReturnTarget),
                ),
          title: const Row(
            children: [
              Text('DayAura Arena 🏆', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Search User ID or Group Link',
              icon: const Icon(Icons.search_rounded),
              onPressed: () => _inboxKey.currentState?.openSearchDialog(),
            ),
          ],
        ),
        body: HorizontalSwipeRegion(
          exclusionController: _horizScrollExclusion,
          onSwipeForward: () {
            if (_swipeStep < 4) {
              goToSwipeStep(_swipeStep + 1);
            }
          },
          onSwipeBackward: () {
            if (_swipeStep > 0) {
              goToSwipeStep(_swipeStep - 1);
            } else {
              Navigator.of(context).pop(arenaReturnTarget);
            }
          },
          child: Column(
            children: [
              // 4-Tab Direct Navigation: [ 🏆 Arena | 👤 Profile | 💬 Chats | 👥 Requests ]
              _buildTopSectionBar(ac),

              Expanded(
                child: IndexedStack(
                  index: _selectedSection == 0 ? 0 : 1,
                  children: [
                    _buildArenaLeaderboardView(
                      ac: ac,
                      userCat: userCat,
                      userSeconds: userSeconds,
                      currentUserAsPeer: currentUserAsPeer,
                      allRanked: allRanked,
                      userBelongsToTab: userBelongsToTab,
                      userRank: userRank,
                    ),
                    StudyInboxScreen(
                      key: _inboxKey,
                      profile: _profile,
                      userCategory: userCat,
                      userRecentProgressList: widget.userRecentProgressList,
                      controlledTab: _selectedSection == 0 ? 0 : _selectedSection - 1,
                      horizScrollExclusion: _horizScrollExclusion,
                      onEditProfile: _openProfileSettings,
                      onDeleteProfile: _confirmDeleteProfile,
                      onBadgeChanged: (reqCount, msgReqCount) {
                        if (mounted && (_requestsBadge != reqCount || _msgRequestsBadge != msgReqCount)) {
                          setState(() {
                            _requestsBadge = reqCount;
                            _msgRequestsBadge = msgReqCount;
                          });
                        }
                      },
                      onSwitchArenaSection: (idx) {
                        if (!mounted) return;
                        if (idx == 3 && _swipeStep == 4) return;
                        goToSwipeStep(idx.clamp(0, 3));
                      },
                      onRequestsSubTabChanged: (subTab) {
                        if (mounted) {
                          setState(() => _swipeStep = subTab == 1 ? 4 : 3);
                        }
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopSectionBar(ArenaColors ac) {
    final items = [
      (idx: 0, emoji: '🏆', label: 'Arena', badge: 0),
      (idx: 1, emoji: '👤', label: 'Profile', badge: 0),
      (idx: 2, emoji: '💬', label: 'Chats', badge: _msgRequestsBadge),
      (idx: 3, emoji: '👥', label: 'Requests', badge: _requestsBadge),
    ];

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(bottom: BorderSide(color: Theme.of(context).dividerColor)),
      ),
      child: Row(
        children: items.map((item) {
          final isSelected = _selectedSection == item.idx;
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2.5),
              child: InkWell(
                onTap: () {
                  setState(() => _swipeStep = item.idx);
                  if (item.idx == 3) {
                    _inboxKey.currentState?.setRequestsSubTab(0);
                  }
                  if (item.idx > 0) {
                    _inboxKey.currentState?.reloadData();
                  }
                },
                borderRadius: BorderRadius.circular(11),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? ac.green.withValues(alpha: ac.isDark ? 0.16 : 0.13)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                      color: isSelected ? ac.green : ac.borderSubtle,
                      width: isSelected ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(item.emoji, style: const TextStyle(fontSize: 13)),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          item.label,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                            color: isSelected ? ac.green : ac.captionSubtle,
                          ),
                        ),
                      ),
                      if (item.badge > 0) ...[
                        const SizedBox(width: 3),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 4.5, vertical: 1),
                          decoration: BoxDecoration(
                            color: Colors.redAccent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${item.badge}',
                            style: const TextStyle(fontSize: 9, color: Colors.white, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildArenaLeaderboardView({
    required ArenaColors ac,
    required String userCat,
    required int userSeconds,
    required CommunityPeerUser currentUserAsPeer,
    required List<CommunityPeerUser> allRanked,
    required bool userBelongsToTab,
    required int userRank,
  }) {
    return Column(
      children: [
          // 3-Part Category Navigation Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              border: Border(bottom: BorderSide(color: Theme.of(context).dividerColor)),
            ),
            child: HorizontalSwipeExclusion(
              controller: _horizScrollExclusion,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ChoiceChip(
                      showCheckmark: false,
                      label: const Text('🌍 Universal'),
                      selected: _activeTab == 'Universal',
                      onSelected: (val) {
                        if (val) {
                          setState(() => _activeTab = 'Universal');
                          if (_profile != null) _fetchLivePeers(_profile!);
                        }
                      },
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      showCheckmark: false,
                      label: Text('🎯 $userCat (My Category)'),
                      selected: _activeTab == userCat,
                      onSelected: (val) {
                        if (val) {
                          setState(() => _activeTab = userCat);
                          if (_profile != null) _fetchLivePeers(_profile!);
                        }
                      },
                    ),
                    if (_activeTab != 'Universal' && _activeTab != userCat) ...[
                      const SizedBox(width: 8),
                      ChoiceChip(
                        showCheckmark: false,
                        label: Text('📁 $_activeTab'),
                        selected: true,
                        onSelected: (val) {},
                      ),
                    ],
                    const SizedBox(width: 8),
                    ActionChip(
                      avatar: const Icon(Icons.explore_rounded, size: 16),
                      label: const Text('More Categories ➕'),
                      onPressed: _openMoreCategoriesSheet,
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Timeframe Navigation Bar (Today | 7 Days | 1 Month | 1 Year)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              border: Border(bottom: BorderSide(color: Theme.of(context).dividerColor.withValues(alpha: 0.5))),
            ),
            child: Row(
              children: [
                for (final tf in ['Today', '7 Days', '1 Month', '1 Year'])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: InkWell(
                        onTap: () {
                          setState(() {
                            _selectedTimeframe = tf;
                          });
                        },
                        borderRadius: BorderRadius.circular(10),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          decoration: BoxDecoration(
                            color: _selectedTimeframe == tf
                                ? ac.green.withValues(alpha: ac.isDark ? 0.2 : 0.14)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: _selectedTimeframe == tf
                                    ? ac.green
                                    : Theme.of(context).dividerColor.withValues(alpha: 0.3),
                              width: _selectedTimeframe == tf ? 1.5 : 1,
                            ),
                          ),
                          child: Center(
                            child: Text(
                              tf,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: _selectedTimeframe == tf ? FontWeight.bold : FontWeight.w600,
                                color: _selectedTimeframe == tf
                                    ? ac.green
                                    : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // User's Pinned Stat Header
          Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: ac.pinnedHeaderGradient,
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: ac.green.withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                ArenaAvatar(
                  peerId: _profile?.peerId,
                  emoji: _profile?.avatar ?? '🎯',
                  radius: 22,
                  backgroundColor: ac.green.withValues(alpha: 0.2),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              _profile?.nickname ?? 'My Focus',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: ac.titleOnBanner),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(color: ac.pinnedCatPillBg, borderRadius: BorderRadius.circular(8)),
                            child: Text(userCat, style: TextStyle(fontSize: 10, color: ac.green, fontWeight: FontWeight.w600)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _formatUserTime(userSeconds, _selectedTimeframe),
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ac.bodySubtle),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      userBelongsToTab ? 'Your Rank' : 'Category: $userCat',
                      style: TextStyle(fontSize: 10, color: ac.captionSubtle),
                    ),
                    Text(
                      userBelongsToTab ? '#$userRank' : '—',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: ac.green),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Leaderboard Rankings Feed
          Expanded(
            child: _loadingLivePeers && _livePeers.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: CircularProgressIndicator(),
                    ),
                  )
                : allRanked.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.leaderboard_outlined, size: 52, color: ac.green.withValues(alpha: 0.5)),
                              const SizedBox(height: 14),
                              Text(
                                _activeTab == 'Universal'
                                    ? 'No other learners yet'
                                    : 'No learners in "$_activeTab" yet',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: ac.bodySubtle),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Study and log your hours to take the lead in this category! 🚀',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        itemCount: allRanked.length,
                        itemBuilder: (ctx, index) {
                          final peer = allRanked[index];
                          final rank = index + 1;
                          final isCurrentUser = peer.peerId == currentUserAsPeer.peerId;
                          final isTop3 = rank <= 3;
                          final rankColor = ac.rankColor(rank);

                          return Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: isCurrentUser
                                  ? BorderSide(color: ac.green, width: 1.8)
                                  : BorderSide(color: ac.cardBorderNormal),
                            ),
                            color: isCurrentUser ? ac.youCardBg : null,
                            child: ListTile(
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                              leading: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 28,
                                    child: Text(
                                      '#$rank',
                                      style: TextStyle(
                                        fontSize: isTop3 ? 15 : 13,
                                        fontWeight: isTop3 ? FontWeight.bold : FontWeight.w600,
                                        color: isCurrentUser ? ac.green : rankColor,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  ArenaAvatar(
                                    peerId: peer.peerId,
                                    emoji: peer.avatar,
                                    radius: 18,
                                    backgroundColor: isCurrentUser ? ac.green.withValues(alpha: 0.3) : null,
                                  ),
                                ],
                              ),
                              title: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      peer.nickname,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                        color: isCurrentUser ? ac.green : null,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (isCurrentUser) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                      decoration: BoxDecoration(
                                        color: ac.green,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        'YOU',
                                        style: TextStyle(
                                          fontSize: 9,
                                          color: ac.youBadgeText,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                  ],
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: ac.green.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: ac.green.withValues(alpha: 0.35)),
                                    ),
                                      child: Text(
                                        peer.categoryId,
                                        style: TextStyle(fontSize: 10, color: ac.green, fontWeight: FontWeight.bold),
                                      ),
                                    ),
                                  ],
                                ),
                              subtitle: Text(
                                () {
                                  final taskCount = peer.tasksCountFor(_selectedTimeframe);
                                  final taskLabel = taskCount == 1 ? '1 task' : '$taskCount tasks';
                                  switch (_selectedTimeframe) {
                                    case 'Today':
                                      return 'Today: ${peer.todayTrackedStr} • $taskLabel • ${peer.distractionsCount} distractions';
                                    case '7 Days':
                                      return '7 Days: ${peer.formattedFor('7 Days')} • $taskLabel • ${peer.distractionsCount} distractions';
                                    case '1 Month':
                                      return 'Month: ${peer.formattedFor('1 Month')} • $taskLabel • ${peer.distractionsCount} distractions';
                                    case '1 Year':
                                    default:
                                      return '${peer.trackedDisplay} • $taskLabel • ${peer.distractionsCount} distractions';
                                  }
                                }(),
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isCurrentUser
                                      ? ac.bodySubtle
                                      : Theme.of(context).colorScheme.onSurfaceVariant,
                                ),
                              ),
                              trailing: isCurrentUser
                                  ? Icon(Icons.person_pin_rounded, size: 20, color: ac.green)
                                  : Icon(Icons.arrow_forward_ios_rounded, size: 14, color: ac.captionSubtle),
                              onTap: isCurrentUser ? _openProfileSettings : () => _openPeerDetailModal(peer),
                            ),
                          );
                        },
                      ),
          ),
        ],
    );
  }
}

class _ArenaAvatarCropDialog extends StatefulWidget {
  final String imagePath;
  final int imageWidth;
  final int imageHeight;

  const _ArenaAvatarCropDialog({
    required this.imagePath,
    required this.imageWidth,
    required this.imageHeight,
  });

  @override
  State<_ArenaAvatarCropDialog> createState() => _ArenaAvatarCropDialogState();
}

class _ArenaAvatarCropDialogState extends State<_ArenaAvatarCropDialog> {
  double _zoom = 1.0;
  double _startZoom = 1.0;
  Offset _offset = Offset.zero;
  Offset _lastFocalPoint = Offset.zero;
  bool _cropping = false;

  void _updateZoom(double nextZoom, double cropBoxSize) {
    final safeNext = nextZoom.clamp(1.0, 4.0);
    final scaled = _offset * (safeNext / _zoom);
    setState(() {
      _zoom = safeNext;
      _offset = ArenaOwnerConfig.clampAvatarPanOffset(
        imageWidth: widget.imageWidth,
        imageHeight: widget.imageHeight,
        cropBoxSize: cropBoxSize,
        zoom: _zoom,
        offset: scaled,
      );
    });
  }

  void _deleteTempFile() {
    try {
      final f = File(widget.imagePath);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.of(context).size.width;
    final cropBoxSize = math.min(screenW - 72.0, 276.0).clamp(200.0, 276.0);
    final baseScale = ArenaOwnerConfig.avatarBaseCoverScale(
      imageWidth: widget.imageWidth,
      imageHeight: widget.imageHeight,
      cropBoxSize: cropBoxSize,
    );
    final dispW = widget.imageWidth * baseScale * _zoom;
    final dispH = widget.imageHeight * baseScale * _zoom;

    return AlertDialog(
      backgroundColor: const Color(0xFF141816),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titlePadding: const EdgeInsets.fromLTRB(18, 16, 18, 6),
      contentPadding: const EdgeInsets.fromLTRB(18, 6, 18, 10),
      title: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Crop & Adjust Photo',
            style: TextStyle(
              fontSize: 16.5,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          SizedBox(height: 2),
          Text(
            'Pinch or drag to zoom & position inside circle',
            style: TextStyle(fontSize: 11.5, color: Colors.white60),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: GestureDetector(
              onScaleStart: (details) {
                _startZoom = _zoom;
                _lastFocalPoint = details.localFocalPoint;
              },
              onScaleUpdate: (details) {
                final nextZoom = (_startZoom * details.scale).clamp(1.0, 4.0);
                final delta = details.localFocalPoint - _lastFocalPoint;
                _lastFocalPoint = details.localFocalPoint;
                final scaledOffset = _offset * (nextZoom / _zoom) + delta;
                setState(() {
                  _zoom = nextZoom;
                  _offset = ArenaOwnerConfig.clampAvatarPanOffset(
                    imageWidth: widget.imageWidth,
                    imageHeight: widget.imageHeight,
                    cropBoxSize: cropBoxSize,
                    zoom: _zoom,
                    offset: scaledOffset,
                  );
                });
              },
              child: SizedBox(
                width: cropBoxSize,
                height: cropBoxSize,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Transform.translate(
                      offset: _offset,
                      child: OverflowBox(
                        maxWidth: double.infinity,
                        maxHeight: double.infinity,
                        child: Image.file(
                          File(widget.imagePath),
                          width: dispW,
                          height: dispH,
                          fit: BoxFit.fill,
                        ),
                      ),
                    ),
                    IgnorePointer(
                      child: CustomPaint(
                        size: Size(cropBoxSize, cropBoxSize),
                        painter: _CircleCropOverlayPainter(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              IconButton(
                tooltip: 'Zoom Out',
                onPressed: _cropping || _zoom <= 1.01
                    ? null
                    : () => _updateZoom(_zoom - 0.25, cropBoxSize),
                icon: const Icon(Icons.zoom_out_rounded, color: Colors.white70),
              ),
              Expanded(
                child: Slider(
                  value: _zoom,
                  min: 1.0,
                  max: 4.0,
                  activeColor: const Color(0xFF22C55E),
                  inactiveColor: Colors.white24,
                  onChanged: _cropping
                      ? null
                      : (v) => _updateZoom(v, cropBoxSize),
                ),
              ),
              IconButton(
                tooltip: 'Zoom In',
                onPressed: _cropping || _zoom >= 3.99
                    ? null
                    : () => _updateZoom(_zoom + 0.25, cropBoxSize),
                icon: const Icon(Icons.zoom_in_rounded, color: Colors.white70),
              ),
              Text(
                '${_zoom.toStringAsFixed(1)}x',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF22C55E),
                ),
              ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _cropping
              ? null
              : () {
                  _deleteTempFile();
                  Navigator.pop(context);
                },
          child: const Text('Cancel', style: TextStyle(color: Colors.white70)),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF22C55E),
            foregroundColor: Colors.black,
          ),
          onPressed: _cropping
              ? null
              : () async {
                  setState(() => _cropping = true);
                  final rect = ArenaOwnerConfig.computeNormalizedAvatarCropRect(
                    imageWidth: widget.imageWidth,
                    imageHeight: widget.imageHeight,
                    cropBoxSize: cropBoxSize,
                    zoom: _zoom,
                    offsetX: _offset.dx,
                    offsetY: _offset.dy,
                  );
                  final bytes = await DistractionService.instance.compressArenaAvatar(
                    widget.imagePath,
                    cropLeft: rect.left,
                    cropTop: rect.top,
                    cropWidth: rect.width,
                    cropHeight: rect.height,
                    deleteSource: true,
                  );
                  if (context.mounted) {
                    Navigator.pop(context, bytes);
                  }
                },
          child: _cropping
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                )
              : const Text('Crop & Use', style: TextStyle(fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }
}

class _CircleCropOverlayPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 4;
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addOval(Rect.fromCircle(center: center, radius: radius));

    canvas.drawPath(
      path,
      Paint()..color = Colors.black.withValues(alpha: 0.62),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = const Color(0xFF22C55E)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
