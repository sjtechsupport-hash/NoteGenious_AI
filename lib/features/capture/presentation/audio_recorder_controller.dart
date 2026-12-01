import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/app_constants.dart';

@pragma('vm:entry-point')
void _foregroundRecordingCallback() {
  FlutterForegroundTask.setTaskHandler(_NoopRecordingTaskHandler());
}

class _NoopRecordingTaskHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}
}

enum RecordingPhase {
  idle,
  recording,
  paused,
  stopping,
}

class RecordingState {
  const RecordingState({
    this.phase = RecordingPhase.idle,
    this.elapsedSeconds = 0,
    this.normalizedAmplitude = 0.0,
    this.filePath,
    this.errorMessage,
    this.permissionPermanentlyDenied = false,
  });

  final RecordingPhase phase;
  final int elapsedSeconds;
  final double normalizedAmplitude;
  final String? filePath;
  final String? errorMessage;
  final bool permissionPermanentlyDenied;

  bool get isActive =>
      phase == RecordingPhase.recording || phase == RecordingPhase.paused;

  RecordingState copyWith({
    RecordingPhase? phase,
    int? elapsedSeconds,
    double? normalizedAmplitude,
    String? filePath,
    String? errorMessage,
    bool clearError = false,
    bool? permissionPermanentlyDenied,
  }) {
    return RecordingState(
      phase: phase ?? this.phase,
      elapsedSeconds: elapsedSeconds ?? this.elapsedSeconds,
      normalizedAmplitude: normalizedAmplitude ?? this.normalizedAmplitude,
      filePath: filePath ?? this.filePath,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      permissionPermanentlyDenied:
          permissionPermanentlyDenied ?? this.permissionPermanentlyDenied,
    );
  }
}

/// Manages foreground-safe AAC-LC `.m4a` recording, live timer, amplitude stream,
/// and deterministic resource disposal.
class AudioRecorderController extends ChangeNotifier {
  AudioRecorderController({AudioRecorder? recorder})
      : _recorder = recorder ?? AudioRecorder();

  final AudioRecorder _recorder;
  Timer? _elapsedTimer;
  StreamSubscription<Amplitude>? _ampSub;
  bool _disposed = false;
  bool _foregroundInitialized = false;

  RecordingState _state = const RecordingState();
  RecordingState get state => _state;

  void _emit(RecordingState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  Future<bool> _ensurePermissions() async {
    final micStatus = await Permission.microphone.request();
    if (micStatus.isPermanentlyDenied) {
      _emit(_state.copyWith(
        errorMessage:
            'Microphone permission is permanently denied. Open Settings to allow access.',
        permissionPermanentlyDenied: true,
      ));
      return false;
    }
    if (!micStatus.isGranted) {
      _emit(_state.copyWith(
        errorMessage: 'Microphone permission is required to record audio.',
        permissionPermanentlyDenied: false,
      ));
      return false;
    }

    // Android 13+ notification permission for active foreground service notice
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final notifStatus = await Permission.notification.status;
      if (!notifStatus.isGranted) {
        await Permission.notification.request();
      }
    }
    return true;
  }

  Future<void> _startForegroundMicService() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;

    if (!_foregroundInitialized) {
      FlutterForegroundTask.initCommunicationPort();
      FlutterForegroundTask.init(
        androidNotificationOptions: AndroidNotificationOptions(
          channelId: 'notegenius_mic_recording',
          channelName: 'Audio Recording',
          channelDescription:
              'Keeps microphone recording active while screen is locked',
          channelImportance: NotificationChannelImportance.LOW,
          priority: NotificationPriority.LOW,
        ),
        iosNotificationOptions: const IOSNotificationOptions(
          showNotification: false,
        ),
        foregroundTaskOptions: ForegroundTaskOptions(
          eventAction: ForegroundTaskEventAction.nothing(),
          autoRunOnBoot: false,
          allowWakeLock: true,
        ),
      );
      _foregroundInitialized = true;
    }

    if (await FlutterForegroundTask.isRunningService) {
      await FlutterForegroundTask.updateService(
        notificationTitle: 'NoteGenius AI Recording',
        notificationText: 'Recording lecture audio in progress...',
      );
      return;
    }

    await FlutterForegroundTask.startService(
      serviceId: 4010,
      serviceTypes: const [ForegroundServiceTypes.microphone],
      notificationTitle: 'NoteGenius AI Recording',
      notificationText: 'Recording lecture audio in progress...',
      callback: _foregroundRecordingCallback,
    );
  }

  Future<void> _stopForegroundMicService() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      if (await FlutterForegroundTask.isRunningService) {
        await FlutterForegroundTask.stopService();
      }
    } catch (e) {
      debugPrint('[AudioRecorderController] stopService warning: $e');
    }
  }

  Future<void> startRecording() async {
    if (_state.isActive || _state.phase == RecordingPhase.stopping) return;
    _emit(_state.copyWith(clearError: true, permissionPermanentlyDenied: false));

    final granted = await _ensurePermissions();
    if (!granted) return;

    try {
      final tempDir = await getTemporaryDirectory();
      final outPath = p.join(
        tempDir.path,
        'ng_rec_${const Uuid().v4()}.m4a',
      );

      await _startForegroundMicService();

      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 96000,
          sampleRate: 44100,
          numChannels: 1,
        ),
        path: outPath,
      );

      _emit(RecordingState(
        phase: RecordingPhase.recording,
        elapsedSeconds: 0,
        normalizedAmplitude: 0.0,
        filePath: outPath,
      ));

      _startTimers();
    } catch (e) {
      await _stopForegroundMicService();
      _emit(_state.copyWith(
        phase: RecordingPhase.idle,
        errorMessage: 'Failed to start recording: $e',
      ));
    }
  }

  void _startTimers() {
    _elapsedTimer?.cancel();
    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_state.phase == RecordingPhase.recording) {
        _emit(_state.copyWith(elapsedSeconds: _state.elapsedSeconds + 1));
      }
    });

    _ampSub?.cancel();
    _ampSub = _recorder
        .onAmplitudeChanged(const Duration(milliseconds: 120))
        .listen((amp) {
      if (_state.phase != RecordingPhase.recording) return;
      // dBFS typically ranges -60..0; normalize to 0..1
      final norm = ((amp.current + 55.0) / 55.0).clamp(0.05, 1.0);
      _emit(_state.copyWith(normalizedAmplitude: norm));
    });
  }

  Future<void> pause() async {
    if (_state.phase != RecordingPhase.recording) return;
    try {
      await _recorder.pause();
      _emit(_state.copyWith(
        phase: RecordingPhase.paused,
        normalizedAmplitude: 0.0,
      ));
    } catch (e) {
      _emit(_state.copyWith(errorMessage: 'Could not pause recording: $e'));
    }
  }

  Future<void> resume() async {
    if (_state.phase != RecordingPhase.paused) return;
    try {
      await _recorder.resume();
      _emit(_state.copyWith(phase: RecordingPhase.recording));
    } catch (e) {
      _emit(_state.copyWith(errorMessage: 'Could not resume recording: $e'));
    }
  }

  /// Stops recording, shuts down foreground service, validates non-empty &
  /// `<= 25 MiB`, and returns `({File file, int durationSeconds})` or `null` on error.
  Future<({File file, int durationSeconds})?> stopAndValidate() async {
    if (!_state.isActive) return null;
    final duration = _state.elapsedSeconds;
    final recordedPath = _state.filePath;

    _emit(_state.copyWith(phase: RecordingPhase.stopping, clearError: true));
    _elapsedTimer?.cancel();
    await _ampSub?.cancel();

    String? finalPath;
    try {
      finalPath = await _recorder.stop();
    } catch (e) {
      await _stopForegroundMicService();
      _emit(_state.copyWith(
        phase: RecordingPhase.idle,
        errorMessage: 'Failed to finalize audio file: $e',
      ));
      return null;
    }

    await _stopForegroundMicService();

    final resolvedPath = finalPath ?? recordedPath;
    if (resolvedPath == null || resolvedPath.isEmpty || duration <= 0) {
      await _deleteFileSafe(resolvedPath);
      _emit(const RecordingState(
        phase: RecordingPhase.idle,
        errorMessage: 'Recording was too short (0 seconds). Please try again.',
      ));
      return null;
    }

    final file = File(resolvedPath);
    if (!await file.exists()) {
      _emit(const RecordingState(
        phase: RecordingPhase.idle,
        errorMessage: 'Recorded audio file could not be found.',
      ));
      return null;
    }

    final byteLength = await file.length();
    if (byteLength <= 0) {
      await _deleteFileSafe(resolvedPath);
      _emit(const RecordingState(
        phase: RecordingPhase.idle,
        errorMessage: 'Recorded audio file is empty (0 bytes).',
      ));
      return null;
    }

    if (byteLength > AppConstants.maxAudioBytes) {
      await _deleteFileSafe(resolvedPath);
      _emit(const RecordingState(
        phase: RecordingPhase.idle,
        errorMessage:
            'Recording exceeds the 25 MB limit. Please record a shorter session.',
      ));
      return null;
    }

    _emit(const RecordingState(phase: RecordingPhase.idle));
    return (file: file, durationSeconds: duration);
  }

  Future<void> cancelRecording() async {
    final path = _state.filePath;
    _elapsedTimer?.cancel();
    await _ampSub?.cancel();
    try {
      await _recorder.cancel();
    } catch (_) {}
    await _stopForegroundMicService();
    await _deleteFileSafe(path);
    _emit(const RecordingState(phase: RecordingPhase.idle));
  }

  Future<void> _deleteFileSafe(String? path) async {
    if (path == null || path.isEmpty) return;
    try {
      final f = File(path);
      if (await f.exists()) {
        await f.delete();
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    final orphanPath = _state.isActive ? _state.filePath : null;
    _disposed = true;
    _elapsedTimer?.cancel();
    _ampSub?.cancel();
    unawaited(_stopForegroundMicService());
    unawaited(_recorder.dispose());
    unawaited(_deleteFileSafe(orphanPath));
    super.dispose();
  }
}
