import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:mediahub/models/local_media_file.dart';
import 'package:mediahub/providers/player_provider.dart';
import 'package:mediahub/providers/settings_provider.dart';
import 'package:mediahub/services/audio_output_guard.dart';
import 'package:mediahub/services/player_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'player_test_fakes.dart';

/// What the player asks of mpv itself, and when.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  stubWindowManager();

  final film = LocalMediaFile(
    path: '/library/Arrival.mkv',
    fileName: 'Arrival.mkv',
    sizeBytes: 4 << 30,
    modifiedDate: DateTime(2026),
    extension: 'mkv',
  );

  late FakePlayer player;
  late FakeNativePlayer mpv;

  setUp(() {
    player = FakePlayer();
    mpv = FakeNativePlayer(player);
    player.platform = mpv;
  });

  tearDown(() => player.dispose());

  group('PlayerService', () {
    late ProviderContainer container;
    late PlayerService service;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          playerProvider.overrideWithValue(player),
          videoControllerProvider.overrideWith((ref) {
            player.calls.add('video output');
            return FakeVideoController();
          }),
        ],
      );
      service = container.read(playerServiceProvider);
      player.state = const PlayerState(duration: Duration(hours: 2));
    });

    tearDown(() => container.dispose());

    /// Open [film], and have mpv know how long it is.
    Future<void> open() async {
      await service.openFile(film);
      player.state = const PlayerState(duration: Duration(hours: 2));
      player.calls.clear();
    }

    test('there is a video output before there is a video', () async {
      // Made after the open, mpv had nowhere to draw on the first play of
      // each run: it dropped the picture and played the sound over black.
      await service.openFile(film);
      final calls = player.calls;
      expect(calls, containsAll(['video output', 'open']));
      expect(calls.indexOf('video output'), lessThan(calls.indexOf('open')));
    });

    test('losing the audio device does not cost the audio track', () async {
      await service.openFile(film);
      expect(mpv.properties['audio-fallback-to-null'], 'yes');
    });

    test('a new external subtitle replaces the last', () async {
      await open();
      await service.loadExternalSubtitle('a.srt');
      await service.loadExternalSubtitle('b.srt');
      expect(mpv.properties['sid'], '2');
      expect(player.calls, contains('sub-remove 1'));
    });

    test('two asked for at once load in turn', () async {
      await open();
      await Future.wait([
        service.loadExternalSubtitle('a.srt'),
        service.loadExternalSubtitle('b.srt'),
      ]);
      expect(mpv.properties['sid'], '2');
      expect(player.calls, contains('sub-remove 1'));
      expect(player.calls, isNot(contains('sub-remove 2')));
    });

    test('the same one again is selected, not loaded twice', () async {
      // Full screen re-applies the subtitle in use.
      await open();
      await service.loadExternalSubtitle('a.srt');
      player.calls.clear();
      await service.loadExternalSubtitle('a.srt');
      expect(player.calls, isEmpty);
      expect(mpv.properties['sid'], '1');

      // …and again if mpv let go of it.
      mpv.properties['sid'] = 'no';
      await service.loadExternalSubtitle('a.srt');
      expect(player.calls, isNot(contains(startsWith('sub-add'))));
      expect(mpv.properties['sid'], '1');
    });

    test('the line on screen outlives what does not change it', () async {
      // media_kit clears it whenever it is handed a track, and mpv only
      // sends a line when it changes: the screen stayed empty until the next.
      await open();
      const embedded = SubtitleTrack('7', null, 'eng', codec: 'subrip');
      await service.setSubtitleTrack(embedded);
      mpv.unreadableSubtitles.add('gone.srt');
      Future<void> failToLoad() => expectLater(
        service.loadExternalSubtitle('gone.srt'),
        throwsA(isA<SubtitleLoadException>()),
      );

      final lines = <List<String>>[];
      final sub = player.stream.subtitle.listen(lines.add);
      addTearDown(sub.cancel);

      await service.setSubtitleTrack(embedded);
      await failToLoad();
      await pumpEventQueue();
      expect(lines, isEmpty, reason: "one of the file's own tracks");
      // What full screen puts back.
      expect(player.state.track.subtitle, embedded);

      await service.loadExternalSubtitle('a.srt');
      lines.clear();
      await service.loadExternalSubtitle('a.srt');
      await failToLoad();
      await pumpEventQueue();
      expect(lines, isEmpty, reason: 'an external subtitle');
    });

    test('turning subtitles off clears the line', () async {
      await open();
      await service.loadExternalSubtitle('a.srt');
      final lines = <List<String>>[];
      final sub = player.stream.subtitle.listen(lines.add);
      addTearDown(sub.cancel);
      await service.setSubtitleTrack(SubtitleTrack.no());
      await pumpEventQueue();
      expect(lines, [
        ['', ''],
      ]);
      expect(mpv.properties['sid'], 'no');
    });

    test('one that cannot be read says so and changes nothing', () async {
      await open();
      await service.loadExternalSubtitle('a.srt');
      mpv.unreadableSubtitles.add('gone.srt');
      await expectLater(
        service.loadExternalSubtitle('gone.srt'),
        throwsA(isA<SubtitleLoadException>()),
      );
      expect(mpv.properties['sid'], '1');
      expect(player.calls, isNot(contains('sub-remove 1')));

      // …and does not hold up the next.
      await service.loadExternalSubtitle('b.srt');
      expect(mpv.properties['sid'], '2');
    });

    test('mpv draws picture subtitles, and only those', () async {
      await open();
      await service.setSubtitleTrack(
        const SubtitleTrack('3', null, 'eng', codec: 'hdmv_pgs_subtitle'),
      );
      expect(mpv.properties['sub-visibility'], 'yes');
      await service.setSubtitleTrack(
        const SubtitleTrack('4', null, 'eng', codec: 'subrip'),
      );
      expect(mpv.properties['sub-visibility'], 'no');
    });

    test('a shift reaches mpv in seconds', () async {
      await service.setSubtitleDelay(const Duration(milliseconds: -1250));
      expect(mpv.properties['sub-delay'], '-1.250');
    });
  });

  group('AudioOutputGuard', () {
    late DateTime now;
    late AudioOutputGuard guard;

    setUp(() async {
      now = DateTime(2026);
      mpv.properties['current-ao'] = 'wasapi';
      guard = AudioOutputGuard(player: player, now: () => now);
      await guard.begin();
      player.calls.clear();
    });

    tearDown(() => guard.dispose());

    Future<void> pauseFor(Duration length, {void Function()? during}) async {
      player.playing.add(false);
      await pumpEventQueue();
      during?.call();
      now = now.add(length);
      player.playing.add(true);
      await pumpEventQueue();
    }

    test('a long pause reopens the output', () async {
      await pauseFor(const Duration(minutes: 5));
      expect(player.calls, ['ao-reload']);
    });

    test('a short one leaves it alone', () async {
      await pauseFor(const Duration(seconds: 3));
      expect(player.calls, isEmpty);
    });

    test('a track mpv dropped is chosen again by its number', () async {
      // `aid=auto` leaves it dropped.
      mpv.properties['aid'] = '2';
      await pauseFor(
        const Duration(minutes: 5),
        during: () => mpv.properties['aid'] = 'no',
      );
      expect(player.calls, ['aid=2']);
    });

    test('the output is reopened when its device comes back', () async {
      mpv.properties['current-ao'] = 'null';
      // A burst, as Windows sends.
      player.audioDevices
        ..add([AudioDevice.auto()])
        ..add([AudioDevice.auto()]);
      await Future<void>.delayed(
        AudioOutputGuard.deviceSettleDelay + const Duration(milliseconds: 100),
      );
      expect(player.calls, ['ao-reload']);
    });

    test('device changes are ignored while there is sound', () async {
      player.audioDevices.add([AudioDevice.auto()]);
      await Future<void>.delayed(
        AudioOutputGuard.deviceSettleDelay + const Duration(milliseconds: 100),
      );
      expect(player.calls, isEmpty);
    });

    test('nothing happens once playback has stopped', () async {
      guard.end();
      await pauseFor(const Duration(minutes: 5));
      expect(player.calls, isEmpty);
    });
  });
}
