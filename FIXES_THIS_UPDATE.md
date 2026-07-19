# What changed in this update

## 1. Groq API key now comes from a `.env` file (no more PC/USB dependency)

- Added `flutter_dotenv` and a `.env` file at the project root (already
  created, currently empty — paste your real key in as
  `GROQ_API_KEY=your_key_here` and do a full restart, not hot reload).
- `.env` is bundled as a Flutter asset (`pubspec.yaml`), so it's read from
  inside the installed APK — you never need `--dart-define` or a PC
  connection for the key to be available.
- `lib/services/app_config.dart` now reads `.env` first, and still falls
  back to `--dart-define=GROQ_API_KEY=...` if you ever want that for CI.
- `.env` is git-ignored; `.env.example` shows the expected format.
- **Run `flutter pub get` once after unzipping** so the new dependency
  resolves — this couldn't be run for you here (no network access to
  pub.dev in this environment).

## 2. Voice capture — the real cause of "fails without USB", fixed

The native Android bridge (`SpeechBridge.kt`) was only ever using Android's
**cloud** speech recognizer, which needs an active internet connection.
If your phone had no SIM/Wi-Fi and was only getting internet through the
PC over USB, unplugging the cable killed that connection and recognition
failed outright — nothing to do with Flutter or Groq.

Fixed by making it prefer **on-device** recognition first
(`EXTRA_PREFER_OFFLINE`), which needs no internet and no PC at all, as
long as your phone has an offline language pack installed (Settings →
System → Languages & input → On-device speech recognition — download your
language once, it's free). If a device has no offline pack, it now
silently retries once with the normal cloud recognizer instead of just
failing, so it still works as long as you do have internet at that point.

Also loosened the silence-timing thresholds so quieter, more distant
speech has longer to finish before the recognizer decides you're done —
this directly addresses "listen from distance."

## 3. Gesture Camera — the "I Love You" recording hang, fixed

Root cause: starting a recording stopped the camera's analysis stream
entirely (a real constraint of most camera stacks), so **no gesture could
ever be seen again until you exited the app** — including the "Closed
fist" gesture meant to stop it.

Fixed with two layers:
- It now asks the camera plugin to keep delivering analysis frames
  *during* recording (`startVideoRecording(onAvailable: ...)`), so
  "Closed fist" can stop the recording normally on most devices.
- Because a few device/driver combinations still refuse to do video +
  analysis at once, there are now two guaranteed ways out regardless:
  a visible **Stop** button shown on-screen the whole time you're
  recording, and a 60-second hard auto-stop safety timer. You will never
  need to force-close the app again.

## 4. Voice commands — expanded coverage

`lib/services/voice_command_parser.dart` (offline, instant) and the Groq
fallback (`lib/services/groq_service.dart`) now both understand:

- Durations spoken naturally: "make a video of 3 sec", "make a 3 second
  clip", "record a video for 10 seconds" — parsed offline via regex, no
  network needed.
- Navigation: "open gesture camera", "open timer camera", "open pose
  recommendation", "open smile detection", "open voice capture", "open
  gallery", "open settings", "go home."
- Pose suggestions: "suggest me some standing poses", "pose ideas" — this
  one always needs Groq (it's a generated answer, not a command), and
  shows the reply as text in the same green status pill the other
  confirmations use.
- All previously-working commands (capture/selfie, flash on/off, switch
  camera, zoom in/out, start/stop recording) are unchanged.

## 5. Already correct, left as-is (checked, no bug found)

- **Photo/video quality**: every screen already requests
  `ResolutionPreset.max` (the device's highest supported resolution) —
  Gesture Camera is the only screen that temporarily drops to `low` for
  the *live preview/gesture-analysis* feed, and switches back to `max`
  immediately before it actually captures a photo or video. This was
  already correct.
- **Lazy per-feature model loading**: gesture (MediaPipe), pose, and
  smile (ML Kit) detectors are already only created/initialized when
  their screen opens, and gesture's native model is explicitly released
  (`deactivate()`) when you leave that screen. Nothing loads at app
  startup.
- **Picking your own reference photos**: Pose Recommendation already lets
  you upload your own reference photos from your gallery
  (`image_picker`'s multi-select) to pose-match against — I didn't see
  any photos attached in this conversation (only the project zip), so
  there was nothing new to wire up here. If you meant a specific new
  photo-selection flow, tell me more and I'll build it.

## Still worth knowing

- The `onAvailable` concurrent-recording API is a real, documented part
  of the `camera` plugin, but it's known to throw
  `CameraException("Function not implemented", ...)` on some older/OEM
  camera stacks — that's exactly why the Stop button + auto-stop timer
  exist as a guaranteed fallback rather than assuming it always works.
- This was fixed by reading and reasoning through the actual source
  (Dart + the Kotlin native bridge), not by guessing — but it hasn't
  been run on a physical device from this environment, so please test
  the gesture-recording flow and voice capture on your phone and let me
  know if anything still misbehaves.
