import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/quota_status.dart';

/// Displays a scannable modal bottom sheet explaining exact backend credit costs.
Future<void> showCreditInfoSheet(
  BuildContext context,
  QuotaStatus quota,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _CreditInfoSheetContent(quota: quota),
  );
}

class _CreditInfoSheetContent extends StatelessWidget {
  const _CreditInfoSheetContent({required this.quota});

  final QuotaStatus quota;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.bolt_rounded,
                    color: scheme.primary,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'How AI Credits Work',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${quota.remainingMinutes}/${quota.limitMinutes} left',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _CreditTierRow(
              badge: '1 Credit',
              badgeColor: AppTheme.primaryIndigo,
              description:
                  '1 min of Audio recording/upload, OR 1 Photo scan, OR 1 Paste Text / Topic note, OR 1 AI Chat question.',
              isDark: isDark,
            ),
            const SizedBox(height: 10),
            _CreditTierRow(
              badge: '2 Credits',
              badgeColor: AppTheme.primaryViolet,
              description:
                  '1 PDF document, OR 1 YouTube video, OR 1 AI Podcast (Pro).',
              isDark: isDark,
            ),
            const SizedBox(height: 10),
            _CreditTierRow(
              badge: 'Free (0 Credits)',
              badgeColor: AppTheme.statusReady,
              description:
                  'Translations (Free: up to 3 languages/note · Pro: Unlimited languages), Flashcards, Quiz & PDF Export.',
              isDark: isDark,
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF131826)
                    : scheme.surfaceContainerHighest.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: scheme.outline),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.workspace_premium_rounded,
                    size: 18,
                    color: AppTheme.proAmber,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Plans: Free Trial includes 15 one-time credits · NoteGenius Pro includes 300 credits/month (~5 hrs of lectures or 150 PDFs/videos every month).',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurface,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Got it'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CreditTierRow extends StatelessWidget {
  const _CreditTierRow({
    required this.badge,
    required this.badgeColor,
    required this.description,
    required this.isDark,
  });

  final String badge;
  final Color badgeColor;
  final String description;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurfaceElevated : theme.cardTheme.color,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: badgeColor.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              badge,
              style: theme.textTheme.labelSmall?.copyWith(
                color: badgeColor,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            description,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurface,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}
