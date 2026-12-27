import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import '../../design/app_colors.dart';
import '../../design/app_tokens.dart';
import '../../design/app_typography.dart';
import '../../providers/player_provider.dart';
import '../../providers/subtitle_provider.dart';
import '../../services/app_logger.dart';
import '../../services/opensubtitles_service.dart';
import '../../services/player_service.dart';
import '../../utils/feedback_utils.dart';
import '../common/mediahub_chip.dart';
import '../common/mediahub_picker_sheet.dart';
import '../editorial/editorial.dart';
import 'player_subtitles.dart';
import 'subtitle_settings_panel.dart';

/// Subtitle track selector button with OpenSubtitles support
class SubtitleButton extends ConsumerWidget {
  final double iconSize;

  const SubtitleButton({super.key, this.iconSize = AppIconSize.lg});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final embeddedTracks = ref.watch(subtitleTracksProvider).value ?? const [];
    final currentTrack = ref.watch(currentSubtitleTrackProvider).value;
    final subtitleContext = ref.watch(subtitleContextProvider);
    final openSubtitlesAsync = ref.watch(availableSubtitlesProvider);
    final sidecars = ref.watch(sidecarSubtitlesProvider);
    final currentExternalSub = ref.watch(currentExternalSubtitleProvider);

    final hasOpenSubtitles = openSubtitlesAsync.value?.isNotEmpty ?? false;
    final hasSubtitleContext = subtitleContext != null;
    final isLoadingOpenSubs =
        openSubtitlesAsync.isLoading && hasSubtitleContext;

    // Show the button when there is something to pick, or OpenSubtitles is
    // still being asked.
    if (embeddedTracks.isEmpty &&
        sidecars.isEmpty &&
        !hasOpenSubtitles &&
        !hasSubtitleContext) {
      return const SizedBox.shrink();
    }

    final subtitlesOn =
        currentExternalSub != null ||
        (currentTrack != null && isRealTrackId(currentTrack.id));

    return Stack(
      children: [
        IconButton(
          tooltip: 'Subtitles',
          iconSize: iconSize,
          icon: Icon(
            subtitlesOn
                ? Icons.closed_caption_rounded
                : Icons.closed_caption_off_rounded,
            color: AppColors.onMedia,
          ),
          onPressed: () => _showSubtitleMenu(context, embeddedTracks),
        ),
        if (isLoadingOpenSubs)
          const Positioned(
            right: AppSpacing.xs,
            top: AppSpacing.xs,
            child: SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation(AppColors.onMediaMuted),
              ),
            ),
          ),
      ],
    );
  }

  void _showSubtitleMenu(
    BuildContext context,
    List<SubtitleTrack> embeddedTracks,
  ) {
    unawaited(
      MediaHubPickerSheet.show<void>(
        context: context,
        title: 'Subtitles',
        icon: Icons.closed_caption_rounded,
        child: _SubtitleMenu(embeddedTracks: embeddedTracks),
      ),
    );
  }
}

/// The body of the subtitle picker: the settings, Off, the file's own tracks,
/// files found beside the video, and OpenSubtitles by language.
class _SubtitleMenu extends ConsumerStatefulWidget {
  const _SubtitleMenu({required this.embeddedTracks});

  final List<SubtitleTrack> embeddedTracks;

  @override
  ConsumerState<_SubtitleMenu> createState() => _SubtitleMenuState();
}

class _SubtitleMenuState extends ConsumerState<_SubtitleMenu> {
  /// The language whose subtitles are listed. Null until one is tapped,
  /// which lists the language of the subtitle in use, if any.
  String? _language;

  /// The heading over the listed language's subtitles.
  final GlobalKey _versionsKey = GlobalKey();

  static const EdgeInsets _sectionPadding = EdgeInsets.only(
    left: AppSpacing.xxl,
    right: AppSpacing.xxl,
    bottom: AppSpacing.md,
  );

  @override
  Widget build(BuildContext context) {
    final embeddedTracks = widget.embeddedTracks;
    final currentEmbeddedTrack = ref.watch(currentSubtitleTrackProvider).value;
    final currentExternalSub = ref.watch(currentExternalSubtitleProvider);
    final sidecars = ref.watch(sidecarSubtitlesProvider);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PickerSheetTile(
          icon: Icons.tune_rounded,
          title: 'Subtitle settings',
          subtitle:
              'Timing, size, position · '
              '${subtitleDelayLabel(ref.watch(subtitleDelayProvider))}',
          onTap: () => _openSettings(context),
        ),
        PickerSheetTile(
          icon: Icons.close_rounded,
          title: 'Off',
          selected:
              currentEmbeddedTrack == SubtitleTrack.no() &&
              currentExternalSub == null,
          onTap: () => _pickEmbedded(context, SubtitleTrack.no()),
        ),
        if (embeddedTracks.isNotEmpty) ...[
          const PickerSheetSection(label: 'IN THE VIDEO'),
          for (final track in embeddedTracks)
            PickerSheetTile(
              icon: Icons.subtitles_rounded,
              title: track.title ?? _languageOf(track) ?? 'Track ${track.id}',
              subtitle: _embeddedDetails(track),
              selected:
                  currentEmbeddedTrack?.id == track.id &&
                  currentExternalSub == null,
              onTap: () => _pickEmbedded(context, track),
            ),
        ],
        if (sidecars.isNotEmpty) ...[
          const PickerSheetSection(label: 'IN THIS FOLDER'),
          for (final sidecar in sidecars)
            PickerSheetTile(
              icon: Icons.insert_drive_file_rounded,
              title: sidecar.langName ?? sidecar.url,
              selected: currentExternalSub?.id == sidecar.id,
              onTap: () => currentExternalSub?.id == sidecar.id
                  ? Navigator.pop(context)
                  : _pickExternal(context, sidecar),
            ),
        ],
        ..._openSubtitlesSection(context, currentExternalSub),
      ],
    );
  }

  static String? _languageOf(SubtitleTrack track) {
    final code = track.language;
    return code == null ? null : Subtitle.getLanguageName(code);
  }

  static String? _embeddedDetails(SubtitleTrack track) {
    final details = [
      if (track.title != null) ?_languageOf(track),
      if (isPictureSubtitle(track)) 'Picture: only its timing can change',
    ];
    return details.isEmpty ? null : details.join(' · ');
  }

  /// OpenSubtitles results: one chip per language, and under them every
  /// subtitle there is in the chosen one — or why there are none.
  List<Widget> _openSubtitlesSection(
    BuildContext context,
    Subtitle? currentExternalSub,
  ) {
    final openSubtitlesAsync = ref.watch(availableSubtitlesProvider);
    final hasSubtitleContext = ref.watch(subtitleContextProvider) != null;
    final openSubtitles = openSubtitlesAsync.value ?? const <Subtitle>[];
    final isLoading = openSubtitlesAsync.isLoading && hasSubtitleContext;
    final note = AppType.caption();

    if (openSubtitles.isEmpty && !isLoading) {
      if (!hasSubtitleContext) return const [];
      return [
        Padding(
          padding: _sectionPadding.copyWith(top: AppSpacing.sm),
          child: Text('No subtitles found on OpenSubtitles', style: note),
        ),
      ];
    }

    final byLanguage = _groupSubtitlesByLanguage(openSubtitles);
    final language =
        _language ??
        byLanguage.entries
            .where((e) => e.value.any((s) => s.id == currentExternalSub?.id))
            .firstOrNull
            ?.key;

    return [
      Padding(
        padding: _sectionPadding.copyWith(
          top: AppSpacing.md,
          bottom: AppSpacing.sm,
        ),
        child: Row(
          children: [
            const MonoLabel('OPENSUBTITLES', letterSpacing: 0.12),
            if (isLoading) ...[
              const SizedBox(width: AppSpacing.sm),
              const SizedBox(
                width: 10,
                height: 10,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation(AppColors.accent),
                ),
              ),
            ],
          ],
        ),
      ),
      Padding(
        padding: _sectionPadding,
        child: openSubtitles.isEmpty
            ? Text('Loading subtitles…', style: note)
            : Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final MapEntry(:key, :value) in byLanguage.entries)
                    MediaHubFilterChip(
                      label: key,
                      count: value.length > 1 ? value.length : null,
                      selected: key == language,
                      onTap: () =>
                          _tapLanguage(context, key, value, currentExternalSub),
                    ),
                ],
              ),
      ),
      ..._versions(context, byLanguage[language], currentExternalSub),
    ];
  }

  /// List a language's subtitles, or load the only one it has.
  void _tapLanguage(
    BuildContext context,
    String language,
    List<Subtitle> subtitles,
    Subtitle? current,
  ) {
    if (subtitles.length > 1) {
      setState(() => _language = language);
      // With forty languages the list opens below the bottom of the sheet,
      // where the tap would look like it did nothing.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final heading = _versionsKey.currentContext;
        if (heading == null) return;
        unawaited(
          Scrollable.ensureVisible(heading, duration: AppDuration.normal),
        );
      });
    } else if (subtitles.single.id == current?.id) {
      Navigator.pop(context);
    } else {
      _pickExternal(context, subtitles.single);
    }
  }

  /// Every subtitle of one language, the likeliest fit for this video first.
  /// They used to be reduced to whichever OpenSubtitles listed first, with no
  /// way to reach the rest when that one was out of step.
  List<Widget> _versions(
    BuildContext context,
    List<Subtitle>? subtitles,
    Subtitle? current,
  ) {
    if (subtitles == null || subtitles.length < 2) return const [];
    final fileName = ref
        .read(currentExternalSubtitleProvider.notifier)
        .fileName;
    return [
      PickerSheetSection(
        key: _versionsKey,
        label: (subtitles.first.langName ?? subtitles.first.lang).toUpperCase(),
      ),
      for (final (index, subtitle) in bestMatchesFirst(
        subtitles,
        fileName,
      ).indexed)
        PickerSheetTile(
          icon: Icons.subtitles_rounded,
          title: subtitle.release ?? 'Version ${index + 1}',
          subtitle: _versionDetails(subtitle, fileName),
          selected: subtitle.id == current?.id,
          onTap: () => subtitle.id == current?.id
              ? Navigator.pop(context)
              : _pickExternal(context, subtitle),
        ),
    ];
  }

  static String? _versionDetails(Subtitle subtitle, String fileName) {
    final score = subtitleMatchScore(subtitle, fileName);
    final fps = subtitle.fpsMilli;
    final details = [
      if (score >= goodSubtitleMatch) 'Matches this video',
      if (score < 0) 'Another episode',
      ?subtitle.format,
      if (fps != null) '${_trimmedFps(fps)} fps',
    ];
    return details.isEmpty ? null : details.join(' · ');
  }

  /// 23976 → `23.976`, 25000 → `25`.
  static String _trimmedFps(int milli) =>
      (milli / 1000).toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');

  /// The sheet covers the subtitles, so it makes way for the panel.
  void _openSettings(BuildContext context) {
    final navigator = Navigator.of(context)..pop();
    unawaited(SubtitleSettingsPanel.show(navigator.context));
  }

  /// Off, or one of the file's own tracks.
  void _pickEmbedded(BuildContext context, SubtitleTrack track) {
    unawaited(ref.read(playerServiceProvider).setSubtitleTrack(track));
    unawaited(ref.read(currentExternalSubtitleProvider.notifier).chooseNone());
    Navigator.pop(context);
  }

  /// Load an external subtitle and remember it for this file.
  ///
  /// Everything needed after the sheet closes is read from [ref] *before* it
  /// closes, because [ref] closes with it. The load is a network round trip,
  /// and it used to finish by calling `ref.read` on the sheet's own
  /// `Consumer` — unmounted by then, so Riverpod threw: the subtitle
  /// appeared, but the choice was never recorded or saved, and a real load
  /// failure showed nothing because its snackbar went to the closed sheet's
  /// context.
  void _pickExternal(BuildContext context, Subtitle subtitle) {
    final player = ref.read(playerServiceProvider);
    final selection = ref.read(currentExternalSubtitleProvider.notifier);
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.pop(context);
    unawaited(
      loadExternalSubtitleChoice(
        player: player,
        selection: selection,
        messenger: messenger,
        subtitle: subtitle,
      ),
    );
  }

  /// The subtitles of each language: English first, then A–Z.
  Map<String, List<Subtitle>> _groupSubtitlesByLanguage(
    List<Subtitle> subtitles,
  ) {
    final grouped = <String, List<Subtitle>>{};
    for (final sub in subtitles) {
      final lang = sub.langName ?? sub.lang;
      grouped.putIfAbsent(lang, () => []).add(sub);
    }

    int rank(String name) {
      final lower = name.toLowerCase();
      if (lower == 'english' || lower == 'en' || lower == 'eng') return 0;
      return 1;
    }

    final keys = grouped.keys.toList()
      ..sort((a, b) {
        final byRank = rank(a).compareTo(rank(b));
        if (byRank != 0) return byRank;
        return a.toLowerCase().compareTo(b.toLowerCase());
      });
    return {for (final key in keys) key: grouped[key]!};
  }
}

/// Load [subtitle] into the player and record it as the choice for the
/// playing file, telling [messenger] in plain words if it fails.
///
/// Takes the player service and the selection notifier rather than a
/// `WidgetRef`: the picker closes before the load finishes, and a widget's
/// ref dies with the widget. Both of these belong to the app's provider
/// container and outlive it.
Future<void> loadExternalSubtitleChoice({
  required PlayerService player,
  required CurrentExternalSubtitleNotifier selection,
  required ScaffoldMessengerState? messenger,
  required Subtitle subtitle,
}) async {
  try {
    await player.loadExternalSubtitle(subtitle.url);
    await selection.choose(subtitle);
  } catch (e) {
    AppLog.e('[Subtitles] Failed to load subtitle ${subtitle.url}: $e');
    final language = subtitle.langName;
    AppSnackBar.showOn(
      messenger,
      message: isSidecarSubtitle(subtitle)
          ? "Couldn't load that subtitle file."
          : language == null || language.isEmpty
          ? "Couldn't load those subtitles. Try another."
          : "Couldn't load the $language subtitles. Try another.",
      kind: AppSnackBarKind.error,
    );
  }
}

/// Audio track selector button
class AudioTrackButton extends ConsumerWidget {
  final double iconSize;

  const AudioTrackButton({super.key, this.iconSize = AppIconSize.lg});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Real tracks only (see [isRealTrackId]): with one, there is nothing to
    // choose and the button stays hidden.
    final tracks = ref.watch(audioTracksProvider).value ?? const [];
    if (tracks.length <= 1) return const SizedBox.shrink();

    return IconButton(
      tooltip: 'Audio track',
      iconSize: iconSize,
      icon: const Icon(Icons.audiotrack_rounded, color: AppColors.onMedia),
      onPressed: () => _showAudioMenu(context, tracks),
    );
  }

  void _showAudioMenu(BuildContext context, List<AudioTrack> tracks) {
    unawaited(
      MediaHubPickerSheet.show<void>(
        context: context,
        title: 'Audio',
        icon: Icons.audiotrack_rounded,
        child: Consumer(
          builder: (context, ref, _) {
            final currentTrack = ref.watch(currentAudioTrackProvider).value;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final track in tracks)
                  PickerSheetTile(
                    icon: Icons.audiotrack_rounded,
                    title: track.title ?? track.language ?? 'Track ${track.id}',
                    subtitle: track.title != null ? track.language : null,
                    selected: currentTrack?.id == track.id,
                    onTap: () {
                      unawaited(
                        ref.read(playerServiceProvider).setAudioTrack(track),
                      );
                      Navigator.pop(context);
                    },
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Playback speed selector button
class PlaybackSpeedButton extends ConsumerWidget {
  final double iconSize;

  const PlaybackSpeedButton({super.key, this.iconSize = AppIconSize.lg});

  static const List<double> _speeds = [
    0.25,
    0.5,
    0.75,
    1.0,
    1.25,
    1.5,
    1.75,
    2.0,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentRate = ref.watch(playbackRateProvider).value ?? 1.0;

    // Match the visual height of the surrounding IconButtons (kMinInteractiveDimension = 48)
    // so the cluster row stays uniform regardless of which control is hovered.
    return Tooltip(
      message: 'Playback speed',
      child: InkWell(
        onTap: () => _showSpeedMenu(context, ref, currentRate),
        borderRadius: BorderRadius.circular(AppRadius.full),
        child: Container(
          height: iconSize + AppSpacing.md,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: currentRate != 1.0
                ? AppColors.onMedia.withValues(alpha: AppOpacity.medium / 255.0)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.full),
          ),
          child: Text(
            '${currentRate}x',
            style: AppType.mono(
              size: AppType.sizeBody,
              color: AppColors.onMedia,
              weight: currentRate != 1.0 ? FontWeight.w700 : FontWeight.w400,
              letterSpacing: 0,
            ),
          ),
        ),
      ),
    );
  }

  void _showSpeedMenu(BuildContext context, WidgetRef ref, double currentRate) {
    unawaited(
      MediaHubPickerSheet.show<void>(
        context: context,
        title: 'Playback speed',
        icon: Icons.speed_rounded,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final speed in _speeds)
              PickerSheetTile(
                icon: speed == 1.0
                    ? Icons.check_circle_rounded
                    : Icons.speed_rounded,
                title: speed == 1.0 ? 'Normal' : '${speed}x',
                selected: currentRate == speed,
                onTap: () {
                  unawaited(
                    ref.read(playerServiceProvider).setPlaybackRate(speed),
                  );
                  Navigator.pop(context);
                },
              ),
          ],
        ),
      ),
    );
  }
}
