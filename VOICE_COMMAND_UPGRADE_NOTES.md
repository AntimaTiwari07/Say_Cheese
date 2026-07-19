# Voice command + recognition hardening (this update)

Scope: only the voice-command execution pipeline and the Android speech
bridge were touched. No screens were redesigned, no existing working
feature (navigation commands, flash/zoom/switch-camera, pose suggestions,
video start/stop, Groq fallback) was removed — everything below is
additive or fixes a specific bug.

## 1. Multi-photo commands ("click my 5 photos") now actually take N photos

**Root cause of the original bug:** `CameraCommand` had no field for a
photo count at all, and `VoiceCommandParser` never looked for a number —
so "click my 5 photos" parsed to a bare `capture_photo` action and only
ever took one photo.

**Fixed with:**
- `lib/models/camera_command.dart` — added `count`, `intervalSeconds`,
  and `confidence` fields (`resolvedCount` clamps to 1–50 so a
  misheard/garbled number can never wedge the camera in a huge run).
- `lib/models/capture_sequence.dart` — **new file**. A tiny immutable
  `CaptureSequence` (total / lead-in delay / interval) built from a
  parsed command plus the user's Settings defaults — this is the
  "CaptureSequence" the spec asked for.
- `lib/services/voice_command_parser.dart` — added digit ("5 photos") and
  spoken-word ("five pictures", "a couple of selfies", "one picture")
  quantity extraction, anchored to photo nouns first (most reliable),
  falling back to a bare number in the sentence. Verified against every
  example in the brief: "Click my 5 photos", "Take 3 photos", "Capture
  five pictures", "Click 10 selfies", "Take one picture".
- `lib/controllers/voice_capture_controller.dart` — `capture_photo` now
  always runs through `_executeCaptureSequence`, which:
  - runs the self-timer countdown **once**, before the first shot only
    (matches the existing Pro Timer "burst" behavior) — not repeated
    before every single shot;
  - fully `await`s each `cameraService.capturePhoto()` before starting
    the next one, so a shot can never begin while the previous one is
    still writing to disk;
  - waits `intervalSeconds` between shots (spoken value if given,
    otherwise the new `SettingsModel.burstIntervalSeconds`, default 2s);
  - runs entirely inside the same `_handlingCommand` guard that was
    already blocking re-entrant commands, so a sequence can never be
    interrupted by another recognized phrase — the next voice command
    literally cannot be processed until the whole sequence finishes.
  - A plain single "click"/"cheese" keeps its original **instant**
    capture behavior (no new default wait) — the selected timer only
    becomes the default lead-in once a real multi-photo sequence is
    requested, so this doesn't change the feel of the most common case.

## 2. Command parser: confidence scoring + stricter photo/video separation

- Every phrase match now returns a `confidence` (0–1) based on how
  specific the matched phrase was — a 3+ word phrase scores 0.95, a bare
  single-word trigger like "click" scores 0.65, and an explicit quantity
  match ("5 photos") is always boosted to 0.95 regardless, since stating
  a number is a very strong signal of real intent.
- Matching is now word-boundary based (`(?<![a-z0-9])phrase(?![a-z0-9])`)
  instead of plain `String.contains`, so a trigger can't fire on part of
  an unrelated longer word.
- Video phrases are matched in a dedicated pass **before** photo phrases
  (previously they were just two entries in the same map with no
  ordering guarantee), and a bare "record" trigger was added so "record
  for 20 seconds" is recognized without needing the word "video".
- `VoiceCaptureController` treats a low-confidence single-keyword local
  match as "worth a second opinion": it still tries Groq first (when
  configured) to disambiguate, and only falls back to executing the
  local guess if Groq is unavailable/unconfigured — so the app never
  just does nothing because of a rough offline match.
- `GroqService`'s system prompt was extended with the `count`/`interval`
  fields and explicit photo-vs-video disambiguation guidance, so the LLM
  fallback path produces the same quantity-aware commands the offline
  parser does.

## 3. Voice recognition: continuous listening, restart-on-error, noise filtering

**Root cause of "stops listening" / "random failures":**
`SpeechBridge.kt`'s `onError` only ever auto-restarted the listening
window for `ERROR_NO_MATCH` / `ERROR_SPEECH_TIMEOUT`. Every other error —
`ERROR_AUDIO`, `ERROR_RECOGNIZER_BUSY`, `ERROR_NETWORK`,
`ERROR_NETWORK_TIMEOUT`, `ERROR_SERVER` (once past the offline retry) —
immediately surfaced an error to Dart and **stopped**, even though
`keepListening` was still `true`. Any transient audio hiccup or a
recognizer that was briefly busy permanently killed the session.

**Fixed in `SpeechBridge.kt`:**
- Those transient errors now auto-restart the listening window with a
  small growing backoff (150ms × consecutive-error-count, capped at 2s),
  exactly like the existing no-match/timeout path — continuous,
  wake-word-free listening now actually stays continuous.
- Only a genuine, unfixable problem (missing mic permission) or **6
  consecutive** transient failures with zero successful results in
  between now surfaces an error and stops — so a truly broken
  mic/device still tells the user, instead of retrying forever.
- Requests per-result confidence scores from the recognizer
  (`EXTRA_CONFIDENCE_SCORES`) and forwards them up to Dart.

**Fixed in `speech_service.dart` / `voice_capture_controller.dart`:**
- `onResult` now carries an optional `confidence`; a final result with a
  recognizer confidence below 0.35 is treated as noise and silently
  ignored (no command executed) instead of acting on a guess.
- Duplicate-command detection now normalizes text (lowercase, collapsed
  whitespace, trailing punctuation stripped) before comparing, so
  "Click!" and "click" within the debounce window are correctly treated
  as the same command instead of double-firing.
- Partial results still only ever update the on-screen live text — only
  a finalized (`isFinal`) recognition can trigger execution, and only
  one command is ever "in flight" at a time (`_handlingCommand`), so the
  same command can never execute twice concurrently.

## Also added (small, additive)

- `SettingsModel.burstIntervalSeconds` (default 2s) — new persisted
  setting backing the interval described above. Existing settings JSON
  without this key still loads fine (defaults applied).

## Not touched

Pro Timer Camera's own burst logic, Gesture Camera, Gallery, Pose
Recommendation/Smile Detection, navigation routes, and the rest of the
UI are unchanged.
