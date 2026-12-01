import 'dart:convert';

import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../../notes/domain/note_model.dart';

/// Defensively renders `VisualElementModel` items (`equation`, `graph`, `diagram`)
/// so malformed LaTeX, JSON, or SVG never crashes the UI.
class VisualElementsSection extends StatelessWidget {
  const VisualElementsSection({
    super.key,
    required this.elements,
  });

  final List<VisualElementModel> elements;

  @override
  Widget build(BuildContext context) {
    if (elements.isEmpty) return const SizedBox.shrink();
    final sorted = elements.toList()
      ..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));

    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Visual Study Aids', style: theme.textTheme.titleMedium),
        const SizedBox(height: 10),
        for (final el in sorted) ...[
          _VisualElementCard(element: el),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _VisualElementCard extends StatelessWidget {
  const _VisualElementCard({required this.element});

  final VisualElementModel element;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildVisualContent(context),
            if (element.caption.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                element.caption,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildVisualContent(BuildContext context) {
    final type = element.type.trim().toLowerCase();
    final payload = element.payload.trim();
    if (payload.isEmpty) return const SizedBox.shrink();

    if (type == 'equation') {
      final cleanLatex = payload
          .replaceAll(RegExp(r'^\$\$|\$\$$'), '')
          .replaceAll(RegExp(r'^\$|\$$'), '')
          .trim();
      final theme = Theme.of(context);
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Math.tex(
          cleanLatex,
          textStyle: theme.textTheme.titleMedium?.copyWith(
            color: theme.colorScheme.onSurface,
          ),
          onErrorFallback: (_) => SelectableText(
            payload,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontFamily: 'monospace',
              color: theme.colorScheme.onSurface,
            ),
          ),
        ),
      );
    }

    if (type == 'diagram') {
      final isLikelySvg =
          payload.toLowerCase().contains('<svg') &&
          !payload.toLowerCase().contains('<script');
      if (isLikelySvg) {
        return ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 240),
          child: Center(
            child: SvgPicture.string(
              payload,
              fit: BoxFit.contain,
              placeholderBuilder: (_) => const SizedBox(
                height: 100,
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
          ),
        );
      }
      return SelectableText(
        payload,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurface,
            ),
      );
    }

    if (type == 'graph') {
      return _GraphCardContent(payload: payload);
    }

    return SelectableText(
      payload,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurface,
          ),
    );
  }
}

class _GraphCardContent extends StatelessWidget {
  const _GraphCardContent({required this.payload});

  final String payload;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map) {
        final rawPoints = decoded['data_points'] ?? decoded['dataPoints'];
        if (rawPoints is List && rawPoints.isNotEmpty) {
          final entries = <({String label, double value})>[];
          for (final p in rawPoints) {
            if (p is Map) {
              final label = (p['label'] ?? p['x'] ?? '').toString();
              final val = (p['value'] ?? p['y']) as num?;
              if (val != null) {
                entries.add((label: label, value: val.toDouble()));
              }
            }
          }
          if (entries.isNotEmpty) {
            final maxVal = entries
                .map((e) => e.value.abs())
                .reduce((a, b) => a > b ? a : b);
            final safeMax = maxVal == 0 ? 1.0 : maxVal;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (decoded['title'] != null) ...[
                  Text(
                    decoded['title'].toString(),
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                ],
                for (final e in entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                e.label,
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                            Text(
                              e.value.toStringAsFixed(
                                e.value == e.value.roundToDouble() ? 0 : 2,
                              ),
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: scheme.primary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: (e.value.abs() / safeMax).clamp(0.05, 1.0),
                            minHeight: 7,
                            backgroundColor: scheme.outlineVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          }
        }
      }
    } catch (_) {}

    return SelectableText(
      payload,
      style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
    );
  }
}
