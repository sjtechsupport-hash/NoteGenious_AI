import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../notes/domain/note_model.dart';
import '../../domain/study_models.dart';
import 'visual_elements_section.dart';

class SummaryTab extends StatefulWidget {
  const SummaryTab({
    super.key,
    required this.view,
    required this.onToggleActionItem,
    required this.onExportPdf,
  });

  final ResolvedStudyView view;
  final Future<void> Function(String actionItemId) onToggleActionItem;
  final VoidCallback onExportPdf;

  @override
  State<SummaryTab> createState() => _SummaryTabState();
}

class _SummaryTabState extends State<SummaryTab> {
  bool _showTranscript = false;

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Study Notes',
                style: theme.textTheme.titleMedium,
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: widget.onExportPdf,
              icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
              label: const Text('Export PDF'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (view.summaryMarkdown.trim().isNotEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: MarkdownBody(
                data: view.summaryMarkdown,
                selectable: true,
                styleSheet: buildNoteMarkdownStyle(context),
              ),
            ),
          ),
        if (view.visualElements.isNotEmpty) ...[
          const SizedBox(height: 16),
          VisualElementsSection(elements: view.visualElements),
        ],
        if (view.keyTakeaways.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Key Takeaways', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          for (final item in view.keyTakeaways)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.check_circle_outline_rounded,
                        size: 18,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(item, style: theme.textTheme.bodyMedium),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
        if (view.actionItems.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Action Items', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                for (var i = 0; i < view.actionItems.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  _ActionItemTile(
                    item: view.actionItems[i],
                    onToggle: () =>
                        widget.onToggleActionItem(view.actionItems[i].id),
                  ),
                ],
              ],
            ),
          ),
        ],
        if (view.rawTranscript.trim().isNotEmpty) ...[
          const SizedBox(height: 16),
          Card(
            child: Column(
              children: [
                ListTile(
                  title: const Text('Original Transcript / Source'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Copy transcript',
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: view.rawTranscript),
                          );
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Transcript copied'),
                              ),
                            );
                          }
                        },
                      ),
                      Icon(
                        _showTranscript
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                      ),
                    ],
                  ),
                  onTap: () =>
                      setState(() => _showTranscript = !_showTranscript),
                ),
                if (_showTranscript) ...[
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: SelectableText(
                      view.rawTranscript,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _ActionItemTile extends StatelessWidget {
  const _ActionItemTile({
    required this.item,
    required this.onToggle,
  });

  final ActionItemModel item;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final meta = [
      if (item.assignee != null && item.assignee!.isNotEmpty) item.assignee!,
      if (item.dueDate != null && item.dueDate!.isNotEmpty) item.dueDate!,
    ].join(' • ');

    return CheckboxListTile(
      value: item.completed,
      onChanged: (_) => onToggle(),
      controlAffinity: ListTileControlAffinity.leading,
      title: Text(
        item.text,
        style: theme.textTheme.bodyMedium?.copyWith(
          decoration: item.completed ? TextDecoration.lineThrough : null,
          color: item.completed ? scheme.onSurfaceVariant : null,
        ),
      ),
      subtitle: meta.isEmpty
          ? null
          : Text(
              meta,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
    );
  }
}

class CheatSheetTab extends StatelessWidget {
  const CheatSheetTab({
    super.key,
    required this.view,
    required this.onExportPdf,
  });

  final ResolvedStudyView view;
  final VoidCallback onExportPdf;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final sheet = view.cheatSheetMarkdown?.trim() ?? '';

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(Icons.school_outlined, color: scheme.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Last-Minute Exam Sheet',
                        style: theme.textTheme.titleSmall,
                      ),
                      Text(
                        'High-yield formulas, rules & exportable PDF',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                FilledButton.icon(
                  onPressed: onExportPdf,
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 17),
                  label: const Text('Export PDF'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (view.visualElements.isNotEmpty) ...[
          VisualElementsSection(elements: view.visualElements),
          const SizedBox(height: 10),
        ],
        if (sheet.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                'No separate cheat sheet was generated for this note.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          )
        else
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: MarkdownBody(
                data: sheet,
                selectable: true,
                styleSheet: buildNoteMarkdownStyle(context),
              ),
            ),
          ),
      ],
    );
  }
}

class TranscriptTab extends StatelessWidget {
  const TranscriptTab({super.key, required this.view});

  final ResolvedStudyView view;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final note = view.note;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Chip(
                      avatar: const Icon(Icons.folder_outlined, size: 16),
                      label: Text('Source: ${note.sourceType.label}'),
                    ),
                    Chip(
                      avatar: const Icon(Icons.language_rounded, size: 16),
                      label: Text(
                        'Detected: ${note.originalLanguageCode.isEmpty ? 'auto' : note.originalLanguageCode}',
                      ),
                    ),
                  ],
                ),
                if (note.sourceUrl != null && note.sourceUrl!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  InkWell(
                    onTap: () => launchUrl(
                      Uri.parse(note.sourceUrl!),
                      mode: LaunchMode.externalApplication,
                    ),
                    child: Text(
                      'URL: ${note.sourceUrl!}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.primary,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: Text(
                'Original Transcript',
                style: theme.textTheme.titleMedium,
              ),
            ),
            IconButton(
              tooltip: 'Copy transcript',
              icon: const Icon(Icons.copy_rounded, size: 19),
              onPressed: view.rawTranscript.trim().isEmpty
                  ? null
                  : () async {
                      await Clipboard.setData(
                        ClipboardData(text: view.rawTranscript),
                      );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Transcript copied')),
                        );
                      }
                    },
            ),
          ],
        ),
        const SizedBox(height: 6),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SelectableText(
              view.rawTranscript.trim().isEmpty
                  ? 'No transcript text available for this note.'
                  : view.rawTranscript,
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ),
      ],
    );
  }
}

MarkdownStyleSheet buildNoteMarkdownStyle(BuildContext context) {
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  final isDark = theme.brightness == Brightness.dark;
  final headingAccent = isDark ? const Color(0xFFA5B4FC) : scheme.primary;
  final codeBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
  final codeFg = isDark ? const Color(0xFFE2E8F0) : const Color(0xFF0F172A);

  return MarkdownStyleSheet(
    h1: theme.textTheme.titleLarge?.copyWith(
      color: headingAccent,
      fontWeight: FontWeight.w700,
    ),
    h2: theme.textTheme.titleMedium?.copyWith(
      color: headingAccent,
      fontWeight: FontWeight.w700,
    ),
    h3: theme.textTheme.titleSmall?.copyWith(
      color: scheme.onSurface,
      fontWeight: FontWeight.w700,
    ),
    h4: theme.textTheme.titleSmall?.copyWith(
      color: scheme.onSurface,
      fontWeight: FontWeight.w600,
    ),
    p: theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurface,
      height: 1.55,
    ),
    em: theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurface,
      fontStyle: FontStyle.italic,
      height: 1.55,
    ),
    strong: theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurface,
      fontWeight: FontWeight.w700,
    ),
    listBullet: theme.textTheme.bodyMedium?.copyWith(color: headingAccent),
    tableHead: theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurface,
      fontWeight: FontWeight.w700,
    ),
    tableBody: theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurface,
    ),
    blockquote: theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurface,
      fontSize: 14.5,
      height: 1.5,
    ),
    blockquotePadding: const EdgeInsets.all(12),
    blockquoteDecoration: BoxDecoration(
      color: isDark
          ? scheme.primary.withValues(alpha: 0.16)
          : scheme.primaryContainer.withValues(alpha: 0.45),
      borderRadius: BorderRadius.circular(10),
      border: Border(left: BorderSide(color: scheme.primary, width: 4)),
    ),
    code: theme.textTheme.bodySmall?.copyWith(
      fontFamily: 'monospace',
      color: codeFg,
      backgroundColor: codeBg,
    ),
    codeblockPadding: const EdgeInsets.all(12),
    codeblockDecoration: BoxDecoration(
      color: codeBg,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: scheme.outline),
    ),
  );
}
