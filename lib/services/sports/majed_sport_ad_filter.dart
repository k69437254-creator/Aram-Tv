import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class MajedSportAdDomainRule {
  const MajedSportAdDomainRule(this.domain, {this.exception = false});
  final String domain;
  final bool exception;
}

/// Updated domain-level protection for third-party advertising and trackers.
/// The actual video document and media resources are protected separately.
class MajedSportAdFilter {
  MajedSportAdFilter._() {
    _blockedDomains.addAll(_builtInBlockedDomains);
  }

  MajedSportAdFilter.forTesting({String filterText = ''}) {
    _blockedDomains.addAll(_builtInBlockedDomains);
    _addFilterText(filterText);
  }

  static final MajedSportAdFilter instance = MajedSportAdFilter._();

  static const List<String> _filterListUrls = [
    'https://easylist.to/easylist/easylist.txt',
    'https://easylist.to/easylist/easyprivacy.txt',
    'https://adguardteam.github.io/HostlistsRegistry/assets/filter_1.txt',
  ];

  static const Set<String> _protectedDomains = {
    'livehd.media',
    'www.livehd.media',
    'majedsport.lol',
    'www.majedsport.lol',
    'yallashot.cyou',
    'www.yallashot.cyou',
    'yallashot.surf',
    'www.yallashot.surf',
  };

  static const Set<String> _builtInBlockedDomains = {
    'doubleclick.net', 'googlesyndication.com', 'googleadservices.com',
    'adservice.google.com', 'popads.net', 'popcash.net', 'propellerads.com',
    'exoclick.com', 'onclickalgo.com', 'juicyads.com', 'trafficjunky.net',
    'adsterra.com', 'ad-maven.com', 'hilltopads.net', 'adcash.com',
    'bidvertiser.com', 'taboola.com', 'outbrain.com', 'mgid.com',
    'revcontent.com', 'zemanta.com', 'criteo.com', 'scorecardresearch.com',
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
  final Set<String> _discoveredPlayerDomains = <String>{};
  Future<void>? _initialization;
  int loadedFilterLists = 0;

  Future<void> initialize() => _initialization ??= _loadRemoteLists();

  Future<void> _loadRemoteLists() async {
    final results = await Future.wait(_filterListUrls.map(_downloadFilterList));
    for (final text in results) {
      if (text == null || text.isEmpty) continue;
      _addFilterText(text);
      loadedFilterLists++;
    }
  }

  Future<String?> _downloadFilterList(String url) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5)
      ..maxConnectionsPerHost = 2;
    try {
      final request = await client.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 6));
      request.headers
        ..set(HttpHeaders.userAgentHeader, 'AramTV-Majed-AdGuard/2.0')
        ..set(HttpHeaders.acceptHeader, 'text/plain,*/*;q=0.8');
      final response = await request.close().timeout(const Duration(seconds: 6));
      if (response.statusCode != HttpStatus.ok) return null;
      final bytes = BytesBuilder(copy: false);
      var total = 0;
      await for (final chunk in response.timeout(const Duration(seconds: 6))) {
        total += chunk.length;
        if (total > 8 * 1024 * 1024) return null;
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
      final hostDomains = _parseHostsLine(rawLine);
      if (hostDomains != null) {
        _blockedDomains.addAll(hostDomains);
        continue;
      }
      final rule = parseDomainRule(rawLine);
      if (rule == null) continue;
      if (rule.exception) {
        _allowedDomains.add(rule.domain);
      } else {
        _blockedDomains.add(rule.domain);
      }
    }
  }

  static Set<String>? _parseHostsLine(String rawLine) {
    final line = rawLine.split('#').first.trim();
    if (line.isEmpty) return null;
    final parts = line.split(RegExp(r'\s+'));
    if (parts.length < 2) return null;
    final ip = parts.first;
    if (ip != '0.0.0.0' && ip != '127.0.0.1' && ip != '::' && ip != '::1') return null;
    final domains = parts.skip(1).where((value) => _validDomain.hasMatch(value.toLowerCase())).map((value) => value.toLowerCase()).toSet();
    return domains.isEmpty ? null : domains;
  }

  static MajedSportAdDomainRule? parseDomainRule(String rawLine) {
    var line = rawLine.trim();
    if (line.isEmpty || line.startsWith('!') || line.startsWith('[')) return null;
    final exception = line.startsWith('@@||');
    if (exception) {
      line = line.substring(4);
    } else if (line.startsWith('||')) {
      line = line.substring(2);
    } else {
      return null;
    }
    final boundary = line.indexOf(RegExp(r'[\^\$/\*\|\?]'));
    final domain = (boundary < 0 ? line : line.substring(0, boundary)).toLowerCase().replaceAll(RegExp(r'\.$'), '');
    if (!_validDomain.hasMatch(domain)) return null;
    if (boundary >= 0) {
      final marker = line[boundary];
      if (marker == '/' || marker == '*' || marker == '|' || marker == '?') return null;
    }
    return MajedSportAdDomainRule(domain, exception: exception);
  }

  /// Register the player host selected from the current match page. This
  /// prevents a freshly changed provider hostname from being blocked merely
  /// because a downloaded ad list contains a broad or outdated rule.
  void registerPlayerDomain(Uri uri) {
    if (uri.scheme.toLowerCase() != 'https' || uri.userInfo.isNotEmpty) {
      return;
    }
    final host = uri.host.toLowerCase();
    if (!_validDomain.hasMatch(host) ||
        InternetAddress.tryParse(host) != null ||
        host == 'localhost' ||
        host.endsWith('.localhost') ||
        host.endsWith('.local') ||
        host.endsWith('.internal') ||
        (uri.hasPort && uri.port != 443)) {
      return;
    }
    _discoveredPlayerDomains.add(host);
  }

  bool shouldBlock(Uri uri) {
    if (uri.scheme != 'https' && uri.scheme != 'http') return false;
    final host = uri.host.toLowerCase();
    if (host.isEmpty || _isMediaRequest(uri)) return false;
    if (_matchesAny(host, _protectedDomains) ||
        _discoveredPlayerDomains.contains(host)) return false;
    if (_matchesAny(host, _allowedDomains)) return false;
    return _matchesAny(host, _blockedDomains);
  }

  /// Some Majed Sport player pages refuse to play when even an ad-host iframe
  /// is blocked. Since this method is used only by the dedicated player WebView,
  /// allow embedded documents and let the DOM cleanup remove visible promotions.
  bool shouldBlockEmbeddedDocument(Uri uri) {
    // Keep the URI argument for a consistent request-policy API.
    return false;
  }

  /// The provider's anti-adblock detector treats blocked child resources as a
  /// playback failure. Do not block scripts, styles, or child requests in this
  /// dedicated player WebView; popup windows remain disabled by the WebView.
  bool shouldBlockPlayerSubresource(Uri uri) {
    // Filtering of top-level navigations still uses shouldBlock().
    return false;
  }

  static bool _isMediaRequest(Uri uri) => _mediaPath.hasMatch(uri.path);

  static bool _matchesAny(String host, Set<String> domains) {
    for (final domain in domains) {
      if (host == domain || host.endsWith('.$domain')) return true;
    }
    return false;
  }
}
