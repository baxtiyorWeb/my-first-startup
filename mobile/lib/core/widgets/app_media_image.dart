import 'dart:io';
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../theme/app_colors.dart';

/// Memory-conscious media renderer computing bounded decode dimensions
/// (`ResizeImagePolicy.fit` clamped with device pixel ratio) to avoid OOM jank.
class AppMediaImage extends StatelessWidget {
  static const int _defaultMaxDecodeDim = 1280;

  static bool _isBunnyMediaHost(String host) {
    final lower = host.toLowerCase();
    return lower == 'b-cdn.net' ||
        lower.endsWith('.b-cdn.net') ||
        lower == 'bunnycdn.com' ||
        lower.endsWith('.bunnycdn.com') ||
        lower == 'mediadelivery.net' ||
        lower.endsWith('.mediadelivery.net');
  }

  /// HTTP headers required by Bunny Stream / CDN Pull Zones when referrer
  /// protection is enabled on `geters.uz`.
  static Map<String, String> networkHeadersForUri(Uri? uri) {
    if (uri == null || !_isBunnyMediaHost(uri.host)) {
      return const <String, String>{};
    }
    return const <String, String>{'Referer': 'https://www.geters.uz/'};
  }

  final String source;
  final BoxFit fit;
  final double? width;
  final double? height;
  final Color? errorColor;
  final int? maxCacheWidth;
  final FilterQuality filterQuality;

  const AppMediaImage({
    super.key,
    required this.source,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.errorColor,
    this.maxCacheWidth,
    this.filterQuality = FilterQuality.medium,
  });

  bool get _isNetwork =>
      source.startsWith('http://') || source.startsWith('https://');

  int get _cap => (maxCacheWidth ?? _defaultMaxDecodeDim).clamp(128, 1600);

  int? _resolveCacheDim(double? logicalSize, double dpr) {
    if (logicalSize == null || !logicalSize.isFinite || logicalSize <= 0) {
      return null;
    }
    return (logicalSize * dpr).round().clamp(128, _cap);
  }

  static double? _finitePositive(double? value) =>
      value != null && value.isFinite && value > 0 ? value : null;

  (int, int) _resolveFitBounds(double? logicalW, double? logicalH, double dpr) {
    final cap = _cap;
    final targetW = _resolveCacheDim(logicalW, dpr);
    final targetH = _resolveCacheDim(logicalH, dpr);

    if (targetW == null && targetH == null) {
      return (cap, cap);
    }
    if (fit == BoxFit.contain) {
      return (targetW ?? cap, targetH ?? cap);
    }
    if (targetW != null && targetH != null) {
      // For BoxFit.cover, allow enough room on the orthogonal axis (up to ~1.8x)
      // so landscape/portrait mismatches stay sharp without blowing RAM on extreme ratios.
      final fitW = math.max(targetW, (targetH * 1.8).round()).clamp(128, cap);
      final fitH = math.max(targetH, (targetW * 1.8).round()).clamp(128, cap);
      return (fitW, fitH);
    }
    return (targetW ?? cap, targetH ?? cap);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
    final placeholderColor =
        isDark ? AppColors.surfaceDarkElevated : AppColors.surfaceLightElevated;

    final fallback = ColoredBox(
      color: placeholderColor,
      child: Center(
        child: Icon(
          Icons.broken_image_outlined,
          color: errorColor ??
              (isDark ? AppColors.textMutedDark : AppColors.textMutedLight),
          size: 30,
        ),
      ),
    );

    if (source.trim().isEmpty) {
      return SizedBox(
        width: _finitePositive(width),
        height: _finitePositive(height),
        child: fallback,
      );
    }

    final explicitW = _finitePositive(width);
    final explicitH = _finitePositive(height);

    if (explicitW != null && explicitH != null) {
      return _buildImage(
        logicalW: explicitW,
        logicalH: explicitH,
        dpr: dpr,
        placeholderColor: placeholderColor,
        fallback: fallback,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final targetW = explicitW ??
            (constraints.hasBoundedWidth && constraints.maxWidth > 0
                ? constraints.maxWidth
                : null);
        final targetH = explicitH ??
            (constraints.hasBoundedHeight && constraints.maxHeight > 0
                ? constraints.maxHeight
                : null);
        return _buildImage(
          logicalW: targetW,
          logicalH: targetH,
          dpr: dpr,
          placeholderColor: placeholderColor,
          fallback: fallback,
        );
      },
    );
  }

  Widget _buildImage({
    required double? logicalW,
    required double? logicalH,
    required double dpr,
    required Color placeholderColor,
    required Widget fallback,
  }) {
    final (fitW, fitH) = _resolveFitBounds(logicalW, logicalH, dpr);
    final headers = _isNetwork ? networkHeadersForUri(Uri.tryParse(source)) : const <String, String>{};
    final ImageProvider baseProvider = _isNetwork
        ? NetworkImage(source, headers: headers.isEmpty ? null : headers)
        : FileImage(File(source));
    final resizedProvider = ResizeImage(
      baseProvider,
      width: fitW,
      height: fitH,
      policy: ResizeImagePolicy.fit,
    );

    return Image(
      image: resizedProvider,
      width: width,
      height: height,
      fit: fit,
      filterQuality: filterQuality,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => fallback,
      frameBuilder: _isNetwork
          ? (context, child, frame, wasSynchronouslyLoaded) {
              if (wasSynchronouslyLoaded || frame != null) return child;
              return ColoredBox(color: placeholderColor, child: child);
            }
          : null,
    );
  }
}
