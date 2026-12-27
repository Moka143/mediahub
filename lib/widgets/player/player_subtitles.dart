import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show Bidi;

import '../../design/app_colors.dart';
import '../../design/app_tokens.dart';
import '../../design/app_typography.dart';
import '../../models/subtitle_style.dart';
import '../../providers/player_provider.dart';
import '../../providers/subtitle_provider.dart';

/// The subtitles over the picture, drawn in the user's [SubtitleStyle].
///
/// Stands in for media_kit's own `SubtitleView`, which reads its position
/// once and never again, and lays every language out left to right — an
/// Arabic line got its full stop on the wrong side.
class PlayerSubtitles extends ConsumerWidget {
  const PlayerSubtitles({super.key});

  static const double _fontSize = 32;
  static const double _bottomInset = 24;

  /// The picture size [_fontSize] is meant for. Smaller ones scale it down;
  /// larger ones do not scale it up.
  static const double _referenceArea = 1920 * 1080;

  static const List<Shadow> _outline = [
    Shadow(offset: Offset(-1.5, -1.5)),
    Shadow(offset: Offset(1.5, -1.5)),
    Shadow(offset: Offset(-1.5, 1.5)),
    Shadow(offset: Offset(1.5, 1.5)),
    Shadow(blurRadius: 6),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lines = ref.watch(subtitleLinesProvider).value ?? const [];
    final style = ref.watch(subtitleStyleProvider);
    final text = [
      for (final line in lines)
        if (line.trim().isNotEmpty) line.trim(),
    ].join('\n');
    if (text.isEmpty) return const SizedBox.shrink();

    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final area = constraints.maxWidth * constraints.maxHeight;
          final scale =
              sqrt((area / _referenceArea).clamp(0.0, 1.0)) *
              style.sizePercent /
              100;
          final boxed = style.background == SubtitleBackground.box;
          return Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              _bottomInset + constraints.maxHeight * style.heightPercent / 100,
            ),
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Text(
                text,
                textAlign: TextAlign.center,
                textDirection: Bidi.detectRtlDirectionality(text)
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                textScaler: TextScaler.linear(scale),
                style: TextStyle(
                  height: 1.4,
                  fontSize: _fontSize,
                  letterSpacing: 0,
                  wordSpacing: 0,
                  fontWeight: FontWeight.normal,
                  color: Color(style.color.argb),
                  backgroundColor: boxed ? const Color(0xAA000000) : null,
                  shadows: boxed ? null : _outline,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// `0.5 s later`, `1.2 s earlier`, or `On time`.
String subtitleDelayLabel(Duration delay) {
  if (delay == Duration.zero) return 'On time';
  final seconds = (delay.inMilliseconds.abs() / 1000).toStringAsFixed(1);
  return '$seconds s ${delay.isNegative ? 'earlier' : 'later'}';
}

/// Says for a moment what the subtitle shift is now, each time it changes:
/// with G and H there is nothing else on screen to show it.
class SubtitleDelayHint extends ConsumerStatefulWidget {
  const SubtitleDelayHint({super.key});

  static const Duration _visibleFor = Duration(milliseconds: 1500);

  @override
  ConsumerState<SubtitleDelayHint> createState() => _SubtitleDelayHintState();
}

class _SubtitleDelayHintState extends ConsumerState<SubtitleDelayHint> {
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(subtitleDelayProvider, (_, _) {
      _timer?.cancel();
      setState(() {
        _timer = Timer(SubtitleDelayHint._visibleFor, () {
          if (mounted) setState(() => _timer = null);
        });
      });
    });
    if (_timer == null) return const SizedBox.shrink();

    return IgnorePointer(
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          margin: const EdgeInsets.only(top: AppSpacing.huge),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: AppColors.mediaBlack.withAlpha(AppOpacity.heavy),
            borderRadius: BorderRadius.circular(AppRadius.full),
          ),
          child: Text(
            'Subtitles: ${subtitleDelayLabel(ref.watch(subtitleDelayProvider))}',
            style: AppType.ui(color: AppColors.onMedia),
          ),
        ),
      ),
    );
  }
}
