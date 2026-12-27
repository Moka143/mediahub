import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/app_colors.dart';
import '../../design/app_tokens.dart';
import '../../design/app_typography.dart';
import '../../models/subtitle_style.dart';
import '../../providers/subtitle_provider.dart';
import '../common/mediahub_chip.dart';
import 'player_subtitles.dart';

/// Subtitle timing, size, height and look.
///
/// A small card in the top corner with nothing dimmed behind it, rather than
/// a bottom sheet: every one of these is judged by watching the subtitles
/// while changing it, and a sheet covers exactly where they are.
class SubtitleSettingsPanel extends ConsumerWidget {
  const SubtitleSettingsPanel({super.key});

  static const double _width = 360;

  static Future<void> show(BuildContext context) => showDialog<void>(
    context: context,
    barrierColor: Colors.transparent,
    builder: (_) => const SubtitleSettingsPanel(),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final delay = ref.watch(subtitleDelayProvider);
    final timing = ref.read(subtitleDelayProvider.notifier);
    final style = ref.watch(subtitleStyleProvider);

    // From the style as it is at the tap, not as it was last drawn: two quick
    // taps can land in one frame, and the second must not undo the first.
    void restyle(SubtitleStyle Function(SubtitleStyle now) change) => unawaited(
      ref
          .read(subtitleStyleProvider.notifier)
          .set(change(ref.read(subtitleStyleProvider))),
    );

    return SafeArea(
      child: Align(
        alignment: Alignment.topRight,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Material(
            color: AppColors.bgSurface.withAlpha(AppOpacity.almostOpaque),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.lg),
              side: const BorderSide(color: AppColors.lineStrong),
            ),
            child: SizedBox(
              width: _width,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Subtitle settings',
                            style: AppType.bodyStrong(),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close',
                          iconSize: AppIconSize.md,
                          icon: const Icon(
                            Icons.close_rounded,
                            color: AppColors.fg2,
                          ),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                    _Setting(
                      label: 'Timing',
                      value: subtitleDelayLabel(delay),
                      onReset: delay == Duration.zero
                          ? null
                          : () => timing.set(Duration.zero),
                      children: [
                        _StepButton(
                          label: '−1 s',
                          tooltip: '1 second earlier',
                          onTap: () =>
                              timing.shift(-SubtitleDelayNotifier.bigStep),
                        ),
                        _StepButton(
                          label: '−0.1 s',
                          tooltip: '0.1 seconds earlier',
                          onTap: () =>
                              timing.shift(-SubtitleDelayNotifier.step),
                        ),
                        _StepButton(
                          label: '+0.1 s',
                          tooltip: '0.1 seconds later',
                          onTap: () => timing.shift(SubtitleDelayNotifier.step),
                        ),
                        _StepButton(
                          label: '+1 s',
                          tooltip: '1 second later',
                          onTap: () =>
                              timing.shift(SubtitleDelayNotifier.bigStep),
                        ),
                      ],
                    ),
                    _Setting(
                      label: 'Size',
                      value: '${style.sizePercent}%',
                      onReset: style.sizePercent == 100
                          ? null
                          : () => restyle(
                              (now) => now.copyWith(sizePercent: 100),
                            ),
                      children: [
                        _StepButton(
                          label: 'Smaller',
                          onTap: style.sizePercent <= SubtitleStyle.minSize
                              ? null
                              : () => restyle(
                                  (now) => now.copyWith(
                                    sizePercent:
                                        now.sizePercent -
                                        SubtitleStyle.sizeStep,
                                  ),
                                ),
                        ),
                        _StepButton(
                          label: 'Larger',
                          onTap: style.sizePercent >= SubtitleStyle.maxSize
                              ? null
                              : () => restyle(
                                  (now) => now.copyWith(
                                    sizePercent:
                                        now.sizePercent +
                                        SubtitleStyle.sizeStep,
                                  ),
                                ),
                        ),
                      ],
                    ),
                    _Setting(
                      label: 'Position',
                      value: style.heightPercent == 0
                          ? 'Bottom'
                          : '${style.heightPercent}% up',
                      onReset: style.heightPercent == 0
                          ? null
                          : () => restyle(
                              (now) => now.copyWith(heightPercent: 0),
                            ),
                      children: [
                        _StepButton(
                          label: 'Down',
                          onTap: style.heightPercent <= 0
                              ? null
                              : () => restyle(
                                  (now) => now.copyWith(
                                    heightPercent:
                                        now.heightPercent -
                                        SubtitleStyle.heightStep,
                                  ),
                                ),
                        ),
                        _StepButton(
                          label: 'Up',
                          onTap: style.heightPercent >= SubtitleStyle.maxHeight
                              ? null
                              : () => restyle(
                                  (now) => now.copyWith(
                                    heightPercent:
                                        now.heightPercent +
                                        SubtitleStyle.heightStep,
                                  ),
                                ),
                        ),
                      ],
                    ),
                    _Setting(
                      label: 'Background',
                      children: [
                        for (final background in SubtitleBackground.values)
                          MediaHubFilterChip(
                            label: background.label,
                            selected: style.background == background,
                            onTap: () => restyle(
                              (now) => now.copyWith(background: background),
                            ),
                          ),
                      ],
                    ),
                    _Setting(
                      label: 'Color',
                      children: [
                        for (final color in SubtitleColor.values)
                          MediaHubFilterChip(
                            label: color.label,
                            selected: style.color == color,
                            onTap: () =>
                                restyle((now) => now.copyWith(color: color)),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A name, its value now, a way back to the default, and its controls.
class _Setting extends StatelessWidget {
  const _Setting({
    required this.label,
    required this.children,
    this.value,
    this.onReset,
  });

  final String label;
  final String? value;
  final VoidCallback? onReset;
  final List<Widget> children;

  /// Room for the Reset button, so the row does not jump when it appears.
  static const double _headerHeight = 28;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: _headerHeight,
            child: Row(
              children: [
                Text(label, style: AppType.caption()),
                const SizedBox(width: AppSpacing.sm),
                if (value != null)
                  Expanded(child: Text(value!, style: AppType.body())),
                if (onReset != null)
                  TextButton(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                      ),
                    ),
                    onPressed: onReset,
                    child: const Text('Reset'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: children,
          ),
        ],
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.label, required this.onTap, this.tooltip});

  final String label;
  final String? tooltip;

  /// Null at the end of the range.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final button = OutlinedButton(
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        minimumSize: const Size(0, 32),
      ),
      onPressed: onTap,
      child: Text(label),
    );
    final tooltip = this.tooltip;
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }
}
