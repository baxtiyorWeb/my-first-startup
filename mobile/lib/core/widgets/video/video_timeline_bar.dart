import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

class _DragTimelineState extends ChangeNotifier {
  bool isDragging = false;
  double? fraction;

  void start(double value) {
    isDragging = true;
    fraction = value;
    notifyListeners();
  }

  void update(double value) {
    if (fraction == value) return;
    fraction = value;
    notifyListeners();
  }

  void end() {
    if (!isDragging && fraction == null) return;
    isDragging = false;
    fraction = null;
    notifyListeners();
  }
}

class VideoTimelineBar extends StatefulWidget {
  final VideoPlayerController controller;
  final int? fallbackDurationSeconds;
  final Color activeColor;
  final bool showInlineTime;

  const VideoTimelineBar({
    super.key,
    required this.controller,
    required this.fallbackDurationSeconds,
    required this.activeColor,
    required this.showInlineTime,
  });

  @override
  State<VideoTimelineBar> createState() => _VideoTimelineBarState();
}

class _VideoTimelineBarState extends State<VideoTimelineBar> {
  static const Duration _seekThrottle = Duration(milliseconds: 60);

  final _DragTimelineState _dragState = _DragTimelineState();
  final ValueNotifier<String> _timeLabel = ValueNotifier<String>('0:00 / 0:00');
  final ValueNotifier<bool> _isDraggingNotifier = ValueNotifier<bool>(false);
  late Listenable _repaintListenable;
  DateTime _lastSeekAt = DateTime.fromMillisecondsSinceEpoch(0);
  double? _lastRequestedFraction;

  @override
  void initState() {
    super.initState();
    _repaintListenable = Listenable.merge([widget.controller, _dragState]);
    widget.controller.addListener(_syncTimeLabel);
    _dragState.addListener(_syncTimeLabel);
    _syncTimeLabel();
  }

  @override
  void didUpdateWidget(covariant VideoTimelineBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_syncTimeLabel);
      widget.controller.addListener(_syncTimeLabel);
      _repaintListenable = Listenable.merge([widget.controller, _dragState]);
      _syncTimeLabel();
    } else if (oldWidget.fallbackDurationSeconds !=
            widget.fallbackDurationSeconds ||
        oldWidget.showInlineTime != widget.showInlineTime) {
      _syncTimeLabel();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncTimeLabel);
    _dragState.removeListener(_syncTimeLabel);
    _dragState.dispose();
    _timeLabel.dispose();
    _isDraggingNotifier.dispose();
    super.dispose();
  }

  String _formatClock(Duration d) {
    final total = d.inSeconds.clamp(0, 86400);
    final mins = total ~/ 60;
    final secs = total % 60;
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }

  Duration _resolvedDuration() {
    final ctrlDur = widget.controller.value.duration;
    if (ctrlDur.inMilliseconds > 0) return ctrlDur;
    final fallback = widget.fallbackDurationSeconds ?? 0;
    return Duration(seconds: fallback > 0 ? fallback : 0);
  }

  void _syncTimeLabel() {
    if (_isDraggingNotifier.value != _dragState.isDragging) {
      _isDraggingNotifier.value = _dragState.isDragging;
    }
    // Skip clock string formatting when neither inline clock nor drag pill is visible.
    if (!widget.showInlineTime && !_dragState.isDragging) {
      return;
    }

    final duration = _resolvedDuration();
    final totalMs = duration.inMilliseconds;
    final value = widget.controller.value;
    final posMs =
        value.position.inMilliseconds.clamp(0, totalMs > 0 ? totalMs : 0);
    final progress = _dragState.fraction ??
        (totalMs > 0 ? (posMs / totalMs).clamp(0.0, 1.0) : 0.0);

    final displayPosition = totalMs > 0
        ? Duration(milliseconds: (totalMs * progress).round())
        : Duration.zero;
    final nextLabel =
        '${_formatClock(displayPosition)} / ${_formatClock(duration)}';
    if (_timeLabel.value != nextLabel) {
      _timeLabel.value = nextLabel;
    }
  }

  void _seekFromFraction(double fraction, {required bool force}) {
    final clamped = fraction.clamp(0.0, 1.0);
    _lastRequestedFraction = clamped;
    final now = DateTime.now();
    if (!force && now.difference(_lastSeekAt) < _seekThrottle) {
      return;
    }
    _lastSeekAt = now;
    final totalMs = _resolvedDuration().inMilliseconds;
    if (totalMs > 0) {
      widget.controller.seekTo(
        Duration(milliseconds: (totalMs * clamped).round()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.showInlineTime)
          ValueListenableBuilder<bool>(
            valueListenable: _isDraggingNotifier,
            builder: (context, isDragging, _) {
              if (!isDragging) return const SizedBox.shrink();
              return Center(
                child: Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withAlpha(190),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: ValueListenableBuilder<String>(
                    valueListenable: _timeLabel,
                    builder: (_, label, _) => Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        Row(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) {
                      if (width <= 0) return;
                      final frac = (d.localPosition.dx / width).clamp(0.0, 1.0);
                      _seekFromFraction(frac, force: true);
                    },
                    onHorizontalDragStart: (d) {
                      if (width <= 0) return;
                      final frac = (d.localPosition.dx / width).clamp(0.0, 1.0);
                      _dragState.start(frac);
                      _seekFromFraction(frac, force: true);
                    },
                    onHorizontalDragUpdate: (d) {
                      if (width <= 0) return;
                      final frac = (d.localPosition.dx / width).clamp(0.0, 1.0);
                      _dragState.update(frac);
                      _seekFromFraction(frac, force: false);
                    },
                    onHorizontalDragEnd: (_) {
                      final finalFrac =
                          _dragState.fraction ?? _lastRequestedFraction;
                      if (finalFrac != null) {
                        _seekFromFraction(finalFrac, force: true);
                      }
                      _lastRequestedFraction = null;
                      _dragState.end();
                    },
                    onHorizontalDragCancel: () {
                      _lastRequestedFraction = null;
                      _dragState.end();
                    },
                    child: RepaintBoundary(
                      child: SizedBox(
                        height: 22,
                        width: double.infinity,
                        child: CustomPaint(
                          painter: _TimelineTrackPainter(
                            controller: widget.controller,
                            dragState: _dragState,
                            repaint: _repaintListenable,
                            fallbackDurationSeconds:
                                widget.fallbackDurationSeconds,
                            activeColor: widget.activeColor,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            if (widget.showInlineTime) ...[
              const SizedBox(width: 8),
              RepaintBoundary(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withAlpha(155),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: ValueListenableBuilder<String>(
                    valueListenable: _timeLabel,
                    builder: (_, label, _) => Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _TimelineTrackPainter extends CustomPainter {
  static final Paint _bgPaint = Paint()..color = const Color(0x41FFFFFF);
  static final Paint _bufferedPaint = Paint()..color = const Color(0x73FFFFFF);
  static final Paint _thumbHaloPaint = Paint()..color = const Color(0x4D000000);
  static final Paint _thumbFillPaint = Paint()..color = Colors.white;

  final VideoPlayerController controller;
  final _DragTimelineState dragState;
  final int? fallbackDurationSeconds;
  final Color activeColor;
  final Paint _activePaint;
  final Paint _thumbStrokePaint;

  _TimelineTrackPainter({
    required this.controller,
    required this.dragState,
    required Listenable repaint,
    required this.fallbackDurationSeconds,
    required this.activeColor,
  })  : _activePaint = Paint()..color = activeColor,
        _thumbStrokePaint = Paint()
          ..color = activeColor.withAlpha(200)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
        super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width;
    if (width <= 0) return;

    final value = controller.value;
    final ctrlDur = value.duration;
    final fallback = fallbackDurationSeconds ?? 0;
    final duration = ctrlDur.inMilliseconds > 0
        ? ctrlDur
        : Duration(seconds: fallback > 0 ? fallback : 0);
    final totalMs = duration.inMilliseconds;
    final posMs =
        value.position.inMilliseconds.clamp(0, totalMs > 0 ? totalMs : 0);
    final progress = dragState.fraction ??
        (totalMs > 0 ? (posMs / totalMs).clamp(0.0, 1.0) : 0.0);

    int bufferedMs = 0;
    for (final range in value.buffered) {
      if (range.end.inMilliseconds > bufferedMs) {
        bufferedMs = range.end.inMilliseconds;
      }
    }
    final bufferedProgress =
        totalMs > 0 ? (bufferedMs / totalMs).clamp(0.0, 1.0) : 0.0;

    final isDragging = dragState.isDragging;
    final trackHeight = isDragging ? 5.5 : 3.0;
    final thumbRadius = isDragging ? 7.0 : 4.0;
    final centerY = size.height / 2;
    final radius = Radius.circular(trackHeight / 2);

    // Track background
    final bgRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, centerY - trackHeight / 2, width, trackHeight),
      radius,
    );
    canvas.drawRRect(bgRect, _bgPaint);

    // Buffered range
    final bufferedWidth = width * bufferedProgress;
    if (bufferedWidth > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            0,
            centerY - trackHeight / 2,
            bufferedWidth,
            trackHeight,
          ),
          radius,
        ),
        _bufferedPaint,
      );
    }

    // Active progress
    final activeWidth = width * progress;
    if (activeWidth > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            0,
            centerY - trackHeight / 2,
            activeWidth,
            trackHeight,
          ),
          radius,
        ),
        _activePaint,
      );
    }

    // Scrubbing thumb (translucent halo avoids per-frame MaskFilter.blur shader pass)
    final thumbCenterX = activeWidth.clamp(
      thumbRadius,
      (width - thumbRadius).clamp(thumbRadius, width),
    );
    final thumbCenter = Offset(thumbCenterX, centerY);
    canvas.drawCircle(thumbCenter, thumbRadius + 1.5, _thumbHaloPaint);
    canvas.drawCircle(thumbCenter, thumbRadius, _thumbFillPaint);
    canvas.drawCircle(thumbCenter, thumbRadius - 0.75, _thumbStrokePaint);
  }

  @override
  bool shouldRepaint(covariant _TimelineTrackPainter oldDelegate) {
    return oldDelegate.controller != controller ||
        oldDelegate.dragState != dragState ||
        oldDelegate.fallbackDurationSeconds != fallbackDurationSeconds ||
        oldDelegate.activeColor != activeColor;
  }
}
