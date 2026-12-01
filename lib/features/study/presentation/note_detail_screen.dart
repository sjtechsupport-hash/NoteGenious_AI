import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/user_error_message.dart';
import '../../capture/data/note_creation_service.dart';
import '../../capture/domain/target_language.dart';
import '../../notes/data/notes_repository.dart';
import '../../notes/domain/note_model.dart';
import '../../notes/presentation/notes_controller.dart';
import '../../paywall/presentation/paywall_screen.dart';
import '../../quota/domain/quota_status.dart';
import '../../quota/presentation/quota_notifier.dart';
import '../data/note_pdf_exporter.dart';
import '../data/note_translation_service.dart';
import '../domain/study_models.dart';
import 'widgets/flashcards_tab.dart';
import 'widgets/note_chat_tab.dart';
import 'widgets/podcast_tab.dart';
import 'widgets/quiz_tab.dart';
import 'widgets/summary_and_cheat_sheet_tabs.dart';

class NoteDetailScreen extends ConsumerStatefulWidget {
  const NoteDetailScreen({
    super.key,
    required this.note,
  });

  final NoteModel note;

  @override
  ConsumerState<NoteDetailScreen> createState() => _NoteDetailScreenState();
}

class _NoteDetailScreenState extends ConsumerState<NoteDetailScreen> {
  late NoteModel _note;
  String? _activeLangCode; // null == Original
  int _selectedTab = 0;
  bool _translating = false;
  bool _exportingPdf = false;
  bool _retrying = false;
  Timer? _processingPollTimer;

  @override
  void initState() {
    super.initState();
    _note = widget.note;
    if (_note.status == NoteStatus.processing) {
      _startProcessingPoll();
    }
  }

  @override
  void dispose() {
    _processingPollTimer?.cancel();
    super.dispose();
  }

  void _startProcessingPoll() {
    _processingPollTimer?.cancel();
    var ticks = 0;
    _processingPollTimer =
        Timer.periodic(const Duration(seconds: 4), (timer) async {
      ticks++;
      if (!mounted || ticks > 15) {
        timer.cancel();
        return;
      }
      try {
        final repo = ref.read(notesRepositoryProvider);
        final rows = await repo.supabase
            .from('notes')
            .select()
            .eq('id', _note.id)
            .eq('user_id', _note.userId)
            .maybeSingle();
        if (rows != null && mounted) {
          final updated = NoteModel.fromJson(Map<String, dynamic>.from(rows));
          if (updated.status != NoteStatus.processing) {
            timer.cancel();
            setState(() => _note = updated);
            await ref.read(notesControllerProvider.notifier).upsertLocalNote(updated);
          }
        }
      } catch (_) {}
    });
  }

  Future<void> _renameNote() async {
    final newTitle = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(initialTitle: _note.title),
    );
    if (newTitle == null ||
        newTitle.trim().isEmpty ||
        newTitle.trim() == _note.title) {
      return;
    }

    try {
      final updated = await ref
          .read(notesRepositoryProvider)
          .renameNoteTitle(_note, newTitle);
      if (!mounted) return;
      setState(() => _note = updated);
      await ref.read(notesControllerProvider.notifier).upsertLocalNote(updated);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              friendlyErrorMessage(
                e,
                fallback: 'Could not rename note. Please try again.',
              ),
            ),
          ),
        );
      }
    }
  }

  Future<void> _toggleActionItem(String actionItemId) async {
    final updatedItems = _note.actionItems.map((item) {
      if (item.id != actionItemId) return item;
      return ActionItemModel(
        id: item.id,
        text: item.text,
        assignee: item.assignee,
        dueDate: item.dueDate,
        completed: !item.completed,
      );
    }).toList();

    final prev = _note;
    setState(() => _note = _note.copyWith(actionItems: updatedItems));
    try {
      final saved = await ref
          .read(notesRepositoryProvider)
          .updateActionItems(prev, updatedItems);
      if (!mounted) return;
      setState(() => _note = saved);
      await ref.read(notesControllerProvider.notifier).upsertLocalNote(saved);
    } catch (e) {
      if (mounted) {
        setState(() => _note = prev);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              friendlyErrorMessage(
                e,
                fallback: 'Failed saving checklist state. Please try again.',
              ),
            ),
          ),
        );
      }
    }
  }

  Future<void> _openTranslateSheet() async {
    final quota = ref.read(quotaNotifierProvider).asData?.value ??
        QuotaStatus.defaultFree();
    final languages = TargetLanguageOption.all
        .where((l) => l.code != 'Auto')
        .toList();

    final choice = await showModalBottomSheet<({String? langCode, bool refresh})>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final scheme = theme.colorScheme;
        return DraggableScrollableSheet(
          initialChildSize: 0.72,
          maxChildSize: 0.9,
          minChildSize: 0.45,
          expand: false,
          builder: (_, scrollController) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Translate Note',
                      style: theme.textTheme.titleLarge,
                    ),
                    Text(
                      quota.isPro
                          ? 'Pro: Unlimited languages • 0 AI credits'
                          : 'Free: Up to 3 languages per note • 0 AI credits',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  children: [
                    ListTile(
                      leading: const Icon(Icons.restore_rounded),
                      title: const Text('Original'),
                      subtitle: Text('Detected / ${_note.targetLanguage}'),
                      trailing: _activeLangCode == null
                          ? Icon(Icons.check_circle_rounded, color: scheme.primary)
                          : null,
                      onTap: () => Navigator.of(ctx)
                          .pop((langCode: null, refresh: false)),
                    ),
                    const Divider(height: 1),
                    for (final lang in languages)
                      Builder(
                        builder: (_) {
                          final cached =
                              NoteTranslationService.findCachedTranslation(
                                    _note,
                                    lang.code,
                                  ) !=
                                  null;
                          final isActive = _activeLangCode?.toLowerCase() ==
                              lang.code.toLowerCase();
                          return ListTile(
                            title: Text(lang.label),
                            subtitle: Text(lang.nativeLabel),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (cached)
                                  const Chip(
                                    label: Text('Cached'),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                if (cached && quota.isPro)
                                  IconButton(
                                    tooltip: 'Refresh translation',
                                    icon: const Icon(Icons.refresh_rounded, size: 18),
                                    onPressed: () => Navigator.of(ctx).pop(
                                      (langCode: lang.code, refresh: true),
                                    ),
                                  ),
                                if (isActive)
                                  Icon(
                                    Icons.check_circle_rounded,
                                    color: scheme.primary,
                                  ),
                              ],
                            ),
                            onTap: () => Navigator.of(ctx).pop(
                              (langCode: lang.code, refresh: false),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );

    if (choice == null || !mounted) return;
    if (choice.langCode == null) {
      setState(() => _activeLangCode = null);
      return;
    }

    final targetLang = choice.langCode!;
    if (!choice.refresh &&
        NoteTranslationService.findCachedTranslation(_note, targetLang) !=
            null) {
      setState(() => _activeLangCode = targetLang);
      return;
    }

    setState(() => _translating = true);
    try {
      final result =
          await ref.read(noteTranslationServiceProvider).translateNote(
                note: _note,
                targetLanguage: targetLang,
                forceRefresh: choice.refresh,
              );
      if (!mounted) return;
      final updated = _note.copyWith(translations: result.allTranslations);
      setState(() {
        _note = updated;
        _activeLangCode = result.targetLanguage;
        _translating = false;
      });
      await ref.read(notesControllerProvider.notifier).upsertLocalNote(updated);
    } on NoteTranslationException catch (e) {
      if (!mounted) return;
      setState(() => _translating = false);
      if (e.kind == TranslationErrorKind.limitReached) {
        final upgrade = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Translation Limit Reached'),
            content: Text(e.message),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Close'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Upgrade to Pro'),
              ),
            ],
          ),
        );
        if (upgrade == true && mounted) {
          Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const PaywallScreen()),
          );
        }
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _translating = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(
              e,
              fallback: 'Translation failed. Please try again.',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _exportPdf(ResolvedStudyView view) async {
    if (_exportingPdf) return;
    setState(() => _exportingPdf = true);
    try {
      await NotePdfExporter.exportAndShare(view);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              friendlyErrorMessage(
                e,
                fallback: 'PDF export failed. Please try again.',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _exportingPdf = false);
    }
  }

  Future<void> _copyMarkdown(ResolvedStudyView view) async {
    final md = [
      '# ${view.title}',
      if (view.summaryMarkdown.trim().isNotEmpty) view.summaryMarkdown.trim(),
      if ((view.cheatSheetMarkdown ?? '').trim().isNotEmpty)
        '## Exam Cheat Sheet\n${view.cheatSheetMarkdown!.trim()}',
    ].join('\n\n');
    await Clipboard.setData(ClipboardData(text: md));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Markdown copied to clipboard')),
      );
    }
  }

  Future<void> _retryFailedNote() async {
    if (_retrying) return;
    setState(() => _retrying = true);
    try {
      final res = await ref.read(captureSubmissionProvider.notifier).run(
            (svc) => svc.retryExistingNote(_note),
          );
      if (!mounted) return;
      setState(() {
        _note = res.note;
        _retrying = false;
      });
      if (res.isStillProcessing) {
        _startProcessingPoll();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _retrying = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(
              e,
              fallback: 'Retry failed. Please try again.',
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final view = ResolvedStudyView.fromNote(
      _note,
      activeLangCode: _activeLangCode,
    );
    final isPro =
        ref.watch(quotaNotifierProvider).asData?.value.isPro ?? false;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: GestureDetector(
          onTap: _renameNote,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  view.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.edit_outlined,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Export & Share',
            icon: _exportingPdf
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.share_rounded),
            onSelected: (value) {
              if (value == 'pdf') {
                _exportPdf(view);
              } else if (value == 'md') {
                _copyMarkdown(view);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'pdf',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.picture_as_pdf_outlined),
                  title: Text('Export PDF'),
                ),
              ),
              PopupMenuItem(
                value: 'md',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.copy_rounded),
                  title: Text('Copy Markdown'),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              onPressed: _translating ? null : _openTranslateSheet,
              icon: _translating
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.translate_rounded, size: 16),
              label: Text(
                _activeLangCode ?? 'Translate',
                style: const TextStyle(fontSize: 13),
              ),
            ),
          ),
        ],
      ),
      body: _buildBody(context, view, isPro),
    );
  }

  Widget _buildBody(
    BuildContext context,
    ResolvedStudyView view,
    bool isPro,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (_note.status == NoteStatus.processing) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(
                    'Synthesizing Study Note...',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'We are generating your summary, cheat sheet, flashcards, and quiz.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (_note.status == NoteStatus.failed) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    size: 46,
                    color: AppTheme.statusFailed,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Processing Failed',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _note.errorMessage ?? 'An error occurred during synthesis.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    onPressed: _retrying ? null : _retryFailedNote,
                    icon: _retrying
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.refresh_rounded),
                    label: const Text('Retry Processing'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final tabs = <({IconData icon, String label, bool locked})>[
      (icon: Icons.article_outlined, label: 'Notes', locked: false),
      (icon: Icons.fact_check_outlined, label: 'Cheat Sheet', locked: false),
      (icon: Icons.podcasts_rounded, label: 'Podcast', locked: !isPro),
      (icon: Icons.auto_awesome_rounded, label: 'Chat', locked: false),
      (icon: Icons.quiz_outlined, label: 'Quiz', locked: false),
      (icon: Icons.style_outlined, label: 'Flashcards', locked: false),
      (icon: Icons.subtitles_outlined, label: 'Transcript', locked: false),
    ];

    return Column(
      children: [
        SizedBox(
          height: 52,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            itemCount: tabs.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, idx) {
              final tab = tabs[idx];
              final selected = _selectedTab == idx;
              return ChoiceChip(
                selected: selected,
                showCheckmark: false,
                selectedColor: scheme.primary,
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      tab.icon,
                      size: 16,
                      color: selected ? Colors.white : scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      tab.label,
                      style: TextStyle(
                        color: selected ? Colors.white : scheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (tab.locked) ...[
                      const SizedBox(width: 4),
                      Icon(
                        Icons.lock_outline_rounded,
                        size: 13,
                        color: selected ? Colors.white : scheme.onSurfaceVariant,
                      ),
                    ],
                  ],
                ),
                onSelected: (_) => setState(() => _selectedTab = idx),
              );
            },
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: IndexedStack(
            index: _selectedTab,
            children: [
              SummaryTab(
                view: view,
                onToggleActionItem: _toggleActionItem,
                onExportPdf: () => _exportPdf(view),
              ),
              CheatSheetTab(
                view: view,
                onExportPdf: () => _exportPdf(view),
              ),
              PodcastTab(
                noteId: _note.id,
                activeLanguage: _activeLangCode ?? _note.targetLanguage,
              ),
              NoteChatTab(noteId: _note.id),
              QuizTab(questions: view.quizQuestions),
              FlashcardsTab(flashcards: view.flashcards),
              TranscriptTab(view: view),
            ],
          ),
        ),
      ],
    );
  }
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.initialTitle});

  final String initialTitle;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialTitle);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Rename Note'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 140,
        decoration: const InputDecoration(hintText: 'Note title'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
