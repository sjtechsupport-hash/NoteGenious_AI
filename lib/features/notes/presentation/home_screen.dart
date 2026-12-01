import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../capture/presentation/create_note_sheet.dart';
import '../../paywall/presentation/paywall_screen.dart';
import '../../quota/domain/quota_status.dart';
import '../../quota/presentation/quota_notifier.dart';
import '../../quota/presentation/widgets/credit_info_sheet.dart';
import '../../study/data/note_pdf_exporter.dart';
import '../../study/domain/study_models.dart';
import '../../study/presentation/note_detail_screen.dart';
import '../data/notes_repository.dart';
import '../domain/note_model.dart';
import 'notes_controller.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _openPaywall() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const PaywallScreen()),
    );
  }

  void _openCreateNoteSheet() {
    CaptureCoordinator.openCreateNoteSheet(context, ref);
  }

  Future<void> _renameNote(NoteModel note) async {
    final controller = TextEditingController(text: note.title);
    final newTitle = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Note'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Enter note title'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();

    if (newTitle == null ||
        newTitle.trim().isEmpty ||
        newTitle.trim() == note.title ||
        !mounted) {
      return;
    }

    try {
      final updated = await ref
          .read(notesRepositoryProvider)
          .renameNoteTitle(note, newTitle.trim());
      await ref.read(notesControllerProvider.notifier).upsertLocalNote(updated);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not rename note: $e')),
        );
      }
    }
  }

  Future<void> _exportNotePdf(NoteModel note) async {
    try {
      await NotePdfExporter.exportAndShare(ResolvedStudyView.fromNote(note));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('PDF export failed: $e')),
        );
      }
    }
  }

  Future<void> _confirmDelete(NoteModel note) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete note?'),
        content: Text(
          'This will permanently delete "${note.title}" and its uploaded media.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.statusFailed,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    try {
      await ref.read(notesControllerProvider.notifier).deleteNote(note);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Note deleted')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not delete note: $e')),
        );
      }
    }
  }

  Future<void> _refreshAll() async {
    await Future.wait([
      ref.read(notesControllerProvider.notifier).refresh(),
      ref.read(quotaNotifierProvider.notifier).refreshQuota(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final quotaAsync = ref.watch(quotaNotifierProvider);
    final filter = ref.watch(notesFilterProvider);
    final notesAsync = ref.watch(filteredNotesProvider);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final quota = quotaAsync.asData?.value ?? QuotaStatus.defaultFree();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Library'),
        actions: [
          IconButton(
            tooltip: 'Sync credits & library',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _refreshAll,
          ),
        ],
      ),
      floatingActionButton: DecoratedBox(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [AppTheme.primaryIndigo, AppTheme.primaryViolet],
          ),
          borderRadius: BorderRadius.circular(999),
          boxShadow: [
            BoxShadow(
              color: AppTheme.primaryIndigo.withValues(alpha: 0.35),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: FloatingActionButton.extended(
          elevation: 0,
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          onPressed: _openCreateNoteSheet,
          icon: const Icon(Icons.add_rounded),
          label: const Text(
            'New Note',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _refreshAll,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _SlimQuotaStrip(
                      quota: quota,
                      onTapInfo: () => showCreditInfoSheet(context, quota),
                      onTapUpgrade: _openPaywall,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _searchController,
                      onChanged: (v) =>
                          ref.read(notesFilterProvider.notifier).setQuery(v),
                      decoration: InputDecoration(
                        hintText: 'Search your notes...',
                        prefixIcon: const Icon(Icons.search_rounded),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(999),
                          borderSide: BorderSide(color: scheme.outline),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(999),
                          borderSide: BorderSide(color: scheme.outline),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(999),
                          borderSide:
                              BorderSide(color: scheme.primary, width: 1.5),
                        ),
                        suffixIcon: filter.query.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.close_rounded),
                                onPressed: () {
                                  _searchController.clear();
                                  ref
                                      .read(notesFilterProvider.notifier)
                                      .setQuery('');
                                },
                              )
                            : null,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        label: const Text('All'),
                        selected: filter.sourceType == null,
                        onSelected: (_) => ref
                            .read(notesFilterProvider.notifier)
                            .setSourceType(null),
                      ),
                    ),
                    for (final type in NoteSourceType.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: FilterChip(
                          avatar: Icon(
                            _sourceIcon(type),
                            size: 16,
                            color: filter.sourceType == type
                                ? Colors.white
                                : _sourceAccent(type),
                          ),
                          label: Text(type.label),
                          selected: filter.sourceType == type,
                          onSelected: (_) => ref
                              .read(notesFilterProvider.notifier)
                              .setSourceType(type),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 10)),
            notesAsync.when(
              loading: () => const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (err, _) => SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.cloud_off_rounded,
                          size: 48,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Unable to load notes',
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          err.toString(),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 16),
                        FilledButton.tonal(
                          onPressed: _refreshAll,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              data: (notes) {
                if (notes.isEmpty) {
                  return SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(18),
                              decoration: BoxDecoration(
                                color: scheme.primaryContainer
                                    .withValues(alpha: 0.4),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.note_add_outlined,
                                size: 42,
                                color: scheme.primary,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              filter.query.isNotEmpty ||
                                      filter.sourceType != null
                                  ? 'No matching notes'
                                  : 'Your study library is empty',
                              style: theme.textTheme.titleMedium,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              filter.query.isNotEmpty ||
                                      filter.sourceType != null
                                  ? 'Try clearing your search or filter chips.'
                                  : 'Capture a lecture, YouTube link, PDF, photo, or text to build your first AI study pack.',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            if (filter.query.isEmpty &&
                                filter.sourceType == null) ...[
                              const SizedBox(height: 18),
                              FilledButton.icon(
                                onPressed: _openCreateNoteSheet,
                                icon: const Icon(Icons.add_rounded),
                                label: const Text('Create First Note'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  );
                }

                return SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
                  sliver: SliverList.separated(
                    itemCount: notes.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final note = notes[index];
                      return _NoteCard(
                        note: note,
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => NoteDetailScreen(note: note),
                            ),
                          );
                        },
                        onRetry: note.status == NoteStatus.failed
                            ? () => CaptureCoordinator.retryNote(
                                context,
                                ref,
                                note,
                              )
                            : null,
                        onRename: () => _renameNote(note),
                        onExportPdf: () => _exportNotePdf(note),
                        onDelete: () => _confirmDelete(note),
                      );
                    },
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _SlimQuotaStrip extends StatelessWidget {
  const _SlimQuotaStrip({
    required this.quota,
    required this.onTapInfo,
    required this.onTapUpgrade,
  });

  final QuotaStatus quota;
  final VoidCallback onTapInfo;
  final VoidCallback onTapUpgrade;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isPro = quota.isPro;
    final isLow = !isPro && quota.remainingMinutes <= 3;

    final accentColor = isPro
        ? AppTheme.proAmber
        : isLow
            ? AppTheme.statusFailed
            : scheme.primary;

    final progress = quota.limitMinutes > 0
        ? (quota.remainingMinutes / quota.limitMinutes).clamp(0.0, 1.0)
        : 0.0;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: theme.cardTheme.color,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outline),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Icon(Icons.bolt_rounded, size: 16, color: accentColor),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  '${quota.remainingMinutes} / ${quota.limitMinutes} credits left',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 2),
              IconButton(
                tooltip: 'How credits work',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                icon: Icon(
                  Icons.info_outline_rounded,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
                onPressed: onTapInfo,
              ),
              const Spacer(),
              if (!isPro)
                InkWell(
                  onTap: onTapUpgrade,
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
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
                        fontWeight: FontWeight.w700,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 4,
              backgroundColor: scheme.outlineVariant,
              valueColor: AlwaysStoppedAnimation<Color>(accentColor),
            ),
          ),
        ],
      ),
    );
  }
}

class _NoteCard extends StatelessWidget {
  const _NoteCard({
    required this.note,
    required this.onTap,
    required this.onRename,
    required this.onExportPdf,
    required this.onDelete,
    this.onRetry,
  });

  final NoteModel note;
  final VoidCallback onTap;
  final VoidCallback onRename;
  final VoidCallback onExportPdf;
  final VoidCallback onDelete;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dateText = DateFormat.MMMd().format(note.createdAt.toLocal());
    final accent = _sourceAccent(note.sourceType);

    final statusColor = switch (note.status) {
      NoteStatus.ready => AppTheme.statusReady,
      NoteStatus.processing => AppTheme.statusProcessing,
      NoteStatus.failed => AppTheme.statusFailed,
    };

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 10, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  _sourceIcon(note.sourceType),
                  color: accent,
                  size: 21,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            note.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        PopupMenuButton<String>(
                          tooltip: 'Note actions',
                          padding: EdgeInsets.zero,
                          icon: Icon(
                            Icons.more_vert_rounded,
                            size: 20,
                            color: scheme.onSurfaceVariant,
                          ),
                          onSelected: (value) {
                            switch (value) {
                              case 'rename':
                                onRename();
                              case 'pdf':
                                onExportPdf();
                              case 'delete':
                                onDelete();
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                              value: 'rename',
                              child: Row(
                                children: [
                                  Icon(Icons.edit_outlined, size: 18),
                                  SizedBox(width: 10),
                                  Text('Rename'),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: 'pdf',
                              child: Row(
                                children: [
                                  Icon(Icons.picture_as_pdf_outlined, size: 18),
                                  SizedBox(width: 10),
                                  Text('Export PDF'),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.delete_outline_rounded,
                                    size: 18,
                                    color: AppTheme.statusFailed,
                                  ),
                                  SizedBox(width: 10),
                                  Text(
                                    'Delete',
                                    style:
                                        TextStyle(color: AppTheme.statusFailed),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    if (note.summaryMarkdown.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        note.summaryMarkdown
                            .replaceAll(RegExp(r'[#*`>\-_]'), ' ')
                            .replaceAll(RegExp(r'\s+'), ' ')
                            .trim(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          height: 1.35,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            note.sourceType.label,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: accent,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          dateText,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        if (note.durationSeconds > 0)
                          _MetaPill(
                            label: _formatDuration(note.durationSeconds),
                          ),
                        if (note.flashcards.isNotEmpty)
                          _MetaPill(label: '${note.flashcards.length} cards'),
                        if (note.quizQuestions.isNotEmpty)
                          _MetaPill(
                            label: '${note.quizQuestions.length} quiz',
                          ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            note.status.label,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: statusColor,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (onRetry != null)
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 6),
                            ),
                            onPressed: onRetry,
                            icon: const Icon(Icons.refresh_rounded, size: 15),
                            label: const Text('Retry'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: scheme.onSurfaceVariant,
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

Color _sourceAccent(NoteSourceType type) => switch (type) {
      NoteSourceType.audio => AppTheme.primaryViolet,
      NoteSourceType.youtube => const Color(0xFFEF4444),
      NoteSourceType.pdf => const Color(0xFF3B82F6),
      NoteSourceType.image => AppTheme.accentTeal,
      NoteSourceType.text || NoteSourceType.topic => AppTheme.proAmber,
    };

IconData _sourceIcon(NoteSourceType type) => switch (type) {
      NoteSourceType.audio => Icons.mic_rounded,
      NoteSourceType.pdf => Icons.picture_as_pdf_rounded,
      NoteSourceType.image => Icons.photo_camera_rounded,
      NoteSourceType.youtube => Icons.play_arrow_rounded,
      NoteSourceType.text => Icons.notes_rounded,
      NoteSourceType.topic => Icons.lightbulb_outline_rounded,
    };

String _formatDuration(int seconds) {
  final mins = seconds ~/ 60;
  final secs = seconds % 60;
  if (mins == 0) return '${secs}s';
  return '${mins}m ${secs}s';
}
