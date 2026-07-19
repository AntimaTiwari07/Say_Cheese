// lib/services/gallery_service.dart
//
// NEW FILE. Scans the on-device Gallery/ folder that CameraService saves
// captures into. This fulfils Step 6's listGallery() contract from
// backend_api_service.dart, on-device instead of over HTTP.
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../models/photo_item.dart';

class GalleryService {
  GalleryService._();
  static final GalleryService instance = GalleryService._();

  Future<List<PhotoItem>> loadDeviceGallery() async {
    final documents = await getApplicationDocumentsDirectory();
    final galleryDir = Directory('${documents.path}/Gallery');
    if (!await galleryDir.exists()) return [];

    final files = galleryDir
        .listSync()
        .whereType<File>()
        .where((f) {
          final path = f.path.toLowerCase();
          return path.endsWith('.jpg') ||
              path.endsWith('.jpeg') ||
              path.endsWith('.png') ||
              path.endsWith('.mp4');
        })
        .toList();

    files.sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));

    return files.map((f) {
      final isVideo = f.path.toLowerCase().endsWith('.mp4');
      return PhotoItem(
        id: f.path,
        path: f.path,
        type: isVideo ? MediaType.video : MediaType.photo,
        createdAt: f.statSync().modified,
        sourceMode: 'Device Gallery',
      );
    }).toList();
  }
}
