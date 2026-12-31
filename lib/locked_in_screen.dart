import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'community/horizontal_swipe_region.dart';
import 'distraction_service.dart';
import 'hardcore_setup_screen.dart';
import 'locked_in_account_service.dart';
import 'locked_in_i18n.dart';
import 'locked_in_record_screen.dart';
import 'permission_awareness_screen.dart';

export 'locked_in_record_screen.dart';

/// Formats a DateTime with weekday, calendar date, and 12-hour clock time.
String _formatLockedInDateTime(DateTime dt) {
  const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
  ];
  final wd = weekdays[dt.weekday - 1];
  final m = months[dt.month - 1];
  final h12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
  final ampm = dt.hour >= 12 ? 'PM' : 'AM';
  final minute = dt.minute.toString().padLeft(2, '0');
  return '$wd, $m ${dt.day}, ${dt.year} at ${h12.toString().padLeft(2, '0')}:$minute $ampm';
}

Future<void> _syncArenaLockedInFlag(bool isLockedIn) async {
  await LockedInAccountService.instance.syncLockedInStatus(isLockedIn);
}

class LockedInScreen extends StatefulWidget {
  final int initialTab;
  final LockedInAccount? account;
  final VoidCallback? onSwitchAccount;
  final VoidCallback? onToggleTheme;
  final Duration minSplashDuration;

  const LockedInScreen({
    super.key,
    this.initialTab = 0,
    this.account,
    this.onSwitchAccount,
    this.onToggleTheme,
    this.minSplashDuration = const Duration(milliseconds: 1500),
  });

  @override
  State<LockedInScreen> createState() => _LockedInScreenState();
}

({int tab, int subTab})? stepLockedInNavForward(int tab, int subTab) {
  if (tab == 0) return (tab: 1, subTab: 0);
  if (subTab < 2) return (tab: 1, subTab: subTab + 1);
  return null;
}

({int tab, int subTab})? stepLockedInNavBackward(int tab, int subTab) {
  if (tab == 1) {
    if (subTab > 0) return (tab: 1, subTab: subTab - 1);
    return (tab: 0, subTab: 0);
  }
  return null;
}

class _LockedInScreenState extends State<LockedInScreen>
    with WidgetsBindingObserver {
  late int _selectedTab; // 0 = Time Lock, 1 = Apps & Sites
  int _appsSitesSubTab = 0; // 0 = Apps, 1 = Remaining Quotas, 2 = Websites
  bool _loading = true;
  final ScrollController _scrollController = ScrollController();
  final SwipeExclusionController _lockedInSwipeExclusion =
      SwipeExclusionController();

  Future<void> _refreshUsageStats() async {
    final usage = await DistractionService.instance.getAppDailyUsage();
    if (mounted) {
      setState(() {
        _appDailyUsage.addAll(usage);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Screen time & remaining quotas refreshed!'),
          duration: Duration(seconds: 1),
        ),
      );
    }
  }

  // Permissions state
  bool _hasOverlay = false;
  bool _hasAccessibility = false;
  bool _hasDeviceAdmin = false;
  bool _hasBatteryOptimization = false;
  bool _hasDeviceOwner = false;
  bool _isActivatingShizuku = false;

  // Apps
  List<InstalledAppInfo> _allApps = [];
  final Set<String> _selectedPackages = {};
  String _searchQuery = '';
  final TextEditingController _searchCtrl = TextEditingController();

  // App daily usage limits (pkg -> limitMinutes)
  final Map<String, int> _appDailyLimits = {};
  final Map<String, int> _appDailyUsage = {};

  // Websites
  final Set<String> _blockedWebsites = {};
  bool _blockAdult = true;
  bool _blockGambling = true;
  bool _forceSafeSearch = true;
  final TextEditingController _websiteCtrl = TextEditingController();

  // Time Lock State: 'none', 'time_lock'
  String _lockedInMode = 'none';
  int _lockedInUntilEpoch = 0;
  DateTime _targetDateTime = DateTime.now().add(const Duration(days: 3));
  List<AppVerificationNotice> _guardNotices = [];
  List<Map<String, String>> _pendingGuardApps = [];
  Timer? _approvalPollTimer;

  bool get _isTimeLock =>
      _lockedInMode == 'time_lock' &&
      _lockedInUntilEpoch > DateTime.now().millisecondsSinceEpoch;

  static const Map<String, List<String>> _commonAppPresets = {
    'Other Browsers': [
      'com.mi.globalbrowser',
      'com.android.browser',
      'com.miui.browser',
      'mark.via.gp',
      'com.opera.browser',
      'com.opera.mini.native',
      'com.sec.android.app.sbrowser',
      'org.mozilla.firefox',
      'com.brave.browser',
      'com.microsoft.emmx',
      'com.duckduckgo.mobile.android',
      'com.ucmobile.intl',
      'com.ucmobile.lite',
      'com.pure.mini.browser',
      'com.transsion.phoenix',
    ],
    'Facebook': ['com.facebook.katana', 'com.facebook.lite'],
    'Facebook Lite': ['com.facebook.lite'],
    'Messenger': ['com.facebook.orca', 'com.facebook.mlite'],
    'Instagram': ['com.instagram.android'],
    'YouTube': ['com.google.android.youtube'],
    'TikTok': ['com.zhiliaoapp.musically'],
    'X / Twitter': ['com.twitter.android'],
    'Reddit': ['com.reddit.frontpage'],
  };

  static const List<String> _popularSocialMediaDomains = [
    'youtube.com/shorts',
    'facebook.com/reel',
    'instagram.com/reels',
    'facebook.com',
    'instagram.com',
    'tiktok.com',
    'x.com',
    'twitter.com',
    'reddit.com',
    'youtube.com',
    'snapchat.com',
    'pinterest.com',
    'linkedin.com',
    'twitch.tv',
    'discord.com',
    'netflix.com',
    'quora.com',
    'tumblr.com',
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _selectedTab = widget.initialTab.clamp(0, 1);
    DistractionService.instance.addListener(_onGuardStateUpdated);
    DistractionService.instance.registerEmergencyUnlockCallback(() {
      if (mounted) {
        _emergencyUnlock();
      }
    });
    _loadAllData();
    _checkPermissions();
    _refreshGuardRecords(syncRemote: true);
    _approvalPollTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!mounted) return;
      final hasPendingApproval = _guardNotices.any(
        (n) => n.effectiveStatus == 'pending_approval',
      );
      if (hasPendingApproval || _pendingGuardApps.isNotEmpty) {
        _refreshGuardRecords(syncRemote: true);
      }
    });
  }

  @override
  void dispose() {
    _approvalPollTimer?.cancel();
    DistractionService.instance.unregisterEmergencyUnlockCallback();
    DistractionService.instance.removeListener(_onGuardStateUpdated);
    WidgetsBinding.instance.removeObserver(this);
    _scrollController.dispose();
    _searchCtrl.dispose();
    _websiteCtrl.dispose();
    super.dispose();
  }

  void _onGuardStateUpdated() {
    _refreshGuardRecords(syncRemote: false);
  }

  Future<void> _refreshGuardRecords({bool syncRemote = false}) async {
    if (syncRemote) {
      final pending = await DistractionService.instance.getPendingInstalledApps();
      for (final app in pending) {
        final pkg = app['packageName'] ?? '';
        final name = app['appName'] ?? pkg;
        if (pkg.isNotEmpty) {
          await DistractionService.instance.verifyAndProcessInstalledApp(pkg, name);
        }
      }
      await DistractionService.instance.syncAppApprovalStatuses();
    }
    final notices = await DistractionService.instance.loadVerificationNotices();
    final pendingApps = await DistractionService.instance.getPendingInstalledApps();
    if (mounted) {
      setState(() {
        _guardNotices = notices;
        _pendingGuardApps = pendingApps;
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPermissions();
      _loadAllData();
      _refreshGuardRecords(syncRemote: true);
    }
  }

  Future<void> _checkPermissions() async {
    final overlay = await DistractionService.instance.canDrawOverlays();
    final access =
        await DistractionService.instance.isAccessibilityServiceEnabled();
    final admin = await DistractionService.instance.isDeviceAdminActive();
    final battery =
        await DistractionService.instance.isBatteryOptimizationIgnored();
    final owner = await DistractionService.instance.isDeviceOwner();
    if (mounted) {
      setState(() {
        _hasOverlay = overlay;
        _hasAccessibility = access;
        _hasDeviceAdmin = admin;
        _hasBatteryOptimization = battery;
        _hasDeviceOwner = owner;
      });
    }
  }


  bool _didInitialSplashDelay = false;

  Future<void> _loadAllData() async {
    final minSplash = (!_didInitialSplashDelay &&
            widget.minSplashDuration > Duration.zero)
        ? Future<void>.delayed(widget.minSplashDuration)
        : Future<void>.value();
    final installed = await DistractionService.instance.getInstalledApps();
    final savedApps = await DistractionService.instance.getDistractingApps();
    final savedLimits = await DistractionService.instance.getAppDailyLimits();
    final savedUsage = await DistractionService.instance.getAppDailyUsage();
    final siteData = await DistractionService.instance.getBlockedWebsites();
    final config = await DistractionService.instance.getLockedInConfig();
    await minSplash;
    _didInitialSplashDelay = true;

    if (mounted) {
      setState(() {
        _allApps = installed;
        _selectedPackages.addAll(savedApps);
        _appDailyLimits.addAll(savedLimits);
        _appDailyUsage.addAll(savedUsage);
        for (final pkg in savedApps) {
          if (!_appDailyLimits.containsKey(pkg)) {
            _appDailyLimits[pkg] = 0;
          }
        }
        _blockedWebsites
            .addAll(List<String>.from(siteData['websites'] as List? ?? []));
        _blockAdult = siteData['blockAdult'] as bool? ?? true;
        _blockGambling = siteData['blockGambling'] as bool? ?? true;
        _forceSafeSearch = siteData['forceSafeSearch'] as bool? ?? true;
        _lockedInMode = config['mode'] as String? ?? 'none';
        _lockedInUntilEpoch = config['untilEpoch'] as int? ?? 0;
        if (_isTimeLock) {
          _targetDateTime =
              DateTime.fromMillisecondsSinceEpoch(_lockedInUntilEpoch);
          _selectedTab = 0;
        }
        _loading = false;
      });
      unawaited(_syncArenaLockedInFlag(_isTimeLock));
    }
  }

  Future<void> _saveAppsAndWebsites({bool showMessage = true}) async {
    await DistractionService.instance
        .saveDistractingApps(_selectedPackages.toList());
    await DistractionService.instance
        .saveAppDailyLimits(_appDailyLimits);
    await DistractionService.instance.saveBlockedWebsites(
      _blockedWebsites.toList(),
      blockAdult: _blockAdult,
      blockGambling: _blockGambling,
      forceSafeSearch: _forceSafeSearch,
    );
    if (showMessage && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Apps and website rules saved successfully!'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  Future<int?> _promptAppQuotaSetup({
    required String titleName,
    required int initialLimit,
    int usedMin = 0,
    bool isFirstTimeSetup = false,
  }) async {
    int draftLimit = initialLimit;
    final presetOptions = [0, 15, 20, 30, 45, 60, 90, 120];
    final TextEditingController customCtrl = TextEditingController(
      text: presetOptions.contains(initialLimit) ? '' : '$initialLimit',
    );

    final result = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final remainingSec = (draftLimit * 60) - (usedMin * 60);
          final isLocked = draftLimit > 0 && remainingSec <= 0;
          final remMin =
              (draftLimit > 0 && remainingSec > 0) ? (remainingSec / 60).ceil() : 0;
          return AlertDialog(
            title: Row(
              children: [
                const Icon(Icons.timer_outlined, color: Color(0xFF20B77A), size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isFirstTimeSetup
                        ? 'Set Block / Quota: $titleName'
                        : 'Daily Quota: $titleName',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    usedMin > 0
                        ? 'Choose daily quota before locking.\nUsed today: ${usedMin}m • ${draftLimit > 0 ? (isLocked ? "Currently Locked (0m left)" : "$remMin mins left before lock") : "0m Full Block"}\n(e.g. 30m for classes, 0m for full block)'
                        : 'Set how many minutes this app can be used each day during Locked In mode.\n(e.g. 30m for classes, 0m for full block)',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).brightness == Brightness.dark
                          ? Colors.white70
                          : const Color(0xFF334155),
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ...presetOptions.map((mins) {
                        final isSel =
                            draftLimit == mins && customCtrl.text.trim().isEmpty;
                        return ChoiceChip(
                          key: ValueKey('quota_chip_$mins'),
                          label: Text(mins == 0 ? '0m (Full Block)' : '${mins}m'),
                          selected: isSel,
                          selectedColor: mins == 0
                              ? Colors.red.withValues(alpha: 0.25)
                              : const Color(0x3320B77A),
                          onSelected: (val) {
                            if (val) {
                              setDialogState(() {
                                draftLimit = mins;
                                customCtrl.clear();
                              });
                            }
                          },
                        );
                      }),
                      if (!presetOptions.contains(draftLimit) && draftLimit > 0)
                        ChoiceChip(
                          label: Text('${draftLimit}m (Custom)'),
                          selected: true,
                          selectedColor: const Color(0x3320B77A),
                          onSelected: (_) {},
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Divider(height: 16),
                  const Text(
                    'Or enter custom minutes:',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF20B77A),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    key: const ValueKey('quota_custom_input'),
                    controller: customCtrl,
                    keyboardType: TextInputType.number,
                    onChanged: (raw) {
                      final parsed = int.tryParse(raw.trim());
                      if (parsed != null && parsed >= 0 && parsed <= 1440) {
                        setDialogState(() => draftLimit = parsed);
                      }
                    },
                    decoration: InputDecoration(
                      hintText: 'e.g. 5, 10, 25, 180, 240',
                      isDense: true,
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                key: const ValueKey('quota_cancel_btn'),
                onPressed: () => Navigator.pop(ctx, null),
                child: const Text('Cancel'),
              ),
              FilledButton(
                key: const ValueKey('quota_confirm_btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF20B77A),
                  foregroundColor: Colors.black,
                ),
                onPressed: () {
                  final raw = customCtrl.text.trim();
                  int finalVal = draftLimit;
                  if (raw.isNotEmpty) {
                    final parsed = int.tryParse(raw);
                    if (parsed == null || parsed < 0 || parsed > 1440) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                              'Please enter a valid number of minutes (0 - 1440).'),
                          duration: Duration(seconds: 2),
                        ),
                      );
                      return;
                    }
                    finalVal = parsed;
                  }
                  Navigator.pop(ctx, finalVal);
                },
                child: Text(isFirstTimeSetup ? 'Confirm & Lock' : 'Confirm'),
              ),
            ],
          );
        },
      ),
    );
    customCtrl.dispose();
    return result;
  }

  Future<void> _showAppLimitDialog(InstalledAppInfo app) async {
    if (_isTimeLock) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cannot change app daily quota while Time Lock is active!'),
        ),
      );
      return;
    }

    final currentLimit = _appDailyLimits[app.packageName] ?? 0;
    final usedSec = _appDailyUsage[app.packageName] ?? 0;
    final usedMin = (usedSec / 60).floor();
    final chosen = await _promptAppQuotaSetup(
      titleName: app.appName,
      initialLimit: currentLimit,
      usedMin: usedMin,
      isFirstTimeSetup: false,
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _appDailyLimits[app.packageName] = chosen;
    });
    await _saveAppsAndWebsites(showMessage: false);
  }

  String _formatDateTime(DateTime dt) => _formatLockedInDateTime(dt);

  String _remainingTime() {
    final diff = _targetDateTime.difference(DateTime.now());
    if (diff.isNegative) return 'Completed';
    final days = diff.inDays;
    final hours = diff.inHours % 24;
    final mins = diff.inMinutes % 60;
    if (days > 0) return '$days days, $hours hrs remaining';
    if (hours > 0) return '$hours hrs, $mins mins remaining';
    return '$mins mins remaining';
  }

  Future<void> _pickTargetDateTime() async {
    if (_isTimeLock) return;
    final now = DateTime.now();
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: _targetDateTime.isAfter(now)
          ? _targetDateTime
          : now.add(const Duration(days: 1)),
      firstDate: now,
      lastDate: DateTime(now.year + 5),
    );
    if (pickedDate == null || !mounted) return;

    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_targetDateTime),
    );
    if (pickedTime == null || !mounted) return;

    setState(() {
      _targetDateTime = DateTime(
        pickedDate.year,
        pickedDate.month,
        pickedDate.day,
        pickedTime.hour,
        pickedTime.minute,
      );
    });
  }

  void _openPermissionAwareness([String? permissionId]) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PermissionAwarenessPage(focusPermissionId: permissionId),
      ),
    );
  }

  Widget _buildPermissionCheckRow({
    required String title,
    required String description,
    required bool isGranted,
    required Future<void> Function() onFix,
    VoidCallback? onExplain,
    String? customActionText,
    bool isLoading = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(
            isGranted ? Icons.check_circle_rounded : Icons.error_outline_rounded,
            color: isGranted ? const Color(0xFF20B77A) : Colors.orangeAccent,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
                Text(
                  description,
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ),
          ),
          if (onExplain != null)
            IconButton(
              tooltip: LockedInI18n.tr(
                'What is this permission & how safe?',
                'এই পারমিশন কী ও কতটুকু নিরাপদ?',
              ),
              visualDensity: VisualDensity.compact,
              icon: const Icon(
                Icons.info_outline_rounded,
                size: 18,
                color: Colors.grey,
              ),
              onPressed: onExplain,
            ),
          const SizedBox(width: 4),
          if (isGranted)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0x2220B77A),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                LockedInI18n.tr('ACTIVE ✓', 'চালু ✓'),
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF20B77A),
                ),
              ),
            )
          else
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.orangeAccent,
                side: const BorderSide(color: Colors.orangeAccent),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                visualDensity: VisualDensity.compact,
              ),
              onPressed: isLoading
                  ? null
                  : () async {
                      await onFix();
                      Future.delayed(const Duration(seconds: 1), _checkPermissions);
                    },
              child: isLoading
                  ? const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.orangeAccent),
                    )
                  : Text(customActionText ?? 'Turn ON', style: const TextStyle(fontSize: 11)),
            ),
        ],
      ),
    );
  }

  Future<void> _handleActivateShizuku({bool autoRemoveUsers = false}) async {
    setState(() => _isActivatingShizuku = true);
    try {
      final status = await DistractionService.instance.checkShizukuStatus();
      final isRunning = status['isRunning'] as bool? ?? false;
      final isOwner = status['isDeviceOwner'] as bool? ?? false;

      if (isOwner) {
        setState(() {
          _hasDeviceOwner = true;
          _isActivatingShizuku = false;
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Color(0xFF20B77A),
              content: Text('🛡️ DayAura is already Device Owner!'),
            ),
          );
        }
        return;
      }

      if (!isRunning) {
        setState(() => _isActivatingShizuku = false);
        if (mounted) {
          _showShizukuNotRunningDialog();
        }
        return;
      }

      final res = await DistractionService.instance.activateDeviceOwnerViaShizuku(
        autoRemoveUsers: autoRemoveUsers,
      );
      final success = res['success'] as bool? ?? false;
      final isOwnerNow = res['isDeviceOwner'] as bool? ?? false;
      final output = res['output']?.toString() ?? '';
      final needPerm = res['needPermission'] as bool? ?? false;
      final severalUsers = res['severalUsers'] as bool? ?? false;
      final hasAccounts = res['hasAccounts'] as bool? ?? false;

      setState(() {
        _hasDeviceOwner = isOwnerNow;
        _isActivatingShizuku = false;
      });

      if (mounted) {
        if (isOwnerNow) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Color(0xFF20B77A),
              content: Text('🎉 Unbreakable Device Owner ACTIVATED successfully!'),
            ),
          );
        } else if (needPerm) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Colors.orange,
              content: Text('Shizuku permission requested. Tap "Allow" in Shizuku, then tap Activate again.'),
              duration: Duration(seconds: 4),
            ),
          );
        } else if (severalUsers || output.toLowerCase().contains('several users')) {
          _showSeveralUsersDialog();
        } else if (hasAccounts || output.toLowerCase().contains('account')) {
          final accountsList = (res['accounts'] as List?)?.map((e) => e.toString()).toList() ?? <String>[];
          _showAccountsRemovalDialog(accountsList);
        } else {
          _showShizukuErrorDialog(output.isNotEmpty ? output : (res['message']?.toString() ?? 'Failed to activate Device Owner.'));
        }
      }
    } catch (e) {
      setState(() => _isActivatingShizuku = false);
      if (mounted) {
        _showShizukuErrorDialog(e.toString());
      }
    }
  }

  void _showSeveralUsersDialog() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.people_outline_rounded, color: Colors.orangeAccent),
            SizedBox(width: 8),
            Expanded(child: Text('Dual Apps / Extra Profile Found')),
          ],
        ),
        content: const Text(
          'Android does not allow setting Device Owner while secondary user profiles exist on the phone.\n\n'
          'Common reasons on Xiaomi / MIUI:\n'
          '• Xiaomi Dual Apps (User 999 cloned profile)\n'
          '• Second Space or Guest User\n\n'
          'Quick 1-Click Fix:\n'
          'Tap "Auto-Remove & Activate" below to automatically remove secondary user profile via Shizuku, or manually delete Dual Apps in phone Settings.',
          style: TextStyle(fontSize: 13, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: () {
              Navigator.pop(ctx);
              DistractionService.instance.openDualAppsSettings();
            },
            child: const Text('Dual Apps Settings'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF20B77A)),
            onPressed: () {
              Navigator.pop(ctx);
              _handleActivateShizuku(autoRemoveUsers: true);
            },
            icon: const Icon(Icons.auto_fix_high_rounded, size: 16),
            label: const Text('Auto-Remove & Activate'),
          ),
        ],
      ),
    );
  }

  void _showShizukuNotRunningDialog() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.orangeAccent),
            SizedBox(width: 8),
            Text('Shizuku Not Running'),
          ],
        ),
        content: const Text(
          'Shizuku service is currently not running.\n\n'
          '1. Open the Shizuku app on your phone.\n'
          '2. Tap "Start" via Wireless Debugging.\n'
          '3. Once Shizuku says "Shizuku is running", come back here and tap "⚡ Activate" again.',
          style: TextStyle(fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF20B77A)),
            onPressed: () {
              Navigator.pop(ctx);
              DistractionService.instance.openShizukuApp();
            },
            icon: const Icon(Icons.open_in_new_rounded, size: 16),
            label: const Text('Open Shizuku'),
          ),
        ],
      ),
    );
  }

  void _showAccountsRemovalDialog([List<String> detectedAccounts = const []]) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.shield_rounded, color: Colors.orangeAccent),
            SizedBox(width: 8),
            Expanded(child: Text('Unbreakable Lock Setup')),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'To make DayAura 100% UNBREAKABLE so it CANNOT be deactivated from Device Admin settings, Android requires setting DayAura as "Device Owner".\n\n'
                'Android OS security allows setting Device Owner ONLY when "Accounts & Sync" is temporarily empty.',
                style: TextStyle(fontSize: 13, height: 1.45),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF20B77A).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFF20B77A).withValues(alpha: 0.3)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.check_circle_outline_rounded, size: 18, color: Color(0xFF20B77A)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Removing accounts from Accounts & Sync DOES NOT delete your WhatsApp chats, photos, or messages! It only temporarily unlinks sync.',
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).brightness == Brightness.dark
                              ? Colors.white
                              : const Color(0xFF0F172A),
                          height: 1.35,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (detectedAccounts.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  'Accounts currently blocking activation:',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).brightness == Brightness.dark
                        ? Colors.orangeAccent
                        : const Color(0xFFB45309),
                  ),
                ),
                const SizedBox(height: 4),
                ...detectedAccounts.map(
                  (acc) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        const Icon(Icons.arrow_right_rounded, size: 18, color: Colors.grey),
                        Expanded(
                          child: Text(
                            acc,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Theme.of(context).brightness == Brightness.dark
                                  ? Colors.white70
                                  : const Color(0xFF334155),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              const Text(
                'Steps to complete:\n'
                '1. Tap "Open Accounts Settings" below.\n'
                '2. Tap each account (WhatsApp, MicroG, Telegram, FB) and choose "Remove account".\n'
                '3. Return to DayAura and tap "⚡ Activate".\n'
                '4. Once active, reopen WhatsApp/Telegram — they will re-sync immediately with 100% of your data intact!',
                style: TextStyle(fontSize: 12, color: Colors.grey, height: 1.4),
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
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF20B77A)),
            onPressed: () {
              Navigator.pop(ctx);
              DistractionService.instance.openAccountsSettings();
            },
            icon: const Icon(Icons.open_in_new_rounded, size: 16),
            label: const Text('Open Accounts Settings'),
          ),
        ],
      ),
    );
  }

  void _showShizukuErrorDialog(String error) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.info_outline_rounded, color: Color(0xFF20B77A), size: 24),
            SizedBox(width: 8),
            Text('Device Owner Info'),
          ],
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Device Owner is an OPTIONAL hardware layer.\n\n'
              'Android OS blocks Device Owner activation whenever personal accounts (Google, Xiaomi Account, Telegram, etc.) are logged into the phone.\n\n'
              '✅ DAYAURA IS ALREADY 100% ACTIVE!\n'
              'Your Accessibility Service, Screen Overlay, and Battery Exemption are all active. DayAura will strictly lock Facebook Lite, YouTube Shorts, and all distracting apps autonomously without needing Device Owner.\n\n'
              'You DO NOT need to remove your accounts or change any developer settings.',
              style: TextStyle(fontSize: 13, height: 1.45),
            ),
          ],
        ),
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF20B77A)),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Got it! Continue Lock'),
          ),
        ],
      ),
    );
  }

  void _showPermissionDialog() {
    final missing = <String>[];
    if (!_hasOverlay) missing.add('• 1. Screen Overlay (Display over other apps)');
    if (!_hasAccessibility) missing.add('• 2. DayAura Browser Guard (Accessibility Service)');

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.security_rounded, color: Colors.orangeAccent, size: 26),
            SizedBox(width: 8),
            Text('Permissions Needed'),
          ],
        ),
        content: Text(
          'To ensure distracting apps and websites are blocked autonomously even when DayAura is closed, the following permissions must be enabled:\n\n'
          '${missing.join('\n')}\n\n'
          'Please tap "Turn ON" in the checklist on this screen to activate them.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK, Got It'),
          ),
        ],
      ),
    );
  }

  Future<void> _activateTimeLock() async {
    final now = DateTime.now();
    if (_targetDateTime.isBefore(now.add(const Duration(minutes: 5)))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Target time must be at least 5 minutes in the future.'),
        ),
      );
      return;
    }

    if (_selectedPackages.isEmpty && _blockedWebsites.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select at least one app or website to block first!'),
        ),
      );
      return;
    }

    await _checkPermissions();
    if (!mounted) return;
    if (!_hasOverlay || !_hasAccessibility) {
      _showPermissionDialog();
      return;
    }

    if (!_hasDeviceAdmin) {
      final proceedWithoutAdmin = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.shield_outlined, color: Colors.blueAccent, size: 26),
              SizedBox(width: 8),
              Text('Anti-Uninstall Shield'),
            ],
          ),
          content: const Text(
            'Device Administrator is not yet active.\n\n'
            'DayAura Accessibility Guard is ACTIVE and will prevent uninstallation and settings tampering.\n\n'
            'Would you like to activate Device Admin as an extra shield, or proceed now?',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(ctx, false);
                DistractionService.instance.requestDeviceAdmin();
              },
              child: const Text('Activate Shield'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Proceed with Lock'),
            ),
          ],
        ),
      );
      if (proceedWithoutAdmin != true) return;
    }

    if (!mounted) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.redAccent, size: 28),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                '⚠️ STRICT HARDCORE TIME LOCK',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.redAccent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.redAccent.withValues(alpha: 0.4)),
                ),
                child: const Text(
                  '“যারা কোনোভাবেই নিজের ওপর কন্ট্রোল রাখতে পারতেছেন না তাদের জন্য Locked In অপশন। নরমাল ইউজারদের Locked In-এ ক্লিক করার জন্য নিরুৎসাহিত করতেছি। আবার বলছি, আপনি আপনার ওপর যদি ন্যূনতম কন্ট্রোল রাখতে পারেন তাহলে Locked In-এ একটা সিঙ্গেল ক্লিক করবেন না।”',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.redAccent,
                    height: 1.4,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'You are activating TIME LOCK until:\n${_formatDateTime(_targetDateTime)}',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              const SizedBox(height: 10),
              Text(
                '• You CANNOT remove or edit blocked apps & websites.\n'
                '• You CANNOT snooze or bypass focus alerts (0 Snooze).\n'
                '• You CANNOT uninstall DayAura (Anti-Uninstall active).\n'
                '• Settings tampering & cleaner whitelist unlock are BLOCKED.\n'
                '• SafeSearch & Cloudflare Web Shield are FORCED.\n\n'
                '📌 Xiaomi/MIUI User Checklist:\n'
                '1. Recent Apps-e DayAura card long-press kore Padlock (Lock 🔒) icon din.\n'
                '2. Security ➔ Boost speed ➔ Lock apps theke DayAura on rakhun.\n'
                '3. Device Admin deactivate korar cheshta korle screen auto-lock hoye jabe.',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).brightness == Brightness.dark
                      ? Colors.white70
                      : const Color(0xFF334155),
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE53935)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Yes, Lock Me In'),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    await _saveAppsAndWebsites(showMessage: false);
    await DistractionService.instance.prepareVpn();

    final epoch = _targetDateTime.millisecondsSinceEpoch;
    await DistractionService.instance.registerTimeLockStart();
    await DistractionService.instance.setLockedInMode(
      mode: 'time_lock',
      untilEpoch: epoch,
    );
    _syncArenaLockedInFlag(true);

    setState(() {
      _lockedInMode = 'time_lock';
      _lockedInUntilEpoch = epoch;
      _guardNotices = [];
      _pendingGuardApps = [];
    });

    if (mounted) {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogCtx) => AlertDialog(
          backgroundColor: const Color(0xFF1E2420),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: const Color(0xFF22C55E).withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.lock_rounded, color: Color(0xFF22C55E), size: 32),
              ),
              const SizedBox(height: 18),
              const Text(
                'Congratulation 🥳,\nYou are Locked In. Stay focused, Stay calm.\nand remember "you are the king of your own eyes."',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  height: 1.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF22C55E),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: const Text('OK', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                ),
              ),
            ],
          ),
        ),
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFFE53935),
          content: Text(
            '🔒 Time Lock is now ACTIVE until ${_formatDateTime(_targetDateTime)}',
          ),
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  Future<void> _emergencyUnlock() async {
    final unlocked = await showSharedDeveloperUnlockDialog(context);
    if (unlocked == true && mounted) {
      await DistractionService.instance.setLockedInMode(
        mode: 'none',
        untilEpoch: 0,
      );
      _syncArenaLockedInFlag(false);
      if (!mounted) return;
      setState(() {
        _lockedInMode = 'none';
        _lockedInUntilEpoch = 0;
        _guardNotices = [];
        _pendingGuardApps = [];
      });
      await _checkPermissions();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF20B77A),
          content: Text('🔓 Time Lock successfully deactivated!'),
        ),
      );
    }
  }

  void _addCustomWebsite() {
    if (_isTimeLock) return;
    final text = _websiteCtrl.text.trim().toLowerCase();
    if (text.isEmpty) return;
    String clean = text
        .replaceAll('https://', '')
        .replaceAll('http://', '')
        .replaceAll('www.', '')
        .trim();
    clean = clean.replaceAll(RegExp(r'/+$'), '');
    if (clean.isNotEmpty) {
      setState(() {
        _blockedWebsites.add(clean);
        _websiteCtrl.clear();
      });
      _saveAppsAndWebsites(showMessage: false);
    }
  }

  void _showLinkedAccountDialog() {
    final acc = widget.account;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.verified_user_rounded, color: Color(0xFF20B77A)),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Linked DayAura Account',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (acc != null) ...[
              Text(
                acc.nickname,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(
                'Arena ID: ${acc.displayId}',
                style: const TextStyle(
                  fontSize: 13,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF20B77A),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Your Locked In status badge syncs automatically to your DayAura Arena profile when Time Lock is active.',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ] else
              const Text('No DayAura backup account linked.'),
            if (_isTimeLock) ...[
              const SizedBox(height: 10),
              const Text(
                '🔒 Switching accounts is blocked while Time Lock is active.',
                style: TextStyle(fontSize: 11.5, color: Colors.redAccent),
              ),
            ],
          ],
        ),
        actions: [
          if (widget.onSwitchAccount != null && !_isTimeLock)
            TextButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                widget.onSwitchAccount!();
              },
              icon: const Icon(Icons.swap_horiz_rounded, size: 18),
              label: const Text('Switch Backup'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filtered = _allApps.where((app) {
      if (_searchQuery.isEmpty) return true;
      final q = _searchQuery.toLowerCase();
      return app.appName.toLowerCase().contains(q) ||
          app.packageName.toLowerCase().contains(q);
    }).toList();

    final headerIcon = _isTimeLock
        ? Icons.lock_rounded
        : Icons.lock_clock_rounded;
    final headerColor = _isTimeLock
        ? const Color(0xFFE53935)
        : theme.colorScheme.primary;

    return PopScope<Object?>(
      canPop: _selectedTab == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          final prev = stepLockedInNavBackward(_selectedTab, _appsSitesSubTab);
          if (prev != null) {
            setState(() {
              _selectedTab = prev.tab;
              _appsSitesSubTab = prev.subTab;
            });
          }
        }
      },
      child: ValueListenableBuilder<LockedInLang>(
        valueListenable: LockedInI18n.langNotifier,
        builder: (context, _, __) => _loading
            ? Scaffold(
                key: const ValueKey('locked_in_loading_splash'),
                backgroundColor: Colors.black,
                body: SizedBox.expand(
                  child: Image.asset(
                    'assets/icon/locked_in_splash.jpg',
                    fit: BoxFit.fill,
                    errorBuilder: (_, __, ___) => const Center(
                      child: CircularProgressIndicator(color: Color(0xFF20B77A)),
                    ),
                  ),
                ),
              )
            : Scaffold(
        body: HorizontalSwipeRegion(
          exclusionController: _lockedInSwipeExclusion,
          onSwipeForward: () {
            final next = stepLockedInNavForward(_selectedTab, _appsSitesSubTab);
            if (next != null) {
              setState(() {
                _selectedTab = next.tab;
                _appsSitesSubTab = next.subTab;
              });
            }
          },
          onSwipeBackward: () {
            final prev = stepLockedInNavBackward(_selectedTab, _appsSitesSubTab);
            if (prev != null) {
              setState(() {
                _selectedTab = prev.tab;
                _appsSitesSubTab = prev.subTab;
              });
            }
          },
          child: SafeArea(
            child: Column(
            children: [
              // Top Header
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 12, 6),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: headerColor.withValues(alpha: 0.2),
                      child: Icon(headerIcon, color: headerColor),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Text(
                                'Locked In',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(width: 6),
                              if (_isTimeLock)
                                Flexible(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.redAccent.withValues(alpha: 0.2),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Text(
                                      'TIME LOCK ACTIVE',
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.redAccent,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          Text(
                            _isTimeLock
                                ? 'Unlocks: ${_formatDateTime(_targetDateTime)}\n(${_remainingTime()})'
                                : (widget.account != null
                                    ? '${widget.account!.nickname} • ${widget.account!.displayId}'
                                    : 'Time Lock: Hardcore unbreakable distraction lock'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: _isTimeLock ? 11.5 : 11.5,
                              color: _isTimeLock
                                  ? Colors.redAccent
                                  : theme.colorScheme.onSurfaceVariant,
                              fontWeight: _isTimeLock ? FontWeight.w600 : FontWeight.normal,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const LockedInLanguageButton(),
                    const SizedBox(width: 4),
                    if (widget.onToggleTheme != null)
                      const LockedInThemeMenuButton(),
                    if (widget.account != null)
                      IconButton(
                        tooltip: 'Linked DayAura Account',
                        visualDensity: VisualDensity.compact,
                        onPressed: _showLinkedAccountDialog,
                        icon: const Icon(
                          Icons.account_circle_outlined,
                          size: 22,
                          color: Color(0xFF20B77A),
                        ),
                      ),
                    const SizedBox(width: 2),
                    _buildGuardRecordButton(),
                  ],
                ),
              ),

              // Tab bar switcher
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: SegmentedButton<int>(
                  segments: [
                    ButtonSegment(
                      value: 0,
                      label: Text(LockedInI18n.tr('Time Lock', 'টাইম লক')),
                      icon: const Icon(Icons.lock_clock_rounded, size: 16),
                    ),
                    ButtonSegment(
                      value: 1,
                      label: Text(LockedInI18n.tr('Apps & Sites', 'অ্যাপ ও সাইট')),
                      icon: const Icon(Icons.grid_view_rounded, size: 16),
                    ),
                  ],
                  selected: {_selectedTab},
                  onSelectionChanged: (set) =>
                      setState(() => _selectedTab = set.first),
                ),
              ),

              const Divider(height: 12),

              // Tab Body
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _selectedTab == 0
                        ? _buildTimeLockTab(theme, _scrollController)
                        : _buildAppsAndWebsitesTab(theme, _scrollController, filtered),
              ),
            ],
          ),
        ),
        ),
      ),
      ),
    );
  }

  // TAB 0: TIME LOCK (HARDCORE MODE)
  Widget _buildTimeLockTab(ThemeData theme, ScrollController scrollController) {
    final totalRules = _selectedPackages.length + _blockedWebsites.length;

    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      children: [
        if (_isTimeLock) ...[
          // ACTIVE TIME LOCK CARD
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: theme.brightness == Brightness.dark
                    ? const [Color(0xFF2C0A0A), Color(0xFF190505)]
                    : const [Color(0xFFFFF1F2), Color(0xFFFFE4E6)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.redAccent.withValues(alpha: 0.5), width: 1.5),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.lock_rounded, color: Colors.redAccent, size: 28),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'HARDCORE TIME LOCK ACTIVE',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.redAccent,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Unlocks on: ${_formatDateTime(_targetDateTime)}',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: theme.brightness == Brightness.dark
                        ? Colors.white
                        : const Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Time remaining: ${_remainingTime()}',
                  style: TextStyle(
                    fontSize: 13,
                    color: theme.brightness == Brightness.dark
                        ? Colors.redAccent.shade100
                        : const Color(0xFFB91C1C),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Divider(
                  height: 24,
                  color: theme.brightness == Brightness.dark ? Colors.white24 : Colors.black12,
                ),
                Text(
                  '🛡️ Anti-Uninstall Protection: ACTIVE\n'
                  '🚫 Alert Snooze: STRICTLY DISABLED\n'
                  '🌐 Browser Tab Neutralizer: about:blank active\n'
                  '⚙️ System Settings Tampering: BLOCKED\n'
                  '🔄 Runs 24/7 even when DayAura is closed',
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.brightness == Brightness.dark
                        ? Colors.white70
                        : const Color(0xFF334155),
                    height: 1.6,
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.brightness == Brightness.dark
                          ? Colors.orangeAccent
                          : const Color(0xFFB45309),
                      side: BorderSide(
                        color: theme.brightness == Brightness.dark
                            ? Colors.orangeAccent
                            : const Color(0xFFD97706),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: _emergencyUnlock,
                    icon: const Icon(Icons.vpn_key_rounded, size: 18),
                    label: const Text(
                      'Emergency Developer Unlock',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_selectedPackages.any((p) => (_appDailyLimits[p] ?? 0) > 0)) ...[
            const SizedBox(height: 14),
            _buildTimeLockQuotasCard(theme),
          ],
        ] else ...[
          // SETUP TIME LOCK CARD
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.redAccent.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.redAccent.withValues(alpha: 0.3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.shield_rounded, color: Colors.redAccent, size: 24),
                    const SizedBox(width: 8),
                    Text(
                      LockedInI18n.tr('Time Lock Mode', 'টাইম লক মোড'),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Colors.redAccent,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  LockedInI18n.tr(
                    'Google Parental Control style self-imposed lock. Once enabled, the selected time controls you. You CANNOT remove blocked apps/sites, CANNOT snooze alerts, and CANNOT uninstall DayAura until the timer ends.',
                    'সেলফ-কন্ট্রোল টাইম লক। একবার চালু করলে নির্ধারিত সময় শেষ না হওয়া পর্যন্ত ব্লক করা অ্যাপ/সাইট রিমুভ করতে বা লক ভাঙতে পারবেন না।',
                  ),
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),
          Text(
            LockedInI18n.tr(
              'Select Target Unlock Time:',
              'আনলকের লক্ষ্য সময় নির্ধারণ করুন:',
            ),
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 8),

          // Quick Duration Chips
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ActionChip(
                label: const Text('+1 Day'),
                onPressed: () => setState(() =>
                    _targetDateTime = DateTime.now().add(const Duration(days: 1))),
              ),
              ActionChip(
                label: const Text('+3 Days'),
                onPressed: () => setState(() =>
                    _targetDateTime = DateTime.now().add(const Duration(days: 3))),
              ),
              ActionChip(
                label: const Text('+7 Days (1 Week)'),
                onPressed: () => setState(() =>
                    _targetDateTime = DateTime.now().add(const Duration(days: 7))),
              ),
              ActionChip(
                label: const Text('+30 Days (1 Month)'),
                onPressed: () => setState(() =>
                    _targetDateTime = DateTime.now().add(const Duration(days: 30))),
              ),
            ],
          ),

          const SizedBox(height: 12),
          // Target Date/Time Display & Picker Card
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: _pickTargetDateTime,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: theme.dividerColor),
              ),
              child: Row(
                children: [
                  const Icon(Icons.calendar_month_rounded, color: Colors.redAccent),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          LockedInI18n.tr(
                            'Target Year : Month : Day : Hour',
                            'লক্ষ্য বছর : মাস : দিন : ঘণ্টা',
                          ),
                          style: const TextStyle(fontSize: 11, color: Colors.grey),
                        ),
                        Text(
                          _formatDateTime(_targetDateTime),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.edit_calendar_rounded, size: 20),
                ],
              ),
            ),
          ),

          const SizedBox(height: 14),

          // Selected Distractions Summary Card
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: theme.dividerColor.withValues(alpha: 0.5)),
            ),
            child: Row(
              children: [
                const Icon(Icons.checklist_rounded, color: Colors.redAccent),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        LockedInI18n.tr(
                          'Target Blocklist ($totalRules items)',
                          'ব্লকলিস্ট ($totalRulesটি আইটেম)',
                        ),
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      Text(
                        LockedInI18n.tr(
                          '${_selectedPackages.length} Apps • ${_blockedWebsites.length} Sites to strictly lock',
                          '${_selectedPackages.length}টি অ্যাপ • ${_blockedWebsites.length}টি সাইট লক থাকবে',
                        ),
                        style: const TextStyle(fontSize: 11, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() => _selectedTab = 1),
                  child: Text(LockedInI18n.tr('Edit ➔', 'পরিবর্তন ➔')),
                ),
              ],
            ),
          ),

          if (_selectedPackages.any((p) => (_appDailyLimits[p] ?? 0) > 0)) ...[
            const SizedBox(height: 14),
            _buildTimeLockQuotasCard(theme),
          ],

          const SizedBox(height: 14),

          // Psychological Warning & Mandatory Pre-Activation Card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.redAccent.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.redAccent.withValues(alpha: 0.4)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.report_problem_rounded, color: Colors.redAccent, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        LockedInI18n.tr(
                          'STRICT PSYCHOLOGICAL WARNING',
                          'কঠোর মনস্তাত্ত্বিক সতর্কতা',
                        ),
                        style: const TextStyle(
                          color: Colors.redAccent,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  LockedInI18n.tr(
                    '“This Locked In feature is built exclusively for individuals struggling with severe digital addiction who cannot maintain self-control through willpower alone. If you possess even minimal restraint, you are strongly advised NOT to activate Time Lock.”',
                    '“Locked In ফিচারটি শুধুমাত্র তাদের জন্য তৈরি যারা তীব্র ডিজিটাল আসক্তির কারণে নিজের ইচ্ছাশক্তি দিয়ে নিজেকে নিয়ন্ত্রণ করতে পারছেন না। আপনার সামান্যতম আত্মসংযম থাকলে Time Lock চালু না করার পরামর্শ দেওয়া হলো।”',
                  ),
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontStyle: FontStyle.italic,
                    color: Colors.redAccent,
                    height: 1.4,
                  ),
                ),
                Divider(
                  height: 16,
                  color: theme.brightness == Brightness.dark ? Colors.white24 : Colors.black12,
                ),
                Text(
                  LockedInI18n.tr(
                    'Mandatory Pre-Activation Checklist:\n'
                    '1. Background Protection: Lock the app in Recent Apps (Padlock 🔒) so your phone cleaner never kills it.\n'
                    '2. All Brands: Set Battery Optimization to "Unrestricted" / "No Restrictions".\n'
                    '3. Anti-Deactivation: If Device Admin deactivation is attempted during Time Lock, the screen instantly locks.\n'
                    '4. Hardcore Device Owner (Optional): Built-in Wireless Debugging setup is available below.\n'
                    '5. Single Browser Security: Only Google Chrome is permitted; all other browsers can be blocked in 1 tap.',
                    'লক চালুর আগে আবশ্যিক চেকলিস্ট:\n'
                    '১. ব্যাকগ্রাউন্ড সুরক্ষা: Recent Apps-এ Locked In লক (🔒) করে রাখুন যেন ফোন ক্লিনার অ্যাপটি বন্ধ না করে।\n'
                    '২. সব ব্র্যান্ড: Battery Optimization-কে "Unrestricted" / "No Restrictions" সেট করুন।\n'
                    '৩. অ্যান্টি-ডিএক্টিভেশন: Time Lock চলাকালীন Device Admin বন্ধ করার চেষ্টা করলে স্ক্রিন সাথে সাথে লক হয়ে যাবে।\n'
                    '৪. Hardcore Device Owner (ঐচ্ছিক): নিচে বিল্ট-ইন Wireless Debugging সেটআপ অপশন রয়েছে।\n'
                    '৫. ব্রাউজার সুরক্ষা: শুধুমাত্র Google Chrome অনুমোদিত; বাকি সব ব্রাউজার ১ ট্যাপেই ব্লক করা যায়।',
                  ),
                  style: TextStyle(
                    fontSize: 11,
                    color: theme.brightness == Brightness.dark
                        ? Colors.white70
                        : const Color(0xFF334155),
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    key: const ValueKey('open_permission_awareness_btn'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: theme.brightness == Brightness.dark
                          ? const Color(0xFF20B77A)
                          : const Color(0xFF047857),
                    ),
                    onPressed: () => _openPermissionAwareness(),
                    icon: const Icon(Icons.verified_user_rounded, size: 16),
                    label: Text(
                      LockedInI18n.tr(
                        'Cyber Awareness & Permission Security Guide ➔',
                        'সাইবার সচেতনতা ও পারমিশন নিরাপত্তা গাইড ➔',
                      ),
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Permissions Checklist
          _buildPermissionsCard(theme),

          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFE53935),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _activateTimeLock,
              icon: const Icon(Icons.lock_rounded),
              label: Text(
                LockedInI18n.tr(
                  'ACTIVATE TIME LOCK 🔒',
                  'টাইম লক চালু করুন 🔒',
                ),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildBulletItem({
    required IconData icon,
    required Color color,
    required String title,
    required String desc,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
              ),
              Text(
                desc,
                style: const TextStyle(fontSize: 11.5, color: Colors.grey),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildGuardRecordButton() {
    final pendingCount = _guardNotices.where((n) => !n.approved).length +
        _pendingGuardApps.length;
    return OutlinedButton.icon(
      key: const ValueKey('locked_in_record_btn'),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        visualDensity: VisualDensity.compact,
        side: BorderSide(
          color: pendingCount > 0
              ? (Theme.of(context).brightness == Brightness.dark
                  ? Colors.orangeAccent.withValues(alpha: 0.65)
                  : const Color(0xFFD97706).withValues(alpha: 0.65))
              : (Theme.of(context).brightness == Brightness.dark
                  ? Colors.white24
                  : Colors.black26),
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      onPressed: _openLockedInRecordPage,
      icon: const Text('📋', style: TextStyle(fontSize: 13)),
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            LockedInI18n.tr('Record', 'রেকর্ড'),
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          if (pendingCount > 0) ...[
            const SizedBox(width: 5),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: Colors.orangeAccent,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$pendingCount',
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: Colors.black,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _openLockedInRecordPage() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const LockedInRecordPage(),
      ),
    );
    if (mounted) {
      await _refreshGuardRecords(syncRemote: true);
    }
  }

  Future<void> _openHardcoreSetupPage() async {
    final activated = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => HardcoreSetupPage(
          onLegacyShizukuFallback: _handleActivateShizuku,
        ),
      ),
    );
    if (activated == true && mounted) {
      await _checkPermissions();
    }
  }

  Widget _buildPermissionsCard(ThemeData theme) {
    final allGranted = _hasOverlay && _hasAccessibility && _hasDeviceAdmin && _hasBatteryOptimization;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: allGranted
                  ? const Color(0x6620B77A)
                  : Colors.orangeAccent.withValues(alpha: 0.5),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    allGranted ? Icons.verified_rounded : Icons.security_rounded,
                    size: 18,
                    color: allGranted ? const Color(0xFF20B77A) : Colors.orangeAccent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      LockedInI18n.tr(
                        'Standard Lock Permissions (Required)',
                        'Standard Lock পারমিশন (আবশ্যিক)',
                      ),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                  ),
                  if (allGranted)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFF20B77A).withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        LockedInI18n.tr('Ready', 'প্রস্তুত'),
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF20B77A),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              _buildPermissionCheckRow(
                title: LockedInI18n.tr(
                  '1. Screen Overlay Warning',
                  '১. স্ক্রিন ওভারলে সতর্কতা',
                ),
                description: LockedInI18n.tr(
                  'Display over other apps',
                  'অন্য অ্যাপের উপরে ব্লক স্ক্রিন দেখানো',
                ),
                isGranted: _hasOverlay,
                onExplain: () => _openPermissionAwareness('overlay'),
                onFix: () => DistractionService.instance.requestOverlayPermission(),
              ),
              const Divider(height: 12),
              _buildPermissionCheckRow(
                title: LockedInI18n.tr(
                  '2. DayAura Browser Guard',
                  '২. ব্রাউজার ও অ্যাপ গার্ড',
                ),
                description: LockedInI18n.tr(
                  'Accessibility Service (blocks apps, sites & Settings)',
                  'Accessibility সার্ভিস (অ্যাপ, সাইট ও Settings ব্লক)',
                ),
                isGranted: _hasAccessibility,
                onExplain: () => _openPermissionAwareness('accessibility'),
                onFix: () => DistractionService.instance.requestAccessibilityPermission(),
              ),
              const Divider(height: 12),
              _buildPermissionCheckRow(
                title: LockedInI18n.tr(
                  '3. Anti-Uninstall Shield (Device Admin)',
                  '৩. আনইনস্টল সুরক্ষা (Device Admin)',
                ),
                description: _hasDeviceAdmin
                    ? LockedInI18n.tr(
                        'Active device administrator',
                        'ডিভাইস এডমিন চালু আছে',
                      )
                    : LockedInI18n.tr(
                        'Extra shield against DayAura uninstallation',
                        'লক অবস্থায় অ্যাপ আনইনস্টল প্রতিরোধ',
                      ),
                isGranted: _hasDeviceAdmin,
                onExplain: () => _openPermissionAwareness('device_admin'),
                onFix: () => DistractionService.instance.requestDeviceAdmin(),
              ),
              const Divider(height: 12),
              _buildPermissionCheckRow(
                title: LockedInI18n.tr(
                  '4. Battery Saver Exemption (Auto-Background)',
                  '৪. ব্যাটারি সেভার ছাড় (ব্যাকগ্রাউন্ড সচল)',
                ),
                description: _hasBatteryOptimization
                    ? LockedInI18n.tr(
                        'Unrestricted background execution active',
                        'ব্যাকগ্রাউন্ডে বাধা ছাড়াই চলবে',
                      )
                    : LockedInI18n.tr(
                        'Allow unrestricted background execution',
                        'ব্যাকগ্রাউন্ডে চলার অনুমতি দিন',
                      ),
                isGranted: _hasBatteryOptimization,
                onExplain: () => _openPermissionAwareness('battery'),
                onFix: () async {
                  await DistractionService.instance.openBatteryOptimizationSettings();
                  await DistractionService.instance.openAutostartSettings();
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          key: const ValueKey('hardcore_mode_card'),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _hasDeviceOwner
                ? const Color(0xFF20B77A).withValues(alpha: 0.1)
                : Colors.deepOrangeAccent.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _hasDeviceOwner
                  ? const Color(0x6620B77A)
                  : Colors.deepOrangeAccent.withValues(alpha: 0.4),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    _hasDeviceOwner ? Icons.verified_user_rounded : Icons.gpp_maybe_rounded,
                    size: 18,
                    color: _hasDeviceOwner
                        ? const Color(0xFF20B77A)
                        : Colors.deepOrangeAccent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      LockedInI18n.tr(
                        'Hardcore Lock Mode (Device Owner)',
                        'Hardcore Lock Mode (Device Owner)',
                      ),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                  ),
                  IconButton(
                    tooltip: LockedInI18n.tr(
                      'What is Device Owner & how safe?',
                      'Device Owner কী ও কতটুকু নিরাপদ?',
                    ),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(
                      Icons.info_outline_rounded,
                      size: 18,
                      color: Colors.grey,
                    ),
                    onPressed: () => _openPermissionAwareness('device_owner'),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: (_hasDeviceOwner
                              ? const Color(0xFF20B77A)
                              : Colors.deepOrangeAccent)
                          .withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      _hasDeviceOwner
                          ? LockedInI18n.tr('ACTIVE 🛡️', 'চালু 🛡️')
                          : LockedInI18n.tr('OPTIONAL', 'ঐচ্ছিক'),
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: _hasDeviceOwner
                            ? const Color(0xFF20B77A)
                            : Colors.deepOrangeAccent,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                _hasDeviceOwner
                    ? LockedInI18n.tr(
                        'Device Owner Active 🛡️ (Hardware Freeze, Gray Icons & Unbreakable Uninstall Lock)',
                        'Device Owner চালু আছে 🛡️ (গ্রে আইকন ফ্রিজ এবং আনইনস্টল লক সক্রিয়)',
                      )
                    : LockedInI18n.tr(
                        'Standard mode-এ apps & site block can be bypassed. If your addiction is severe and bypassing becomes a problem, set this up.',
                        'Standard mode-এ apps & site ব্লক বাইপাস করা যায়। আপনার আসক্তি যদি খুব বেশি মারাত্মক হয় এবং বাইপাস করা একটা সমস্যা হয়ে দাঁড়ায়, তাহলে এটি সেটআপ করুন।',
                      ),
                style: TextStyle(
                  fontSize: 12,
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
              if (!_hasDeviceOwner) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const ValueKey('setup_hardcore_lock_btn'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.deepOrangeAccent,
                      side: BorderSide(
                        color: Colors.deepOrangeAccent.withValues(alpha: 0.55),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: _openHardcoreSetupPage,
                    icon: const Icon(Icons.bolt_rounded, size: 18),
                    label: Text(
                      LockedInI18n.tr(
                        '⚡ Setup Hardcore Lock',
                        '⚡ Hardcore Lock সেটআপ করুন',
                      ),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ] else if (!_isTimeLock) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const ValueKey('disable_device_owner_btn'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.redAccent,
                      side: BorderSide(
                        color: Colors.redAccent.withValues(alpha: 0.5),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () async {
                      final confirmed = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: Row(
                            children: [
                              const Icon(
                                Icons.warning_amber_rounded,
                                color: Colors.orangeAccent,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  LockedInI18n.tr(
                                    'Disable Device Owner?',
                                    'Device Owner বন্ধ করবেন?',
                                  ),
                                  style: const TextStyle(fontSize: 16),
                                ),
                              ),
                            ],
                          ),
                          content: Text(
                            LockedInI18n.tr(
                              'Warning: Once you disable Device Owner, enabling it again later will require removing all accounts from Phone Settings -> Accounts and repeating Wireless Debugging setup.\n\nOnly disable this if you want to uninstall Locked In.',
                              'সতর্কতা: একবার Disable করলে পরবর্তীতে আবার চালু করতে হলে ফোনের Settings -> Accounts থেকে সব একাউন্ট লগআউট করার মতো ঝামেলা আবার করতে হবে।\n\nশুধুমাত্র অ্যাপ আনইনস্টল করতে চাইলে তবেই এটি বন্ধ করুন।',
                            ),
                            style: const TextStyle(fontSize: 13, height: 1.45),
                          ),
                          actions: [
                            TextButton(
                              key: const ValueKey('cancel_disable_device_owner_btn'),
                              onPressed: () => Navigator.of(ctx).pop(false),
                              child: Text(LockedInI18n.tr('Cancel', 'বাতিল')),
                            ),
                            ElevatedButton(
                              key: const ValueKey('confirm_disable_device_owner_btn'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.redAccent,
                                foregroundColor: Colors.white,
                              ),
                              onPressed: () => Navigator.of(ctx).pop(true),
                              child: Text(
                                LockedInI18n.tr('Disable', 'বন্ধ করুন'),
                              ),
                            ),
                          ],
                        ),
                      );
                      if (confirmed != true) return;
                      final res = await DistractionService.instance.releaseDeviceOwner();
                      await _checkPermissions();
                      if (!mounted) return;
                      if (res['success'] == true) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              LockedInI18n.tr(
                                'Device Owner disabled. You can now uninstall Locked In normally.',
                                'Device Owner বন্ধ করা হয়েছে। এখন আপনি সাধারণভাবে অ্যাপ আনইনস্টল করতে পারবেন।',
                              ),
                            ),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.remove_moderator_rounded, size: 18),
                    label: Text(
                      LockedInI18n.tr(
                        'Disable Device Owner (For Uninstall)',
                        'Device Owner বন্ধ করুন (আনইনস্টল করার জন্য)',
                      ),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFF20B77A).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF20B77A).withValues(alpha: 0.3)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.all_inclusive_rounded, size: 18, color: Color(0xFF20B77A)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  LockedInI18n.tr(
                    '🛡️ Universal Background Shield:\nDayAura runs autonomously via Android System Accessibility & Battery Exemption across all Android phones without needing manual app lock.',
                    '🛡️ ইউনিভার্সাল ব্যাকগ্রাউন্ড শিল্ড:\nAccessibility ও ব্যাটারি ছাড়ের মাধ্যমে সব অ্যান্ড্রয়েড ফোনে এটি স্বয়ংক্রিয়ভাবে ব্যাকগ্রাউন্ডে কাজ করে।',
                  ),
                  style: TextStyle(
                    fontSize: 11.5,
                    color: theme.brightness == Brightness.dark
                        ? Colors.white
                        : const Color(0xFF0F172A),
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Colors.amber.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.amber.withValues(alpha: 0.3)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.lock_outline_rounded,
                size: 18,
                color: theme.brightness == Brightness.dark
                    ? Colors.amber
                    : const Color(0xFFB45309),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  LockedInI18n.tr(
                    '🔒 Background Cleaner Whitelist Tip:\nIn Recent Apps, long-press Locked In and tap the Padlock 🔒 icon so your phone cleaner never kills it.',
                    '🔒 ফোন ক্লিনার হোয়াইটলিস্ট টিপস:\nRecent Apps-এ Locked In-এ লং-প্রেস করে Padlock (🔒) আইকনে ট্যাপ করে রাখুন, তাহলে ফোন ক্লিনার অ্যাপটি বন্ধ করবে না।',
                  ),
                  style: TextStyle(
                    fontSize: 11.5,
                    color: theme.brightness == Brightness.dark
                        ? Colors.white
                        : const Color(0xFF0F172A),
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTimeLockQuotasCard(ThemeData theme) {
    final quotaPkgs = _selectedPackages
        .where((p) => (_appDailyLimits[p] ?? 0) > 0)
        .toList();
    if (quotaPkgs.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFF20B77A).withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.timer_outlined, color: Color(0xFF20B77A), size: 18),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Daily App Limits & Remaining Time',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.refresh_rounded, size: 18),
                tooltip: 'Refresh Screen Time',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: _refreshUsageStats,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Live screen time from Android OS. At 0m remaining, app is frozen via Device Owner (gray launcher icon). Automatic 2-min warning notification is sent before lock.',
            style: TextStyle(
              fontSize: 11,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const Divider(height: 16),
          ...quotaPkgs.map((pkg) {
            final app = _allApps.cast<InstalledAppInfo?>().firstWhere(
                  (a) => a?.packageName == pkg,
                  orElse: () => null,
                );
            final name = app?.appName ?? pkg.split('.').last;
            final limitMin = _appDailyLimits[pkg] ?? 0;
            final usedSec = _appDailyUsage[pkg] ?? 0;
            final usedMin = (usedSec / 60).floor();
            final remainingSec = (limitMin * 60) - usedSec;
            final isLocked = remainingSec <= 0;
            final remMin = isLocked ? 0 : (remainingSec / 60).ceil();
            final progress = (usedSec / (limitMin * 60)).clamp(0.0, 1.0);

            final statusColor = isLocked
                ? Colors.redAccent
                : (remMin <= 2 ? Colors.amber : const Color(0xFF20B77A));

            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          name,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: statusColor.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Text(
                          isLocked
                              ? '🔴 HARDWARE LOCKED (Gray Icon • 0m left)'
                              : (remMin <= 2
                                  ? '🟡 2-MIN WARNING (${remMin}m left)'
                                  : '🟢 ${remMin}m left before lock'),
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            color: statusColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 6,
                      backgroundColor: theme.colorScheme.surfaceContainerHighest,
                      valueColor: AlwaysStoppedAnimation<Color>(statusColor),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Limit: ${limitMin}m/day',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      Text(
                        'Used today: ${usedMin}m',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  // TAB 2: APPS & WEBSITES
  Widget _buildAppsAndWebsitesTab(
    ThemeData theme,
    ScrollController scrollController,
    List<InstalledAppInfo> filtered,
  ) {
    final quotaCount = _selectedPackages
        .where((p) => (_appDailyLimits[p] ?? 0) > 0)
        .length;

    return Column(
      children: [
        if (_isTimeLock)
          Container(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.redAccent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.redAccent.withValues(alpha: 0.3)),
            ),
            child: const Row(
              children: [
                Icon(Icons.lock_rounded, size: 16, color: Colors.redAccent),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Time Lock Active: Blocked apps & website rules cannot be modified.',
                    style: TextStyle(fontSize: 11.5, color: Colors.redAccent),
                  ),
                ),
              ],
            ),
          ),

        // Sub tab switcher [Apps] / [Remaining] / [Websites]
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: SegmentedButton<int>(
            segments: [
              ButtonSegment(
                value: 0,
                label: Text('Apps (${_selectedPackages.length})'),
                icon: const Icon(Icons.apps_rounded, size: 16),
              ),
              ButtonSegment(
                value: 1,
                label: Text('Remaining ($quotaCount)'),
                icon: const Icon(Icons.timer_outlined, size: 16),
              ),
              ButtonSegment(
                value: 2,
                label: Text(
                  'Websites (${_blockedWebsites.length + (_blockAdult ? 1 : 0) + (_blockGambling ? 1 : 0) + (_forceSafeSearch ? 1 : 0)})',
                ),
                icon: const Icon(Icons.language_rounded, size: 16),
              ),
            ],
            selected: {_appsSitesSubTab},
            onSelectionChanged: (set) =>
                setState(() => _appsSitesSubTab = set.first),
          ),
        ),

        const Divider(height: 8),

        Expanded(
          child: _appsSitesSubTab == 0
              ? _buildAppsSubView(theme, scrollController, filtered)
              : _appsSitesSubTab == 1
                  ? _buildRemainingQuotaSubView(theme, scrollController)
                  : _buildWebsitesSubView(theme, scrollController),
        ),
      ],
    );
  }

  Widget _buildAppsSubView(
    ThemeData theme,
    ScrollController scrollController,
    List<InstalledAppInfo> filtered,
  ) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: TextField(
            controller: _searchCtrl,
            decoration: InputDecoration(
              hintText: 'Search installed apps...',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _searchQuery = '');
                      },
                    )
                  : null,
              filled: true,
              fillColor:
                  theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
            onChanged: (val) => setState(() => _searchQuery = val.trim()),
          ),
        ),
        // Quick Presets
        HorizontalSwipeExclusion(
          controller: _lockedInSwipeExclusion,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: _commonAppPresets.entries.map((entry) {
                final pkgs = entry.value;
                final isSelected =
                    pkgs.every((p) => _selectedPackages.contains(p));
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    selected: isSelected,
                    label: Text(entry.key),
                    avatar:
                        isSelected ? const Icon(Icons.check_rounded, size: 16) : null,
                    onSelected: (selected) async {
                      if (_isTimeLock && isSelected && !selected) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content:
                                Text('Cannot uncheck apps while Time Lock is active!'),
                          ),
                        );
                        return;
                      }
                      if (selected) {
                        if (entry.key == 'Other Browsers') {
                          setState(() {
                            _selectedPackages.addAll(pkgs);
                            for (final p in pkgs) {
                              _appDailyLimits.putIfAbsent(p, () => 0);
                            }
                          });
                          await _saveAppsAndWebsites(showMessage: false);
                          return;
                        }
                        final chosen = await _promptAppQuotaSetup(
                          titleName: entry.key,
                          initialLimit: 0,
                          isFirstTimeSetup: true,
                        );
                        if (chosen == null || !mounted) return;
                        setState(() {
                          for (final p in pkgs) {
                            if (!_selectedPackages.contains(p)) {
                              _selectedPackages.add(p);
                              _appDailyLimits[p] = chosen;
                            }
                          }
                        });
                        await _saveAppsAndWebsites(showMessage: false);
                      } else {
                        setState(() {
                          _selectedPackages.removeAll(pkgs);
                        });
                        await _saveAppsAndWebsites(showMessage: false);
                      }
                    },
                  ),
                );
              }).toList(),
            ),
          ),
        ),
        const Divider(height: 8),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Text(
                    _allApps.isEmpty
                        ? 'No apps detected.\nPlease grant Usage Access in Settings.'
                        : 'No matching apps found',
                    style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                    textAlign: TextAlign.center,
                  ),
                )
              : ListView.builder(
                  controller: scrollController,
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final app = filtered[index];
                    final isChecked =
                        _selectedPackages.contains(app.packageName);
                    return CheckboxListTile(
                      key: ValueKey('app_tile_${app.packageName}'),
                      value: isChecked,
                      secondary: CircleAvatar(
                        backgroundColor: isChecked
                            ? const Color(0x33E53935)
                            : theme.colorScheme.surfaceContainerHighest,
                        child: Text(
                          app.appName.isNotEmpty
                              ? app.appName[0].toUpperCase()
                              : '?',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: isChecked
                                ? const Color(0xFFE53935)
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      title: Row(
                        children: [
                          Expanded(
                            child: Text(
                              app.appName,
                              style: TextStyle(
                                fontWeight:
                                    isChecked ? FontWeight.bold : FontWeight.normal,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (isChecked) ...[
                            const SizedBox(width: 6),
                            Builder(
                              builder: (context) {
                                final limit = _appDailyLimits[app.packageName] ?? 0;
                                final usedSec = _appDailyUsage[app.packageName] ?? 0;
                                final usedMin = (usedSec / 60).floor();
                                final isFullBlock = limit <= 0;
                                final remainingSec = (limit * 60) - usedSec;
                                final isOver = limit > 0 && remainingSec <= 0;
                                final remMin = isOver ? 0 : (remainingSec / 60).ceil();
                                final badgeColor = (isFullBlock || isOver) ? Colors.redAccent : const Color(0xFF20B77A);

                                String label;
                                if (isFullBlock) {
                                  label = '0m (Blocked)';
                                } else if (isOver) {
                                  label = '${limit}m (Locked • 0m left)';
                                } else {
                                  label = '${limit}m (${remMin}m left)';
                                }

                                return InkWell(
                                  onTap: () => _showAppLimitDialog(app),
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: badgeColor.withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: badgeColor.withValues(alpha: 0.4),
                                        width: 1,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          (isFullBlock || isOver)
                                              ? Icons.block_rounded
                                              : Icons.timer_outlined,
                                          size: 11,
                                          color: badgeColor,
                                        ),
                                        const SizedBox(width: 3),
                                        Text(
                                          label,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.bold,
                                            color: badgeColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            app.packageName,
                            style: TextStyle(
                              fontSize: 11,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (isChecked)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Builder(
                                builder: (context) {
                                  final limit = _appDailyLimits[app.packageName] ?? 0;
                                  final usedSec = _appDailyUsage[app.packageName] ?? 0;
                                  final usedMin = (usedSec / 60).floor();
                                  if (limit <= 0) {
                                    return const Text(
                                      '⛔ 0m Full Block',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.redAccent,
                                      ),
                                    );
                                  }
                                  final remainingSec = (limit * 60) - usedSec;
                                  final isOver = remainingSec <= 0;
                                  final remMin = isOver ? 0 : (remainingSec / 60).ceil();
                                  return Text(
                                    isOver
                                        ? '🔴 Locked! Used ${usedMin}m / ${limit}m (0m left)'
                                        : '🟢 ${remMin}m left before lock (Used ${usedMin}m / ${limit}m)',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: isOver ? Colors.redAccent : const Color(0xFF20B77A),
                                    ),
                                  );
                                },
                              ),
                            ),
                        ],
                      ),
                      onChanged: (val) async {
                        if (_isTimeLock && isChecked && val != true) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                  'Cannot uncheck apps while Time Lock is active!'),
                            ),
                          );
                          return;
                        }
                        if (val == true && !isChecked) {
                          final usedSec = _appDailyUsage[app.packageName] ?? 0;
                          final chosen = await _promptAppQuotaSetup(
                            titleName: app.appName,
                            initialLimit: _appDailyLimits[app.packageName] ?? 0,
                            usedMin: (usedSec / 60).floor(),
                            isFirstTimeSetup: true,
                          );
                          if (chosen == null || !mounted) return;
                          setState(() {
                            _selectedPackages.add(app.packageName);
                            _appDailyLimits[app.packageName] = chosen;
                          });
                          await _saveAppsAndWebsites(showMessage: false);
                        } else if (val != true) {
                          setState(() {
                            _selectedPackages.remove(app.packageName);
                          });
                          await _saveAppsAndWebsites(showMessage: false);
                        }
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildRemainingQuotaSubView(
    ThemeData theme,
    ScrollController scrollController,
  ) {
    final quotaPkgs = _selectedPackages
        .where((p) => (_appDailyLimits[p] ?? 0) > 0)
        .toList();
    final fullBlockPkgs = _selectedPackages
        .where((p) => (_appDailyLimits[p] ?? 0) <= 0)
        .toList();

    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      children: [
        // Live Screen Time Sync Card
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF20B77A).withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: const Color(0xFF20B77A).withValues(alpha: 0.3),
            ),
          ),
          child: Row(
            children: [
              const Icon(Icons.hourglass_bottom_rounded,
                  color: Color(0xFF20B77A), size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Daily Quotas & Remaining Time',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Live sync with Android OS screen time. When remaining time hits 0m, app is frozen via Device Owner (gray icon).\n⚠️ Automatic 2-minute heads-up warning notification is sent before lock.',
                      style: TextStyle(
                        fontSize: 11,
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.refresh_rounded, color: Color(0xFF20B77A)),
                tooltip: 'Refresh Screen Time',
                onPressed: _refreshUsageStats,
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        if (quotaPkgs.isEmpty) ...[
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: theme.dividerColor),
            ),
            child: Column(
              children: [
                Icon(Icons.timer_outlined,
                    size: 40, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(height: 10),
                const Text(
                  'No Daily Quotas Set Yet',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
                const SizedBox(height: 6),
                Text(
                  'Go to the "Apps" tab, select an app (e.g. Facebook Lite, YouTube), and tap its timer badge to set a daily quota (e.g. 15m, 30m).\n\nDayAura will then actively track usage and lock the app when remaining time runs out.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton.tonalIcon(
                  onPressed: () => setState(() => _appsSitesSubTab = 0),
                  icon: const Icon(Icons.apps_rounded, size: 16),
                  label: const Text('Go to Apps Tab'),
                ),
              ],
            ),
          ),
        ] else ...[
          const Padding(
            padding: EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              'APPS WITH ACTIVE DAILY QUOTA',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.8,
                color: Color(0xFF20B77A),
              ),
            ),
          ),
          ...quotaPkgs.map((pkg) {
            final app = _allApps.cast<InstalledAppInfo?>().firstWhere(
                  (a) => a?.packageName == pkg,
                  orElse: () => null,
                );
            final name = app?.appName ?? pkg.split('.').last;
            final limitMin = _appDailyLimits[pkg] ?? 0;
            final usedSec = _appDailyUsage[pkg] ?? 0;
            final usedMin = (usedSec / 60).floor();
            final remainingSec = (limitMin * 60) - usedSec;
            final isLocked = remainingSec <= 0;
            final remMin = isLocked ? 0 : (remainingSec / 60).ceil();
            final progress = (usedSec / (limitMin * 60)).clamp(0.0, 1.0);

            final statusColor = isLocked
                ? Colors.redAccent
                : (remMin <= 2 ? Colors.amber : const Color(0xFF20B77A));

            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isLocked
                      ? Colors.redAccent.withValues(alpha: 0.4)
                      : theme.dividerColor,
                  width: isLocked ? 1.5 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 16,
                        backgroundColor: statusColor.withValues(alpha: 0.15),
                        child: Icon(
                          isLocked
                              ? Icons.block_rounded
                              : Icons.timer_outlined,
                          size: 16,
                          color: statusColor,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14.5,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              pkg,
                              style: TextStyle(
                                fontSize: 10.5,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: statusColor.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Text(
                          isLocked
                              ? '🔴 HARDWARE LOCKED (Gray Icon • 0m left)'
                              : (remMin <= 2
                                  ? '🟡 2-MIN WARNING (${remMin}m left)'
                                  : '🟢 ${remMin}m left before lock'),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: statusColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 8,
                      backgroundColor: theme.colorScheme.surfaceContainerHighest,
                      valueColor: AlwaysStoppedAnimation<Color>(statusColor),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '⏱ Quota: ${limitMin}m/day',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        '📱 Used: ${usedMin}m today',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      Text(
                        isLocked
                            ? '⏳ 0m left'
                            : '⏳ ${remMin}m left',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                          color: statusColor,
                        ),
                      ),
                    ],
                  ),
                  if (app != null && !_isTimeLock) ...[
                    const Divider(height: 16),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () => _showAppLimitDialog(app),
                        icon: const Icon(Icons.edit_outlined, size: 13),
                        label: const Text('Change Quota',
                            style: TextStyle(fontSize: 11.5)),
                      ),
                    ),
                  ],
                ],
              ),
            );
          }),
        ],

        if (fullBlockPkgs.isNotEmpty) ...[
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              'FULL BLOCKED APPS (0m QUOTA - 100% LOCKED)',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.8,
                color: Colors.redAccent.shade100,
              ),
            ),
          ),
          ...fullBlockPkgs.map((pkg) {
            final app = _allApps.cast<InstalledAppInfo?>().firstWhere(
                  (a) => a?.packageName == pkg,
                  orElse: () => null,
                );
            final name = app?.appName ?? pkg.split('.').last;
            return Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.redAccent.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: Colors.redAccent.withValues(alpha: 0.2),
                ),
              ),
              child: Row(
                children: [
                  const Icon(Icons.block_rounded, size: 14, color: Colors.redAccent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      name,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const Text(
                    'Full Block (0m)',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.redAccent,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ],
    );
  }

  Widget _buildWebsitesSubView(ThemeData theme, ScrollController scrollController) {
    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      children: [
        // 0. Enforced SafeSearch Shield Card
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: _forceSafeSearch
                ? const Color(0xFF20B77A).withValues(alpha: 0.1)
                : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _forceSafeSearch
                  ? const Color(0xFF20B77A).withValues(alpha: 0.4)
                  : theme.dividerColor.withValues(alpha: 0.4),
            ),
          ),
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: CircleAvatar(
              backgroundColor: _forceSafeSearch
                  ? const Color(0x3320B77A)
                  : theme.colorScheme.surfaceContainerHighest,
              child: Icon(
                Icons.search_rounded,
                color: _forceSafeSearch ? const Color(0xFF20B77A) : Colors.grey,
              ),
            ),
            title: const Text(
              '🔍 Enforced SafeSearch (All Browsers)',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            subtitle: const Text(
              'Forces Google, Bing, and YouTube SafeSearch permanently locked on at network level across Chrome, Mi Browser & incognito. Explicit results are filtered out.',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
            value: _forceSafeSearch,
            onChanged: _isTimeLock
                ? null
                : (val) {
                    setState(() => _forceSafeSearch = val);
                    _saveAppsAndWebsites(showMessage: false);
                  },
          ),
        ),

        const SizedBox(height: 10),

        // 1. Adult Protection Shield Card
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: _blockAdult
                ? const Color(0xFFE53935).withValues(alpha: 0.1)
                : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _blockAdult
                  ? const Color(0xFFE53935).withValues(alpha: 0.4)
                  : theme.dividerColor.withValues(alpha: 0.4),
            ),
          ),
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: CircleAvatar(
              backgroundColor: _blockAdult
                  ? const Color(0x33E53935)
                  : theme.colorScheme.surfaceContainerHighest,
              child: Icon(
                Icons.shield_rounded,
                color: _blockAdult ? const Color(0xFFE53935) : Colors.grey,
              ),
            ),
            title: const Text(
              '🔞 Adult & 18+ Protection Shield',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            subtitle: const Text(
              'DNS firewall & native engine automatically blocks 15,000+ porn and explicit domains across all browsers.',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
            value: _blockAdult,
            onChanged: _isTimeLock
                ? null
                : (val) {
                    setState(() => _blockAdult = val);
                    _saveAppsAndWebsites(showMessage: false);
                  },
          ),
        ),

        const SizedBox(height: 10),

        // 2. Casino & Gambling Shield Card
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: _blockGambling
                ? const Color(0xFFFFA000).withValues(alpha: 0.1)
                : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _blockGambling
                  ? const Color(0xFFFFA000).withValues(alpha: 0.4)
                  : theme.dividerColor.withValues(alpha: 0.4),
            ),
          ),
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: CircleAvatar(
              backgroundColor: _blockGambling
                  ? const Color(0x33FFA000)
                  : theme.colorScheme.surfaceContainerHighest,
              child: Icon(
                Icons.casino_rounded,
                color: _blockGambling ? const Color(0xFFFFA000) : Colors.grey,
              ),
            ),
            title: const Text(
              '🎰 Casino & Betting Protection Shield',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            subtitle: const Text(
              'Blocks 1xBet, Bet365, Babu88, online casinos, betting platforms and gambling keywords.',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
            value: _blockGambling,
            onChanged: _isTimeLock
                ? null
                : (val) {
                    setState(() => _blockGambling = val);
                    _saveAppsAndWebsites(showMessage: false);
                  },
          ),
        ),

        const SizedBox(height: 14),

        // 3. Custom Domain Input
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _websiteCtrl,
                enabled: !_isTimeLock,
                decoration: InputDecoration(
                  hintText: 'Add domain (e.g. facebook.com, youtube.com)',
                  prefixIcon: const Icon(Icons.add_link_rounded),
                  filled: true,
                  fillColor: theme.colorScheme.surfaceContainerHighest
                      .withValues(alpha: 0.4),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
                onSubmitted: (_) => _addCustomWebsite(),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              icon: const Icon(Icons.add_rounded),
              onPressed: _isTimeLock ? null : _addCustomWebsite,
            ),
          ],
        ),

        const SizedBox(height: 12),

        // 4. Popular Social Media & Platform Presets
        const Text(
          'Popular Platforms Quick Presets',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: _popularSocialMediaDomains.map((domain) {
            final isChecked = _blockedWebsites.contains(domain);
            return FilterChip(
              selected: isChecked,
              visualDensity: VisualDensity.compact,
              label: Text(domain, style: const TextStyle(fontSize: 11.5)),
              selectedColor: const Color(0x3320B77A),
              checkmarkColor: const Color(0xFF20B77A),
              onSelected: (selected) {
                if (_isTimeLock && isChecked && !selected) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Cannot uncheck websites while Time Lock is active!'),
                    ),
                  );
                  return;
                }
                setState(() {
                  if (selected) {
                    _blockedWebsites.add(domain);
                  } else {
                    _blockedWebsites.remove(domain);
                  }
                });
                _saveAppsAndWebsites(showMessage: false);
              },
            );
          }).toList(),
        ),

        const SizedBox(height: 12),

        // 5. Custom Blocked Websites List
        Text(
          'Active Blocked Domains (${_blockedWebsites.length})',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
        ),
        const SizedBox(height: 6),

        if (_blockedWebsites.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              'No custom domains added.\nAdult & Gambling Protection Shields protect automatically.',
              style: TextStyle(
                fontSize: 11.5,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: _blockedWebsites.map((site) {
              return Chip(
                avatar: const Icon(Icons.public_off_rounded, size: 16),
                label: Text(site),
                deleteIcon: _isTimeLock
                    ? null
                    : const Icon(Icons.close_rounded, size: 16),
                onDeleted: _isTimeLock
                    ? null
                    : () {
                        setState(() => _blockedWebsites.remove(site));
                        _saveAppsAndWebsites(showMessage: false);
                      },
              );
            }).toList(),
          ),

        const SizedBox(height: 16),
        // Browser Recommendation & Deep Guard Explanation
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF20B77A).withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: const Color(0xFF20B77A).withValues(alpha: 0.3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.shield_rounded,
                    size: 18,
                    color: theme.brightness == Brightness.dark
                        ? const Color(0xFF20B77A)
                        : const Color(0xFF0E7A45),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Single Authorized Browser: Google Chrome',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: theme.brightness == Brightness.dark
                            ? const Color(0xFF20B77A)
                            : const Color(0xFF0E7A45),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '• ONLY Google Chrome is permitted for browsing (research, study, clean YouTube videos). Incognito is permanently disabled via Enterprise Policy.\n• All other browsers in the world (Mi Browser, Firefox, Brave, Opera, Tor, Via, UC, etc.) are 100% automatically hardware-suspended (gray icons) to guarantee zero bypass.',
                style: TextStyle(
                  fontSize: 11.5,
                  color: theme.brightness == Brightness.dark
                      ? Colors.white70
                      : const Color(0xFF1E293B),
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

Future<bool?> showSharedDeveloperUnlockDialog(BuildContext context) async {
  final startEpoch = await DistractionService.instance.getSessionStartEpoch();
  if (!context.mounted) return null;
  return showDialog<bool>(
    context: context,
    builder: (_) => _DeveloperUnlockDialog(startEpoch: startEpoch),
  );
}

class _DeveloperUnlockDialog extends StatefulWidget {
  const _DeveloperUnlockDialog({required this.startEpoch});

  final int startEpoch;

  @override
  State<_DeveloperUnlockDialog> createState() => _DeveloperUnlockDialogState();
}

class _DeveloperUnlockDialogState extends State<_DeveloperUnlockDialog> {
  final TextEditingController _passCtrl = TextEditingController();
  Timer? _tickTimer;
  String? _errorText;
  late int _lastWindow;
  late String _dynamicChallenge;

  @override
  void initState() {
    super.initState();
    _lastWindow = DistractionService.currentFiveMinWindow();
    _dynamicChallenge = DistractionService.generateMidnightChallenge();
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final win = DistractionService.currentFiveMinWindow();
      setState(() {
        if (win != _lastWindow) {
          _lastWindow = win;
          _dynamicChallenge = DistractionService.generateMidnightChallenge();
        }
      });
    });
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    _passCtrl.dispose();
    super.dispose();
  }

  String _formatDurationCompact(Duration d) {
    final totalSec = d.inSeconds.clamp(0, 999999);
    final h = totalSec ~/ 3600;
    final m = (totalSec % 3600) ~/ 60;
    final s = totalSec % 60;
    if (h > 0) return '${h}h ${m}m ${s}s';
    if (m > 0) return '${m}m ${s}s';
    return '${s}s';
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final isEncrypted = DistractionService.isEncryptedPhaseForStart(
      widget.startEpoch,
      now: now,
    );
    final graceRemaining = DistractionService.graceRemainingForStart(
      widget.startEpoch,
      now: now,
    );
    final windowRemaining = DistractionService.get5MinWindowRemaining(time: now);
    final directPin = DistractionService.getCurrent5MinUnlockPin(time: now);

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.vpn_key_rounded, color: Colors.orangeAccent),
          SizedBox(width: 8),
          Text('Developer Unlock'),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isEncrypted
                  ? 'Hardcore Encrypted Lock is Active (2h+ elapsed):'
                  : '2-Hour Grace Period Active • Remaining: ${_formatDurationCompact(graceRemaining)}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: isEncrypted ? FontWeight.normal : FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
            if (!isEncrypted)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.orangeAccent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: Colors.orangeAccent.withValues(alpha: 0.35),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.key_rounded, size: 16, color: Colors.orangeAccent),
                        const SizedBox(width: 6),
                        Expanded(
                          child: SelectableText(
                            '5-Min Exit Code: $directPin',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: Colors.orangeAccent,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.copy_rounded, size: 17, color: Colors.orangeAccent),
                          tooltip: 'Copy Code',
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: directPin));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('5-min unlock code copied!'),
                                duration: Duration(seconds: 2),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Rotates every 5 mins (next in ${_formatDurationCompact(windowRemaining)}). '
                      'This direct code stays visible for the first 2 hours of Locked In; after 2 hours, it switches to an Encrypted Challenge Code.',
                      style: TextStyle(
                        fontSize: 11,
                        color: Theme.of(context).brightness == Brightness.dark
                            ? Colors.white70
                            : const Color(0xFF334155),
                      ),
                    ),
                  ],
                ),
              )
            else
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.redAccent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: Colors.redAccent.withValues(alpha: 0.35),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.lock_clock_rounded, size: 16, color: Colors.redAccent),
                        SizedBox(width: 6),
                        Text(
                          'Encrypted Dynamic Challenge Code:',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: Colors.redAccent,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: SelectableText(
                              _dynamicChallenge,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Colors.greenAccent,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.copy_rounded, size: 18, color: Colors.white),
                            tooltip: 'Copy Code',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: _dynamicChallenge));
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Challenge code copied! Send /unlock <code> to Telegram bot.'),
                                  duration: Duration(seconds: 2),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Rotates every 5 mins (next in ${_formatDurationCompact(windowRemaining)}).\n'
                      'Send /unlock <code> to DayAura bot on Telegram to receive your 6-digit unlock PIN.',
                      style: TextStyle(
                        fontSize: 10,
                        color: Theme.of(context).brightness == Brightness.dark
                            ? Colors.white70
                            : const Color(0xFF334155),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _passCtrl,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                hintText: isEncrypted
                    ? 'Enter 6-digit PIN from Telegram'
                    : 'Enter 6-digit code shown above',
                errorText: _errorText,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.password_rounded),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF20B77A),
          ),
          onPressed: () {
            final input = _passCtrl.text.trim();
            if (DistractionService.verifyUnlockPasscode(
              input,
              use5MinTotp: true,
            )) {
              Navigator.pop(context, true);
            } else {
              setState(() {
                _errorText = isEncrypted
                    ? 'Invalid or expired PIN from Telegram!'
                    : 'Invalid or expired 5-min code!';
              });
            }
          },
          child: const Text('Unlock'),
        ),
      ],
    );
  }
}

