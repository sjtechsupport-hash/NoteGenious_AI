import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../paywall/presentation/paywall_screen.dart';
import '../../quota/domain/quota_status.dart';
import '../../quota/presentation/quota_notifier.dart';
import '../../quota/presentation/widgets/credits_pill_bar.dart';
import '../domain/note_model.dart';
import 'note_detail_placeholder_screen.dart';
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
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final scheme = theme.colorScheme;
        final options = <({IconData icon, String title, String subtitle})>[
          (
            icon: Icons.mic_rounded,
            title: 'Record Audio',
            subtitle: 'Background-safe lecture & meeting recorder (.m4a)',
          ),
          (
            icon: Icons.picture_as_pdf_outlined,
            title: 'Upload PDF',
            subtitle: 'Extract notes & cheat sheets from PDFs up to 15 MB',
          ),
          (
            icon: Icons.image_outlined,
            title: 'Scan Image / Whiteboard',
            subtitle: 'OCR & synthesize slides or handwritten notes',
          ),
          (
            icon: Icons.play_circle_outline_rounded,
            title: 'YouTube Video',
            subtitle: 'Paste any YouTube link to generate study notes',
          ),
          (
            icon: Icons.notes_rounded,
            title: 'Paste Text or Topic',
            subtitle: 'Instant structured notes from text or a study topic',
          ),
        ];

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Create Study Note', style: theme.textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(
                  'Capture flows will be wired in Phase 2.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                for (final opt in options)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(color: scheme.outline),
                      ),
                      leading: CircleAvatar(
                        backgroundColor: scheme.primaryContainer,
                        child: Icon(opt.icon, color: scheme.primary),
                      ),
                      title: Text(opt.title),
                      subtitle: Text(
                        opt.subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      trailing: const Chip(
                        label: Text('Phase 2'),
                        visualDensity: VisualDensity.compact,
                      ),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              '${opt.title} will be enabled in Phase 2.',
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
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
        title: const Text('NoteGenius AI'),
        actions: [
          IconButton(
            tooltip: 'Sync credits',
            icon: const Icon(Icons.sync_rounded),
            onPressed: _refreshAll,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openCreateNoteSheet,
        icon: const Icon(Icons.add_rounded),
        label: const Text('New Note'),
      ),
      body: RefreshIndicator(
        onRefresh: _refreshAll,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CreditsPillBar(
                      quota: quota,
                      onTapUpgrade: _openPaywall,
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _searchController,
                      onChanged: (v) =>
                          ref.read(notesFilterProvider.notifier).setQuery(v),
                      decoration: InputDecoration(
                        hintText: 'Search notes, transcripts, summaries...',
                        prefixIcon: const Icon(Icons.search_rounded),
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
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 38,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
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
                  ],
                ),
              ),
            ),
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
                                  : 'Tap "New Note" to record audio or upload study materials.',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }

                return SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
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
                              builder: (_) =>
                                  NoteDetailPlaceholderScreen(note: note),
                            ),
                          );
                        },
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

class _NoteCard extends StatelessWidget {
  const _NoteCard({
    required this.note,
    required this.onTap,
    required this.onDelete,
  });

  final NoteModel note;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dateText = DateFormat.MMMd().format(note.createdAt.toLocal());

    final statusColor = switch (note.status) {
      NoteStatus.ready => AppTheme.statusReady,
      NoteStatus.processing => AppTheme.statusProcessing,
      NoteStatus.failed => AppTheme.statusFailed,
    };

    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  _sourceIcon(note.sourceType),
                  color: scheme.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            note.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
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
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (note.summaryMarkdown.trim().isNotEmpty)
                      Text(
                        note.summaryMarkdown
                            .replaceAll(RegExp(r'[#*`>\-_]'), ' ')
                            .replaceAll(RegExp(r'\s+'), ' ')
                            .trim(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Text(
                          note.sourceType.label,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          ' • $dateText',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        if (note.durationSeconds > 0)
                          Text(
                            ' • ${_formatDuration(note.durationSeconds)}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        const Spacer(),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          tooltip: 'Delete note',
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            size: 19,
                            color: scheme.onSurfaceVariant,
                          ),
                          onPressed: onDelete,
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

IconData _sourceIcon(NoteSourceType type) => switch (type) {
      NoteSourceType.audio => Icons.mic_rounded,
      NoteSourceType.pdf => Icons.picture_as_pdf_outlined,
      NoteSourceType.image => Icons.image_outlined,
      NoteSourceType.youtube => Icons.play_circle_outline_rounded,
      NoteSourceType.text => Icons.notes_rounded,
      NoteSourceType.topic => Icons.lightbulb_outline_rounded,
    };

String _formatDuration(int seconds) {
  final mins = seconds ~/ 60;
  final secs = seconds % 60;
  if (mins == 0) return '${secs}s';
  return '${mins}m ${secs}s';
}
