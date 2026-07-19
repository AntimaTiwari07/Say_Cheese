import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/mode_card.dart';
import '../../models/capture_mode.dart';
import '../../state/connection_provider.dart';
import '../../state/gallery_provider.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final connection = context.watch<ConnectionProvider>();
    final gallery = context.watch<GalleryProvider>();

    return Scaffold(
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Say Cheese 📸', style: Theme.of(context).textTheme.displayMedium),
                          const SizedBox(height: 4),
                          Text(
                            'Pick a mode to start shooting',
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(color: const Color(0xFF9A9AA6)),
                          ),
                        ],
                      ),
                    ),
                    _ConnectionPill(connected: connection.isConnected),
                  ],
                ),
              ),
            ),
            if (gallery.lastCaptured != null)
              SliverToBoxAdapter(child: _LastShotCard(context: context)),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 100),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 14,
                  crossAxisSpacing: 14,
                  childAspectRatio: 0.92,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final mode = CaptureModes.all[index];
                    return ModeCard(
                      title: mode.title,
                      subtitle: mode.subtitle,
                      icon: mode.icon,
                      accent: mode.accent,
                      isLive: mode.isLive,
                      onTap: () => context.push(mode.route),
                    );
                  },
                  childCount: CaptureModes.all.length,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ConnectionPill extends StatelessWidget {
  final bool connected;
  const _ConnectionPill({required this.connected});

  @override
  Widget build(BuildContext context) {
    final color = connected ? AppColors.mint : const Color(0xFF7C7C88);
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.charcoal,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(
            connected ? 'Backend' : 'Offline',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color),
          ),
        ],
      ),
    );
  }
}

class _LastShotCard extends StatelessWidget {
  final BuildContext context;
  const _LastShotCard({required this.context});

  @override
  Widget build(BuildContext ctx) {
    final gallery = ctx.watch<GalleryProvider>();
    final last = gallery.lastCaptured;
    if (last == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: GestureDetector(
        onTap: () => ctx.push('/gallery'),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.charcoal,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: AppColors.slate,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.image_rounded, color: Color(0xFF9A9AA6)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Last capture', style: Theme.of(ctx).textTheme.titleSmall),
                    Text(
                      last.sourceMode ?? 'Camera',
                      style: Theme.of(ctx).textTheme.bodySmall?.copyWith(color: const Color(0xFF9A9AA6)),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Color(0xFF7C7C88)),
            ],
          ),
        ),
      ),
    );
  }
}
