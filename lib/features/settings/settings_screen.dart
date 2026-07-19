import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/section_header.dart';
import '../../core/widgets/settings_tile.dart';
import '../../models/capture_mode.dart';
import '../../state/connection_provider.dart';
import '../../state/settings_provider.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settingsProvider = context.watch<SettingsProvider>();
    final connection = context.watch<ConnectionProvider>();
    final s = settingsProvider.settings;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          _ConnectionCard(connection: connection),
          const SizedBox(height: 28),

          SectionHeader(title: 'Capture defaults'),
          SettingsTile(
            icon: Icons.timer_outlined,
            iconColor: AppColors.timerAccent,
            title: 'Default timer',
            subtitle: '${s.timerSeconds} seconds',
            trailing: const Icon(Icons.chevron_right_rounded, color: Color(0xFF7C7C88)),
            onTap: () => _pickSeconds(context, s.timerSeconds),
          ),
          SettingsTile(
            icon: Icons.burst_mode_outlined,
            iconColor: AppColors.poseAccent,
            title: 'Burst count',
            subtitle: '${s.burstCount} photo(s) per capture',
            trailing: const Icon(Icons.chevron_right_rounded, color: Color(0xFF7C7C88)),
            onTap: () => _pickBurst(context, s.burstCount),
          ),
          SettingsTile(
            icon: Icons.flip_camera_ios_outlined,
            iconColor: AppColors.sky,
            title: 'Mirror selfie preview',
            trailing: Switch(
              value: s.mirrorSelfie,
              onChanged: (v) => settingsProvider.update((s) => s.copyWith(mirrorSelfie: v)),
            ),
          ),
          SettingsTile(
            icon: Icons.save_outlined,
            iconColor: AppColors.enhanceAccent,
            title: 'Keep original before AI enhance',
            trailing: Switch(
              value: s.saveOriginalBeforeEnhance,
              onChanged: (v) => settingsProvider.update((s) => s.copyWith(saveOriginalBeforeEnhance: v)),
            ),
          ),

          const SizedBox(height: 20),
          SectionHeader(title: 'Voice & feedback'),
          SettingsTile(
            icon: Icons.mic_none_rounded,
            iconColor: AppColors.voiceAccent,
            title: 'Voice wake word',
            subtitle: '"${s.wakeWord}"',
            trailing: const Icon(Icons.chevron_right_rounded, color: Color(0xFF7C7C88)),
            onTap: () => _editWakeWord(context, s.wakeWord),
          ),
          SettingsTile(
            icon: Icons.volume_up_outlined,
            title: 'Shutter sound',
            trailing: Switch(
              value: s.soundEnabled,
              onChanged: (v) => settingsProvider.update((s) => s.copyWith(soundEnabled: v)),
            ),
          ),
          SettingsTile(
            icon: Icons.vibration_rounded,
            title: 'Haptic feedback',
            trailing: Switch(
              value: s.hapticsEnabled,
              onChanged: (v) => settingsProvider.update((s) => s.copyWith(hapticsEnabled: v)),
            ),
          ),

          const SizedBox(height: 20),
          SectionHeader(title: 'Feature rollout'),
          ...CaptureModes.all.map(
            (m) => SettingsTile(
              icon: m.icon,
              iconColor: m.accent,
              title: m.title,
              subtitle: m.isLive ? 'Connected to backend' : 'Preview mode',
              trailing: Icon(
                m.isLive ? Icons.check_circle_rounded : Icons.hourglass_bottom_rounded,
                color: m.isLive ? AppColors.mint : const Color(0xFF7C7C88),
                size: 18,
              ),
            ),
          ),

          const SizedBox(height: 20),
          SectionHeader(title: 'About'),
          const SettingsTile(icon: Icons.info_outline_rounded, title: 'Say Cheese', subtitle: 'v1.0.0'),
        ],
      ),
    );
  }

  Future<void> _pickSeconds(BuildContext context, int current) async {
    final provider = context.read<SettingsProvider>();
    await showModalBottomSheet(
      context: context,
      builder: (ctx) => _OptionSheet<int>(
        title: 'Default timer',
        options: const [3, 5, 10],
        labelBuilder: (v) => '${v}s',
        current: current,
        onSelected: (v) => provider.update((s) => s.copyWith(timerSeconds: v)),
      ),
    );
  }

  Future<void> _pickBurst(BuildContext context, int current) async {
    final provider = context.read<SettingsProvider>();
    await showModalBottomSheet(
      context: context,
      builder: (ctx) => _OptionSheet<int>(
        title: 'Burst count',
        options: const [1, 3, 5],
        labelBuilder: (v) => '$v photo(s)',
        current: current,
        onSelected: (v) => provider.update((s) => s.copyWith(burstCount: v)),
      ),
    );
  }

  Future<void> _editWakeWord(BuildContext context, String current) async {
    final provider = context.read<SettingsProvider>();
    final controller = TextEditingController(text: current);
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.charcoal,
        title: const Text('Voice wake word'),
        content: TextField(controller: controller, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              provider.update((s) => s.copyWith(wakeWord: controller.text.trim().isEmpty
                  ? s.wakeWord
                  : controller.text.trim()));
              Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

class _ConnectionCard extends StatelessWidget {
  final ConnectionProvider connection;
  const _ConnectionCard({required this.connection});

  @override
  Widget build(BuildContext context) {
    final connected = connection.isConnected;
    final connecting = connection.status == ConnectionStatus.connecting;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: AppColors.charcoal, borderRadius: BorderRadius.circular(22)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.dns_outlined, color: connected ? AppColors.mint : const Color(0xFF9A9AA6)),
              const SizedBox(width: 10),
              Text('Detection backend', style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              Container(
                width: 9, height: 9,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: connected ? AppColors.mint : const Color(0xFF7C7C88),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            connected
                ? 'Connected to your Python OpenCV/MediaPipe service.'
                : 'Not connected — all camera modes run in UI preview mode until a feature is wired up.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: const Color(0xFF9A9AA6)),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: connecting ? null : () => connection.connect(),
              child: Text(connecting ? 'Connecting…' : 'Test connection'),
            ),
          ),
        ],
      ),
    );
  }
}

class _OptionSheet<T> extends StatelessWidget {
  final String title;
  final List<T> options;
  final String Function(T) labelBuilder;
  final T current;
  final ValueChanged<T> onSelected;

  const _OptionSheet({
    required this.title,
    required this.options,
    required this.labelBuilder,
    required this.current,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            ...options.map((o) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(labelBuilder(o)),
                  trailing: o == current ? const Icon(Icons.check_rounded, color: AppColors.coral) : null,
                  onTap: () {
                    onSelected(o);
                    Navigator.pop(context);
                  },
                )),
          ],
        ),
      ),
    );
  }
}
