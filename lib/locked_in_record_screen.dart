import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'community/horizontal_swipe_region.dart';
import 'distraction_service.dart';

typedef AskAiReviewCaller = Future<AskAiAppReviewResult> Function({
  required String requestKey,
  required String phase,
  required String userExplanation,
});

/// Full-page Play Store App Guard Record & Apply for Approve screen.
class LockedInRecordPage extends StatefulWidget {
  final int? initialTab;
  final bool initialSyncRemote;
  final AskAiReviewCaller? askAiCallerOverride;

  const LockedInRecordPage({
    super.key,
    this.initialTab,
    this.initialSyncRemote = true,
    this.askAiCallerOverride,
  });

  @override
  State<LockedInRecordPage> createState() => _LockedInRecordPageState();
}

class _LockedInRecordPageState extends State<LockedInRecordPage> {
  List<AppVerificationNotice> _guardNotices = [];
  List<Map<String, String>> _pendingGuardApps = [];
  int _sheetTab = 0; // 0 = Approved Apps, 1 = Apply for Approve
  bool _busy = false;
  bool _initializedTab = false;
  double _horizontalDragDx = 0;

  @override
  void initState() {
    super.initState();
    if (widget.initialTab != null) {
      _sheetTab = widget.initialTab!.clamp(0, 1);
      _initializedTab = true;
    }
    DistractionService.instance.addListener(_onServiceUpdated);
    _reload(syncRemote: widget.initialSyncRemote);
  }

  @override
  void dispose() {
    DistractionService.instance.removeListener(_onServiceUpdated);
    super.dispose();
  }

  void _onServiceUpdated() {
    if (mounted) {
      _reload(syncRemote: false);
    }
  }

  Future<void> _reload({bool syncRemote = true}) async {
    if (syncRemote && mounted) {
      setState(() => _busy = true);
    }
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
    if (!mounted) return;
    setState(() {
      _guardNotices = notices;
      _pendingGuardApps = pendingApps;
      _busy = false;
      if (!_initializedTab) {
        _initializedTab = true;
        if (notices.any((n) => !n.approved) || pendingApps.isNotEmpty) {
          _sheetTab = 1;
        }
      }
    });
  }

  Future<void> _openAskAiPage() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => LockedInAskAiPage(
          notices: _guardNotices,
          askAiCallerOverride: widget.askAiCallerOverride,
          onUnlocked: () => _reload(syncRemote: false),
        ),
      ),
    );
    if (mounted) {
      await _reload(syncRemote: widget.initialSyncRemote);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pendingAccent = isDark ? Colors.orangeAccent : const Color(0xFFB45309);
    final declinedAccent = isDark ? Colors.redAccent : const Color(0xFFB91C1C);

    final approvedList = _guardNotices.where((n) => n.approved).toList();
    final declinedList = _guardNotices.where((n) => !n.approved).toList();
    final pendingList = _pendingGuardApps.where((p) {
      final pkg = p['packageName'] ?? '';
      return pkg.isNotEmpty && !_guardNotices.any((n) => n.packageName == pkg);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Play Store App Guard Record',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            Text(
              'Apps installed during Locked In mode',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh Approval Status',
            onPressed: _busy ? null : () => _reload(syncRemote: true),
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: FilledButton.tonalIcon(
              key: const ValueKey('record_ask_ai_btn'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                visualDensity: VisualDensity.compact,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: _openAskAiPage,
              icon: const Icon(Icons.auto_awesome_rounded, size: 16),
              label: const Text(
                'Ask AI',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
              child: SegmentedButton<int>(
                segments: [
                  ButtonSegment(
                    value: 0,
                    label: Text('Approved (${approvedList.length})'),
                    icon: const Icon(Icons.verified_rounded, size: 16),
                  ),
                  ButtonSegment(
                    value: 1,
                    label: Text(
                      'Apply for Approve (${declinedList.length + pendingList.length})',
                    ),
                    icon: const Icon(Icons.vpn_key_rounded, size: 16),
                  ),
                ],
                selected: {_sheetTab},
                onSelectionChanged: (sel) =>
                    setState(() => _sheetTab = sel.first),
              ),
            ),
            const Divider(height: 8),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragStart: (_) {
                  _horizontalDragDx = 0;
                },
                onHorizontalDragUpdate: (details) {
                  _horizontalDragDx += details.delta.dx;
                },
                onHorizontalDragEnd: (details) {
                  final velocity = details.primaryVelocity ?? 0;
                  // Left-to-right swipe: Apply for Approve -> Approved -> Back
                  if (velocity > 200 || _horizontalDragDx > 48) {
                    if (_sheetTab == 1) {
                      setState(() => _sheetTab = 0);
                    } else {
                      Navigator.of(context).maybePop();
                    }
                  } else if (velocity < -200 || _horizontalDragDx < -48) {
                    // Right-to-left swipe: Approved -> Apply for Approve
                    if (_sheetTab == 0) {
                      setState(() => _sheetTab = 1);
                    }
                  }
                  _horizontalDragDx = 0;
                },
                child: _sheetTab == 0
                    ? _buildApprovedList(approvedList)
                    : _buildPendingAndDeclinedList(
                        declinedList: declinedList,
                        pendingList: pendingList,
                        isDark: isDark,
                        pendingAccent: pendingAccent,
                        declinedAccent: declinedAccent,
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildApprovedList(List<AppVerificationNotice> approvedList) {
    if (approvedList.isEmpty) {
      return const Center(
        child: Text(
          'No approved Play Store installs recorded yet.',
          style: TextStyle(color: Colors.grey),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: approvedList.length,
      itemBuilder: (_, i) {
        final item = approvedList[i];
        final byAdmin = item.approvedBy == 'admin';
        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.check_circle_rounded,
                      color: Color(0xFF20B77A),
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        item.appName.isNotEmpty
                            ? item.appName
                            : item.packageName,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF20B77A).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        byAdmin ? 'Admin Approved' : 'AI Approved',
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF20B77A),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${item.packageName} • ${item.category}',
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
                if (item.reason.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(item.reason, style: const TextStyle(fontSize: 12)),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildPendingAndDeclinedList({
    required List<AppVerificationNotice> declinedList,
    required List<Map<String, String>> pendingList,
    required bool isDark,
    required Color pendingAccent,
    required Color declinedAccent,
  }) {
    if (declinedList.isEmpty && pendingList.isEmpty) {
      return const Center(
        child: Text(
          'No apps waiting for approval.',
          style: TextStyle(color: Colors.grey),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        ...pendingList.map((app) {
          final pkg = app['packageName'] ?? '';
          final name = app['appName'] ?? pkg;
          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.hourglass_top_rounded,
                        color: pendingAccent,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          name,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      Text(
                        'Frozen • Unchecked',
                        style: TextStyle(fontSize: 11, color: pendingAccent),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    pkg,
                    style: const TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.icon(
                      onPressed: _busy
                          ? null
                          : () async {
                              setState(() => _busy = true);
                              await DistractionService.instance
                                  .verifyAndProcessInstalledApp(pkg, name);
                              await _reload(syncRemote: false);
                            },
                      icon: const Icon(Icons.verified_user_rounded, size: 16),
                      label: const Text('Verify with AI'),
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
        ...declinedList.map((item) {
          final isPendingKey = item.effectiveStatus == 'pending_approval' &&
              item.approvalKey != null &&
              item.approvalKey!.isNotEmpty;
          final isAdminDeclined =
              item.effectiveStatus == 'declined' && item.approvedBy == 'admin';
          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        isPendingKey
                            ? Icons.vpn_key_rounded
                            : Icons.ac_unit_rounded,
                        color: isPendingKey ? pendingAccent : Colors.redAccent,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          item.appName.isNotEmpty
                              ? item.appName
                              : item.packageName,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: (isPendingKey
                                  ? (isDark
                                      ? Colors.orangeAccent
                                      : const Color(0xFFD97706))
                                  : Colors.redAccent)
                              .withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          isPendingKey
                              ? 'Key Created'
                              : (isAdminDeclined ? 'Declined' : 'Frozen'),
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: isPendingKey ? pendingAccent : declinedAccent,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${item.packageName} • ${item.category}',
                    style: const TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                  if (item.reason.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(item.reason, style: const TextStyle(fontSize: 12)),
                  ],
                  const SizedBox(height: 10),
                  if (!isPendingKey)
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.orangeAccent,
                          foregroundColor: Colors.black,
                        ),
                        onPressed: _busy
                            ? null
                            : () async {
                                setState(() => _busy = true);
                                await DistractionService.instance
                                    .applyForAppApproval(item.packageName);
                                await _reload(syncRemote: false);
                              },
                        icon: const Icon(Icons.vpn_key_rounded, size: 16),
                        label: const Text('Apply for Approve'),
                      ),
                    )
                  else
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.orangeAccent.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: Colors.orangeAccent.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Text(
                                'Passkey: ',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Expanded(
                                child: SelectableText(
                                  item.approvalKey!,
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                    color: pendingAccent,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Copy Key',
                                icon: const Icon(Icons.copy_rounded, size: 18),
                                onPressed: () {
                                  Clipboard.setData(
                                    ClipboardData(text: item.approvalKey!),
                                  );
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Copied ${item.approvalKey}! Paste in Ask AI or share with Admin.',
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                          Text(
                            item.syncedToServer
                                ? 'Paste this key in Ask AI (top-right) for AI internet verification, or share with Human Admin (@Arolas_Misham).'
                                : 'Created offline — will sync automatically when online. Tap Refresh once connected.',
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark
                                  ? Colors.white70
                                  : const Color(0xFF334155),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}

class _AskAiChatMsg {
  final bool isUser;
  final String text;
  final bool isUnlocked;
  final bool isDenied;
  final bool verifiedViaWeb;

  const _AskAiChatMsg({
    required this.isUser,
    required this.text,
    this.isUnlocked = false,
    this.isDenied = false,
    this.verifiedViaWeb = false,
  });
}

/// Dedicated in-app AI appeal & internet verification screen accessible from
/// the top-right corner of [LockedInRecordPage] for every user account.
class LockedInAskAiPage extends StatefulWidget {
  final List<AppVerificationNotice> notices;
  final AskAiReviewCaller? askAiCallerOverride;
  final VoidCallback? onUnlocked;

  const LockedInAskAiPage({
    super.key,
    required this.notices,
    this.askAiCallerOverride,
    this.onUnlocked,
  });

  @override
  State<LockedInAskAiPage> createState() => _LockedInAskAiPageState();
}

class _LockedInAskAiPageState extends State<LockedInAskAiPage> {
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final List<_AskAiChatMsg> _messages = <_AskAiChatMsg>[
    const _AskAiChatMsg(
      isUser: false,
      text:
          'Hi! Paste your Apply for Approve passkey (e.g. DA-7K9P2M) here.\n\n'
          'I will inspect what the blocked app is and why it was frozen. If you believe AI blocked an educational, productive, or positive personal growth app by mistake, explain it to me and I will verify it live on the internet.',
    ),
  ];

  String? _activeKey;
  String? _activeAppName;
  bool _activeUnlocked = false;
  int _remainingAppeals = 2;
  bool _sending = false;
  String _loadingLabel = 'Analyzing passkey...';

  @override
  void dispose() {
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients) return;
      _scrollCtrl.animateTo(
        _scrollCtrl.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _sendMessage([String? presetText]) async {
    final raw = (presetText ?? _inputCtrl.text).trim();
    if (raw.isEmpty || _sending) return;
    if (presetText == null) _inputCtrl.clear();

    final detectedKey = DistractionService.extractApprovalKeyFromText(raw);
    setState(() {
      _messages.add(_AskAiChatMsg(isUser: true, text: raw));
    });
    _scrollToBottom();

    if (detectedKey == null && _activeKey == null) {
      setState(() {
        _messages.add(
          const _AskAiChatMsg(
            isUser: false,
            text:
                'Please send a valid passkey first (example: DA-7K9P2M) from the "Apply for Approve" tab so I can look up the blocked app.',
          ),
        );
      });
      _scrollToBottom();
      return;
    }

    final targetKey = detectedKey ?? _activeKey!;
    final phase = detectedKey != null ? 'inspect' : 'appeal';
    final caller = widget.askAiCallerOverride ??
        ({
          required String requestKey,
          required String phase,
          required String userExplanation,
        }) =>
            DistractionService.instance.askAiForAppReview(
              requestKey: requestKey,
              phase: phase,
              userExplanation: userExplanation,
            );

    setState(() {
      _sending = true;
      _loadingLabel = phase == 'inspect'
          ? 'Checking app details & block reason...'
          : 'Searching internet & re-verifying...';
    });

    final result = await caller(
      requestKey: targetKey,
      phase: phase,
      userExplanation: phase == 'appeal' ? raw : '',
    );

    if (!mounted) return;
    setState(() {
      _sending = false;
      if (result.ok || result.requestKey.isNotEmpty) {
        if (result.appName.isNotEmpty || result.decision == 'inspected') {
          _activeKey = targetKey;
          if (result.appName.isNotEmpty) _activeAppName = result.appName;
          _activeUnlocked = result.unlocked;
          _remainingAppeals = result.remainingAppeals;
        }
      }
      _messages.add(
        _AskAiChatMsg(
          isUser: false,
          text: result.message,
          isUnlocked: result.unlocked,
          isDenied: result.decision == 'denied' ||
              result.decision == 'admin_declined' ||
              result.decision == 'limit_reached',
          verifiedViaWeb: result.verifiedViaWeb,
        ),
      );
    });
    _scrollToBottom();

    if (result.unlocked) {
      widget.onUnlocked?.call();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${result.appName.isNotEmpty ? result.appName : 'App'} approved & unlocked!',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final availableKeys = widget.notices
        .where((n) =>
            !n.approved &&
            n.approvalKey != null &&
            n.approvalKey!.isNotEmpty)
        .toList();

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            const Icon(Icons.auto_awesome_rounded, color: Color(0xFF20B77A)),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Ask AI • App Review',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  Text(
                    _activeKey != null
                        ? '$_activeKey${_activeAppName != null ? ' • $_activeAppName' : ''}'
                        : 'Internet-verified unfreeze appeal',
                    style: const TextStyle(fontSize: 11, color: Colors.grey),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      body: HorizontalSwipeRegion(
        onSwipeBackward: () => Navigator.of(context).maybePop(),
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView.builder(
                  controller: _scrollCtrl,
                  padding: const EdgeInsets.all(14),
                  itemCount: _messages.length + (_sending ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (_sending && index == _messages.length) {
                      return Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                _loadingLabel,
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    final msg = _messages[index];
                    final align =
                        msg.isUser ? Alignment.centerRight : Alignment.centerLeft;
                    final Color bubbleBg;
                    if (msg.isUser) {
                      bubbleBg = const Color(0xFF20B77A);
                    } else if (msg.isUnlocked) {
                      bubbleBg = const Color(0xFF20B77A)
                          .withValues(alpha: isDark ? 0.22 : 0.14);
                    } else if (msg.isDenied) {
                      bubbleBg = Colors.redAccent
                          .withValues(alpha: isDark ? 0.18 : 0.10);
                    } else {
                      bubbleBg = theme.colorScheme.surfaceContainerHighest;
                    }
                    final borderColor = msg.isUnlocked
                        ? const Color(0xFF20B77A).withValues(alpha: 0.65)
                        : (msg.isDenied
                            ? Colors.redAccent.withValues(alpha: 0.55)
                            : Colors.transparent);

                    return Align(
                      alignment: align,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.of(context).size.width * 0.84,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: bubbleBg,
                          borderRadius: BorderRadius.circular(14),
                          border: borderColor == Colors.transparent
                              ? null
                              : Border.all(color: borderColor),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!msg.isUser && msg.verifiedViaWeb) ...[
                              Container(
                                margin: const EdgeInsets.only(bottom: 6),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.blueAccent.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.public_rounded,
                                      size: 11,
                                      color: Colors.blueAccent,
                                    ),
                                    SizedBox(width: 4),
                                    Text(
                                      'Verified via Internet Search',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.blueAccent,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            SelectableText(
                              msg.text,
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.35,
                                color: msg.isUser
                                    ? Colors.black
                                    : theme.colorScheme.onSurface,
                                fontWeight: msg.isUser
                                    ? FontWeight.w500
                                    : FontWeight.normal,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              if (availableKeys.isNotEmpty)
                SizedBox(
                  height: 38,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    scrollDirection: Axis.horizontal,
                    itemCount: availableKeys.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, idx) {
                      final n = availableKeys[idx];
                      return ActionChip(
                        key: ValueKey('ask_ai_chip_${n.approvalKey}'),
                        avatar: const Icon(Icons.vpn_key_rounded, size: 14),
                        label: Text(
                          '${n.approvalKey} • ${n.appName}',
                          style: const TextStyle(fontSize: 11),
                        ),
                        onPressed: _sending
                            ? null
                            : () {
                                _inputCtrl.text = n.approvalKey!;
                                _inputCtrl.selection = TextSelection.collapsed(
                                  offset: _inputCtrl.text.length,
                                );
                              },
                      );
                    },
                  ),
                ),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface,
                  border: Border(top: BorderSide(color: theme.dividerColor)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('ask_ai_input'),
                        controller: _inputCtrl,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _sendMessage(),
                        decoration: InputDecoration(
                          hintText: _activeKey == null
                              ? 'Paste passkey (e.g. DA-7K9P2M)...'
                              : (_activeUnlocked
                                  ? 'App unlocked! Paste another passkey if needed...'
                                  : (_remainingAppeals > 0
                                      ? 'Explain why this app is positive/study...'
                                      : 'Contact @Arolas_Misham or paste a new key...')),
                          hintStyle: const TextStyle(fontSize: 12.5),
                          filled: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(22),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      key: const ValueKey('ask_ai_send_btn'),
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFF20B77A),
                        foregroundColor: Colors.black,
                      ),
                      onPressed: _sending ? null : () => _sendMessage(),
                      icon: const Icon(Icons.send_rounded, size: 20),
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
}
