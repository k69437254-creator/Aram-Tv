import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A public M3U source. Some sources are already sports-only; mixed sources
/// are filtered using their group title and channel name before import.
class IptvPlaylistSource {
  const IptvPlaylistSource({
    required this.id,
    required this.title,
    required this.url,
    required this.description,
    required this.sportsOnly,
  });

  final String id;
  final String title;
  final String url;
  final String description;
  final bool sportsOnly;
}

class IptvChannelEntry {
  const IptvChannelEntry({
    required this.name,
    required this.streamUrl,
    this.logoUrl,
    this.tvgId,
    this.groupTitle,
    this.userAgent,
  });

  final String name;
  final String streamUrl;
  final String? logoUrl;
  final String? tvgId;
  final String? groupTitle;
  final String? userAgent;
}

/// Downloads and parses M3U channel lists for Aram Tv.
/// This reads playlist metadata only; the video itself is streamed by the
/// app's existing VideoPlayer/ExoPlayer pipeline.
class IptvPlaylistService {
  static const int maxPlaylistBytes = 12 * 1024 * 1024;

  static const String freeCodecsSportsPageUrl =
      'https://www.free-codecs.com/app/iptv-finder/playlist/?cat=sports';

  static const List<IptvPlaylistSource> sources = [
    IptvPlaylistSource(
      id: 'iptv_org_sports',
      title: 'IPTV-ORG — قائمة الرياضة',
      url: 'https://iptv-org.github.io/iptv/categories/sports.m3u',
      description: 'القائمة الرياضية الأساسية. تُجلب من جديد عند كل تحديث.',
      sportsOnly: true,
    ),
    IptvPlaylistSource(
      id: 'apsattv_lg',
      title: 'APSATTV — قائمة LG',
      url: 'https://www.apsattv.com/lg.m3u',
      description: 'قائمة عامة؛ يحتفظ التطبيق بالقنوات التي يمكن تصنيفها رياضياً.',
      sportsOnly: false,
    ),
    IptvPlaylistSource(
      id: 'apsattv_xumo',
      title: 'APSATTV — قائمة Xumo',
      url: 'https://www.apsattv.com/xumo.m3u',
      description: 'مصدر إضافي؛ تُفلتر الأسماء والمجموعات غير الرياضية.',
      sportsOnly: false,
    ),
  ];

  Future<String> download(IptvPlaylistSource source) async {
    final uri = Uri.tryParse(source.url);
    if (uri == null || !(uri.isScheme('https') || uri.isScheme('http'))) {
      throw const FormatException('رابط قائمة M3U غير صالح.');
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..maxConnectionsPerHost = 2;
    try {
      final request = await client.getUrl(uri).timeout(
            const Duration(seconds: 25),
          );
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'AramTv/1.1 (M3U playlist importer)',
      );
      request.headers.set(HttpHeaders.acceptHeader, 'audio/x-mpegurl, text/plain, */*');

      final response = await request.close().timeout(
            const Duration(seconds: 25),
          );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'تعذّر تنزيل القائمة (HTTP ${response.statusCode}).',
          uri: uri,
        );
      }

      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 30))) {
        if (bytes.length + chunk.length > maxPlaylistBytes) {
          throw const FormatException(
            'حجم قائمة M3U أكبر من الحد المسموح (12 ميغابايت).',
          );
        }
        bytes.addAll(chunk);
      }
      return utf8.decode(bytes, allowMalformed: true).replaceFirst('\uFEFF', '');
    } finally {
      client.close(force: true);
    }
  }

  /// Parses standard extended M3U metadata, validates HTTP(S) stream URLs,
  /// removes duplicate stream URLs and optionally filters mixed playlists.
  static List<IptvChannelEntry> parsePlaylist(
    String text, {
    required bool sportsOnly,
  }) {
    if (text.trim().isEmpty) return const [];
    if (text.length > maxPlaylistBytes) {
      throw const FormatException('ملف القائمة أكبر من الحد المسموح.');
    }

    final lines = text.replaceFirst('\uFEFF', '').replaceAll('\r', '').split('\n');
    final head = lines.take(12).join('\n').toLowerCase();
    if (head.contains('#ext-x-targetduration') ||
        head.contains('#ext-x-media-sequence') ||
        head.contains('#ext-x-stream-inf')) {
      throw const FormatException(
        'هذا ملف HLS لفيديو واحد، وليس قائمة قنوات M3U. نزّل قائمة القنوات كاملة.',
      );
    }

    final entries = <IptvChannelEntry>[];
    final seenUrls = <String>{};
    String? pendingName;
    String? pendingLogo;
    String? pendingTvgId;
    String? pendingGroup;
    String? pendingUserAgent;

    void clearPending() {
      pendingName = null;
      pendingLogo = null;
      pendingTvgId = null;
      pendingGroup = null;
      pendingUserAgent = null;
    }

    for (final raw in lines) {
      final line = raw.trim();
      if (line.isEmpty) continue;

      if (line.startsWith('#EXTINF:')) {
        clearPending();
        final comma = line.indexOf(',');
        final attributes = _parseAttributes(line);
        final displayedName = comma >= 0 ? line.substring(comma + 1).trim() : '';
        final metadataName = attributes['tvg-name']?.trim() ?? '';
        pendingName = displayedName.isNotEmpty ? displayedName : metadataName;
        pendingLogo = _normaliseOptionalUrl(attributes['tvg-logo']);
        pendingTvgId = _nonEmpty(attributes['tvg-id']);
        pendingGroup = _nonEmpty(attributes['group-title']);

        // Ignore entries without a channel name. This also avoids treating
        // ordinary HLS media segment EXTINF lines as named channels.
        if (pendingName == null || pendingName!.isEmpty) clearPending();
        continue;
      }

      if (line.startsWith('#EXTGRP:')) {
        pendingGroup = _nonEmpty(line.substring('#EXTGRP:'.length));
        continue;
      }

      if (line.toLowerCase().startsWith('#extvlcopt:http-user-agent=')) {
        pendingUserAgent = _nonEmpty(line.substring(line.indexOf('=') + 1));
        continue;
      }

      if (line.startsWith('#')) continue;
      final lowerLine = line.toLowerCase();
      if (!(lowerLine.startsWith('https://') || lowerLine.startsWith('http://'))) continue;
      if (pendingName == null || pendingName!.isEmpty) continue;

      final uri = Uri.tryParse(line);
      if (uri == null || !(uri.isScheme('https') || uri.isScheme('http'))) {
        clearPending();
        continue;
      }
      final normalizedUrl = uri.toString();
      if (!sportsOnly && !_looksLikeSports(pendingName!, pendingGroup ?? '')) {
        clearPending();
        continue;
      }
      if (seenUrls.add(normalizedUrl)) {
        entries.add(IptvChannelEntry(
          name: pendingName!.trim(),
          streamUrl: normalizedUrl,
          logoUrl: pendingLogo,
          tvgId: pendingTvgId,
          groupTitle: pendingGroup,
          userAgent: pendingUserAgent,
        ));
      }
      clearPending();
    }

    return entries;
  }

  static Map<String, String> _parseAttributes(String line) {
    final values = <String, String>{};
    final expression = RegExp(r'([A-Za-z0-9_-]+)="([^"]*)"');
    for (final match in expression.allMatches(line)) {
      final key = match.group(1);
      final value = match.group(2);
      if (key != null && value != null) values[key.toLowerCase()] = value;
    }
    return values;
  }

  static String? _normaliseOptionalUrl(String? value) {
    final cleaned = _nonEmpty(value);
    if (cleaned == null) return null;
    final uri = Uri.tryParse(cleaned);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      return null;
    }
    return uri.toString();
  }

  static String? _nonEmpty(String? value) {
    final cleaned = value?.trim();
    return cleaned == null || cleaned.isEmpty ? null : cleaned;
  }

  static bool _looksLikeSports(String name, String group) {
    const sportsTerms = <String>[
      'sport', 'sports', 'football', 'soccer', 'tennis', 'basketball',
      'motorsport', 'motor sport', 'formula 1', 'f1 tv', 'racing', 'cricket',
      'rugby', 'golf', 'boxing', 'wrestling', 'ufc', 'mma', 'nfl', 'nba',
      'nhl', 'mlb', 'fifa', 'olympic', 'beinsports', 'bein sports', 'espn',
      'eurosport', 'sky sports', 'fox sports', 'dazn', 'setanta', 'arena sport',
      'sportitalia', 'sport tv', 'sport1', 'sport 1', 'super sport', 'supersport',
      's sport', 'tnt sports', 'tnt sport', 'ad sports', 'abu dhabi sports',
      'al kass', 'alkass', 'ssc sport', 'iraqia sport', 'nrt sport', 'match tv',
      'wrc', 'nascar', 'indycar', 'fight network', 'extreme sports',
    ];
    final haystack = '$group $name'.toLowerCase();
    return sportsTerms.any((term) => haystack.contains(term));
  }

  /// Stable ID so importing the same stream after a refresh won't add copies.
  static String stableChannelId(String url) {
    var hash = 0x811c9dc5;
    for (final unit in url.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return 'iptv_${hash.toRadixString(16).padLeft(8, '0')}';
  }
}
