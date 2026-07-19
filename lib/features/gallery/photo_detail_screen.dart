import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';

import '../../core/theme/app_colors.dart';
import '../../models/photo_item.dart';
import '../../state/gallery_provider.dart';

class PhotoDetailScreen extends StatefulWidget {
  final PhotoItem item;
  const PhotoDetailScreen({super.key, required this.item});

  @override
  State<PhotoDetailScreen> createState() => _PhotoDetailScreenState();
}

class _PhotoDetailScreenState extends State<PhotoDetailScreen> {
  late final PageController _pageController;
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    final items = context.read<GalleryProvider>().items;
    _currentIndex = items.indexWhere((item) => item.id == widget.item.id);
    if (_currentIndex < 0) _currentIndex = 0;
    _pageController = PageController(initialPage: _currentIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = context.watch<GalleryProvider>().items;
    if (items.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => context.pop());
      return const Scaffold(backgroundColor: Colors.black);
    }
    _currentIndex = _currentIndex.clamp(0, items.length - 1).toInt();
    final item = items[_currentIndex];

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: PageView.builder(
              controller: _pageController,
              itemCount: items.length,
              onPageChanged: (index) => setState(() => _currentIndex = index),
              itemBuilder: (context, index) => _MediaView(
                key: ValueKey(items[index].path),
                item: items[index],
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: () => _deleteCurrent(item),
                        icon: const Icon(Icons.delete_outline_rounded, color: Colors.white),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                _details(item),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _deleteCurrent(PhotoItem item) {
    final count = context.read<GalleryProvider>().items.length;
    context.read<GalleryProvider>().remove(item.id);
    if (count == 1) {
      Navigator.of(context).maybePop();
    }
  }

  Widget _details(PhotoItem item) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Colors.black87],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(item.sourceMode ?? 'Capture',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16)),
          Text(DateFormat('MMM d, yyyy · h:mm a').format(item.createdAt),
              style: const TextStyle(color: Color(0xFFAEAEB8), fontSize: 12)),
          if (item.score != null) ...[
            const SizedBox(height: 4),
            Text('Match score: ${item.score!.toStringAsFixed(0)}%',
                style: const TextStyle(color: AppColors.mint, fontSize: 12, fontWeight: FontWeight.w700)),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => context.push('/ai-enhancement'),
                  icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                  label: const Text('Enhance'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () {},
                  icon: const Icon(Icons.share_outlined, size: 18),
                  label: const Text('Share'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MediaView extends StatelessWidget {
  final PhotoItem item;
  const _MediaView({super.key, required this.item});

  bool get _hasRealFile => !item.path.startsWith('mock://') && File(item.path).existsSync();

  @override
  Widget build(BuildContext context) {
    if (!_hasRealFile) {
      return Container(
        color: AppColors.charcoal,
        child: Center(
          child: Icon(item.type == MediaType.video ? Icons.videocam_rounded : Icons.image_rounded,
              color: Colors.white24, size: 72),
        ),
      );
    }
    if (item.type == MediaType.video) return _VideoPreview(path: item.path);
    return Container(
      color: AppColors.charcoal,
      child: Center(child: Image.file(File(item.path), fit: BoxFit.contain)),
    );
  }
}

class _VideoPreview extends StatefulWidget {
  final String path;
  const _VideoPreview({required this.path});

  @override
  State<_VideoPreview> createState() => _VideoPreviewState();
}

class _VideoPreviewState extends State<_VideoPreview> {
  late final VideoPlayerController _controller;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.file(File(widget.path))
      ..initialize().then((_) {
        if (mounted) setState(() => _ready = true);
      });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const Center(child: CircularProgressIndicator(color: AppColors.coral));
    return GestureDetector(
      onTap: () => setState(() {
        _controller.value.isPlaying ? _controller.pause() : _controller.play();
      }),
      child: Center(
        child: AspectRatio(
          aspectRatio: _controller.value.aspectRatio,
          child: Stack(
            alignment: Alignment.center,
            children: [
              VideoPlayer(_controller),
              if (!_controller.value.isPlaying)
                const Icon(Icons.play_circle_fill_rounded, color: Colors.white70, size: 56),
            ],
          ),
        ),
      ),
    );
  }
}
