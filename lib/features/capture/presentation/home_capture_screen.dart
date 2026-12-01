import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../paywall/presentation/paywall_screen.dart';
import '../../quota/domain/quota_status.dart';
import '../../quota/presentation/quota_notifier.dart';
import '../domain/target_language.dart';
import 'create_note_sheet.dart';
import 'target_language_picker.dart';

/// Home Capture Studio tab with single-line branded header, real mascot hero,
/// elevated topic prompt pill, quick multimodal source pills, and language picker.
class HomeCaptureScreen extends ConsumerStatefulWidget {
  const HomeCaptureScreen({super.key});

  @override
  ConsumerState<HomeCaptureScreen> createState() => _HomeCaptureScreenState();
}

class _HomeCaptureScreenState extends ConsumerState<HomeCaptureScreen> {
  final _topicController = TextEditingController();

  @override
  void dispose() {
    _topicController.dispose();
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
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 16,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 88,
                          height: 88,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(24),
                            boxShadow: [
                              BoxShadow(
                                color: AppTheme.primaryIndigo
                                    .withValues(alpha: isDark ? 0.35 : 0.22),
                                blurRadius: 28,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(24),
                            child: Image.asset(
                              'assets/icon/app_icon.png',
                              width: 88,
                              height: 88,
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                        const SizedBox(height: 22),
                        Text(
                          'What do you want to',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.headlineMedium?.copyWith(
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
                        const SizedBox(height: 24),
                        Container(
                          padding: const EdgeInsets.fromLTRB(18, 6, 6, 6),
                          decoration: BoxDecoration(
                            color: theme.cardTheme.color,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: scheme.outline),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black
                                    .withValues(alpha: isDark ? 0.25 : 0.06),
                                blurRadius: 16,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _topicController,
                                  textInputAction: TextInputAction.send,
                                  onSubmitted: (_) => _submitTopic(),
                                  decoration: const InputDecoration(
                                    hintText: 'Ask about any topic...',
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    filled: false,
                                    contentPadding: EdgeInsets.zero,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              InkWell(
                                onTap: _submitTopic,
                                borderRadius: BorderRadius.circular(999),
                                child: Container(
                                  width: 42,
                                  height: 42,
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
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            _SourceActionPill(
                              icon: Icons.mic_rounded,
                              iconColor: AppTheme.primaryViolet,
                              label: 'Audio',
                              onTap: _showAudioChoiceSheet,
                            ),
                            _SourceActionPill(
                              icon: Icons.play_arrow_rounded,
                              iconColor: const Color(0xFFEF4444),
                              label: 'YouTube',
                              onTap: () => CaptureCoordinator.promptYouTubeUrl(
                                context,
                                ref,
                              ),
                            ),
                            _SourceActionPill(
                              icon: Icons.picture_as_pdf_rounded,
                              iconColor: const Color(0xFF3B82F6),
                              label: 'PDF',
                              onTap: () => CaptureCoordinator.pickAndUploadPdf(
                                context,
                                ref,
                              ),
                            ),
                            _SourceActionPill(
                              icon: Icons.photo_camera_rounded,
                              iconColor: AppTheme.accentTeal,
                              label: 'Photo',
                              onTap: () =>
                                  CaptureCoordinator.pickAndUploadImage(
                                context,
                                ref,
                              ),
                            ),
                            _SourceActionPill(
                              icon: Icons.notes_rounded,
                              iconColor: AppTheme.proAmber,
                              label: 'Paste Text',
                              onTap: () => CaptureCoordinator.promptPasteText(
                                context,
                                ref,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        InkWell(
                          onTap: () => showTargetLanguagePicker(context, ref),
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: theme.cardTheme.color,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: scheme.outline),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.translate_rounded,
                                  size: 16,
                                  color: scheme.primary,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  lang.label,
                                  style: theme.textTheme.labelLarge,
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.arrow_drop_down_rounded,
                                  size: 20,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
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

class _SourceActionPill extends StatelessWidget {
  const _SourceActionPill({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: theme.cardTheme.color,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: scheme.outline),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(999),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 13,
                    backgroundColor: iconColor.withValues(alpha: 0.14),
                    child: Icon(icon, size: 15, color: iconColor),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    label,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
