import 'dart:io';
import 'package:flutter/material.dart';
import '../models/photo_item.dart';
import '../services/gallery_service.dart';

/// Holds captured media for the session, backed by real on-device files
/// once loadFromDevice() has been called (Step 6), plus anything added
/// in-session by capture screens.
class GalleryProvider extends ChangeNotifier {
  final List<PhotoItem> _items = [];
  bool _loadedFromDevice = false;

  List<PhotoItem> get items => List.unmodifiable(
        [..._items]..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
      );

  bool get isEmpty => _items.isEmpty;

  /// NEW — scans the app's on-device Gallery/ folder and merges any files
  /// not already tracked in-memory. Safe to call multiple times (e.g. every
  /// time the Gallery tab is opened) — it de-dupes by file path.
  Future<void> loadFromDevice() async {
    final deviceItems = await GalleryService.instance.loadDeviceGallery();
    final existingPaths = _items.map((e) => e.path).toSet();
    var changed = false;
    for (final item in deviceItems) {
      if (!existingPaths.contains(item.path)) {
        _items.add(item);
        changed = true;
      }
    }
    _loadedFromDevice = true;
    if (changed) notifyListeners();
  }

  bool get hasLoadedFromDevice => _loadedFromDevice;

  void add(PhotoItem item) {
    _items.add(item);
    notifyListeners();
  }

  void remove(String id) {
    PhotoItem? item;
    for (final e in _items) {
      if (e.id == id) {
        item = e;
        break;
      }
    }
    _items.removeWhere((e) => e.id == id);
    if (item != null && !item.path.startsWith('mock://')) {
      final file = File(item.path);
      if (file.existsSync()) {
        file.deleteSync();
      }
    }
    notifyListeners();
  }

  void markEnhanced(String id, String newPath) {
    final index = _items.indexWhere((e) => e.id == id);
    if (index != -1) {
      _items[index] = _items[index].copyWith(enhanced: true, path: newPath);
      notifyListeners();
    }
  }

  PhotoItem? get lastCaptured => _items.isEmpty
      ? null
      : (List<PhotoItem>.from(_items)..sort((a, b) => b.createdAt.compareTo(a.createdAt))).first;
}
