import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../notes/domain/note_model.dart';
import '../../notes/presentation/notes_controller.dart';
import '../../paywall/presentation/paywall_screen.dart';
import '../../quota/domain/quota_status.dart';
import '../../quota/presentation/quota_notifier.dart';
import '../../study/presentation/note_detail_screen.dart';
import '../domain/target_language.dart';
import 'create_note_sheet.dart';
import 'target_language_picker.dart';

/// Flagship Home Study Studio tab with single-line header, mascot hero,
/// integrated AI Topic Composer Card, 2-column Bento quick-capture grid,
/// and conditional Recent Notes preview.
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

    final pct = quota.limitMinutes > 0
        ? ((quota.remainingMinutes / quota.limitMinutes) * 100)
            .round()
            .clamp(0, 100)
        : 0;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(9),
                    child: Image.asset(
                      'assets/icon/app_icon.png',
                      width: 30,
                      height: 30,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 8),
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
                    onTap: () =>
                        ref.read(quotaNotifierProvider.notifier).refreshQuota(),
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
                            '$pct%',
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
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 4),
                      Center(
                        child: Container(
                          width: 76,
                          height: 76,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(22),
                            boxShadow: [
                              BoxShadow(
                                color: AppTheme.primaryIndigo
                                    .withValues(alpha: isDark ? 0.4 : 0.22),
                                blurRadius: 28,
                                spreadRadius: 2,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(22),
                            child: Image.asset(
                              'assets/icon/app_icon.png',
                              width: 76,
                              height: 76,
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'What do you want to',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      ShaderMask(
                        shaderCallback: (bounds) => const LinearGradient(
                          colors: [
                            AppTheme.primaryIndigo,
                            Color(0xFF06B6D4),
                          ],
                        ).createShader(bounds),
                        child: Text(
                          'learn?',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      // Integrated AI Topic Composer Card
                      AnimatedBuilder(
                        animation: _topicFocus,
                        builder: (context, child) {
                          final focused = _topicFocus.hasFocus;
                          return Container(
                            padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
                            decoration: BoxDecoration(
                              color: theme.cardTheme.color,
                              borderRadius: BorderRadius.circular(24),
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
                                        : (isDark ? 0.22 : 0.05),
                                  ),
                                  blurRadius: focused ? 20 : 14,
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
                                    'Ask about any topic to generate study notes...',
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
                                        horizontal: 11,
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
                                          const SizedBox(width: 6),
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
                                const SizedBox(width: 10),
                                InkWell(
                                  onTap: _submitTopic,
                                  borderRadius: BorderRadius.circular(999),
                                  child: Container(
                                    width: 40,
                                    height: 40,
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
                                      size: 20,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 22),
                      Text(
                        'CAPTURE FROM',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.0,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _BentoCaptureCard(
                              icon: Icons.mic_rounded,
                              accentColor: AppTheme.primaryViolet,
                              title: 'Audio',
                              subtitle: 'Record or upload',
                              onTap: _showAudioChoiceSheet,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _BentoCaptureCard(
                              icon: Icons.play_arrow_rounded,
                              accentColor: const Color(0xFFEF4444),
                              title: 'YouTube',
                              subtitle: 'Video to notes',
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
                            child: _BentoCaptureCard(
                              icon: Icons.picture_as_pdf_rounded,
                              accentColor: const Color(0xFF3B82F6),
                              title: 'PDF',
                              subtitle: 'Slides & books',
                              onTap: () => CaptureCoordinator.pickAndUploadPdf(
                                context,
                                ref,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _BentoCaptureCard(
                              icon: Icons.photo_camera_rounded,
                              accentColor: AppTheme.accentTeal,
                              title: 'Photo',
                              subtitle: 'Scan whiteboard',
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
                      _WideCaptureCard(
                        icon: Icons.notes_rounded,
                        accentColor: AppTheme.proAmber,
                        title: 'Paste Text',
                        subtitle:
                            'Turn articles, drafts or copied notes into study packs',
                        onTap: () => CaptureCoordinator.promptPasteText(
                          context,
                          ref,
                        ),
                      ),
                      if (recentNotes.isNotEmpty) ...[
                        const SizedBox(height: 22),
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
                        const SizedBox(height: 6),
                        for (final note in recentNotes.take(2))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Card(
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundColor:
                                      scheme.primary.withValues(alpha: 0.14),
                                  child: Icon(
                                    Icons.article_outlined,
                                    size: 18,
                                    color: scheme.primary,
                                  ),
                                ),
                                title: Text(
                                  note.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  note.sourceType.label,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                trailing: const Icon(
                                  Icons.chevron_right_rounded,
                                ),
                                onTap: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) =>
                                          NoteDetailScreen(note: note),
                                    ),
                                  );
                                },
                              ),
                            ),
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

class _BentoCaptureCard extends StatelessWidget {
  const _BentoCaptureCard({
    required this.icon,
    required this.accentColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color accentColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Material(
      color: isDark
          ? Color.alphaBlend(
              accentColor.withValues(alpha: 0.08),
              theme.cardTheme.color ?? scheme.surface,
            )
          : Color.alphaBlend(
              accentColor.withValues(alpha: 0.05),
              theme.cardTheme.color ?? scheme.surface,
            ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: scheme.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: accentColor.withValues(alpha: 0.16),
                child: Icon(icon, size: 19, color: accentColor),
              ),
              const SizedBox(height: 12),
              Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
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
}

class _WideCaptureCard extends StatelessWidget {
  const _WideCaptureCard({
    required this.icon,
    required this.accentColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color accentColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Material(
      color: isDark
          ? Color.alphaBlend(
              accentColor.withValues(alpha: 0.08),
              theme.cardTheme.color ?? scheme.surface,
            )
          : Color.alphaBlend(
              accentColor.withValues(alpha: 0.05),
              theme.cardTheme.color ?? scheme.surface,
            ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: scheme.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: accentColor.withValues(alpha: 0.16),
                child: Icon(icon, size: 19, color: accentColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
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
