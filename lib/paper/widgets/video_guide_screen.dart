import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../../community/horizontal_swipe_region.dart';
import '../models/document_model.dart';
import '../theme/app_theme.dart';

class VideoGuideScreen extends StatefulWidget {
  final String videoAsset;
  final String title;
  final List<SubtitleCue>? subtitles;
  final String? description;

  const VideoGuideScreen({
    super.key,
    required this.videoAsset,
    required this.title,
    this.subtitles,
    this.description,
  });

  @override
  State<VideoGuideScreen> createState() => _VideoGuideScreenState();
}

class _VideoGuideScreenState extends State<VideoGuideScreen> {
  late VideoPlayerController _controller;
  final SwipeExclusionController _swipeExclusion = SwipeExclusionController();
  bool _isInitialized = false;
  bool _hasError = false;
  String _errorMessage = '';

  @override
  void initState() {
    super.initState();
    _initializeVideo();
  }

  Future<void> _initializeVideo() async {
    try {
      _controller = VideoPlayerController.asset(widget.videoAsset);
      await _controller.initialize();
      _controller.addListener(() {
        if (mounted) setState(() {});
      });
      if (mounted) {
        setState(() {
          _isInitialized = true;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _hasError = true;
          _errorMessage = e.toString();
        });
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _formatDuration(Duration duration) {
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  SubtitleCue? _getActiveSubtitle(Duration pos) {
    if (widget.subtitles == null || widget.subtitles!.isEmpty) return null;
    final ms = pos.inMilliseconds;
    for (final cue in widget.subtitles!) {
      if (ms >= cue.startMs && ms <= cue.endMs) {
        return cue;
      }
    }
    return null;
  }

  void _openFullscreen(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => _FullscreenVideoGuidePage(
          controller: _controller,
          title: widget.title,
          subtitles: widget.subtitles,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final isPlaying = _isInitialized && _controller.value.isPlaying;
    final position = _isInitialized ? _controller.value.position : Duration.zero;
    final duration = _isInitialized ? _controller.value.duration : Duration.zero;
    final activeCue = _getActiveSubtitle(position);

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
          IconButton(
            icon: Icon(Icons.fullscreen_rounded, color: isDark ? Colors.white70 : Colors.black87),
            tooltip: 'Fullscreen',
            onPressed: _isInitialized ? () => _openFullscreen(context) : null,
          ),
        ],
      ),
      body: HorizontalSwipeRegion(
        exclusionController: _swipeExclusion,
        onSwipeBackward: () => Navigator.of(context).maybePop(),
        child: SafeArea(
        child: _hasError
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(20.0),
                  child: Text(
                    'Failed to load video: $_errorMessage',
                    style: const TextStyle(color: Colors.red),
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : Column(
                children: [
                  // Video Surface Card
                  Expanded(
                    flex: 6,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.black,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isDark ? const Color(0xFF28362D) : const Color(0xFFE1E8E3),
                            width: 1,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: isDark ? 0.4 : 0.08),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            if (_isInitialized)
                              GestureDetector(
                                onTap: () {
                                  setState(() {
                                    if (isPlaying) {
                                      _controller.pause();
                                    } else {
                                      _controller.play();
                                    }
                                  });
                                },
                                child: AspectRatio(
                                  aspectRatio: _controller.value.aspectRatio > 0
                                      ? _controller.value.aspectRatio
                                      : 16 / 9,
                                  child: VideoPlayer(_controller),
                                ),
                              )
                            else
                              const Center(
                                child: CircularProgressIndicator(color: AppTheme.primaryGreen),
                              ),

                            // Play / Pause big button when paused
                            if (_isInitialized && !isPlaying)
                              GestureDetector(
                                onTap: () {
                                  setState(() {
                                    _controller.play();
                                  });
                                },
                                child: Container(
                                  width: 60,
                                  height: 60,
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.65),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.play_arrow_rounded,
                                    color: Colors.white,
                                    size: 40,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Video Scrubber / Controls
                  if (_isInitialized)
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 16),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF19231D) : Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isDark ? const Color(0xFF28362D) : const Color(0xFFE2E8E4),
                          width: 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          IconButton(
                            icon: Icon(
                              isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                              color: AppTheme.primaryGreen,
                              size: 26,
                            ),
                            onPressed: () {
                              setState(() {
                                if (isPlaying) {
                                  _controller.pause();
                                } else {
                                  _controller.play();
                                }
                              });
                            },
                          ),
                          Expanded(
                            child: HorizontalSwipeExclusion(
                              controller: _swipeExclusion,
                              child: SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  thumbColor: AppTheme.primaryGreen,
                                  activeTrackColor: AppTheme.primaryGreen,
                                  inactiveTrackColor: isDark ? Colors.white24 : Colors.black12,
                                  trackHeight: 3,
                                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                                ),
                                child: Slider(
                                  value: position.inMilliseconds.clamp(0, duration.inMilliseconds).toDouble(),
                                  max: duration.inMilliseconds.toDouble(),
                                  onChanged: (val) {
                                    _controller.seekTo(Duration(milliseconds: val.toInt()));
                                  },
                                ),
                              ),
                            ),
                          ),
                          Text(
                            '${_formatDuration(position)} / ${_formatDuration(duration)}',
                            style: TextStyle(
                              color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),

                  const SizedBox(height: 10),

                  // Dedicated Subtitle Card (Matching screenshot photo_2026-11-21_12-58-00.jpg)
                  Expanded(
                    flex: 3,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF18221B) : Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isDark ? const Color(0xFF28362D) : const Color(0xFFE2E8E4),
                            width: 1,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.05),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: AppTheme.primaryGreen.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.subtitles_rounded, color: AppTheme.primaryGreen, size: 14),
                                      SizedBox(width: 5),
                                      Text(
                                        'Subtitle / Guide',
                                        style: TextStyle(
                                          color: AppTheme.primaryGreen,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Expanded(
                              child: SingleChildScrollView(
                                child: Text(
                                  activeCue != null
                                      ? activeCue.text
                                      : (widget.description ?? 'Tap play on the video to start watching with live subtitles.'),
                                  style: TextStyle(
                                    fontSize: 15,
                                    height: 1.5,
                                    fontWeight: activeCue != null ? FontWeight.w600 : FontWeight.w400,
                                    color: activeCue != null
                                        ? (isDark ? Colors.white : Colors.black87)
                                        : (isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      ),
      ),
    );
  }
}

class _FullscreenVideoGuidePage extends StatefulWidget {
  final VideoPlayerController controller;
  final String title;
  final List<SubtitleCue>? subtitles;

  const _FullscreenVideoGuidePage({
    required this.controller,
    required this.title,
    this.subtitles,
  });

  @override
  State<_FullscreenVideoGuidePage> createState() => _FullscreenVideoGuidePageState();
}

class _FullscreenVideoGuidePageState extends State<_FullscreenVideoGuidePage> {
  SubtitleCue? _getActiveSubtitle(Duration pos) {
    if (widget.subtitles == null || widget.subtitles!.isEmpty) return null;
    final ms = pos.inMilliseconds;
    for (final cue in widget.subtitles!) {
      if (ms >= cue.startMs && ms <= cue.endMs) {
        return cue;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final isPlaying = controller.value.isPlaying;
    final position = controller.value.position;
    final activeCue = _getActiveSubtitle(position);

    return Scaffold(
      backgroundColor: Colors.black,
      body: HorizontalSwipeRegion(
        onSwipeBackward: () => Navigator.of(context).maybePop(),
        child: SafeArea(
        child: Stack(
          children: [
            Center(
              child: AspectRatio(
                aspectRatio: controller.value.aspectRatio > 0 ? controller.value.aspectRatio : 16 / 9,
                child: VideoPlayer(controller),
              ),
            ),
            // Top Bar
            Positioned(
              top: 10,
              left: 10,
              right: 10,
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: Colors.black54,
                    child: IconButton(
                      icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      widget.title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        shadows: [Shadow(blurRadius: 4, color: Colors.black)],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            // Play/Pause Overlay
            Center(
              child: GestureDetector(
                onTap: () {
                  setState(() {
                    if (isPlaying) {
                      controller.pause();
                    } else {
                      controller.play();
                    }
                  });
                },
                child: !isPlaying
                    ? Container(
                        padding: const EdgeInsets.all(16),
                        decoration: const BoxDecoration(
                          color: Colors.black54,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 48),
                      )
                    : const SizedBox.shrink(),
              ),
            ),
            // Fullscreen Bottom Subtitle Overlay
            if (activeCue != null)
              Positioned(
                bottom: 24,
                left: 20,
                right: 20,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white24, width: 0.5),
                  ),
                  child: Text(
                    activeCue.text,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      height: 1.4,
                      shadows: [Shadow(blurRadius: 4, color: Colors.black)],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      ),
    );
  }
}
