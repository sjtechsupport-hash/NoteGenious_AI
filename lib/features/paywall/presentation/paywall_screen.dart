import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
  String? _offeringsNotice;

  @override
  void initState() {
    super.initState();
    _loadOfferings();
  }

  Future<void> _loadOfferings() async {
    setState(() {
      _loadingOfferings = true;
      _offeringsNotice = null;
    });

    try {
      final offerings =
          await ref.read(entitlementServiceProvider).getOfferings();
      if (!mounted) return;
      setState(() {
        _offerings = offerings;
        _loadingOfferings = false;
        if (offerings.current == null ||
            offerings.current!.availablePackages.isEmpty) {
          _offeringsNotice =
              'No active Google Play subscription packages are available in this build.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingOfferings = false;
        _offeringsNotice =
            'Play Billing offerings unavailable right now. You can still restore an existing purchase.';
      });
    }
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final packages = _offerings?.current?.availablePackages ?? const <Package>[];

    return Scaffold(
      appBar: AppBar(title: const Text('Upgrade to Pro')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppTheme.primaryIndigo, AppTheme.primaryViolet],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    'NOTEGENIUS PRO',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Unlock Unlimited Study Superpowers',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Get 300 monthly AI credits, AI Revision Podcasts, and unlimited multilingual note translations.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: Colors.white.withValues(alpha: 0.9),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const _FeatureRow(
            icon: Icons.bolt_rounded,
            title: '300 AI Credits / Month',
            subtitle: 'Transcribe long lectures, PDFs, YouTube, and images',
          ),
          const _FeatureRow(
            icon: Icons.headphones_rounded,
            title: 'AI Revision Podcasts',
            subtitle: 'Generate spoken audio revision episodes in any language',
          ),
          const _FeatureRow(
            icon: Icons.translate_rounded,
            title: 'Unlimited Translations',
            subtitle: 'Translate into 15+ languages with fresh re-runs',
          ),
          const _FeatureRow(
            icon: Icons.chat_bubble_outline_rounded,
            title: 'Grounded AI Note Chat',
            subtitle: 'Ask questions and get answers cited from your notes',
          ),
          const SizedBox(height: 20),
          if (_loadingOfferings)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(),
              ),
            )
          else if (packages.isNotEmpty)
            for (final pkg in packages)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Card(
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    title: Text(
                      pkg.storeProduct.title,
                      style: theme.textTheme.titleMedium,
                    ),
                    subtitle: Text(
                      pkg.storeProduct.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    trailing: FilledButton(
                      onPressed:
                          _processing ? null : () => _purchasePackage(pkg),
                      child: Text(pkg.storeProduct.priceString),
                    ),
                  ),
                ),
              )
          else
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Icon(
                      Icons.storefront_outlined,
                      size: 36,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _offeringsNotice ??
                          'Subscription plans are unavailable right now.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: _processing ? null : _loadOfferings,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Retry Loading Plans'),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: _processing ? null : _restorePurchases,
            child: _processing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Restore Purchases'),
          ),
        ],
      ),
    );
  }
}

class _FeatureRow extends StatelessWidget {
  const _FeatureRow({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: scheme.primary),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
