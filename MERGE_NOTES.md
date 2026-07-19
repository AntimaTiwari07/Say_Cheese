# Merge Notes — Backend Update → Base UI

This project is `say_cheese_flutter.zip` (base UI) with the backend logic
from `say_cheese_backend_update(4).zip` merged in. **No screens, routes,
themes, widgets, or navigation were regenerated.** Every file below was
either left untouched or had backend/state logic added on top of the
existing widget tree.

## What changed vs. the base UI project

Replaced (verified: same `Scaffold`/layout structure, only added camera
controllers, permission handling, service calls, and error/status
surfaces on top of the existing widgets):

- `lib/features/timer_camera/timer_camera_screen.dart`
- `lib/features/gesture_camera/gesture_camera_screen.dart`
- `lib/features/pose_recommendation/pose_recommendation_screen.dart`
- `lib/features/smile_detection/smile_detection_screen.dart`
- `lib/features/video_recording/video_recording_screen.dart`
- `lib/features/gallery/gallery_screen.dart`
- `lib/features/gallery/photo_detail_screen.dart`
- `lib/features/voice_capture/voice_capture_screen.dart` — this one gained
  real functional elements the mock didn't need (mic tap-to-toggle, a
  camera controls bar, error/permission banners, an "AI thinking"
  indicator, a recognized-text card). Same color system, same
  `CameraTopBar`/`StatusBanner`/pulse-animation widgets as before — the
  additions are things the feature can't work without, not a redesign.

Added (new files, no base equivalent):

- `lib/controllers/voice_capture_controller.dart`
- `lib/services/{app_config,camera_service,gallery_service,gesture_service,groq_service,ml_kit_image_utils,pose_service,smile_service,speech_service,voice_command_parser}.dart`
- `lib/models/camera_command.dart`
- `assets/pose_data/pose{1,2,3}.json` (placeholders — swap for your real
  pose reference data)
- `android/app/src/main/kotlin/com/example/say_cheese/GestureBridge.kt`

Additive edits only (verified line-by-line, nothing removed/renamed):

- `lib/models/capture_mode.dart` — added `isLive: true` flags per mode
- `lib/models/pose_reference.dart` — added optional `jsonAssetPath` field
- `lib/state/gallery_provider.dart` — added `loadFromDevice()`, real file
  deletion in `remove()`, `hasLoadedFromDevice` getter
- `pubspec.yaml` — added ML Kit, `speech_to_text`, `path_provider` deps
  and the `assets/pose_data/` asset entry; every dependency from the base
  pubspec is preserved

## Untouched (confirmed byte-identical, not part of the update)

`app.dart`, `main.dart`, `core/routing/*`, `core/theme/*`, `core/widgets/*`,
`features/home/home_screen.dart`, `features/settings/settings_screen.dart`,
`features/shell/main_shell.dart`, `features/ai_enhancement/*`,
`models/photo_item.dart`, `models/settings_model.dart`,
`state/connection_provider.dart`, `state/settings_provider.dart`,
`services/backend_api_service.dart`.

## Conflicts found & how they were resolved

There were no real conflicts — the update package was already written as
a set of drop-in additive replacements against this exact base UI (same
widget names, same imports, same file paths). Each replaced screen was
diffed against its base counterpart to confirm the `Scaffold`/layout
structure was unchanged before accepting it. `pubspec.yaml` was a clean
superset (union of dependencies), so it was taken as-is.

## Manual steps still required (not included in the update ZIP)

This base project ships **without native platform folders**
(`android/`, `ios/`, etc. don't exist yet — check `README.md`'s
"Run it" section). Before this builds on a device:

1. Run `flutter create .` in the project root to generate the missing
   platform projects (this won't touch `lib/`, `pubspec.yaml`, or
   anything already present).
2. Add to `android/app/src/main/AndroidManifest.xml` inside `<manifest>`
   (above `<application>`):
   ```xml
   <uses-permission android:name="android.permission.CAMERA" />
   <uses-permission android:name="android.permission.RECORD_AUDIO" />
   <uses-permission android:name="android.permission.INTERNET" />
   ```
   and, if targeting SDK 30+, also add (inside `<manifest>`, outside
   `<application>`):
   ```xml
   <queries>
       <intent>
           <action android:name="android.speech.RecognitionService" />
       </intent>
   </queries>
   ```
3. `GestureBridge.kt` is already staged at
   `android/app/src/main/kotlin/com/example/say_cheese/GestureBridge.kt`.
   It still needs to be **registered as a MethodChannel handler in
   `MainActivity.kt`** (channel name: `say_cheese/gesture`), plus the
   MediaPipe Tasks Gradle dependency and the on-device gesture model
   asset — the update's `INSTRUCTIONS.md` says these were "from an
   earlier bundle" that wasn't part of this ZIP, so they weren't
   available to merge here.
4. `GroqService` needs a Groq API key at build/run time — it's never
   hardcoded:
   ```bash
   flutter run --dart-define=GROQ_API_KEY=your_key_here
   ```
   Without it, voice commands still work via the offline
   `VoiceCommandParser`; only the LLM fallback is disabled (handled
   gracefully, no crash).
5. `assets/pose_data/*.json` are placeholders — replace with your real
   pose reference data for Pose Recommendation's similarity scoring to
   be meaningful.

## Redesign — Pose Recommendation & Burst Capture (this update)

**Pose Recommendation** (`lib/features/pose_recommendation/pose_recommendation_screen.dart`)
rewritten around a 3-phase flow instead of the old "pick a bundled pose,
manually shoot" screen:
1. **Setup** — user uploads reference photos from Gallery/Google Photos
   (`image_picker`'s `pickMultiImage()`), then picks a timer (2/3/5/10s
   presets or custom, default 3s) and a photo count (capped to the
   number of uploaded references).
2. **Capturing** — one reference pose is shown at a time; after each
   timer interval the app auto-captures and advances to the next pose,
   with no per-photo confirmation/preview, until the selected count is
   reached.
3. **Review** — a single grid of all captured photos with match scores;
   low-scoring shots are pre-selected (user can change any selection)
   for **Retake Selected**, which re-runs the same show-pose→timer→
   auto-capture loop for just those slots and returns to Review, or
   **No Retake · Save**, which saves every kept photo to the gallery.

`services/pose_service.dart` gained `loadReferenceFromImageFile()`,
which extracts a body-pose or face reference directly from an uploaded
photo (via a second, single-image-mode pair of ML Kit detectors) instead
of the old bundled `assets/pose_data/*.json`. The bundled JSON assets,
`PoseReference` model, and `loadReference(assetPath)` are left in place
but are no longer used by this screen.

**Burst Capture** — this is the "Photo" mode of Timer Camera
(`lib/features/timer_camera/pro_timer_controller.dart`). Previously it
ran a countdown before *every* shot with an optional gap in between.
Photo mode now runs the countdown **once**, then captures continuously
back-to-back with no per-shot countdown/interval/confirmation until the
selected count is reached — kept fully independent from Pose
Recommendation's own capture loop. Video mode (per-clip countdown +
interval) is unchanged. The now-inapplicable "Interval Between Shots"
control is hidden in `widgets/timer_settings_sheet.dart` for Photo mode
(still shown, as "Interval Between Clips", for Video mode).

Added dependency: `image_picker` (pubspec.yaml), used only for the
Pose Recommendation upload step.
