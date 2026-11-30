import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/confirm_dialog.dart';
import '../data/pricing_repository.dart';
import '../data/revenuecat_service.dart';

/// Backend ma'lumoti kelmaguncha ko'rsatiladigan namunaviy rejalar.
const List<PricingPlan> kPreviewPlans = [
  PricingPlan(
    id: 'preview_free',
    slug: 'free',
    name: 'Bepul',
    description: 'Asosiy jamoa va kontent imkoniyatlari',
    priceMonthlyUzs: 0,
    priceYearlyUzs: 0,
    currency: 'UZS',
    features: [
      'Cheksiz postlar va fikrlar',
      'Shorts video lentasi',
      'Saqlangan postlar to\'plami',
    ],
    isCurrent: true,
  ),
  PricingPlan(
    id: 'preview_pro',
    slug: 'pro',
    name: 'Pro',
    description: 'Tez o\'sayotgan startaplar va mualliflar uchun',
    priceMonthlyUzs: 49000,
    priceYearlyUzs: 470000,
    currency: 'UZS',
    features: [
      'Tasdiqlangan nishon va tahlil',
      'Loyihalar uchun kengaytirilgan qamrov',
      'Ustuvor ko\'rib chiqish',
    ],
    isCurrent: false,
  ),
];

class PricingScreen extends StatefulWidget {
  final PricingRepository repository;
  final RevenueCatService? revenueCat;

  /// Signed-in user id. Required for Google Play purchases because RevenueCat
  /// identifies the customer by the same id the backend verifies.
  final String? userId;

  const PricingScreen({
    super.key,
    required this.repository,
    this.revenueCat,
    this.userId,
  });

  @override
  State<PricingScreen> createState() => _PricingScreenState();
}

class _PricingScreenState extends State<PricingScreen> {
  late final RevenueCatService _revenueCat =
      widget.revenueCat ?? RevenueCatService();
  String _billingCycle = 'monthly';
  PricingOverview? _overview;
  bool _isLoading = true;
  String? _error;
  String? _busySlug;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final data = await widget.repository.getOverview();
      if (!mounted) return;
      setState(() {
        _overview = data;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  /// Google Play siyosati: raqamli obunalar faqat Play Billing orqali sotiladi.
  /// Shuning uchun mobil xaridlar serverdagi RevenueCat kalitlari hamda
  /// ilovadagi Google SDK kaliti tayyor bo'lgandagina ochiladi.
  bool get _purchasesEnabled =>
      _revenueCat.isConfigured && (_overview?.googlePlayConfigured ?? false);

  bool get _usesGooglePlay => _purchasesEnabled && widget.userId != null;

  Future<void> _selectPlan(PricingPlan plan) async {
    if (!_purchasesEnabled || _busySlug != null) return;

    final price =
        _billingCycle == 'yearly' ? plan.priceYearlyUzs : plan.priceMonthlyUzs;
    if (price > 0) {
      if (!_usesGooglePlay) {
        _showMessage(
          "Xaridni yakunlash uchun hisobingizga kiring.",
          isError: true,
        );
        return;
      }
      await _purchaseWithGooglePlay(plan);
      return;
    }

    setState(() => _busySlug = plan.slug);
    try {
      final result = await widget.repository.checkout(
        planSlug: plan.slug,
        billingCycle: _billingCycle,
      );
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.message), behavior: SnackBarBehavior.floating),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), behavior: SnackBarBehavior.floating),
      );
    } finally {
      if (mounted) setState(() => _busySlug = null);
    }
  }

  Future<void> _purchaseWithGooglePlay(PricingPlan plan) async {
    final userId = widget.userId;
    if (userId == null) return;

    setState(() => _busySlug = plan.slug);
    try {
      final purchase = await _revenueCat.purchase(
        appUserId: userId,
        plan: plan,
        billingCycle: _billingCycle,
      );
      if (!purchase.active) {
        throw StateError(
          "To'lov tasdiqlanmadi. Qayta urinib ko'ring yoki xaridlarni tiklang.",
        );
      }

      final sync = await widget.repository.syncGooglePlay();
      if (!mounted) return;
      _showMessage(sync.message);
      await _load();
    } on StorePurchaseCancelled {
      // Foydalanuvchi Google Play oynasini yopdi — xato ko'rsatilmaydi.
    } catch (e) {
      if (!mounted) return;
      _showMessage(e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _busySlug = null);
    }
  }

  Future<void> _restorePurchases() async {
    final userId = widget.userId;
    if (userId == null) return;

    setState(() => _busySlug = 'restore');
    try {
      await _revenueCat.restore(appUserId: userId);
      final sync = await widget.repository.syncGooglePlay();
      if (!mounted) return;
      _showMessage(sync.message);
      await _load();
    } catch (e) {
      if (!mounted) return;
      _showMessage(e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _busySlug = null);
    }
  }

  void _showMessage(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: isError ? const TextStyle(color: Colors.white) : null,
        ),
        backgroundColor: isError ? AppColors.dangerSurface : null,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _cancelSub() async {
    if (_busySlug != null) return;
    final confirmed = await AppConfirmDialog.show(
      context,
      title: 'Obunani bekor qilish',
      message:
          'Avtomatik yangilanish to\'xtatiladi, lekin joriy davr oxirigacha Pro imkoniyatlaridan foydalanishingiz mumkin.',
      confirmLabel: 'Bekor qilish',
      isDanger: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _busySlug = 'cancel');
    try {
      await widget.repository.cancelSubscription();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Avtomatik yangilanish bekor qilindi'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), behavior: SnackBarBehavior.floating),
      );
    } finally {
      if (mounted) setState(() => _busySlug = null);
    }
  }

  String _formatUzs(int amount) {
    if (amount <= 0) return 'Bepul';
    final s = amount.toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(' ');
      buf.write(s[i]);
    }
    return '${buf.toString()} so\'m';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sub = _overview?.currentSubscription;
    final loadedPlans = _overview?.plans ?? const <PricingPlan>[];
    final plans = loadedPlans.isNotEmpty ? loadedPlans : kPreviewPlans;

    Widget content;
    if (_isLoading) {
      content = const Center(child: CircularProgressIndicator());
    } else if (_error != null && loadedPlans.isEmpty) {
      content = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              AppButton(text: 'Qayta urinish', onPressed: _load),
            ],
          ),
        ),
      );
    } else {
      content = ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          MediaQuery.paddingOf(context).bottom + 16,
        ),
        physics: const BouncingScrollPhysics(),
        children: [
          Center(
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'monthly', label: Text('Oylik')),
                ButtonSegment(value: 'yearly', label: Text('Yillik (-20%)')),
              ],
              selected: {_billingCycle},
              onSelectionChanged: (val) =>
                  setState(() => _billingCycle = val.first),
            ),
          ),
          const SizedBox(height: 16),
          if (sub != null)
            _SubscriptionBanner(
              sub: sub,
              isDark: isDark,
              busySlug: _busySlug,
              onCancel: _cancelSub,
            ),
          ...plans.map((plan) => _buildPlanCard(plan, isDark)),
          if (_usesGooglePlay)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 24),
              child: Column(
                children: [
                  AppButton(
                    text: 'Xaridlarni tiklash',
                    variant: ButtonVariant.secondary,
                    isFullWidth: true,
                    isLoading: _busySlug == 'restore',
                    onPressed:
                        _busySlug == null ? _restorePurchases : null,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    "To'lov Google Play orqali amalga oshiriladi. "
                    "Obuna hisobingizga bog'lanadi va boshqa qurilmalarda ham ishlaydi.",
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: isDark
                          ? AppColors.textMutedDark
                          : AppColors.textMutedLight,
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Tariflar va Obuna')),
      body: content,
    );
  }

  Widget _buildPlanCard(PricingPlan plan, bool isDark) {
    final price = _billingCycle == 'yearly' ? plan.priceYearlyUzs : plan.priceMonthlyUzs;
    final isPro = plan.slug == 'pro';
    final String actionLabel;
    if (plan.isCurrent) {
      actionLabel = 'Joriy reja';
    } else if (!_purchasesEnabled) {
      actionLabel = price <= 0 ? 'Bepul reja' : 'Tez orada';
    } else {
      actionLabel = price <= 0 ? 'Bepul rejaga o\'tish' : 'Rejani tanlash';
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isPro
            ? (isDark ? AppColors.surfaceDarkElevated : const Color(0xFF0F1419))
            : (isDark ? AppColors.surfaceDark : AppColors.surfaceLightElevated),
        borderRadius: BorderRadius.circular(AppTheme.radiusCard),
        border: isDark && !isPro
            ? Border.all(color: AppColors.borderDark)
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                plan.name,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: isPro ? Colors.white : null,
                ),
              ),
              if (plan.isCurrent)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.success.withAlpha(35),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'Faol',
                    style: TextStyle(
                      color: isDark
                          ? AppColors.success
                          : (isPro
                              ? AppColors.primaryLight
                              : AppColors.successTextLight),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            plan.description,
            style: TextStyle(
              fontSize: 12.5,
              color: isPro
                  ? Colors.white70
                  : (isDark ? AppColors.textMutedDark : AppColors.textMutedLight),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            '${_formatUzs(price)}${price > 0 ? (_billingCycle == 'yearly' ? ' / yil' : ' / oy') : ''}',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: isPro ? Colors.white : null,
            ),
          ),
          const SizedBox(height: 12),
          ...plan.features.map(
            (f) => Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  const Icon(Icons.check_rounded, size: 16, color: AppColors.success),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      f,
                      style: TextStyle(
                        fontSize: 13,
                        color: isPro ? Colors.white : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          AppButton(
            text: actionLabel,
            isFullWidth: true,
            isLoading: _busySlug == plan.slug,
            onPressed: (plan.isCurrent || !_purchasesEnabled || _busySlug != null)
                ? null
                : () => _selectPlan(plan),
          ),
        ],
      ),
    );
  }
}

class _SubscriptionBanner extends StatelessWidget {
  final SubscriptionStatus sub;
  final bool isDark;
  final String? busySlug;
  final VoidCallback onCancel;

  const _SubscriptionBanner({
    required this.sub,
    required this.isDark,
    required this.busySlug,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? AppColors.surfaceDark : AppColors.surfaceLightElevated,
        borderRadius: BorderRadius.circular(AppTheme.radiusCard),
        border: isDark ? Border.all(color: AppColors.borderDark) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Joriy obuna: ${sub.planName}',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'Amal qilish muddati: ${DateFormatter.formatShortDate(sub.currentPeriodEnd)}'
            '${sub.cancelAtPeriodEnd ? ' · Davr yakunida bekor qilinadi' : ''}',
            style: TextStyle(
              fontSize: 12.5,
              color: isDark ? AppColors.textMutedDark : AppColors.textMutedLight,
            ),
          ),
          if (!sub.cancelAtPeriodEnd && sub.planSlug != 'free') ...[
            const SizedBox(height: 10),
            AppButton(
              text: 'Obunani bekor qilish',
              variant: ButtonVariant.danger,
              size: ButtonSize.sm,
              isLoading: busySlug == 'cancel',
              onPressed: busySlug != null ? null : onCancel,
            ),
          ],
        ],
      ),
    );
  }
}
