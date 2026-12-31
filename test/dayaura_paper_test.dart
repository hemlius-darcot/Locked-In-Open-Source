import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:routine_app/paper/models/document_model.dart';

void main() {
  group('DayAura Paper Multi-Lingual & Walkthrough Tests', () {
    const supportedLangs = [
      'en', 'bn', 'hi', 'es', 'ar', 'fr', 'de', 'zh', 'ja', 'ru', 'pt', 'id', 'ur'
    ];

    test('All 13 language documentation files exist and parse successfully', () {
      for (final code in supportedLangs) {
        final file = File('assets/docs/$code.json');
        expect(file.existsSync(), isTrue, reason: 'Missing docs file for $code');

        final jsonString = file.readAsStringSync();
        final jsonMap = json.decode(jsonString) as Map<String, dynamic>;
        final doc = PaperDocument.fromJson(jsonMap);

        expect(doc.docTitle, equals('Locked In Paper'));
        expect(doc.sections.isNotEmpty, isTrue);

        // Section 1: What is Locked In?
        final intro = doc.sections.firstWhere((s) => s.id == 'introduction');
        expect(intro.title, isNotEmpty);
        expect(intro.blocks.isNotEmpty, isTrue);

        // Section 2: Why use & who should use Locked In
        final whyAndWho = doc.sections.firstWhere((s) => s.id == 'why_and_who');
        expect(whyAndWho.title, isNotEmpty);
        expect(whyAndWho.blocks.isNotEmpty, isTrue);

        // Section 3: Play Protect explanation & safety
        final playProtect = doc.sections.firstWhere((s) => s.id == 'play_protect');
        expect(playProtect.title, isNotEmpty);
        expect(playProtect.blocks.isNotEmpty, isTrue);

        // Section 4: Unchanged How to Use / Setup Guide
        final howToUse = doc.sections.firstWhere((s) => s.id == 'how_to_use');
        expect(howToUse.blocks.isNotEmpty, isTrue);

        // Verify removed tutorial videos are absent
        final hasRemovedVideos = howToUse.blocks.any(
          (b) =>
              b.type == BlockType.video &&
              (b.assetPath == 'assets/videos/install_and_normal_use.mp4' ||
                  b.assetPath == 'assets/videos/task_creation_tutorial.mp4'),
        );
        expect(hasRemovedVideos, isFalse);

        // Check walkthrough block with 31 steps
        final walkthrough = howToUse.blocks.firstWhere(
          (b) => b.type == BlockType.walkthrough,
        );
        expect(walkthrough.walkthroughSteps, isNotNull);
        expect(walkthrough.walkthroughSteps!.length, equals(31));

        // Verify Step 28 has 2 photos
        final step28 = walkthrough.walkthroughSteps![27];
        expect(step28.stepNumber, equals(28));
        expect(step28.images.length, equals(2));

        // Verify Step 31 has 2 photos
        final step31 = walkthrough.walkthroughSteps![30];
        expect(step31.stepNumber, equals(31));
        expect(step31.images.length, equals(2));
      }
    });
  });
}
