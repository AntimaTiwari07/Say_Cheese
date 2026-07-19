// lib/services/pose_guidance/guidance_messages.dart
//
// NEW FILE — part of the AI Pose Guidance module.
//
// The local rule bank: every (BodyPart, Deviation) combination the rule
// engine can react to, and the exact instant-feedback sentence to show
// for it. This is data, not logic — RuleEngine (rule_engine.dart) is what
// picks which single entry to surface on a given frame. Kept as a flat
// list (not nested per-part maps) so it's trivial to scan, extend, or
// hand to product/UX for copy review — 60 entries, comfortably over the
// "50+ reusable messages" requirement.
import 'body_part.dart';

class GuidanceMessage {
  final String id;
  final BodyPart part;
  final Deviation deviation;
  final String text;

  /// Lower number = shown first when multiple parts are off at once.
  /// 1: head/torso/overall framing, 2: shoulders/hips, 3: elbows/wrists,
  /// 4: knees/ankles, 5: polish (expression/stillness).
  final int priority;

  const GuidanceMessage({
    required this.id,
    required this.part,
    required this.deviation,
    required this.text,
    required this.priority,
  });
}

/// The full local rule bank. NO network/LLM calls happen to produce any of
/// these — they're picked purely by RuleEngine's geometric comparison, so
/// guidance stays instant every frame (requirement: rule engine only for
/// real-time inference).
const List<GuidanceMessage> kGuidanceBank = [
  // ---- Detection confidence (priority 0 — beats everything else; see
  // RuleEngine's confidence gate) ----
  GuidanceMessage(id: 'low_confidence_move_closer', part: BodyPart.torso, deviation: Deviation.up, text: 'Move slightly closer so I can see you clearly.', priority: 0),

  // ---- Head (priority 1) ----
  GuidanceMessage(id: 'head_tilt_left', part: BodyPart.head, deviation: Deviation.left, text: 'Tilt your head left.', priority: 1),
  GuidanceMessage(id: 'head_tilt_right', part: BodyPart.head, deviation: Deviation.right, text: 'Tilt your head right.', priority: 1),
  GuidanceMessage(id: 'head_turn_left', part: BodyPart.head, deviation: Deviation.rotateLeft, text: 'Turn your head slightly left.', priority: 1),
  GuidanceMessage(id: 'head_turn_right', part: BodyPart.head, deviation: Deviation.rotateRight, text: 'Turn your head slightly right.', priority: 1),
  GuidanceMessage(id: 'head_lift_chin', part: BodyPart.head, deviation: Deviation.up, text: 'Lift your chin a little.', priority: 1),
  GuidanceMessage(id: 'head_lower_chin', part: BodyPart.head, deviation: Deviation.down, text: 'Lower your chin slightly.', priority: 1),

  // ---- Torso / overall framing (priority 1) ----
  GuidanceMessage(id: 'torso_straighten_back', part: BodyPart.torso, deviation: Deviation.straighten, text: 'Straighten your back.', priority: 1),
  GuidanceMessage(id: 'torso_lean_forward', part: BodyPart.torso, deviation: Deviation.forward, text: 'Lean slightly forward.', priority: 1),
  GuidanceMessage(id: 'torso_lean_backward', part: BodyPart.torso, deviation: Deviation.backward, text: 'Lean slightly backward.', priority: 1),
  GuidanceMessage(id: 'torso_rotate_left', part: BodyPart.torso, deviation: Deviation.rotateLeft, text: 'Rotate your body left.', priority: 1),
  GuidanceMessage(id: 'torso_rotate_right', part: BodyPart.torso, deviation: Deviation.rotateRight, text: 'Rotate your body right.', priority: 1),
  GuidanceMessage(id: 'torso_step_left', part: BodyPart.torso, deviation: Deviation.left, text: 'Step slightly left.', priority: 1),
  GuidanceMessage(id: 'torso_step_right', part: BodyPart.torso, deviation: Deviation.right, text: 'Step slightly right.', priority: 1),
  GuidanceMessage(id: 'torso_move_closer', part: BodyPart.torso, deviation: Deviation.up, text: 'Move closer to the camera.', priority: 1),
  GuidanceMessage(id: 'torso_move_farther', part: BodyPart.torso, deviation: Deviation.down, text: 'Move a little farther back.', priority: 1),

  // ---- Shoulders (priority 2) ----
  GuidanceMessage(id: 'l_shoulder_raise', part: BodyPart.leftShoulder, deviation: Deviation.up, text: 'Raise your left shoulder.', priority: 2),
  GuidanceMessage(id: 'l_shoulder_lower', part: BodyPart.leftShoulder, deviation: Deviation.down, text: 'Lower your left shoulder.', priority: 2),
  GuidanceMessage(id: 'r_shoulder_raise', part: BodyPart.rightShoulder, deviation: Deviation.up, text: 'Raise your right shoulder.', priority: 2),
  GuidanceMessage(id: 'r_shoulder_lower', part: BodyPart.rightShoulder, deviation: Deviation.down, text: 'Lower your right shoulder.', priority: 2),
  GuidanceMessage(id: 'l_shoulder_relax', part: BodyPart.leftShoulder, deviation: Deviation.bendMore, text: 'Relax your left shoulder.', priority: 2),
  GuidanceMessage(id: 'r_shoulder_relax', part: BodyPart.rightShoulder, deviation: Deviation.bendMore, text: 'Relax your right shoulder.', priority: 2),
  GuidanceMessage(id: 'shoulders_level', part: BodyPart.leftShoulder, deviation: Deviation.straighten, text: 'Level your shoulders.', priority: 2),

  // ---- Hips (priority 2) ----
  GuidanceMessage(id: 'l_hip_shift', part: BodyPart.leftHip, deviation: Deviation.left, text: 'Shift your hips slightly left.', priority: 2),
  GuidanceMessage(id: 'r_hip_shift', part: BodyPart.rightHip, deviation: Deviation.right, text: 'Shift your hips slightly right.', priority: 2),
  GuidanceMessage(id: 'hips_rotate_left', part: BodyPart.leftHip, deviation: Deviation.rotateLeft, text: 'Square your hips to the camera.', priority: 2),
  GuidanceMessage(id: 'hips_rotate_right', part: BodyPart.rightHip, deviation: Deviation.rotateRight, text: 'Rotate your hips slightly right.', priority: 2),

  // ---- Elbows (priority 3) ----
  GuidanceMessage(id: 'l_elbow_bend', part: BodyPart.leftElbow, deviation: Deviation.bendMore, text: 'Bend your left elbow.', priority: 3),
  GuidanceMessage(id: 'l_elbow_straighten', part: BodyPart.leftElbow, deviation: Deviation.straighten, text: 'Straighten your left elbow.', priority: 3),
  GuidanceMessage(id: 'r_elbow_bend', part: BodyPart.rightElbow, deviation: Deviation.bendMore, text: 'Bend your right elbow.', priority: 3),
  GuidanceMessage(id: 'r_elbow_straighten', part: BodyPart.rightElbow, deviation: Deviation.straighten, text: 'Straighten your right elbow.', priority: 3),
  GuidanceMessage(id: 'l_elbow_tuck', part: BodyPart.leftElbow, deviation: Deviation.left, text: 'Tuck your left elbow in.', priority: 3),
  GuidanceMessage(id: 'r_elbow_tuck', part: BodyPart.rightElbow, deviation: Deviation.right, text: 'Tuck your right elbow in.', priority: 3),

  // ---- Wrists / hands (priority 3) ----
  GuidanceMessage(id: 'l_wrist_raise', part: BodyPart.leftWrist, deviation: Deviation.up, text: 'Raise your left hand.', priority: 3),
  GuidanceMessage(id: 'l_wrist_lower', part: BodyPart.leftWrist, deviation: Deviation.down, text: 'Lower your left hand.', priority: 3),
  GuidanceMessage(id: 'r_wrist_raise', part: BodyPart.rightWrist, deviation: Deviation.up, text: 'Raise your right hand.', priority: 3),
  GuidanceMessage(id: 'r_wrist_lower', part: BodyPart.rightWrist, deviation: Deviation.down, text: 'Lower your right hand.', priority: 3),
  GuidanceMessage(id: 'l_wrist_extend', part: BodyPart.leftWrist, deviation: Deviation.left, text: 'Extend your left arm.', priority: 3),
  GuidanceMessage(id: 'r_wrist_extend', part: BodyPart.rightWrist, deviation: Deviation.right, text: 'Extend your right arm.', priority: 3),
  GuidanceMessage(id: 'l_wrist_in', part: BodyPart.leftWrist, deviation: Deviation.right, text: 'Bring your left hand closer to your body.', priority: 3),
  GuidanceMessage(id: 'r_wrist_in', part: BodyPart.rightWrist, deviation: Deviation.left, text: 'Bring your right hand closer to your body.', priority: 3),

  // ---- Knees (priority 4) ----
  GuidanceMessage(id: 'l_knee_bend', part: BodyPart.leftKnee, deviation: Deviation.bendMore, text: 'Bend your left knee slightly.', priority: 4),
  GuidanceMessage(id: 'l_knee_straighten', part: BodyPart.leftKnee, deviation: Deviation.straighten, text: 'Straighten your left knee.', priority: 4),
  GuidanceMessage(id: 'r_knee_bend', part: BodyPart.rightKnee, deviation: Deviation.bendMore, text: 'Bend your right knee slightly.', priority: 4),
  GuidanceMessage(id: 'r_knee_straighten', part: BodyPart.rightKnee, deviation: Deviation.straighten, text: 'Straighten your right knee.', priority: 4),

  // ---- Ankles / feet (priority 4) ----
  GuidanceMessage(id: 'l_ankle_shift', part: BodyPart.leftAnkle, deviation: Deviation.left, text: 'Shift your weight onto your left foot.', priority: 4),
  GuidanceMessage(id: 'r_ankle_shift', part: BodyPart.rightAnkle, deviation: Deviation.right, text: 'Shift your weight onto your right foot.', priority: 4),
  GuidanceMessage(id: 'l_ankle_step', part: BodyPart.leftAnkle, deviation: Deviation.forward, text: 'Step your left foot forward slightly.', priority: 4),
  GuidanceMessage(id: 'r_ankle_step', part: BodyPart.rightAnkle, deviation: Deviation.forward, text: 'Step your right foot forward slightly.', priority: 4),

  // ---- Polish / hold (priority 5) ----
  GuidanceMessage(id: 'smile', part: BodyPart.head, deviation: Deviation.none, text: 'Smile!', priority: 5),
  GuidanceMessage(id: 'relax_face', part: BodyPart.head, deviation: Deviation.none, text: 'Relax your face a little.', priority: 5),
  GuidanceMessage(id: 'look_at_camera', part: BodyPart.head, deviation: Deviation.none, text: 'Look directly at the camera.', priority: 5),
  GuidanceMessage(id: 'stand_tall', part: BodyPart.torso, deviation: Deviation.none, text: 'Stand tall and relax your arms.', priority: 5),
  GuidanceMessage(id: 'hold_still', part: BodyPart.torso, deviation: Deviation.none, text: 'Hold still, almost there.', priority: 5),
  GuidanceMessage(id: 'great_match', part: BodyPart.torso, deviation: Deviation.none, text: 'Great pose! Hold it.', priority: 5),
  GuidanceMessage(id: 'perfect_match', part: BodyPart.torso, deviation: Deviation.none, text: 'Perfect match — capturing!', priority: 5),

  // ---- Extra fine-grained variants (keep the bank broad and reusable) ----
  GuidanceMessage(id: 'l_shoulder_forward', part: BodyPart.leftShoulder, deviation: Deviation.forward, text: 'Bring your left shoulder forward slightly.', priority: 2),
  GuidanceMessage(id: 'r_shoulder_forward', part: BodyPart.rightShoulder, deviation: Deviation.forward, text: 'Bring your right shoulder forward slightly.', priority: 2),
  GuidanceMessage(id: 'l_shoulder_back', part: BodyPart.leftShoulder, deviation: Deviation.backward, text: 'Pull your left shoulder back slightly.', priority: 2),
  GuidanceMessage(id: 'r_shoulder_back', part: BodyPart.rightShoulder, deviation: Deviation.backward, text: 'Pull your right shoulder back slightly.', priority: 2),
  GuidanceMessage(id: 'l_hip_forward', part: BodyPart.leftHip, deviation: Deviation.forward, text: 'Push your left hip forward slightly.', priority: 2),
  GuidanceMessage(id: 'r_hip_forward', part: BodyPart.rightHip, deviation: Deviation.forward, text: 'Push your right hip forward slightly.', priority: 2),
  GuidanceMessage(id: 'l_wrist_forward', part: BodyPart.leftWrist, deviation: Deviation.forward, text: 'Bring your left hand toward the camera.', priority: 3),
  GuidanceMessage(id: 'r_wrist_forward', part: BodyPart.rightWrist, deviation: Deviation.forward, text: 'Bring your right hand toward the camera.', priority: 3),
  GuidanceMessage(id: 'l_ankle_narrow', part: BodyPart.leftAnkle, deviation: Deviation.right, text: 'Bring your feet a little closer together.', priority: 4),
  GuidanceMessage(id: 'r_ankle_widen', part: BodyPart.rightAnkle, deviation: Deviation.left, text: 'Widen your stance slightly.', priority: 4),
];

/// Fast lookup index built once at load time: (part, deviation) -> message.
/// Several "polish" messages below intentionally share the same
/// body-part/`Deviation.none` key (there are more encouraging phrases
/// than distinct geometric states) — those are selected by id via
/// [kPolishMessageIds]/[kGuidanceById] instead of through this index.
final Map<String, GuidanceMessage> kGuidanceIndex = {
  for (final m in kGuidanceBank) '${m.part.name}_${m.deviation.name}': m,
};

/// Every message keyed by its unique id, for direct lookups.
final Map<String, GuidanceMessage> kGuidanceById = {
  for (final m in kGuidanceBank) m.id: m,
};

/// Rotated through by RuleEngine when the pose already closely matches the
/// reference and no single body part needs correcting.
const List<String> kPolishMessageIds = ['stand_tall', 'hold_still', 'look_at_camera', 'relax_face', 'smile'];

/// Shown right as the subject crosses the auto-capture threshold.
const String kNearMatchMessageId = 'great_match';
const String kCaptureMessageId = 'perfect_match';

/// Shown instead of a specific body-part correction when detection
/// confidence is too low to trust a specific correction (see
/// `RuleEngine._lowConfidenceThreshold`).
const String kLowConfidenceMessageId = 'low_confidence_move_closer';
