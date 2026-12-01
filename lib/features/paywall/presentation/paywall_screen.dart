import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../quota/data/entitlement_service.dart';
import '../../quota/presentation/quota_notifier.dart';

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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Purchase not completed: $e')),
      );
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
        SnackBar(content: Text('Restore failed: $e')),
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

  String _selectedPlanSummary(List<Package> packages) {
    if (packages.isNotEmpty) {
      final pkg = packages[_selectedIndex.clamp(0, packages.length - 1)];
      final price = pkg.storeProduct.priceString;
      if (pkg.packageType == PackageType.monthly) {
        return 'Monthly Pro: $price billed every month — No yearly commitment';
      }
      return 'Annual Pro: $price billed yearly — Best value (Save 33%)';
    }
    if (_selectedIndex == _PlanKind.monthly.index) {
      return 'Monthly Pro: ₹249 billed every month — No yearly commitment';
    }
    return 'Annual Pro: ₹1,999 billed yearly (~₹167/mo) — Save ₹989 vs monthly';
  }

  void _onPrimaryCtaPressed(List<Package> packages) {
    if (packages.isNotEmpty) {
      final safeIndex = _selectedIndex.clamp(0, packages.length - 1);
      _purchasePackage(packages[safeIndex]);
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
                  _BenefitsCard(benefits: _benefits, isDark: isDark),
                  const SizedBox(height: 12),
                  if (_loadingOfferings)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (packages.isNotEmpty) ...[
                    for (var i = 0; i < packages.length; i++)
                      _PlanOptionCard(
                        title: packages[i].packageType == PackageType.annual
                            ? 'Pro Annual'
                            : packages[i].packageType == PackageType.monthly
                                ? 'Pro Monthly'
                                : packages[i].storeProduct.title,
                        price: packages[i].storeProduct.priceString,
                        subtitle: packages[i].packageType == PackageType.annual
                            ? 'Billed yearly • Best value'
                            : 'Flexible monthly billing • Cancel anytime',
                        badgeText: packages[i].packageType == PackageType.annual
                            ? 'BEST VALUE • SAVE 33%'
                            : 'FLEXIBLE',
                        isHighlightBadge:
                            packages[i].packageType == PackageType.annual,
                        selected: i == _selectedIndex,
                        isDark: isDark,
                        onTap: () => setState(() => _selectedIndex = i),
                      ),
                  ] else ...[
                    _PlanOptionCard(
                      title: 'Pro Annual',
                      price: '₹1,999/year',
                      subtitle: '~₹167/mo • Save ₹989/year (33% off)',
                      badgeText: 'BEST VALUE • SAVE 33%',
                      isHighlightBadge: true,
                      selected: _selectedIndex == _PlanKind.annual.index,
                      isDark: isDark,
                      onTap: () => setState(
                        () => _selectedIndex = _PlanKind.annual.index,
                      ),
                    ),
                    _PlanOptionCard(
                      title: 'Pro Monthly',
                      price: '₹249/month',
                      subtitle: 'Flexible monthly billing • Cancel anytime',
                      badgeText: 'FLEXIBLE',
                      isHighlightBadge: false,
                      selected: _selectedIndex == _PlanKind.monthly.index,
                      isDark: isDark,
                      onTap: () => setState(
                        () => _selectedIndex = _PlanKind.monthly.index,
                      ),
                    ),
                    const SizedBox(height: 2),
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
            summaryText: _selectedPlanSummary(packages),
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

class _StickyPaywallFooter extends StatelessWidget {
  const _StickyPaywallFooter({
    required this.summaryText,
    required this.ctaLabel,
    required this.processing,
    required this.loadingOfferings,
    required this.onPrimaryPressed,
    required this.onRestorePressed,
  });

  final String summaryText;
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
              Text(
                summaryText,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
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
              const SizedBox(height: 6),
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

class _PlanOptionCard extends StatelessWidget {
  const _PlanOptionCard({
    required this.title,
    required this.price,
    required this.subtitle,
    required this.badgeText,
    required this.isHighlightBadge,
    required this.selected,
    required this.isDark,
    required this.onTap,
  });

  final String title;
  final String price;
  final String subtitle;
  final String? badgeText;
  final bool isHighlightBadge;
  final bool selected;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          decoration: BoxDecoration(
            color: selected
                ? (isDark
                    ? const Color(0xFF151C34)
                    : scheme.primaryContainer.withValues(alpha: 0.32))
                : (theme.cardTheme.color ?? scheme.surface),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? scheme.primary : scheme.outline,
              width: selected ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (badgeText != null) ...[
                      _PlanBadge(
                        label: badgeText!,
                        highlighted: isHighlightBadge,
                      ),
                      const SizedBox(height: 6),
                    ],
                    Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                price,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 10),
              _RadioIndicator(selected: selected),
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
  });

  final List<String> benefits;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF131826) : theme.cardTheme.color,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final item in benefits) _BenefitLine(text: item),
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

class _RadioIndicator extends StatelessWidget {
  const _RadioIndicator({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? scheme.primary : scheme.outline,
          width: 2,
        ),
      ),
      child: selected
          ? Center(
              child: Container(
                width: 11,
                height: 11,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: scheme.primary,
                ),
              ),
            )
          : null,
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
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(
              Icons.check_circle_rounded,
              size: 16,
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
