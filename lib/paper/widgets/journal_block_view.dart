import 'package:flutter/material.dart';
import '../models/document_model.dart';
import '../theme/app_theme.dart';
import 'inline_video_player.dart';
import 'locked_in_walkthrough_screen.dart';
import 'video_guide_screen.dart';
import 'zoomable_image_dialog.dart';

class JournalBlockView extends StatelessWidget {
  final PaperBlock block;

  const JournalBlockView({
    super.key,
    required this.block,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    switch (block.type) {
      case BlockType.heading:
        return Padding(
          padding: const EdgeInsets.only(top: 24.0, bottom: 8.0),
          child: Text(
            block.text,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              height: 1.35,
              color: isDark ? AppTheme.darkTextPrimary : AppTheme.lightTextPrimary,
            ),
            softWrap: true,
          ),
        );

      case BlockType.subheading:
        return Padding(
          padding: const EdgeInsets.only(top: 14.0, bottom: 6.0),
          child: Text(
            block.text,
            style: TextStyle(
              fontSize: 16.5,
              fontWeight: FontWeight.w600,
              height: 1.35,
              color: isDark ? const Color(0xFF86EFAC) : const Color(0xFF15803D),
            ),
            softWrap: true,
          ),
        );

      case BlockType.paragraph:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 5.0),
          child: Text(
            block.text,
            style: TextStyle(
              fontSize: 15,
              height: 1.6,
              letterSpacing: 0.1,
              color: isDark ? AppTheme.darkTextPrimary : AppTheme.lightTextPrimary,
            ),
            softWrap: true,
          ),
        );

      case BlockType.bullet:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4.0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '•  ',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: isDark ? AppTheme.primaryGreen : const Color(0xFF16A34A),
                ),
              ),
              Expanded(
                child: Text(
                  block.text,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.55,
                    color: isDark ? AppTheme.darkTextPrimary : AppTheme.lightTextPrimary,
                  ),
                  softWrap: true,
                ),
              ),
            ],
          ),
        );

      case BlockType.step:
        final num = block.stepNumber ?? 1;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (block.subtitle != null && block.subtitle!.isNotEmpty)
                Text(
                  '$num. ${block.subtitle!}',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                    color: isDark ? AppTheme.darkTextPrimary : AppTheme.lightTextPrimary,
                  ),
                  softWrap: true,
                ),
              Padding(
                padding: const EdgeInsets.only(top: 2.0),
                child: Text(
                  block.text,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.55,
                    color: isDark ? AppTheme.darkTextPrimary : AppTheme.lightTextPrimary,
                  ),
                  softWrap: true,
                ),
              ),
            ],
          ),
        );

      case BlockType.callout:
        Color boxColor;
        Color borderColor;
        Color iconColor;
        IconData icon;
        String defaultLabel;

        switch (block.calloutType) {
          case CalloutType.warning:
            boxColor = AppTheme.candleRed.withValues(alpha: isDark ? 0.12 : 0.08);
            borderColor = AppTheme.candleRed.withValues(alpha: 0.35);
            iconColor = AppTheme.candleRed;
            icon = Icons.warning_amber_rounded;
            defaultLabel = 'Important Note';
            break;
          case CalloutType.keyMetric:
            boxColor = AppTheme.candleYellow.withValues(alpha: isDark ? 0.12 : 0.08);
            borderColor = AppTheme.candleYellow.withValues(alpha: 0.45);
            iconColor = AppTheme.candleYellow;
            icon = Icons.auto_graph_rounded;
            defaultLabel = 'Metric Rule';
            break;
          case CalloutType.info:
            boxColor = AppTheme.infoBlue.withValues(alpha: isDark ? 0.12 : 0.08);
            borderColor = AppTheme.infoBlue.withValues(alpha: 0.4);
            iconColor = AppTheme.infoBlue;
            icon = Icons.info_outline_rounded;
            defaultLabel = 'Note';
            break;
          case CalloutType.tip:
            boxColor = AppTheme.primaryGreen.withValues(alpha: isDark ? 0.12 : 0.08);
            borderColor = AppTheme.primaryGreen.withValues(alpha: 0.35);
            iconColor = AppTheme.primaryGreen;
            icon = Icons.lightbulb_outline_rounded;
            defaultLabel = 'Note';
            break;
        }

        return Container(
          margin: const EdgeInsets.symmetric(vertical: 10.0),
          padding: const EdgeInsets.all(14.0),
          decoration: BoxDecoration(
            color: boxColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borderColor, width: 1),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: iconColor, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      block.subtitle ?? defaultLabel,
                      style: TextStyle(
                        color: iconColor,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                      softWrap: true,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      block.text,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.5,
                        color: isDark ? AppTheme.darkTextPrimary : AppTheme.lightTextPrimary,
                      ),
                      softWrap: true,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );

      case BlockType.image:
        return ZoomableImageCard(
          assetPath: block.assetPath ?? '',
          caption: block.caption,
        );

      case BlockType.video:
        return Container(
          margin: const EdgeInsets.symmetric(vertical: 14.0),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF19231D) : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isDark ? const Color(0xFF2E3D32) : const Color(0xFFDCE5DF),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
                blurRadius: 12,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => VideoGuideScreen(
                      videoAsset: block.assetPath ?? 'assets/videos/task_creation_tutorial.mp4',
                      title: block.subtitle ?? block.caption ?? 'Video Guide',
                      subtitles: block.subtitles,
                      description: block.text.isNotEmpty ? block.text : block.caption,
                    ),
                  ),
                );
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Stack(
                    children: [
                      AspectRatio(
                        aspectRatio: 16 / 9,
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: isDark
                                  ? [const Color(0xFF131A15), const Color(0xFF1E2C22)]
                                  : [const Color(0xFFE2EDE5), const Color(0xFFF0F5F2)],
                            ),
                          ),
                          child: Center(
                            child: Container(
                              width: 68,
                              height: 68,
                              decoration: BoxDecoration(
                                color: AppTheme.primaryGreen.withValues(alpha: 0.9),
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.3),
                                    blurRadius: 12,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: const Icon(
                                Icons.play_arrow_rounded,
                                size: 44,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        bottom: 12,
                        left: 14,
                        right: 14,
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: AppTheme.primaryGreen,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.videocam_rounded, color: Colors.white, size: 16),
                                  SizedBox(width: 5),
                                  Text(
                                    'Video Guide',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.9),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.arrow_forward_rounded,
                                color: Color(0xFF1B231D),
                                size: 18,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.all(14.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          block.subtitle ?? block.caption ?? 'Video Tutorial',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: isDark ? AppTheme.darkTextPrimary : AppTheme.lightTextPrimary,
                          ),
                        ),
                        if (block.text.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            block.text,
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.45,
                              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

      case BlockType.walkthrough:
        return Container(
          margin: const EdgeInsets.symmetric(vertical: 14.0),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF19231D) : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isDark ? const Color(0xFF2E3D32) : const Color(0xFFDCE5DF),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
                blurRadius: 12,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () {
                final steps = block.walkthroughSteps ?? [];
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => LockedInWalkthroughScreen(
                      steps: steps,
                      title: block.caption ?? 'Locked In Hardcore Setup Guide',
                    ),
                  ),
                );
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Stack(
                    children: [
                      AspectRatio(
                        aspectRatio: 16 / 9,
                        child: Image.asset(
                          block.assetPath ?? 'assets/screenshots/photo_2026-11-20_20-29-01.jpg',
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            color: isDark ? const Color(0xFF222C25) : const Color(0xFFE8EFEA),
                            child: const Center(
                              child: Icon(Icons.security_rounded, size: 48, color: AppTheme.primaryGreen),
                            ),
                          ),
                        ),
                      ),
                      Positioned.fill(
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black.withValues(alpha: 0.1),
                                Colors.black.withValues(alpha: 0.7),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        bottom: 12,
                        left: 14,
                        right: 14,
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: AppTheme.primaryGreen,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.touch_app_rounded, color: Colors.white, size: 16),
                                  const SizedBox(width: 5),
                                  Text(
                                    '${block.walkthroughSteps?.length ?? 31} Steps Guide',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.9),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.arrow_forward_rounded,
                                color: Color(0xFF1B231D),
                                size: 18,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.all(14.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          block.subtitle ?? 'Locked In Hardcore Setup Guide',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: isDark ? AppTheme.darkTextPrimary : AppTheme.lightTextPrimary,
                          ),
                        ),
                        if (block.text.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            block.text,
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.45,
                              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

      case BlockType.quote:
        return Container(
          margin: const EdgeInsets.symmetric(vertical: 8.0),
          padding: const EdgeInsets.only(left: 14.0, top: 4.0, bottom: 4.0),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: isDark ? AppTheme.primaryGreen : const Color(0xFF22C55E),
                width: 3.5,
              ),
            ),
          ),
          child: Text(
            block.text,
            style: TextStyle(
              fontSize: 14.5,
              height: 1.55,
              fontStyle: FontStyle.italic,
              color: isDark ? const Color(0xFFD1D5DB) : const Color(0xFF374151),
            ),
            softWrap: true,
          ),
        );
    }
  }
}
