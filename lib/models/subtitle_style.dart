import 'package:flutter/foundation.dart';

/// What keeps subtitles readable over the picture.
enum SubtitleBackground {
  box('Box'),
  shadow('Shadow');

  const SubtitleBackground(this.label);

  final String label;
}

enum SubtitleColor {
  white('White', 0xFFFFFFFF),
  yellow('Yellow', 0xFFFFE14D);

  const SubtitleColor(this.label, this.argb);

  final String label;
  final int argb;
}

/// How subtitles look. The defaults are how they looked before there was
/// anything to choose.
@immutable
class SubtitleStyle {
  const SubtitleStyle({
    this.sizePercent = 100,
    this.heightPercent = 0,
    this.background = SubtitleBackground.box,
    this.color = SubtitleColor.white,
  });

  static const int minSize = 50;
  static const int maxSize = 250;
  static const int sizeStep = 10;

  static const int maxHeight = 80;
  static const int heightStep = 5;

  final int sizePercent;

  /// How far up the picture the subtitles sit, from their usual place at the
  /// bottom.
  final int heightPercent;

  final SubtitleBackground background;
  final SubtitleColor color;

  SubtitleStyle copyWith({
    int? sizePercent,
    int? heightPercent,
    SubtitleBackground? background,
    SubtitleColor? color,
  }) => SubtitleStyle(
    sizePercent: (sizePercent ?? this.sizePercent).clamp(minSize, maxSize),
    heightPercent: (heightPercent ?? this.heightPercent).clamp(0, maxHeight),
    background: background ?? this.background,
    color: color ?? this.color,
  );

  Map<String, dynamic> toJson() => {
    'size': sizePercent,
    'height': heightPercent,
    'background': background.name,
    'color': color.name,
  };

  /// Anything missing or unknown falls back to its default.
  factory SubtitleStyle.fromJson(Map<String, dynamic> json) {
    final size = json['size'];
    final height = json['height'];
    return const SubtitleStyle().copyWith(
      sizePercent: size is int ? size : null,
      heightPercent: height is int ? height : null,
      background: SubtitleBackground.values.asNameMap()[json['background']],
      color: SubtitleColor.values.asNameMap()[json['color']],
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SubtitleStyle &&
      other.sizePercent == sizePercent &&
      other.heightPercent == heightPercent &&
      other.background == background &&
      other.color == color;

  @override
  int get hashCode =>
      Object.hash(sizePercent, heightPercent, background, color);
}
