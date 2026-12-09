class AnisFmTrack {
  const AnisFmTrack({
    required this.number,
    required this.name,
    required this.url,
  });

  final int number;
  final String name;
  final String url;

  String get id => 'anis_sport_$number';

  @override
  String toString() => 'AnisFmTrack($number, $name)';
}

class AnisFmService {
  static const trackCount = 5;

  static const List<String> _bundledUrls = [
    String.fromEnvironment('ANIS_FM_TRACK_1'),
    String.fromEnvironment('ANIS_FM_TRACK_2'),
    String.fromEnvironment('ANIS_FM_TRACK_3'),
    String.fromEnvironment('ANIS_FM_TRACK_4'),
    String.fromEnvironment('ANIS_FM_TRACK_5'),
  ];

  static bool _isValidTrackUrl(String raw, int number) {
    final uri = Uri.tryParse(raw);
    if (uri == null) return false;

    final token = uri.queryParameters['token']?.trim();

    // Match the release workflow's accepted contract: HTTP(S), exact host/path,
    // and a non-empty token. The previous extra user-info/fragment checks
    // could reject build-validated secrets and turn all five tracks into [].
    return (uri.isScheme('http') || uri.isScheme('https')) &&
        uri.host.toLowerCase() == 'radio.anisfm.vip' &&
        uri.path == '/live/pn/$number' &&
        (token?.isNotEmpty ?? false);
  }

  /// Returns the five build-in tracks only when all build secrets are valid.
  /// An empty list means the APK was built without a complete configuration.
  static List<AnisFmTrack> get bundledTracks {
    final tracks = <AnisFmTrack>[];

    for (var number = 1; number <= trackCount; number++) {
      final url = _bundledUrls[number - 1];
      if (!_isValidTrackUrl(url, number)) return const [];

      tracks.add(
        AnisFmTrack(number: number, name: 'Anis Sport $number', url: url),
      );
    }

    return List.unmodifiable(tracks);
  }

  /// Kept for validating M3U playlist formats in unit tests.
  /// The app itself uses bundledTracks and does not ask users to import files.
  static List<AnisFmTrack> parsePlaylist(String content) {
    if (content.trim().isEmpty || content.length > 1048576) {
      throw const FormatException('ملف قائمة التعليق غير صالح.');
    }

    final found = <int, AnisFmTrack>{};
    String? pendingName;

    for (final raw
        in content
            .replaceFirst('\uFEFF', '')
            .replaceAll('\r', '')
            .split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) continue;

      if (line.startsWith('#EXTINF:')) {
        final comma = line.indexOf(',');
        pendingName = comma < 0 ? null : line.substring(comma + 1).trim();
        continue;
      }

      if (line.startsWith('#') || pendingName == null) continue;

      final match = RegExp(
        r'^Anis\s+Sport\s+([1-5])$',
        caseSensitive: false,
      ).firstMatch(pendingName);

      pendingName = null;
      if (match == null) continue;

      final number = int.parse(match.group(1)!);
      if (!_isValidTrackUrl(line, number)) continue;

      found[number] = AnisFmTrack(
        number: number,
        name: 'Anis Sport $number',
        url: line,
      );
    }

    if (found.length != trackCount) {
      throw FormatException(
        'تعذر العثور على المسارات الخمسة الصالحة '
        '(${found.length}/$trackCount). تحقق من ملف القائمة.',
      );
    }

    return List.generate(trackCount, (i) => found[i + 1]!);
  }
}
