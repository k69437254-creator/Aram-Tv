import 'package:google_mlkit_translation/google_mlkit_translation.dart';

import 'news_arabic_text.dart';

/// ترجمة أخبار على الجهاز نفسه (ML Kit): إسباني/إنجليزي → عربي.
/// لا تحتاج أي مفتاح API؛ النماذج تُنزَّل مرة واحدة ثم تعمل دون إنترنت.
class NewsTranslator {
  NewsTranslator._();

  static final NewsTranslator instance = NewsTranslator._();

  final Map<String, OnDeviceTranslator> _translators =
      <String, OnDeviceTranslator>{};
  final Set<String> _modelsReady = <String>{};

  static final RegExp _arabic = RegExp(r'[\u0600-\u06FF]');
  static final RegExp _latin = RegExp(r'[A-Za-zÀ-ÿ]');

  /// النص عربي أصلاً فلا يحتاج ترجمة.
  static bool isArabic(String text) {
    final arabic = _arabic.allMatches(text).length;
    final latin = _latin.allMatches(text).length;
    return arabic > 0 && arabic >= latin;
  }

  /// كشف لغة المصدر: المصادر الإسبانية معروفة، وبقية الخلاصات إنجليزية،
  /// مع مؤشرات إسبانية في النص احتياطاً.
  static TranslateLanguage detectSource(String text, String sourceName) {
    const spanishSources = <String>['ماركا', 'موندو', 'سبورت'];
    if (spanishSources.any(sourceName.contains)) {
      return TranslateLanguage.spanish;
    }
    final lower = text.toLowerCase();
    const spanishMarkers = <String>[
      ' el ',
      ' la ',
      ' los ',
      ' las ',
      ' del ',
      ' una ',
      ' con ',
      ' por ',
      ' para ',
      'fútbol',
      'equipo',
      'jugador',
      'entrenador',
      'partido',
      'temporada',
      'ñ',
      '¿',
      '¡',
    ];
    final hits = spanishMarkers.where(lower.contains).length;
    return hits >= 2 ? TranslateLanguage.spanish : TranslateLanguage.english;
  }

  Future<void> _ensureModel(TranslateLanguage language) async {
    if (_modelsReady.contains(language.bcpCode)) return;
    final manager = OnDeviceTranslatorModelManager();
    if (!await manager.isModelDownloaded(language.bcpCode)) {
      await manager.downloadModel(language.bcpCode, isWifiRequired: false);
    }
    _modelsReady.add(language.bcpCode);
  }

  /// ترجمة نص واحد إلى العربية. يرمي عند تعذّر تنزيل النموذج/الترجمة
  /// حتى يبقي المستدعي مؤشر «جارٍ الترجمة» ولا يعرض نصاً أجنبياً خاماً.
  Future<String> translateToArabic(String text, String sourceName) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || isArabic(trimmed)) return trimmed;
    // متن ملوث بكود/قوائم موقع لا يُترجم أصلاً؛ المستدعي يعرض
    // مقتطفاً نظيفاً أو مؤشر ترجمة بدل ترجمة مشوهة للكود.
    if (!NewsArabicText.isCleanArticleText(trimmed)) {
      throw StateError('polluted source text');
    }
    final source = detectSource(trimmed, sourceName);
    await _ensureModel(source);
    await _ensureModel(TranslateLanguage.arabic);
    final translator = _translators.putIfAbsent(
      source.bcpCode,
      () => OnDeviceTranslator(
        sourceLanguage: source,
        targetLanguage: TranslateLanguage.arabic,
      ),
    );
    final result = (await translator.translateText(trimmed)).trim();
    if (result.isEmpty) throw StateError('empty translation');
    return result;
  }
}
