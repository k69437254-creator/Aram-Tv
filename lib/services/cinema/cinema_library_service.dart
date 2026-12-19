import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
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
    if (_settings.get('cinema.rememberHistory', defaultValue: true) != true) {
      return;
    }
    final url = (metadata['url'] ?? '').toString().trim();
    if (url.isEmpty) return;
    await _history.put(url, <String, dynamic>{
      ...metadata,
      'url': url,
      'visitedAt': DateTime.now().millisecondsSinceEpoch,
    });
    final all = _history.toMap().entries.toList()
      ..sort(
        (a, b) => _dateMillis(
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
      (a, b) => _dateMillis(
        b['downloadedAt'] ?? b['createdAt'],
      ).compareTo(_dateMillis(a['downloadedAt'] ?? a['createdAt'])),
    );
    return items;
  }

  static Map<String, dynamic>? getDownload(String id) {
    final record = _asMap(_downloads.get(id));
    return record.isEmpty ? null : record;
  }

  /// أحدث تنزيل نشط لهذا العمل، لاستعادة حالته عند إعادة فتح التفاصيل.
  static Map<String, dynamic>? activeDownloadForWork(String workUrl) {
    for (final item in getDownloads()) {
      if ((item['workUrl'] ?? '').toString() == workUrl &&
          parseCinemaDownloadStatus(item['status']).isActive) {
        return item;
      }
    }
    return null;
  }

  /// True only for direct, single-file video URLs accepted by the offline library.
  static bool supportsDirectMediaUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null ||
        uri.host.isEmpty ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      return false;
    }
    const directExtensions = <String>{'.mp4', '.m4v', '.webm', '.mov'};
    return directExtensions.contains(_fileExtension(uri.path));
  }

  static bool supportsHlsUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null ||
        uri.host.isEmpty ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      return false;
    }
    final ext = _fileExtension(uri.path);
    return ext == '.m3u8' || ext == '.m3u';
  }

  static bool isDownloadableMediaUrl(String rawUrl) =>
      supportsDirectMediaUrl(rawUrl) || supportsHlsUrl(rawUrl);

  static const MethodChannel _downloadChannel = MethodChannel(
    'aramtv/downloads',
  );
  static final Map<String, _CinemaDownloadTask> _activeTasks =
      <String, _CinemaDownloadTask>{};

  /// يبدأ تنزيلاً في الخلفية ويعيد سجله فوراً دون انتظار الاكتمال.
  ///
  /// الملفات المباشرة تذهب إلى Android DownloadManager (إشعار نظام،
  /// استمرار عند مغادرة التطبيق، استئناف عند عودة الشبكة). قوائم HLS
  /// تُجمّع مقاطعها داخل التطبيق إلى ملف واحد قابل للتشغيل المحلي.
  static Future<Map<String, dynamic>> downloadDirectMediaInBackground({
    required String url,
    required String title,
    required String referer,
    Map<String, String> headers = const <String, String>{},
    String? filenameHint,
    String? workUrl,
    String? posterUrl,
  }) async {
    await initialize();
    final trimmed = url.trim();
    final isHls = supportsHlsUrl(trimmed);
    if (!isHls && !supportsDirectMediaUrl(url)) {
      throw const FormatException(
        'لم يوفّر المصدر ملف فيديو مباشراً أو قائمة HLS قابلة للتنزيل.',
      );
    }
    final uri = Uri.parse(trimmed);
    final extension = isHls
        ? '.ts'
        : (_fileExtension(uri.path).isEmpty
            ? '.mp4'
            : _fileExtension(uri.path));
    final hintBase = (filenameHint?.trim().isNotEmpty ?? false)
        ? filenameHint!.trim().replaceAll(RegExp(r'\.[^.]+$'), '')
        : title;
    final safeBase = _safeFileName(hintBase);
    final filename =
        '${safeBase.isEmpty ? 'cinema_video' : safeBase}$extension';
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final mergedHeaders = <String, String>{
      ...headers,
      if (!_hasHeader(headers, 'referer') && referer.isNotEmpty)
        'Referer': referer,
      if (!_hasHeader(headers, 'user-agent')) 'User-Agent': _defaultUserAgent,
    };
    final record = <String, dynamic>{
      'id': id,
      'title': title.isEmpty ? safeBase : title,
      'url': trimmed,
      'workUrl': workUrl ?? '',
      'posterUrl': posterUrl ?? '',
      'path': '',
      'filename': filename,
      'extension': extension,
      'sizeBytes': 0,
      'totalBytes': 0,
      'progressFraction': 0.0,
      'status': CinemaDownloadStatus.pending.name,
      'kind': isHls ? 'hls' : 'direct',
      'downloadManagerId': 0,
      'createdAt': DateTime.now().millisecondsSinceEpoch,
      'downloadedAt': 0,
      'error': '',
    };
    await _downloads.put(id, record);

    try {
      if (isHls) {
        final task = _CinemaDownloadTask();
        _activeTasks[id] = task;
        unawaited(
          _downloadHls(
            id: id,
            playlistUrl: trimmed,
            headers: mergedHeaders,
            filename: filename,
            task: task,
          ),
        );
        return getDownload(id) ?? record;
      }
      // فحص سريع يرفض صفحات HTML وأخطاء HTTP الواضحة قبل الإدراج،
      // حتى يجرّب المستدعي الرابط المرشح التالي بدل حفظ صفحة خطأ.
      final finalUrl = await _probeDirectMedia(trimmed, mergedHeaders);
      if (Platform.isAndroid) {
        final result = await _downloadChannel
            .invokeMapMethod<String, dynamic>('enqueue', <String, dynamic>{
          'url': finalUrl,
          'title': record['title'],
          'filename': filename,
          'headers': mergedHeaders,
        });
        if (result == null) {
          throw StateError('تعذّر إدراج التنزيل في مدير تنزيلات النظام.');
        }
        record['downloadManagerId'] = (result['id'] as num?)?.toInt() ?? 0;
        record['path'] = (result['path'] ?? '').toString();
        record['status'] = CinemaDownloadStatus.running.name;
        await _downloads.put(id, record);
        return Map<String, dynamic>.from(record);
      }
      final task = _CinemaDownloadTask();
      _activeTasks[id] = task;
      unawaited(
        _downloadViaHttp(
          id: id,
          url: finalUrl,
          headers: mergedHeaders,
          filename: filename,
          task: task,
        ),
      );
      return getDownload(id) ?? record;
    } catch (_) {
      await _downloads.delete(id);
      rethrow;
    }
  }

  /// توافق مع المستدعين القدامى: يبدأ التنزيل الخلفي وينتظر اكتماله.
  /// مغادرة الشاشة لا تلغي التنزيل؛ DownloadManager يكمله في الخلفية.
  static Future<Map<String, dynamic>> downloadDirectMedia({
    required String url,
    required String title,
    required String referer,
    Map<String, String> headers = const <String, String>{},
    String? filenameHint,
    void Function(int received, int? total)? onProgress,
  }) async {
    final started = await downloadDirectMediaInBackground(
      url: url,
      title: title,
      referer: referer,
      headers: headers,
      filenameHint: filenameHint,
    );
    return _waitForDownload(started['id'].toString(), onProgress: onProgress);
  }

  static Future<Map<String, dynamic>> _waitForDownload(
    String id, {
    void Function(int received, int? total)? onProgress,
  }) async {
    while (true) {
      await refreshDownloads();
      final record = getDownload(id);
      if (record == null) {
        throw StateError('أُلغي التنزيل أو حُذف من المكتبة.');
      }
      final received = (record['sizeBytes'] as num?)?.toInt() ?? 0;
      final total = (record['totalBytes'] as num?)?.toInt() ?? 0;
      onProgress?.call(received, total > 0 ? total : null);
      final status = parseCinemaDownloadStatus(record['status']);
      if (status == CinemaDownloadStatus.successful) return record;
      if (status == CinemaDownloadStatus.failed) {
        throw StateError(
          (record['error'] ?? 'فشل التنزيل.').toString().isEmpty
              ? 'فشل التنزيل.'
              : record['error'].toString(),
        );
      }
      if (status == CinemaDownloadStatus.cancelled) {
        throw StateError('أُلغي التنزيل.');
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  }

  /// يزامن سجلات المكتبة مع DownloadManager: تُستعاد الحالة بعد إعادة
  /// فتح التطبيق حتى لو اكتمل التنزيل أو فشل أثناء غيابه.
  static Future<void> refreshDownloads() async {
    await initialize();
    final records = getDownloads();
    final managerIds = <int>[];
    for (final record in records) {
      final status = parseCinemaDownloadStatus(record['status']);
      final managerId = (record['downloadManagerId'] as num?)?.toInt() ?? 0;
      if (status.isActive && managerId > 0) managerIds.add(managerId);
      // مهمة HLS/HTTP داخل العملية لا تنجو من إغلاق التطبيق؛ علّمها
      // فاشلة بوضوح بدل بقائها «جارية» إلى الأبد.
      if (status.isActive &&
          managerId == 0 &&
          !_activeTasks.containsKey(record['id'].toString())) {
        record['status'] = CinemaDownloadStatus.failed.name;
        record['error'] =
            'توقف التنزيل عند إغلاق التطبيق. أعد المحاولة لاستئنافه من جديد.';
        await _downloads.put(record['id'].toString(), record);
      }
    }
    if (managerIds.isEmpty || !Platform.isAndroid) return;
    List<dynamic>? rows;
    try {
      rows = await _downloadChannel.invokeListMethod<dynamic>(
        'query',
        <String, dynamic>{'ids': managerIds},
      );
    } catch (_) {
      return;
    }
    if (rows == null) return;
    final byId = <int, Map<String, dynamic>>{};
    for (final row in rows) {
      if (row is Map) {
        final map = Map<String, dynamic>.from(row);
        byId[(map['id'] as num?)?.toInt() ?? -1] = map;
      }
    }
    for (final record in records) {
      final managerId = (record['downloadManagerId'] as num?)?.toInt() ?? 0;
      if (managerId <= 0) continue;
      final row = byId[managerId];
      if (row == null) {
        if (parseCinemaDownloadStatus(record['status']).isActive) {
          record['status'] = CinemaDownloadStatus.failed.name;
          record['error'] = 'أزال النظام هذا التنزيل. أعد المحاولة.';
          await _downloads.put(record['id'].toString(), record);
        }
        continue;
      }
      final status = parseCinemaDownloadStatus(row['status']);
      record['status'] = status.name;
      record['sizeBytes'] = (row['bytesDownloaded'] as num?)?.toInt() ?? 0;
      final total = (row['totalBytes'] as num?)?.toInt() ?? -1;
      record['totalBytes'] = total > 0 ? total : 0;
      if (total > 0) {
        record['progressFraction'] =
            ((record['sizeBytes'] as int) / total).clamp(0.0, 1.0);
      }
      final localUri = (row['localUri'] ?? '').toString();
      if (localUri.startsWith('file://')) {
        record['path'] = Uri.parse(localUri).toFilePath();
      }
      if (status == CinemaDownloadStatus.successful) {
        final path = (record['path'] ?? '').toString();
        final file = File(path);
        if (path.isNotEmpty && await file.exists()) {
          record['sizeBytes'] = await file.length();
          record['totalBytes'] = record['sizeBytes'];
          record['progressFraction'] = 1.0;
        }
        if (((record['downloadedAt'] as num?)?.toInt() ?? 0) == 0) {
          record['downloadedAt'] = DateTime.now().millisecondsSinceEpoch;
        }
        record['error'] = '';
      } else if (status == CinemaDownloadStatus.failed) {
        record['error'] = _downloadManagerReasonAr(
          (row['reason'] as num?)?.toInt() ?? 0,
        );
      }
      await _downloads.put(record['id'].toString(), record);
    }
  }

  /// إلغاء فعلي: يُزال من DownloadManager ويُحذف الملف الجزئي والسجل.
  static Future<bool> cancelDownload(String id) async {
    await initialize();
    final record = getDownload(id);
    if (record == null) return false;
    _activeTasks[id]?.cancelled = true;
    final managerId = (record['downloadManagerId'] as num?)?.toInt() ?? 0;
    if (managerId > 0 && Platform.isAndroid) {
      try {
        await _downloadChannel.invokeMethod<bool>(
          'cancel',
          <String, dynamic>{'id': managerId},
        );
      } catch (_) {
        // الحذف المحلي أدناه يبقى مطلوباً حتى لو تعذر إشعار النظام.
      }
    }
    final path = (record['path'] ?? '').toString();
    if (path.isNotEmpty) {
      final file = File(path);
      if (await file.exists()) await file.delete();
    }
    await _downloads.delete(id);
    return true;
  }

  static Future<void> removeDownload(String id) async {
    await initialize();
    final record = getDownload(id);
    if (record == null) return;
    if (parseCinemaDownloadStatus(record['status']).isActive) {
      await cancelDownload(id);
      return;
    }
    final path = (record['path'] ?? '').toString();
    if (path.isNotEmpty) {
      final file = File(path);
      if (await file.exists()) await file.delete();
    }
    await _downloads.delete(id);
  }

  static bool _hasHeader(Map<String, String> headers, String name) =>
      headers.keys.any((key) => key.toLowerCase() == name);

  static void _applyHeaders(
    HttpClientRequest request,
    Map<String, String> headers,
  ) {
    const managed = <String>{
      'host',
      'content-length',
      'connection',
      'transfer-encoding',
      'range',
    };
    headers.forEach((name, value) {
      if (managed.contains(name.toLowerCase())) return;
      request.headers.set(name, value);
    });
  }

  static bool _looksLikeHtml(List<int> bytes) {
    final prefix =
        utf8.decode(bytes, allowMalformed: true).trimLeft().toLowerCase();
    return prefix.startsWith('<!doctype html') ||
        prefix.startsWith('<html') ||
        prefix.startsWith('<head') ||
        prefix.startsWith('<body') ||
        prefix.startsWith('<script') ||
        prefix.contains('cloudflare ray id') ||
        prefix.contains('just a moment');
  }

  /// يعيد الرابط النهائي بعد التحويلات، أو يرمي عند خطأ HTTP/HTML مؤكد.
  /// أعطال الشبكة العابرة لا تمنع الإدراج؛ DownloadManager يعيد المحاولة.
  static Future<String> _probeDirectMedia(
    String url,
    Map<String, String> headers,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..idleTimeout = const Duration(seconds: 12);
    try {
      final request = await client.getUrl(Uri.parse(url));
      request.followRedirects = true;
      request.maxRedirects = 8;
      _applyHeaders(request, headers);
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-1023');
      final response = await request.close().timeout(
            const Duration(seconds: 15),
          );
      if (response.statusCode == 416) {
        await response.drain<void>();
        return url;
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>();
        throw HttpException(
          'رفض خادم المصدر رابط التنزيل (HTTP ${response.statusCode}).',
        );
      }
      final contentType =
          response.headers.contentType?.mimeType.toLowerCase() ?? '';
      final prefix = BytesBuilder(copy: false);
      await for (final chunk in response) {
        prefix.add(chunk.take(512 - prefix.length).toList());
        if (prefix.length >= 512) break;
      }
      if (contentType == 'text/html' ||
          contentType == 'application/xhtml+xml' ||
          _looksLikeHtml(prefix.takeBytes())) {
        throw const FormatException(
          'أعاد المصدر صفحة ويب بدل ملف الفيديو لهذا الرابط.',
        );
      }
      if (response.redirects.isNotEmpty) {
        return response.redirects.last.location.toString();
      }
      return url;
    } on HttpException {
      rethrow;
    } on FormatException {
      rethrow;
    } catch (_) {
      return url;
    } finally {
      client.close(force: true);
    }
  }

  static Future<Directory> _downloadDirectory() async {
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${appDir.path}/cinema_downloads');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  static Future<void> _updateRecord(
    String id,
    void Function(Map<String, dynamic> record) mutate,
  ) async {
    final record = getDownload(id);
    if (record == null) return;
    mutate(record);
    await _downloads.put(id, record);
  }

  static Future<void> _downloadViaHttp({
    required String id,
    required String url,
    required Map<String, String> headers,
    required String filename,
    required _CinemaDownloadTask task,
  }) async {
    final dir = await _downloadDirectory();
    final file = File('${dir.path}/${id}_$filename');
    await _updateRecord(id, (record) {
      record['path'] = file.path;
      record['status'] = CinemaDownloadStatus.running.name;
    });
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 25)
      ..idleTimeout = const Duration(seconds: 60);
    try {
      final request = await client.getUrl(Uri.parse(url));
      request.followRedirects = true;
      request.maxRedirects = 8;
      _applyHeaders(request, headers);
      final response = await request.close();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'رفض خادم المصدر رابط التنزيل (HTTP ${response.statusCode}).',
        );
      }
      final total = response.contentLength >= 0 ? response.contentLength : 0;
      var received = 0;
      var lastBucket = -1;
      final sink = file.openWrite();
      try {
        await for (final chunk in response) {
          if (task.cancelled) throw const _DownloadCancelled();
          sink.add(chunk);
          received += chunk.length;
          final bucket = received ~/ (512 * 1024);
          if (bucket != lastBucket) {
            lastBucket = bucket;
            await _updateRecord(id, (record) {
              record['sizeBytes'] = received;
              record['totalBytes'] = total;
              if (total > 0) {
                record['progressFraction'] = (received / total).clamp(
                  0.0,
                  1.0,
                );
              }
            });
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (received == 0) {
        throw const FormatException('استجابة التنزيل فارغة.');
      }
      await _updateRecord(id, (record) {
        record['status'] = CinemaDownloadStatus.successful.name;
        record['sizeBytes'] = received;
        record['totalBytes'] = received;
        record['progressFraction'] = 1.0;
        record['downloadedAt'] = DateTime.now().millisecondsSinceEpoch;
      });
    } on _DownloadCancelled {
      if (await file.exists()) await file.delete();
    } catch (error) {
      if (await file.exists()) await file.delete();
      await _updateRecord(id, (record) {
        record['status'] = CinemaDownloadStatus.failed.name;
        record['error'] = error.toString();
      });
    } finally {
      client.close(force: true);
      _activeTasks.remove(id);
    }
  }

  static Future<String> _fetchText(
    String url,
    Map<String, String> headers,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..idleTimeout = const Duration(seconds: 30);
    try {
      final request = await client.getUrl(Uri.parse(url));
      request.followRedirects = true;
      request.maxRedirects = 8;
      _applyHeaders(request, headers);
      final response = await request.close();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'تعذّر جلب قائمة HLS (HTTP ${response.statusCode}).',
        );
      }
      return await response.transform(utf8.decoder).join();
    } finally {
      client.close(force: true);
    }
  }

  /// تجميع مقاطع HLS غير المشفرة في ملف TS/MP4 واحد للتشغيل المحلي.
  /// قيد معروف: يعمل ما دام التطبيق حياً (لا ينجو من إغلاقه القسري)،
  /// بخلاف الملفات المباشرة التي يديرها DownloadManager.
  static Future<void> _downloadHls({
    required String id,
    required String playlistUrl,
    required Map<String, String> headers,
    required String filename,
    required _CinemaDownloadTask task,
  }) async {
    File? file;
    try {
      var url = playlistUrl;
      var text = await _fetchText(url, headers);
      // قائمة رئيسية: اختر أعلى جودة معقولة ثم تابع لقائمة المقاطع.
      for (var depth = 0; depth < 3; depth++) {
        if (!text.contains('#EXT-X-STREAM-INF')) break;
        final lines = text.split(RegExp(r'\r?\n'));
        final variants = <(int, String)>[];
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i].trim();
          if (!line.startsWith('#EXT-X-STREAM-INF')) continue;
          final match = RegExp(r'BANDWIDTH=(\d+)').firstMatch(line);
          final bandwidth = int.tryParse(match?.group(1) ?? '') ?? 0;
          for (var j = i + 1; j < lines.length; j++) {
            final candidate = lines[j].trim();
            if (candidate.isEmpty || candidate.startsWith('#')) continue;
            variants.add((bandwidth, candidate));
            break;
          }
        }
        if (variants.isEmpty) break;
        variants.sort((a, b) => a.$1.compareTo(b.$1));
        final chosen = variants.lastWhere(
          (v) => v.$1 <= 6000000,
          orElse: () => variants.first,
        );
        url = Uri.parse(url).resolve(chosen.$2).toString();
        text = await _fetchText(url, headers);
      }
      if (RegExp(r'#EXT-X-KEY:[^\n]*METHOD=(?!NONE)').hasMatch(text)) {
        throw const FormatException(
          'هذا البث HLS مشفّر ولا يمكن حفظه كملف محلي؛ يمكنك مشاهدته عبر الإنترنت.',
        );
      }
      final segments = <String>[];
      for (final rawLine in text.split(RegExp(r'\r?\n'))) {
        final line = rawLine.trim();
        if (line.startsWith('#EXT-X-MAP:')) {
          final match = RegExp(r'URI="([^"]+)"').firstMatch(line);
          if (match != null) segments.add(match.group(1)!);
        } else if (line.isNotEmpty && !line.startsWith('#')) {
          segments.add(line);
        }
      }
      if (segments.isEmpty) {
        throw const FormatException('قائمة HLS لا تحتوي مقاطع قابلة للتنزيل.');
      }
      final dir = await _downloadDirectory();
      file = File('${dir.path}/${id}_$filename');
      await _updateRecord(id, (record) {
        record['path'] = file!.path;
        record['status'] = CinemaDownloadStatus.running.name;
      });
      final sink = file.openWrite();
      var received = 0;
      try {
        for (var i = 0; i < segments.length; i++) {
          if (task.cancelled) throw const _DownloadCancelled();
          final segmentUrl = Uri.parse(url).resolve(segments[i]).toString();
          received += await _downloadSegment(
            segmentUrl,
            headers,
            sink,
            task,
          );
          final done = i + 1;
          await _updateRecord(id, (record) {
            record['sizeBytes'] = received;
            record['progressFraction'] = done / segments.length;
          });
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (received == 0) {
        throw const FormatException('مقاطع HLS فارغة؛ لم يُحفظ ملف.');
      }
      await _updateRecord(id, (record) {
        record['status'] = CinemaDownloadStatus.successful.name;
        record['sizeBytes'] = received;
        record['totalBytes'] = received;
        record['progressFraction'] = 1.0;
        record['downloadedAt'] = DateTime.now().millisecondsSinceEpoch;
      });
    } on _DownloadCancelled {
      if (file != null && await file.exists()) await file.delete();
    } catch (error) {
      if (file != null && await file.exists()) await file.delete();
      await _updateRecord(id, (record) {
        record['status'] = CinemaDownloadStatus.failed.name;
        record['error'] = error.toString();
      });
    } finally {
      _activeTasks.remove(id);
    }
  }

  static Future<int> _downloadSegment(
    String url,
    Map<String, String> headers,
    IOSink sink,
    _CinemaDownloadTask task,
  ) async {
    Object? lastError;
    for (var attempt = 0; attempt < 2; attempt++) {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 20)
        ..idleTimeout = const Duration(seconds: 45);
      try {
        final request = await client.getUrl(Uri.parse(url));
        request.followRedirects = true;
        request.maxRedirects = 8;
        _applyHeaders(request, headers);
        final response = await request.close();
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw HttpException('HTTP ${response.statusCode}');
        }
        var bytes = 0;
        await for (final chunk in response) {
          if (task.cancelled) throw const _DownloadCancelled();
          sink.add(chunk);
          bytes += chunk.length;
        }
        return bytes;
      } on _DownloadCancelled {
        rethrow;
      } catch (error) {
        lastError = error;
      } finally {
        client.close(force: true);
      }
    }
    throw StateError('تعذّر تنزيل مقطع من البث: $lastError');
  }

  static String _downloadManagerReasonAr(int reason) {
    // قيم DownloadManager.ERROR_* المعروفة.
    switch (reason) {
      case 1000:
      case 1001:
      case 1002:
      case 1004:
      case 1005:
      case 1006:
      case 1007:
      case 1008:
        return 'رفض خادم المصدر التنزيل أو تعذّر الوصول إلى الملف. أعد المحاولة.';
      case 1009:
        return 'مساحة التخزين غير كافية لإكمال التنزيل.';
      default:
        return 'فشل التنزيل من المصدر. أعد المحاولة.';
    }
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
      'cinema.watchPosition.$mediaPageUrl',
      defaultValue: 0,
    );
    return value is num ? value.toInt().clamp(0, 1 << 62).toInt() : 0;
  }

  static int watchDurationMilliseconds(String mediaPageUrl) {
    final value = _settings.get(
      'cinema.watchDuration.$mediaPageUrl',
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
    final key = 'cinema.watchPosition.$mediaPageUrl';
    final milliseconds = position.inMilliseconds;
    if (milliseconds < 1500) {
      await _settings.delete(key);
    } else {
      await _settings.put(key, milliseconds);
    }
    if (duration != null && duration.inMilliseconds > 0) {
      await _settings.put(
        'cinema.watchDuration.$mediaPageUrl',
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

enum CinemaDownloadStatus {
  pending,
  running,
  paused,
  successful,
  failed,
  cancelled
}

extension CinemaDownloadStatusLabel on CinemaDownloadStatus {
  bool get isActive =>
      this == CinemaDownloadStatus.pending ||
      this == CinemaDownloadStatus.running ||
      this == CinemaDownloadStatus.paused;
  bool get isTerminal => !isActive;
  String get labelAr {
    switch (this) {
      case CinemaDownloadStatus.pending:
        return 'بانتظار البدء';
      case CinemaDownloadStatus.running:
        return 'جارٍ التنزيل';
      case CinemaDownloadStatus.paused:
        return 'متوقف مؤقتاً — سيستأنف تلقائياً';
      case CinemaDownloadStatus.successful:
        return 'اكتمل التنزيل';
      case CinemaDownloadStatus.failed:
        return 'فشل التنزيل';
      case CinemaDownloadStatus.cancelled:
        return 'أُلغي التنزيل';
    }
  }
}

/// يقبل قيم DownloadManager الرقمية (1/2/4/8/16) أو اسم الحالة المحفوظ.
CinemaDownloadStatus parseCinemaDownloadStatus(Object? raw) {
  if (raw is num) {
    switch (raw.toInt()) {
      case 1:
        return CinemaDownloadStatus.pending;
      case 2:
        return CinemaDownloadStatus.running;
      case 4:
        return CinemaDownloadStatus.paused;
      case 8:
        return CinemaDownloadStatus.successful;
      case 16:
        return CinemaDownloadStatus.failed;
      default:
        return CinemaDownloadStatus.pending;
    }
  }
  final name = (raw ?? '').toString().trim().toLowerCase();
  for (final status in CinemaDownloadStatus.values) {
    if (status.name == name) return status;
  }
  // سجلات قديمة بلا حالة تعني ملفاً مكتملاً محفوظاً.
  return CinemaDownloadStatus.successful;
}

String formatCinemaBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

String formatCinemaSpeed(double bytesPerSecond) {
  if (bytesPerSecond <= 0) return '';
  return '${formatCinemaBytes(bytesPerSecond.round())}/ث';
}

/// سرعة تنزيل ملساء من عينات الحجم المتتالية.
class CinemaDownloadSpeedTracker {
  int? _lastBytes;
  DateTime? _lastAt;
  double _speed = 0;

  double add(int bytes, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final lastBytes = _lastBytes;
    final lastAt = _lastAt;
    _lastBytes = bytes;
    _lastAt = at;
    if (lastBytes == null || lastAt == null) return _speed;
    final seconds = at.difference(lastAt).inMilliseconds / 1000;
    if (seconds <= 0 || bytes < lastBytes) return _speed;
    final instant = (bytes - lastBytes) / seconds;
    _speed = _speed == 0 ? instant : (_speed * 0.6 + instant * 0.4);
    return _speed;
  }
}

/// عنوان عرض نظيف: اسم العمل فقط دون «مسلسل/فيلم/برنامج» أو سنة أو ترجمة.
String cleanCinemaDisplayTitle(String raw) {
  var title = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  title = title.replaceFirst(
    RegExp(
      r'^(مسلسل|فيلم|برنامج|أنمي|انمي|كرتون|دراما)\s+',
      caseSensitive: false,
    ),
    '',
  );
  title = title.replaceAll(
    RegExp(
      r'\s+(مترجم|مترجمة|مدبلج|مدبلجة|اون\s*لاين|أون\s*لاين)\s*$',
      caseSensitive: false,
    ),
    '',
  );
  title = title.replaceAll(RegExp(r'\s+\(?((19|20)\d{2})\)?\s*$'), '');
  title = title.replaceAll(RegExp(r'[\s\-–—:：]+$'), '').trim();
  return title.isEmpty ? raw.trim() : title;
}

class _CinemaDownloadTask {
  bool cancelled = false;
}

class _DownloadCancelled implements Exception {
  const _DownloadCancelled();
}
