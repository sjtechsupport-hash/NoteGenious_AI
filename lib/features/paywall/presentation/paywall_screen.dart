import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../quota/data/entitlement_service.dart';
import '../../quota/presentation/quota_notifier.dart';

class PaywallScreen extends ConsumerStatefulWidget {
  const PaywallScreen({super.key});

  @override
  ConsumerState<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends ConsumerState<PaywallScreen> {
  Offerings? _offerings;
  bool _loadingOfferings = true;
  bool _processing = false;
  int _selectedPackageIndex = 0;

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
        _selectedPackageIndex = 0;
        _loadingOfferings = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingOfferings = false);
    }
  }

  List<Package> _sortedPackages() {
    final raw =
        (_offerings?.current?.availablePackages ?? const <Package>[]).toList();
    raw.sort((a, b) {
      final aAnnual = a.packageType == PackageType.annual ? 0 : 1;
      final bAnnual = b.packageType == PackageType.annual ? 0 : 1;
      return aAnnual.compareTo(bAnnual);
    });
    return raw;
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

  void _onPrimaryCtaPressed(List<Package> packages) {
    if (packages.isNotEmpty) {
      final safeIndex = _selectedPackageIndex.clamp(0, packages.length - 1);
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
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: const Text('NoteGenius Pro'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [AppTheme.primaryIndigo, AppTheme.primaryViolet],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.primaryIndigo.withValues(alpha: 0.35),
                        blurRadius: 20,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.workspace_premium_rounded,
                    color: Colors.white,
                    size: 30,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Unlock NoteGenius Pro',
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Turn PDFs, YouTube lectures, photos & audio into visual notes, 1-page exam cheat sheets & AI podcasts.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),
              if (_loadingOfferings)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 36),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (packages.isNotEmpty) ...[
                for (var i = 0; i < packages.length; i++)
                  _LivePackageCard(
                    package: packages[i],
                    selected: i == _selectedPackageIndex,
                    showBestValue:
                        packages[i].packageType == PackageType.annual &&
                            packages.length > 1,
                    onTap: () => setState(() => _selectedPackageIndex = i),
                  ),
                const SizedBox(height: 8),
                _BenefitsCard(benefits: _benefits, isDark: isDark),
              ] else ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF131832)
                        : scheme.primaryContainer.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: scheme.primary.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 20,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Preview pricing shown. Google Play billing is activating soon.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _processing ? null : _loadOfferings,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _PreviewProAnnualCard(benefits: _benefits, isDark: isDark),
              ],
              const SizedBox(height: 20),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppTheme.primaryIndigo, AppTheme.primaryViolet],
                  ),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: AppTheme.primaryIndigo.withValues(alpha: 0.35),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    minimumSize: const Size.fromHeight(54),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed: (_processing || _loadingOfferings)
                      ? null
                      : () => _onPrimaryCtaPressed(packages),
                  child: _processing
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          'Start NoteGenius Pro',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: TextButton.icon(
                  onPressed: _processing ? null : _restorePurchases,
                  icon: Icon(
                    Icons.history_rounded,
                    size: 18,
                    color: scheme.primary,
                  ),
                  label: Text(
                    'Restore Purchases',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Auto-renews unless cancelled 24h before period ends.\nCancel anytime in Play Store.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LivePackageCard extends StatelessWidget {
  const _LivePackageCard({
    required this.package,
    required this.selected,
    required this.showBestValue,
    required this.onTap,
  });

  final Package package;
  final bool selected;
  final bool showBestValue;
  final VoidCallback onTap;

  String _planLabel() {
    switch (package.packageType) {
      case PackageType.annual:
        return 'Pro Annual';
      case PackageType.monthly:
        return 'Pro Monthly';
      default:
        return package.storeProduct.title;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: theme.cardTheme.color,
            borderRadius: BorderRadius.circular(20),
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
                    if (showBestValue) ...[
                      const _BestValueBadge(),
                      const SizedBox(height: 8),
                    ],
                    Text(
                      _planLabel(),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      package.storeProduct.priceString,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (package.storeProduct.description.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        package.storeProduct.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              _RadioIndicator(selected: selected),
            ],
          ),
        ),
      ),
    );
  }
}

class _PreviewProAnnualCard extends StatelessWidget {
  const _PreviewProAnnualCard({
    required this.benefits,
    required this.isDark,
  });

  final List<String> benefits;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF131826) : scheme.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: AppTheme.primaryIndigo.withValues(alpha: 0.8),
          width: 1.8,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const _BestValueBadge(),
              const Spacer(),
              const _RadioIndicator(selected: true),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Pro Annual',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '₹1,999/year',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 14),
          Divider(color: scheme.outline),
          const SizedBox(height: 12),
          for (final item in benefits) _BenefitLine(text: item),
        ],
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
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF131826) : theme.cardTheme.color,
        borderRadius: BorderRadius.circular(20),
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

class _BestValueBadge extends StatelessWidget {
  const _BestValueBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppTheme.primaryIndigo, AppTheme.accentTeal],
        ),
        borderRadius: BorderRadius.circular(999),
      ),
      child: const Text(
        'BEST VALUE • SAVE 33%',
        style: TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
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
      width: 24,
      height: 24,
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
                width: 12,
                height: 12,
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
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(
              Icons.check_circle_rounded,
              size: 18,
              color: AppTheme.statusReady,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
