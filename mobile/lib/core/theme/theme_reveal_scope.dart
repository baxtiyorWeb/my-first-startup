import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'theme_controller.dart';

/// Wraps the root [MaterialApp] and animates Light <-> Dark theme switches
/// with an expanding radial circular-reveal transition anchored at the user's
/// tap coordinate — similar to Telegram's theme wave.
///
/// Captures a single GPU texture snapshot of the previous theme before applying
/// the new theme underneath, then clips away a growing circle using pure
/// `PathFillType.evenOdd` on a dedicated `CustomPaint` with `repaint: animation`
/// (zero widget rebuilds per tick, zero `saveLayer`).
class ThemeRevealScope extends StatefulWidget {
  final Widget child;

  const ThemeRevealScope({super.key, required this.child});

  static ThemeRevealScopeState? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_ThemeRevealInherited>()
        ?.state;
  }

  /// Switches [controller] to [nextMode] using a radial reveal originating at
  /// [origin] (global logical coordinates) when visual brightness changes.
  static Future<void> switchTheme(
    BuildContext context,
    ThemeController controller,
    ThemeMode nextMode, {
    Offset? origin,
  }) async {
    final scope = maybeOf(context);
    if (scope == null) {
      await controller.setThemeMode(nextMode);
      return;
    }
    await scope.animateToTheme(
      callerContext: context,
      controller: controller,
      nextMode: nextMode,
      origin: origin,
    );
  }

  /// Toggles between Light and Dark mode relative to [context]'s current
  /// resolved brightness, using the circular reveal transition.
  static Future<void> toggleLightDark(
    BuildContext context,
    ThemeController controller, {
    Offset? origin,
  }) async {
    final currentlyDark = Theme.of(context).brightness == Brightness.dark;
    final nextMode = currentlyDark ? ThemeMode.light : ThemeMode.dark;
    await switchTheme(context, controller, nextMode, origin: origin);
  }

  /// Resolves the global center [Offset] of [context]'s [RenderBox], if mounted.
  static Offset? centerOf(BuildContext context) {
    final renderObject = context.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return null;
    return renderObject.localToGlobal(renderObject.size.center(Offset.zero));
  }

  /// Computes the minimum radius from [origin] required to cover all four
  /// corners of a surface of [size].
  @visibleForTesting
  static double computeMaxRadius(Size size, Offset origin) {
    final dx = math.max(origin.dx.abs(), (size.width - origin.dx).abs());
    final dy = math.max(origin.dy.abs(), (size.height - origin.dy).abs());
    return math.sqrt(dx * dx + dy * dy);
  }

  /// Populates [path] with a full-screen rectangle excluding a circular cutout
  /// of [holeRadius] centered at [origin]. Setting [PathFillType.evenOdd] after
  /// [Path.reset] is mandatory because `reset()` reverts fillType to `nonZero`.
  static void populateRevealClipPath(
    Path path,
    Size size,
    Offset origin,
    double holeRadius,
  ) {
    path
      ..reset()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size);
    if (holeRadius > 0) {
      path.addOval(Rect.fromCircle(center: origin, radius: holeRadius));
    }
  }

  @visibleForTesting
  static Path buildRevealClipPath(Size size, Offset origin, double holeRadius) {
    final path = Path();
    populateRevealClipPath(path, size, origin, holeRadius);
    return path;
  }

  @override
  State<ThemeRevealScope> createState() => ThemeRevealScopeState();
}

class ThemeRevealScopeState extends State<ThemeRevealScope>
    with SingleTickerProviderStateMixin {
  static const Duration _revealDuration = Duration(milliseconds: 420);

  final GlobalKey _boundaryKey = GlobalKey();
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _revealDuration,
  )..addStatusListener(_onAnimationStatus);
  late final CurvedAnimation _curvedAnimation = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );

  ui.Image? _snapshot;
  Offset _origin = Offset.zero;
  double _maxRadius = 0;
  bool _isCapturing = false;

  void _onAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _clearSnapshot();
    }
  }

  void _clearSnapshot() {
    final old = _snapshot;
    if (old == null) return;
    if (mounted) {
      setState(() => _snapshot = null);
    } else {
      _snapshot = null;
    }
    old.dispose();
  }

  bool _effectiveIsDark(BuildContext context, ThemeMode mode) {
    switch (mode) {
      case ThemeMode.dark:
        return true;
      case ThemeMode.light:
        return false;
      case ThemeMode.system:
        final platformBrightness =
            MediaQuery.maybePlatformBrightnessOf(context) ??
            WidgetsBinding.instance.platformDispatcher.platformBrightness;
        return platformBrightness == Brightness.dark;
    }
  }

  Future<void> animateToTheme({
    required BuildContext callerContext,
    required ThemeController controller,
    required ThemeMode nextMode,
    Offset? origin,
  }) async {
    final currentDark = _effectiveIsDark(callerContext, controller.themeMode);
    final nextDark = _effectiveIsDark(callerContext, nextMode);
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(callerContext) ??
        WidgetsBinding
            .instance
            .platformDispatcher
            .accessibilityFeatures
            .disableAnimations;
    final isAutomatedTest =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');

    // Skip capture if visual brightness does not change, reduced motion is
    // enabled, or running inside headless widget tests where toImage stalls.
    if (nextDark == currentDark || disableAnimations || isAutomatedTest) {
      await controller.setThemeMode(nextMode);
      return;
    }

    if (_isCapturing) {
      await controller.setThemeMode(nextMode);
      return;
    }

    final boundaryObject = _boundaryKey.currentContext?.findRenderObject();
    if (boundaryObject is! RenderRepaintBoundary || !boundaryObject.hasSize) {
      await controller.setThemeMode(nextMode);
      return;
    }

    // Cancel any in-flight reveal cleanly before capturing the current frame.
    if (_controller.isAnimating || _snapshot != null) {
      _controller.stop();
      _snapshot?.dispose();
      setState(() => _snapshot = null);
    }

    _isCapturing = true;
    try {
      final dpr = callerContext.mounted
          ? View.of(callerContext).devicePixelRatio.clamp(1.0, 1.5)
          : 1.5;
      final size = boundaryObject.size;
      final resolvedOrigin = origin ??
          (callerContext.mounted ? ThemeRevealScope.centerOf(callerContext) : null) ??
          size.center(Offset.zero);
      final clampedOrigin = Offset(
        resolvedOrigin.dx.clamp(0.0, size.width),
        resolvedOrigin.dy.clamp(0.0, size.height),
      );
      final maxRadius = ThemeRevealScope.computeMaxRadius(size, clampedOrigin);

      final ui.Image image;
      if (!boundaryObject.debugNeedsPaint) {
        image = boundaryObject.toImageSync(pixelRatio: dpr);
      } else {
        image = await boundaryObject.toImage(pixelRatio: dpr);
      }
      if (!mounted) {
        image.dispose();
        return;
      }

      setState(() {
        _snapshot = image;
        _origin = clampedOrigin;
        _maxRadius = maxRadius;
      });
      _controller.value = 0.0;

      // Apply the new theme immediately underneath the old-theme snapshot.
      unawaited(controller.setThemeMode(nextMode));

      // Wait one frame so the newly themed tree paints underneath before
      // opening the circular reveal window.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _snapshot == null) return;
        _controller.forward(from: 0.0);
      });
    } catch (_) {
      _clearSnapshot();
      await controller.setThemeMode(nextMode);
    } finally {
      _isCapturing = false;
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_onAnimationStatus);
    _curvedAnimation.dispose();
    _controller.dispose();
    _snapshot?.dispose();
    _snapshot = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot;
    return _ThemeRevealInherited(
      state: this,
      child: Stack(
        alignment: Alignment.topLeft,
        textDirection: TextDirection.ltr,
        children: [
          RepaintBoundary(
            key: _boundaryKey,
            child: widget.child,
          ),
          if (snapshot != null)
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _CircularThemeRevealPainter(
                      snapshot: snapshot,
                      origin: _origin,
                      maxRadius: _maxRadius,
                      animation: _curvedAnimation,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ThemeRevealInherited extends InheritedWidget {
  final ThemeRevealScopeState state;

  const _ThemeRevealInherited({
    required this.state,
    required super.child,
  });

  @override
  bool updateShouldNotify(_ThemeRevealInherited oldWidget) => false;
}

class _CircularThemeRevealPainter extends CustomPainter {
  final ui.Image snapshot;
  final Offset origin;
  final double maxRadius;
  final Animation<double> animation;

  final Paint _imagePaint = Paint()..filterQuality = FilterQuality.low;
  final Path _clipPath = Path();

  _CircularThemeRevealPainter({
    required this.snapshot,
    required this.origin,
    required this.maxRadius,
    required this.animation,
  }) : super(repaint: animation);

  @override
  void paint(Canvas canvas, Size size) {
    final progress = animation.value.clamp(0.0, 1.0);
    if (progress >= 1.0) return;

    final holeRadius = maxRadius * progress;
    final fullRect = Offset.zero & size;

    canvas.save();
    if (holeRadius > 0) {
      ThemeRevealScope.populateRevealClipPath(
        _clipPath,
        size,
        origin,
        holeRadius,
      );
      canvas.clipPath(_clipPath);
    }

    final srcRect = Rect.fromLTWH(
      0,
      0,
      snapshot.width.toDouble(),
      snapshot.height.toDouble(),
    );
    canvas.drawImageRect(snapshot, srcRect, fullRect, _imagePaint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CircularThemeRevealPainter oldDelegate) {
    return oldDelegate.snapshot != snapshot ||
        oldDelegate.origin != origin ||
        oldDelegate.maxRadius != maxRadius;
  }
}
