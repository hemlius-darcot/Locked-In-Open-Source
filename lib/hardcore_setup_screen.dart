import 'package:flutter/material.dart';
import 'community/horizontal_swipe_region.dart';
import 'distraction_service.dart';
import 'locked_in_i18n.dart';

/// 100% phone-only, 3-button setup page for Hardcore Mode (Device Owner)
/// using Shizuku-style Notification inline pairing + automatic mDNS discovery.
class HardcoreSetupPage extends StatefulWidget {
  final Future<void> Function()? onLegacyShizukuFallback;

  const HardcoreSetupPage({
    super.key,
    this.onLegacyShizukuFallback,
  });

  @override
  State<HardcoreSetupPage> createState() => _HardcoreSetupPageState();
}

class _HardcoreSetupPageState extends State<HardcoreSetupPage>
    with WidgetsBindingObserver {
  bool _isDeviceOwner = false;
  bool _isWifiConnected = false;
  bool _isLoadingPreCheck = true;
  bool _isStarting = false;
  bool _pairedSuccess = false;
  String? _statusMessage;
  bool _statusIsError = false;
  bool _needsAccountRemoval = false;
  bool _needsUserRemoval = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshPreCheck();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshPreCheck();
    }
  }

  Future<void> _refreshPreCheck() async {
    final res = await DistractionService.instance.getWirelessAdbPreCheck();
    if (!mounted) return;
    final isOwner = res['isDeviceOwner'] == true;
    final lastMsg = res['lastStatusMessage']?.toString();
    setState(() {
      _isDeviceOwner = isOwner;
      _isWifiConnected = res['isWifiConnected'] == true;
      _pairedSuccess = res['lastPairedSuccess'] == true;
      if (lastMsg != null && lastMsg.isNotEmpty) {
        _statusMessage = lastMsg;
        _statusIsError = res['lastStatusIsError'] == true;
        _needsAccountRemoval = res['lastNeedsAccountRemoval'] == true;
        _needsUserRemoval = res['lastNeedsUserRemoval'] == true;
      }
      _isLoadingPreCheck = false;
    });
    if (isOwner) {
      await DistractionService.instance.stopWirelessAdbPairingSession();
      if (mounted) Navigator.of(context).pop(true);
    }
  }

  Future<void> _handlePair() async {
    final canPost = await DistractionService.instance.canPostNotifications();
    if (!canPost) {
      await DistractionService.instance.requestNotificationPermission();
    }
    await DistractionService.instance.startWirelessAdbPairingSession(
      isBangla: LockedInI18n.isBn,
    );
  }

  Future<void> _handleStartAndActivate({bool autoRemoveSecondaryUsers = false}) async {
    setState(() {
      _isStarting = true;
      _statusMessage = null;
      _needsAccountRemoval = false;
      _needsUserRemoval = false;
    });

    final res = await DistractionService.instance.startAndActivateDeviceOwner(
      autoRemoveSecondaryUsers: autoRemoveSecondaryUsers,
    );

    if (!mounted) return;
    final isOwnerNow = res['isDeviceOwner'] == true;
    if (isOwnerNow) {
      await DistractionService.instance.stopWirelessAdbPairingSession();
      if (!mounted) return;
      setState(() => _isStarting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF20B77A),
          content: Text(
            LockedInI18n.tr(
              'Hardcore Device Owner Activated! You can now log back into your accounts.',
              'Hardcore Device Owner চালু হয়েছে! এখন আপনার একাউন্টগুলোতে আবার লগইন করতে পারবেন।',
            ),
          ),
        ),
      );
      Navigator.of(context).pop(true);
      return;
    }

    setState(() {
      _isStarting = false;
      _statusIsError = true;
      _pairedSuccess = res['paired'] == true || _pairedSuccess;
      _needsAccountRemoval = res['needsAccountRemoval'] == true;
      _needsUserRemoval = res['needsUserRemoval'] == true;
      _statusMessage = res['message']?.toString() ??
          LockedInI18n.tr(
            'Could not activate Device Owner.',
            'Device Owner চালু করা যায়নি।',
          );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ValueListenableBuilder<LockedInLang>(
      valueListenable: LockedInI18n.langNotifier,
      builder: (context, _, __) {
        return Scaffold(
          appBar: AppBar(
            title: Text(
              LockedInI18n.tr(
                'Hardcore Lock Setup',
                'Hardcore Lock সেটআপ',
              ),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            actions: const [
              Padding(
                padding: EdgeInsets.only(right: 12),
                child: Center(child: LockedInLanguageButton()),
              ),
            ],
          ),
          body: HorizontalSwipeRegion(
            onSwipeBackward: () => Navigator.of(context).maybePop(),
            child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Step 1: Accounts Logout + Wi-Fi check
              _buildCard(
                theme,
                step: '1',
                title: LockedInI18n.tr(
                  'Remove Accounts Temporarily',
                  'সাময়িকভাবে একাউন্ট রিমুভ করুন',
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          _isWifiConnected ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                          size: 18,
                          color: _isWifiConnected ? const Color(0xFF20B77A) : Colors.orangeAccent,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _isLoadingPreCheck
                                ? LockedInI18n.tr('Checking Wi-Fi...', 'Wi-Fi চেক হচ্ছে...')
                                : (_isWifiConnected
                                    ? LockedInI18n.tr(
                                        'Wi-Fi Connected',
                                        'Wi-Fi কানেক্টেড আছে',
                                      )
                                    : LockedInI18n.tr(
                                        'Connect any Wi-Fi or another phone\'s Hotspot (no MB needed).',
                                        'যেকোনো Wi-Fi বা অন্য ফোনের হটস্পটে কানেক্ট করুন (এমবি লাগবে না)।',
                                      )),
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 18),
                    Text(
                      LockedInI18n.tr(
                        'Remove all accounts from Settings -> Accounts.\n'
                        'Don\'t worry: Removing WhatsApp, Telegram, or IMO here will NOT log you out of those apps or delete chats — it only pauses contact sync. Only Google / Mi accounts need re-login after this 1-minute setup.',
                        'Settings -> Accounts থেকে সব একাউন্ট রিমুভ করুন।\n'
                        'ভয় পাবেন না: এখান থেকে WhatsApp, Telegram বা IMO রিমুভ করলে আপনার আসল অ্যাপ বা চ্যাট লগআউট হবে না — শুধু কন্টাক্ট সিঙ্ক বন্ধ হবে। শুধুমাত্র Google / Mi একাউন্ট সেটআপ শেষে আবার লগইন করতে হবে।',
                      ),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        key: const ValueKey('adb_accounts_btn'),
                        onPressed: () => DistractionService.instance.openAccountsSettings(),
                        icon: const Icon(Icons.manage_accounts_rounded, size: 18),
                        label: Text(
                          LockedInI18n.tr('Open Accounts Settings', 'Accounts Settings খুলুন'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Step 2: Shizuku-style Pair button (Notification inline input)
              _buildCard(
                theme,
                step: '2',
                title: LockedInI18n.tr(
                  'Pair (1-Time via Notification)',
                  'পেয়ার করুন (নোটিফিকেশনের মাধ্যমে)',
                ),
                badge: _pairedSuccess
                    ? LockedInI18n.tr('PAIRED ✓', 'পেয়ারড ✓')
                    : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      LockedInI18n.tr(
                        '0. First enable Developer Options (1-time): Go to Phone Settings -> About phone -> tap "Build number" 7 times (on Xiaomi/Redmi tap "MIUI / HyperOS version"; on Samsung go to About phone -> Software information -> Build number).\n'
                        '1. Tap "Pair" below — Developer Options will open.\n'
                        '2. Turn ON "Wireless debugging" -> tap "Pair device with pairing code".\n'
                        '3. Without leaving that screen, pull down the notification bar and enter the 6-digit code.',
                        '০. প্রথমে Developer Options চালু করুন (১-বার): ফোনের Settings -> About phone -> "Build number"-এ ৭ বার ট্যাপ করুন (Xiaomi/Redmi হলে "MIUI / HyperOS version", Samsung হলে About phone -> Software information -> Build number)।\n'
                        '১. নিচের "Pair" বাটনে চাপুন — Developer Options খুলবে।\n'
                        '২. "Wireless debugging" অন করে "Pair device with pairing code"-এ চাপুন।\n'
                        '৩. ওই স্ক্রিন থেকে বের না হয়েই উপর থেকে নোটিফিকেশন টেনে ৬-সংখ্যার কোডটি লিখে পাঠান।',
                      ),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      height: 44,
                      child: ElevatedButton.icon(
                        key: const ValueKey('adb_pair_btn'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF20B77A),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: _handlePair,
                        icon: const Icon(Icons.notifications_active_rounded, size: 18),
                        label: Text(
                          LockedInI18n.tr('Pair', 'Pair (পেয়ার করুন)'),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Step 3: Start & Activate button (just like Shizuku Start)
              _buildCard(
                theme,
                step: '3',
                title: LockedInI18n.tr(
                  'Start & Activate Device Owner',
                  'Start & Device Owner চালু করুন',
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      LockedInI18n.tr(
                        'After pairing via notification, if it does not activate automatically (or if you removed accounts afterwards), tap "Start & Activate" below while Wireless Debugging is ON.',
                        'নোটিফিকেশন দিয়ে পেয়ার করার পর অটো চালু না হলে (বা পরে একাউন্ট রিমুভ করলে), Wireless Debugging অন থাকা অবস্থায় নিচের বাটনে চাপুন।',
                      ),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                    if (_statusMessage != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: (_statusIsError ? Colors.redAccent : const Color(0xFF20B77A))
                              .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: (_statusIsError ? Colors.redAccent : const Color(0xFF20B77A))
                                .withValues(alpha: 0.4),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _statusMessage!,
                              style: TextStyle(
                                fontSize: 12,
                                color: _statusIsError ? Colors.redAccent : const Color(0xFF20B77A),
                                height: 1.35,
                              ),
                            ),
                            if (_needsAccountRemoval) ...[
                              const SizedBox(height: 8),
                              TextButton.icon(
                                onPressed: () =>
                                    DistractionService.instance.openAccountsSettings(),
                                icon: const Icon(Icons.manage_accounts_rounded, size: 16),
                                label: Text(
                                  LockedInI18n.tr(
                                    'Open Accounts Settings',
                                    'Accounts Settings খুলুন',
                                  ),
                                ),
                              ),
                            ],
                            if (_needsUserRemoval) ...[
                              const SizedBox(height: 8),
                              Text(
                                LockedInI18n.tr(
                                  'Please remove Dual Apps / Secondary Users manually in Phone Settings -> Apps -> Dual Apps, then tap Start & Activate again.',
                                  'অনুগ্রহ করে ফোনের Settings -> Apps -> Dual Apps থেকে Dual App / Secondary User ম্যানুয়ালি মুছে আবার Start & Activate চাপুন।',
                                ),
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.orangeAccent,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: ElevatedButton.icon(
                        key: const ValueKey('adb_start_activate_btn'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.deepOrangeAccent,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: _isStarting ? null : () => _handleStartAndActivate(),
                        icon: _isStarting
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.bolt_rounded, size: 20),
                        label: Text(
                          _isStarting
                              ? LockedInI18n.tr('Activating...', 'চালু হচ্ছে...')
                              : LockedInI18n.tr(
                                  'Start & Activate',
                                  'Start & Activate (চালু করুন)',
                                ),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Legacy Fallback for Android < 11
              if (widget.onLegacyShizukuFallback != null)
                Card(
                  elevation: 0,
                  color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.25),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: theme.dividerColor.withValues(alpha: 0.35)),
                  ),
                  child: ListTile(
                    dense: true,
                    leading: const Icon(Icons.extension_rounded, size: 20),
                    title: Text(
                      LockedInI18n.tr(
                        'External Shizuku App (Fallback)',
                        'বিকল্প: এক্সটার্নাল Shizuku অ্যাপ',
                      ),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      LockedInI18n.tr(
                        'Use only if your Android version is below 11 or Wireless Debugging fails.',
                        'শুধুমাত্র Android 11-এর নিচে হলে বা Wireless Debugging কাজ না করলে ব্যবহার করুন।',
                      ),
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    trailing: TextButton(
                      onPressed: () async {
                        await widget.onLegacyShizukuFallback!.call();
                        await _refreshPreCheck();
                      },
                      child: Text(LockedInI18n.tr('Run', 'চালান')),
                    ),
                  ),
                ),
            ],
          ),
          ),
        );
      },
    );
  }

  Widget _buildCard(
    ThemeData theme, {
    required String step,
    required String title,
    String? badge,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.32),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 11,
                backgroundColor: const Color(0xFF20B77A).withValues(alpha: 0.18),
                child: Text(
                  step,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF20B77A),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                ),
              ),
              if (badge != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFF20B77A).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    badge,
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF20B77A),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}
