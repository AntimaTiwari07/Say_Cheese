import 'dart:io';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/empty_state.dart';
import '../../models/photo_item.dart';
import '../../state/gallery_provider.dart';

class GalleryScreen extends StatefulWidget {
  const GalleryScreen({super.key});

  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> {
  @override
  void initState() {
    super.initState();
    // Merge real on-device captures the first time this tab is shown.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<GalleryProvider>().loadFromDevice();
    });
  }

  @override
  Widget build(BuildContext context) {
    final items = context.watch<GalleryProvider>().items;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Gallery'),
        actions: [
          IconButton(
            onPressed: () => context.read<GalleryProvider>().loadFromDevice(),
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Refresh from device storage',
          ),
        ],
      ),
      body: items.isEmpty
          ? EmptyState(
              icon: Icons.photo_library_outlined,
              title: 'No captures yet',
              message: 'Photos and videos you take will show up here automatically.',
              action: FilledButton(
                onPressed: () => context.go('/'),
                child: const Text('Start shooting'),
              ),
            )
          : GridView.builder(
              padding: const EdgeInsets.all(16),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              itemCount: items.length,
              itemBuilder: (context, i) {
                final item = items[i];
                return GestureDetector(
                  onTap: () => context.push('/gallery/photo', extra: item),
                  child: _Thumb(item: item),
                );
              },
            ),
    );
  }
}

class _Thumb extends StatelessWidget {
  final PhotoItem item;
  const _Thumb({required this.item});

  bool get _hasRealImage =>
      item.type == MediaType.photo &&
      !item.path.startsWith('mock://') &&
      File(item.path).existsSync();

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Container(
        color: AppColors.charcoal,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_hasRealImage)
              Image.file(File(item.path), fit: BoxFit.cover)
            else
              Center(
                child: Icon(
                  item.type == MediaType.video ? Icons.videocam_rounded : Icons.image_rounded,
                  color: const Color(0xFF6E6E7A),
                  size: 28,
                ),
              ),
            if (item.type == MediaType.video)
              const Positioned(
                bottom: 6, right: 6,
                child: Icon(Icons.play_circle_fill_rounded, color: Colors.white70, size: 18),
              ),
            if (item.enhanced)
              Positioned(
                top: 6, left: 6,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: const BoxDecoration(color: AppColors.enhanceAccent, shape: BoxShape.circle),
                  child: const Icon(Icons.auto_fix_high_rounded, size: 10, color: Colors.white),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
