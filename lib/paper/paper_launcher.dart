import 'package:flutter/material.dart';
import '../locked_in_account_service.dart';
import 'screens/reader_screen.dart';
import 'services/paper_service.dart';
import 'theme/app_theme.dart';

typedef DayAuraPaperPage = LockedInPaperPage;

class LockedInPaperPage extends StatefulWidget {
  const LockedInPaperPage({super.key});

  @override
  State<LockedInPaperPage> createState() => _LockedInPaperPageState();
}

class _LockedInPaperPageState extends State<LockedInPaperPage> {
  late final PaperService _paperService;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _paperService = PaperService();
    _paperService.addListener(_onServiceChanged);
    _init();
  }

  void _onServiceChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _init() async {
    await _paperService.initialize();
    if (mounted) {
      setState(() => _initialized = true);
    }
  }

  @override
  void dispose() {
    _paperService.removeListener(_onServiceChanged);
    _paperService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_initialized) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(color: AppTheme.primaryGreen),
        ),
      );
    }

    final sharedNotifier = LockedInAccountService.instance.themeModeNotifier;
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: sharedNotifier,
      builder: (context, themeMode, _) {
        final isDark = LockedInAccountService.resolveIsDark(
          themeMode,
          MediaQuery.platformBrightnessOf(context),
        );
        return Theme(
          data: isDark ? AppTheme.dark() : AppTheme.light(),
          child: ReaderScreen(
            service: _paperService,
            themeModeNotifier: sharedNotifier,
          ),
        );
      },
    );
  }
}
