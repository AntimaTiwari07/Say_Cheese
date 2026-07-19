enum MediaType { photo, video }

class PhotoItem {
  final String id;
  final String path; // local file path or network URL once backend is wired
  final MediaType type;
  final DateTime createdAt;
  final String? sourceMode; // which capture mode produced it
  final double? score; // pose/AI similarity score, if applicable
  final bool enhanced;

  const PhotoItem({
    required this.id,
    required this.path,
    required this.createdAt,
    this.type = MediaType.photo,
    this.sourceMode,
    this.score,
    this.enhanced = false,
  });

  PhotoItem copyWith({bool? enhanced, String? path}) {
    return PhotoItem(
      id: id,
      path: path ?? this.path,
      type: type,
      createdAt: createdAt,
      sourceMode: sourceMode,
      score: score,
      enhanced: enhanced ?? this.enhanced,
    );
  }
}
