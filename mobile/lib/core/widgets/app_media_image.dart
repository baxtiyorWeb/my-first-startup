import 'dart:io';
import 'package:material_ui/material_ui.dart';
import '../theme/app_colors.dart';

/// Memory-conscious media renderer computing bounded decode dimensions
/// (`cacheWidth`/`cacheHeight`) from device pixel ratio to avoid OOM jank.
class AppMediaImage extends StatelessWidget {
  static const int _maxContainDecodeWidth = 2048;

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

  int? _resolveCacheDim(double? logicalSize, double dpr) {
    if (logicalSize == null || !logicalSize.isFinite || logicalSize <= 0) {
      return null;
    }
    final cap = maxCacheWidth ?? _maxContainDecodeWidth;
    return (logicalSize * dpr).round().clamp(128, cap);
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

    if (_isNetwork) {
      final knownW = _resolveCacheDim(width, dpr);
      final knownH = knownW == null ? _resolveCacheDim(height, dpr) : null;
      if (knownW != null || (fit == BoxFit.contain && knownH != null)) {
        return _buildNetworkImage(
          cacheW: fit == BoxFit.contain
              ? (knownW ?? maxCacheWidth ?? _maxContainDecodeWidth)
              : knownW,
          cacheH: knownW == null ? knownH : null,
          placeholderColor: placeholderColor,
          fallback: fallback,
        );
      }
      return LayoutBuilder(
        builder: (context, constraints) {
          final targetW = width ??
              (constraints.hasBoundedWidth ? constraints.maxWidth : null);
          final targetH = height ??
              (constraints.hasBoundedHeight ? constraints.maxHeight : null);
          final resolvedW = _resolveCacheDim(targetW, dpr);
          final resolvedH =
              resolvedW == null ? _resolveCacheDim(targetH, dpr) : null;
          return _buildNetworkImage(
            cacheW: fit == BoxFit.contain
                ? (resolvedW ?? maxCacheWidth ?? _maxContainDecodeWidth)
                : (resolvedW ?? (resolvedH == null ? 960 : null)),
            cacheH: resolvedW == null ? resolvedH : null,
            placeholderColor: placeholderColor,
            fallback: fallback,
          );
        },
      );
    }

    final fileCacheW = _resolveCacheDim(width, dpr);
    final fileCacheH =
        fileCacheW == null ? _resolveCacheDim(height, dpr) : null;
    return Image.file(
      File(source),
      width: width,
      height: height,
      fit: fit,
      cacheWidth: fit == BoxFit.contain
          ? (fileCacheW ?? maxCacheWidth ?? _maxContainDecodeWidth)
          : (fileCacheW ?? (fileCacheH == null ? 1440 : null)),
      cacheHeight: fit == BoxFit.contain || fileCacheW != null ? null : fileCacheH,
      filterQuality: filterQuality,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => fallback,
    );
  }

  Widget _buildNetworkImage({
    int? cacheW,
    int? cacheH,
    required Color placeholderColor,
    required Widget fallback,
  }) {
    return Image.network(
      source,
      width: width,
      height: height,
      fit: fit,
      cacheWidth: cacheW,
      cacheHeight: cacheH,
      filterQuality: filterQuality,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => fallback,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded || frame != null) return child;
        return ColoredBox(color: placeholderColor, child: child);
      },
    );
  }
}
