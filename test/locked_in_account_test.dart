import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:routine_app/community/account_vault_service.dart';
import 'package:routine_app/community/community_profile_service.dart';
import 'package:routine_app/main.dart';
import 'package:routine_app/paper/paper_launcher.dart';
import 'package:routine_app/paper/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LockedInAccountService & Standalone App Tests', () {
    test('Parses DayAura encrypted backup and persists linked account session', () async {
      final tempDir = await Directory.systemTemp.createTemp('locked_in_acct_');
      try {
        final vault = AccountVaultService.instance;
        const pin = '654321';
        final profile = CommunityProfile(
          peerId: 'abc123def456',
          nickname: 'HSC_Student_1',
          avatar: '🦊',
          categoryId: 'Medical-Admission',
          onboardingDone: true,
          friends: const ['peer_friend_1'],
          sentFriendRequests: const [],
          createdAt: DateTime.utc(2026, 12, 10),
          ownerToken: 'deadbeefcafebabe0123456789abcdef',
        );
        final rawBackup = vault.encryptBundleToJson({
          'app': 'DayAura',
          'exportVersion': 3,
          'communityProfile': profile.toJson(),
          'records': const [],
        }, pin);

        final envelope = jsonDecode(rawBackup) as Map<String, dynamic>;
        expect(vault.isEncryptedVaultMap(envelope), isTrue);

        final decrypted = vault.decryptEnvelope(envelope, pin);
        final service = LockedInAccountService.instance;
        final account = service.parseAccountFromBackupMap(decrypted);

        expect(account.peerId, equals('abc123def456'));
        expect(account.displayId, equals('DA-ABC123DEF456'));
        expect(account.nickname, equals('HSC_Student_1'));
        expect(account.ownerToken, equals('deadbeefcafebabe0123456789abcdef'));

        await service.saveAccount(account, overrideDocsDir: tempDir);
        final restored = await service.loadAccount(overrideDocsDir: tempDir);
        expect(restored, isNotNull);
        expect(restored!.peerId, equals('abc123def456'));
        expect(restored.ownerToken, equals('deadbeefcafebabe0123456789abcdef'));

        await service.clearAccount(overrideDocsDir: tempDir);
        final cleared = await service.loadAccount(overrideDocsDir: tempDir);
        expect(cleared, isNull);
      } finally {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    });

    test('Rejects DayAura backups missing communityProfile or ownerToken', () {
      final service = LockedInAccountService.instance;

      expect(
        () => service.parseAccountFromBackupMap({'records': const []}),
        throwsFormatException,
      );

      expect(
        () => service.parseAccountFromBackupMap({
          'communityProfile': {
            'peerId': 'abc123',
            'nickname': 'NoTokenUser',
            'ownerToken': 'short',
          },
        }),
        throwsFormatException,
      );
    });

    testWidgets('LockedInBackupLoginScreen renders backup login prompt and steps', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: LockedInBackupLoginScreen(
            onLoggedIn: (_) {},
            onToggleTheme: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Locked In'), findsOneWidget);
      expect(find.text('Connect Your DayAura Account'), findsOneWidget);
      expect(find.text('Login with DayAura Backup File'), findsOneWidget);
      expect(find.text('Read Locked In Paper & Setup Guide'), findsOneWidget);
    });

    test('Theme defaults cleanly to ThemeMode.system and persists custom choices', () async {
      final tempDir = await Directory.systemTemp.createTemp('locked_in_theme_');
      try {
        final service = LockedInAccountService.instance;
        final initial = await service.loadThemeMode(overrideDocsDir: tempDir);
        expect(initial, equals(ThemeMode.system));

        await service.saveThemeMode(ThemeMode.light, overrideDocsDir: tempDir);
        expect(service.themeModeNotifier.value, equals(ThemeMode.light));
        expect(await service.loadThemeMode(overrideDocsDir: tempDir), equals(ThemeMode.light));

        await service.saveThemeMode(ThemeMode.dark, overrideDocsDir: tempDir);
        expect(await service.loadThemeMode(overrideDocsDir: tempDir), equals(ThemeMode.dark));

        await service.saveThemeMode(ThemeMode.system, overrideDocsDir: tempDir);
        expect(await service.loadThemeMode(overrideDocsDir: tempDir), equals(ThemeMode.system));

        expect(LockedInAccountService.resolveIsDark(ThemeMode.system, Brightness.dark), isTrue);
        expect(LockedInAccountService.resolveIsDark(ThemeMode.system, Brightness.light), isFalse);
        expect(LockedInAccountService.resolveIsDark(ThemeMode.light, Brightness.dark), isFalse);
        expect(LockedInAccountService.resolveIsDark(ThemeMode.dark, Brightness.light), isTrue);
      } finally {
        await LockedInAccountService.instance.saveThemeMode(ThemeMode.system);
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    });

    testWidgets('LockedInPaperPage shares exact live System/Light/Dark theme with Locked In app', (tester) async {
      SharedPreferences.setMockInitialValues({});
      addTearDown(() async {
        tester.binding.platformDispatcher.clearPlatformBrightnessTestValue();
        await LockedInAccountService.instance.saveThemeMode(ThemeMode.system);
      });

      final service = LockedInAccountService.instance;
      service.themeModeNotifier.value = ThemeMode.system;

      tester.binding.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      await tester.pumpWidget(
        MaterialApp(
          themeMode: ThemeMode.system,
          theme: ThemeData.light(),
          darkTheme: ThemeData.dark(),
          home: const LockedInPaperPage(),
        ),
      );
      for (int i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
        if (find.text('What is Locked In?').evaluate().isNotEmpty) {
          break;
        }
      }

      expect(find.text('Locked In Paper'), findsWidgets);
      expect(find.text('What is Locked In?'), findsOneWidget);

      Scaffold scaffold = tester.widget<Scaffold>(find.byType(Scaffold).last);
      expect(scaffold.backgroundColor, isNot(equals(const Color(0xFF111713))));

      // Switching system brightness to dark updates Locked In Paper immediately
      tester.binding.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      scaffold = tester.widget<Scaffold>(find.byType(Scaffold).last);
      expect(scaffold.backgroundColor, equals(const Color(0xFF111713)));

      // Custom user override to Light updates Locked In Paper even when platform is Dark
      service.themeModeNotifier.value = ThemeMode.light;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      scaffold = tester.widget<Scaffold>(find.byType(Scaffold).last);
      expect(scaffold.backgroundColor, equals(const Color(0xFFFFFFFF)));

      // Switching back to Dark updates ThemeData in LockedIn Paper identically
      service.themeModeNotifier.value = ThemeMode.dark;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final paperScaffoldCtx = tester.element(find.byType(Scaffold).last);
      expect(Theme.of(paperScaffoldCtx).brightness, equals(Brightness.dark));
      expect(Theme.of(paperScaffoldCtx).scaffoldBackgroundColor, equals(AppTheme.darkBackground));
    });

    testWidgets('LockedInScreen renders Time Lock and Apps & Sites tabs with linked account', (tester) async {
      const channel = MethodChannel('com.dayaura.lock/distraction_tracker');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'getLockedInState':
            return {
              'isLockedInActive': false,
              'lockedUntilMs': 0,
              'lockedInStartMs': 0,
              'lockedInMode': 'normal',
            };
          case 'getLockedInConfig':
            return {
              'blockedPackages': <String>[],
              'blockedDomains': <String>[],
            };
          case 'getInstalledApps':
            return <Map<String, dynamic>>[];
          case 'getDistractingApps':
            return <Map<String, dynamic>>[];
          case 'getAppDailyLimits':
            return <String, int>{};
          case 'getAppDailyUsage':
            return <String, int>{};
          case 'canAccessUsageStats':
          case 'isAccessibilityServiceEnabled':
          case 'isDeviceAdminActive':
          case 'canDrawOverlays':
          case 'isBatteryOptimizationIgnored':
          case 'isDeviceOwner':
          case 'isVpnRunning':
          case 'canPostNotifications':
            return false;
          case 'checkShizukuStatus':
            return {'installed': false, 'running': false, 'granted': false};
          case 'getPendingInstalledApps':
            return <Map<String, dynamic>>[];
          default:
            return null;
        }
      });

      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final account = LockedInAccount(
        peerId: 'abc123def456',
        nickname: 'HSC_Student_1',
        categoryId: 'Medical-Admission',
        avatar: '🦉',
        ownerToken: 'deadbeefcafebabe0123456789abcdef',
        linkedAt: DateTime.utc(2026, 12, 10),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: LockedInScreen(
            account: account,
            onSwitchAccount: () {},
            onToggleTheme: () {},
            minSplashDuration: Duration.zero,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Locked In'), findsOneWidget);
      expect(find.textContaining('HSC_Student_1'), findsOneWidget);
      expect(find.text('Time Lock'), findsOneWidget);
      expect(find.text('Apps & Sites'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Cyber Awareness & Permission Security Guide ➔'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Cyber Awareness & Permission Security Guide ➔'), findsOneWidget);
      expect(find.textContaining('Locked In Paper'), findsNothing);
    });
  });
}
