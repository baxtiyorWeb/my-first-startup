import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/navigation/deep_link_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/brand_logo.dart';
import '../data/auth_controller.dart';

class LoginScreen extends StatefulWidget {
  final AuthController authController;
  final ValueNotifier<AppDeepLinkTarget?>? yulemdoCallbackListenable;

  const LoginScreen({
    super.key,
    required this.authController,
    this.yulemdoCallbackListenable,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  static const String _mobileClientId = String.fromEnvironment(
    'GOOGLE_MOBILE_CLIENT_ID',
    defaultValue:
        '124797949339-sfhangd5qc22jri9kafjosmp3po07sa9.apps.googleusercontent.com',
  );
  static const String _serverClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
    defaultValue:
        '124797949339-r53fjuo5vk9lvok2n4v268sm847sg3lb.apps.googleusercontent.com',
  );
  static bool _googleInitialized = false;

  bool _isLoading = false;
  bool _isYulemdoLoading = false;
  String? _errorText;
  YulemdoAuthConfig _yulemdoConfig = const YulemdoAuthConfig();
  late final Future<YulemdoAuthConfig> _providersFuture;
  String? _pendingYulemdoState;

  @override
  void initState() {
    super.initState();
    widget.yulemdoCallbackListenable?.addListener(_onYulemdoCallback);
    _providersFuture = _loadProviders();
    _consumeYulemdoCallbackIfReady();
  }

  @override
  void didUpdateWidget(covariant LoginScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.yulemdoCallbackListenable !=
        widget.yulemdoCallbackListenable) {
      oldWidget.yulemdoCallbackListenable?.removeListener(_onYulemdoCallback);
      widget.yulemdoCallbackListenable?.addListener(_onYulemdoCallback);
      _consumeYulemdoCallbackIfReady();
    }
  }

  @override
  void dispose() {
    widget.yulemdoCallbackListenable?.removeListener(_onYulemdoCallback);
    super.dispose();
  }

  Future<YulemdoAuthConfig> _loadProviders() async {
    final cfg = await widget.authController.fetchYulemdoConfig();
    if (mounted) {
      setState(() => _yulemdoConfig = cfg);
    }
    return cfg;
  }

  void _onYulemdoCallback() {
    _consumeYulemdoCallbackIfReady();
  }

  Future<void> _consumeYulemdoCallbackIfReady() async {
    final notifier = widget.yulemdoCallbackListenable;
    final target = notifier?.value;
    if (target == null || target.route != AppDeepLinkRoute.yulemdoCallback) {
      return;
    }
    notifier!.value = null;

    if (_pendingYulemdoState != null &&
        (target.state ?? '').isNotEmpty &&
        target.state != _pendingYulemdoState) {
      return;
    }
    _pendingYulemdoState = null;

    if (target.error != null && target.error!.isNotEmpty) {
      if (!mounted) return;
      setState(() {
        _isYulemdoLoading = false;
        _errorText = target.error == 'access_denied'
            ? 'Yulemdo orqali kirish bekor qilindi.'
            : 'Yulemdo orqali kirishda xatolik: ${target.error}';
      });
      return;
    }

    final code = target.code?.trim();
    if (code == null || code.isEmpty) return;

    if (mounted) {
      setState(() {
        _isYulemdoLoading = true;
        _errorText = null;
      });
    }

    final platform = defaultTargetPlatform == TargetPlatform.iOS
        ? 'ios'
        : 'android';
    final ok = await widget.authController.loginWithYulemdoCode(
      code,
      redirectUri: _yulemdoConfig.redirectUri,
      platform: platform,
    );
    if (!mounted) return;
    setState(() {
      _isYulemdoLoading = false;
      if (!ok) {
        _errorText =
            widget.authController.errorMessage ??
            'Yulemdo orqali kirishda xatolik yuz berdi.';
      }
    });
  }

  Future<void> _handleYulemdoSignIn() async {
    if (_isLoading || _isYulemdoLoading || !_yulemdoConfig.enabled) return;

    var activeConfig = _yulemdoConfig;
    if (!activeConfig.configured || (activeConfig.clientId?.trim().isEmpty ?? true)) {
      setState(() {
        _isYulemdoLoading = true;
        _errorText = null;
      });
      activeConfig = await _providersFuture;
      if (!mounted) return;
      if (!activeConfig.enabled) {
        setState(() => _isYulemdoLoading = false);
        return;
      }
    }

    final clientId = activeConfig.clientId?.trim() ?? '';
    if (!activeConfig.configured || clientId.isEmpty) {
      setState(() {
        _isYulemdoLoading = false;
        _errorText = 'Yulemdo orqali kirish serverda hali sozlanmagan.';
      });
      return;
    }

    final state = 'mobile_${DateTime.now().microsecondsSinceEpoch}';
    _pendingYulemdoState = state;
    setState(() {
      _isYulemdoLoading = true;
      _errorText = null;
    });

    try {
      final authorizeUri = Uri.parse(activeConfig.authorizeUrl).replace(
        queryParameters: {
          'client_id': clientId,
          'redirect_uri': activeConfig.redirectUri,
          'state': state,
        },
      );
      final opened = await launchUrl(
        authorizeUri,
        mode: LaunchMode.externalApplication,
      );
      if (!opened && mounted) {
        setState(() {
          _isYulemdoLoading = false;
          _errorText = 'Yulemdo oynasini brauzerda ochib bo‘lmadi.';
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isYulemdoLoading = false;
        _errorText = 'Yulemdo oynasini ochishda xatolik yuz berdi.';
      });
    }
  }

  Future<void> _handleGoogleSignIn() async {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      _errorText = null;
    });

    try {
      if (!_googleInitialized) {
        await GoogleSignIn.instance.initialize(
          clientId: _mobileClientId.isNotEmpty ? _mobileClientId : null,
          serverClientId: _serverClientId.isNotEmpty ? _serverClientId : null,
        );
        _googleInitialized = true;
      }

      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;

      if (idToken == null || idToken.isEmpty) {
        throw Exception('Google ID token olinmadi. Qaytadan urinib ko\'ring.');
      }

      final platform = defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
      final ok = await widget.authController.loginWithGoogleIdToken(
        idToken,
        platform: platform,
      );

      if (!ok && mounted) {
        setState(() {
          _errorText = widget.authController.errorMessage ?? 'Tizimga kirishda xatolik yuz berdi';
        });
      }
    } on GoogleSignInException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorText = e.code == GoogleSignInExceptionCode.canceled
            ? 'Google orqali kirish bekor qilindi.'
            : 'Google orqali kirishda xatolik yuz berdi. Qayta urinib ko\'ring.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorText = 'Google orqali kirishda xatolik yuz berdi. Qayta urinib ko\'ring.';
      });
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 400),
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: AppColors.cardSurface(isDark),
                borderRadius: BorderRadius.circular(AppTheme.radiusXl),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(
                    child: BrandLogo(size: 46, showText: true, showTagline: true),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    _yulemdoConfig.enabled
                        ? 'Tizimga kiring'
                        : 'Google orqali kiring',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _yulemdoConfig.enabled
                        ? 'Geters platformasiga Google yoki Yulemdo hisobingiz orqali kirishingiz mumkin.'
                        : 'Geters platformasiga faqat Google hisobingiz orqali ro\'yxatdan o\'tish va kirish mumkin.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.45,
                      color: isDark ? AppColors.textMutedDark : AppColors.textSecondaryLight,
                    ),
                  ),
                  const SizedBox(height: 24),

                  if (_errorText != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(
                        color: AppColors.dangerSurface.withAlpha(isDark ? 70 : 32),
                        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            size: 17,
                            color: AppColors.danger,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _errorText!,
                              style: const TextStyle(
                                color: AppColors.danger,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  AppButton(
                    text: 'Google orqali davom etish',
                    icon: Icons.g_mobiledata_rounded,
                    isLoading: _isLoading,
                    isFullWidth: true,
                    size: ButtonSize.lg,
                    onPressed: _handleGoogleSignIn,
                  ),
                  if (_yulemdoConfig.enabled) ...[
                    const SizedBox(height: 12),
                    AppButton(
                      text: 'Yulemdo orqali kirish',
                      icon: Icons.login_rounded,
                      variant: ButtonVariant.outline,
                      isLoading: _isYulemdoLoading,
                      isFullWidth: true,
                      size: ButtonSize.lg,
                      onPressed: _handleYulemdoSignIn,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
