import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/user_error_message.dart';
import '../../quota/data/entitlement_service.dart';
import '../../quota/domain/quota_status.dart';
import '../../quota/presentation/quota_notifier.dart';
import '../../quota/presentation/widgets/credit_info_sheet.dart';

enum _PlanKind { annual, monthly }

class PaywallScreen extends ConsumerStatefulWidget {
  const PaywallScreen({super.key});

  @override
  ConsumerState<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends ConsumerState<PaywallScreen> {
  Offerings? _offerings;
  bool _loadingOfferings = true;
  bool _processing = false;
  int _selectedIndex = 0; // 0 = Annual (default), 1 = Monthly

  static const _benefits = <String>[
    '300 AI Credits / month (20× Free)',
    'PDFs, YouTube, Photos, Audio & Text',
    'Visual Notes (Equations, Graphs & Diagrams)',
    '1-Page Exam Cheat Sheets & AI Podcasts',
    '100+ Language Translation & Offline Access',
  ];

  @override
  void initState() {
    super.initState();
    _loadOfferings();
  }

  Future<void> _loadOfferings() async {
    setState(() => _loadingOfferings = true);
    try {
      final offerings =
          await ref.read(entitlementServiceProvider).getOfferings();
      if (!mounted) return;
      setState(() {
        _offerings = offerings;
        _selectedIndex = 0;
        _loadingOfferings = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingOfferings = false);
    }
  }

  /// Maps distinct Annual and Monthly packages cleanly so they never collapse
  /// to the same store product.
  List<Package> _sortedPackages() {
    final raw =
        (_offerings?.current?.availablePackages ?? const <Package>[]).toList();
    if (raw.isEmpty) return const [];

    Package? annual;
    Package? monthly;
    final others = <Package>[];

    for (final pkg in raw) {
      if (pkg.packageType == PackageType.annual && annual == null) {
        annual = pkg;
      } else if (pkg.packageType == PackageType.monthly && monthly == null) {
        monthly = pkg;
      } else {
        others.add(pkg);
      }
    }

    return [
      ?annual,
      ?monthly,
      ...others,
    ];
  }

  Future<void> _purchasePackage(Package package) async {
    setState(() => _processing = true);
    try {
      final updated =
          await ref.read(entitlementServiceProvider).purchasePackage(package);
      ref.read(quotaNotifierProvider.notifier).setQuota(updated);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            updated.isPro
                ? 'Welcome to NoteGenius Pro!'
                : 'Purchase synced (${updated.subscriptionStatus}).',
          ),
        ),
      );
      if (updated.isPro) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (!mounted) return;
      final msg = friendlyErrorMessageOrNull(
        e,
        fallback: 'Purchase could not be completed. Please try again.',
      );
      if (msg != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg)),
        );
      }
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  Future<void> _restorePurchases() async {
    setState(() => _processing = true);
    try {
      final updated =
          await ref.read(quotaNotifierProvider.notifier).restorePurchases();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            updated.isPro
                ? 'Pro subscription restored!'
                : 'No active Pro subscription found (${updated.remainingMinutes}/${updated.limitMinutes} credits).',
          ),
        ),
      );
      if (updated.isPro) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(
              e,
              fallback: 'Restore failed. Please try again.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  bool _isMonthlySelected(List<Package> packages) {
    if (packages.isNotEmpty) {
      final pkg = packages[_selectedIndex.clamp(0, packages.length - 1)];
      return pkg.packageType == PackageType.monthly;
    }
    return _selectedIndex == _PlanKind.monthly.index;
  }

  String _ctaLabel(List<Package> packages) {
    return _isMonthlySelected(packages)
        ? 'Start Monthly Pro'
        : 'Start Annual Pro';
  }

  Package? _selectedLivePackage(List<Package> packages) {
    if (packages.isEmpty) return null;
    if (_selectedIndex == _PlanKind.annual.index) {
      for (final p in packages) {
        if (p.packageType == PackageType.annual) return p;
      }
      return packages.first;
    }
    for (final p in packages) {
      if (p.packageType == PackageType.monthly) return p;
    }
    return packages.last;
  }

  void _onPrimaryCtaPressed(List<Package> packages) {
    final pkg = _selectedLivePackage(packages);
    if (pkg != null) {
      _purchasePackage(pkg);
      return;
    }
    _loadOfferings();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Google Play billing is activating soon. Try Retry or Restore Purchases.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final packages = _sortedPackages();
    final quota = ref.watch(quotaNotifierProvider).asData?.value ??
        QuotaStatus.defaultFree();

    final isAnnual = !_isMonthlySelected(packages);
    final selectedPkg = _selectedLivePackage(packages);
    final priceText = selectedPkg != null
        ? selectedPkg.storeProduct.priceString
        : (isAnnual ? '₹1,999/year' : '₹249/month');

    return Scaffold(
      appBar: AppBar(
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: const Text('NoteGenius Pro'),
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [
                              AppTheme.primaryIndigo,
                              AppTheme.primaryViolet,
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: [
                            BoxShadow(
                              color:
                                  AppTheme.primaryIndigo.withValues(alpha: 0.3),
                              blurRadius: 16,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.workspace_premium_rounded,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Unlock NoteGenius Pro',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Turn lectures, PDFs, photos & YouTube into visual notes, exam cheat sheets & AI podcasts.',
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 14),
                  _PlanSegmentSwitch(
                    isAnnual: isAnnual,
                    onSelectAnnual: () =>
                        setState(() => _selectedIndex = _PlanKind.annual.index),
                    onSelectMonthly: () => setState(
                      () => _selectedIndex = _PlanKind.monthly.index,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (_loadingOfferings)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 28),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0, 0.04),
                            end: Offset.zero,
                          ).animate(anim),
                          child: child,
                        ),
                      ),
                      child: _PlanHighlightCard(
                        key: ValueKey(isAnnual ? 'annual' : 'monthly'),
                        isAnnual: isAnnual,
                        priceText: priceText,
                        isDark: isDark,
                      ),
                    ),
                  const SizedBox(height: 12),
                  _BenefitsCard(
                    benefits: _benefits,
                    isDark: isDark,
                    onTapWhatIsCredit: () => showCreditInfoSheet(context, quota),
                  ),
                  if (!_loadingOfferings && packages.isEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF131832)
                            : scheme.primaryContainer.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            size: 16,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Preview pricing shown • Play Billing pending',
                              softWrap: true,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          TextButton(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 8),
                              minimumSize: const Size(0, 30),
                            ),
                            onPressed: _processing ? null : _loadOfferings,
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          _StickyPaywallFooter(
            ctaLabel: _ctaLabel(packages),
            processing: _processing,
            loadingOfferings: _loadingOfferings,
            onPrimaryPressed: () => _onPrimaryCtaPressed(packages),
            onRestorePressed: _restorePurchases,
          ),
        ],
      ),
    );
  }
}

class _PlanSegmentSwitch extends StatelessWidget {
  const _PlanSegmentSwitch({
    required this.isAnnual,
    required this.onSelectAnnual,
    required this.onSelectMonthly,
  });

  final bool isAnnual;
  final VoidCallback onSelectAnnual;
  final VoidCallback onSelectMonthly;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: isDark
            ? AppTheme.darkSurfaceElevated
            : AppTheme.lightSurfaceElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outline),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onSelectAnnual,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  gradient: isAnnual
                      ? const LinearGradient(
                          colors: [
                            AppTheme.primaryIndigo,
                            AppTheme.primaryViolet,
                          ],
                        )
                      : null,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Annual • Save 33%',
                    maxLines: 1,
                    softWrap: false,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: isAnnual ? Colors.white : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onSelectMonthly,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  gradient: !isAnnual
                      ? const LinearGradient(
                          colors: [
                            AppTheme.primaryIndigo,
                            AppTheme.primaryViolet,
                          ],
                        )
                      : null,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Monthly',
                    maxLines: 1,
                    softWrap: false,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: !isAnnual ? Colors.white : scheme.onSurfaceVariant,
                    ),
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

class _PlanHighlightCard extends StatelessWidget {
  const _PlanHighlightCard({
    super.key,
    required this.isAnnual,
    required this.priceText,
    required this.isDark,
  });

  final bool isAnnual;
  final String priceText;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isAnnual
            ? (isDark
                ? const Color(0xFF151C34)
                : scheme.primaryContainer.withValues(alpha: 0.34))
            : (theme.cardTheme.color ?? scheme.surface),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isAnnual ? scheme.primary : scheme.outline,
          width: isAnnual ? 2 : 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: _PlanBadge(
                    label: isAnnual ? 'BEST VALUE • SAVE 33%' : 'FLEXIBLE PLAN',
                    highlighted: isAnnual,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                isAnnual ? 'Pro Annual' : 'Pro Monthly',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            priceText,
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            isAnnual
                ? '~₹167/month • Save ₹989/year (4 months free)'
                : 'Flexible monthly billing • Zero yearly lock-in',
            style: theme.textTheme.bodySmall?.copyWith(
              color: isAnnual ? scheme.primary : scheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                Icons.bolt_rounded,
                size: 16,
                color: isAnnual ? AppTheme.proAmber : scheme.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isAnnual
                      ? '3,600 AI Credits/year (300/month)'
                      : '300 AI Credits/month (20x Free)',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            isAnnual
                ? 'Billed yearly • Cancel anytime'
                : 'Billed monthly • Cancel anytime',
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _StickyPaywallFooter extends StatelessWidget {
  const _StickyPaywallFooter({
    required this.ctaLabel,
    required this.processing,
    required this.loadingOfferings,
    required this.onPrimaryPressed,
    required this.onRestorePressed,
  });

  final String ctaLabel;
  final bool processing;
  final bool loadingOfferings;
  final VoidCallback onPrimaryPressed;
  final VoidCallback onRestorePressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        border: Border(
          top: BorderSide(color: scheme.outline.withValues(alpha: 0.7)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppTheme.primaryIndigo, AppTheme.primaryViolet],
                  ),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: AppTheme.primaryIndigo.withValues(alpha: 0.35),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed:
                      (processing || loadingOfferings) ? null : onPrimaryPressed,
                  child: processing
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          ctaLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                    ),
                    onPressed: processing ? null : onRestorePressed,
                    icon: Icon(
                      Icons.history_rounded,
                      size: 16,
                      color: scheme.primary,
                    ),
                    label: Text(
                      'Restore Purchases',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              Text(
                'Auto-renews unless cancelled 24h before renewal • Manage anytime in Google Play',
                maxLines: 2,
                softWrap: true,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BenefitsCard extends StatelessWidget {
  const _BenefitsCard({
    required this.benefits,
    required this.isDark,
    required this.onTapWhatIsCredit,
  });

  final List<String> benefits;
  final bool isDark;
  final VoidCallback onTapWhatIsCredit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF131826) : theme.cardTheme.color,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Pro Includes',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: onTapWhatIsCredit,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 14,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'What is 1 credit?',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final item in benefits) _BenefitLine(text: item),
          const SizedBox(height: 2),
          Text(
            '300 credits ≈ 5 hrs audio, 150 PDFs/videos, or 300 photos/chats',
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _PlanBadge extends StatelessWidget {
  const _PlanBadge({
    required this.label,
    required this.highlighted,
  });

  final String label;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        gradient: highlighted
            ? const LinearGradient(
                colors: [AppTheme.primaryIndigo, AppTheme.accentTeal],
              )
            : null,
        color: highlighted ? null : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        maxLines: 1,
        softWrap: false,
        style: TextStyle(
          color: highlighted ? Colors.white : scheme.onSurfaceVariant,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

class _BenefitLine extends StatelessWidget {
  const _BenefitLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(
              Icons.check_circle_rounded,
              size: 15,
              color: AppTheme.statusReady,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
