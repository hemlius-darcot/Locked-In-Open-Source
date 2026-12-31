import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'arena_theme.dart';
import 'arena_owner_config.dart';
import 'community_profile_service.dart';
import 'horizontal_swipe_region.dart';
import 'p2p_chat_screen.dart';
import 'arena_live_service.dart';

int stepCandlestickPeriodForward(int currentMode) =>
    currentMode < 2 ? currentMode + 1 : 2;

int stepCandlestickPeriodBackward(int currentMode) =>
    currentMode > 0 ? currentMode - 1 : 0;

class InteractiveCandlestickCard extends StatefulWidget {
  final List<double> progressList;
  final List<double>? monthlyProgress;
  final List<double>? yearlyProgress;
  final bool lockExtendedTrends;
  final String title;
  final String subtitle;
  final bool isOwn;
  final int? todaySeconds;
  final int? distractionsCount;
  final SwipeExclusionController? exclusionController;

  const InteractiveCandlestickCard({
    super.key,
    required this.progressList,
    this.monthlyProgress,
    this.yearlyProgress,
    this.lockExtendedTrends = false,
    required this.title,
    required this.subtitle,
    this.isOwn = false,
    this.todaySeconds,
    this.distractionsCount,
    this.exclusionController,
  });

  @override
  State<InteractiveCandlestickCard> createState() => _InteractiveCandlestickCardState();
}

class _InteractiveCandlestickCardState extends State<InteractiveCandlestickCard> {
  int _periodMode = 0; // 0: 7 Days, 1: Month (12m), 2: Year (5y)
  late int _selectedIndex;

  List<double> get _activeValues {
    if (_periodMode == 1) {
      return widget.monthlyProgress ?? const [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
    }
    if (_periodMode == 2) {
      return widget.yearlyProgress ?? const [0, 0, 0, 0, 0];
    }
    return widget.progressList;
  }

  int get _defaultIndexForMode {
    if (_periodMode == 1) return (DateTime.now().month - 1).clamp(0, 11);
    final vals = _activeValues;
    return vals.isNotEmpty ? vals.length - 1 : 0;
  }

  @override
  void initState() {
    super.initState();
    _selectedIndex = _defaultIndexForMode;
  }

  @override
  void didUpdateWidget(covariant InteractiveCandlestickCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final vals = _activeValues;
    if (vals.isEmpty) {
      _selectedIndex = 0;
    } else if (_selectedIndex >= vals.length) {
      _selectedIndex = vals.length - 1;
    }
  }

  String _formatTrackedTime(double pct) {
    final totalSecs = (pct / 100.0 * 86400).round();
    final h = totalSecs ~/ 3600;
    final m = (totalSecs % 3600) ~/ 60;
    if (h > 0 && m > 0) return '${h}h ${m}m';
    if (h > 0) return '${h}h';
    if (m > 0) return '${m}m';
    return '0m';
  }

  /// Confines 7 Days <-> Month <-> Year swipe navigation strictly inside the
  /// candlestick chart canvas while blocking outer screen/tab swipe handlers.
  Widget _wrapChartSwipeZone(Widget child) {
    final inner = HorizontalSwipeRegion(
      onSwipeForward: () {
        final next = stepCandlestickPeriodForward(_periodMode);
        if (next != _periodMode) {
          setState(() {
            _periodMode = next;
            _selectedIndex = _defaultIndexForMode;
          });
        }
      },
      onSwipeBackward: () {
        final prev = stepCandlestickPeriodBackward(_periodMode);
        if (prev != _periodMode) {
          setState(() {
            _periodMode = prev;
            _selectedIndex = _defaultIndexForMode;
          });
        }
      },
      child: child,
    );
    final exclusion = widget.exclusionController;
    if (exclusion == null) return inner;
    return HorizontalSwipeExclusion(controller: exclusion, child: inner);
  }

  @override
  Widget build(BuildContext context) {
    final ac = ArenaColors.of(context);
    final list = _activeValues;
    if (list.isEmpty) return const SizedBox.shrink();

    final now = DateTime.now();
    final isMonthMode = _periodMode == 1;
    final isYearMode = _periodMode == 2;
    final isExtendedLocked = (_periodMode > 0) && widget.lockExtendedTrends;
    final safeIndex = _selectedIndex.clamp(0, list.length - 1);
    final selectedPct = list[safeIndex];
    final liveIndex = isMonthMode ? (now.month - 1).clamp(0, 11) : list.length - 1;
    final isSelectedLive = safeIndex == liveIndex;

    final List<String> labels = isMonthMode
        ? ArenaProgressCodec.shortMonths
        : (isYearMode
            ? ArenaProgressCodec.yearLabels(now.year)
            : List.generate(list.length, (i) => i == list.length - 1 ? 'LIVE 🟢' : 'D${i + 1}'));

    final String detailHeading;
    final String detailPrimary;
    final String detailNote;
    if (isMonthMode) {
      detailHeading = '${ArenaProgressCodec.fullMonths[safeIndex]} ${now.year}';
      detailPrimary = 'Discipline Rate: ${selectedPct.toStringAsFixed(1)}% • Running year monthly average';
      detailNote = 'Tasks & reasons remain 100% strictly private';
    } else if (isYearMode) {
      final yLabel = labels[safeIndex];
      detailHeading = isSelectedLive ? '$yLabel (Running Year)' : '$yLabel Annual Discipline';
      detailPrimary = 'Annual Discipline Rate: ${selectedPct.toStringAsFixed(1)}%';
      detailNote = 'Last 5 years consistency • Tasks & reasons 100% strictly private';
    } else {
      final String selectedTimeStr;
      if (isSelectedLive && widget.todaySeconds != null) {
        final h = widget.todaySeconds! ~/ 3600;
        final m = (widget.todaySeconds! % 3600) ~/ 60;
        if (h > 0 && m > 0) {
          selectedTimeStr = '${h}h ${m}m';
        } else if (h > 0) {
          selectedTimeStr = '${h}h';
        } else if (m > 0) {
          selectedTimeStr = '${m}m';
        } else {
          selectedTimeStr = '0m';
        }
      } else {
        selectedTimeStr = _formatTrackedTime(selectedPct);
      }
      detailHeading = isSelectedLive ? 'Today (Live Daytime Focus)' : 'Day ${safeIndex + 1} Discipline History';
      detailPrimary = 'Discipline: ${selectedPct.toStringAsFixed(1)}% • Active Focus Time: $selectedTimeStr (of 24h)';
      detailNote = isSelectedLive
          ? 'Distractions: ${widget.distractionsCount ?? 0} logged • Tasks & reasons 100% strictly private'
          : 'Distractions: ${(selectedPct < 70 ? (widget.distractionsCount ?? 1) : 0)} logged • Tasks 100% strictly private';
    }

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: ac.candlestickBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ac.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  widget.title,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: ac.green,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  widget.subtitle,
                  textAlign: TextAlign.end,
                  style: TextStyle(fontSize: 10, color: ac.captionSubtle),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Period Switcher: [ 7 Days | Month | Year ]
          Row(
            children: [
              for (final item in [
                (mode: 0, label: '7 Days', locked: false),
                (mode: 1, label: 'Month (${now.year})', locked: widget.lockExtendedTrends),
                (mode: 2, label: 'Year (5Y)', locked: widget.lockExtendedTrends),
              ])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2.5),
                    child: InkWell(
                      onTap: () {
                        setState(() {
                          _periodMode = item.mode;
                          _selectedIndex = _defaultIndexForMode;
                        });
                      },
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
                        decoration: BoxDecoration(
                          color: _periodMode == item.mode
                              ? ac.green.withValues(alpha: ac.isDark ? 0.18 : 0.14)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: _periodMode == item.mode ? ac.green : ac.borderSubtle,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (item.locked) ...[
                              Icon(Icons.lock_outline_rounded, size: 11, color: ac.amber),
                              const SizedBox(width: 3),
                            ],
                            Flexible(
                              child: Text(
                                item.label,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: _periodMode == item.mode ? FontWeight.bold : FontWeight.w600,
                                  color: _periodMode == item.mode ? ac.green : ac.captionSubtle,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),

          _wrapChartSwipeZone(
            isExtendedLocked
                ? Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 22),
                    decoration: BoxDecoration(
                      color: ac.candlestickInnerBox,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: ac.amber.withValues(alpha: 0.35)),
                    ),
                    child: Column(
                      children: [
                        Icon(Icons.lock_outline_rounded, size: 28, color: ac.amber),
                        const SizedBox(height: 8),
                        Text(
                          'Focus Partners Only',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: ac.titleOnBanner),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          isMonthMode
                              ? 'Month (${now.year}) discipline candles are visible to confirmed Focus Partners only.'
                              : 'Last 5-year discipline candles are visible to confirmed Focus Partners only.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 11, color: ac.bodySubtle),
                        ),
                      ],
                    ),
                  )
                : SizedBox(
                    height: 100,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: List.generate(list.length, (idx) {
                        final pct = list[idx];
                        final isLive = idx == liveIndex;
                        final isSelected = idx == safeIndex;
                        final isGreen = pct >= 60;
                        final color = isGreen
                            ? ac.green
                            : (pct >= 40 ? ac.candlestickAmber : Colors.redAccent);
                        final textColor = isGreen
                            ? ac.green
                            : (pct >= 40 ? ac.candlestickAmberText : Colors.redAccent);

                        return Expanded(
                          child: InkWell(
                            onTap: () => setState(() => _selectedIndex = idx),
                            borderRadius: BorderRadius.circular(6),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              padding: EdgeInsets.symmetric(horizontal: isMonthMode ? 1.5 : 3, vertical: 2),
                              decoration: BoxDecoration(
                                color: isSelected ? ac.candlestickSelectedTile : Colors.transparent,
                                borderRadius: BorderRadius.circular(6),
                                border: isSelected
                                    ? Border.all(color: ac.green.withValues(alpha: 0.6), width: 1)
                                    : null,
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      '${pct.toStringAsFixed(0)}%',
                                      style: TextStyle(
                                        fontSize: isMonthMode ? 7.5 : 9,
                                        fontWeight: isLive || isSelected ? FontWeight.w900 : FontWeight.bold,
                                        color: isSelected ? ac.candlestickDayTextSelected : textColor,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Container(
                                    width: isMonthMode ? 10 : 16,
                                    height: pct <= 0.5
                                        ? 3.0
                                        : (4.0 + (pct.clamp(0.0, 100.0) / 100.0) * 60.0),
                                    decoration: BoxDecoration(
                                      color: pct <= 0.5 ? color.withValues(alpha: 0.45) : color,
                                      borderRadius: BorderRadius.circular(3),
                                      border: isLive
                                          ? Border.all(color: ac.candlestickTodayOutline, width: 1.5)
                                          : (isSelected
                                              ? Border.all(color: ac.candlestickSelectedOutline, width: 1.2)
                                              : null),
                                      boxShadow: isLive
                                          ? [
                                              BoxShadow(
                                                color: ac.green.withValues(alpha: ac.isDark ? 0.8 : 0.45),
                                                blurRadius: 6,
                                              ),
                                            ]
                                          : (isSelected
                                              ? [
                                                  BoxShadow(
                                                    color: color.withValues(alpha: 0.5),
                                                    blurRadius: 4,
                                                  ),
                                                ]
                                              : null),
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      labels[idx],
                                      style: TextStyle(
                                        fontSize: isMonthMode ? 7.5 : 8.5,
                                        fontWeight: isLive || isSelected ? FontWeight.bold : FontWeight.normal,
                                        color: isLive
                                            ? ac.green
                                            : (isSelected ? ac.candlestickDayTextSelected : ac.candlestickDayTextIdle),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ),
          ),
          if (!isExtendedLocked) ...[
            const SizedBox(height: 12),

            // Persistent Selected Candle Details Box
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: ac.candlestickInnerBox,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isSelectedLive ? ac.green.withValues(alpha: 0.35) : ac.borderSubtle,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: (selectedPct >= 60
                              ? ac.green
                              : (selectedPct >= 40 ? ac.candlestickAmber : Colors.redAccent))
                          .withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      isSelectedLive ? Icons.radio_button_checked : Icons.calendar_today_rounded,
                      size: 16,
                      color: selectedPct >= 60
                          ? ac.green
                          : (selectedPct >= 40 ? ac.candlestickAmberText : Colors.redAccent),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                detailHeading,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: ac.titleOnBanner,
                                ),
                              ),
                            ),
                            if (isSelectedLive) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                decoration: BoxDecoration(
                                  color: ac.green.withValues(alpha: ac.isDark ? 0.2 : 0.14),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  'LIVE',
                                  style: TextStyle(
                                    fontSize: 8,
                                    fontWeight: FontWeight.w900,
                                    color: ac.green,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          detailPrimary,
                          style: TextStyle(fontSize: 11, color: ac.bodySubtle),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          detailNote,
                          style: TextStyle(
                            fontSize: 10,
                            color: ac.greenSubtleNote,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class PeerProfileScreen extends StatefulWidget {
  final String peerId;
  final String peerName;
  final String peerAvatar;
  final String peerCategory;

  const PeerProfileScreen({
    super.key,
    required this.peerId,
    required this.peerName,
    required this.peerAvatar,
    required this.peerCategory,
  });

  @override
  State<PeerProfileScreen> createState() => _PeerProfileScreenState();
}

class _PeerProfileScreenState extends State<PeerProfileScreen> {
  final SwipeExclusionController _chartSwipeExclusion = SwipeExclusionController();
  bool _isFriend = false;
  bool _isRequestSent = false;
  bool _isMuted = false;
  bool _isBlocked = false;

  List<double> _peerProgressList = const [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
  List<double> _peerMonthlyList = List<double>.filled(12, 0.0);
  List<double> _peerYearlyList = List<double>.filled(5, 0.0);
  int _todaySeconds = 0;
  int _distractionsCount = 0;
  bool _isLockedIn = false;
  late String _peerAvatar = widget.peerAvatar;
  DateTime? _lastActiveAt;
  bool _loadingProfile = true;

  @override
  void initState() {
    super.initState();
    _checkStatus();
    _loadPeerLiveStats();
  }

  Future<void> _loadPeerLiveStats() async {
    try {
      final remote = await ArenaLiveService.instance.fetchProfile(widget.peerId);
      if (remote != null && mounted) {
        final recentRaw = remote['recent_progress'] as List<dynamic>? ?? [];
        final unpacked = ArenaProgressCodec.unpack(
          recentRaw.map((e) => (e as num).toDouble()).toList(),
        );
        final todaySec = (remote['today_seconds'] as num?)?.toInt() ?? 0;
        final distractions = (remote['distractions_count'] as num?)?.toInt() ?? 0;
        final remoteAvatar = remote['avatar']?.toString();
        final lastActiveRaw = remote['last_active_at']?.toString();
        final lastActive = lastActiveRaw != null ? DateTime.tryParse(lastActiveRaw)?.toLocal() : null;

        setState(() {
          _peerProgressList = unpacked.days7;
          _peerMonthlyList = unpacked.months12;
          _peerYearlyList = unpacked.years5;
          _todaySeconds = todaySec;
          _distractionsCount = distractions;
          _isLockedIn = unpacked.isLockedIn;
          if (remoteAvatar != null && remoteAvatar.isNotEmpty) {
            _peerAvatar = remoteAvatar;
          }
          _lastActiveAt = lastActive;
          _loadingProfile = false;
        });
        return;
      }
    } catch (e) {
      debugPrint('Error loading peer live stats: $e');
    }
    if (mounted) setState(() => _loadingProfile = false);
  }

  Future<void> _checkStatus() async {
    final prof = await CommunityProfileService.instance.loadProfile();
    final muted = await CommunityProfileService.instance.isUserMuted(widget.peerId);
    final blocked = await CommunityProfileService.instance.isUserBlocked(widget.peerId);
    bool isSent = prof.sentFriendRequests.contains(widget.peerId);
    bool isFriend = prof.friends.contains(widget.peerId);

    try {
      final snapshot = await ArenaLiveService.instance.fetchFriendRelationshipSnapshot(prof.peerId);
      if (snapshot != null) {
        isFriend = snapshot.friends.contains(widget.peerId) || isFriend;
        isSent = !isFriend && snapshot.sent.contains(widget.peerId);
        if (isFriend && !prof.friends.contains(widget.peerId)) {
          await CommunityProfileService.instance.addFriend(widget.peerId);
        }
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        _isFriend = isFriend;
        _isRequestSent = isSent;
        _isMuted = muted;
        _isBlocked = blocked;
      });
    }
  }

  String get displayId => 'DA-${widget.peerId.replaceAll('peer_', '').toUpperCase()}';

  @override
  Widget build(BuildContext context) {
    final ac = ArenaColors.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Focus Partner Profile', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.share_rounded),
            tooltip: 'Share User ID',
            onPressed: () {
              Clipboard.setData(ClipboardData(text: displayId));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Copied User ID: $displayId'), duration: const Duration(seconds: 2)),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.chat_bubble_rounded),
            tooltip: 'Chat',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => P2pChatScreen(
                    peerId: widget.peerId,
                    peerName: widget.peerName,
                    peerAvatar: widget.peerAvatar,
                    peerCategory: widget.peerCategory,
                  ),
                ),
              );
            },
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (val) async {
              if (val == 'mute') {
                if (_isMuted) {
                  await CommunityProfileService.instance.unmuteUser(widget.peerId);
                  setState(() => _isMuted = false);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Unmuted ${widget.peerName}')));
                  }
                } else {
                  await CommunityProfileService.instance.muteUser(widget.peerId);
                  setState(() => _isMuted = true);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Muted ${widget.peerName}')));
                  }
                }
              } else if (val == 'block') {
                if (_isBlocked) {
                  await CommunityProfileService.instance.unblockUser(widget.peerId);
                  setState(() => _isBlocked = false);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Unblocked ${widget.peerName}')));
                  }
                } else {
                  await CommunityProfileService.instance.blockUser(widget.peerId);
                  setState(() => _isBlocked = true);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Blocked ${widget.peerName}')));
                  }
                }
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'mute',
                child: Row(
                  children: [
                    Icon(_isMuted ? Icons.notifications_active_rounded : Icons.notifications_off_rounded, size: 18),
                    const SizedBox(width: 8),
                    Text(_isMuted ? 'Unmute Partner' : 'Mute Notifications'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'block',
                child: Row(
                  children: [
                    Icon(_isBlocked ? Icons.check_circle_outline_rounded : Icons.block_rounded, size: 18, color: Colors.redAccent),
                    const SizedBox(width: 8),
                    Text(_isBlocked ? 'Unblock User' : 'Block User', style: const TextStyle(color: Colors.redAccent)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: HorizontalSwipeRegion(
        exclusionController: _chartSwipeExclusion,
        onSwipeBackward: () => Navigator.of(context).pop(),
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          children: [
          // Header Card
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: ac.peerHeaderGradient,
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: ac.green.withValues(alpha: 0.3)),
            ),
            child: Column(
              children: [
                ArenaAvatar(
                  peerId: widget.peerId,
                  emoji: _peerAvatar,
                  radius: 40,
                  backgroundColor: ac.avatarTrackBg,
                ),
                const SizedBox(height: 10),
                Text(
                  widget.peerName,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: ac.titleOnBanner),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: ac.darkContainerBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: ac.borderSubtle),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.access_time_rounded, size: 13, color: ac.cyan),
                      const SizedBox(width: 5),
                      Text(
                        ArenaOwnerConfig.formatArenaLastActive(_lastActiveAt),
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: ac.bodySubtle),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(
                        color: ac.green.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: ac.green.withValues(alpha: 0.4)),
                      ),
                      child: Text(
                        widget.peerCategory,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: ac.green),
                      ),
                    ),
                    if (_isFriend && _isLockedIn)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(
                          color: ac.amber.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: ac.amber.withValues(alpha: 0.45)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.lock_rounded, size: 12, color: ac.amber),
                            const SizedBox(width: 4),
                            Text(
                              'Locked In',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: ac.amber),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                if (_loadingProfile)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: SizedBox(
                      height: 2,
                      width: 100,
                      child: LinearProgressIndicator(color: ac.green, backgroundColor: ac.avatarTrackBg),
                    ),
                  ),
                const SizedBox(height: 12),

                // Encrypted User ID banner
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: ac.darkContainerBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: ac.borderSubtle),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'ENCRYPTED USER ID',
                            style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: ac.green, letterSpacing: 1.0),
                          ),
                          Text(
                            displayId,
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: 1.1, color: ac.titleOnBanner),
                          ),
                        ],
                      ),
                      IconButton.filledTonal(
                        icon: const Icon(Icons.copy_rounded, size: 16),
                        tooltip: 'Copy ID',
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: displayId));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Copied User ID: $displayId'), duration: const Duration(seconds: 2)),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Interactive Candlestick Discipline Trend (7 Days | Month | Year)
          InteractiveCandlestickCard(
            progressList: _peerProgressList,
            monthlyProgress: _peerMonthlyList,
            yearlyProgress: _peerYearlyList,
            lockExtendedTrends: !_isFriend,
            todaySeconds: _todaySeconds,
            distractionsCount: _distractionsCount,
            title: 'CANDLESTICK DISCIPLINE TREND',
            exclusionController: _chartSwipeExclusion,
            subtitle: _lastActiveAt != null
                ? ArenaOwnerConfig.formatArenaLastActive(_lastActiveAt)
                : 'Arena focus trend synced via Supabase',
          ),
          const SizedBox(height: 8),

          // 100% Strict Privacy Notice
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: ac.subtleContainerBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: ac.borderVerySubtle),
            ),
            child: Row(
              children: [
                Icon(Icons.privacy_tip_rounded, size: 20, color: ac.green),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Daily tasks and memory journal notes are 100% strictly private to each student. Mutual accountability is shared through Candlestick discipline trends.',
                    style: TextStyle(fontSize: 11, color: ac.bodySubtle),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Actions
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: ac.greenStrong,
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => P2pChatScreen(
                    peerId: widget.peerId,
                    peerName: widget.peerName,
                    peerAvatar: widget.peerAvatar,
                    peerCategory: widget.peerCategory,
                  ),
                ),
              );
            },
            icon: const Icon(Icons.chat_bubble_rounded),
            label: const Text('Send Message / Chat', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          ),
          const SizedBox(height: 10),

          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              side: BorderSide(
                color: _isFriend
                    ? Colors.redAccent.withValues(alpha: 0.6)
                    : (_isRequestSent ? ac.amber : ac.green),
              ),
              foregroundColor: _isFriend
                  ? Colors.redAccent
                  : (_isRequestSent ? ac.amber : ac.green),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: () async {
              final sm = ScaffoldMessenger.of(context);
              final myProf = await CommunityProfileService.instance.loadProfile();
              if (_isFriend) {
                await CommunityProfileService.instance.removeFriend(widget.peerId);
                await ArenaLiveService.instance.cancelFriendRequest(senderId: myProf.peerId, receiverId: widget.peerId);
                await ArenaLiveService.instance.cancelFriendRequest(senderId: widget.peerId, receiverId: myProf.peerId);
                if (mounted) setState(() => _isFriend = false);
                sm.showSnackBar(
                  SnackBar(content: Text('Removed ${widget.peerName} from focus partners')),
                );
              } else if (_isRequestSent) {
                await CommunityProfileService.instance.cancelSentFriendRequest(widget.peerId);
                await ArenaLiveService.instance.cancelFriendRequest(senderId: myProf.peerId, receiverId: widget.peerId);
                if (mounted) setState(() => _isRequestSent = false);
                sm.showSnackBar(
                  SnackBar(content: Text('Cancelled friend request to ${widget.peerName}')),
                );
              } else {
                await CommunityProfileService.instance.sendFriendRequest(widget.peerId);
                await ArenaLiveService.instance.sendFriendRequest(senderId: myProf.peerId, receiverId: widget.peerId);
                if (mounted) setState(() => _isRequestSent = true);
                sm.showSnackBar(
                  SnackBar(
                    content: Text('Friend request sent to ${widget.peerName}! 🤝'),
                    backgroundColor: Colors.green.shade800,
                  ),
                );
              }
            },
            icon: Icon(
              _isFriend
                  ? Icons.person_remove_rounded
                  : (_isRequestSent ? Icons.hourglass_top_rounded : Icons.person_add_rounded),
            ),
            label: Text(
              _isFriend
                  ? 'Remove Focus Partner'
                  : (_isRequestSent ? 'Request Sent (Tap to Cancel)' : 'Add as Focus Partner'),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(height: 20),
        ],
        ),
      ),
    );
  }
}
