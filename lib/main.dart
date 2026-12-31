import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'community/account_vault_service.dart';
import 'locked_in_account_service.dart';
import 'locked_in_i18n.dart';
import 'locked_in_screen.dart';
import 'paper/paper_launcher.dart';

export 'locked_in_account_service.dart';
export 'locked_in_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LockedInI18n.instance.load();
  runApp(const LockedInApp());
}

class LockedInApp extends StatefulWidget {
  const LockedInApp({super.key});

  @override
  State<LockedInApp> createState() => _LockedInAppState();
}

class _LockedInAppState extends State<LockedInApp> {
  ThemeMode _themeMode = LockedInAccountService.instance.themeModeNotifier.value;

  @override
  void initState() {
    super.initState();
    LockedInAccountService.instance.themeModeNotifier
        .addListener(_onSharedThemeChanged);
    _loadTheme();
  }

  @override
  void dispose() {
    LockedInAccountService.instance.themeModeNotifier
        .removeListener(_onSharedThemeChanged);
    super.dispose();
  }

  void _onSharedThemeChanged() {
    final latest = LockedInAccountService.instance.themeModeNotifier.value;
    if (mounted && _themeMode != latest) {
      setState(() => _themeMode = latest);
    }
  }

  Future<void> _loadTheme() async {
    final loaded = await LockedInAccountService.instance.loadThemeMode();
    if (mounted && _themeMode != loaded) {
      setState(() => _themeMode = loaded);
    }
  }

  void _toggleTheme() {
    final next = switch (_themeMode) {
      ThemeMode.system => ThemeMode.light,
      ThemeMode.light => ThemeMode.dark,
      ThemeMode.dark => ThemeMode.system,
    };
    setState(() => _themeMode = next);
    LockedInAccountService.instance.saveThemeMode(next);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Locked In',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF20B77A),
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFF5F8F6),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF20B77A),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF0A0F0D),
      ),
      home: LockedInAuthGate(onToggleTheme: _toggleTheme),
    );
  }
}

/// Gates Locked In behind a DayAura portable backup login on first launch.
/// Once imported, the linked student account persists across restarts.
class LockedInAuthGate extends StatefulWidget {
  final VoidCallback onToggleTheme;

  const LockedInAuthGate({super.key, required this.onToggleTheme});

  @override
  State<LockedInAuthGate> createState() => _LockedInAuthGateState();
}

class _LockedInAuthGateState extends State<LockedInAuthGate> {
  LockedInAccount? _account;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadSession();
  }

  Future<void> _loadSession() async {
    final acc = await LockedInAccountService.instance.loadAccount();
    if (mounted) {
      setState(() {
        _account = acc;
        _loading = false;
      });
    }
  }

  void _onLoggedIn(LockedInAccount account) {
    setState(() => _account = account);
  }

  Future<void> _switchAccount() async {
    await LockedInAccountService.instance.clearAccount();
    if (mounted) {
      setState(() => _account = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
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
      );
    }

    if (_account == null) {
      return LockedInBackupLoginScreen(
        onLoggedIn: _onLoggedIn,
        onToggleTheme: widget.onToggleTheme,
      );
    }

    return LockedInScreen(
      account: _account,
      onSwitchAccount: _switchAccount,
      onToggleTheme: widget.onToggleTheme,
    );
  }
}

/// Dedicated login screen requiring the user's DayAura encrypted backup file
/// and 6-digit PIN so Locked In links cleanly with DayAura Arena.
class LockedInBackupLoginScreen extends StatefulWidget {
  final ValueChanged<LockedInAccount> onLoggedIn;
  final VoidCallback onToggleTheme;

  const LockedInBackupLoginScreen({
    super.key,
    required this.onLoggedIn,
    required this.onToggleTheme,
  });

  @override
  State<LockedInBackupLoginScreen> createState() =>
      _LockedInBackupLoginScreenState();
}

class _LockedInBackupLoginScreenState extends State<LockedInBackupLoginScreen> {
  bool _importing = false;
  String? _errorText;

  Future<void> _importBackupAndLogin() async {
    setState(() {
      _importing = true;
      _errorText = null;
    });

    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        initialDirectory: '/storage/emulated/0/Download/DayAura',
      );
      if (!mounted) return;
      if (files.isEmpty) {
        setState(() => _importing = false);
        return;
      }

      final pickedPath = files.first.path;
      if (pickedPath == null || pickedPath.isEmpty) {
        throw const FormatException('Could not access selected file path.');
      }
      final rawContent = await File(pickedPath).readAsString();
      if (!mounted) return;

      final decoded = jsonDecode(rawContent);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Selected file is not a valid DayAura backup JSON.');
      }

      Map<String, dynamic> vaultMap = decoded;
      if (AccountVaultService.instance.isEncryptedVaultMap(decoded)) {
        String? pinError;
        Map<String, dynamic>? decrypted;
        while (true) {
          if (!mounted) return;
          final pin = await AccountVaultService.instance.promptEnterPinDialog(
            context,
            errorBanner: pinError,
          );
          if (pin == null) {
            setState(() => _importing = false);
            return;
          }
          try {
            decrypted = AccountVaultService.instance.decryptEnvelope(
              decoded,
              pin,
            );
            break;
          } on AccountVaultInvalidPinException catch (e) {
            pinError = e.message;
          }
        }
        vaultMap = decrypted;
      }

      final account =
          LockedInAccountService.instance.parseAccountFromBackupMap(vaultMap);
      await LockedInAccountService.instance.saveAccount(account);
      await LockedInAccountService.instance.syncLockedInStatus(false);

      if (!mounted) return;
      setState(() => _importing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF20B77A),
          content: Text(
            '✅ Linked DayAura account: ${account.nickname} (${account.displayId})',
          ),
        ),
      );
      widget.onLoggedIn(account);
    } on AccountVaultCorruptedException catch (e) {
      if (mounted) {
        setState(() {
          _importing = false;
          _errorText = e.message;
        });
      }
    } on FormatException catch (e) {
      if (mounted) {
        setState(() {
          _importing = false;
          _errorText = e.message;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _importing = false;
          _errorText = 'Could not read DayAura backup file. Please select a valid .json backup.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: const [
          LockedInThemeMenuButton(),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: Image.asset(
                        'assets/icon/app_icon.png',
                        width: 96,
                        height: 96,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Locked In',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.3,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Hardcore Focus & App Guard Companion for DayAura',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 28),
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF141C18)
                          : Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: const Color(0xFF20B77A).withValues(alpha: 0.35),
                      ),
                      boxShadow: isDark
                          ? null
                          : [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.05),
                                blurRadius: 12,
                                offset: const Offset(0, 4),
                              ),
                            ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.link_rounded,
                              color: Color(0xFF20B77A),
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Connect Your DayAura Account',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: isDark
                                      ? Colors.white
                                      : const Color(0xFF0F172A),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        _LoginStepRow(
                          step: '1',
                          text:
                              'Open DayAura → Settings (☰) → Backup & Restore → Export Full Account Backup.',
                          isDark: isDark,
                        ),
                        const SizedBox(height: 8),
                        _LoginStepRow(
                          step: '2',
                          text:
                              'Select your DayAura backup file (.json) below and enter your 6-digit PIN.',
                          isDark: isDark,
                        ),
                        const SizedBox(height: 8),
                        _LoginStepRow(
                          step: '3',
                          text:
                              'Your Arena Friends will automatically see your Locked In badge during focus sessions.',
                          isDark: isDark,
                        ),
                      ],
                    ),
                  ),
                  if (_errorText != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.redAccent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.redAccent.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            color: Colors.redAccent,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _errorText!,
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark
                                    ? Colors.redAccent.shade100
                                    : const Color(0xFFB91C1C),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  SizedBox(
                    height: 52,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF20B77A),
                        foregroundColor: Colors.black,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: _importing ? null : _importBackupAndLogin,
                      icon: _importing
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.black,
                              ),
                            )
                          : const Icon(Icons.upload_file_rounded),
                      label: Text(
                        _importing
                            ? 'Verifying Backup...'
                            : 'Login with DayAura Backup File',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFF20B77A),
                      ),
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const LockedInPaperPage(),
                          ),
                        );
                      },
                      icon: const Icon(Icons.menu_book_rounded, size: 18),
                      label: const Text(
                        'Read Locked In Paper & Setup Guide',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LoginStepRow extends StatelessWidget {
  final String step;
  final String text;
  final bool isDark;

  const _LoginStepRow({
    required this.step,
    required this.text,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xFF20B77A).withValues(alpha: 0.18),
            shape: BoxShape.circle,
          ),
          child: Text(
            step,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.bold,
              color: Color(0xFF20B77A),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.4,
              color: isDark ? Colors.white70 : const Color(0xFF334155),
            ),
          ),
        ),
      ],
    );
  }
}
