class PoseReference {
  final String id;
  final String thumbnailPath;
  final String label;
  final String imageType; // SELFIE | UPPER_BODY | FULL_BODY

  /// NEW — path to the reference JSON asset (produced by your existing
  /// pose/extractor.py pipeline) used for on-device similarity scoring.
  final String? jsonAssetPath;

  const PoseReference({
    required this.id,
    required this.thumbnailPath,
    required this.label,
    required this.imageType,
    this.jsonAssetPath,
  });
}
