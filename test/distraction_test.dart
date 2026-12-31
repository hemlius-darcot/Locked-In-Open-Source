import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:routine_app/distraction_service.dart';
import 'package:routine_app/locked_in_i18n.dart';
import 'package:routine_app/locked_in_record_screen.dart';
import 'package:routine_app/locked_in_screen.dart';
import 'package:routine_app/permission_awareness_screen.dart';

void main() {
  group('Locked In Service & Smart Guard Tests', () {
    test('DistractionService passcode generator and verification (10 slots per day)', () {
      final nov3Date = DateTime(2026, 11, 3);
      final codes = DistractionService.getTodayPasscodes(date: nov3Date);
      expect(codes.length, 10);

      final uniqueSet = codes.toSet();
      expect(uniqueSet.length, 10);

      for (final code in codes) {
        expect(code.startsWith('DA-'), isTrue);
        expect(code.length, 9);
        expect(DistractionService.verifyUnlockPasscode(code, date: nov3Date), isTrue);
        expect(
          DistractionService.verifyUnlockPasscode(code.replaceAll('DA-', ''), date: nov3Date),
          isTrue,
        );
      }

      expect(DistractionService.getDailyPasscode(month: 11, day: 3, slot: 1), 'DA-503643');
      expect(DistractionService.verifyUnlockPasscode('DA-000000', date: nov3Date), isFalse);
    });

    test('Multi-slot passcodes for same day are distinct and verify properly', () {
      final today = DateTime(2026, 11, 10);
      final slot1Code = DistractionService.getDailyPasscode(month: today.month, day: today.day, slot: 1);
      final slot2Code = DistractionService.getDailyPasscode(month: today.month, day: today.day, slot: 2);
      final slot3Code = DistractionService.getDailyPasscode(month: today.month, day: today.day, slot: 3);

      expect(slot1Code, isNot(equals(slot2Code)));
      expect(slot2Code, isNot(equals(slot3Code)));
      expect(DistractionService.verifyUnlockPasscode(slot1Code, date: today), isTrue);
      expect(DistractionService.verifyUnlockPasscode(slot2Code, date: today), isTrue);
      expect(DistractionService.verifyUnlockPasscode(slot3Code, date: today), isTrue);
    });

    test('2-hour grace period transitions to encrypted phase and uses 5-min rotating PIN', () {
      final start = DateTime(2026, 12, 6, 10, 0, 0);
      final startMs = start.millisecondsSinceEpoch;

      final after1h = start.add(const Duration(hours: 1));
      expect(DistractionService.isEncryptedPhaseForStart(startMs, now: after1h), isFalse);
      expect(
        DistractionService.graceRemainingForStart(startMs, now: after1h),
        equals(const Duration(hours: 1)),
      );

      final pinAt1h = DistractionService.getCurrent5MinUnlockPin(time: after1h);
      expect(pinAt1h.length, equals(6));
      expect(
        DistractionService.verifyUnlockPasscode(pinAt1h, date: after1h, use5MinTotp: true),
        isTrue,
      );
      final pinAfter6Min = DistractionService.getCurrent5MinUnlockPin(
        time: after1h.add(const Duration(minutes: 6)),
      );
      expect(pinAfter6Min, isNot(equals(pinAt1h)));
      expect(
        DistractionService.verifyUnlockPasscode(
          pinAt1h,
          date: after1h.add(const Duration(minutes: 11)),
          use5MinTotp: true,
        ),
        isFalse,
      );

      final at2h = start.add(const Duration(hours: 2));
      expect(DistractionService.isEncryptedPhaseForStart(startMs, now: at2h), isTrue);
      expect(
        DistractionService.graceRemainingForStart(startMs, now: at2h),
        equals(Duration.zero),
      );
    });

    test('AppVerificationNotice and approval passkey helpers round-trip cleanly', () {
      final key = DistractionService.generateApprovalPasskey();
      expect(key.startsWith('DA-'), isTrue);
      expect(key.length, equals(9));
      expect(DistractionService.normalizeApprovalKey(key.substring(3).toLowerCase()), equals(key));

      final notice = AppVerificationNotice(
        packageName: 'com.chorcha.ai',
        appName: 'Chorcha',
        approved: false,
        category: 'Unverified',
        title: 'Frozen',
        reason: 'Pending',
        timestamp: DateTime(2026, 12, 6, 12, 0),
        status: 'pending_approval',
        approvalKey: key,
        syncedToServer: false,
      );
      final restored = AppVerificationNotice.fromJson(notice.toJson());
      expect(restored.effectiveStatus, equals('pending_approval'));
      expect(restored.approvalKey, equals(key));
      expect(restored.syncedToServer, isFalse);
    });

    test('resetSmartGuardSession wipes local notices and rotates session device ID', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final tempDir = await Directory.systemTemp.createTemp('dayaura_guard_reset_');
      try {
        final noticesFile = File('${tempDir.path}/smart_guard_notices.json');
        await noticesFile.writeAsString('[{"packageName":"com.instagram.lite","approved":true}]');

        final firstId = await DistractionService.instance.getOrCreateGuardDeviceId(
          overrideDocsDir: tempDir,
        );
        expect(firstId, startsWith('guard_'));
        expect(await noticesFile.exists(), isTrue);

        await DistractionService.instance.resetSmartGuardSession(
          overrideDocsDir: tempDir,
        );

        expect(await noticesFile.exists(), isFalse);
        final secondId = await DistractionService.instance.getOrCreateGuardDeviceId(
          overrideDocsDir: tempDir,
        );
        expect(secondId, startsWith('guard_'));
        expect(secondId, isNot(equals(firstId)));
      } finally {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    });

    test('extractApprovalKeyFromText extracts valid passkeys inside chat messages', () {
      expect(
        DistractionService.extractApprovalKeyFromText('Please check DA-7K9P2M for me'),
        equals('DA-7K9P2M'),
      );
      expect(
        DistractionService.extractApprovalKeyFromText('da8x3n5q'),
        equals('DA-8X3N5Q'),
      );
      expect(
        DistractionService.extractApprovalKeyFromText('This is my study app'),
        isNull,
      );
    });

    test('syncAppApprovalStatuses respects approved_by = ai vs admin', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final tempDir = await Directory.systemTemp.createTemp('dayaura_ai_sync_');
      try {
        final devId = await DistractionService.instance.getOrCreateGuardDeviceId(
          overrideDocsDir: tempDir,
        );
        final mockHttp = MockClient((req) async {
          expect(req.url.toString(), contains('approved_by'));
          expect(req.url.toString(), contains(devId));
          return http.Response(
            jsonEncode([
              {
                'request_key': 'DA-AI1234',
                'package_name': 'com.chorcha.ai',
                'app_name': 'Chorcha',
                'status': 'approved',
                'approved_by': 'ai',
              },
              {
                'request_key': 'DA-AD5678',
                'package_name': 'com.notion.id',
                'app_name': 'Notion',
                'status': 'approved',
                'approved_by': '6548652614',
              },
            ]),
            200,
          );
        });

        final approved = await DistractionService.instance.syncAppApprovalStatuses(
          httpClient: mockHttp,
          overrideDocsDir: tempDir,
        );
        expect(approved.length, equals(2));
        expect(approved[0].approvedBy, equals('ai'));
        expect(approved[0].title, equals('Approved by AI'));
        expect(approved[1].approvedBy, equals('admin'));
        expect(approved[1].title, equals('Approved by Admin'));
      } finally {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    });

    test('askAiForAppReview inspect + internet appeal unlock and deny flows', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final tempDir = await Directory.systemTemp.createTemp('dayaura_ask_ai_');
      try {
        await DistractionService.instance.saveVerificationNotice(
          AppVerificationNotice(
            packageName: 'com.good.studyapp',
            appName: 'Good Study',
            approved: false,
            category: 'Unverified',
            title: 'Frozen',
            reason: 'Could not verify originally.',
            timestamp: DateTime(2026, 12, 30, 10, 0),
            status: 'pending_approval',
            approvalKey: 'DA-GOOD12',
            syncedToServer: true,
          ),
          overrideDocsDir: tempDir,
        );

        final inspectClient = MockClient((req) async {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          expect(body['action'], equals('ask_app_review'));
          expect(body['phase'], equals('inspect'));
          expect(body['requestKey'], equals('DA-GOOD12'));
          return http.Response(
            jsonEncode({
              'ok': true,
              'unlocked': false,
              'decision': 'inspected',
              'requestKey': 'DA-GOOD12',
              'appName': 'Good Study',
              'packageName': 'com.good.studyapp',
              'remainingAppeals': 2,
              'message': 'What it is & why blocked.',
            }),
            200,
          );
        });

        final inspected = await DistractionService.instance.askAiForAppReview(
          requestKey: 'DA-GOOD12',
          phase: 'inspect',
          httpClient: inspectClient,
          overrideDocsDir: tempDir,
        );
        expect(inspected.unlocked, isFalse);
        expect(inspected.decision, equals('inspected'));

        final unlockClient = MockClient((req) async {
          if (req.method == 'GET') {
            return http.Response(jsonEncode([]), 200);
          }
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          expect(body['phase'], equals('appeal'));
          expect(body['userExplanation'], contains('educational quiz'));
          return http.Response(
            jsonEncode({
              'ok': true,
              'unlocked': true,
              'decision': 'approved',
              'approvedBy': 'ai',
              'requestKey': 'DA-GOOD12',
              'appName': 'Good Study',
              'packageName': 'com.good.studyapp',
              'category': 'Education',
              'reason': 'Verified on Google Play Education.',
              'verifiedViaWeb': true,
              'message': 'Verified & unlocked!',
            }),
            200,
          );
        });

        final appealed = await DistractionService.instance.askAiForAppReview(
          requestKey: 'DA-GOOD12',
          phase: 'appeal',
          userExplanation: 'This is a Bengali educational quiz app.',
          httpClient: unlockClient,
          overrideDocsDir: tempDir,
        );
        expect(appealed.unlocked, isTrue);
        expect(appealed.approvedBy, equals('ai'));

        final notices = await DistractionService.instance.loadVerificationNotices(
          overrideDocsDir: tempDir,
        );
        final saved = notices.firstWhere((n) => n.packageName == 'com.good.studyapp');
        expect(saved.approved, isTrue);
        expect(saved.approvedBy, equals('ai'));
      } finally {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    });

    testWidgets('Full-page Record opens Ask AI from corner, verifies internet appeal, and unlocks or refers to Human Admin',
        (tester) async {
      final mockDocsDir =
          Directory.systemTemp.createTempSync('dayaura_record_ui_');
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => mockDocsDir.path);
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
        if (mockDocsDir.existsSync()) {
          mockDocsDir.deleteSync(recursive: true);
        }
      });

      await DistractionService.instance.saveVerificationNotice(
        AppVerificationNotice(
          packageName: 'com.chorcha.ai',
          appName: 'Chorcha',
          approved: false,
          category: 'Unverified',
          title: 'Frozen',
          reason: 'Offline install could not verify.',
          timestamp: DateTime(2026, 12, 30, 11, 0),
          status: 'pending_approval',
          approvalKey: 'DA-8K2M4P',
          syncedToServer: true,
        ),
        overrideDocsDir: mockDocsDir,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: LockedInRecordPage(
            initialSyncRemote: false,
            askAiCallerOverride: ({
              required String requestKey,
              required String phase,
              required String userExplanation,
            }) async {
              if (phase == 'inspect') {
                return AskAiAppReviewResult(
                  ok: true,
                  unlocked: false,
                  decision: 'inspected',
                  requestKey: requestKey,
                  appName: requestKey == 'DA-GAME99' ? 'Free Fire' : 'Chorcha',
                  packageName: requestKey == 'DA-GAME99'
                      ? 'com.dts.freefireth'
                      : 'com.chorcha.ai',
                  remainingAppeals: 2,
                  message: requestKey == 'DA-GAME99'
                      ? '🔍 Passkey $requestKey — Free Fire is a battle royale game.'
                      : '🔍 Passkey $requestKey — Chorcha was frozen because metadata was unavailable offline. Explain what it does to verify online.',
                );
              }
              if (requestKey == 'DA-GAME99' ||
                  userExplanation.toLowerCase().contains('game')) {
                return AskAiAppReviewResult(
                  ok: true,
                  unlocked: false,
                  decision: 'denied',
                  requestKey: requestKey,
                  appName: 'Free Fire',
                  packageName: 'com.dts.freefireth',
                  verifiedViaWeb: true,
                  remainingAppeals: 1,
                  message:
                      '❌ Denied After Internet Check: Distracted gaming app. Please contact Human Admin @Arolas_Misham with $requestKey.',
                );
              }
              await DistractionService.instance.saveVerificationNotice(
                AppVerificationNotice(
                  packageName: 'com.chorcha.ai',
                  appName: 'Chorcha',
                  approved: true,
                  category: 'Education',
                  title: 'Approved by AI',
                  reason: 'Verified on the internet as a Bangladeshi MCQ study app.',
                  timestamp: DateTime(2026, 12, 30, 11, 5),
                  status: 'approved',
                  approvalKey: requestKey,
                  approvedBy: 'ai',
                  syncedToServer: true,
                ),
                overrideDocsDir: mockDocsDir,
              );
              return AskAiAppReviewResult(
                ok: true,
                unlocked: true,
                decision: 'approved',
                approvedBy: 'ai',
                requestKey: requestKey,
                appName: 'Chorcha',
                packageName: 'com.chorcha.ai',
                verifiedViaWeb: true,
                message:
                    '✅ Verified & Unlocked! Chorcha is confirmed as Education and unlocked automatically.',
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Full-page Record AppBar renders with corner Ask AI button
      expect(find.text('Play Store App Guard Record'), findsOneWidget);
      final askAiBtn = find.byKey(const ValueKey('record_ask_ai_btn'));
      expect(find.descendant(of: find.byType(AppBar), matching: askAiBtn), findsOneWidget);
      expect(find.text('DA-8K2M4P'), findsOneWidget);

      // Tap corner Ask AI button -> opens full-page Ask AI screen
      await tester.tap(askAiBtn);
      await tester.pumpAndSettle();
      expect(find.text('Ask AI • App Review'), findsOneWidget);

      // 1) Test denied distracted app referral to Human Admin
      await tester.enterText(find.byKey(const ValueKey('ask_ai_input')), 'DA-GAME99');
      await tester.tap(find.byKey(const ValueKey('ask_ai_send_btn')));
      await tester.pumpAndSettle();
      expect(find.textContaining('battle royale game'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('ask_ai_input')),
        'It helps my brain reflexes.',
      );
      await tester.tap(find.byKey(const ValueKey('ask_ai_send_btn')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(LockedInAskAiPage),
          matching: find.textContaining('@Arolas_Misham'),
        ),
        findsOneWidget,
      );

      // 2) Send Chorcha passkey -> AI inspects and explains block reason
      await tester.enterText(find.byKey(const ValueKey('ask_ai_input')), 'DA-8K2M4P');
      await tester.tap(find.byKey(const ValueKey('ask_ai_send_btn')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Chorcha was frozen'), findsOneWidget);

      // Send explanation -> AI checks internet and unlocks
      await tester.enterText(
        find.byKey(const ValueKey('ask_ai_input')),
        'Chorcha is a Bangladeshi HSC and admission MCQ exam study app.',
      );
      await tester.tap(find.byKey(const ValueKey('ask_ai_send_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Verified via Internet Search'), findsNWidgets(2));
      expect(find.textContaining('Verified & Unlocked!'), findsOneWidget);

      // Swipe Left-to-Right returns to Record full page and shows Chorcha under Approved (AI Approved)
      await tester.drag(find.byType(LockedInAskAiPage), const Offset(260, 0));
      await tester.pumpAndSettle();
      expect(find.text('Approved (1)'), findsOneWidget);
      await tester.tap(find.text('Approved (1)'));
      await tester.pumpAndSettle();
      expect(find.text('AI Approved'), findsOneWidget);
    });

    testWidgets('LockedInScreen requires Time Setup confirm before ticking non-browser presets', (WidgetTester tester) async {
      final tempDir = Directory.systemTemp.createTempSync('locked_in_screen_test_');
      const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathChannel, (call) async => tempDir.path);
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(pathChannel, null);
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      await tester.pumpWidget(const MaterialApp(
        home: LockedInScreen(initialTab: 1, minSplashDuration: Duration.zero),
      ));
      await tester.pumpAndSettle();

      // 1. 'Other Browsers' stays instant 0m Full Block (no Time Setup dialog).
      await tester.tap(find.text('Other Browsers'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('quota_confirm_btn')), findsNothing);

      // 2. 'Facebook' opens Time Setup dialog first; Cancel leaves it unselected.
      await tester.tap(find.text('Facebook'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('quota_confirm_btn')), findsOneWidget);
      expect(find.textContaining('Set Block / Quota:'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('quota_cancel_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('quota_confirm_btn')), findsNothing);

      // 3. Selecting 30m + Confirm & Lock applies the quota and marks it blocked.
      await tester.tap(find.text('Facebook'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quota_chip_30')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quota_confirm_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('quota_confirm_btn')), findsNothing);
      expect(find.textContaining('Apps ('), findsOneWidget);
    });

    testWidgets('Language switcher toggles EN/বাংলা and opens phone-only Hardcore Setup', (WidgetTester tester) async {
      final tempDir = Directory.systemTemp.createTempSync('locked_in_i18n_test_');
      const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathChannel, (call) async => tempDir.path);
      LockedInI18n.langNotifier.value = LockedInLang.en;
      addTearDown(() {
        LockedInI18n.langNotifier.value = LockedInLang.en;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(pathChannel, null);
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      await tester.pumpWidget(const MaterialApp(
        home: LockedInScreen(initialTab: 0, minSplashDuration: Duration.zero),
      ));
      await tester.pumpAndSettle();

      // Switch EN -> বাংলা from top header button
      expect(find.byKey(const ValueKey('locked_in_lang_btn')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('locked_in_lang_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('বাংলা'));
      await tester.pumpAndSettle();

      expect(find.text('টাইম লক'), findsWidgets);

      // Scroll down to Standard Lock Permissions & Optional Hardcore Mode card
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('setup_hardcore_lock_btn')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('Standard Lock পারমিশন (আবশ্যিক)'), findsOneWidget);
      expect(find.text('ঐচ্ছিক'), findsOneWidget);
      expect(
        find.textContaining('Standard mode-এ apps & site ব্লক বাইপাস করা যায়'),
        findsOneWidget,
      );

      // Open built-in Wireless ADB Hardcore Setup page (phone-only 3-button flow)
      await tester.tap(find.byKey(const ValueKey('setup_hardcore_lock_btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('adb_accounts_btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('adb_pair_btn')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('adb_start_activate_btn')),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.byKey(const ValueKey('adb_start_activate_btn')), findsOneWidget);
      expect(find.textContaining('WhatsApp, Telegram'), findsOneWidget);
      expect(find.byKey(const ValueKey('adb_pairing_code_input')), findsNothing);
      expect(find.byKey(const ValueKey('adb_pairing_port_input')), findsNothing);
      expect(find.textContaining('USB'), findsNothing);
    });

    testWidgets('LockedInScreen shows splash wallpaper for at least 1.5s during startup', (WidgetTester tester) async {
      final tempDir = Directory.systemTemp.createTempSync('locked_in_splash_test_');
      const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathChannel, (call) async => tempDir.path);
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(pathChannel, null);
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      await tester.pumpWidget(const MaterialApp(home: LockedInScreen(initialTab: 0)));
      await tester.pump();
      expect(find.byKey(const ValueKey('locked_in_loading_splash')), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 1000));
      expect(find.byKey(const ValueKey('locked_in_loading_splash')), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('locked_in_loading_splash')), findsNothing);
      expect(find.text('Locked In'), findsOneWidget);
    });

    testWidgets('Permission Awareness page explains all 5 permissions and shows Open-Source link', (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: PermissionAwarenessPage()),
      );
      await tester.pumpAndSettle();

      expect(find.text(kLockedInOpenSourceUrl), findsOneWidget);
      expect(find.byKey(const ValueKey('copy_ai_audit_prompt_btn')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining('1. Screen Overlay'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('1. Screen Overlay'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining('2. Accessibility Service'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('2. Accessibility Service'), findsOneWidget);
    });
  });
}
