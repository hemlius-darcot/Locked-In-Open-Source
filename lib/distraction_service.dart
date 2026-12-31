import 'dart:convert';
import 'dart:math' as math;
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

class DistractionItem {
  const DistractionItem({
    required this.id,
    required this.name,
    required this.timestamp,
    required this.timeLabel,
  });

  final String id;
  final String name;
  final DateTime timestamp;
  final String timeLabel;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'timestamp': timestamp.toIso8601String(),
    'timeLabel': timeLabel,
  };

  factory DistractionItem.fromJson(Map<String, dynamic> json) {
    return DistractionItem(
      id: json['id']?.toString() ?? DateTime.now().millisecondsSinceEpoch.toString(),
      name: json['name']?.toString() ?? 'Unspecified',
      timestamp: DateTime.tryParse(json['timestamp']?.toString() ?? '') ?? DateTime.now(),
      timeLabel: json['timeLabel']?.toString() ?? '',
    );
  }
}

class InstalledAppInfo {
  final String packageName;
  final String appName;

  const InstalledAppInfo({
    required this.packageName,
    required this.appName,
  });

  factory InstalledAppInfo.fromMap(Map<dynamic, dynamic> map) {
    return InstalledAppInfo(
      packageName: map['packageName']?.toString() ?? '',
      appName: map['appName']?.toString() ?? '',
    );
  }
}

class AppVerificationNotice {
  final String packageName;
  final String appName;
  final bool approved;
  final String category;
  final String title;
  final String reason;
  final DateTime timestamp;
  final String status; // 'approved', 'declined', 'pending_approval'
  final String? approvalKey;
  final String approvedBy; // 'ai', 'admin', ''
  final bool syncedToServer;

  const AppVerificationNotice({
    required this.packageName,
    required this.appName,
    required this.approved,
    required this.category,
    required this.title,
    required this.reason,
    required this.timestamp,
    this.status = '',
    this.approvalKey,
    this.approvedBy = '',
    this.syncedToServer = true,
  });

  String get effectiveStatus {
    if (status.isNotEmpty) return status;
    return approved ? 'approved' : 'declined';
  }

  AppVerificationNotice copyWith({
    bool? approved,
    String? category,
    String? title,
    String? reason,
    DateTime? timestamp,
    String? status,
    String? approvalKey,
    String? approvedBy,
    bool? syncedToServer,
  }) {
    return AppVerificationNotice(
      packageName: packageName,
      appName: appName,
      approved: approved ?? this.approved,
      category: category ?? this.category,
      title: title ?? this.title,
      reason: reason ?? this.reason,
      timestamp: timestamp ?? this.timestamp,
      status: status ?? this.status,
      approvalKey: approvalKey ?? this.approvalKey,
      approvedBy: approvedBy ?? this.approvedBy,
      syncedToServer: syncedToServer ?? this.syncedToServer,
    );
  }

  Map<String, dynamic> toJson() => {
    'packageName': packageName,
    'appName': appName,
    'approved': approved,
    'category': category,
    'title': title,
    'reason': reason,
    'timestamp': timestamp.toIso8601String(),
    'status': effectiveStatus,
    if (approvalKey != null && approvalKey!.isNotEmpty) 'approvalKey': approvalKey,
    if (approvedBy.isNotEmpty) 'approvedBy': approvedBy,
    'syncedToServer': syncedToServer,
  };

  factory AppVerificationNotice.fromJson(Map<String, dynamic> json) {
    final isApproved = json['approved'] == true;
    final rawStatus = json['status']?.toString() ?? '';
    return AppVerificationNotice(
      packageName: json['packageName']?.toString() ?? '',
      appName: json['appName']?.toString() ?? '',
      approved: isApproved,
      category: json['category']?.toString() ?? 'General',
      title: json['title']?.toString() ?? '',
      reason: json['reason']?.toString() ?? '',
      timestamp: DateTime.tryParse(json['timestamp']?.toString() ?? '') ?? DateTime.now(),
      status: rawStatus.isNotEmpty ? rawStatus : (isApproved ? 'approved' : 'declined'),
      approvalKey: json['approvalKey']?.toString(),
      approvedBy: json['approvedBy']?.toString() ?? (isApproved ? 'ai' : ''),
      syncedToServer: json['syncedToServer'] != false,
    );
  }
}

class AskAiAppReviewResult {
  final bool ok;
  final bool unlocked;
  final String decision; // 'inspected' | 'approved' | 'denied' | 'admin_declined' | 'limit_reached' | 'error'
  final String approvedBy; // 'ai' | 'admin' | ''
  final String requestKey;
  final String appName;
  final String packageName;
  final String category;
  final String reason;
  final bool verifiedViaWeb;
  final int remainingAppeals;
  final String message;
  final String error;

  const AskAiAppReviewResult({
    required this.ok,
    required this.unlocked,
    required this.decision,
    this.approvedBy = '',
    this.requestKey = '',
    this.appName = '',
    this.packageName = '',
    this.category = '',
    this.reason = '',
    this.verifiedViaWeb = false,
    this.remainingAppeals = 2,
    required this.message,
    this.error = '',
  });

  factory AskAiAppReviewResult.fromJson(Map<String, dynamic> json) {
    return AskAiAppReviewResult(
      ok: json['ok'] == true,
      unlocked: json['unlocked'] == true,
      decision: json['decision']?.toString() ?? (json['error'] != null ? 'error' : 'inspected'),
      approvedBy: json['approvedBy']?.toString() ?? '',
      requestKey: json['requestKey']?.toString() ?? '',
      appName: json['appName']?.toString() ?? '',
      packageName: json['packageName']?.toString() ?? '',
      category: json['category']?.toString() ?? '',
      reason: json['reason']?.toString() ?? '',
      verifiedViaWeb: json['verifiedViaWeb'] == true,
      remainingAppeals: (json['remainingAppeals'] as num?)?.toInt() ?? 0,
      message: json['message']?.toString() ?? 'Unable to read response from AI server.',
      error: json['error']?.toString() ?? '',
    );
  }
}

class DistractionService {
  static final DistractionService instance = DistractionService._();
  DistractionService._() {
    _platform.setMethodCallHandler(_handleNativeCall);
  }

  static const MethodChannel _platform =
      MethodChannel('com.dayaura.lock/distraction_tracker');

  final List<VoidCallback> _listeners = [];
  void addListener(VoidCallback cb) => _listeners.add(cb);
  void removeListener(VoidCallback cb) => _listeners.remove(cb);
  void _notifyListeners() {
    for (final cb in _listeners) {
      cb();
    }
  }

  VoidCallback? _emergencyUnlockCallback;
  void registerEmergencyUnlockCallback(VoidCallback cb) {
    _emergencyUnlockCallback = cb;
  }
  void unregisterEmergencyUnlockCallback() {
    _emergencyUnlockCallback = null;
  }

  Function(AppVerificationNotice notice)? onAppVerificationNotice;
  Function(AppVerificationNotice notice)? onAdminAppApproved;
  Function(String title, int startMinute, int endMinute)?
      onTaskCompletedFromNotification;

  static const String _supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://your-project.supabase.co',
  );
  static const String _supabaseAnonKey =
      String.fromEnvironment('SUPABASE_ANON_KEY');

  Future<void> _handleNativeCall(MethodCall call) async {
    if (call.method == 'markTaskCompletedFromNotification') {
      final args = call.arguments;
      if (args is Map) {
        final title = args['title']?.toString() ?? '';
        final startMin = (args['startMinute'] as num?)?.toInt() ?? -1;
        final endMin = (args['endMinute'] as num?)?.toInt() ?? -1;
        onTaskCompletedFromNotification?.call(title, startMin, endMin);
      }
      return;
    }
    if (call.method == 'onShizukuStatusChanged' || call.method == 'onShizukuPermissionResult') {
      _notifyListeners();
      return;
    }
    if (call.method == 'openEmergencyUnlock') {
      _emergencyUnlockCallback?.call();
      return;
    }
    if (call.method == 'onAppInstalledDuringTimeLock') {
      final args = call.arguments;
      if (args is Map) {
        final pkg = args['packageName']?.toString() ?? '';
        final appName = args['appName']?.toString() ?? '';
        if (pkg.isNotEmpty) {
          verifyAndProcessInstalledApp(pkg, appName);
        }
      }
      return;
    }
    if (call.method == 'onDistractionLogged') {
      final args = call.arguments;
      if (args is Map) {
        final id = args['id']?.toString();
        final name = args['name']?.toString() ?? 'Distracted';
        final iso = args['timestamp']?.toString();
        final timeLabel = args['timeLabel']?.toString();
        final ts = (iso != null && iso.isNotEmpty) ? DateTime.tryParse(iso) : null;
        await recordDistraction(
          name,
          id: id,
          timestamp: ts,
          timeLabel: timeLabel,
          notifyNative: false,
        );
      }
    }
  }

  Future<bool> freezePackageByGuard(String packageName) async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _platform.invokeMethod<bool>('freezePackageByGuard', {
        'packageName': packageName,
      });
      return res ?? false;
    } catch (e) {
      debugPrint('freezePackageByGuard error: $e');
      return false;
    }
  }

  Future<bool> unfreezePackage(String packageName) async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _platform.invokeMethod<bool>('unfreezePackage', {
        'packageName': packageName,
      });
      return res ?? false;
    } catch (e) {
      debugPrint('unfreezePackage error: $e');
      return false;
    }
  }

  Future<List<Map<String, String>>> getPendingInstalledApps() async {
    if (!Platform.isAndroid) return [];
    try {
      final res = await _platform.invokeListMethod<dynamic>('getPendingInstalledApps');
      if (res != null) {
        return res.map((m) {
          final map = m as Map<dynamic, dynamic>;
          return {
            'packageName': map['packageName']?.toString() ?? '',
            'appName': map['appName']?.toString() ?? '',
          };
        }).toList();
      }
    } catch (e) {
      debugPrint('getPendingInstalledApps error: $e');
    }
    return [];
  }

  Future<void> removePendingInstalledApp(String packageName) async {
    if (!Platform.isAndroid) return;
    try {
      await _platform.invokeMethod('removePendingInstalledApp', {
        'packageName': packageName,
      });
    } catch (_) {}
  }

  Future<File> _smartGuardNoticesFile({Directory? overrideDocsDir}) async {
    final dir = overrideDocsDir ?? await getApplicationDocumentsDirectory();
    return File('${dir.path}/smart_guard_notices.json');
  }

  Future<List<AppVerificationNotice>> loadVerificationNotices({
    Directory? overrideDocsDir,
  }) async {
    try {
      final file = await _smartGuardNoticesFile(overrideDocsDir: overrideDocsDir);
      if (!file.existsSync()) return [];
      final content = file.readAsStringSync();
      final list = jsonDecode(content) as List<dynamic>;
      return list.map((e) => AppVerificationNotice.fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveVerificationNotice(
    AppVerificationNotice notice, {
    Directory? overrideDocsDir,
  }) async {
    try {
      final list = await loadVerificationNotices(overrideDocsDir: overrideDocsDir);
      list.removeWhere((n) => n.packageName == notice.packageName);
      list.insert(0, notice);
      if (list.length > 20) list.removeRange(20, list.length);
      final file = await _smartGuardNoticesFile(overrideDocsDir: overrideDocsDir);
      file.writeAsStringSync(jsonEncode(list.map((e) => e.toJson()).toList()));
    } catch (_) {}
  }

  Future<void> dismissVerificationNotice(
    String packageName, {
    Directory? overrideDocsDir,
  }) async {
    try {
      final list = await loadVerificationNotices(overrideDocsDir: overrideDocsDir);
      list.removeWhere((n) => n.packageName == packageName);
      final file = await _smartGuardNoticesFile(overrideDocsDir: overrideDocsDir);
      file.writeAsStringSync(jsonEncode(list.map((e) => e.toJson()).toList()));
      _notifyListeners();
    } catch (_) {}
  }

  static const String _keyAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  static String generateApprovalPasskey({math.Random? random}) {
    final rnd = random ?? math.Random.secure();
    final chars = List<String>.generate(
      6,
      (_) => _keyAlphabet[rnd.nextInt(_keyAlphabet.length)],
    ).join();
    return 'DA-$chars';
  }

  static String normalizeApprovalKey(String raw) {
    final cleaned = raw.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (cleaned.startsWith('DA') && cleaned.length == 8) {
      return 'DA-${cleaned.substring(2)}';
    }
    if (cleaned.length == 6) {
      return 'DA-$cleaned';
    }
    return raw.trim().toUpperCase();
  }

  static String? extractApprovalKeyFromText(String raw) {
    final match = RegExp(r'\bDA-[A-Z0-9]{6}\b', caseSensitive: false).firstMatch(raw);
    if (match != null) {
      return match.group(0)!.toUpperCase();
    }
    final normalized = normalizeApprovalKey(raw);
    if (RegExp(r'^DA-[A-Z0-9]{6}$').hasMatch(normalized)) {
      return normalized;
    }
    return null;
  }

  String _newGuardDeviceId() {
    final rnd = math.Random.secure();
    final suffix = List<String>.generate(
      10,
      (_) => _keyAlphabet[rnd.nextInt(_keyAlphabet.length)],
    ).join();
    return 'guard_${DateTime.now().millisecondsSinceEpoch}_$suffix';
  }

  Future<String> getOrCreateGuardDeviceId({Directory? overrideDocsDir}) async {
    try {
      final dir = overrideDocsDir ?? await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/smart_guard_device_id.txt');
      if (await file.exists()) {
        final existing = (await file.readAsString()).trim();
        if (existing.isNotEmpty) return existing;
      }
      final id = _newGuardDeviceId();
      await file.writeAsString(id, flush: true);
      return id;
    } catch (_) {
      return 'guard_${DateTime.now().millisecondsSinceEpoch}';
    }
  }

  /// Completely resets Smart Install Guard local records, Supabase session device ID,
  /// and native OS guard states so a new Locked In session never inherits approvals
  /// from an earlier Locked In session.
  Future<void> resetSmartGuardSession({Directory? overrideDocsDir}) async {
    try {
      final dir = overrideDocsDir ?? await getApplicationDocumentsDirectory();
      final noticesFile = File('${dir.path}/smart_guard_notices.json');
      if (await noticesFile.exists()) {
        await noticesFile.delete();
      }
      final deviceIdFile = File('${dir.path}/smart_guard_device_id.txt');
      await deviceIdFile.writeAsString(_newGuardDeviceId(), flush: true);
    } catch (e) {
      debugPrint('resetSmartGuardSession file reset error: $e');
    }
    if (Platform.isAndroid) {
      try {
        await _platform.invokeMethod('clearSmartGuardSession');
      } catch (_) {}
    }
    _notifyListeners();
  }

  Future<bool> _uploadApprovalRequestToServer({
    required String requestKey,
    required String deviceId,
    required String packageName,
    required String appName,
  }) async {
    try {
      final url = Uri.parse('$_supabaseUrl/rest/v1/app_approval_requests');
      final resp = await http
          .post(
            url,
            headers: {
              'apikey': _supabaseAnonKey,
              'Authorization': 'Bearer $_supabaseAnonKey',
              'Content-Type': 'application/json',
              'Prefer': 'resolution=ignore-duplicates,return=minimal',
            },
            body: jsonEncode({
              'request_key': requestKey,
              'device_id': deviceId,
              'package_name': packageName,
              'app_name': appName,
              'status': 'pending',
            }),
          )
          .timeout(const Duration(seconds: 12));
      return resp.statusCode >= 200 && resp.statusCode < 300;
    } catch (e) {
      debugPrint('_uploadApprovalRequestToServer error: $e');
      return false;
    }
  }

  Future<AppVerificationNotice?> applyForAppApproval(String packageName) async {
    final list = await loadVerificationNotices();
    final idx = list.indexWhere((n) => n.packageName == packageName);
    if (idx < 0) return null;

    final existing = list[idx];
    if (existing.approved) return existing;

    // Reuse key only while still actively pending; if declined (e.g. by Admin), generate a fresh new key.
    final key = (existing.effectiveStatus == 'pending_approval' &&
            existing.approvalKey != null &&
            existing.approvalKey!.isNotEmpty)
        ? existing.approvalKey!
        : generateApprovalPasskey();
    final deviceId = await getOrCreateGuardDeviceId();
    final uploaded = await _uploadApprovalRequestToServer(
      requestKey: key,
      deviceId: deviceId,
      packageName: existing.packageName,
      appName: existing.appName,
    );

    final updated = existing.copyWith(
      approved: false,
      status: 'pending_approval',
      title: 'Frozen — Pending Approval',
      reason: uploaded
          ? 'Passkey created. Waiting for Admin approval.'
          : 'Created offline — will sync automatically when online.',
      approvalKey: key,
      approvedBy: '',
      syncedToServer: uploaded,
    );
    await saveVerificationNotice(updated);
    _notifyListeners();
    return updated;
  }

  /// Syncs any offline-created approval keys and checks Supabase for apps
  /// approved by AI appeal or the admin via Telegram `/app {key}` (online or offline->online).
  Future<List<AppVerificationNotice>> syncAppApprovalStatuses({
    http.Client? httpClient,
    Directory? overrideDocsDir,
  }) async {
    final approvedNow = <AppVerificationNotice>[];
    final ownClient = httpClient == null;
    final client = httpClient ?? http.Client();
    try {
      final lockState = await getLockedInState();
      if (overrideDocsDir == null && lockState['isTimeLock'] != true) {
        return approvedNow;
      }

      final deviceId = await getOrCreateGuardDeviceId(overrideDocsDir: overrideDocsDir);
      final notices = await loadVerificationNotices(overrideDocsDir: overrideDocsDir);

      // 1. Retry uploading any local pending_approval requests created offline
      for (final n in notices) {
        if (n.effectiveStatus == 'pending_approval' &&
            !n.syncedToServer &&
            n.approvalKey != null &&
            n.approvalKey!.isNotEmpty) {
          final ok = await _uploadApprovalRequestToServer(
            requestKey: n.approvalKey!,
            deviceId: deviceId,
            packageName: n.packageName,
            appName: n.appName,
          );
          if (ok) {
            await saveVerificationNotice(
              n.copyWith(syncedToServer: true),
              overrideDocsDir: overrideDocsDir,
            );
          }
        }
      }

      // 2. Fetch approved or declined decisions for this device from Supabase
      final url = Uri.parse(
        '$_supabaseUrl/rest/v1/app_approval_requests'
        '?device_id=eq.${Uri.encodeComponent(deviceId)}'
        '&status=in.(approved,declined)'
        '&select=request_key,package_name,app_name,status,approved_by,approved_at',
      );
      final resp = await client
          .get(
            url,
            headers: {
              'apikey': _supabaseAnonKey,
              'Authorization': 'Bearer $_supabaseAnonKey',
            },
          )
          .timeout(const Duration(seconds: 12));

      if (resp.statusCode != 200) return approvedNow;
      final rows = jsonDecode(resp.body) as List<dynamic>;
      if (rows.isEmpty) return approvedNow;

      final currentNotices = await loadVerificationNotices(overrideDocsDir: overrideDocsDir);
      final handledApprovedPkgs = <String>{};
      var anyStateChanged = false;
      for (final row in rows) {
        if (row is! Map) continue;
        final pkg = row['package_name']?.toString() ?? '';
        final appName = row['app_name']?.toString() ?? pkg;
        final reqKey = row['request_key']?.toString() ?? '';
        final rowStatus = row['status']?.toString() ?? '';
        final rawApprovedBy = row['approved_by']?.toString().trim().toLowerCase() ?? '';
        final resolvedApprover = rawApprovedBy == 'ai' ? 'ai' : 'admin';
        if (pkg.isEmpty) continue;

        final existingIdx = currentNotices.indexWhere(
          (n) => n.packageName == pkg || (reqKey.isNotEmpty && n.approvalKey == reqKey),
        );

        if (rowStatus == 'declined') {
          if (handledApprovedPkgs.contains(pkg)) continue;
          if (existingIdx >= 0) {
            final existing = currentNotices[existingIdx];
            if (existing.approved) continue;
            // Ignore older declined keys if the user already generated a newer key
            if (existing.approvalKey != null &&
                existing.approvalKey!.isNotEmpty &&
                reqKey.isNotEmpty &&
                existing.approvalKey != reqKey) {
              continue;
            }
            if (existing.effectiveStatus == 'declined' &&
                existing.approvedBy == 'admin' &&
                existing.approvalKey == reqKey) {
              continue;
            }
          }
          final declinedNotice = AppVerificationNotice(
            packageName: pkg,
            appName: existingIdx >= 0 ? currentNotices[existingIdx].appName : appName,
            approved: false,
            category: 'Declined by Admin',
            title: 'Declined by Admin',
            reason: 'Declined by Admin. Tap Apply for Approve to generate a new key.',
            timestamp: DateTime.now(),
            status: 'declined',
            approvalKey: reqKey.isNotEmpty ? reqKey : (existingIdx >= 0 ? currentNotices[existingIdx].approvalKey : null),
            approvedBy: 'admin',
            syncedToServer: true,
          );
          await saveVerificationNotice(declinedNotice, overrideDocsDir: overrideDocsDir);
          anyStateChanged = true;
          continue;
        }

        if (existingIdx >= 0 && currentNotices[existingIdx].approved) {
          // Ensure native side is unfrozen even if a previous unfreeze missed
          await unfreezePackage(pkg);
          continue;
        }

        await unfreezePackage(pkg);
        final isAi = resolvedApprover == 'ai';
        final updated = AppVerificationNotice(
          packageName: pkg,
          appName: existingIdx >= 0 ? currentNotices[existingIdx].appName : appName,
          approved: true,
          category: isAi ? 'AI Approved' : 'Admin Approved',
          title: isAi ? 'Approved by AI' : 'Approved by Admin',
          reason: isAi ? 'Verified online & unlocked by AI.' : 'Approved by Admin.',
          timestamp: DateTime.now(),
          status: 'approved',
          approvalKey: reqKey.isNotEmpty ? reqKey : (existingIdx >= 0 ? currentNotices[existingIdx].approvalKey : null),
          approvedBy: resolvedApprover,
          syncedToServer: true,
        );
        await saveVerificationNotice(updated, overrideDocsDir: overrideDocsDir);
        handledApprovedPkgs.add(pkg);
        approvedNow.add(updated);
        anyStateChanged = true;
        onAdminAppApproved?.call(updated);
      }
      if (anyStateChanged) {
        _notifyListeners();
      }
    } catch (e) {
      debugPrint('syncAppApprovalStatuses error: $e');
    } finally {
      if (ownClient) {
        client.close();
      }
    }
    return approvedNow;
  }

  /// Contacts DayAura Ask AI Edge Function to inspect why a blocked passkey
  /// app was frozen (`phase == 'inspect'`) or run live internet verification on
  /// a user appeal (`phase == 'appeal'`). Automatically syncs & unfreezes if approved.
  Future<AskAiAppReviewResult> askAiForAppReview({
    required String requestKey,
    String phase = 'inspect',
    String userExplanation = '',
    http.Client? httpClient,
    Directory? overrideDocsDir,
  }) async {
    final normalizedKey = normalizeApprovalKey(requestKey);
    final deviceId = await getOrCreateGuardDeviceId(overrideDocsDir: overrideDocsDir);
    final localNotices = await loadVerificationNotices(overrideDocsDir: overrideDocsDir);
    final matchIdx = localNotices.indexWhere(
      (n) => (n.approvalKey ?? '').toUpperCase() == normalizedKey,
    );
    final matchedNotice = matchIdx >= 0 ? localNotices[matchIdx] : null;

    if (matchedNotice != null && !matchedNotice.syncedToServer && httpClient == null) {
      final uploaded = await _uploadApprovalRequestToServer(
        requestKey: normalizedKey,
        deviceId: deviceId,
        packageName: matchedNotice.packageName,
        appName: matchedNotice.appName,
      );
      if (uploaded) {
        await saveVerificationNotice(
          matchedNotice.copyWith(syncedToServer: true),
          overrideDocsDir: overrideDocsDir,
        );
      }
    }

    final ownClient = httpClient == null;
    final client = httpClient ?? http.Client();
    try {
      final url = Uri.parse('$_supabaseUrl/functions/v1/dayaura-bot');
      final resp = await client
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'action': 'ask_app_review',
              'requestKey': normalizedKey,
              'deviceId': deviceId,
              'phase': phase,
              'userExplanation': userExplanation,
              'localReason': matchedNotice?.reason ?? '',
              'localCategory': matchedNotice?.category ?? '',
            }),
          )
          .timeout(const Duration(seconds: 30));

      if (resp.statusCode != 200) {
        return AskAiAppReviewResult(
          ok: false,
          unlocked: false,
          decision: 'error',
          requestKey: normalizedKey,
          message:
              'Ask AI server returned HTTP ${resp.statusCode}. Please check your internet connection and try again.',
          error: 'http_${resp.statusCode}',
        );
      }

      final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
      final result = AskAiAppReviewResult.fromJson(decoded);

      if (result.unlocked) {
        await syncAppApprovalStatuses(
          httpClient: httpClient,
          overrideDocsDir: overrideDocsDir,
        );
        final resolvedPkg = result.packageName.isNotEmpty
            ? result.packageName
            : (matchedNotice?.packageName ?? '');
        final resolvedName = result.appName.isNotEmpty
            ? result.appName
            : (matchedNotice?.appName ?? resolvedPkg);
        if (resolvedPkg.isNotEmpty) {
          await unfreezePackage(resolvedPkg);
          await removePendingInstalledApp(resolvedPkg);
          final isAdmin = result.approvedBy == 'admin';
          await saveVerificationNotice(
            AppVerificationNotice(
              packageName: resolvedPkg,
              appName: resolvedName,
              approved: true,
              category: isAdmin
                  ? 'Admin Approved'
                  : (result.category.isNotEmpty ? result.category : 'Educational / AI Verified'),
              title: isAdmin ? 'Approved by Admin' : 'Approved by AI',
              reason: result.reason.isNotEmpty
                  ? result.reason
                  : (isAdmin
                      ? 'Approved by Admin.'
                      : 'Verified on internet & unlocked by AI.'),
              timestamp: DateTime.now(),
              status: 'approved',
              approvalKey: normalizedKey,
              approvedBy: isAdmin ? 'admin' : 'ai',
              syncedToServer: true,
            ),
            overrideDocsDir: overrideDocsDir,
          );
          _notifyListeners();
        }
      }

      return result;
    } catch (e) {
      debugPrint('askAiForAppReview error: $e');
      return AskAiAppReviewResult(
        ok: false,
        unlocked: false,
        decision: 'error',
        requestKey: normalizedKey,
        message: 'Could not reach AI verification server ($e). Please check internet and try again.',
        error: 'network_exception',
      );
    } finally {
      if (ownClient) {
        client.close();
      }
    }
  }

  Future<AppVerificationNotice?> verifyAndProcessInstalledApp(
    String packageName,
    String appName,
  ) async {
    try {
      // Check if AI or Admin already approved this package in this/prior record
      final existingList = await loadVerificationNotices();
      final existingIdx = existingList.indexWhere((n) => n.packageName == packageName);
      if (existingIdx >= 0 && existingList[existingIdx].approved) {
        await unfreezePackage(packageName);
        await removePendingInstalledApp(packageName);
        _notifyListeners();
        return existingList[existingIdx];
      }

      final url = Uri.parse('$_supabaseUrl/functions/v1/dayaura-bot');
      final resp = await http.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'action': 'verify_app',
          'packageName': packageName,
          'appName': appName,
        }),
      ).timeout(const Duration(seconds: 20));

      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final approved = data['approved'] == true;
        final category = data['category']?.toString() ?? (approved ? 'Educational' : 'Gaming / Distraction');
        final title = data['title']?.toString() ?? (approved ? 'Study App Approved' : 'Distraction App Detected');
        final reason = data['reason']?.toString() ?? '';

        final notice = AppVerificationNotice(
          packageName: packageName,
          appName: appName,
          approved: approved,
          category: category,
          title: title,
          reason: reason,
          timestamp: DateTime.now(),
          status: approved ? 'approved' : 'declined',
          approvedBy: approved ? 'ai' : '',
          syncedToServer: true,
        );

        if (!approved) {
          // Keep hardware-frozen (no forced silent uninstall!) until AI/Admin approves
          await freezePackageByGuard(packageName);
        } else {
          // Unfreeze immediately
          await unfreezePackage(packageName);
        }

        await removePendingInstalledApp(packageName);
        await saveVerificationNotice(notice);
        onAppVerificationNotice?.call(notice);
        _notifyListeners();
        return notice;
      }
    } catch (e) {
      debugPrint('verifyAndProcessInstalledApp error for $packageName: $e');
    }
    return null;
  }

  Future<bool> canDrawOverlays() async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _platform.invokeMethod<bool>('canDrawOverlays');
      return res ?? false;
    } catch (e) {
      debugPrint('Error checking overlay permission: $e');
      return false;
    }
  }

  Future<void> requestOverlayPermission() async {
    if (!Platform.isAndroid) return;
    try {
      await _platform.invokeMethod('requestOverlayPermission');
    } catch (e) {
      debugPrint('Error requesting overlay permission: $e');
    }
  }

  Future<bool> startFloatingTracker() async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _platform.invokeMethod<bool>('startFloatingService');
      return res ?? false;
    } catch (e) {
      debugPrint('Error starting floating service: $e');
      return false;
    }
  }

  Future<void> stopFloatingTracker() async {
    if (!Platform.isAndroid) return;
    try {
      await _platform.invokeMethod('stopFloatingService');
    } catch (e) {
      debugPrint('Error stopping floating service: $e');
    }
  }

  Future<bool> isFloatingTrackerRunning() async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _platform.invokeMethod<bool>('isFloatingServiceRunning');
      return res ?? false;
    } catch (e) {
      return false;
    }
  }

  Future<bool> canAccessUsageStats() async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _platform.invokeMethod<bool>('canAccessUsageStats');
      return res ?? false;
    } catch (e) {
      debugPrint('Error checking usage stats permission: $e');
      return false;
    }
  }

  Future<void> requestUsageStatsPermission() async {
    if (!Platform.isAndroid) return;
    try {
      await _platform.invokeMethod('requestUsageStatsPermission');
    } catch (e) {
      debugPrint('Error requesting usage stats permission: $e');
    }
  }

  Future<List<InstalledAppInfo>> getInstalledApps() async {
    if (!Platform.isAndroid) return [];
    try {
      final res = await _platform.invokeListMethod<dynamic>('getInstalledApps');
      if (res == null) return [];
      return res.whereType<Map>().map((m) => InstalledAppInfo.fromMap(m)).toList();
    } catch (e) {
      debugPrint('Error getting installed apps: $e');
      return [];
    }
  }

  Future<List<String>> getDistractingApps() async {
    if (!Platform.isAndroid) return [];
    try {
      final res = await _platform.invokeListMethod<dynamic>('getDistractingApps');
      if (res == null) return [];
      return res.map((e) => e.toString()).toList();
    } catch (e) {
      debugPrint('Error getting distracting apps: $e');
      return [];
    }
  }

  Future<void> saveDistractingApps(List<String> packages) async {
    if (!Platform.isAndroid) return;
    try {
      await _platform.invokeMethod('saveDistractingApps', {'packages': packages});
    } catch (e) {
      debugPrint('Error saving distracting apps: $e');
    }
  }

  Future<Map<String, int>> getAppDailyLimits() async {
    if (!Platform.isAndroid) return {};
    try {
      final res = await _platform.invokeMapMethod<String, dynamic>('getAppDailyLimits');
      if (res == null) return {};
      return res.map((key, value) => MapEntry(key, (value as num).toInt()));
    } catch (e) {
      debugPrint('Error getting app daily limits: $e');
      return {};
    }
  }

  Future<void> saveAppDailyLimits(Map<String, int> limits) async {
    if (!Platform.isAndroid) return;
    try {
      await _platform.invokeMethod('saveAppDailyLimits', {'limits': limits});
    } catch (e) {
      debugPrint('Error saving app daily limits: $e');
    }
  }

  Future<Map<String, int>> getAppDailyUsage() async {
    if (!Platform.isAndroid) return {};
    try {
      final res = await _platform.invokeMapMethod<String, dynamic>('getAppDailyUsage');
      if (res == null) return {};
      return res.map((key, value) => MapEntry(key, (value as num).toInt()));
    } catch (e) {
      debugPrint('Error getting app daily usage: $e');
      return {};
    }
  }

  Future<bool> isDeviceAdminActive() async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _platform.invokeMethod<bool>('isDeviceAdminActive');
      return res ?? false;
    } catch (e) {
      debugPrint('Error checking device admin: $e');
      return false;
    }
  }

  Future<void> requestDeviceAdmin() async {
    if (!Platform.isAndroid) return;
    try {
      await _platform.invokeMethod('requestDeviceAdmin');
    } catch (e) {
      debugPrint('Error requesting device admin: $e');
    }
  }

  Future<bool> isAccessibilityServiceEnabled() async {
    if (!Platform.isAndroid) return false;
    try {
      final res =
          await _platform.invokeMethod<bool>('isAccessibilityServiceEnabled');
      return res ?? false;
    } catch (e) {
      debugPrint('Error checking accessibility: $e');
      return false;
    }
  }

  Future<void> requestAccessibilityPermission() async {
    if (!Platform.isAndroid) return;
    try {
      await _platform.invokeMethod('requestAccessibilityPermission');
    } catch (e) {
      debugPrint('Error requesting accessibility permission: $e');
    }
  }

  Future<bool> openAutostartSettings() async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _platform.invokeMethod<bool>('openAutostartSettings');
      return res ?? false;
    } catch (e) {
      debugPrint('Error opening autostart settings: $e');
      return false;
    }
  }

  Future<bool> openBatteryOptimizationSettings() async {
    if (!Platform.isAndroid) return false;
    try {
      final res =
          await _platform.invokeMethod<bool>('openBatteryOptimizationSettings');
      return res ?? false;
    } catch (e) {
      debugPrint('Error opening battery optimization settings: $e');
      return false;
    }
  }

  Future<bool> isBatteryOptimizationIgnored() async {
    if (!Platform.isAndroid) return false;
    try {
      final res =
          await _platform.invokeMethod<bool>('isBatteryOptimizationIgnored');
      return res ?? false;
    } catch (e) {
      debugPrint('Error checking battery optimization: $e');
      return false;
    }
  }

  Future<Map<String, dynamic>> getBlockedWebsites() async {
    if (!Platform.isAndroid) {
      return {'websites': <String>[], 'blockAdult': true, 'blockGambling': true, 'forceSafeSearch': true};
    }
    try {
      final res =
          await _platform.invokeMapMethod<String, dynamic>('getBlockedWebsites');
      if (res == null) {
        return {'websites': <String>[], 'blockAdult': true, 'blockGambling': true, 'forceSafeSearch': true};
      }
      final rawList = res['websites'];
      final list =
          (rawList is List) ? rawList.map((e) => e.toString()).toList() : <String>[];
      return {
        'websites': list,
        'blockAdult': res['blockAdult'] as bool? ?? true,
        'blockGambling': res['blockGambling'] as bool? ?? true,
        'forceSafeSearch': res['forceSafeSearch'] as bool? ?? true,
      };
    } catch (e) {
      debugPrint('Error getting blocked websites: $e');
      return {'websites': <String>[], 'blockAdult': true, 'blockGambling': true, 'forceSafeSearch': true};
    }
  }

  Future<void> saveBlockedWebsites(
    List<String> websites, {
    bool blockAdult = true,
    bool blockGambling = true,
    bool forceSafeSearch = true,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _platform.invokeMethod('saveBlockedWebsites', {
        'websites': websites,
        'blockAdult': blockAdult,
        'blockGambling': blockGambling,
        'forceSafeSearch': forceSafeSearch,
      });
    } catch (e) {
      debugPrint('Error saving blocked websites: $e');
    }
  }

  Future<bool> prepareVpn() async {
    if (!Platform.isAndroid) return true;
    try {
      final res = await _platform.invokeMethod<bool>('prepareVpn');
      return res ?? true;
    } catch (e) {
      debugPrint('Error preparing VPN: $e');
      return true;
    }
  }

  Future<void> startVpn() async {
    if (!Platform.isAndroid) return;
    try {
      await _platform.invokeMethod('startVpn');
    } catch (e) {
      debugPrint('Error starting VPN: $e');
    }
  }

  Future<void> stopVpn() async {
    if (!Platform.isAndroid) return;
    try {
      await _platform.invokeMethod('stopVpn');
    } catch (e) {
      debugPrint('Error stopping VPN: $e');
    }
  }

  Future<bool> isVpnRunning() async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _platform.invokeMethod<bool>('isVpnRunning');
      return res ?? false;
    } catch (e) {
      return false;
    }
  }

  Future<Map<String, dynamic>> getLockedInConfig() async {
    if (!Platform.isAndroid) {
      return {'mode': 'none', 'untilEpoch': 0};
    }
    try {
      final res =
          await _platform.invokeMapMethod<String, dynamic>('getLockedInConfig');
      return {
        'mode': res?['mode']?.toString() ?? 'none',
        'untilEpoch': (res?['untilEpoch'] as num?)?.toInt() ?? 0,
      };
    } catch (e) {
      debugPrint('Error getting locked in config: $e');
      return {'mode': 'none', 'untilEpoch': 0};
    }
  }

  Future<Map<String, dynamic>> getLockedInState() async {
    final cfg = await getLockedInConfig();
    final mode = cfg['mode'] as String? ?? 'none';
    final until = cfg['untilEpoch'] as int? ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    final isTime = mode == 'time_lock' && now < until;
    return {
      'mode': mode,
      'active': isTime,
      'isTimeLock': isTime,
      'isMindLock': false,
      'untilEpoch': until,
    };
  }

  Future<void> setLockedInMode({
    required String mode, // 'none', 'time_lock'
    int untilEpoch = 0,
  }) async {
    if (Platform.isAndroid) {
      try {
        await _platform.invokeMethod('setLockedInMode', {
          'mode': mode,
          'untilEpoch': untilEpoch,
        });
      } catch (e) {
        debugPrint('Error setting locked in mode: $e');
      }
    }
    if (mode != 'time_lock') {
      await resetSmartGuardSession();
    }
  }

  Future<void> setLockedInState({
    required bool active,
    required int untilEpoch,
  }) async {
    await setLockedInMode(
      mode: active ? 'time_lock' : 'none',
      untilEpoch: untilEpoch,
    );
  }

  Future<Map<String, dynamic>> checkShizukuStatus() async {
    if (!Platform.isAndroid) {
      return {'isRunning': false, 'hasPermission': false, 'isDeviceOwner': false};
    }
    try {
      final res = await _platform.invokeMapMethod<String, dynamic>('checkShizukuStatus');
      return {
        'isRunning': res?['isRunning'] as bool? ?? false,
        'hasPermission': res?['hasPermission'] as bool? ?? false,
        'isDeviceOwner': res?['isDeviceOwner'] as bool? ?? false,
      };
    } catch (e) {
      debugPrint('Error checking Shizuku status: $e');
      return {'isRunning': false, 'hasPermission': false, 'isDeviceOwner': false};
    }
  }

  Future<Map<String, dynamic>> requestShizukuPermission() async {
    if (!Platform.isAndroid) return {'success': false};
    try {
      final res = await _platform.invokeMapMethod<String, dynamic>('requestShizukuPermission');
      return res ?? {'success': false};
    } catch (e) {
      return {'success': false, 'message': e.toString()};
    }
  }

  Future<Map<String, dynamic>> activateDeviceOwnerViaShizuku({bool autoRemoveUsers = false}) async {
    if (!Platform.isAndroid) return {'success': false, 'message': 'Android only'};
    try {
      final res = await _platform.invokeMapMethod<String, dynamic>('activateDeviceOwnerViaShizuku', {
        'autoRemoveUsers': autoRemoveUsers,
      });
      return res ?? {'success': false, 'message': 'No response from system'};
    } catch (e) {
      return {'success': false, 'message': e.toString()};
    }
  }

  Future<Map<String, dynamic>> removeSecondaryUsersViaShizuku() async {
    if (!Platform.isAndroid) return {'success': false};
    try {
      final res = await _platform.invokeMapMethod<String, dynamic>('removeSecondaryUsersViaShizuku');
      return res ?? {'success': false};
    } catch (e) {
      return {'success': false, 'message': e.toString()};
    }
  }

  Future<bool> openDualAppsSettings() async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _platform.invokeMethod<bool>('openDualAppsSettings');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openAccountsSettings() async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _platform.invokeMethod<bool>('openAccountsSettings');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> isDeviceOwner() async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _platform.invokeMethod<bool>('isDeviceOwner');
      return res ?? false;
    } catch (e) {
      return false;
    }
  }

  Future<Map<String, dynamic>> releaseDeviceOwner() async {
    if (!Platform.isAndroid) return {'success': true};
    try {
      final res = await _platform.invokeMapMethod<String, dynamic>('releaseDeviceOwner');
      return res ?? {'success': false};
    } catch (e) {
      return {'success': false, 'message': e.toString()};
    }
  }

  Future<bool> openShizukuApp() async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _platform.invokeMethod<bool>('openShizukuApp');
      return res ?? false;
    } catch (e) {
      return false;
    }
  }

  Future<Map<String, dynamic>> getWirelessAdbPreCheck() async {
    if (!Platform.isAndroid) {
      return {
        'isDeviceOwner': false,
        'isWifiConnected': false,
        'supportsWirelessDebugging': false,
      };
    }
    try {
      final res = await _platform.invokeMapMethod<String, dynamic>('getWirelessAdbPreCheck');
      return res ?? {};
    } catch (e) {
      return {'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> discoverWirelessAdbPorts() async {
    if (!Platform.isAndroid) return {};
    try {
      final res = await _platform.invokeMapMethod<String, dynamic>('discoverWirelessAdbPorts');
      return res ?? {};
    } catch (e) {
      return {'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> pairAndActivateDeviceOwner({
    String? pairingHost,
    required int pairingPort,
    required String pairingCode,
    int connectPort = 0,
    bool autoRemoveSecondaryUsers = false,
  }) async {
    if (!Platform.isAndroid) {
      return {
        'success': false,
        'isDeviceOwner': false,
        'message': 'Wireless ADB pairing is supported on Android devices only.',
      };
    }
    try {
      final res = await _platform.invokeMapMethod<String, dynamic>(
        'pairAndActivateDeviceOwner',
        {
          'pairingHost': pairingHost,
          'pairingPort': pairingPort,
          'pairingCode': pairingCode,
          'connectPort': connectPort,
          'autoRemoveSecondaryUsers': autoRemoveSecondaryUsers,
        },
      );
      return res ?? {'success': false, 'isDeviceOwner': false};
    } catch (e) {
      return {
        'success': false,
        'isDeviceOwner': false,
        'message': e.toString(),
      };
    }
  }

  Future<bool> openWirelessDebuggingSettings() async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _platform.invokeMethod<bool>('openWirelessDebuggingSettings');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> startWirelessAdbPairingSession({required bool isBangla}) async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _platform.invokeMethod<bool>(
        'startWirelessAdbPairingSession',
        {'isBangla': isBangla},
      );
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> stopWirelessAdbPairingSession() async {
    if (!Platform.isAndroid) return;
    try {
      await _platform.invokeMethod('stopWirelessAdbPairingSession');
    } catch (_) {}
  }

  Future<Map<String, dynamic>> startAndActivateDeviceOwner({
    bool autoRemoveSecondaryUsers = false,
  }) async {
    if (!Platform.isAndroid) {
      return {
        'success': false,
        'isDeviceOwner': false,
        'message': 'Wireless ADB activation is supported on Android devices only.',
      };
    }
    try {
      final res = await _platform.invokeMapMethod<String, dynamic>(
        'startAndActivateDeviceOwner',
        {'autoRemoveSecondaryUsers': autoRemoveSecondaryUsers},
      );
      return res ?? {'success': false, 'isDeviceOwner': false};
    } catch (e) {
      return {
        'success': false,
        'isDeviceOwner': false,
        'message': e.toString(),
      };
    }
  }

  /// Multi-slot daily passcode generation for daytime (Start time until 11:59:59 PM).
  /// Generates a distinct deterministic passcode for each slot (1 to 10).
  static String getDailyPasscode({
    required int month,
    required int day,
    int slot = 1,
  }) {
    final mStr = month.toString().padLeft(2, '0');
    final dStr = day.toString().padLeft(2, '0');
    final sStr = slot.toString().padLeft(2, '0');
    final key = '$mStr-$dStr-slot$sStr';
    final raw = utf8.encode('DayAura_LockedIn_MultiSlot_2026_Secure_$key');
    final digest = sha256.convert(raw).toString();
    final pin = int.parse(digest.substring(0, 8), radix: 16) % 900000 + 100000;
    return 'DA-$pin';
  }

  static List<String> getTodayPasscodes({DateTime? date}) {
    final dt = date ?? DateTime.now();
    return List.generate(
      10,
      (index) => getDailyPasscode(month: dt.month, day: dt.day, slot: index + 1),
    );
  }

  static String getTodayPasscode({DateTime? date, int slot = 1}) {
    final dt = date ?? DateTime.now();
    return getDailyPasscode(month: dt.month, day: dt.day, slot: slot);
  }

  static const String _midnightMasterKey =
      String.fromEnvironment('EMERGENCY_MASTER_KEY');

  /// Generates a lightweight offline encrypted token for the current 5-minute window.
  /// Rotates every 5 minutes (300,000 ms).
  /// Takes ~0.02ms, zero battery drain.
  static String generateMidnightChallenge({DateTime? time}) {
    final dt = time ?? DateTime.now();
    final window = dt.millisecondsSinceEpoch ~/ 300000; // 5-minute window
    final pin = calculateMidnightUnlockCode(window);
    final payload = utf8.encode('$window:$pin');
    final rnd = math.Random();
    final saltInt = rnd.nextInt(0xFFFFFF);
    final salt = saltInt.toRadixString(16).padLeft(6, '0');
    final keystream = sha256.convert(utf8.encode('$_midnightMasterKey:$salt')).bytes;
    final cipher = List<int>.generate(payload.length, (i) => payload[i] ^ keystream[i % keystream.length]);
    final combined = <int>[...utf8.encode('${salt}_'), ...cipher];
    return base64UrlEncode(combined).replaceAll('=', '');
  }

  /// Calculates the 6-digit numeric unlock code for a specific 5-minute window.
  static String calculateMidnightUnlockCode(int fiveMinWindow) {
    final raw = utf8.encode('DayAura_5Min_PIN_${fiveMinWindow}_$_midnightMasterKey');
    final digest = sha256.convert(raw).toString();
    final pin = int.parse(digest.substring(0, 8), radix: 16) % 900000 + 100000;
    return pin.toString();
  }

  /// Decodes the 5-minute window and PIN from an encrypted token.
  static Map<String, dynamic>? decodeMidnightChallenge(String token) {
    try {
      var norm = token.trim();
      final pad = norm.length % 4;
      if (pad != 0) {
        norm += '=' * (4 - pad);
      }
      final raw = base64Url.decode(norm);
      final rawStr = String.fromCharCodes(raw);
      final underscoreIdx = rawStr.indexOf('_');
      if (underscoreIdx == -1) return null;
      final salt = rawStr.substring(0, underscoreIdx);
      final cipher = raw.sublist(underscoreIdx + 1);
      final keystream = sha256.convert(utf8.encode('$_midnightMasterKey:$salt')).bytes;
      final payloadBytes = List<int>.generate(cipher.length, (i) => cipher[i] ^ keystream[i % keystream.length]);
      final payload = utf8.decode(payloadBytes);
      final parts = payload.split(':');
      if (parts.length != 2) return null;
      final win = int.tryParse(parts[0]);
      if (win == null) return null;
      return {'window': win, 'pin': parts[1]};
    } catch (_) {
      return null;
    }
  }

  /// Duration of the initial direct-code grace period after Locked In starts (2 hours).
  static const int graceDurationMs = 2 * 60 * 60 * 1000;

  /// Returns the current 5-minute window index.
  static int currentFiveMinWindow({DateTime? time}) {
    final dt = time ?? DateTime.now();
    return dt.millisecondsSinceEpoch ~/ 300000;
  }

  /// Returns the current 6-digit TOTP PIN rotating every 5 minutes.
  static String getCurrent5MinUnlockPin({DateTime? time}) =>
      calculateMidnightUnlockCode(currentFiveMinWindow(time: time));

  /// Remaining time before the current 5-minute PIN/challenge rotates.
  static Duration get5MinWindowRemaining({DateTime? time}) {
    final dt = time ?? DateTime.now();
    final remMs = 300000 - (dt.millisecondsSinceEpoch % 300000);
    return Duration(milliseconds: remMs);
  }

  /// Evaluates whether the 2-hour grace period from [startEpochMs] has elapsed.
  static bool isEncryptedPhaseForStart(int startEpochMs, {DateTime? now}) {
    if (startEpochMs <= 0) return false;
    final currentMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
    return (currentMs - startEpochMs) >= graceDurationMs;
  }

  /// Returns remaining duration of the 2-hour grace period for [startEpochMs].
  static Duration graceRemainingForStart(int startEpochMs, {DateTime? now}) {
    if (startEpochMs <= 0) return Duration.zero;
    final currentMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final remMs = (startEpochMs + graceDurationMs) - currentMs;
    if (remMs <= 0) return Duration.zero;
    return Duration(milliseconds: remMs);
  }

  /// Returns the session start epoch in milliseconds from `locked_in_session.json`, or 0.
  Future<int> getSessionStartEpoch() async {
    try {
      final file = await _lockedInSessionFile();
      if (!await file.exists()) return 0;
      final content = await file.readAsString();
      if (content.trim().isEmpty) return 0;
      final decoded = jsonDecode(content);
      if (decoded is! Map<String, dynamic>) return 0;
      return (decoded['startEpoch'] as num?)?.toInt() ?? 0;
    } catch (_) {
      return 0;
    }
  }

  /// Checks whether the current session has entered Encrypted Phase
  /// (2 hours after Locked In started).
  Future<bool> isMidnightPhase() async {
    final startEpoch = await getSessionStartEpoch();
    return isEncryptedPhaseForStart(startEpoch);
  }

  /// Retrieves the current session's slot number (1..10).
  Future<int> getCurrentSessionSlot() async {
    try {
      final file = await _lockedInSessionFile();
      if (!await file.exists()) return 1;
      final content = await file.readAsString();
      if (content.trim().isEmpty) return 1;
      final decoded = jsonDecode(content);
      if (decoded is! Map<String, dynamic>) return 1;
      return (decoded['slot'] as num?)?.toInt() ?? 1;
    } catch (_) {
      return 1;
    }
  }

  /// Verifies an entered passcode.
  /// - When [use5MinTotp] or [isMidnight] is true: checks 5-min rotating TOTP code
  ///   against the current and previous 5-minute window (used for both first 2h
  ///   direct PIN and post-2h encrypted challenge flow).
  /// - Otherwise: legacy daily slot passcode compatibility check.
  static bool verifyUnlockPasscode(
    String input, {
    DateTime? date,
    int? currentSlot,
    bool isMidnight = false,
    bool use5MinTotp = false,
  }) {
    final clean = input.trim().toUpperCase().replaceAll('DA-', '').replaceAll('-', '');
    if (clean.length != 6) return false;

    if (isMidnight || use5MinTotp) {
      final now = date ?? DateTime.now();
      final currentWin = now.millisecondsSinceEpoch ~/ 300000; // 5-minute window
      for (int i = 0; i < 2; i++) {
        final win = currentWin - i;
        if (calculateMidnightUnlockCode(win) == clean) {
          return true;
        }
      }
      return false;
    } else {
      final dt = date ?? DateTime.now();
      if (currentSlot != null && currentSlot >= 1 && currentSlot <= 10) {
        final slotCode = getDailyPasscode(month: dt.month, day: dt.day, slot: currentSlot).replaceAll('DA-', '');
        if (slotCode == clean) return true;
      }
      final validCodes = getTodayPasscodes(date: dt);
      return validCodes.any((c) => c.replaceAll('DA-', '') == clean);
    }
  }

  Future<File> _lockedInSessionFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/locked_in_session.json');
  }

  Future<int> registerTimeLockStart() async {
    try {
      final file = await _lockedInSessionFile();
      final now = DateTime.now();
      final today = _dateKey(now);
      int slot = 1;

      if (await file.exists()) {
        final content = await file.readAsString();
        if (content.trim().isNotEmpty) {
          final decoded = jsonDecode(content);
          if (decoded is Map<String, dynamic> && decoded['date'] == today) {
            final prevSlot = (decoded['slot'] as num?)?.toInt() ?? 0;
            slot = prevSlot + 1;
          }
        }
      }

      await file.writeAsString(jsonEncode({
        'date': today,
        'startEpoch': now.millisecondsSinceEpoch,
        'slot': slot,
      }));
      await resetSmartGuardSession();
      return slot;
    } catch (e) {
      debugPrint('Error registering time lock start: $e');
      return 1;
    }
  }

  /// Returns the current 5-minute rotating 6-digit unlock PIN if Locked In is
  /// within the first 2 hours of starting; returns null once 2 hours elapse.
  Future<String?> getGracePeriodPasscode() async {
    try {
      final state = await getLockedInState();
      final isTimeLock = state['isTimeLock'] == true;
      if (!isTimeLock) return null;

      final startEpoch = await getSessionStartEpoch();
      if (startEpoch <= 0) return null;
      if (isEncryptedPhaseForStart(startEpoch)) return null;

      return getCurrent5MinUnlockPin();
    } catch (e) {
      debugPrint('Error getting grace period passcode: $e');
      return null;
    }
  }

  Future<File> _storageFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/today_distractions.json');
  }

  String _dateKey(DateTime dt) =>
      '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  String _formatTimeLabel(DateTime dt) {
    final h12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    return '${h12.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')} $ampm';
  }

  Future<List<DistractionItem>> loadTodayDistractions() async {
    // Also check for any native offline logged distractions
    await _syncPendingNativeDistractions();

    try {
      final file = await _storageFile();
      if (!await file.exists()) return [];
      final content = await file.readAsString();
      if (content.trim().isEmpty) return [];
      final decoded = jsonDecode(content);
      if (decoded is! Map<String, dynamic>) return [];

      final today = _dateKey(DateTime.now());
      if (decoded['date'] != today) {
        // Different day - reset today file
        return [];
      }

      final list = decoded['items'];
      if (list is! List) return [];
      final rawItems = list
          .whereType<Map>()
          .map((m) => DistractionItem.fromJson(Map<String, dynamic>.from(m)))
          .toList();

      final List<DistractionItem> deduplicated = [];
      for (final item in rawItems) {
        final isDup = deduplicated.any((d) =>
            d.id == item.id ||
            (d.name.trim().toLowerCase() == item.name.trim().toLowerCase() &&
                d.timestamp.difference(item.timestamp).abs().inSeconds < 15));
        if (!isDup) {
          deduplicated.add(item);
        }
      }

      if (deduplicated.length != rawItems.length) {
        final data = {
          'date': decoded['date'],
          'items': deduplicated.map((i) => i.toJson()).toList(),
        };
        await file.writeAsString(jsonEncode(data), flush: true);
      }

      if (Platform.isAndroid && deduplicated.isNotEmpty) {
        try {
          _platform.invokeMethod('syncTodayDistractions', {
            'items': deduplicated.map((i) => i.toJson()).toList(),
          });
        } catch (_) {}
      }

      return deduplicated;
    } catch (e) {
      debugPrint('Error loading today distractions: $e');
      return [];
    }
  }

  Future<void> recordDistraction(
    String name, {
    String? id,
    DateTime? timestamp,
    String? timeLabel,
    bool notifyNative = true,
  }) async {
    final now = timestamp ?? DateTime.now();
    final effectiveId =
        (id != null && id.isNotEmpty) ? id : '${now.millisecondsSinceEpoch}';
    final effectiveTimeLabel =
        (timeLabel != null && timeLabel.isNotEmpty)
            ? timeLabel
            : _formatTimeLabel(now);

    final cleanName = name.trim().isEmpty ? 'Distraction' : name.trim();

    final current = await loadTodayDistractions();

    final isDup = current.any((c) {
      if (c.id == effectiveId) return true;
      if (c.name.trim().toLowerCase() == cleanName.toLowerCase()) {
        final diff = c.timestamp.difference(now).abs().inSeconds;
        if (diff < 15) return true;
      }
      return false;
    });

    if (isDup) return;

    final newItem = DistractionItem(
      id: effectiveId,
      name: cleanName,
      timestamp: now,
      timeLabel: effectiveTimeLabel,
    );
    current.add(newItem);

    final file = await _storageFile();
    final data = {
      'date': _dateKey(now),
      'items': current.map((i) => i.toJson()).toList(),
    };
    await file.writeAsString(jsonEncode(data), flush: true);

    if (notifyNative && Platform.isAndroid) {
      try {
        await _platform.invokeMethod('distractionLogged', newItem.toJson());
      } catch (_) {}
    }

    _notifyListeners();
  }

  Future<void> deleteDistraction(String id) async {
    final current = await loadTodayDistractions();
    current.removeWhere((i) => i.id == id);
    final file = await _storageFile();
    final data = {
      'date': _dateKey(DateTime.now()),
      'items': current.map((i) => i.toJson()).toList(),
    };
    await file.writeAsString(jsonEncode(data), flush: true);
    _notifyListeners();
  }

  Future<void> clearToday() async {
    final file = await _storageFile();
    if (await file.exists()) {
      await file.delete();
    }
    _notifyListeners();
  }

  /// Checks if native Android background service wrote any distractions to disk while Flutter was suspended
  Future<void> _syncPendingNativeDistractions() async {
    if (!Platform.isAndroid) return;
    try {
      final res =
          await _platform.invokeMethod<List<dynamic>>('getPendingDistractions');
      if (res != null && res.isNotEmpty) {
        final current = await _loadRawItems();
        var addedAny = false;
        for (final item in res) {
          if (item is Map) {
            final parsed =
                DistractionItem.fromJson(Map<String, dynamic>.from(item));
            final isDup = current.any((c) =>
                c.id == parsed.id ||
                (c.name.trim().toLowerCase() == parsed.name.trim().toLowerCase() &&
                    c.timestamp.difference(parsed.timestamp).abs().inSeconds < 15));
            if (!isDup) {
              current.add(parsed);
              addedAny = true;
            }
          }
        }
        if (addedAny) {
          final file = await _storageFile();
          final data = {
            'date': _dateKey(DateTime.now()),
            'items': current.map((i) => i.toJson()).toList(),
          };
          await file.writeAsString(jsonEncode(data), flush: true);
        }
      }
    } catch (_) {}
  }

  Future<List<DistractionItem>> _loadRawItems() async {
    try {
      final file = await _storageFile();
      if (!await file.exists()) return [];
      final content = await file.readAsString();
      final decoded = jsonDecode(content);
      if (decoded is Map<String, dynamic> && decoded['items'] is List) {
        return (decoded['items'] as List)
            .whereType<Map>()
            .map((m) => DistractionItem.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      }
    } catch (_) {}
    return [];
  }

  Future<List<String>> getPinnedChips() async {
    if (!Platform.isAndroid) return [];
    try {
      final res = await _platform.invokeMethod<List<dynamic>>('getPinnedChips');
      return res?.map((e) => e.toString()).toList() ?? [];
    } catch (_) {
      return [];
    }
  }

  Future<void> savePinnedChips(List<String> list) async {
    if (!Platform.isAndroid) return;
    try {
      await _platform.invokeMethod('savePinnedChips', {'chips': list});
    } catch (_) {}
  }

  Future<List<String>> getRecentChips() async {
    if (!Platform.isAndroid) return [];
    try {
      final res = await _platform.invokeMethod<List<dynamic>>('getRecentChips');
      return res?.map((e) => e.toString()).toList() ?? [];
    } catch (_) {
      return [];
    }
  }

  Future<void> saveRecentChips(List<String> list) async {
    if (!Platform.isAndroid) return;
    try {
      await _platform.invokeMethod('saveRecentChips', {'chips': list});
    } catch (_) {}
  }

  Future<void> playAlarmSound() async {
    if (!Platform.isAndroid) return;
    try {
      await _platform.invokeMethod('playAlarmSound');
    } catch (_) {}
  }

  Future<void> stopAlarmSound() async {
    if (!Platform.isAndroid) return;
    try {
      await _platform.invokeMethod('stopAlarmSound');
    } catch (_) {}
  }

  Future<bool> canPostNotifications() async {
    if (!Platform.isAndroid) return true;
    try {
      final res = await _platform.invokeMethod<bool>('canPostNotifications');
      return res ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> requestNotificationPermission() async {
    if (!Platform.isAndroid) return;
    try {
      await _platform.invokeMethod('requestNotificationPermission');
    } catch (_) {}
  }

  Future<void> showAlarmNotification({
    required String title,
    required String timeLabel,
    required int leadMinutes,
    int? startMinute,
    int? endMinute,
    String? soundUri,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _platform.invokeMethod('showAlarmNotification', {
        'title': title,
        'timeLabel': timeLabel,
        'leadMinutes': leadMinutes,
        'startMinute': startMinute ?? -1,
        'endMinute': endMinute ?? -1,
        if (soundUri != null && soundUri.isNotEmpty) 'soundUri': soundUri,
      });
    } catch (_) {}
  }

  Future<List<Map<String, String>>> getSystemRingtones() async {
    if (!Platform.isAndroid) return const [];
    try {
      final raw = await _platform.invokeListMethod<dynamic>('getSystemRingtones');
      if (raw == null) return const [];
      return raw
          .whereType<Map>()
          .map(
            (m) => {
              'uri': m['uri']?.toString() ?? '',
              'title': m['title']?.toString() ?? 'Ringtone',
              'category': m['category']?.toString() ?? 'alarm',
            },
          )
          .where((m) => m['uri']!.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> previewRingtone({String? soundUri}) async {
    if (!Platform.isAndroid) return;
    try {
      await _platform.invokeMethod('previewRingtone', {
        if (soundUri != null && soundUri.isNotEmpty) 'soundUri': soundUri,
      });
    } catch (_) {}
  }

  Future<void> stopRingtonePreview() async {
    if (!Platform.isAndroid) return;
    try {
      await _platform.invokeMethod('stopRingtonePreview');
    } catch (_) {}
  }

  Future<({String path, int width, int height})?> pickGalleryImageForCrop() async {
    if (!Platform.isAndroid) return null;
    try {
      final res = await _platform.invokeMapMethod<String, dynamic>(
        'pickGalleryImageForCrop',
      );
      if (res == null) return null;
      final path = res['path']?.toString() ?? '';
      final width = (res['width'] as num?)?.toInt() ?? 0;
      final height = (res['height'] as num?)?.toInt() ?? 0;
      if (path.isEmpty || width <= 0 || height <= 0) return null;
      return (path: path, width: width, height: height);
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> compressArenaAvatar(
    String sourcePath, {
    double? cropLeft,
    double? cropTop,
    double? cropWidth,
    double? cropHeight,
    bool deleteSource = false,
  }) async {
    if (!Platform.isAndroid || sourcePath.isEmpty) return null;
    try {
      return await _platform.invokeMethod<Uint8List>('compressArenaAvatar', {
        'sourcePath': sourcePath,
        'cropLeft': ?cropLeft,
        'cropTop': ?cropTop,
        'cropWidth': ?cropWidth,
        'cropHeight': ?cropHeight,
        'deleteSource': deleteSource,
      });
    } catch (_) {
      return null;
    }
  }

  Future<String?> saveCustomRingtoneFile({
    required String sourcePath,
    required String displayName,
  }) async {
    if (!Platform.isAndroid) return sourcePath;
    try {
      return await _platform.invokeMethod<String>('saveCustomRingtoneFile', {
        'sourcePath': sourcePath,
        'displayName': displayName,
      });
    } catch (_) {
      return null;
    }
  }

  Future<void> stopAlarmNotification() async {
    if (!Platform.isAndroid) return;
    try {
      await _platform.invokeMethod('stopAlarmNotification');
    } catch (_) {}
  }

  Future<void> syncTaskAlarms(List<Map<String, dynamic>> alarms) async {
    if (!Platform.isAndroid) return;
    try {
      await _platform.invokeMethod('syncTaskAlarms', {
        'alarms': alarms,
      });
    } catch (e) {
      debugPrint('Error syncing task alarms: $e');
    }
  }

  Future<void> cancelTaskAlarm(int alarmId) async {
    if (!Platform.isAndroid) return;
    try {
      await _platform.invokeMethod('cancelTaskAlarm', {
        'alarmId': alarmId,
      });
    } catch (_) {}
  }

  Future<List<String>> getHandledAlarmKeys() async {
    if (!Platform.isAndroid) return const [];
    try {
      final res =
          await _platform.invokeMethod<List<dynamic>>('getHandledAlarmKeys');
      return res?.map((e) => e.toString()).toList() ?? const [];
    } catch (_) {
      return const [];
    }
  }

  /// Parses a native alarm completion key (`yyyy-MM-dd_title_startMin_endMin`)
  /// safely even if the task title contains underscores.
  static ({String dateKey, String title, int startMinute, int endMinute})?
      parseCompletedTaskKey(String key) {
    final firstSep = key.indexOf('_');
    final lastSep = key.lastIndexOf('_');
    final secondLastSep =
        lastSep > 0 ? key.lastIndexOf('_', lastSep - 1) : -1;
    if (firstSep <= 0 || secondLastSep <= firstSep) return null;

    final dateKey = key.substring(0, firstSep);
    final title = key.substring(firstSep + 1, secondLastSep);
    final startMin =
        int.tryParse(key.substring(secondLastSep + 1, lastSep)) ?? -1;
    final endMin = int.tryParse(key.substring(lastSep + 1)) ?? -1;
    return (
      dateKey: dateKey,
      title: title,
      startMinute: startMin,
      endMinute: endMin,
    );
  }

  Future<List<String>> getCompletedTaskKeys() async {
    if (!Platform.isAndroid) return const [];
    try {
      final res =
          await _platform.invokeMethod<List<dynamic>>('getCompletedTaskKeys');
      return res?.map((e) => e.toString()).toList() ?? const [];
    } catch (_) {
      return const [];
    }
  }

  Future<void> clearCompletedTaskKeys() async {
    if (!Platform.isAndroid) return;
    try {
      await _platform.invokeMethod('clearCompletedTaskKeys');
    } catch (_) {}
  }

  Future<String?> saveBackupFile({
    required String fileName,
    required String content,
  }) async {
    if (!Platform.isAndroid) return null;
    try {
      final res = await _platform.invokeMethod<String>('saveBackupFile', {
        'fileName': fileName,
        'content': content,
      });
      return res;
    } catch (e) {
      debugPrint('Error saving backup file to DayAura folder: $e');
      return null;
    }
  }
}
