import 'dart:io';

import 'package:hive/hive.dart';
import 'package:path_provider/path_provider.dart';

class CinemaLibraryService {
  CinemaLibraryService._();

  static Future<void>? _opening;
  static const String _bookmarksBoxName = 'cinema_bookmarks_v1';
  static const String _historyBoxName = 'cinema_history_v1';
  static const String _downloadsBoxName = 'cinema_downloads_v1';
  static const String _settingsBoxName = 'app_settings';

  static Future<void> initialize() {
    return _opening ??= _openBoxes();
  }

  static Future<void> _openBoxes() async {
    if (!Hive.isBoxOpen(_bookmarksBoxName)) {
      await Hive.openBox<dynamic>(_bookmarksBoxName);
    }
    if (!Hive.isBoxOpen(_historyBoxName)) {
      await Hive.openBox<dynamic>(_historyBoxName);
    }
    if (!Hive.isBoxOpen(_downloadsBoxName)) {
      await Hive.openBox<dynamic>(_downloadsBoxName);
    }
    // app_settings is opened during AppDatabase.initialize().
    if (!Hive.isBoxOpen(_settingsBoxName)) {
      await Hive.openBox<dynamic>(_settingsBoxName);
    }
  }

  static Box<dynamic> get _bookmarks => Hive.box<dynamic>(_bookmarksBoxName);
  static Box<dynamic> get _history => Hive.box<dynamic>(_historyBoxName);
  static Box<dynamic> get _downloads => Hive.box<dynamic>(_downloadsBoxName);
  static Box<dynamic> get _settings => Hive.box<dynamic>(_settingsBoxName);

  static Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    return <String, dynamic>{};
  }

  static List<Map<String, dynamic>> getBookmarks() {
    final items = _bookmarks.values.map(_asMap).toList();
    items.sort(
      (a, b) => _dateMillis(b['savedAt']).compareTo(_dateMillis(a['savedAt'])),
    );
    return items;
  }

  static bool isBookmarked(String url) => _bookmarks.containsKey(url);

  static Future<void> saveBookmark(Map<String, dynamic> metadata) async {
    await initialize();
    final url = (metadata['url'] ?? '').toString().trim();
    if (url.isEmpty) throw const FormatException('رابط العمل غير صالح');
    await _bookmarks.put(url, <String, dynamic>{
      ...metadata,
      'url': url,
      'savedAt': DateTime.now().millisecondsSinceEpoch,
    });
  }

  static Future<void> removeBookmark(String url) async {
    await initialize();
    await _bookmarks.delete(url);
  }

  static Future<void> addHistory(Map<String, dynamic> metadata) async {
    await initialize();
    if (_settings.get('cinema.rememberHistory', defaultValue: true) != true)
      return;
    final url = (metadata['url'] ?? '').toString().trim();
    if (url.isEmpty) return;
    await _history.put(url, <String, dynamic>{
      ...metadata,
      'url': url,
      'visitedAt': DateTime.now().millisecondsSinceEpoch,
    });
    final all = _history.toMap().entries.toList()
      ..sort(
        (a, b) =>
            _dateMillis(
              b.value is Map ? (b.value as Map)['visitedAt'] : 0,
            ).compareTo(
              _dateMillis(a.value is Map ? (a.value as Map)['visitedAt'] : 0),
            ),
      );
    for (final old in all.skip(60)) {
      await _history.delete(old.key);
    }
  }

  static List<Map<String, dynamic>> getHistory({int limit = 12}) {
    final items = _history.values.map(_asMap).toList();
    items.sort(
      (a, b) =>
          _dateMillis(b['visitedAt']).compareTo(_dateMillis(a['visitedAt'])),
    );
    return items.take(limit).toList();
  }

  static Future<void> clearHistory() async {
    await initialize();
    await _history.clear();
  }

  static List<Map<String, dynamic>> getDownloads() {
    final items = _downloads.values.map(_asMap).toList();
    items.sort(
      (a, b) =>
          _dateMillis(b['downloadedAt'])
              .compareTo(_dateMillis(a['downloadedAt'])),
    );
    return items;
  }

  static Future<Map<String, dynamic>> downloadDirectMedia({
    required String url,
    required String title,
    required String referer,
    Map<String, String> headers = const <String, String>{},
    String? filenameHint,
    void Function(int received, int? total)? onProgress,
  }) async {
    await initialize();
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw const FormatException('رابط التنزيل غير صالح');
    }
    final candidateName = (filenameHint?.trim().isNotEmpty ?? false)
        ? filenameHint!.trim()
        : (uri.pathSegments.isNotEmpty ? uri.pathSegments.last : 'video.mp4');
    final extension = _fileExtension(
      candidateName.isNotEmpty ? candidateName : uri.path,
    );
    const directExtensions = <String>{'.mp4', '.m4v', '.webm', '.mov'};
    if (!directExtensions.contains(extension)) {
      throw const FormatException(
        'التنزيل دون اتصال متاح حاليًا للملفات المباشرة التي يتيحها المصدر (MP4/M4V/WebM/MOV). لا يتم تنزيل قوائم HLS/DASH تلقائيًا.',
      );
    }

    final appDir = await getApplicationDocumentsDirectory();
    final downloadDir = Directory('${appDir.path}/cinema_downloads');
    if (!await downloadDir.exists()) await downloadDir.create(recursive: true);
    final safeBase = _safeFileName(
      candidateName.replaceAll(RegExp(r'\.[^.]+$'), ''),
    );
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final filename =
        '${safeBase.isEmpty ? 'cinema_video' : safeBase}$extension';
    final file = File('${downloadDir.path}/${id}_$filename');

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 25);
    try {
      final request = await client.getUrl(uri);
      request.headers.set(
        HttpHeaders.userAgentHeader,
        headers['User-Agent'] ?? _defaultUserAgent,
      );
      if (referer.isNotEmpty)
        request.headers.set(HttpHeaders.refererHeader, referer);
      final cookie = headers['Cookie'];
      if (cookie != null && cookie.isNotEmpty)
        request.headers.set(HttpHeaders.cookieHeader, cookie);
      final origin = headers['Origin'];
      if (origin != null && origin.isNotEmpty)
        request.headers.set('Origin', origin);
      final response = await request.close();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'استجابة التنزيل HTTP ${response.statusCode}',
          uri: uri,
        );
      }
      final total = response.contentLength >= 0 ? response.contentLength : null;
      var received = 0;
      final sink = file.openWrite();
      try {
        await for (final chunk in response) {
          sink.add(chunk);
          received += chunk.length;
          onProgress?.call(received, total);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      final record = <String, dynamic>{
        'id': id,
        'title': title.isEmpty ? safeBase : title,
        'url': url,
        'path': file.path,
        'filename': filename,
        'extension': extension,
        'sizeBytes': await file.length(),
        'downloadedAt': DateTime.now().millisecondsSinceEpoch,
      };
      await _downloads.put(id, record);
      return record;
    } catch (_) {
      if (await file.exists()) await file.delete();
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  static Future<void> removeDownload(String id) async {
    await initialize();
    final record = _asMap(_downloads.get(id));
    final path = (record['path'] ?? '').toString();
    if (path.isNotEmpty) {
      final file = File(path);
      if (await file.exists()) await file.delete();
    }
    await _downloads.delete(id);
  }

  static dynamic setting(String key, {dynamic defaultValue}) =>
      _settings.get('cinema.$key', defaultValue: defaultValue);

  static Future<void> setSetting(String key, dynamic value) async {
    await initialize();
    await _settings.put('cinema.$key', value);
  }

  /// Stored per media page URL so refreshed stream URLs can resume safely.
  static int watchPositionMilliseconds(String mediaPageUrl) {
    final value = _settings.get(
      'cinema.watchPosition.' + mediaPageUrl,
      defaultValue: 0,
    );
    return value is num ? value.toInt().clamp(0, 1 << 62).toInt() : 0;
  }

  static Future<void> saveWatchPosition(
    String mediaPageUrl,
    Duration position,
  ) async {
    await initialize();
    final key = 'cinema.watchPosition.' + mediaPageUrl;
    final milliseconds = position.inMilliseconds;
    if (milliseconds < 1500) {
      await _settings.delete(key);
    } else {
      await _settings.put(key, milliseconds);
    }
  }

  static int _dateMillis(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return 0;
  }

  static String _fileExtension(String filename) {
    final path = filename.toLowerCase().split('?').first;
    final dot = path.lastIndexOf('.');
    return dot < 0 ? '' : path.substring(dot);
  }

  static String _safeFileName(String value) {
    final cleaned = value
        .replaceAll(RegExp(r'[\\/:*?"<>|\u0000-\u001f]'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return cleaned.length <= 80 ? cleaned : cleaned.substring(0, 80);
  }

  static const String _defaultUserAgent =
      'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';
}
