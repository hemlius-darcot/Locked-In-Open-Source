import 'package:flutter/material.dart';
import '../../community/horizontal_swipe_region.dart';
import '../models/document_model.dart';
import '../theme/app_theme.dart';
import 'zoomable_image_dialog.dart';

class LockedInWalkthroughScreen extends StatefulWidget {
  final List<WalkthroughStep> steps;
  final String title;

  const LockedInWalkthroughScreen({
    super.key,
    required this.steps,
    this.title = 'Locked In Hardcore Setup Guide',
  });

  @override
  State<LockedInWalkthroughScreen> createState() => _LockedInWalkthroughScreenState();
}

class _LockedInWalkthroughScreenState extends State<LockedInWalkthroughScreen> {
  late final PageController _verticalController;
  final SwipeExclusionController _swipeExclusion = SwipeExclusionController();
  int _currentStepIndex = 0;

  @override
  void initState() {
    super.initState();
    _verticalController = PageController();
  }

  @override
  void dispose() {
    _verticalController.dispose();
    super.dispose();
  }

  void _showMoreDetails(BuildContext context, WalkthroughStep step, bool isDark) {
    if (step.moreDetails == null || step.moreDetails!.isEmpty) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? const Color(0xFF1E2822) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.5,
        minChildSize: 0.35,
        maxChildSize: 0.85,
        expand: false,
        builder: (_, scrollCtrl) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: ListView(
            controller: scrollCtrl,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white24 : Colors.black12,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.primaryGreen.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.info_outline_rounded, color: AppTheme.primaryGreen, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Step ${step.stepNumber}: Details & Privacy',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: isDark ? AppTheme.darkTextPrimary : AppTheme.lightTextPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                step.subtitle,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: isDark ? const Color(0xFF86EFAC) : const Color(0xFF16A34A),
                ),
              ),
              const SizedBox(height: 12),
              Divider(color: isDark ? const Color(0xFF2C3931) : const Color(0xFFE5EBE7)),
              const SizedBox(height: 12),
              Text(
                step.moreDetails!,
                style: TextStyle(
                  fontSize: 14.5,
                  height: 1.6,
                  color: isDark ? const Color(0xFFE5E7EB) : const Color(0xFF374151),
                ),
              ),
              const SizedBox(height: 24),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.primaryGreen,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Got it', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final totalSteps = widget.steps.length;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF111713) : const Color(0xFFF6F8F6),
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF111713) : const Color(0xFFF6F8F6),
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: isDark ? Colors.white : Colors.black87),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          widget.title,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: isDark ? AppTheme.darkTextPrimary : AppTheme.lightTextPrimary,
          ),
        ),
        actions: [
          Container(
            margin: const EdgeInsets.only(right: 16, top: 12, bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: AppTheme.primaryGreen.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.primaryGreen.withValues(alpha: 0.3)),
            ),
            child: Text(
              '${_currentStepIndex + 1} / $totalSteps',
              style: const TextStyle(
                color: AppTheme.primaryGreen,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
      body: HorizontalSwipeRegion(
        exclusionController: _swipeExclusion,
        onSwipeBackward: () => Navigator.of(context).maybePop(),
        child: widget.steps.isEmpty
          ? const Center(child: Text('No steps available'))
          : PageView.builder(
              controller: _verticalController,
              scrollDirection: Axis.vertical,
              itemCount: totalSteps,
              onPageChanged: (idx) {
                setState(() => _currentStepIndex = idx);
              },
              itemBuilder: (context, index) {
                final step = widget.steps[index];
                return _StepItemView(
                  step: step,
                  isDark: isDark,
                  swipeExclusion: _swipeExclusion,
                  onMorePressed: () => _showMoreDetails(context, step, isDark),
                  isLastStep: index == totalSteps - 1,
                  isFirstStep: index == 0,
                  onNextStep: index < totalSteps - 1
                      ? () => _verticalController.nextPage(
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeInOut,
                          )
                      : null,
                  onPrevStep: index > 0
                      ? () => _verticalController.previousPage(
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeInOut,
                          )
                      : null,
                );
              },
            ),
      ),
    );
  }
}

class _StepItemView extends StatefulWidget {
  final WalkthroughStep step;
  final bool isDark;
  final SwipeExclusionController swipeExclusion;
  final VoidCallback onMorePressed;
  final bool isFirstStep;
  final bool isLastStep;
  final VoidCallback? onNextStep;
  final VoidCallback? onPrevStep;

  const _StepItemView({
    required this.step,
    required this.isDark,
    required this.swipeExclusion,
    required this.onMorePressed,
    required this.isFirstStep,
    required this.isLastStep,
    this.onNextStep,
    this.onPrevStep,
  });

  @override
  State<_StepItemView> createState() => _StepItemViewState();
}

class _StepItemViewState extends State<_StepItemView> {
  late final PageController _horizontalController;
  int _currentSubImage = 0;

  @override
  void initState() {
    super.initState();
    _horizontalController = PageController();
  }

  @override
  void dispose() {
    _horizontalController.dispose();
    super.dispose();
  }

  void _openImageZoom(BuildContext context, String assetPath) {
    ZoomableImageCard.openLightbox(
      context,
      assetPath,
      caption: widget.step.subtitle,
    );
  }

  @override
  Widget build(BuildContext context) {
    final step = widget.step;
    final isDark = widget.isDark;
    final images = step.images;
    final hasMultipleImages = images.length > 1;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Step Header
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: AppTheme.primaryGreen,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  '${step.stepNumber}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Step ${step.stepNumber}',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: isDark ? AppTheme.darkTextPrimary : AppTheme.lightTextPrimary,
                  ),
                ),
              ),
              if (hasMultipleImages)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF243028) : const Color(0xFFE2EBE5),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.swipe_outlined, size: 14, color: AppTheme.primaryGreen),
                      const SizedBox(width: 4),
                      Text(
                        'Photo ${_currentSubImage + 1}/${images.length}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),

          const SizedBox(height: 8),

          // Photo Viewer Card
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF19221C) : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isDark ? const Color(0xFF28362D) : const Color(0xFFE1E8E3),
                  width: 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.05),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                children: [
                  if (!hasMultipleImages)
                    // Single Image View
                    Positioned.fill(
                      child: GestureDetector(
                        onTap: () {
                          if (images.isNotEmpty) {
                            _openImageZoom(context, images[0]);
                          }
                        },
                        child: images.isNotEmpty
                            ? Image.asset(
                                images[0],
                                fit: BoxFit.contain,
                                errorBuilder: (_, __, ___) => const Center(
                                  child: Icon(Icons.broken_image_rounded, size: 48, color: Colors.grey),
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                    )
                  else
                    // Multi-Image Horizontal PageView (Only switches between photos of THIS step)
                    Positioned.fill(
                      child: HorizontalSwipeExclusion(
                        controller: widget.swipeExclusion,
                        child: PageView.builder(
                          controller: _horizontalController,
                          scrollDirection: Axis.horizontal,
                          itemCount: images.length,
                          onPageChanged: (idx) {
                            setState(() => _currentSubImage = idx);
                          },
                          itemBuilder: (context, imgIdx) {
                            final imgPath = images[imgIdx];
                            return GestureDetector(
                              onTap: () => _openImageZoom(context, imgPath),
                              child: Image.asset(
                                imgPath,
                                fit: BoxFit.contain,
                                errorBuilder: (_, __, ___) => const Center(
                                  child: Icon(Icons.broken_image_rounded, size: 48, color: Colors.grey),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),

                  // Tap to zoom hint badge
                  Positioned(
                    top: 10,
                    right: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.zoom_in_rounded, size: 14, color: Colors.white70),
                          SizedBox(width: 3),
                          Text(
                            'Zoom',
                            style: TextStyle(fontSize: 10, color: Colors.white70, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Horizontal dots indicator when multiple images exist
                  if (hasMultipleImages)
                    Positioned(
                      bottom: 8,
                      left: 0,
                      right: 0,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(
                          images.length,
                          (dotIdx) => Container(
                            width: _currentSubImage == dotIdx ? 16 : 6,
                            height: 6,
                            margin: const EdgeInsets.symmetric(horizontal: 2.5),
                            decoration: BoxDecoration(
                              color: _currentSubImage == dotIdx
                                  ? AppTheme.primaryGreen
                                  : Colors.white.withValues(alpha: 0.5),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 10),

          // Subtitle and More... Card
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF18221B) : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isDark ? const Color(0xFF28362D) : const Color(0xFFE2E8E4),
                width: 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  step.subtitle,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.45,
                    fontWeight: FontWeight.w500,
                    color: isDark ? AppTheme.darkTextPrimary : AppTheme.lightTextPrimary,
                  ),
                ),
                if (step.moreDetails != null && step.moreDetails!.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerRight,
                    child: InkWell(
                      onTap: widget.onMorePressed,
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'More...',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: isDark ? const Color(0xFF86EFAC) : const Color(0xFF16A34A),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              Icons.arrow_forward_ios_rounded,
                              size: 11,
                              color: isDark ? const Color(0xFF86EFAC) : const Color(0xFF16A34A),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 8),

          // Navigation Hint Row (Swipe Up / Down & Chevrons)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (!widget.isFirstStep && widget.onPrevStep != null)
                InkWell(
                  onTap: widget.onPrevStep,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.keyboard_arrow_up_rounded, size: 18, color: AppTheme.primaryGreen),
                        Text(
                          'Previous step',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                const SizedBox.shrink(),

              if (!widget.isLastStep && widget.onNextStep != null)
                InkWell(
                  onTap: widget.onNextStep,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Swipe up for next',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                          ),
                        ),
                        const Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: AppTheme.primaryGreen),
                      ],
                    ),
                  ),
                )
              else
                const SizedBox.shrink(),
            ],
          ),
        ],
      ),
    );
  }
}
