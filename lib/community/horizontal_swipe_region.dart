import 'package:flutter/material.dart';

/// Tracks active pointer count inside gesture-sensitive regions (e.g. charts or
/// horizontal scrollers) so outer horizontal swipe navigation never interferes.
class SwipeExclusionController {
  int _activePointers = 0;
  int _sequence = 0;

  bool get isBlocked => _activePointers > 0;
  int get sequence => _sequence;

  void enter() {
    _activePointers++;
    _sequence++;
  }

  void leave() {
    if (_activePointers > 0) {
      _activePointers--;
    }
  }
}

/// Wraps an interactive widget (such as a pan/zoom chart or horizontal chip bar)
/// so touches starting inside it temporarily suppress outer page-swipe navigation.
class HorizontalSwipeExclusion extends StatelessWidget {
  final SwipeExclusionController controller;
  final Widget child;

  const HorizontalSwipeExclusion({
    super.key,
    required this.controller,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => controller.enter(),
      onPointerUp: (_) => controller.leave(),
      onPointerCancel: (_) => controller.leave(),
      child: child,
    );
  }
}

/// Detects deliberate single-finger horizontal swipes using a passive [Listener]
/// without competing in the Flutter Gesture Arena (so vertical lists and child
/// charts/scrollers keep full priority).
class HorizontalSwipeRegion extends StatefulWidget {
  final Widget child;
  final SwipeExclusionController? exclusionController;
  final VoidCallback? onSwipeForward;
  final VoidCallback? onSwipeBackward;
  final double minSwipeDistance;

  const HorizontalSwipeRegion({
    super.key,
    required this.child,
    this.exclusionController,
    this.onSwipeForward,
    this.onSwipeBackward,
    this.minSwipeDistance = 64.0,
  });

  @override
  State<HorizontalSwipeRegion> createState() => _HorizontalSwipeRegionState();
}

class _HorizontalSwipeRegionState extends State<HorizontalSwipeRegion> {
  int? _activePointerId;
  int _pointerCount = 0;
  int _startSequence = 0;
  Offset _startPosition = Offset.zero;
  bool _eligible = false;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        _pointerCount++;
        final blocked = widget.exclusionController?.isBlocked == true;
        if (_pointerCount == 1 && !blocked) {
          _activePointerId = event.pointer;
          _startSequence = widget.exclusionController?.sequence ?? 0;
          _startPosition = event.position;
          _eligible = true;
        } else {
          _eligible = false;
        }
      },
      onPointerMove: (event) {
        if (event.pointer != _activePointerId || !_eligible) return;
        final currentSeq = widget.exclusionController?.sequence ?? 0;
        if (widget.exclusionController?.isBlocked == true ||
            currentSeq != _startSequence ||
            _pointerCount > 1) {
          _eligible = false;
          return;
        }
        final delta = event.position - _startPosition;
        if (delta.dy.abs() > 28 && delta.dy.abs() > delta.dx.abs()) {
          _eligible = false;
        }
      },
      onPointerUp: (event) {
        if (_pointerCount > 0) _pointerCount--;
        if (event.pointer != _activePointerId) return;

        final blocked = widget.exclusionController?.isBlocked == true;
        final currentSeq = widget.exclusionController?.sequence ?? 0;
        final canTrigger =
            _eligible && !blocked && currentSeq == _startSequence && _pointerCount == 0;
        final delta = event.position - _startPosition;

        _activePointerId = null;
        _eligible = false;

        if (!canTrigger) return;
        if (delta.dx.abs() >= widget.minSwipeDistance &&
            delta.dx.abs() > delta.dy.abs() * 1.4) {
          if (delta.dx < 0) {
            widget.onSwipeForward?.call();
          } else {
            widget.onSwipeBackward?.call();
          }
        }
      },
      onPointerCancel: (event) {
        if (_pointerCount > 0) _pointerCount--;
        if (event.pointer == _activePointerId) {
          _activePointerId = null;
          _eligible = false;
        }
      },
      child: widget.child,
    );
  }
}
