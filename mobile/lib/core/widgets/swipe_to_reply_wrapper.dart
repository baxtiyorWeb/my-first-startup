import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';

/// Telegram-style swipe-left-to-reply wrapper using a [ValueNotifier] and
/// a spring-back [AnimationController] so dragging never calls `setState`.
class SwipeToReplyWrapper extends StatefulWidget {
  final Widget child;
  final VoidCallback? onReply;
  final bool enabled;

  const SwipeToReplyWrapper({
    super.key,
    required this.child,
    this.onReply,
    this.enabled = true,
  });

  @override
  State<SwipeToReplyWrapper> createState() => _SwipeToReplyWrapperState();
}

class _SwipeToReplyWrapperState extends State<SwipeToReplyWrapper>
    with SingleTickerProviderStateMixin {
  static const double _triggerThreshold = 48.0;
  static const double _maxDragExtent = 68.0;

  final ValueNotifier<double> _dragOffset = ValueNotifier<double>(0.0);
  late final AnimationController _resetController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  )..addListener(_onResetTick);

  double _rawDrag = 0.0;
  double _resetStartOffset = 0.0;
  bool _triggered = false;

  void _onResetTick() {
    final t = Curves.easeOutCubic.transform(_resetController.value);
    _dragOffset.value = _resetStartOffset * (1.0 - t);
  }

  @override
  void dispose() {
    _resetController
      ..removeListener(_onResetTick)
      ..dispose();
    _dragOffset.dispose();
    super.dispose();
  }

  void _handleDragStart(DragStartDetails details) {
    if (_resetController.isAnimating) {
      _resetController.stop();
    }
    _rawDrag = _dragOffset.value;
    _triggered = false;
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    _rawDrag += details.delta.dx;
    if (_rawDrag >= 0) {
      _rawDrag = 0.0;
      _dragOffset.value = 0.0;
      return;
    }

    final absRaw = -_rawDrag;
    final damped = absRaw <= _triggerThreshold
        ? absRaw
        : _triggerThreshold + (absRaw - _triggerThreshold) * 0.35;
    final clamped = damped.clamp(0.0, _maxDragExtent);
    _dragOffset.value = -clamped;

    if (!_triggered && clamped >= _triggerThreshold) {
      _triggered = true;
      HapticFeedback.mediumImpact();
    }
  }

  void _handleDragEnd([DragEndDetails? details]) {
    final shouldReply = _triggered;
    _triggered = false;
    _rawDrag = 0.0;
    if (shouldReply) {
      widget.onReply?.call();
    }
    if (_dragOffset.value == 0.0) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _dragOffset.value = 0.0;
      return;
    }
    _resetStartOffset = _dragOffset.value;
    _resetController.forward(from: 0.0);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || widget.onReply == null) {
      return widget.child;
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = AppColors.accent(isDark);

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: _handleDragStart,
      onHorizontalDragUpdate: _handleDragUpdate,
      onHorizontalDragEnd: _handleDragEnd,
      onHorizontalDragCancel: _handleDragEnd,
      child: RepaintBoundary(
        child: ValueListenableBuilder<double>(
          valueListenable: _dragOffset,
          builder: (context, offset, child) {
            if (offset == 0.0) {
              return child!;
            }
            final progress = ((-offset) / _triggerThreshold).clamp(0.0, 1.0);
            return Stack(
              alignment: Alignment.centerRight,
              children: [
                Positioned(
                  right: 12,
                  child: Opacity(
                    opacity: progress,
                    child: Transform.scale(
                      scale: 0.65 + 0.35 * progress,
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: progress >= 1.0
                              ? accent
                              : AppColors.inputSurface(isDark),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.reply_rounded,
                          size: 17,
                          color: progress >= 1.0 ? Colors.white : accent,
                        ),
                      ),
                    ),
                  ),
                ),
                Transform.translate(
                  offset: Offset(offset, 0),
                  child: child,
                ),
              ],
            );
          },
          child: widget.child,
        ),
      ),
    );
  }
}
