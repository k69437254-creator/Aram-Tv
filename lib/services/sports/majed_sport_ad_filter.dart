import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class MajedSportAdDomainRule {
  const MajedSportAdDomainRule(this.domain, {this.exception = false});

  final String domain;
  final bool exception;
}

/// Network-level protection for intrusive ad hosts used by the Majed player.
///
/// The actual player page and media files are deliberately allow-listed. This
/// filter targets external ad/trackers and pop-up destinations; it does not
/// rewrite HLS manifests or remove advertisements embedded inside the video.
class MajedSportAdFilter {
  MajedSportAdFilter._() {
    _blockedDomains.addAll(_builtInBlockedDomains);
  }

  /// Creates an isolated filter instance for unit tests.
  MajedSportAdFilter.forTesting({String filterText = ''}) {
    _blockedDomains.addAll(_builtInBlockedDomains);
    _addFilterText(filterText);
  }

  static final MajedSportAdFilter instance = MajedSportAdFilter._();

  static const List<String> _filterListUrls = [
    'https://easylist.to/easylist/easylist.txt',
    'https://easylist.to/easylist/easyprivacy.txt',
  ];

  static const Set<String> _protectedDomains = {
    'majedsport.lat',
    'www.majedsport.lat',
    'yallashot.cyou',
    'www.yallashot.cyou',
  };

  static const Set<String> _builtInBlockedDomains = {
    'doubleclick.net',
    'googlesyndication.com',
    'googleadservices.com',
    'adservice.google.com',
    'popads.net',
    'popcash.net',
    'propellerads.com',
    'exoclick.com',
    'onclickalgo.com',
    'juicyads.com',
    'trafficjunky.net',
    'adsterra.com',
    'ad-maven.com',
    'hilltopads.net',
    'adcash.com',
    'bidvertiser.com',
    'taboola.com',
    'outbrain.com',
    'mgid.com',
    'revcontent.com',
  };

  static final RegExp _validDomain = RegExp(
    r'^(?=.{1,253}$)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$',
  );

  static final RegExp _mediaPath = RegExp(
    r'\.(?:m3u8?|mpd|mp4|m4v|m4s|ts|aac|mp3|webm|flv|key|vtt|mpg|mpeg)$',
    caseSensitive: false,
  );

  final Set<String> _blockedDomains = <String>{};
  final Set<String> _allowedDomains = <String>{};
  Future<void>? _initialization;
  int loadedFilterLists = 0;

  /// Initializes EasyList and EasyPrivacy once per app process.
  ///
  /// Built-in rules are available immediately. Remote list failures are
  /// intentionally fail-open so a filter outage does not prevent playback.
  Future<void> initialize() => _initialization ??= _loadRemoteLists();

  Future<void> _loadRemoteLists() async {
    final results = await Future.wait(
      _filterListUrls.map(_downloadFilterList),
    );
    for (final text in results) {
      if (text == null || text.isEmpty) continue;
      _addFilterText(text);
      loadedFilterLists++;
    }
  }

  Future<String?> _downloadFilterList(String url) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 4)
      ..maxConnectionsPerHost = 2;
    try {
      final request = await client
          .getUrl(Uri.parse(url))
          .timeout(const Duration(seconds: 5));
      request.headers
        ..set(HttpHeaders.userAgentHeader, 'AramTV-Majed-AdGuard/1.0')
        ..set(HttpHeaders.acceptHeader, 'text/plain,*/*;q=0.8');
      final response =
          await request.close().timeout(const Duration(seconds: 5));
      if (response.statusCode != HttpStatus.ok) return null;

      final bytes = BytesBuilder(copy: false);
      var total = 0;
      await for (final chunk
          in response.timeout(const Duration(seconds: 5))) {
        total += chunk.length;
        if (total > 5 * 1024 * 1024) return null;
        bytes.add(chunk);
      }
      return utf8.decode(bytes.takeBytes(), allowMalformed: true);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  void _addFilterText(String text) {
    for (final rawLine in const LineSplitter().convert(text)) {
      final rule = parseDomainRule(rawLine);
      if (rule == null) continue;
      if (rule.exception) {
        _allowedDomains.add(rule.domain);
      } else {
        _blockedDomains.add(rule.domain);
      }
    }
  }

  /// Parses the safe domain-only subset of Adblock Plus rules.
  ///
  /// Path, wildcard, regular-expression, cosmetic, and scriptlet rules are
  /// skipped rather than guessed at. This avoids overblocking video hosts.
  static MajedSportAdDomainRule? parseDomainRule(String rawLine) {
    var line = rawLine.trim();
    if (line.isEmpty || line.startsWith('!') || line.startsWith('[')) {
      return null;
    }

    final exception = line.startsWith('@@||');
    if (exception) {
      line = line.substring(4);
    } else if (line.startsWith('||')) {
      line = line.substring(2);
    } else {
      return null;
    }

    final boundary = line.indexOf(RegExp(r'[\^\$/\*\|\?]'));
    final domain = (boundary < 0 ? line : line.substring(0, boundary))
        .toLowerCase()
        .replaceAll(RegExp(r'\.$'), '');
    if (!_validDomain.hasMatch(domain)) return null;

    // A slash or wildcard indicates a path/pattern rule. Do not convert it
    // into a whole-host block because that could suppress a video server.
    if (boundary >= 0) {
      final marker = line[boundary];
      if (marker == '/' || marker == '*' || marker == '|' || marker == '?') {
        return null;
      }
    }

    return MajedSportAdDomainRule(domain, exception: exception);
  }

  bool shouldBlock(Uri uri) {
    if (uri.scheme != 'https' && uri.scheme != 'http') return false;

    final host = uri.host.toLowerCase();
    if (host.isEmpty || _isMediaRequest(uri)) return false;

    if (_matchesAny(host, _allowedDomains)) return false;
    if (_matchesAny(host, _protectedDomains)) return false;

    return _matchesAny(host, _blockedDomains);
  }

  static bool _isMediaRequest(Uri uri) => _mediaPath.hasMatch(uri.path);

  static bool _matchesAny(String host, Set<String> domains) {
    for (final domain in domains) {
      if (host == domain || host.endsWith('.$domain')) return true;
    }
    return false;
  }
}
