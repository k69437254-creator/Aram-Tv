import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// مجمّع مفاتيح Gemini: مفتاح نشط واحد وبقية المفاتيح احتياط.
/// المفاتيح تُحقن وقت البناء من GitHub Actions secrets بأسماء
/// GEMINI_API_KEY_1 .. GEMINI_API_KEY_10 ولا توجد أي قيمة في الكود.
/// عند فشل مفتاح أو بلوغه الحد أو بطئه يُبدَّل فوراً إلى التالي.
class GeminiKeyPool {
  GeminiKeyPool._(this._keys);

  static final GeminiKeyPool instance = GeminiKeyPool._(_injectedKeys());

  /// للاختبارات: مجمّع بمفاتيح وهمية ودالة نقل مخصصة.
  factory GeminiKeyPool.forTest(
    List<String> keys, {
    required Future<GeminiReply> Function(String key, String prompt) transport,
    Future<Uint8List?> Function(String key, String prompt)? imageTransport,
    Future<GeminiGroundedReply?> Function(String key, String prompt)?
        groundedTransport,
  }) {
    final pool = GeminiKeyPool._(keys);
    pool._transportOverride = transport;
    pool._imageTransportOverride = imageTransport;
    // في الاختبارات بلا نقل بحث مخصص: لا شبكة حقيقية أبداً.
    pool._groundedTransportOverride =
        groundedTransport ?? ((_, __) async => null);
    return pool;
  }

  static List<String> _injectedKeys() => const <String>[
        String.fromEnvironment('GEMINI_API_KEY_1'),
        String.fromEnvironment('GEMINI_API_KEY_2'),
        String.fromEnvironment('GEMINI_API_KEY_3'),
        String.fromEnvironment('GEMINI_API_KEY_4'),
        String.fromEnvironment('GEMINI_API_KEY_5'),
        String.fromEnvironment('GEMINI_API_KEY_6'),
        String.fromEnvironment('GEMINI_API_KEY_7'),
        String.fromEnvironment('GEMINI_API_KEY_8'),
        String.fromEnvironment('GEMINI_API_KEY_9'),
        String.fromEnvironment('GEMINI_API_KEY_10'),
      ].where((key) => key.trim().isNotEmpty).toList(growable: false);

  final List<String> _keys;
  final Map<int, DateTime> _cooldownUntil = <int, DateTime>{};

  /// تبريد منفصل لنموذج الصور: فشل/حدّ النص لا يمنع توليد صورة
  /// بنفس المفتاح، والعكس.
  final Map<int, DateTime> _imageCooldownUntil = <int, DateTime>{};

  /// تبريد منفصل للبحث المُسند: فشله (نموذج لا يدعم الأداة مثلاً)
  /// لا يحجب توليد النص العادي بنفس المفتاح، خصوصاً بمفتاح واحد.
  final Map<int, DateTime> _groundedCooldownUntil = <int, DateTime>{};
  int _activeIndex = 0;
  Future<GeminiReply> Function(String key, String prompt)? _transportOverride;
  Future<Uint8List?> Function(String key, String prompt)?
      _imageTransportOverride;
  Future<GeminiGroundedReply?> Function(String key, String prompt)?
      _groundedTransportOverride;

  bool get hasKeys => _keys.isNotEmpty;
  int get keyCount => _keys.length;
  int get activeIndex => _activeIndex;

  static const _models = <String>[
    'gemini-2.5-flash',
    'gemini-2.0-flash',
    'gemini-1.5-flash',
  ];

  /// توليد نص مع تبديل فوري بين المفاتيح عند الفشل/الحد/البطء.
  /// [temperature] أعلى للمحادثة الحرة حتى لا تبدو الردود محفوظة،
  /// وأدنى للصياغات المقيدة بحقائق.
  Future<String> generateText(
    String prompt, {
    double temperature = 0.4,
    int maxOutputTokens = 2048,
  }) async {
    if (!hasKeys) {
      throw StateError('لا توجد مفاتيح Gemini محقونة في هذا البناء.');
    }
    Object? lastError;
    for (var attempt = 0; attempt < _keys.length; attempt++) {
      final index = _nextAvailableIndex();
      if (index == null) break;
      try {
        final reply = await _send(
          _keys[index],
          prompt,
          temperature: temperature,
          maxOutputTokens: maxOutputTokens,
        ).timeout(const Duration(seconds: 25));
        _activeIndex = index;
        _cooldownUntil.remove(index);
        if (reply.text.trim().isNotEmpty) return reply.text;
        lastError = StateError('رد فارغ من النموذج.');
        _coolDown(index, const Duration(minutes: 1));
      } catch (error) {
        lastError = error;
        _coolDown(index, _cooldownFor(error));
      }
    }
    throw StateError(
        'تعذّر الوصول إلى Gemini بكل المفاتيح المتاحة: $lastError');
  }

  /// بحث إنترنت مُسند عبر أداة Google Search الرسمية في Gemini API
  /// (tools: google_search). لا يُقبل الجواب إلا إن حملت الاستجابة
  /// groundingMetadata بمصادر فعلية؛ بلا إسناد يعود null ليُقال
  /// للمستخدم بصدق إن الخبر لم يثبت، بدل تقديم ذاكرة النموذج حقيقة.
  /// أسماء المصادر فقط تُعاد للعرض، لا روابطها.
  Future<GeminiGroundedReply?> generateGroundedText(String prompt) async {
    if (!hasKeys) return null;
    for (var attempt = 0; attempt < _keys.length; attempt++) {
      final index = _nextAvailableIndex(grounded: true);
      if (index == null) break;
      try {
        final reply = await _sendGrounded(_keys[index], prompt)
            .timeout(const Duration(seconds: 30));
        if (reply != null && reply.text.trim().isNotEmpty) {
          _activeIndex = index;
          _groundedCooldownUntil.remove(index);
          return reply;
        }
        // مفتاح/نموذج بلا إسناد: جرّب التالي دون تبريد طويل،
        // ودون حجب توليد النص العادي بنفس المفتاح.
        _coolDown(index, const Duration(minutes: 1), grounded: true);
      } catch (error) {
        _coolDown(index, _cooldownFor(error), grounded: true);
      }
    }
    return null;
  }

  Future<GeminiGroundedReply?> _sendGrounded(String key, String prompt) async {
    final override = _groundedTransportOverride;
    if (override != null) return override(key, prompt);
    Object? lastError;
    for (final model in _models) {
      try {
        return await _sendGroundedToModel(key, model, prompt);
      } catch (error) {
        lastError = error;
        final text = error.toString();
        // نموذج لا يدعم أداة البحث: جرّب النموذج التالي بنفس المفتاح.
        if (text.contains('404') ||
            text.contains('400') ||
            text.contains('not found')) {
          continue;
        }
        rethrow;
      }
    }
    throw lastError ?? StateError('لا نموذج بحث متاحاً.');
  }

  Future<GeminiGroundedReply?> _sendGroundedToModel(
      String key, String model, String prompt) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.https(
        'generativelanguage.googleapis.com',
        '/v1beta/models/$model:generateContent',
      );
      final request = await client.postUrl(uri);
      request.headers.contentType = ContentType.json;
      request.headers.set('x-goog-api-key', key);
      request.write(jsonEncode(<String, dynamic>{
        'contents': <dynamic>[
          <String, dynamic>{
            'parts': <dynamic>[
              <String, String>{'text': prompt},
            ],
          },
        ],
        'tools': <dynamic>[
          <String, dynamic>{'google_search': <String, dynamic>{}},
        ],
        'generationConfig': <String, dynamic>{
          'temperature': 0.2,
          'maxOutputTokens': 1024,
        },
      }));
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
            'Gemini grounded HTTP ${response.statusCode}: ${_short(body)}');
      }
      return extractGroundedReply(jsonDecode(body));
    } finally {
      client.close(force: true);
    }
  }

  /// استخراج نص مُسند وأسماء مصادره من groundingMetadata.
  /// بلا مصادر فعلية يعيد null: جواب ذاكرة لا يُقدَّم خبراً مثبتاً.
  static GeminiGroundedReply? extractGroundedReply(dynamic decoded) {
    if (decoded is! Map) return null;
    final candidates = decoded['candidates'];
    if (candidates is! List || candidates.isEmpty) return null;
    final candidate = candidates.first;
    if (candidate is! Map) return null;
    final text = _extractText(decoded);
    if (text == null) return null;
    final metadata =
        candidate['groundingMetadata'] ?? candidate['grounding_metadata'];
    if (metadata is! Map) return null;
    final chunks = metadata['groundingChunks'] ?? metadata['grounding_chunks'];
    if (chunks is! List || chunks.isEmpty) return null;
    final sources = <String>[];
    for (final chunk in chunks) {
      if (chunk is! Map) continue;
      final web = chunk['web'];
      if (web is! Map) continue;
      final title = (web['title'] ?? '').toString().trim();
      final uri = (web['uri'] ?? '').toString().trim();
      final name =
          title.isNotEmpty ? title : (Uri.tryParse(uri)?.host ?? '').trim();
      if (name.isNotEmpty && !sources.contains(name)) sources.add(name);
    }
    if (sources.isEmpty) return null;
    return GeminiGroundedReply(text, sources);
  }

  /// نموذج توليد الصور الرسمي في Gemini API؛ إن لم يدعمه المفتاح/الحساب
  /// يفشل الطلب صراحة ويعود null ليُستخدم البديل المحلي بصدق.
  static const _imageModel = 'gemini-2.5-flash-image';

  /// توليد صورة فعلية بالمفاتيح المحقونة مع تبديل عند الفشل.
  /// يعيد بايتات الصورة أو null إن تعذر التوليد بأي مفتاح.
  Future<Uint8List?> generateImage(String prompt) async {
    if (!hasKeys) return null;
    for (var attempt = 0; attempt < _keys.length; attempt++) {
      final index = _nextAvailableIndex(image: true);
      if (index == null) break;
      try {
        final bytes = await _sendImage(_keys[index], prompt)
            .timeout(const Duration(seconds: 45));
        if (bytes != null && bytes.isNotEmpty) {
          _activeIndex = index;
          return bytes;
        }
        _coolDown(index, const Duration(minutes: 1), image: true);
      } catch (error) {
        _coolDown(index, _cooldownFor(error), image: true);
      }
    }
    return null;
  }

  Future<Uint8List?> _sendImage(String key, String prompt) async {
    final override = _imageTransportOverride;
    if (override != null) return override(key, prompt);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.https(
        'generativelanguage.googleapis.com',
        '/v1beta/models/$_imageModel:generateContent',
      );
      final request = await client.postUrl(uri);
      request.headers.contentType = ContentType.json;
      request.headers.set('x-goog-api-key', key);
      request.write(jsonEncode(<String, dynamic>{
        'contents': <dynamic>[
          <String, dynamic>{
            'parts': <dynamic>[
              <String, String>{'text': prompt},
            ],
          },
        ],
        'generationConfig': <String, dynamic>{
          'responseModalities': <String>['IMAGE'],
        },
      }));
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
            'Gemini image HTTP ${response.statusCode}: ${_short(body)}');
      }
      return extractImageBytes(jsonDecode(body));
    } finally {
      client.close(force: true);
    }
  }

  /// استخراج بايتات الصورة من candidates[].content.parts[].inlineData.
  static Uint8List? extractImageBytes(dynamic decoded) {
    if (decoded is! Map) return null;
    final candidates = decoded['candidates'];
    if (candidates is! List || candidates.isEmpty) return null;
    final content = (candidates.first as Map?)?['content'];
    final parts = (content as Map?)?['parts'];
    if (parts is! List) return null;
    for (final part in parts) {
      if (part is! Map) continue;
      final inline = part['inlineData'] ?? part['inline_data'];
      if (inline is Map && inline['data'] is String) {
        try {
          final bytes = base64Decode(inline['data'] as String);
          if (bytes.isNotEmpty) return bytes;
        } catch (_) {
          return null;
        }
      }
    }
    return null;
  }

  int? _nextAvailableIndex({bool image = false, bool grounded = false}) {
    final cooldowns = grounded
        ? _groundedCooldownUntil
        : image
            ? _imageCooldownUntil
            : _cooldownUntil;
    final now = DateTime.now();
    for (var step = 0; step < _keys.length; step++) {
      final index = (_activeIndex + step) % _keys.length;
      final until = cooldowns[index];
      if (until == null || until.isBefore(now)) return index;
    }
    return null;
  }

  void _coolDown(int index, Duration duration,
      {bool image = false, bool grounded = false}) {
    (grounded
        ? _groundedCooldownUntil
        : image
            ? _imageCooldownUntil
            : _cooldownUntil)[index] = DateTime.now().add(duration);
    if (_keys.length > 1) {
      _activeIndex = (index + 1) % _keys.length;
    }
  }

  Duration _cooldownFor(Object error) {
    final text = error.toString();
    if (text.contains('429') || text.contains('RESOURCE_EXHAUSTED')) {
      return const Duration(minutes: 10);
    }
    if (text.contains('400') || text.contains('401') || text.contains('403')) {
      return const Duration(hours: 6);
    }
    return const Duration(minutes: 2);
  }

  Future<GeminiReply> _send(
    String key,
    String prompt, {
    double temperature = 0.4,
    int maxOutputTokens = 2048,
  }) async {
    final override = _transportOverride;
    if (override != null) return override(key, prompt);
    Object? lastError;
    for (final model in _models) {
      try {
        return await _sendToModel(
          key,
          model,
          prompt,
          temperature: temperature,
          maxOutputTokens: maxOutputTokens,
        );
      } catch (error) {
        lastError = error;
        final text = error.toString();
        // نموذج غير متاح لهذا المفتاح: جرّب النموذج التالي بنفس المفتاح.
        if (text.contains('404') || text.contains('not found')) continue;
        rethrow;
      }
    }
    throw lastError ?? StateError('لا نموذج متاحاً.');
  }

  Future<GeminiReply> _sendToModel(
    String key,
    String model,
    String prompt, {
    double temperature = 0.4,
    int maxOutputTokens = 2048,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.https(
        'generativelanguage.googleapis.com',
        '/v1beta/models/$model:generateContent',
      );
      final request = await client.postUrl(uri);
      request.headers.contentType = ContentType.json;
      request.headers.set('x-goog-api-key', key);
      request.write(jsonEncode(<String, dynamic>{
        'contents': <dynamic>[
          <String, dynamic>{
            'parts': <dynamic>[
              <String, String>{'text': prompt},
            ],
          },
        ],
        'generationConfig': <String, dynamic>{
          'temperature': temperature,
          'maxOutputTokens': maxOutputTokens,
        },
      }));
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
            'Gemini HTTP ${response.statusCode}: ${_short(body)}');
      }
      final decoded = jsonDecode(body);
      final text = _extractText(decoded);
      if (text == null) throw StateError('رد Gemini بلا نص: ${_short(body)}');
      return GeminiReply(text);
    } finally {
      client.close(force: true);
    }
  }

  static String _short(String text) =>
      text.length > 220 ? text.substring(0, 220) : text;

  static String? _extractText(dynamic decoded) {
    if (decoded is! Map) return null;
    final candidates = decoded['candidates'];
    if (candidates is! List || candidates.isEmpty) return null;
    final content = (candidates.first as Map?)?['content'];
    final parts = (content as Map?)?['parts'];
    if (parts is! List) return null;
    final buffer = StringBuffer();
    for (final part in parts) {
      if (part is Map && part['text'] is String) buffer.write(part['text']);
    }
    final text = buffer.toString().trim();
    return text.isEmpty ? null : text;
  }
}

class GeminiReply {
  const GeminiReply(this.text);
  final String text;
}

/// جواب بحث إنترنت مُسند فعلاً: نص + أسماء مصادر الإسناد (بلا روابط).
class GeminiGroundedReply {
  const GeminiGroundedReply(this.text, this.sourceNames);
  final String text;
  final List<String> sourceNames;
}
