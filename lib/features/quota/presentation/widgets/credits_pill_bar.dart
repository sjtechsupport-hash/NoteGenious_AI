import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/quota_status.dart';

/// Compact credits & plan status card displayed on Home and Settings.
class CreditsPillBar extends StatelessWidget {
  const CreditsPillBar({
    super.key,
    required this.quota,
    this.onTapUpgrade,
    this.onTapInfo,
    this.compact = false,
  });

  final QuotaStatus quota;
  final VoidCallback? onTapUpgrade;
  final VoidCallback? onTapInfo;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isPro = quota.isPro;
    final isLow = !isPro && quota.remainingMinutes <= 3;

    final badgeColor = isPro
        ? AppTheme.proAmber
        : isLow
            ? AppTheme.statusFailed
            : scheme.primary;

    final progress = quota.limitMinutes > 0
        ? (quota.remainingMinutes / quota.limitMinutes).clamp(0.0, 1.0)
        : 0.0;

    return Material(
      color: theme.cardTheme.color,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: scheme.outline),
      ),
      child: InkWell(
        onTap: onTapUpgrade,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 16,
            vertical: compact ? 12 : 14,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isPro ? Icons.workspace_premium : Icons.bolt_rounded,
                          size: 15,
                          color: badgeColor,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          isPro ? 'PRO' : 'FREE TRIAL',
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: badgeColor,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  if (!isPro && onTapUpgrade != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [
                            AppTheme.primaryIndigo,
                            AppTheme.primaryViolet,
                          ],
                        ),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Text(
                        'Upgrade',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Flexible(
                    child: Text(
                      '${quota.remainingMinutes} / ${quota.limitMinutes} credits left',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (onTapInfo != null) ...[
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'How credits work',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 28,
                        minHeight: 28,
                      ),
                      icon: Icon(
                        Icons.info_outline_rounded,
                        size: 17,
                        color: scheme.onSurfaceVariant,
                      ),
                      onPressed: onTapInfo,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 7,
                  backgroundColor: scheme.outlineVariant,
                  valueColor: AlwaysStoppedAnimation<Color>(badgeColor),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
