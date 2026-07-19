// lib/services/pose_guidance/body_part.dart
//
// NEW FILE — part of the AI Pose Guidance module.

/// Coarse body regions the rule engine gives independent feedback about.
enum BodyPart {
  head,
  leftShoulder,
  rightShoulder,
  leftElbow,
  rightElbow,
  leftWrist,
  rightWrist,
  leftHip,
  rightHip,
  leftKnee,
  rightKnee,
  leftAnkle,
  rightAnkle,
  torso,
}

/// Horizontal/vertical/rotational direction a body part deviates in,
/// relative to the reference pose. `none` means "close enough".
enum Deviation {
  none,
  up,
  down,
  left,
  right,
  forward,
  backward,
  rotateLeft,
  rotateRight,
  bendMore,
  straighten,
}

extension BodyPartLabel on BodyPart {
  /// Human-readable label, used for the per-part status chips in the UI.
  String get label {
    switch (this) {
      case BodyPart.head:
        return 'Head';
      case BodyPart.leftShoulder:
        return 'Left shoulder';
      case BodyPart.rightShoulder:
        return 'Right shoulder';
      case BodyPart.leftElbow:
        return 'Left elbow';
      case BodyPart.rightElbow:
        return 'Right elbow';
      case BodyPart.leftWrist:
        return 'Left wrist';
      case BodyPart.rightWrist:
        return 'Right wrist';
      case BodyPart.leftHip:
        return 'Left hip';
      case BodyPart.rightHip:
        return 'Right hip';
      case BodyPart.leftKnee:
        return 'Left knee';
      case BodyPart.rightKnee:
        return 'Right knee';
      case BodyPart.leftAnkle:
        return 'Left ankle';
      case BodyPart.rightAnkle:
        return 'Right ankle';
      case BodyPart.torso:
        return 'Torso';
    }
  }
}
