import 'dart:async';

/// Which capture flow the Pro Timer Camera is running.
enum TimerCaptureKind { photo, video }

/// What the sequence is doing right now, driving the overlay UI.
enum TimerSeqPhase { idle, countdown, capturing, recording, done }

/// Callbacks the screen supplies so the controller stays UI-agnostic and
/// doesn't need to know about CameraService/GalleryProvider directly.
class TimerSequenceCallbacks {
  final Future<void> Function(int index) capturePhoto;
  final Future<void> Function() startRecording;
  final Future<void> Function(int index) stopRecording;
  final Future<void> Function()? pauseRecording;
  final Future<void> Function()? resumeRecording;

  const TimerSequenceCallbacks({
    required this.capturePhoto,
    required this.startRecording,
    required this.stopRecording,
    this.pauseRecording,
    this.resumeRecording,
  });
}

/// Drives the "N → 2 → 1 → capture/record → repeat" flow described in the
/// Pro Timer Camera spec. Kept as a plain class (not ChangeNotifier) with a
/// simple [onUpdate] callback so the hosting StatefulWidget can just call
/// setState from it, matching this codebase's existing Timer-based style.
class ProTimerController {
  ProTimerController({required this.onUpdate});

  final void Function() onUpdate;

  TimerCaptureKind kind = TimerCaptureKind.photo;

  /// Countdown length in seconds before each capture. 0 means "Off".
  int countdownSeconds = 3;

  /// Photo mode.
  int photoCount = 5;

  /// Video mode.
  int clipDurationSeconds = 5;
  int clipCount = 3;

  /// Gap between consecutive shots/clips, applied after a capture finishes
  /// and before the next countdown begins. 0 means back-to-back.
  int intervalSeconds = 0;

  TimerSeqPhase phase = TimerSeqPhase.idle;
  bool isPaused = false;

  /// 1-based index of the photo/clip currently in progress (or just done).
  int currentItem = 0;
  int? countdownValue;
  int? recordingRemaining;

  bool _cancelled = false;
  TimerSequenceCallbacks? _callbacks;

  int get totalItems => kind == TimerCaptureKind.photo ? photoCount : clipCount;
  bool get isRunning => phase != TimerSeqPhase.idle && phase != TimerSeqPhase.done;

  Future<void> start(TimerSequenceCallbacks callbacks) async {
    if (isRunning) return;
    _callbacks = callbacks;
    _cancelled = false;
    isPaused = false;
    currentItem = 0;
    final total = totalItems;

    if (kind == TimerCaptureKind.photo) {
      // Burst Capture: the countdown runs ONCE, then photos are captured
      // back-to-back — no per-shot countdown, interval, confirmation, or
      // preview — until `total` photos have been taken.
      
      for (int i = 1; i <= total && !_cancelled; i++) {
        currentItem = i;
        //run countdown after every capture
        await _runCountdown();
        if(_cancelled)break;
        phase = TimerSeqPhase.capturing;
        onUpdate();
        try {
          await callbacks.capturePhoto(i);
        } catch (_) {
          // Swallow so one failed shot doesn't kill the whole sequence.
        }
      }
    } else {
      for (int i = 1; i <= total; i++) {
        if (_cancelled) break;
        currentItem = i;

        await _runCountdown();
        if (_cancelled) break;

        phase = TimerSeqPhase.recording;
        onUpdate();
        try {
          await callbacks.startRecording();
          await _runRecordingTimer();
          await callbacks.stopRecording(i);
        } catch (_) {
          // Same — keep the sequence alive.
        }

        if (_cancelled) break;
        if (i < total && intervalSeconds > 0) {
          await _pausableDelay(Duration(seconds: intervalSeconds));
        }
      }
    }

    phase = _cancelled ? TimerSeqPhase.idle : TimerSeqPhase.done;
    isPaused = false;
    countdownValue = null;
    recordingRemaining = null;
    _callbacks = null;
    onUpdate();
  }

  Future<void> _runCountdown() async {
    if (countdownSeconds <= 0) {
      countdownValue = null;
      return;
    }
    phase = TimerSeqPhase.countdown;
    for (int v = countdownSeconds; v >= 1; v--) {
      if (_cancelled) return;
      countdownValue = v;
      onUpdate();
      await _pausableDelay(const Duration(seconds: 1));
      if (_cancelled) return;
    }
    countdownValue = null;
  }

  Future<void> _runRecordingTimer() async {
    for (int r = clipDurationSeconds; r >= 1; r--) {
      if (_cancelled) return;
      recordingRemaining = r;
      onUpdate();
      await _pausableDelay(const Duration(seconds: 1));
      if (_cancelled) return;
    }
    recordingRemaining = 0;
  }

  /// Waits [full], but freezes while [isPaused] is true and bails out early
  /// if [_cancelled] flips on mid-wait.
  Future<void> _pausableDelay(Duration full) async {
    const step = Duration(milliseconds: 100);
    var remaining = full;
    while (remaining > Duration.zero) {
      if (_cancelled) return;
      await Future.delayed(step);
      if (_cancelled) return;
      if (!isPaused) remaining -= step;
    }
  }

  void pause() {
    if (!isRunning || isPaused) return;
    isPaused = true;
    if (phase == TimerSeqPhase.recording) {
      _callbacks?.pauseRecording?.call();
    }
    onUpdate();
  }

  void resume() {
    if (!isRunning || !isPaused) return;
    isPaused = false;
    if (phase == TimerSeqPhase.recording) {
      _callbacks?.resumeRecording?.call();
    }
    onUpdate();
  }

  void cancel() {
    _cancelled = true;
    isPaused = false;
    phase = TimerSeqPhase.idle;
    countdownValue = null;
    recordingRemaining = null;
    onUpdate();
  }

  /// Resets a finished/cancelled run back to the settings-editable state.
  void reset() {
    phase = TimerSeqPhase.idle;
    currentItem = 0;
    countdownValue = null;
    recordingRemaining = null;
    isPaused = false;
    _cancelled = false;
    onUpdate();
  }
}
