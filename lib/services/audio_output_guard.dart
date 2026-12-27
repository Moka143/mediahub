import 'dart:async';

import 'package:media_kit/media_kit.dart';

import 'app_logger.dart';

/// Brings the sound back when the audio device goes away under the player.
///
/// A long pause lets things sleep: an HDMI display takes its speakers with
/// it, a Bluetooth headset disconnects, Windows invalidates the stream. mpv
/// notices, fails to open a device, says "Could not open/initialize audio
/// device -> no sound" and *deselects the audio track* — so the film plays
/// on silently, and stayed silent after the device was back until the file
/// was opened again.
///
/// Three things prevent that:
///
///   * `audio-fallback-to-null` — with no device to open, mpv keeps the
///     track and plays it into nothing, so there is something to bring back;
///   * the output is reopened when playback resumes after [longPause];
///   * it is also reopened when the list of devices changes while playing
///     into nothing, since a display can take seconds to come back after
///     the user has pressed play.
class AudioOutputGuard {
  AudioOutputGuard({
    required Player player,
    DateTime Function() now = DateTime.now,
  }) : _player = player,
       _now = now;

  /// Pauses at least this long reopen the output on resume. Reopening costs
  /// a blink of silence, so an ordinary short pause does not.
  static const Duration longPause = Duration(seconds: 15);

  /// Devices come back as a burst of changes; act once it has settled.
  static const Duration deviceSettleDelay = Duration(milliseconds: 700);

  final Player _player;
  final DateTime Function() _now;

  StreamSubscription<bool>? _playingSubscription;
  StreamSubscription<List<AudioDevice>>? _devicesSubscription;
  Timer? _deviceTimer;

  bool _active = false;
  DateTime? _pausedAt;

  /// The audio track last seen playing, by mpv's id. `aid=auto` does not
  /// bring back a track mpv has dropped; naming it does.
  String? _trackId;

  /// A file is about to open.
  Future<void> begin() async {
    _active = true;
    _pausedAt = null;
    _trackId = null;
    _playingSubscription ??= _player.stream.playing.listen(_onPlaying);
    _devicesSubscription ??= _player.stream.audioDevices.listen(
      (_) => _onDevicesChanged(),
    );
    final platform = _player.platform;
    if (platform is! NativePlayer) return;
    await platform.setProperty('audio-fallback-to-null', 'yes');
  }

  /// Playback has stopped: nothing to look after.
  void end() {
    _active = false;
    _pausedAt = null;
    _deviceTimer?.cancel();
  }

  void dispose() {
    end();
    unawaited(_playingSubscription?.cancel());
    unawaited(_devicesSubscription?.cancel());
  }

  void _onPlaying(bool playing) {
    if (!_active) return;
    if (!playing) {
      _pausedAt ??= _now();
      unawaited(_rememberTrack());
      return;
    }
    final pausedAt = _pausedAt;
    _pausedAt = null;
    if (pausedAt == null) return;
    final paused = _now().difference(pausedAt);
    unawaited(
      _restore(
        'resumed after ${paused.inSeconds} s',
        force: paused >= longPause,
      ),
    );
  }

  void _onDevicesChanged() {
    if (!_active) return;
    _deviceTimer?.cancel();
    _deviceTimer = Timer(
      deviceSettleDelay,
      () => unawaited(_restore('audio devices changed')),
    );
  }

  Future<void> _rememberTrack() async {
    final platform = _player.platform;
    if (platform is! NativePlayer) return;
    final id = await platform.getProperty('aid');
    if (int.tryParse(id) != null) _trackId = id;
  }

  /// Reopen the audio output if it is lost, or in any case when [force]d.
  Future<void> _restore(String why, {bool force = false}) async {
    final platform = _player.platform;
    if (!_active || platform is! NativePlayer) return;
    try {
      final output = await platform.getProperty('current-ao');
      final track = await platform.getProperty('aid');
      final dropped = _trackId != null && int.tryParse(track) == null;
      if (!force && !dropped && output != 'null') return;
      if (!_active) return;

      if (dropped) {
        await platform.setProperty('aid', _trackId!);
      } else {
        await platform.command(const ['ao-reload']);
      }
      AppLog.i(
        '[Audio] $why: output was ${output.isEmpty ? 'closed' : output}, '
        'track ${dropped ? 'dropped' : track} — reopened',
      );
    } catch (e) {
      AppLog.w('[Audio] $why: could not reopen the output: $e');
    }
  }
}
