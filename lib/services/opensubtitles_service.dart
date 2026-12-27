import 'package:dio/dio.dart';
import 'app_logger.dart';
import 'http_client.dart';

/// Service for fetching subtitles from OpenSubtitles v3 Stremio addon
class OpenSubtitlesService {
  static const String _baseUrl = 'https://opensubtitles-v3.strem.io';

  final Dio _dio;

  OpenSubtitlesService()
    : _dio = buildJsonDio(
        baseUrl: _baseUrl,
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 15),
      );

  /// Fetch subtitles for a movie by IMDB ID
  Future<List<Subtitle>> getMovieSubtitles(String imdbId) async {
    return _getSubtitles('movie', imdbId);
  }

  /// Fetch subtitles for a series episode by IMDB ID, season, and episode
  Future<List<Subtitle>> getSeriesSubtitles(
    String imdbId, {
    required int season,
    required int episode,
  }) async {
    return _getSubtitles('series', '$imdbId:$season:$episode');
  }

  Future<List<Subtitle>> _getSubtitles(String type, String id) async {
    try {
      final response = await _dio.get('/subtitles/$type/$id.json');

      if (response.statusCode == 200 && response.data != null) {
        final data = response.data as Map<String, dynamic>;
        final subtitles = data['subtitles'] as List<dynamic>?;

        if (subtitles == null || subtitles.isEmpty) {
          return [];
        }

        return subtitles
            .map((s) => Subtitle.fromJson(s as Map<String, dynamic>))
            .toList();
      }
      return [];
    } catch (e) {
      AppLog.e('[Subtitles] Error fetching subtitles: $e');
      return [];
    }
  }
}

/// Represents a subtitle from OpenSubtitles
class Subtitle {
  final String id;
  final String url;
  final String lang;
  final String? langName;

  /// The release it was timed for, e.g. `The.Matrix.1999.720p.HDTV.x264-THOR`.
  /// Null for a file found beside the video, and for a choice saved before
  /// 0.9.2.
  final String? release;

  /// Where that release came from, e.g. `BluRay`.
  final String? format;

  /// Frame rate it was timed for, in thousandths: 23976 is 23.976 fps.
  final int? fpsMilli;

  Subtitle({
    required this.id,
    required this.url,
    required this.lang,
    this.langName,
    this.release,
    this.format,
    this.fpsMilli,
  });

  /// From an OpenSubtitles answer, or from [toJson].
  factory Subtitle.fromJson(Map<String, dynamic> json) {
    // OpenSubtitles format: "lang" contains the language code
    // "url" contains the subtitle file URL
    // "id" is a unique identifier
    final lang = json['lang'] as String? ?? 'Unknown';
    final fps = json['fpsMilli'];

    return Subtitle(
      id: json['id']?.toString() ?? '',
      url: json['url'] as String? ?? '',
      lang: lang,
      langName: json['langName'] as String? ?? getLanguageName(lang),
      release:
          _text(json['movieReleaseName']) ??
          _text(json['subtitleFileName'])?.replaceFirst(_extension, ''),
      format: _text(json['releaseFormat']),
      fpsMilli: fps is int && fps > 0 ? fps : null,
    );
  }

  static final RegExp _extension = RegExp(r'\.[A-Za-z0-9]{2,4}$');

  static String? _text(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'url': url,
    'lang': lang,
    if (langName != null) 'langName': langName,
    if (release != null) 'movieReleaseName': release,
    if (format != null) 'releaseFormat': format,
    if (fpsMilli != null) 'fpsMilli': fpsMilli,
  };

  /// Get human-readable language name from code
  static String getLanguageName(String code) =>
      _languageNames[code.toLowerCase()] ?? code.toUpperCase();

  /// By ISO 639-1 code, and by both ISO 639-2 codes where a language has two
  /// (`fre` and `fra`): OpenSubtitles answers with either.
  static const Map<String, String> _languageNames = {
    'en': 'English',
    'eng': 'English',
    'es': 'Spanish',
    'spa': 'Spanish',
    'fr': 'French',
    'fre': 'French',
    'fra': 'French',
    'de': 'German',
    'ger': 'German',
    'deu': 'German',
    'it': 'Italian',
    'ita': 'Italian',
    'pt': 'Portuguese',
    'por': 'Portuguese',
    'pob': 'Portuguese (Brazil)',
    'ru': 'Russian',
    'rus': 'Russian',
    'ar': 'Arabic',
    'ara': 'Arabic',
    'zh': 'Chinese',
    'chi': 'Chinese',
    'zho': 'Chinese',
    'zht': 'Chinese (traditional)',
    'zhe': 'Chinese (bilingual)',
    'ja': 'Japanese',
    'jpn': 'Japanese',
    'ko': 'Korean',
    'kor': 'Korean',
    'nl': 'Dutch',
    'dut': 'Dutch',
    'nld': 'Dutch',
    'pl': 'Polish',
    'pol': 'Polish',
    'tr': 'Turkish',
    'tur': 'Turkish',
    'sv': 'Swedish',
    'swe': 'Swedish',
    'no': 'Norwegian',
    'nor': 'Norwegian',
    'nob': 'Norwegian',
    'da': 'Danish',
    'dan': 'Danish',
    'fi': 'Finnish',
    'fin': 'Finnish',
    'he': 'Hebrew',
    'heb': 'Hebrew',
    'hi': 'Hindi',
    'hin': 'Hindi',
    'th': 'Thai',
    'tha': 'Thai',
    'vi': 'Vietnamese',
    'vie': 'Vietnamese',
    'id': 'Indonesian',
    'ind': 'Indonesian',
    'ms': 'Malay',
    'may': 'Malay',
    'msa': 'Malay',
    'el': 'Greek',
    'gre': 'Greek',
    'ell': 'Greek',
    'cs': 'Czech',
    'cze': 'Czech',
    'ces': 'Czech',
    'hu': 'Hungarian',
    'hun': 'Hungarian',
    'ro': 'Romanian',
    'rum': 'Romanian',
    'ron': 'Romanian',
    'bg': 'Bulgarian',
    'bul': 'Bulgarian',
    'hr': 'Croatian',
    'hrv': 'Croatian',
    'uk': 'Ukrainian',
    'ukr': 'Ukrainian',
    'sl': 'Slovenian',
    'slv': 'Slovenian',
    'sr': 'Serbian',
    'srp': 'Serbian',
    'scc': 'Serbian',
    'bs': 'Bosnian',
    'bos': 'Bosnian',
    'sk': 'Slovak',
    'slo': 'Slovak',
    'slk': 'Slovak',
    'fa': 'Persian',
    'per': 'Persian',
    'fas': 'Persian',
    'et': 'Estonian',
    'est': 'Estonian',
    'lv': 'Latvian',
    'lav': 'Latvian',
    'lt': 'Lithuanian',
    'lit': 'Lithuanian',
    'is': 'Icelandic',
    'ice': 'Icelandic',
    'isl': 'Icelandic',
    'sq': 'Albanian',
    'alb': 'Albanian',
    'sqi': 'Albanian',
    'mk': 'Macedonian',
    'mac': 'Macedonian',
    'mkd': 'Macedonian',
    'ca': 'Catalan',
    'cat': 'Catalan',
    'ku': 'Kurdish',
    'kur': 'Kurdish',
    'ur': 'Urdu',
    'urd': 'Urdu',
    'bn': 'Bengali',
    'ben': 'Bengali',
  };

  @override
  String toString() => '$langName ($lang)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Subtitle && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;
}

/// How well [subtitle] suits the video named [fileName]: 0 when nothing says
/// either way, below 0 when it is for another episode.
///
/// Subtitles are timed for one release, so the same release group is the best
/// sign, then the same source — a Blu-ray rip and a TV recording of one
/// episode start at different moments. OpenSubtitles files some subtitles
/// under the wrong episode, and the release name gives those away.
int subtitleMatchScore(Subtitle subtitle, String fileName) {
  final release = subtitle.release;
  if (release == null) return 0;

  final episode = _episodeOf(fileName);
  final otherEpisode = _episodeOf(release);
  if (episode != null && otherEpisode != null && episode != otherEpisode) {
    return -1;
  }

  final video = _nameParts(fileName);
  var score = 0;
  final group = _releaseGroup.firstMatch(release)?.group(1)?.toLowerCase();
  if (group != null && !_notAGroup.contains(group) && video.contains(group)) {
    score += 4;
  }
  final source = _sourceOf(video);
  final otherSource =
      _sourceOf(_nameParts(release)) ??
      _sourceOf(_nameParts(subtitle.format ?? ''));
  if (source != null && source == otherSource) score += 3;
  return score;
}

/// The least [subtitleMatchScore] worth calling a match.
const int goodSubtitleMatch = 3;

/// [subtitles] with the ones that suit [fileName] first, otherwise in the
/// order they came.
List<Subtitle> bestMatchesFirst(List<Subtitle> subtitles, String fileName) {
  final scored = [
    for (final (index, subtitle) in subtitles.indexed)
      (subtitle, subtitleMatchScore(subtitle, fileName), index),
  ];
  scored.sort((a, b) {
    final byScore = b.$2.compareTo(a.$2);
    return byScore != 0 ? byScore : a.$3.compareTo(b.$3);
  });
  return [for (final (subtitle, _, _) in scored) subtitle];
}

/// `Show.S01E01.WEB-DL` → show, s01e01, web, dl.
List<String> _nameParts(String name) => [
  for (final part in name.toLowerCase().split(RegExp(r'[^a-z0-9]+')))
    if (part.isNotEmpty) part,
];

/// The group a release name ends with: `…x264-NTb`, `…x264-NTb.mkv`.
final RegExp _releaseGroup = RegExp(r'-([A-Za-z0-9]{2,})(?:\.[a-z0-9]{2,4})?$');

/// What follows the last dash of some release names without being a group:
/// `WEB-DL`, `DTS-HD`.
const Set<String> _notAGroup = {'dl', 'hd', 'ray', 'rip', 'eng', 'english'};

final RegExp _episodeCode = RegExp(
  r'(?:\bs(\d{1,2})[^a-z0-9]*e(\d{1,3})|\b(\d{1,2})x(\d{2,3}))(?!\d)',
  caseSensitive: false,
);

(int, int)? _episodeOf(String name) {
  final match = _episodeCode.firstMatch(name.replaceAll('_', ' '));
  if (match == null) return null;
  return (
    int.parse(match.group(1) ?? match.group(3)!),
    int.parse(match.group(2) ?? match.group(4)!),
  );
}

String? _sourceOf(List<String> parts) {
  for (final part in parts) {
    switch (part) {
      case 'bluray' || 'bdrip' || 'brrip' || 'bdremux' || 'blu' || 'bd':
        return 'bluray';
      case 'web' || 'webrip' || 'webdl':
        return 'web';
      case 'hdtv' || 'pdtv' || 'dsr' || 'tvrip':
        return 'tv';
      case 'dvd' || 'dvdrip' || 'dvd5' || 'dvd9' || 'dvdscr':
        return 'dvd';
    }
  }
  return null;
}
