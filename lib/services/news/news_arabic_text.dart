/// تنقية نص الخبر العربي كما نشره المصدر العربي: أسماء الفرق
/// والأشخاص بالعربية، وحذف أي كلمات أجنبية مبعثرة متسربة،
/// وبوابات نظافة ترفض الكود وقوائم واجهة الموقع.
class NewsArabicText {
  NewsArabicText._();

  /// أسماء شائعة بصيغتها العربية المتداولة في الصحافة الرياضية العربية.
  static const _names = <String, String>{
    'el real madrid': 'ريال مدريد',
    'real madrid': 'ريال مدريد',
    'los blancos': 'الملكي',
    'madridista': 'مدريدي',
    'fc barcelona': 'برشلونة',
    'barcelona': 'برشلونة',
    'barça': 'برشلونة',
    'barca': 'برشلونة',
    'blaugrana': 'البلوغرانا',
    'atlético de madrid': 'أتلتيكو مدريد',
    'atletico madrid': 'أتلتيكو مدريد',
    'atlético': 'أتلتيكو مدريد',
    'atletico': 'أتلتيكو مدريد',
    'deportivo de la coruña': 'ديبورتيفو لا كورونيا',
    'deportivo la coruña': 'ديبورتيفو لا كورونيا',
    'deportivo': 'ديبورتيفو',
    'manchester city': 'مانشستر سيتي',
    'manchester united': 'مانشستر يونايتد',
    'liverpool': 'ليفربول',
    'arsenal': 'أرسنال',
    'chelsea': 'تشيلسي',
    'tottenham': 'توتنهام',
    'newcastle': 'نيوكاسل',
    'aston villa': 'أستون فيلا',
    'sevilla': 'إشبيلية',
    'valencia': 'فالنسيا',
    'villarreal': 'فياريال',
    'real betis': 'ريال بيتيس',
    'betis': 'بيتيس',
    'real sociedad': 'ريال سوسيداد',
    'athletic club': 'أتلتيك بلباو',
    'inter milan': 'إنتر ميلان',
    'ac milan': 'ميلان',
    'juventus': 'يوفنتوس',
    'napoli': 'نابولي',
    'roma': 'روما',
    'bayern munich': 'بايرن ميونخ',
    'bayern': 'بايرن ميونخ',
    'borussia dortmund': 'بوروسيا دورتموند',
    'dortmund': 'دورتموند',
    'bayer leverkusen': 'باير ليفركوزن',
    'leverkusen': 'ليفركوزن',
    'paris saint-germain': 'باريس سان جيرمان',
    'psg': 'باريس سان جيرمان',
    'marseille': 'مرسيليا',
    'monaco': 'موناكو',
    'porto': 'بورتو',
    'benfica': 'بنفيكا',
    'ajax': 'أياكس',
    'celtic': 'سلتيك',
    'rangers': 'رينجرز',
    'galatasaray': 'غلطة سراي',
    'fenerbahçe': 'فنربخشة',
    'fenerbahce': 'فنربخشة',
    'al-hilal': 'الهلال',
    'al nassr': 'النصر',
    'al-nassr': 'النصر',
    'kylian mbappé': 'كيليان مبابي',
    'mbappé': 'مبابي',
    'mbappe': 'مبابي',
    'thibaut courtois': 'تيبو كورتوا',
    'courtois': 'كورتوا',
    'vinícius júnior': 'فينيسيوس جونيور',
    'vinicius': 'فينيسيوس',
    'jude bellingham': 'جود بيلينغهام',
    'bellingham': 'بيلينغهام',
    'federico valverde': 'فيديريكو فالفيردي',
    'valverde': 'فالفيردي',
    'rodrygo': 'رودريغو',
    'arda güler': 'أردا غولر',
    'lamine yamal': 'لامين يامال',
    'yamal': 'يامال',
    'robert lewandowski': 'روبرت ليفاندوفسكي',
    'lewandowski': 'ليفاندوفسكي',
    'raphinha': 'رافينيا',
    'pedri': 'بيدري',
    'gavi': 'غافي',
    'frenkie de jong': 'فرينكي دي يونغ',
    'marcus rashford': 'ماركوس راشفورد',
    'rashford': 'راشفورد',
    'erling haaland': 'إرلينغ هالاند',
    'haaland': 'هالاند',
    'mohamed salah': 'محمد صلاح',
    'salah': 'صلاح',
    'bukayo saka': 'بوكايو ساكا',
    'cole palmer': 'كول بالمر',
    'phil foden': 'فيل فودن',
    'harry kane': 'هاري كين',
    'kane': 'كين',
    'cristiano ronaldo': 'كريستيانو رونالدو',
    'ronaldo': 'رونالدو',
    'lionel messi': 'ليونيل ميسي',
    'messi': 'ميسي',
    'neymar': 'نيمار',
    'massimiliano allegri': 'ماسيميليانو أليغري',
    'allegri': 'أليغري',
    'josé mourinho': 'جوزيه مورينيو',
    'mourinho': 'مورينيو',
    'xabi alonso': 'تشابي ألونسو',
    'carlo ancelotti': 'كارلو أنشيلوتي',
    'ancelotti': 'أنشيلوتي',
    'hansi flick': 'هانزي فليك',
    'pep guardiola': 'بيب غوارديولا',
    'guardiola': 'غوارديولا',
    'mikel arteta': 'ميكل أرتيتا',
    'arteta': 'أرتيتا',
    'diego simeone': 'دييغو سيميوني',
    'simeone': 'سيميوني',
    'la liga': 'الدوري الإسباني',
    'laliga': 'الدوري الإسباني',
    'premier league': 'الدوري الإنجليزي الممتاز',
    'serie a': 'الدوري الإيطالي',
    'bundesliga': 'الدوري الألماني',
    'ligue 1': 'الدوري الفرنسي',
    'champions league': 'دوري أبطال أوروبا',
    'europa league': 'الدوري الأوروبي',
    'copa del rey': 'كأس ملك إسبانيا',
    'supercopa': 'كأس السوبر الإسباني',
    'el clásico': 'الكلاسيكو',
    'el clasico': 'الكلاسيكو',
    'freiburg': 'فرايبورغ',
    'riazor': 'ريازور',
    'santiago bernabéu': 'سانتياغو برنابيو',
    'bernabeu': 'برنابيو',
    'camp nou': 'كامب نو',
  };

  /// كلمات أجنبية وظيفية متسربة تحذف.
  static const _stray = <String>{
    'the',
    'a',
    'an',
    'to',
    'of',
    'in',
    'on',
    'at',
    'for',
    'with',
    'and',
    'or',
    'but',
    'kept',
    'el',
    'la',
    'los',
    'las',
    'de',
    'del',
    'en',
    'y',
    'que',
    'con',
    'por',
    'para',
    'un',
    'una',
    'su',
    'al',
    'se',
    'es',
    'le',
    'les',
    'du',
    'des',
    'et',
    'au',
    'aux',
  };

  static bool hasLatin(String text) => RegExp(r'[A-Za-zÀ-ÿ]').hasMatch(text);

  /// يستبدل الأسماء المعروفة بصيغتها العربية ثم يحذف أي كلمة لاتينية
  /// متبقية، حتى لا يظهر اسم أجنبي أو كلام مبعثر في الخبر أبداً.
  static String clean(String raw) {
    var text = raw;
    final keys = _names.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final key in keys) {
      text = text.replaceAll(
        RegExp(RegExp.escape(key), caseSensitive: false),
        _names[key]!,
      );
    }
    // حذف الكلمات اللاتينية المتبقية (أسماء غير معروفة وكلمات وظيفية).
    text = text.replaceAllMapped(
      RegExp(r"[A-Za-zÀ-ÿ][A-Za-zÀ-ÿ'’.-]*"),
      (m) => _stray.contains(m.group(0)!.toLowerCase()) ? '' : '',
    );
    // حذف روابط ورموز برمجية متسربة حتى لا تظهر في أي نص معروض؛
    // بوابة الجودة أدناه ترفض النص الملوث أصلاً قبل العرض.
    text = text
        .replaceAll(RegExp(r'https?://\S+'), ' ')
        .replaceAll(RegExp(r'&(?:lt|gt|amp|quot|#\d+|#x[0-9a-fA-F]+);'), ' ')
        .replaceAll(RegExp(r'[{}[\]<>\\|_^~`#@$*+=]'), ' ');
    return text
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .replaceAllMapped(RegExp(r'\s+([.,!?;:،؛؟])'), (m) => m.group(1)!)
        .replaceAll(RegExp(r'\(\s*\)'), '')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }

  /// نسبة الحروف العربية من مجموع الحروف؛ بوابة جودة عربية.
  static double arabicRatio(String text) {
    final arabic = RegExp(r'[\u0600-\u06FF]').allMatches(text).length;
    final latin = RegExp(r'[A-Za-zÀ-ÿ]').allMatches(text).length;
    if (arabic + latin == 0) return 1;
    return arabic / (arabic + latin);
  }

  /// هل النص عربي فعلاً؟ حروف عربية كافية ونسبة غالبة.
  static bool isArabic(String text) {
    final arabic = RegExp(r'[\u0600-\u06FF]').allMatches(text).length;
    return arabic >= 3 && arabicRatio(text) >= 0.5;
  }

  // ---------------------------------------------------------------------------
  // بوابات جودة صارمة: متن فيه كود أو قوائم موقع أو رموز برمجية كثيرة
  // يُرفض كاملاً فلا يُعرض، ويُستعاض عنه بمقتطف الخلاصة النظيف.
  // ---------------------------------------------------------------------------

  /// أنماط كود JavaScript/CSS/HTML لا تظهر أبداً في متن خبر حقيقي.
  static final List<RegExp> _codePatterns = <RegExp>[
    RegExp(r'\bfunction\s*\(', caseSensitive: false),
    RegExp(r'=>'),
    RegExp(r'\b(?:var|let|const)\s+[A-Za-z_$][\w$]*\s*=', caseSensitive: false),
    RegExp(r'\b(?:document|window|console|navigator|location)\.'),
    RegExp(r'addEventListener|querySelector|getElementById|getElementsBy'),
    RegExp(r'JSON\.(?:parse|stringify)'),
    RegExp(r'__NEXT_DATA__|dataLayer|gtag\s*\(|googletag|adsbygoogle'),
    RegExp(r'</?(?:script|style|div|span|iframe|noscript|svg|form|nav)\b',
        caseSensitive: false),
    RegExp(r'\{\s*"?[A-Za-z_$][\w$]*"?\s*:'),
    RegExp(r';\s*\}'),
    RegExp(r'\breturn\s+[^.\n]{0,60};', caseSensitive: false),
    RegExp(
        r'\b(?:margin|padding|font-size|background-color|display|position)\s*:\s*[^;\n]+;',
        caseSensitive: false),
    RegExp(r'@media\b|@keyframes\b', caseSensitive: false),
    RegExp(r'\b[A-Za-z_$][\w$]*\.[A-Za-z_$][\w$]*\s*\('),
    RegExp(r'&(?:lt|gt|quot);|&#x?[0-9a-fA-F]+;'),
    RegExp(r'https?://\S+'),
  ];

  /// عبارات واجهة موقع/قوائم (اشتراكات/طقس/يانصيب/روابط) لا متن مقال.
  static const List<String> _chromeMarkers = <String>[
    'subscribe',
    'subscription',
    'sign in',
    'log in',
    'create account',
    'newsletter',
    'cookie',
    'privacy policy',
    'terms of use',
    'terms and conditions',
    'advertisement',
    'weather forecast',
    'lottery',
    'euromillions',
    'most read',
    'related articles',
    'related stories',
    'follow us',
    'share this',
    'all rights reserved',
    'skip to content',
    'main menu',
    'suscríbete',
    'suscribete',
    'suscripción',
    'suscripcion',
    'iniciar sesión',
    'inicia sesión',
    'regístrate',
    'registrate',
    'boletín',
    'política de privacidad',
    'politica de privacidad',
    'aviso legal',
    'pronóstico del tiempo',
    'el tiempo en',
    'lotería',
    'la primitiva',
    'apuestas deportivas',
    'más leídas',
    'mas leidas',
    'noticias relacionadas',
    'síguenos',
    'todos los derechos reservados',
    'publicidad',
    'اشترك الآن',
    'الاشتراكات',
    'تسجيل الدخول',
    'إنشاء حساب',
    'النشرة البريدية',
    'سياسة الخصوصية',
    'الشروط والأحكام',
    'حالة الطقس',
    'يانصيب',
    'الأكثر قراءة',
    'أخبار ذات صلة',
    'تابعنا على',
    'جميع الحقوق محفوظة',
  ];

  /// هل يحمل النص كوداً برمجياً صريحاً؟
  static bool containsCode(String text) =>
      _codePatterns.any((pattern) => pattern.hasMatch(text));

  /// عدد عبارات قوائم/واجهة الموقع المختلفة في النص.
  static int chromeMarkerCount(String text) {
    final lower = text.toLowerCase();
    var count = 0;
    for (final marker in _chromeMarkers) {
      if (RegExp(r'[a-zà-ÿ]').hasMatch(marker)) {
        // حدود كلمة حتى لا تُحسب «log in» داخل «dialog in» مثلاً.
        final pattern =
            RegExp('(?<![a-zà-ÿ])${RegExp.escape(marker)}(?![a-zà-ÿ])');
        if (pattern.hasMatch(lower)) count++;
      } else if (lower.contains(marker)) {
        count++;
      }
    }
    return count;
  }

  /// نسبة الرموز البرمجية من النص غير الفراغي.
  static double programmingSymbolRatio(String text) {
    final compact = text.replaceAll(RegExp(r'\s+'), '');
    if (compact.isEmpty) return 0;
    final symbols =
        RegExp(r'[{}[\]<>\\|_^~`#@$*+=]').allMatches(compact).length;
    return symbols / compact.length;
  }

  /// بوابة متن مصدر (أي لغة): مقال حقيقي فقط، لا كود ولا قوائم موقع
  /// ولا نسبة رموز عالية ولا أسطر قائمة قصيرة متتابعة.
  static bool isCleanArticleText(
    String text, {
    int minLength = 0,
    bool allowSingleChromeMarker = false,
  }) {
    final trimmed = text.trim();
    if (trimmed.length < minLength || trimmed.isEmpty) return false;
    if (containsCode(trimmed)) return false;
    final chrome = chromeMarkerCount(trimmed);
    if (chrome >= 2) return false;
    // ذكر واحد لعبارة واجهة داخل جملة خبرية حقيقية (صفقة اشتراكات
    // تلفزيونية مثلاً) لا يجعل النص قائمة موقع.
    if (chrome == 1 && !allowSingleChromeMarker && trimmed.length < 400) {
      return false;
    }
    final compact = trimmed.replaceAll(RegExp(r'\s+'), '');
    final programming =
        RegExp(r'[{}[\]<>\\|_^~`#@$*+=]').allMatches(compact).length;
    if (programming > 3 || programmingSymbolRatio(trimmed) > 0.01) {
      return false;
    }
    // علامات ترقيم كثيفة جداً = قوائم/كود لا فقرات مقال.
    final punctuation =
        RegExp(r'[^\w\s\u0600-\u06FFÀ-ÿ]').allMatches(trimmed).length;
    if (compact.isNotEmpty && punctuation / compact.length > 0.14) {
      return false;
    }
    final letters =
        RegExp(r'[A-Za-zÀ-ÿ\u0600-\u06FF]').allMatches(trimmed).length;
    if (compact.isNotEmpty && letters / compact.length < 0.6) return false;
    final words = trimmed.split(RegExp(r'\s+'));
    // رمز طويل بلا فراغات = كود مضغوط/بيانات مشفرة لا كلمة خبر.
    if (words.any((word) => word.length > 45)) return false;
    // فواصل قوائم متكررة (فرق/أقسام مفصولة بـ | أو •).
    if (RegExp(r'[|•·]').allMatches(trimmed).length >= 3) return false;
    // أسطر قصيرة كثيرة متتابعة = قائمة موقع لا فقرات.
    final lines = trimmed
        .split(RegExp(r'\n+'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    if (lines.length >= 5) {
      final shortLines = lines.where((line) => line.length < 25).length;
      if (shortLines / lines.length > 0.4) return false;
    }
    // متن طويل بلا جُمل منتهية = تجميع قوائم/كود لا مقال.
    if (trimmed.length > 300) {
      final sentences = RegExp(r'[.!?؟]').allMatches(trimmed).length;
      if (sentences < 2) return false;
    }
    return true;
  }

  /// بوابة فقرة واحدة أثناء الاستخراج: تُحذف الفقرة الملوثة وحدها
  /// ويبقى باقي المقال الحقيقي.
  static bool isCleanParagraph(String paragraph) {
    final trimmed = paragraph.trim();
    if (trimmed.length <= 2) return false;
    if (!isCleanArticleText(trimmed)) return false;
    // قائمة أسماء مفصولة بفواصل بلا جملة حقيقية.
    final commas =
        ','.allMatches(trimmed).length + '،'.allMatches(trimmed).length;
    if (commas >= 5) {
      final words = trimmed.split(RegExp(r'\s+')).length;
      if (words / commas < 4) return false;
    }
    return true;
  }

  /// بوابة النص العربي الجاهز: عربية نظيفة فقط — لا كود ولا رموز
  /// ولا كلمات أجنبية كثيفة تفرّغ المعنى عند التنقية.
  static bool passesArabicGate(
    String raw, {
    int minLength = 0,
  }) {
    if (raw.trim().isEmpty || containsCode(raw)) return false;
    final cleaned = clean(raw);
    if (cleaned.length < minLength || cleaned.isEmpty) return false;
    if (!isCleanArticleText(cleaned, allowSingleChromeMarker: true)) {
      return false;
    }
    final arabic = RegExp(r'[\u0600-\u06FF]').allMatches(cleaned).length;
    if (arabic < 3 || arabicRatio(cleaned) < 0.85) return false;
    // كلمات أجنبية كثيفة في الخام تعني أن النص ليس خبراً عربياً جاهزاً.
    final rawWords = raw.trim().split(RegExp(r'\s+'));
    final latinWords =
        rawWords.where((word) => RegExp(r'[A-Za-zÀ-ÿ]').hasMatch(word)).length;
    if (rawWords.isNotEmpty && latinWords / rawWords.length > 0.25) {
      return false;
    }
    // مذكر لا يُخاطب بصيغة المؤنث في سياق رياضي مذكر صريح.
    if (cleaned.contains('أنتِ') &&
        RegExp(r'(المدرب|اللاعب|الحارس|المهاجم|قال له|للاعب)')
            .hasMatch(cleaned)) {
      return false;
    }
    return true;
  }

  /// النص العربي المنقّى إن مرّ ببوابة العربية والنظافة، وإلا null
  /// فلا يُعرض.
  static String? cleanIfPasses(
    String? raw, {
    int minLength = 0,
  }) {
    if (raw == null) return null;
    if (!passesArabicGate(raw, minLength: minLength)) {
      return null;
    }
    return clean(raw);
  }
}
