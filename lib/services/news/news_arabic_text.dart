/// تنقية نص الخبر العربي: أسماء الفرق والأشخاص بالعربية دائماً،
/// وحذف الكلمات الأجنبية المبعثرة التي تتسرب من الترجمة الآلية.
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

  /// كلمات أجنبية وظيفية تتسرب من الترجمة الآلية وتحذف.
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
    return text
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .replaceAllMapped(RegExp(r'\s+([.,!?;:،؛؟])'), (m) => m.group(1)!)
        .replaceAll(RegExp(r'\(\s*\)'), '')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }

  /// نسبة الحروف العربية من مجموع الحروف؛ بوابة جودة للترجمة.
  static double arabicRatio(String text) {
    final arabic = RegExp(r'[\u0600-\u06FF]').allMatches(text).length;
    final latin = RegExp(r'[A-Za-zÀ-ÿ]').allMatches(text).length;
    if (arabic + latin == 0) return 1;
    return arabic / (arabic + latin);
  }
}
