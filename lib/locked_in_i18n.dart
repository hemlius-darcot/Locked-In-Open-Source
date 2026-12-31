import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

enum LockedInLang { en, bn }

/// Lightweight bilingual (English / বাংলা) localization & persistence helper
/// for the Locked In app.
class LockedInI18n {
  LockedInI18n._();
  static final LockedInI18n instance = LockedInI18n._();

  static final ValueNotifier<LockedInLang> langNotifier =
      ValueNotifier<LockedInLang>(LockedInLang.en);

  static bool get isBn => langNotifier.value == LockedInLang.bn;

  static String tr(String en, String bn) => isBn ? bn : en;

  Future<File> _langFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/locked_in_lang.json');
  }

  Future<void> load() async {
    try {
      final file = await _langFile();
      if (!file.existsSync()) return;
      final data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final code = data['lang']?.toString() ?? 'en';
      langNotifier.value = code == 'bn' ? LockedInLang.bn : LockedInLang.en;
    } catch (_) {}
  }

  Future<void> setLang(LockedInLang lang) async {
    langNotifier.value = lang;
    try {
      final file = await _langFile();
      file.writeAsStringSync(
        jsonEncode({'lang': lang == LockedInLang.bn ? 'bn' : 'en'}),
      );
    } catch (_) {}
  }
}

/// Compact header pill button to switch Locked In UI between English and বাংলা.
class LockedInLanguageButton extends StatelessWidget {
  const LockedInLanguageButton({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ValueListenableBuilder<LockedInLang>(
      valueListenable: LockedInI18n.langNotifier,
      builder: (context, lang, _) {
        final isBn = lang == LockedInLang.bn;
        return PopupMenuButton<LockedInLang>(
          key: const ValueKey('locked_in_lang_btn'),
          tooltip: isBn ? 'ভাষা পরিবর্তন করুন' : 'Change Language',
          onSelected: (selected) => LockedInI18n.instance.setLang(selected),
          itemBuilder: (ctx) => [
            PopupMenuItem(
              value: LockedInLang.en,
              child: Row(
                children: [
                  Icon(
                    !isBn ? Icons.radio_button_checked : Icons.radio_button_off,
                    size: 18,
                    color: !isBn ? const Color(0xFF20B77A) : null,
                  ),
                  const SizedBox(width: 8),
                  const Text('English'),
                ],
              ),
            ),
            PopupMenuItem(
              value: LockedInLang.bn,
              child: Row(
                children: [
                  Icon(
                    isBn ? Icons.radio_button_checked : Icons.radio_button_off,
                    size: 18,
                    color: isBn ? const Color(0xFF20B77A) : null,
                  ),
                  const SizedBox(width: 8),
                  const Text('বাংলা'),
                ],
              ),
            ),
          ],
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: const Color(0xFF20B77A).withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.translate_rounded,
                  size: 14,
                  color: Color(0xFF20B77A),
                ),
                const SizedBox(width: 4),
                Text(
                  isBn ? 'বাংলা' : 'EN',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF20B77A),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
