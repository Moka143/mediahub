import 'package:flutter_test/flutter_test.dart';

import 'package:mediahub/services/opensubtitles_service.dart';

void main() {
  group('Subtitle.getLanguageName', () {
    test('resolves two-letter and three-letter ISO codes', () {
      expect(Subtitle.getLanguageName('en'), 'English');
      expect(Subtitle.getLanguageName('eng'), 'English');
      expect(Subtitle.getLanguageName('ar'), 'Arabic');
      expect(Subtitle.getLanguageName('ara'), 'Arabic');
    });

    test('is case-insensitive', () {
      expect(Subtitle.getLanguageName('EN'), 'English');
      expect(Subtitle.getLanguageName('Fre'), 'French');
    });

    test('upper-cases an unrecognised code as its own fallback', () {
      expect(Subtitle.getLanguageName('xx'), 'XX');
      expect(Subtitle.getLanguageName(''), '');
    });
  });

  group('Subtitle.fromJson', () {
    test('derives langName from lang when the field is absent', () {
      final subtitle = Subtitle.fromJson({
        'id': '1',
        'url': 'https://example.invalid/sub.srt',
        'lang': 'es',
      });

      expect(subtitle.langName, 'Spanish');
    });

    test('prefers an explicit langName', () {
      final subtitle = Subtitle.fromJson({
        'id': '1',
        'url': 'https://example.invalid/sub.srt',
        'lang': 'es',
        'langName': 'Español',
      });

      expect(subtitle.langName, 'Español');
    });

    test('defaults a missing lang to Unknown', () {
      final subtitle = Subtitle.fromJson({'id': '1', 'url': ''});

      expect(subtitle.lang, 'Unknown');
      expect(subtitle.langName, 'UNKNOWN');
    });
  });

  group('what OpenSubtitles says about a subtitle', () {
    // As the add-on answers, trimmed.
    final answer = {
      'id': '3557878',
      'url': 'https://example.invalid/file/1',
      'lang': 'fra',
      'subtitleFileName': 'The.Matrix.1999.BluRay.1080p.x264.DTS-WiKi.srt',
      'movieReleaseName': 'The.Matrix.1999.BluRay.1080p.x264.DTS-WiKi',
      'releaseGroup': 'WiKi',
      'releaseFormat': 'BluRay',
      'fpsMilli': 23976,
    };

    test('its release is kept, through a save too', () {
      for (final subtitle in [
        Subtitle.fromJson(answer),
        Subtitle.fromJson(Subtitle.fromJson(answer).toJson()),
      ]) {
        expect(subtitle.release, answer['movieReleaseName']);
        expect(subtitle.format, 'BluRay');
        expect(subtitle.fpsMilli, 23976);
        // The API uses the other three-letter code for a dozen languages.
        expect(subtitle.langName, 'French');
      }
    });

    test('the file name stands in for a missing release name', () {
      final subtitle = Subtitle.fromJson({...answer, 'movieReleaseName': ''});
      expect(subtitle.release, 'The.Matrix.1999.BluRay.1080p.x264.DTS-WiKi');
    });

    test('a choice saved by 0.9.1 still loads', () {
      final subtitle = Subtitle.fromJson({
        'id': '1',
        'url': 'https://example.invalid/1',
        'lang': 'eng',
        'langName': 'English',
        'savedAt': 1700000000000,
      });
      expect(subtitle.langName, 'English');
      expect(subtitle.release, isNull);
      expect(subtitle.fpsMilli, isNull);
    });
  });

  group('bestMatchesFirst', () {
    Subtitle sub(String release, {String? format}) => Subtitle(
      id: release,
      url: '',
      lang: 'eng',
      release: release,
      format: format,
    );
    List<String?> order(String video, List<Subtitle> subtitles) => [
      for (final s in bestMatchesFirst(subtitles, video)) s.release,
    ];

    test('same group, then same source, then the rest as they came', () {
      expect(
        order('Show.S01E01.720p.BluRay.x264-REWARD.mkv', [
          sub('Show S01E01'),
          sub('Show.S01E01.HDTV.XviD-FEVER'),
          sub('Show.S01E01.1080p.BluRay.x264-HDChina'),
          sub('Show.S01E01.720p.BluRay.x264-REWARD'),
        ]),
        [
          'Show.S01E01.720p.BluRay.x264-REWARD',
          'Show.S01E01.1080p.BluRay.x264-HDChina',
          'Show S01E01',
          'Show.S01E01.HDTV.XviD-FEVER',
        ],
      );
    });

    test('another episode goes last', () {
      // OpenSubtitles really does list these under S01E01.
      const video = 'Show.S01E01.720p.BRRip.XviD-VLiS.mkv';
      expect(
        order(video, [sub('Show.S01E03.BRRip.XviD-VLiS'), sub('Show 1x01')]),
        ['Show 1x01', 'Show.S01E03.BRRip.XviD-VLiS'],
      );
      expect(subtitleMatchScore(sub('Show S01.E01.2011'), video), 0);
    });

    test('WEB-DL is a source, not a group called DL', () {
      expect(
        subtitleMatchScore(
          sub('Show.S01E01.1080p.WEB-DL'),
          'Show.S01E01.720p.WEB-DL.mkv',
        ),
        3,
      );
      expect(
        subtitleMatchScore(
          sub('Show S01E01', format: 'BluRay'),
          'Show.S01E01.BDRip.mkv',
        ),
        greaterThanOrEqualTo(goodSubtitleMatch),
      );
    });
  });
}
