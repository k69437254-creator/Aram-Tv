import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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

  /// True only for direct, single-file video URLs accepted by the offline library.
  static bool supportsDirectMediaUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || uri.host.isEmpty || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return false;
    }
    const directExtensions = <String>{'.mp4', '.m4v', '.webm', '.mov'};
    return directExtensions.contains(_fileExtension(uri.path));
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
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !supportsDirectMediaUrl(url)) {
      throw const FormatException(
        'رابط التنزيل ليس ملف فيديو مباشرًا مدعومًا (MP4/M4V/WebM/MOV).',
      );
    }

    final pathName = uri.pathSegments.isNotEmpty
        ? uri.pathSegments.last
        : 'video${_fileExtension(uri.path)}';
    final candidateName = (filenameHint?.trim().isNotEmpty ?? false)
        ? filenameHint!.trim()
        : pathName;
    final extension = _fileExtension(uri.path);
    final safeBase = _safeFileName(
      candidateName.replaceAll(RegExp(r'\.[^.]+$'), ''),
    );
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final filename = '${safeBase.isEmpty ? 'cinema_video' : safeBase}$extension';

    final appDir = await getApplicationDocumentsDirectory();
    final downloadDir = Directory('${appDir.path}/cinema_downloads');
    if (!await downloadDir.exists()) await downloadDir.create(recursive: true);
    final file = File('${downloadDir.path}/${id}_$filename');

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 25)
      ..idleTimeout = const Duration(seconds: 60);
    try {
      final request = await client.getUrl(uri);
      request.followRedirects = true;
      request.maxRedirects = 8;
      var hasUserAgent = false;
      var hasReferer = false;
      const managedHeaders = <String>{
        'host',
        'content-length',
        'connection',
        'transfer-encoding',
        'range',
      };
      headers.forEach((name, value) {
        final lowerName = name.toLowerCase();
        if (managedHeaders.contains(lowerName)) return;
        request.headers.set(name, value);
        if (lowerName == 'user-agent') hasUserAgent = true;
        if (lowerName == 'referer') hasReferer = true;
      });
      if (!hasUserAgent) {
        request.headers.set(HttpHeaders.userAgentHeader, _defaultUserAgent);
      }
      if (!hasReferer && referer.isNotEmpty) {
        request.headers.set(HttpHeaders.refererHeader, referer);
      }

      final response = await request.close();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'استجابة التنزيل HTTP ${response.statusCode}',
          uri: uri,
        );
      }
      final contentType = response.headers.contentType?.mimeType.toLowerCase() ?? '';
      if (contentType == 'text/html' || contentType == 'application/xhtml+xml') {
        throw const FormatException(
          'أعاد الخادم صفحة HTML بدل ملف الفيديو؛ لم تُحفظ الصفحة في المكتبة.',
        );
      }
      final total = response.contentLength >= 0 ? response.contentLength : null;
      var received = 0;
      bool looksLikeHtml(List<int> bytes) {
        final prefix = utf8.decode(bytes, allowMalformed: true).trimLeft().toLowerCase();
        return prefix.startsWith('<!doctype html') ||
            prefix.startsWith('<html') ||
            prefix.startsWith('<head') ||
            prefix.startsWith('<body') ||
            prefix.startsWith('<script') ||
            prefix.contains('cloudflare ray id') ||
            prefix.contains('just a moment');
      }

      final sink = file.openWrite();
      final prefixBuffer = BytesBuilder(copy: false);
      var prefixWritten = false;
      try {
        await for (final chunk in response) {
          if (!prefixWritten) {
            final remaining = 512 - prefixBuffer.length;
            final prefixLength = chunk.length < remaining ? chunk.length : remaining;
            prefixBuffer.add(chunk.sublist(0, prefixLength));
            if (prefixBuffer.length >= 512) {
              final prefixBytes = prefixBuffer.takeBytes();
              if (looksLikeHtml(prefixBytes)) {
                throw const FormatException(
                  'أعاد الخادم صفحة HTML بدل ملف الفيديو؛ لم تُحفظ الصفحة في المكتبة.',
                );
              }
              sink.add(prefixBytes);
              if (chunk.length > prefixLength) sink.add(chunk.sublist(prefixLength));
              prefixWritten = true;
            }
          } else {
            sink.add(chunk);
          }
          received += chunk.length;
          onProgress?.call(received, total);
        }
        if (!prefixWritten) {
          final prefixBytes = prefixBuffer.takeBytes();
          if (looksLikeHtml(prefixBytes)) {
            throw const FormatException(
              'أعاد الخادم صفحة HTML بدل ملف الفيديو؛ لم تُحفظ الصفحة في المكتبة.',
            );
          }
          sink.add(prefixBytes);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (received == 0 || !await file.exists() || await file.length() == 0) {
        throw const FormatException('استجابة التنزيل فارغة؛ لم يُحفظ ملف في المكتبة.');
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

  static int watchDurationMilliseconds(String mediaPageUrl) {
    final value = _settings.get(
      'cinema.watchDuration.' + mediaPageUrl,
      defaultValue: 0,
    );
    return value is num ? value.toInt().clamp(0, 1 << 62).toInt() : 0;
  }

  static Future<void> saveWatchPosition(
    String mediaPageUrl,
    Duration position, {
    Duration? duration,
  }) async {
    await initialize();
    final key = 'cinema.watchPosition.' + mediaPageUrl;
    final milliseconds = position.inMilliseconds;
    if (milliseconds < 1500) {
      await _settings.delete(key);
    } else {
      await _settings.put(key, milliseconds);
    }
    if (duration != null && duration.inMilliseconds > 0) {
      await _settings.put(
        'cinema.watchDuration.' + mediaPageUrl,
        duration.inMilliseconds,
      );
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
