import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../notes/domain/note_model.dart';
import '../../notes/presentation/notes_controller.dart';
import '../../paywall/presentation/paywall_screen.dart';
import '../../quota/domain/quota_status.dart';
import '../../quota/presentation/quota_notifier.dart';
import '../../quota/presentation/widgets/credit_info_sheet.dart';
import '../../study/presentation/note_detail_screen.dart';
import '../domain/target_language.dart';
import 'create_note_sheet.dart';
import 'target_language_picker.dart';

/// Sleek, compact Home Study Studio tab with 34x34 branded header,
/// tappable `X/Y` credits pill, elevated AI composer, compact horizontal
/// capture tiles with credit micro-tags, and color-coded Recent Notes.
class HomeCaptureScreen extends ConsumerStatefulWidget {
  const HomeCaptureScreen({super.key, this.onViewLibrary});

  final VoidCallback? onViewLibrary;

  @override
  ConsumerState<HomeCaptureScreen> createState() => _HomeCaptureScreenState();
}

class _HomeCaptureScreenState extends ConsumerState<HomeCaptureScreen> {
  final _topicController = TextEditingController();
  final _topicFocus = FocusNode();

  @override
  void dispose() {
    _topicController.dispose();
    _topicFocus.dispose();
    super.dispose();
  }

  void _submitTopic() {
    final text = _topicController.text.trim();
    if (text.isEmpty) return;
    _topicController.clear();
    CaptureCoordinator.promptTopic(context, ref, initialTopic: text);
  }

  void _showAudioChoiceSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.mic_rounded),
              title: const Text('Record Live Audio'),
              subtitle: const Text(
                'Background-safe .m4a lecture recording (1 credit/min)',
              ),
              onTap: () {
                Navigator.of(ctx).pop();
                CaptureCoordinator.launchRecordAudio(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.audio_file_outlined),
              title: const Text('Upload Audio File'),
              subtitle: const Text('.m4a or .mp4 file up to 25 MB (1 credit/min)'),
              onTap: () {
                Navigator.of(ctx).pop();
                CaptureCoordinator.pickAndUploadAudio(context, ref);
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final quota = ref.watch(quotaNotifierProvider).asData?.value ??
        QuotaStatus.defaultFree();
    final lang = ref.watch(targetLanguageProvider);
    final recentNotes =
        ref.watch(notesControllerProvider).asData?.value ?? const <NoteModel>[];
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.asset(
                      'assets/icon/app_icon.png',
                      width: 34,
                      height: 34,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'NoteGenius AI',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: () => showCreditInfoSheet(context, quota),
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: scheme.primary.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.bolt_rounded,
                            size: 14,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 2),
                          Text(
                            '${quota.remainingMinutes}/${quota.limitMinutes}',
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: scheme.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (!quota.isPro) ...[
                    const SizedBox(width: 6),
                    InkWell(
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const PaywallScreen(),
                          ),
                        );
                      },
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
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
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.auto_awesome_rounded,
                              size: 13,
                              color: Colors.white,
                            ),
                            SizedBox(width: 4),
                            Text(
                              'Upgrade',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 540),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text.rich(
                        TextSpan(
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                          ),
                          children: [
                            const TextSpan(text: 'What do you want to '),
                            WidgetSpan(
                              alignment: PlaceholderAlignment.baseline,
                              baseline: TextBaseline.alphabetic,
                              child: ShaderMask(
                                shaderCallback: (bounds) =>
                                    const LinearGradient(
                                  colors: [
                                    AppTheme.primaryIndigo,
                                    Color(0xFF06B6D4),
                                  ],
                                ).createShader(bounds),
                                child: Text(
                                  'learn?',
                                  style: theme.textTheme.headlineSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      AnimatedBuilder(
                        animation: _topicFocus,
                        builder: (context, child) {
                          final focused = _topicFocus.hasFocus;
                          return Container(
                            padding: const EdgeInsets.fromLTRB(15, 12, 12, 10),
                            decoration: BoxDecoration(
                              color: theme.cardTheme.color,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color:
                                    focused ? scheme.primary : scheme.outline,
                                width: focused ? 1.5 : 1,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: (focused
                                          ? AppTheme.primaryIndigo
                                          : Colors.black)
                                      .withValues(
                                    alpha: focused
                                        ? 0.2
                                        : (isDark ? 0.2 : 0.05),
                                  ),
                                  blurRadius: focused ? 18 : 12,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: child,
                          );
                        },
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              controller: _topicController,
                              focusNode: _topicFocus,
                              maxLines: 2,
                              minLines: 1,
                              textInputAction: TextInputAction.send,
                              onSubmitted: (_) => _submitTopic(),
                              decoration: const InputDecoration(
                                hintText:
                                    'Enter any topic to generate study notes...',
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                filled: false,
                                contentPadding: EdgeInsets.zero,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Flexible(
                                  child: InkWell(
                                    onTap: () =>
                                        showTargetLanguagePicker(context, ref),
                                    borderRadius: BorderRadius.circular(999),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? AppTheme.darkSurfaceElevated
                                            : AppTheme.lightSurfaceElevated,
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        border:
                                            Border.all(color: scheme.outline),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.translate_rounded,
                                            size: 14,
                                            color: scheme.primary,
                                          ),
                                          const SizedBox(width: 5),
                                          Flexible(
                                            child: Text(
                                              lang.label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.textTheme.labelMedium
                                                  ?.copyWith(
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 2),
                                          Icon(
                                            Icons.arrow_drop_down_rounded,
                                            size: 18,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      '1 cr',
                                      style:
                                          theme.textTheme.labelSmall?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    InkWell(
                                      onTap: _submitTopic,
                                      borderRadius: BorderRadius.circular(999),
                                      child: Container(
                                        width: 38,
                                        height: 38,
                                        decoration: const BoxDecoration(
                                          gradient: LinearGradient(
                                            colors: [
                                              AppTheme.primaryIndigo,
                                              AppTheme.primaryViolet,
                                            ],
                                          ),
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(
                                          Icons.arrow_upward_rounded,
                                          color: Colors.white,
                                          size: 19,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'CAPTURE FROM',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.0,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: _CompactCaptureTile(
                              icon: Icons.mic_rounded,
                              accentColor: AppTheme.primaryViolet,
                              title: 'Audio',
                              subtitle: 'Record / upload',
                              creditTag: '1 cr/m',
                              onTap: _showAudioChoiceSheet,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _CompactCaptureTile(
                              icon: Icons.play_arrow_rounded,
                              accentColor: const Color(0xFFEF4444),
                              title: 'YouTube',
                              subtitle: 'Video link',
                              creditTag: '2 cr',
                              onTap: () => CaptureCoordinator.promptYouTubeUrl(
                                context,
                                ref,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _CompactCaptureTile(
                              icon: Icons.picture_as_pdf_rounded,
                              accentColor: const Color(0xFF3B82F6),
                              title: 'PDF',
                              subtitle: 'Slides & docs',
                              creditTag: '2 cr',
                              onTap: () => CaptureCoordinator.pickAndUploadPdf(
                                context,
                                ref,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _CompactCaptureTile(
                              icon: Icons.photo_camera_rounded,
                              accentColor: AppTheme.accentTeal,
                              title: 'Photo',
                              subtitle: 'Scan notes',
                              creditTag: '1 cr',
                              onTap: () =>
                                  CaptureCoordinator.pickAndUploadImage(
                                context,
                                ref,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      _WideCaptureTile(
                        icon: Icons.notes_rounded,
                        accentColor: AppTheme.proAmber,
                        title: 'Paste Text',
                        subtitle: 'Articles, copied notes & drafts',
                        creditTag: '1 cr',
                        onTap: () => CaptureCoordinator.promptPasteText(
                          context,
                          ref,
                        ),
                      ),
                      if (recentNotes.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            Text(
                              'Recent Notes',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const Spacer(),
                            if (widget.onViewLibrary != null)
                              TextButton(
                                onPressed: widget.onViewLibrary,
                                child: const Text('See all'),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        for (final note in recentNotes.take(2))
                          _RecentNoteRow(
                            note: note,
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => NoteDetailScreen(note: note),
                                ),
                              );
                            },
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactCaptureTile extends StatelessWidget {
  const _CompactCaptureTile({
    required this.icon,
    required this.accentColor,
    required this.title,
    required this.subtitle,
    required this.creditTag,
    required this.onTap,
  });

  final IconData icon;
  final Color accentColor;
  final String title;
  final String subtitle;
  final String creditTag;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Material(
      color: Color.alphaBlend(
        accentColor.withValues(alpha: isDark ? 0.08 : 0.05),
        theme.cardTheme.color ?? scheme.surface,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 68),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, size: 19, color: accentColor),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        _CreditMicroTag(label: creditTag),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 11.5,
                        color: scheme.onSurfaceVariant,
                      ),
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

class _WideCaptureTile extends StatelessWidget {
  const _WideCaptureTile({
    required this.icon,
    required this.accentColor,
    required this.title,
    required this.subtitle,
    required this.creditTag,
    required this.onTap,
  });

  final IconData icon;
  final Color accentColor;
  final String title;
  final String subtitle;
  final String creditTag;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Material(
      color: Color.alphaBlend(
        accentColor.withValues(alpha: isDark ? 0.08 : 0.05),
        theme.cardTheme.color ?? scheme.surface,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, size: 19, color: accentColor),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          title,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 6),
                        _CreditMicroTag(label: creditTag),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CreditMicroTag extends StatelessWidget {
  const _CreditMicroTag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        maxLines: 1,
        softWrap: false,
        style: theme.textTheme.labelSmall?.copyWith(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _RecentNoteRow extends StatelessWidget {
  const _RecentNoteRow({required this.note, required this.onTap});

  final NoteModel note;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = _sourceAccent(note.sourceType);
    final dateStr = DateFormat.MMMd().format(note.createdAt.toLocal());

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        child: ListTile(
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          leading: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(_sourceIcon(note.sourceType), size: 19, color: accent),
          ),
          title: Text(
            note.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: Row(
            children: [
              Text(
                '${note.sourceType.label} • $dateStr',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: switch (note.status) {
                    NoteStatus.ready => AppTheme.statusReady,
                    NoteStatus.processing => AppTheme.statusProcessing,
                    NoteStatus.failed => AppTheme.statusFailed,
                  },
                ),
              ),
            ],
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: onTap,
        ),
      ),
    );
  }

  static Color _sourceAccent(NoteSourceType type) => switch (type) {
        NoteSourceType.audio => AppTheme.primaryViolet,
        NoteSourceType.youtube => const Color(0xFFEF4444),
        NoteSourceType.pdf => const Color(0xFF3B82F6),
        NoteSourceType.image => AppTheme.accentTeal,
        NoteSourceType.text || NoteSourceType.topic => AppTheme.proAmber,
      };

  static IconData _sourceIcon(NoteSourceType type) => switch (type) {
        NoteSourceType.audio => Icons.mic_rounded,
        NoteSourceType.pdf => Icons.picture_as_pdf_rounded,
        NoteSourceType.image => Icons.photo_camera_rounded,
        NoteSourceType.youtube => Icons.play_arrow_rounded,
        NoteSourceType.text => Icons.notes_rounded,
        NoteSourceType.topic => Icons.lightbulb_outline_rounded,
      };
}
