# AI Pose Guidance — what was added

A real-time AI Pose Guidance feature, fully opt-in: it only runs when the
user switches on **"AI Pose Guidance"** in the Pose Recommendation setup
panel. Leave it off and the screen behaves exactly as it did before — same
timer/countdown flow, same UI, same everything.

## New files (all under `lib/services/pose_guidance/`)

| File | Responsibility |
|---|---|
| `pose_frame.dart` | Pure-Dart model: 33 landmark names, `LandmarkPoint`, `PoseFrame`. |
| `pose_detector_service.dart` | Wraps `google_mlkit_pose_detection` (BlazePose — the same 33-point topology as MediaPipe Pose) to extract all 33 landmarks from a reference photo or a live camera frame, normalizes them, and derives 8 joint angles. Uses its own `PoseDetector` instances, separate from the existing `PoseService`. |
| `body_part.dart` | `BodyPart` / `Deviation` enums used to talk about "which part, which direction". |
| `pose_comparator.dart` | Diffs two `PoseFrame`s into per-body-part `PartDeviation`s (dx/dy/dz + angle). |
| `similarity_calculator.dart` | Turns the diff into a 0-100 overall score (20% landmark / 80% angle, matching the existing `PoseService` weighting) plus a 0-100 score per body part. |
| `guidance_messages.dart` | The local rule bank — 65 predefined guidance sentences across head, torso, shoulders, hips, elbows, wrists, knees, and ankles. |
| `rule_engine.dart` | Purely arithmetic: picks the single highest-priority message for the current frame. No network, no LLM — this is what keeps guidance instant every frame. |
| `guidance_generator.dart` | De-dupes the rule engine's output (UI only updates on an actual change) and optionally, in the background and rate-limited, asks Groq to rephrase the chosen sentence more naturally. Never on the per-frame path. |
| `auto_capture_controller.dart` | Small state machine: fires once the similarity score is sustained at/above the configurable threshold, with a cooldown. |
| `pose_guidance_controller.dart` | Orchestrates all of the above behind a `ChangeNotifier`, throttled to ~25-30 FPS worth of analysis, never overlapping frames. |

Plus one UI file: `lib/features/pose_recommendation/widgets/ai_guidance_overlay.dart`
— the score ring + guidance bubble + manual "Capture" button.

## Additive edit to an existing file

`lib/services/groq_service.dart` gained one new method, `rewriteGuidance()`,
used only by `guidance_generator.dart`. Nothing existing in that file was
changed.

## Integration in `pose_recommendation_screen.dart`

- New setup-panel toggle, **"AI Pose Guidance"**, off by default, plus a
  configurable auto-capture threshold slider (70-98%, default 90%) shown
  only while it's on.
- `_onFrame` feeds the new controller at its own throttled rate
  independent of — and unconditionally alongside — the existing 5fps match
  loop; when the toggle is off this is a single `if (false)` check.
- `_runSequence`'s per-pose loop now branches: AI Guidance on → the new
  `_runAiGuidedCapture()`; off → the original countdown/capture code,
  byte-for-byte unchanged.
- Everything else (retake flow, review screen, shadow overlay, grid,
  gallery save, etc.) is untouched.
