import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../pro_timer_controller.dart';

/// Snapshot of everything the bottom sheet lets the user edit. Returned by
/// [showTimerSettingsSheet] so the screen can copy the values into its
/// ProTimerController and the shared CameraService flash setting.
class TimerCameraSettings {
  final TimerCaptureKind kind;
  final CameraLensDirection lens;
  final int countdownSeconds;
  final int photoCount;
  final int clipDurationSeconds;
  final int clipCount;
  final int intervalSeconds;
  final FlashMode flashMode;

  const TimerCameraSettings({
    required this.kind,
    required this.lens,
    required this.countdownSeconds,
    required this.photoCount,
    required this.clipDurationSeconds,
    required this.clipCount,
    required this.intervalSeconds,
    required this.flashMode,
  });

  TimerCameraSettings copyWith({
    TimerCaptureKind? kind,
    CameraLensDirection? lens,
    int? countdownSeconds,
    int? photoCount,
    int? clipDurationSeconds,
    int? clipCount,
    int? intervalSeconds,
    FlashMode? flashMode,
  }) {
    return TimerCameraSettings(
      kind: kind ?? this.kind,
      lens: lens ?? this.lens,
      countdownSeconds: countdownSeconds ?? this.countdownSeconds,
      photoCount: photoCount ?? this.photoCount,
      clipDurationSeconds: clipDurationSeconds ?? this.clipDurationSeconds,
      clipCount: clipCount ?? this.clipCount,
      intervalSeconds: intervalSeconds ?? this.intervalSeconds,
      flashMode: flashMode ?? this.flashMode,
    );
  }
}

const List<int> kTimerPresets = [0, 2, 3, 5, 10];

Future<TimerCameraSettings?> showTimerSettingsSheet(
  BuildContext context,
  TimerCameraSettings initial,
) {
  return showModalBottomSheet<TimerCameraSettings>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.charcoal,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (context) => TimerSettingsSheet(initial: initial),
  );
}

class TimerSettingsSheet extends StatefulWidget {
  final TimerCameraSettings initial;

  const TimerSettingsSheet({super.key, required this.initial});

  @override
  State<TimerSettingsSheet> createState() => _TimerSettingsSheetState();
}

class _TimerSettingsSheetState extends State<TimerSettingsSheet> {
  late TimerCameraSettings _s;
  bool _customTimer = false;

  @override
  void initState() {
    super.initState();
    _s = widget.initial;
    _customTimer = !kTimerPresets.contains(_s.countdownSeconds);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'Timer Camera Settings',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 18),
              ),
              const SizedBox(height: 20),
              _label('Mode'),
              TimerSegmentedControl<TimerCaptureKind>(
                value: _s.kind,
                onChanged: (v) => setState(() => _s = _s.copyWith(kind: v)),
                options: const {
                  TimerCaptureKind.photo: ('Photo', Icons.photo_camera_rounded),
                  TimerCaptureKind.video: ('Video', Icons.videocam_rounded),
                },
              ),
              const SizedBox(height: 18),
              _label('Camera'),
              TimerSegmentedControl<CameraLensDirection>(
                value: _s.lens,
                onChanged: (v) => setState(() => _s = _s.copyWith(lens: v)),
                options: const {
                  CameraLensDirection.back: ('Rear', Icons.camera_rear_rounded),
                  CameraLensDirection.front: ('Front', Icons.camera_front_rounded),
                },
              ),
              const SizedBox(height: 18),
              _label('Countdown Timer'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ...kTimerPresets.map((s) {
                    final selected = !_customTimer && _s.countdownSeconds == s;
                    return ChoiceChip(
                      label: Text(s == 0 ? 'Off' : '${s}s'),
                      selected: selected,
                      onSelected: (_) => setState(() {
                        _customTimer = false;
                        _s = _s.copyWith(countdownSeconds: s);
                      }),
                      selectedColor: AppColors.timerAccent,
                      backgroundColor: AppColors.slate,
                      labelStyle: TextStyle(
                        color: selected ? Colors.white : const Color(0xFF9A9AA6),
                        fontWeight: FontWeight.w700,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                        side: BorderSide.none,
                      ),
                    );
                  }),
                  ChoiceChip(
                    label: const Text('Custom'),
                    selected: _customTimer,
                    onSelected: (_) => setState(() {
                      _customTimer = true;
                      if (kTimerPresets.contains(_s.countdownSeconds)) {
                        _s = _s.copyWith(countdownSeconds: 7);
                      }
                    }),
                    selectedColor: AppColors.timerAccent,
                    backgroundColor: AppColors.slate,
                    labelStyle: TextStyle(
                      color: _customTimer ? Colors.white : const Color(0xFF9A9AA6),
                      fontWeight: FontWeight.w700,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                      side: BorderSide.none,
                    ),
                  ),
                ],
              ),
              if (_customTimer)
                _stepperRow(
                  label: 'Custom seconds',
                  value: _s.countdownSeconds,
                  min: 1,
                  max: 60,
                  onChanged: (v) => setState(() => _s = _s.copyWith(countdownSeconds: v)),
                ),
              const SizedBox(height: 18),
              if (_s.kind == TimerCaptureKind.photo)
                _stepperRow(
                  label: 'Number of Photos',
                  value: _s.photoCount,
                  min: 1,
                  max: 50,
                  onChanged: (v) => setState(() => _s = _s.copyWith(photoCount: v)),
                )
              else ...[
                _stepperRow(
                  label: 'Clip Duration (s)',
                  value: _s.clipDurationSeconds,
                  min: 1,
                  max: 60,
                  onChanged: (v) => setState(() => _s = _s.copyWith(clipDurationSeconds: v)),
                ),
                const SizedBox(height: 14),
                _stepperRow(
                  label: 'Number of Clips',
                  value: _s.clipCount,
                  min: 1,
                  max: 50,
                  onChanged: (v) => setState(() => _s = _s.copyWith(clipCount: v)),
                ),
              ],
              if (_s.kind == TimerCaptureKind.video) ...[
                const SizedBox(height: 14),
                _stepperRow(
                  label: 'Interval Between Clips (s)',
                  value: _s.intervalSeconds,
                  min: 0,
                  max: 30,
                  onChanged: (v) => setState(() => _s = _s.copyWith(intervalSeconds: v)),
                ),
              ],
              const SizedBox(height: 18),
              _label('Flash'),
              TimerSegmentedControl<FlashMode>(
                value: _s.flashMode,
                onChanged: (v) => setState(() => _s = _s.copyWith(flashMode: v)),
                options: const {
                  FlashMode.auto: ('Auto', Icons.flash_auto_rounded),
                  FlashMode.always: ('On', Icons.flash_on_rounded),
                  FlashMode.off: ('Off', Icons.flash_off_rounded),
                },
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(_s),
                child: const Text('Apply'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(
          text,
          style: const TextStyle(color: Color(0xFF9A9AA6), fontWeight: FontWeight.w700, fontSize: 12),
        ),
      );

  Widget _stepperRow({
    required String label,
    required int value,
    required int min,
    required int max,
    required void Function(int) onChanged,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 14)),
        ),
        _roundIconButton(
          icon: Icons.remove_rounded,
          onTap: value > min ? () => onChanged(value - 1) : null,
        ),
        SizedBox(
          width: 40,
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15),
          ),
        ),
        _roundIconButton(
          icon: Icons.add_rounded,
          onTap: value < max ? () => onChanged(value + 1) : null,
        ),
      ],
    );
  }

  Widget _roundIconButton({required IconData icon, required VoidCallback? onTap}) {
    return Material(
      color: AppColors.slate,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(icon, size: 18, color: onTap == null ? Colors.white24 : Colors.white),
        ),
      ),
    );
  }
}

/// Minimal Material-3-styled segmented control used for the Mode/Camera/Flash
/// pickers in this sheet — a lighter-weight alternative to Flutter's own
/// SegmentedButton that fits this app's icon+label chip style.
class TimerSegmentedControl<T> extends StatelessWidget {
  final T value;
  final void Function(T) onChanged;
  final Map<T, (String, IconData)> options;

  const TimerSegmentedControl({
    super.key,
    required this.value,
    required this.onChanged,
    required this.options,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.slate,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: options.entries.map((entry) {
          final selected = entry.key == value;
          final (label, icon) = entry.value;
          return Expanded(
            child: GestureDetector(
              onTap: () => onChanged(entry.key),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                margin: const EdgeInsets.symmetric(horizontal: 2),
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: selected ? AppColors.timerAccent : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 16, color: selected ? Colors.white : const Color(0xFF9A9AA6)),
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: TextStyle(
                        color: selected ? Colors.white : const Color(0xFF9A9AA6),
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
