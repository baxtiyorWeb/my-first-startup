import 'package:material_ui/material_ui.dart';
import 'app_media_image.dart';

class MediaLightbox extends StatefulWidget {
  final List<String> urls;
  final int initialIndex;

  const MediaLightbox({
    super.key,
    required this.urls,
    this.initialIndex = 0,
  });

  static Future<void> show(
    BuildContext context, {
    required List<String> urls,
    int initialIndex = 0,
  }) {
    if (urls.isEmpty) return Future.value();
    final safeIndex = initialIndex.clamp(0, urls.length - 1);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Navigator.of(context).push(
      PageRouteBuilder(
        opaque: true,
        transitionDuration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 200),
        reverseTransitionDuration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 180),
        pageBuilder: (_, _, _) => MediaLightbox(
          urls: urls,
          initialIndex: safeIndex,
        ),
        transitionsBuilder: (_, animation, _, child) {
          if (reduceMotion) return child;
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.92, end: 1.0).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  @override
  State<MediaLightbox> createState() => _MediaLightboxState();
}

class _MediaLightboxState extends State<MediaLightbox> {
  late final PageController _pageController;
  final TransformationController _transformController =
      TransformationController();
  late int _currentIndex;
  bool _isZoomed = false;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.urls.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, widget.urls.length - 1);
    _pageController = PageController(initialPage: _currentIndex);
  }

  @override
  void dispose() {
    _transformController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  void _syncZoomState() {
    final zoomed = _transformController.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed != _isZoomed && mounted) {
      setState(() => _isZoomed = zoomed);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close_rounded, size: 24),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: widget.urls.length > 1
            ? Text(
                '${_currentIndex + 1} / ${widget.urls.length}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              )
            : null,
        centerTitle: true,
      ),
      body: PageView.builder(
        controller: _pageController,
        physics: _isZoomed
            ? const NeverScrollableScrollPhysics()
            : const BouncingScrollPhysics(),
        itemCount: widget.urls.length,
        onPageChanged: (idx) {
          _transformController.value = Matrix4.identity();
          setState(() {
            _currentIndex = idx;
            _isZoomed = false;
          });
        },
        itemBuilder: (context, index) {
          return InteractiveViewer(
            transformationController:
                index == _currentIndex ? _transformController : null,
            minScale: 0.8,
            maxScale: 4.0,
            onInteractionUpdate: (_) => _syncZoomState(),
            onInteractionEnd: (_) => _syncZoomState(),
            child: Center(
              child: AppMediaImage(
                source: widget.urls[index],
                fit: BoxFit.contain,
                maxCacheWidth: 1440,
                errorColor: Colors.white54,
              ),
            ),
          );
        },
      ),
    );
  }
}
