import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/user_error_message.dart';
import '../../notes/domain/note_model.dart';
import '../../paywall/presentation/paywall_screen.dart';
import '../../study/presentation/note_detail_screen.dart';
import '../data/note_creation_service.dart';
import '../domain/capture_validation.dart';
import '../domain/target_language.dart';
import 'audio_recorder_screen.dart';
import 'target_language_picker.dart';

/// Shared capture coordinator invoked by both the Home Capture screen and the
/// Library `+ New` Create Note bottom sheet.
class CaptureCoordinator {
  static Future<void> openCreateNoteSheet(
    BuildContext context,
    WidgetRef ref,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => _CreateNoteBottomSheet(parentContext: context),
    );
  }

  static Future<void> launchRecordAudio(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const AudioRecorderScreen()),
    );
  }

  static Future<void> pickAndUploadAudio(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final picked = await FilePicker.pickFile(
      dialogTitle: 'Select Audio (.m4a or .mp4)',
      type: FileType.custom,
      allowedExtensions: const ['m4a', 'mp4'],
    );
    if (picked == null || picked.path == null || !context.mounted) return;

    final file = File(picked.path!);
    final bytes = await file.length();
    try {
      CaptureValidation.validateAudioFile(
        filename: file.path,
        byteLength: bytes,
      );
    } on CaptureValidationException catch (e) {
      if (context.mounted) {
        _showError(context, e.message);
      }
      return;
    }

    // Approximate 1 credit/min if duration unknown locally; server calculates
    // exact duration from note.duration_seconds (>= 1).
    if (!context.mounted) return;
    await _runSubmission(
      context,
      ref,
      loadingLabel: 'Uploading & transcribing audio...',
      action: (svc) => svc.createFromAudioFile(
        file: file,
        durationSeconds: 60,
        targetLanguage: ref.read(targetLanguageProvider).valueForProcessNote,
        titleHint: picked.name.replaceAll(RegExp(r'\.[^.]+$'), ''),
      ),
    );
  }

  static Future<void> pickAndUploadPdf(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final picked = await FilePicker.pickFile(
      dialogTitle: 'Select PDF Document (max 15 MB)',
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );
    if (picked == null || picked.path == null || !context.mounted) return;

    final file = File(picked.path!);
    final bytes = await file.length();
    try {
      CaptureValidation.validatePdfFile(
        filename: file.path,
        byteLength: bytes,
      );
    } on CaptureValidationException catch (e) {
      if (context.mounted) _showError(context, e.message);
      return;
    }

    if (!context.mounted) return;
    await _runSubmission(
      context,
      ref,
      loadingLabel: 'Analyzing PDF & building study pack...',
      action: (svc) => svc.createFromPdfFile(
        file: file,
        targetLanguage: ref.read(targetLanguageProvider).valueForProcessNote,
        titleHint: picked.name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), ''),
      ),
    );
  }

  static Future<void> pickAndUploadImage(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Take Photo'),
              onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from Gallery'),
              onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null || !context.mounted) return;

    final picker = ImagePicker();
    final xfile = await picker.pickImage(
      source: source,
      maxWidth: 2048,
      imageQuality: 88,
    );
    if (xfile == null || !context.mounted) return;

    final file = File(xfile.path);
    final bytes = await file.length();
    try {
      CaptureValidation.validateImageFile(
        filename: file.path,
        byteLength: bytes,
      );
    } on CaptureValidationException catch (e) {
      if (context.mounted) _showError(context, e.message);
      return;
    }

    if (!context.mounted) return;
    await _runSubmission(
      context,
      ref,
      loadingLabel: 'Reading image & generating study note...',
      action: (svc) => svc.createFromImageFile(
        file: file,
        targetLanguage: ref.read(targetLanguageProvider).valueForProcessNote,
      ),
    );
  }

  static Future<void> promptYouTubeUrl(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final url = await showDialog<String>(
      context: context,
      builder: (_) => _TextInputDialog(
        title: 'YouTube Video',
        subtitle: 'Paste a YouTube video link (2 credits).',
        hintText: 'https://www.youtube.com/watch?v=...',
        submitLabel: 'Generate',
        keyboardType: TextInputType.url,
        validator: CaptureValidation.validateAndCanonicalizeYouTubeUrl,
      ),
    );
    if (url == null || !context.mounted) return;

    await _runSubmission(
      context,
      ref,
      loadingLabel: 'Extracting video insights & study pack...',
      action: (svc) => svc.createFromYouTube(
        url: url,
        targetLanguage: ref.read(targetLanguageProvider).valueForProcessNote,
      ),
    );
  }

  static Future<void> promptPasteText(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _TextInputDialog(
        title: 'Paste Study Text',
        subtitle: 'Up to 25,000 characters (1 credit).',
        hintText: 'Paste lecture notes, article, or transcript...',
        submitLabel: 'Generate',
        maxLines: 7,
        minLines: 4,
        maxLength: 25000,
        validator: CaptureValidation.validateTextContent,
      ),
    );
    if (text == null || !context.mounted) return;

    await _runSubmission(
      context,
      ref,
      loadingLabel: 'Synthesizing structured study note...',
      action: (svc) => svc.createFromText(
        textContent: text,
        targetLanguage: ref.read(targetLanguageProvider).valueForProcessNote,
      ),
    );
  }

  static Future<void> promptTopic(
    BuildContext context,
    WidgetRef ref, {
    String? initialTopic,
  }) async {
    String? topic = initialTopic;
    if (topic == null) {
      topic = await showDialog<String>(
        context: context,
        builder: (_) => _TextInputDialog(
          title: 'Study Topic',
          subtitle: 'Enter any topic up to 500 chars (1 credit).',
          hintText: 'e.g. Quantum entanglement & Bell inequality',
          submitLabel: 'Generate',
          maxLength: 500,
          validator: CaptureValidation.validateTopic,
        ),
      );
    } else {
      try {
        topic = CaptureValidation.validateTopic(topic);
      } on CaptureValidationException catch (e) {
        if (context.mounted) _showError(context, e.message);
        return;
      }
    }

    if (topic == null || !context.mounted) return;

    await _runSubmission(
      context,
      ref,
      loadingLabel: 'Generating study pack for "$topic"...',
      action: (svc) => svc.createFromTopic(
        topic: topic!,
        targetLanguage: ref.read(targetLanguageProvider).valueForProcessNote,
      ),
    );
  }

  static Future<void> retryNote(
    BuildContext context,
    WidgetRef ref,
    NoteModel note,
  ) async {
    await _runSubmission(
      context,
      ref,
      loadingLabel: 'Retrying note synthesis...',
      action: (svc) => svc.retryExistingNote(note),
    );
  }

  static Future<void> _runSubmission(
    BuildContext context,
    WidgetRef ref, {
    required String loadingLabel,
    required Future<NoteCreationResult> Function(NoteCreationService svc) action,
  }) async {
    var progressOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              const CircularProgressIndicator(),
              const SizedBox(width: 18),
              Expanded(child: Text(loadingLabel)),
            ],
          ),
        ),
      ),
    ).then((_) => progressOpen = false);

    void closeProgress() {
      if (progressOpen && context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        progressOpen = false;
      }
    }

    try {
      final result =
          await ref.read(captureSubmissionProvider.notifier).run(action);
      closeProgress();
      if (!context.mounted) return;

      if (result.isStillProcessing) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Still processing in background — check Library in a moment.',
            ),
          ),
        );
      } else {
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => NoteDetailScreen(note: result.note),
          ),
        );
      }
    } on NoteCreationException catch (e) {
      closeProgress();
      if (!context.mounted) return;
      if (e.kind == NoteCreationErrorKind.quotaExceeded) {
        final upgrade = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('AI Credits Exhausted'),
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
        if (upgrade == true && context.mounted) {
          Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const PaywallScreen()),
          );
        }
      } else {
        _showError(context, e.message);
      }
    } catch (e) {
      closeProgress();
      if (context.mounted) {
        _showError(
          context,
          friendlyErrorMessage(
            e,
            fallback: 'Could not process your note. Please try again.',
          ),
        );
      }
    }
  }

  static void _showError(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppTheme.statusFailed,
      ),
    );
  }
}

class _CreateNoteBottomSheet extends ConsumerWidget {
  const _CreateNoteBottomSheet({required this.parentContext});

  final BuildContext parentContext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(targetLanguageProvider);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final items = <({
      IconData icon,
      Color color,
      String title,
      String subtitle,
      String costBadge,
      VoidCallback onTap,
    })>[
      (
        icon: Icons.mic_rounded,
        color: AppTheme.primaryIndigo,
        title: 'Record Audio',
        subtitle: 'Background-safe AAC-LC (.m4a) lecture recorder',
        costBadge: '1 credit/min',
        onTap: () {
          Navigator.of(context).pop();
          CaptureCoordinator.launchRecordAudio(parentContext);
        },
      ),
      (
        icon: Icons.audio_file_outlined,
        color: AppTheme.primaryViolet,
        title: 'Upload Audio File',
        subtitle: '.m4a or .mp4 up to 25 MB',
        costBadge: '1 credit/min',
        onTap: () {
          Navigator.of(context).pop();
          CaptureCoordinator.pickAndUploadAudio(parentContext, ref);
        },
      ),
      (
        icon: Icons.picture_as_pdf_outlined,
        color: const Color(0xFF3B82F6),
        title: 'Upload PDF',
        subtitle: 'Lecture slides, papers, textbooks up to 15 MB',
        costBadge: '2 credits',
        onTap: () {
          Navigator.of(context).pop();
          CaptureCoordinator.pickAndUploadPdf(parentContext, ref);
        },
      ),
      (
        icon: Icons.photo_camera_outlined,
        color: AppTheme.accentTeal,
        title: 'Scan / Pick Image',
        subtitle: 'Camera or gallery JPEG, PNG, WEBP up to 5 MB',
        costBadge: '1 credit',
        onTap: () {
          Navigator.of(context).pop();
          CaptureCoordinator.pickAndUploadImage(parentContext, ref);
        },
      ),
      (
        icon: Icons.play_circle_outline_rounded,
        color: const Color(0xFFEF4444),
        title: 'YouTube Link',
        subtitle: 'Summarize & quiz from any YouTube video',
        costBadge: '2 credits',
        onTap: () {
          Navigator.of(context).pop();
          CaptureCoordinator.promptYouTubeUrl(parentContext, ref);
        },
      ),
      (
        icon: Icons.notes_rounded,
        color: AppTheme.proAmber,
        title: 'Paste Text',
        subtitle: 'Turn raw notes or articles (up to 25,000 chars)',
        costBadge: '1 credit',
        onTap: () {
          Navigator.of(context).pop();
          CaptureCoordinator.promptPasteText(parentContext, ref);
        },
      ),
      (
        icon: Icons.auto_awesome_rounded,
        color: AppTheme.accentTeal,
        title: 'Study Topic',
        subtitle: 'Generate a complete study pack from any prompt',
        costBadge: '1 credit',
        onTap: () {
          Navigator.of(context).pop();
          CaptureCoordinator.promptTopic(parentContext, ref);
        },
      ),
    ];

    return SafeArea(
      child: DraggableScrollableSheet(
        initialChildSize: 0.78,
        maxChildSize: 0.92,
        minChildSize: 0.5,
        expand: false,
        builder: (_, scrollController) {
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Create Study Note',
                            style: theme.textTheme.titleLarge,
                          ),
                          Text(
                            'Choose any source to generate notes, flashcards & quiz',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: InkWell(
                  onTap: () => showTargetLanguagePicker(context, ref),
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: scheme.outline),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.translate_rounded,
                          size: 18,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            lang.label,
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          color: scheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView.separated(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, index) {
                    final item = items[index];
                    return Card(
                      child: ListTile(
                        onTap: item.onTap,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                        leading: Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: item.color.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(item.icon, color: item.color),
                        ),
                        title: Text(
                          item.title,
                          style: theme.textTheme.titleSmall,
                        ),
                        subtitle: Text(
                          item.subtitle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        trailing: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            item.costBadge,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _TextInputDialog extends StatefulWidget {
  const _TextInputDialog({
    required this.title,
    required this.subtitle,
    required this.hintText,
    required this.submitLabel,
    required this.validator,
    this.keyboardType,
    this.maxLines = 1,
    this.minLines = 1,
    this.maxLength,
  });

  final String title;
  final String subtitle;
  final String hintText;
  final String submitLabel;
  final String Function(String) validator;
  final TextInputType? keyboardType;
  final int maxLines;
  final int minLines;
  final int? maxLength;

  @override
  State<_TextInputDialog> createState() => _TextInputDialogState();
}

class _TextInputDialogState extends State<_TextInputDialog> {
  final _controller = TextEditingController();
  String? _errorText;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.subtitle),
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              keyboardType: widget.keyboardType,
              maxLines: widget.maxLines,
              minLines: widget.minLines,
              maxLength: widget.maxLength,
              autofocus: true,
              decoration: InputDecoration(
                hintText: widget.hintText,
                errorText: _errorText,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            try {
              final validated = widget.validator(_controller.text);
              Navigator.of(context).pop(validated);
            } on CaptureValidationException catch (e) {
              setState(() => _errorText = e.message);
            }
          },
          child: Text(widget.submitLabel),
        ),
      ],
    );
  }
}
