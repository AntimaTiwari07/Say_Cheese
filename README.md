# Say Cheese 📸

Flutter + Material 3 front end for the Say Cheese smart camera app. This
project is a **fully navigable, production-styled UI** running on mock
data. No backend calls are wired yet — that happens one feature at a time,
per the plan below.

## Run it

```
flutter pub get
flutter run
```

Everything works standalone: Home → 7 capture modes → Gallery → Settings,
all with real navigation, animations, and state (in-memory + SharedPreferences).

## Folder structure

```
lib/
  core/
    theme/       # colors, typography, ThemeData
    routing/     # go_router config + route names
    widgets/     # shared widgets (ModeCard, ShutterButton, StatusBanner, ...)
    utils/
  models/        # CaptureMode, PhotoItem, SettingsModel, PoseReference
  state/         # ChangeNotifier providers (settings, gallery, connection)
  services/      # BackendApiService contract (stub, throws UnimplementedError)
  features/
    home/
    timer_camera/
    pose_recommendation/
    gesture_camera/
    smile_detection/
    voice_capture/
    video_recording/
    ai_enhancement/
    gallery/
    settings/
    shell/       # bottom-nav scaffold (Capture / Gallery / Settings)
```

## Design notes

- **One-handed use**: every camera screen keeps its primary action (the
  shutter button) bottom-center, with secondary controls in a bottom
  sheet-style bar rather than a top app bar that requires a stretch.
- **Preview vs Live**: every capture mode shows a `StatusBanner` so it's
  always obvious whether you're looking at mock UI or a live backend feed.
  `CaptureMode.isLive` flips to `true` per mode as it's wired up.
- **State management**: `provider` + `ChangeNotifier`. Simple, testable,
  no codegen — easy to swap for Riverpod later if you want.

## ⚠️ Important architecture note before Step 1

Your existing Python scripts (`camera/camera.py`, `app.py`, etc.) are
**desktop** programs: they open `cv2.VideoCapture(0)`, show `cv2.imshow`
windows, and use `os.startfile()`. That's a different shape than a mobile
app talking to a service.

To connect the Flutter app to this logic, the Python side needs to become
a small **API/service layer** (FastAPI or Flask + WebSockets) that exposes
the actions your loops currently perform inline — e.g. `POST /capture`
instead of calling `save_picture()` inline, a `/gesture/stream` WebSocket
instead of printing to console, etc. `lib/services/backend_api_service.dart`
already defines that contract so the UI doesn't have to change later.

There are two common setups — which matches your plan?

1. **PC-tethered**: the phone runs the Flutter app; your Windows PC runs
   the Python service (with the real webcam) on the local network. Flutter
   streams control commands over HTTP/WebSocket and receives frames back.
2. **On-device**: the phone's *own* camera is used, and gesture/smile/pose
   detection run on-device via `google_mlkit` / `tflite_flutter` packages
   (a rewrite of the MediaPipe logic for mobile) — no PC required at
   capture time.

Both are buildable with the current UI, but the answer changes what
Step 1 (Timer Camera) actually connects to.

## Integration roadmap (one feature per step)

1. Timer Camera — capture endpoint / on-device camera capture
2. Pose Recommendation — pose similarity scoring
3. Gesture Camera — gesture stream
4. Smile Detection — smile stream
5. Voice Capture — voice command stream
6. Gallery — real media listing from device/backend storage
7. AI Enhancement — GFPGAN enhance endpoint
8. Video Recording — start/stop recording endpoints
9. Settings — backend host/port, persisted feature flags
