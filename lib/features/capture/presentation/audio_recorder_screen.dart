import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/user_error_message.dart';
import '../../paywall/presentation/paywall_screen.dart';
import '../../study/presentation/note_detail_screen.dart';
import '../data/note_creation_service.dart';
import '../domain/capture_validation.dart';
import '../domain/target_language.dart';
import '../../notes/domain/note_model.dart';
import 'audio_recorder_controller.dart';
import 'target_language_picker.dart';

class AudioRecorderScreen extends ConsumerStatefulWidget {
  const AudioRecorderScreen({super.key});

  @override
  ConsumerState<AudioRecorderScreen> createState() =>
      _AudioRecorderScreenState();
}

class _AudioRecorderScreenState extends ConsumerState<AudioRecorderScreen> {
  late final AudioRecorderController _recorderController;
  final List<double> _waveHistory = List<double>.filled(28, 0.08, growable: true);
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _recorderController = AudioRecorderController()
      ..addListener(_onRecorderChanged);
  }

  void _onRecorderChanged() {
    if (!mounted) return;
    final st = _recorderController.state;
    if (st.phase == RecordingPhase.recording) {
      _waveHistory.removeAt(0);
      _waveHistory.add(st.normalizedAmplitude);
    }
    setState(() {});
  }

  @override
  void dispose() {
    _recorderController.removeListener(_onRecorderChanged);
    _recorderController.dispose();
    super.dispose();
  }

  Future<bool> _handleBackPressed() async {
    if (_submitting) return false;
    if (!_recorderController.state.isActive) return true;

    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard recording?'),
        content: const Text(
          'Your current audio recording has not been processed yet.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep Recording'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.statusFailed,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );

    if (discard == true) {
      await _recorderController.cancelRecording();
      return true;
    }
    return false;
  }

  Future<void> _stopAndProcess() async {
    final result = await _recorderController.stopAndValidate();
    if (result == null || !mounted) return;

    await _uploadAndProcess(result.file, result.durationSeconds);
  }

  Future<void> _uploadAndProcess(File file, int durationSeconds) async {
    final targetLang = ref.read(targetLanguageProvider).valueForProcessNote;
    setState(() => _submitting = true);

    try {
      final creationResult =
          await ref.read(captureSubmissionProvider.notifier).run(
                (svc) => svc.createFromAudioFile(
                  file: file,
                  durationSeconds: durationSeconds,
                  targetLanguage: targetLang,
                ),
              );
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}

      if (!mounted) return;
      if (creationResult.isStillProcessing) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Audio uploaded! Processing continues in the background.',
            ),
          ),
        );
        Navigator.of(context).pop();
      } else {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => NoteDetailScreen(note: creationResult.note),
          ),
        );
      }
    } on NoteCreationException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      if (e.kind == NoteCreationErrorKind.quotaExceeded) {
        await _showUpgradeDialog(e.message);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage(
              e,
              fallback: 'Could not process recording. Please try again.',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _showUpgradeDialog(String message) async {
    final upgrade = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('AI Credits Exhausted'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Not Now'),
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
  }

  String _formatClock(int totalSeconds) {
    final mins = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final recState = _recorderController.state;
    final lang = ref.watch(targetLanguageProvider);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final estimatedCredits = CaptureValidation.estimateCredits(
      sourceType: NoteSourceType.audio,
      durationSeconds: recState.elapsedSeconds,
    );

    return PopScope(
      canPop: !recState.isActive && !_submitting,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final shouldPop = await _handleBackPressed();
        if (shouldPop && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Record Audio'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Chip(
                label: Text('$estimatedCredits credit${estimatedCredits == 1 ? '' : 's'}'),
                visualDensity: VisualDensity.compact,
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: ActionChip(
                    avatar: const Icon(Icons.translate_rounded, size: 16),
                    label: Text(lang.label),
                    onPressed: recState.isActive || _submitting
                        ? null
                        : () => showTargetLanguagePicker(context, ref),
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 28,
                  ),
                  decoration: BoxDecoration(
                    color: theme.cardTheme.color,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: scheme.outline),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            recState.phase == RecordingPhase.recording
                                ? Icons.fiber_manual_record_rounded
                                : recState.phase == RecordingPhase.paused
                                    ? Icons.pause_circle_outline_rounded
                                    : Icons.mic_none_rounded,
                            size: 16,
                            color: recState.phase == RecordingPhase.recording
                                ? AppTheme.statusFailed
                                : scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            switch (recState.phase) {
                              RecordingPhase.idle => 'Ready to record (.m4a)',
                              RecordingPhase.recording =>
                                'Recording in foreground',
                              RecordingPhase.paused => 'Paused',
                              RecordingPhase.stopping => 'Finalizing...',
                            },
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Text(
                        _formatClock(recState.elapsedSeconds),
                        style: theme.textTheme.displayMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 24),
                      SizedBox(
                        height: 64,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            for (final amp in _waveHistory)
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 100),
                                width: 5,
                                height: 10 + (amp * 50),
                                decoration: BoxDecoration(
                                  color: recState.phase ==
                                          RecordingPhase.recording
                                      ? scheme.primary
                                      : scheme.outline,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Background recording stays active if your screen locks.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (recState.errorMessage != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.statusFailed.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      children: [
                        Text(
                          recState.errorMessage!,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppTheme.statusFailed,
                          ),
                        ),
                        if (recState.permissionPermanentlyDenied) ...[
                          const SizedBox(height: 8),
                          TextButton(
                            onPressed: openAppSettings,
                            child: const Text('Open App Settings'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                const Spacer(),
                if (_submitting)
                  const Column(
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 12),
                      Text('Uploading & synthesizing AI study note...'),
                    ],
                  )
                else if (!recState.isActive)
                  FilledButton.icon(
                    onPressed: recState.phase == RecordingPhase.stopping
                        ? null
                        : _recorderController.startRecording,
                    icon: const Icon(Icons.mic_rounded),
                    label: const Text('Start Recording'),
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final ok = await _handleBackPressed();
                            if (ok && context.mounted) {
                              Navigator.of(context).pop();
                            }
                          },
                          icon: const Icon(Icons.close_rounded),
                          label: const Text('Cancel'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: recState.phase == RecordingPhase.recording
                              ? _recorderController.pause
                              : _recorderController.resume,
                          icon: Icon(
                            recState.phase == RecordingPhase.recording
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                          ),
                          label: Text(
                            recState.phase == RecordingPhase.recording
                                ? 'Pause'
                                : 'Resume',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _stopAndProcess,
                          icon: const Icon(Icons.stop_rounded),
                          label: const Text('Process'),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
