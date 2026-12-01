import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/user_error_message.dart';
import '../../../paywall/presentation/paywall_screen.dart';
import '../../../quota/domain/quota_status.dart';
import '../../../quota/presentation/quota_notifier.dart';
import '../../data/podcast_service.dart';
import '../../domain/study_models.dart';

class PodcastTab extends ConsumerStatefulWidget {
  const PodcastTab({
    super.key,
    required this.noteId,
    required this.activeLanguage,
  });

  final String noteId;
  final String? activeLanguage;

  @override
  ConsumerState<PodcastTab> createState() => _PodcastTabState();
}

class _PodcastTabState extends ConsumerState<PodcastTab> {
  final AudioPlayer _player = AudioPlayer();
  StreamSubscription<PlayerState>? _playerStateSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration?>? _durationSub;

  PodcastResult? _podcast;
  bool _loading = false;
  String? _errorMessage;
  bool _showScript = true;
  bool _isPlaying = false;
  Duration _position = Duration.zero;
  Duration _duration = const Duration(seconds: 90);
  double _speed = 1.0;

  @override
  void initState() {
    super.initState();
    _playerStateSub = _player.playerStateStream.listen((state) {
      if (!mounted) return;
      final playing =
          state.playing && state.processingState != ProcessingState.completed;
      if (state.processingState == ProcessingState.completed && state.playing) {
        unawaited(_player.seek(Duration.zero));
        unawaited(_player.pause());
      }
      setState(() => _isPlaying = playing);
    });
    _positionSub = _player.positionStream.listen((pos) {
      if (!mounted) return;
      setState(() => _position = pos);
    });
    _durationSub = _player.durationStream.listen((dur) {
      if (!mounted || dur == null) return;
      setState(() => _duration = dur);
    });
  }

  @override
  void didUpdateWidget(covariant PodcastTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.noteId != widget.noteId ||
        oldWidget.activeLanguage != widget.activeLanguage) {
      unawaited(_player.stop());
      setState(() {
        _podcast = null;
        _errorMessage = null;
        _isPlaying = false;
        _position = Duration.zero;
      });
    }
  }

  @override
  void dispose() {
    unawaited(_playerStateSub?.cancel());
    unawaited(_positionSub?.cancel());
    unawaited(_durationSub?.cancel());
    unawaited(_player.stop());
    unawaited(_player.dispose());
    super.dispose();
  }

  Future<void> _generateOrLoadPodcast() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _errorMessage = null;
    });

    try {
      final result =
          await ref.read(podcastServiceProvider).generateOrFetchPodcast(
                noteId: widget.noteId,
                language: widget.activeLanguage,
              );
      if (!mounted) return;

      if (!result.cached) {
        if (result.quota != null) {
          ref.read(quotaNotifierProvider.notifier).setQuota(result.quota!);
        } else {
          await ref.read(quotaNotifierProvider.notifier).refreshQuota();
        }
      }

      await _player.setUrl(result.audioUrl);
      if (!mounted) return;

      setState(() {
        _podcast = result;
        _duration = Duration(seconds: result.durationSeconds);
        _loading = false;
      });
    } on PodcastException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMessage = e.message;
      });
      if (e.kind == PodcastErrorKind.proRequired ||
          e.kind == PodcastErrorKind.quotaExceeded) {
        _openPaywallPrompt(e.message);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMessage = friendlyErrorMessage(
          e,
          fallback: 'Could not load podcast. Please try again.',
        );
      });
    }
  }

  void _openPaywallPrompt(String message) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('NoteGenius Pro Required'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const PaywallScreen()),
              );
            },
            child: const Text('Upgrade to Pro'),
          ),
        ],
      ),
    );
  }

  Future<void> _seekBy(int deltaSeconds) async {
    final target = _position + Duration(seconds: deltaSeconds);
    final clamped = target < Duration.zero
        ? Duration.zero
        : (target > _duration ? _duration : target);
    await _player.seek(clamped);
  }

  Future<void> _cycleSpeed() async {
    const speeds = [1.0, 1.25, 1.5, 2.0];
    final next = speeds[(speeds.indexOf(_speed) + 1) % speeds.length];
    await _player.setSpeed(next);
    if (mounted) setState(() => _speed = next);
  }

  String _formatDuration(Duration d) {
    final mins = d.inMinutes.toString().padLeft(2, '0');
    final secs = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final quota = ref.watch(quotaNotifierProvider).asData?.value ??
        QuotaStatus.defaultFree();
    final isPro = quota.isPro;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (!isPro) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppTheme.proAmber.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.lock_outline_rounded,
                      size: 36,
                      color: AppTheme.proAmber,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'AI Revision Podcasts',
                    style: theme.textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Generate spoken 60-80s audio revision episodes in any language with NoteGenius Pro (2 credits / episode).',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const PaywallScreen(),
                        ),
                      );
                    },
                    icon: const Icon(Icons.workspace_premium_rounded),
                    label: const Text('Upgrade to Pro'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (_podcast == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.podcasts_rounded,
                    size: 48,
                    color: scheme.primary,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'AI Revision Podcast',
                    style: theme.textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Listen to a concise spoken summary of this note.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Chip(
                    avatar: Icon(Icons.bolt_rounded, size: 16, color: scheme.primary),
                    label: const Text('2 credits (cached free on replay)'),
                  ),
                  if (_errorMessage != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _errorMessage!,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppTheme.statusFailed,
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    onPressed: _loading ? null : _generateOrLoadPodcast,
                    icon: _loading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.play_circle_outline_rounded),
                    label: Text(
                      _loading
                          ? 'Generating Podcast...'
                          : 'Generate & Play Podcast',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final podcast = _podcast!;
    final maxMs =
        _duration.inMilliseconds > 0 ? _duration.inMilliseconds.toDouble() : 1.0;
    final posMs = _position.inMilliseconds.clamp(0, maxMs.toInt()).toDouble();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Row(
                  children: [
                    Icon(Icons.headphones_rounded, color: scheme.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'AI Revision Episode',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    Chip(
                      label: Text(podcast.cached ? 'Cached' : '2 credits used'),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Slider(
                  value: posMs,
                  max: maxMs,
                  onChanged: (v) =>
                      _player.seek(Duration(milliseconds: v.round())),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _formatDuration(_position),
                        style: theme.textTheme.labelSmall,
                      ),
                      Text(
                        _formatDuration(_duration),
                        style: theme.textTheme.labelSmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'Back 10 seconds',
                      onPressed: () => _seekBy(-10),
                      icon: const Icon(Icons.replay_10_rounded, size: 30),
                    ),
                    const SizedBox(width: 12),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        shape: const CircleBorder(),
                        minimumSize: const Size(62, 62),
                        padding: EdgeInsets.zero,
                      ),
                      onPressed: () =>
                          _isPlaying ? _player.pause() : _player.play(),
                      child: Icon(
                        _isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        size: 34,
                      ),
                    ),
                    const SizedBox(width: 12),
                    IconButton(
                      tooltip: 'Forward 10 seconds',
                      onPressed: () => _seekBy(10),
                      icon: const Icon(Icons.forward_10_rounded, size: 30),
                    ),
                    const SizedBox(width: 8),
                    ActionChip(
                      label: Text('${_speed}x'),
                      onPressed: _cycleSpeed,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (podcast.script.trim().isNotEmpty) ...[
          const SizedBox(height: 16),
          Card(
            child: Column(
              children: [
                ListTile(
                  title: const Text('Podcast Script'),
                  trailing: Icon(
                    _showScript
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                  ),
                  onTap: () => setState(() => _showScript = !_showScript),
                ),
                if (_showScript) ...[
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: SelectableText(
                      podcast.script,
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
