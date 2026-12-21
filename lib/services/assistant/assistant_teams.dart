/// فريق معروف: مفتاح بحث إنجليزي يطابق أسماء الجدول/مصادر النتائج،
/// واسم عربي للعرض، ودوريه الأساسي (مفتاح جدول الترتيب) إن عُرف.
class AssistantTeam {
  const AssistantTeam({
    required this.key,
    required this.arabicName,
    required this.aliases,
    this.leagueKey,
    this.espnNames = const <String>[],
    this.excludeNames = const <String>[],
    this.isNationalTeam = false,
  });

  /// الاسم الإنجليزي كما يظهر في جدول المباريات (أحرف صغيرة).
  final String key;
  final String arabicName;

  /// صيغ مطبَّعة (عربية وإنجليزية) تدل على الفريق في كلام المستخدم.
  final List<String> aliases;

  /// مفتاح الدوري في LeagueStandingsService (laliga/premierleague/...).
  /// null للمنتخبات وفرق خارج دوريات جدول التطبيق: ترتيبها يُبحث
  /// عنه بالإنترنت المُسند بدل عرض مركز من دوري آخر.
  final String? leagueKey;

  /// أسماء بديلة كما تسميه مصادر النتائج/جدول الترتيب إن اختلفت.
  final List<String> espnNames;

  /// أسماء قريبة ليست هذا الفريق («إنتر ميلان» ليس «ميلان»).
  final List<String> excludeNames;

  /// منتخب وطني: اسم دولته وحده في سؤال عام («عاصمة فرنسا») ليس
  /// سؤالاً عن المنتخب.
  final bool isNationalTeam;

  /// تطبيع اسم إنجليزي للمقارنة: أحرف صغيرة، بلا علامات تشكيل
  /// لاتينية، والترقيم مسافات، ولواحق الأندية العامة محذوفة من
  /// الطرفين حتى تتطابق «Sevilla FC» مع «sevilla».
  static String normalizeEnglishName(String name) {
    var value = name.toLowerCase();
    const accents = <String, String>{
      'á': 'a',
      'à': 'a',
      'ä': 'a',
      'â': 'a',
      'ã': 'a',
      'å': 'a',
      'é': 'e',
      'è': 'e',
      'ë': 'e',
      'ê': 'e',
      'í': 'i',
      'ì': 'i',
      'ï': 'i',
      'î': 'i',
      'ó': 'o',
      'ò': 'o',
      'ö': 'o',
      'ô': 'o',
      'õ': 'o',
      'ø': 'o',
      'ú': 'u',
      'ù': 'u',
      'ü': 'u',
      'û': 'u',
      'ñ': 'n',
      'ç': 'c',
      'ß': 'ss',
      'æ': 'ae',
      'œ': 'oe',
    };
    accents.forEach((from, to) => value = value.replaceAll(from, to));
    value = value.replaceAll('&', ' and ');
    value = value.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    const generic = <String>{
      'fc',
      'cf',
      'afc',
      'sc',
      'ac',
      'as',
      'rc',
      'rcd',
      'ca',
      'ud',
      'sd',
      'cd',
      'fsv',
      'vfb',
      'vfl',
      'tsg',
      'club',
    };
    return value
        .split(' ')
        .where((token) => token.isNotEmpty && !generic.contains(token))
        .join(' ');
  }

  /// تطبيع عربي للمقارنة مع أسماء جدول الترتيب العراقي العربية.
  static String normalizeArabicName(String name) => name
      .toLowerCase()
      .replaceAll(RegExp(r'[\u064B-\u0652\u0640]'), '')
      .replaceAll(RegExp(r'[إأآ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ي')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// درجة مطابقة اسم إنجليزي من جدول/مصدر نتائج لهذا الفريق:
  /// طول الصيغة المطابقة (الأطول أدق) مع مكافأة التطابق الكامل،
  /// و-1 إن لم يطابق أو كان اسماً مستبعداً صراحة. المطابقة بعبارة
  /// كاملة بحدود كلمات، لا جزءاً من اسم فريق آخر أبداً.
  int englishMatchScore(String name) {
    final normalized = normalizeEnglishName(name);
    if (normalized.isEmpty) return -1;
    for (final excluded in excludeNames) {
      final phrase = normalizeEnglishName(excluded);
      if (phrase.isNotEmpty && ' $normalized '.contains(' $phrase ')) {
        return -1;
      }
    }
    var best = -1;
    for (final variant in <String>[key, ...espnNames]) {
      final phrase = normalizeEnglishName(variant);
      if (phrase.isEmpty) continue;
      if (normalized == phrase) {
        final score = phrase.length + 100;
        if (score > best) best = score;
      } else if (' $normalized '.contains(' $phrase ')) {
        if (phrase.length > best) best = phrase.length;
      }
    }
    return best;
  }

  bool matchesEnglishName(String name) => englishMatchScore(name) >= 0;

  /// مطابقة اسم من جدول ترتيب (إنجليزي غالباً، وعربي في العراقي)
  /// لهذا الفريق بعينه، بدرجة للأدق عند تعدد الصفوف.
  int standingsMatchScore(String name) {
    final english = englishMatchScore(name);
    if (english >= 0) return english;
    final normalized = normalizeArabicName(name);
    if (normalized.isEmpty) return -1;
    for (final excluded in excludeNames) {
      final phrase = normalizeArabicName(excluded);
      if (phrase.isNotEmpty && normalized.contains(phrase)) return -1;
    }
    var best = -1;
    for (final variant in <String>[arabicName, ...aliases]) {
      final phrase = normalizeArabicName(variant);
      if (phrase.isEmpty || RegExp(r'^[a-z0-9 ]+$').hasMatch(phrase)) {
        continue;
      }
      if (normalized == phrase) {
        final score = phrase.length + 100;
        if (score > best) best = score;
      } else if (normalized.contains(phrase) && phrase.length >= 4) {
        if (phrase.length > best) best = phrase.length;
      }
    }
    return best;
  }
}

/// كتالوج فرق المساعد الشامل: كل فرق دوريات جدول الترتيب في
/// التطبيق (إسبانيا/إنجلترا/ألمانيا/إيطاليا/فرنسا/البرتغال/
/// هولندا/روشن/العراق) وكبار أوروبا والعالم والمنتخبات،
/// بصيغها العربية المطبَّعة والإنجليزية الشائعة. الأسماء
/// المستعارة هنا للتعرف فقط؛ الحقائق تأتي من جدول التطبيق
/// أو بحث الإنترنت المُسند، ولا تُختلق من هذا الكتالوج.
const List<AssistantTeam> assistantTeams = <AssistantTeam>[
  AssistantTeam(
      key: 'real madrid',
      arabicName: 'ريال مدريد',
      aliases: [
        'ريال مدريد',
        'real madrid',
        'الملكي',
        'الريال',
        'madrid',
        'الميرينغي',
        'ريال مدريد الاسباني'
      ],
      leagueKey: 'laliga',
      excludeNames: ['real madrid castilla', 'ريال مدريد كاستيا']),
  AssistantTeam(
      key: 'barcelona',
      arabicName: 'برشلونة',
      aliases: [
        'برشلونه',
        'barcelona',
        'البرشا',
        'برشا',
        'البارسا',
        'البرشلونه',
        'البلوغرانا',
        'barca',
        'برشلونا'
      ],
      leagueKey: 'laliga',
      excludeNames: ['barcelona b', 'barcelona atletic', 'برشلونه الرديف']),
  AssistantTeam(
      key: 'atlético madrid',
      arabicName: 'أتلتيكو مدريد',
      aliases: [
        'اتلتيكو مدريد',
        'atletico madrid',
        'اتلتيكو',
        'الروخيبلانكوس',
        'atletico',
        'atletico de madrid'
      ],
      leagueKey: 'laliga',
      espnNames: ['atletico madrid', 'atlético de madrid']),
  AssistantTeam(
      key: 'athletic club',
      arabicName: 'أتلتيك بلباو',
      aliases: [
        'اتلتيك بلباو',
        'athletic club',
        'اتلتيك بيلباو',
        'بلباو',
        'athletic bilbao'
      ],
      leagueKey: 'laliga',
      espnNames: ['athletic bilbao']),
  AssistantTeam(
      key: 'girona',
      arabicName: 'جيرونا',
      aliases: ['جيرونا', 'girona'],
      leagueKey: 'laliga'),
  AssistantTeam(
      key: 'real sociedad',
      arabicName: 'ريال سوسيداد',
      aliases: ['ريال سوسيداد', 'real sociedad', 'سوسيداد', 'sociedad'],
      leagueKey: 'laliga'),
  AssistantTeam(
      key: 'real betis',
      arabicName: 'ريال بيتيس',
      aliases: ['ريال بيتيس', 'real betis', 'بيتيس', 'betis'],
      leagueKey: 'laliga'),
  AssistantTeam(
      key: 'sevilla',
      arabicName: 'إشبيلية',
      aliases: [
        'اشبيليه',
        'sevilla',
        'اشبيليا',
        'اشبيليه الاسباني',
        'sevilla fc'
      ],
      leagueKey: 'laliga'),
  AssistantTeam(
      key: 'villarreal',
      arabicName: 'فياريال',
      aliases: ['فياريال', 'villarreal', 'فيا ريال'],
      leagueKey: 'laliga'),
  AssistantTeam(
      key: 'valencia',
      arabicName: 'فالنسيا',
      aliases: ['فالنسيا', 'valencia', 'الخفافيش'],
      leagueKey: 'laliga'),
  AssistantTeam(
      key: 'osasuna',
      arabicName: 'أوساسونا',
      aliases: ['اوساسونا', 'osasuna'],
      leagueKey: 'laliga'),
  AssistantTeam(
      key: 'getafe',
      arabicName: 'خيتافي',
      aliases: ['خيتافي', 'getafe'],
      leagueKey: 'laliga'),
  AssistantTeam(
      key: 'celta vigo',
      arabicName: 'سيلتا فيغو',
      aliases: ['سيلتا فيغو', 'celta vigo', 'سيلتا', 'celta', 'rc celta'],
      leagueKey: 'laliga',
      espnNames: ['rc celta', 'celta']),
  AssistantTeam(
      key: 'mallorca',
      arabicName: 'مايوركا',
      aliases: ['مايوركا', 'mallorca', 'ريال مايوركا', 'rcd mallorca'],
      leagueKey: 'laliga',
      espnNames: ['rcd mallorca']),
  AssistantTeam(
      key: 'alaves',
      arabicName: 'ألافيس',
      aliases: ['الافيس', 'alaves', 'ديبورتيفو الافيس', 'deportivo alaves'],
      leagueKey: 'laliga',
      espnNames: ['deportivo alavés', 'deportivo alaves']),
  AssistantTeam(
      key: 'espanyol',
      arabicName: 'إسبانيول',
      aliases: ['اسبانيول', 'espanyol', 'اسبانيول برشلونه', 'rcd espanyol'],
      leagueKey: 'laliga',
      espnNames: ['rcd espanyol']),
  AssistantTeam(
      key: 'levante',
      arabicName: 'ليفانتي',
      aliases: ['ليفانتي', 'levante'],
      leagueKey: 'laliga'),
  AssistantTeam(
      key: 'rayo vallecano',
      arabicName: 'رايو فاييكانو',
      aliases: ['رايو فاييكانو', 'rayo vallecano', 'رايو', 'رايو فاليكانو'],
      leagueKey: 'laliga'),
  AssistantTeam(
      key: 'elche',
      arabicName: 'إلتشي',
      aliases: ['التشي', 'elche'],
      leagueKey: 'laliga'),
  AssistantTeam(
      key: 'real oviedo',
      arabicName: 'ريال أوفييدو',
      aliases: ['ريال اوفييدو', 'real oviedo', 'اوفييدو', 'oviedo'],
      leagueKey: 'laliga'),
  AssistantTeam(
      key: 'las palmas',
      arabicName: 'لاس بالماس',
      aliases: ['لاس بالماس', 'las palmas'],
      leagueKey: 'laliga'),
  AssistantTeam(
      key: 'leganes',
      arabicName: 'ليغانيس',
      aliases: ['ليغانيس', 'leganes', 'leganés'],
      leagueKey: 'laliga'),
  AssistantTeam(
      key: 'valladolid',
      arabicName: 'بلد الوليد',
      aliases: [
        'بلد الوليد',
        'valladolid',
        'ريال بلد الوليد',
        'real valladolid'
      ],
      leagueKey: 'laliga',
      espnNames: ['real valladolid']),
  AssistantTeam(
      key: 'granada',
      arabicName: 'غرناطة',
      aliases: ['غرناطه', 'granada'],
      leagueKey: 'laliga'),
  AssistantTeam(
      key: 'almeria',
      arabicName: 'ألميريا',
      aliases: ['الميريا', 'almeria'],
      leagueKey: 'laliga'),
  AssistantTeam(
      key: 'cadiz',
      arabicName: 'قادش',
      aliases: ['قادش', 'cadiz'],
      leagueKey: 'laliga'),
  AssistantTeam(
      key: 'manchester city',
      arabicName: 'مانشستر سيتي',
      aliases: [
        'مانشستر سيتي',
        'manchester city',
        'السيتي',
        'مان سيتي',
        'مانشستر ستي',
        'man city',
        'السيتزنز'
      ],
      leagueKey: 'premierleague'),
  AssistantTeam(
      key: 'manchester united',
      arabicName: 'مانشستر يونايتد',
      aliases: [
        'مانشستر يونايتد',
        'manchester united',
        'اليونايتد',
        'الشياطين الحمر',
        'مان يونايتد',
        'man utd',
        'man united'
      ],
      leagueKey: 'premierleague'),
  AssistantTeam(
      key: 'liverpool',
      arabicName: 'ليفربول',
      aliases: [
        'ليفربول',
        'liverpool',
        'الريدز',
        'الليفر',
        'ليفربول الانجليزي'
      ],
      leagueKey: 'premierleague'),
  AssistantTeam(
      key: 'arsenal',
      arabicName: 'أرسنال',
      aliases: ['ارسنال', 'arsenal', 'الغانرز', 'المدفعجيه', 'الارسنال'],
      leagueKey: 'premierleague'),
  AssistantTeam(
      key: 'chelsea',
      arabicName: 'تشيلسي',
      aliases: ['تشيلسي', 'chelsea', 'البلوز', 'تشلسي'],
      leagueKey: 'premierleague'),
  AssistantTeam(
      key: 'tottenham',
      arabicName: 'توتنهام',
      aliases: [
        'توتنهام',
        'tottenham',
        'توتنهام هوتسبير',
        'spurs',
        'السبيرز',
        'tottenham hotspur'
      ],
      leagueKey: 'premierleague',
      espnNames: ['tottenham hotspur']),
  AssistantTeam(
      key: 'newcastle',
      arabicName: 'نيوكاسل يونايتد',
      aliases: [
        'نيوكاسل يونايتد',
        'newcastle',
        'نيوكاسل',
        'الماكبايس',
        'newcastle united'
      ],
      leagueKey: 'premierleague',
      espnNames: ['newcastle united']),
  AssistantTeam(
      key: 'aston villa',
      arabicName: 'أستون فيلا',
      aliases: ['استون فيلا', 'aston villa', 'الفيلانز'],
      leagueKey: 'premierleague'),
  AssistantTeam(
      key: 'west ham',
      arabicName: 'وست هام يونايتد',
      aliases: [
        'وست هام يونايتد',
        'west ham',
        'وست هام',
        'ويست هام',
        'west ham united'
      ],
      leagueKey: 'premierleague',
      espnNames: ['west ham united']),
  AssistantTeam(
      key: 'brighton',
      arabicName: 'برايتون',
      aliases: [
        'برايتون',
        'brighton',
        'برايتون اند هوف',
        'brighton & hove albion',
        'brighton and hove albion'
      ],
      leagueKey: 'premierleague',
      espnNames: ['brighton & hove albion', 'brighton and hove albion']),
  AssistantTeam(
      key: 'crystal palace',
      arabicName: 'كريستال بالاس',
      aliases: ['كريستال بالاس', 'crystal palace'],
      leagueKey: 'premierleague'),
  AssistantTeam(
      key: 'nottingham forest',
      arabicName: 'نوتنغهام فورست',
      aliases: [
        'نوتنغهام فورست',
        'nottingham forest',
        'نوتنجهام فورست',
        'نوتنغهام'
      ],
      leagueKey: 'premierleague'),
  AssistantTeam(
      key: 'wolverhampton',
      arabicName: 'ولفرهامبتون',
      aliases: [
        'ولفرهامبتون',
        'wolverhampton',
        'وولفرهامبتون',
        'wolves',
        'الذياب',
        'wolverhampton wanderers'
      ],
      leagueKey: 'premierleague',
      espnNames: ['wolverhampton wanderers']),
  AssistantTeam(
      key: 'brentford',
      arabicName: 'برينتفورد',
      aliases: ['برينتفورد', 'brentford'],
      leagueKey: 'premierleague'),
  AssistantTeam(
      key: 'everton',
      arabicName: 'إيفرتون',
      aliases: ['ايفرتون', 'everton', 'التوفيز'],
      leagueKey: 'premierleague'),
  AssistantTeam(
      key: 'fulham',
      arabicName: 'فولهام',
      aliases: ['فولهام', 'fulham'],
      leagueKey: 'premierleague'),
  AssistantTeam(
      key: 'bournemouth',
      arabicName: 'بورنموث',
      aliases: ['بورنموث', 'bournemouth', 'afc bournemouth'],
      leagueKey: 'premierleague'),
  AssistantTeam(
      key: 'burnley',
      arabicName: 'بيرنلي',
      aliases: ['بيرنلي', 'burnley'],
      leagueKey: 'premierleague'),
  AssistantTeam(
      key: 'leeds united',
      arabicName: 'ليدز يونايتد',
      aliases: ['ليدز يونايتد', 'leeds united', 'ليدز', 'leeds'],
      leagueKey: 'premierleague'),
  AssistantTeam(
      key: 'sunderland',
      arabicName: 'سندرلاند',
      aliases: ['سندرلاند', 'sunderland'],
      leagueKey: 'premierleague'),
  AssistantTeam(
      key: 'leicester city',
      arabicName: 'ليستر سيتي',
      aliases: ['ليستر سيتي', 'leicester city', 'ليستر', 'leicester'],
      leagueKey: 'premierleague'),
  AssistantTeam(
      key: 'ipswich town',
      arabicName: 'إيبسويتش تاون',
      aliases: ['ايبسويتش تاون', 'ipswich town', 'ايبسويتش', 'ipswich'],
      leagueKey: 'premierleague'),
  AssistantTeam(
      key: 'southampton',
      arabicName: 'ساوثهامبتون',
      aliases: ['ساوثهامبتون', 'southampton', 'ساوث هامبتون', 'القديسين'],
      leagueKey: 'premierleague'),
  AssistantTeam(
      key: 'sheffield united',
      arabicName: 'شيفيلد يونايتد',
      aliases: ['شيفيلد يونايتد', 'sheffield united'],
      leagueKey: 'premierleague'),
  AssistantTeam(
      key: 'sheffield wednesday',
      arabicName: 'شيفيلد وينزداي',
      aliases: ['شيفيلد وينزداي', 'sheffield wednesday'],
      leagueKey: 'premierleague'),
  AssistantTeam(
      key: 'west bromwich albion',
      arabicName: 'وست بروميتش ألبيون',
      aliases: [
        'وست بروميتش البيون',
        'west bromwich albion',
        'وست بروميتش',
        'west brom'
      ],
      leagueKey: 'premierleague'),
  AssistantTeam(
      key: 'middlesbrough',
      arabicName: 'ميدلزبره',
      aliases: ['ميدلزبره', 'middlesbrough'],
      leagueKey: 'premierleague'),
  AssistantTeam(
      key: 'hull city',
      arabicName: 'هال سيتي',
      aliases: ['هال سيتي', 'hull city', 'هال', 'hull'],
      leagueKey: 'premierleague'),
  AssistantTeam(
      key: 'coventry city',
      arabicName: 'كوفنتري سيتي',
      aliases: ['كوفنتري سيتي', 'coventry city', 'كوفنتري', 'coventry'],
      leagueKey: 'premierleague'),
  AssistantTeam(
      key: 'bayern',
      arabicName: 'بايرن ميونخ',
      aliases: [
        'بايرن ميونخ',
        'bayern',
        'بايرن',
        'البافاري',
        'بايرن ميونيخ',
        'bayern munich',
        'fc bayern munich'
      ],
      leagueKey: 'bundesliga',
      espnNames: ['bayern munich', 'fc bayern munich']),
  AssistantTeam(
      key: 'dortmund',
      arabicName: 'بوروسيا دورتموند',
      aliases: [
        'بوروسيا دورتموند',
        'dortmund',
        'دورتموند',
        'اسود الفيستفاليا',
        'borussia dortmund'
      ],
      leagueKey: 'bundesliga',
      espnNames: ['borussia dortmund']),
  AssistantTeam(
      key: 'leverkusen',
      arabicName: 'باير ليفركوزن',
      aliases: ['باير ليفركوزن', 'leverkusen', 'ليفركوزن', 'bayer leverkusen'],
      leagueKey: 'bundesliga',
      espnNames: ['bayer leverkusen']),
  AssistantTeam(
      key: 'leipzig',
      arabicName: 'لايبزيغ',
      aliases: [
        'لايبزيغ',
        'leipzig',
        'لايبزيج',
        'ريد بول لايبزيغ',
        'rb leipzig'
      ],
      leagueKey: 'bundesliga',
      espnNames: ['rb leipzig']),
  AssistantTeam(
      key: 'eintracht frankfurt',
      arabicName: 'آينتراخت فرانكفورت',
      aliases: [
        'اينتراخت فرانكفورت',
        'eintracht frankfurt',
        'فرانكفورت',
        'اينتراخت'
      ],
      leagueKey: 'bundesliga'),
  AssistantTeam(
      key: 'stuttgart',
      arabicName: 'شتوتغارت',
      aliases: ['شتوتغارت', 'stuttgart', 'vfb stuttgart'],
      leagueKey: 'bundesliga'),
  AssistantTeam(
      key: 'wolfsburg',
      arabicName: 'فولفسبورغ',
      aliases: ['فولفسبورغ', 'wolfsburg', 'فولفسبورج', 'vfl wolfsburg'],
      leagueKey: 'bundesliga'),
  AssistantTeam(
      key: 'hoffenheim',
      arabicName: 'هوفنهايم',
      aliases: ['هوفنهايم', 'hoffenheim', 'tsg hoffenheim'],
      leagueKey: 'bundesliga'),
  AssistantTeam(
      key: 'freiburg',
      arabicName: 'فرايبورغ',
      aliases: ['فرايبورغ', 'freiburg', 'sc freiburg'],
      leagueKey: 'bundesliga'),
  AssistantTeam(
      key: 'mainz',
      arabicName: 'ماينز',
      aliases: ['ماينز', 'mainz', 'ماينز 05', 'mainz 05', '1. fsv mainz 05'],
      leagueKey: 'bundesliga',
      espnNames: ['mainz 05', '1. fsv mainz 05']),
  AssistantTeam(
      key: 'werder bremen',
      arabicName: 'فيردر بريمن',
      aliases: ['فيردر بريمن', 'werder bremen', 'بريمن', 'فيردر'],
      leagueKey: 'bundesliga'),
  AssistantTeam(
      key: 'augsburg',
      arabicName: 'أوغسبورغ',
      aliases: ['اوغسبورغ', 'augsburg'],
      leagueKey: 'bundesliga'),
  AssistantTeam(
      key: 'heidenheim',
      arabicName: 'هايدنهايم',
      aliases: ['هايدنهايم', 'heidenheim'],
      leagueKey: 'bundesliga'),
  AssistantTeam(
      key: 'union berlin',
      arabicName: 'يونيون برلين',
      aliases: ['يونيون برلين', 'union berlin', '1. fc union berlin'],
      leagueKey: 'bundesliga'),
  AssistantTeam(
      key: 'borussia monchengladbach',
      arabicName: 'بوروسيا مونشنغلادباخ',
      aliases: [
        'بوروسيا مونشنغلادباخ',
        'borussia monchengladbach',
        'مونشنغلادباخ',
        'غلادباخ',
        'gladbach'
      ],
      leagueKey: 'bundesliga',
      espnNames: ['borussia mönchengladbach']),
  AssistantTeam(
      key: 'cologne',
      arabicName: 'كولن',
      aliases: [
        'كولن',
        'cologne',
        'اف سي كولن',
        'fc cologne',
        '1. fc koln',
        'koln'
      ],
      leagueKey: 'bundesliga',
      espnNames: ['fc cologne', '1. fc köln', 'koln']),
  AssistantTeam(
      key: 'schalke',
      arabicName: 'شالكه',
      aliases: ['شالكه', 'schalke', 'schalke 04'],
      leagueKey: 'bundesliga'),
  AssistantTeam(
      key: 'bochum',
      arabicName: 'بوخوم',
      aliases: ['بوخوم', 'bochum', 'vfl bochum'],
      leagueKey: 'bundesliga'),
  AssistantTeam(
      key: 'hamburg',
      arabicName: 'هامبورغ',
      aliases: ['هامبورغ', 'hamburg', 'هامبورج', 'hamburger sv'],
      leagueKey: 'bundesliga',
      espnNames: ['hamburger sv']),
  AssistantTeam(
      key: 'st pauli',
      arabicName: 'سانت باولي',
      aliases: ['سانت باولي', 'st pauli', 'fc st. pauli'],
      leagueKey: 'bundesliga'),
  AssistantTeam(
      key: 'darmstadt',
      arabicName: 'دارمشتات',
      aliases: ['دارمشتات', 'darmstadt', 'sv darmstadt 98'],
      leagueKey: 'bundesliga'),
  AssistantTeam(
      key: 'holstein kiel',
      arabicName: 'هولشتاين كيل',
      aliases: ['هولشتاين كيل', 'holstein kiel', 'كيل', 'kiel'],
      leagueKey: 'bundesliga'),
  AssistantTeam(
      key: 'inter',
      arabicName: 'إنتر ميلان',
      aliases: [
        'انتر ميلان',
        'inter',
        'انتر',
        'النيراتزوري',
        'inter milan',
        'internazionale'
      ],
      leagueKey: 'seriea',
      espnNames: ['internazionale', 'inter milan'],
      excludeNames: ['inter miami', 'انتر ميامي']),
  AssistantTeam(
      key: 'milan',
      arabicName: 'ميلان',
      aliases: ['ميلان', 'milan', 'الروسونيري', 'ac milan', 'ايه سي ميلان'],
      leagueKey: 'seriea',
      espnNames: ['ac milan'],
      excludeNames: ['inter milan', 'internazionale', 'انتر ميلان']),
  AssistantTeam(
      key: 'juventus',
      arabicName: 'يوفنتوس',
      aliases: [
        'يوفنتوس',
        'juventus',
        'اليوفي',
        'البيانكونيري',
        'السيده العجوز'
      ],
      leagueKey: 'seriea'),
  AssistantTeam(
      key: 'napoli',
      arabicName: 'نابولي',
      aliases: ['نابولي', 'napoli'],
      leagueKey: 'seriea'),
  AssistantTeam(
      key: 'roma',
      arabicName: 'روما',
      aliases: [
        'روما',
        'roma',
        'نادي روما',
        'روما الايطالي',
        'as roma',
        'الذياب الايطاليه'
      ],
      leagueKey: 'seriea',
      espnNames: ['as roma']),
  AssistantTeam(
      key: 'lazio',
      arabicName: 'لاتسيو',
      aliases: ['لاتسيو', 'lazio'],
      leagueKey: 'seriea'),
  AssistantTeam(
      key: 'atalanta',
      arabicName: 'أتالانتا',
      aliases: ['اتالانتا', 'atalanta'],
      leagueKey: 'seriea'),
  AssistantTeam(
      key: 'fiorentina',
      arabicName: 'فيورنتينا',
      aliases: ['فيورنتينا', 'fiorentina', 'الفيولا'],
      leagueKey: 'seriea'),
  AssistantTeam(
      key: 'bologna',
      arabicName: 'بولونيا',
      aliases: ['بولونيا', 'bologna'],
      leagueKey: 'seriea'),
  AssistantTeam(
      key: 'como',
      arabicName: 'كومو',
      aliases: ['كومو', 'como', 'como 1907'],
      leagueKey: 'seriea'),
  AssistantTeam(
      key: 'cagliari',
      arabicName: 'كالياري',
      aliases: ['كالياري', 'cagliari'],
      leagueKey: 'seriea'),
  AssistantTeam(
      key: 'genoa',
      arabicName: 'جنوى',
      aliases: ['جنوي', 'genoa'],
      leagueKey: 'seriea'),
  AssistantTeam(
      key: 'torino',
      arabicName: 'تورينو',
      aliases: ['تورينو', 'torino'],
      leagueKey: 'seriea'),
  AssistantTeam(
      key: 'udinese',
      arabicName: 'أودينيزي',
      aliases: ['اودينيزي', 'udinese'],
      leagueKey: 'seriea'),
  AssistantTeam(
      key: 'sassuolo',
      arabicName: 'ساسولو',
      aliases: ['ساسولو', 'sassuolo'],
      leagueKey: 'seriea'),
  AssistantTeam(
      key: 'parma',
      arabicName: 'بارما',
      aliases: ['بارما', 'parma'],
      leagueKey: 'seriea'),
  AssistantTeam(
      key: 'lecce',
      arabicName: 'ليتشي',
      aliases: ['ليتشي', 'lecce'],
      leagueKey: 'seriea'),
  AssistantTeam(
      key: 'hellas verona',
      arabicName: 'هيلاس فيرونا',
      aliases: ['هيلاس فيرونا', 'hellas verona', 'فيرونا', 'verona'],
      leagueKey: 'seriea'),
  AssistantTeam(
      key: 'cremonese',
      arabicName: 'كريمونيزي',
      aliases: ['كريمونيزي', 'cremonese'],
      leagueKey: 'seriea'),
  AssistantTeam(
      key: 'pisa',
      arabicName: 'بيزا',
      aliases: ['بيزا', 'pisa'],
      leagueKey: 'seriea'),
  AssistantTeam(
      key: 'empoli',
      arabicName: 'إمبولي',
      aliases: ['امبولي', 'empoli'],
      leagueKey: 'seriea'),
  AssistantTeam(
      key: 'monza',
      arabicName: 'مونزا',
      aliases: ['مونزا', 'monza'],
      leagueKey: 'seriea'),
  AssistantTeam(
      key: 'venezia',
      arabicName: 'فينيسيا',
      aliases: ['فينيسيا', 'venezia'],
      leagueKey: 'seriea'),
  AssistantTeam(
      key: 'salernitana',
      arabicName: 'ساليرنيتانا',
      aliases: ['ساليرنيتانا', 'salernitana'],
      leagueKey: 'seriea'),
  AssistantTeam(
      key: 'sampdoria',
      arabicName: 'سامبدوريا',
      aliases: ['سامبدوريا', 'sampdoria'],
      leagueKey: 'seriea'),
  AssistantTeam(
      key: 'palermo',
      arabicName: 'باليرمو',
      aliases: ['باليرمو', 'palermo'],
      leagueKey: 'seriea'),
  AssistantTeam(
      key: 'paris saint',
      arabicName: 'باريس سان جيرمان',
      aliases: [
        'باريس سان جيرمان',
        'paris saint',
        'باريس',
        'psg',
        'paris saint germain',
        'الباريسي',
        'paris saint-germain'
      ],
      leagueKey: 'ligue1',
      espnNames: ['paris saint-germain']),
  AssistantTeam(
      key: 'marseille',
      arabicName: 'مارسيليا',
      aliases: [
        'مارسيليا',
        'marseille',
        'مرسيليا',
        'اولمبيك مارسيليا',
        'olympique marseille',
        'olympique de marseille'
      ],
      leagueKey: 'ligue1',
      espnNames: ['olympique marseille', 'olympique de marseille']),
  AssistantTeam(
      key: 'monaco',
      arabicName: 'موناكو',
      aliases: ['موناكو', 'monaco', 'as monaco'],
      leagueKey: 'ligue1'),
  AssistantTeam(
      key: 'lille',
      arabicName: 'ليل',
      aliases: ['lille', 'نادي ليل', 'ليل الفرنسي', 'losc lille'],
      leagueKey: 'ligue1',
      espnNames: ['losc lille']),
  AssistantTeam(
      key: 'lyon',
      arabicName: 'ليون',
      aliases: [
        'ليون',
        'lyon',
        'اولمبيك ليون',
        'olympique lyon',
        'olympique lyonnais'
      ],
      leagueKey: 'ligue1',
      espnNames: ['olympique lyon', 'olympique lyonnais']),
  AssistantTeam(
      key: 'nice',
      arabicName: 'نيس',
      aliases: ['نيس', 'nice', 'ogc nice'],
      leagueKey: 'ligue1'),
  AssistantTeam(
      key: 'rennes',
      arabicName: 'رين',
      aliases: ['رين', 'rennes', 'stade rennais'],
      leagueKey: 'ligue1'),
  AssistantTeam(
      key: 'lens',
      arabicName: 'لانس',
      aliases: ['لانس', 'lens', 'rc lens'],
      leagueKey: 'ligue1'),
  AssistantTeam(
      key: 'strasbourg',
      arabicName: 'ستراسبورغ',
      aliases: ['ستراسبورغ', 'strasbourg', 'rc strasbourg'],
      leagueKey: 'ligue1'),
  AssistantTeam(
      key: 'nantes',
      arabicName: 'نانت',
      aliases: ['نانت', 'nantes'],
      leagueKey: 'ligue1'),
  AssistantTeam(
      key: 'toulouse',
      arabicName: 'تولوز',
      aliases: ['تولوز', 'toulouse'],
      leagueKey: 'ligue1'),
  AssistantTeam(
      key: 'brest',
      arabicName: 'بريست',
      aliases: ['بريست', 'brest', 'stade brestois'],
      leagueKey: 'ligue1'),
  AssistantTeam(
      key: 'auxerre',
      arabicName: 'أوكسير',
      aliases: ['اوكسير', 'auxerre'],
      leagueKey: 'ligue1'),
  AssistantTeam(
      key: 'angers',
      arabicName: 'أنجيه',
      aliases: ['انجيه', 'angers'],
      leagueKey: 'ligue1'),
  AssistantTeam(
      key: 'le havre',
      arabicName: 'لو هافر',
      aliases: ['لو هافر', 'le havre', 'لوهافر'],
      leagueKey: 'ligue1'),
  AssistantTeam(
      key: 'lorient',
      arabicName: 'لوريان',
      aliases: ['لوريان', 'lorient'],
      leagueKey: 'ligue1'),
  AssistantTeam(
      key: 'montpellier',
      arabicName: 'مونبلييه',
      aliases: ['مونبلييه', 'montpellier'],
      leagueKey: 'ligue1'),
  AssistantTeam(
      key: 'saint etienne',
      arabicName: 'سانت إتيان',
      aliases: ['سانت اتيان', 'saint etienne', 'as saint-etienne'],
      leagueKey: 'ligue1',
      espnNames: ['as saint-etienne']),
  AssistantTeam(
      key: 'reims',
      arabicName: 'ريمس',
      aliases: ['ريمس', 'reims', 'stade de reims'],
      leagueKey: 'ligue1'),
  AssistantTeam(
      key: 'metz',
      arabicName: 'ميتز',
      aliases: ['ميتز', 'metz'],
      leagueKey: 'ligue1'),
  AssistantTeam(
      key: 'paris fc',
      arabicName: 'باريس إف سي',
      aliases: ['باريس اف سي', 'paris fc'],
      leagueKey: 'ligue1'),
  AssistantTeam(
      key: 'porto',
      arabicName: 'بورتو',
      aliases: ['بورتو', 'porto', 'اف سي بورتو', 'fc porto'],
      leagueKey: 'primeiraliga',
      espnNames: ['fc porto']),
  AssistantTeam(
      key: 'benfica',
      arabicName: 'بنفيكا',
      aliases: ['بنفيكا', 'benfica', 'sl benfica'],
      leagueKey: 'primeiraliga'),
  AssistantTeam(
      key: 'sporting cp',
      arabicName: 'سبورتينغ لشبونة',
      aliases: [
        'سبورتينغ لشبونه',
        'sporting cp',
        'سبورتينغ',
        'سبورتنج لشبونه',
        'sporting lisbon',
        'sporting portugal'
      ],
      leagueKey: 'primeiraliga',
      espnNames: ['sporting lisbon', 'sporting portugal']),
  AssistantTeam(
      key: 'braga',
      arabicName: 'سبورتينغ براغا',
      aliases: ['سبورتينغ براغا', 'braga', 'براغا', 'sporting braga'],
      leagueKey: 'primeiraliga',
      espnNames: ['sporting braga']),
  AssistantTeam(
      key: 'vitoria guimaraes',
      arabicName: 'فيتوريا غيمارايش',
      aliases: ['فيتوريا غيمارايش', 'vitoria guimaraes', 'غيمارايش'],
      leagueKey: 'primeiraliga'),
  AssistantTeam(
      key: 'famalicao',
      arabicName: 'فاماليكاو',
      aliases: ['فاماليكاو', 'famalicao'],
      leagueKey: 'primeiraliga'),
  AssistantTeam(
      key: 'rio ave',
      arabicName: 'ريو آفي',
      aliases: ['ريو افي', 'rio ave'],
      leagueKey: 'primeiraliga'),
  AssistantTeam(
      key: 'arouca',
      arabicName: 'أروكا',
      aliases: ['اروكا', 'arouca'],
      leagueKey: 'primeiraliga'),
  AssistantTeam(
      key: 'gil vicente',
      arabicName: 'جيل فيسنتي',
      aliases: ['جيل فيسنتي', 'gil vicente'],
      leagueKey: 'primeiraliga'),
  AssistantTeam(
      key: 'moreirense',
      arabicName: 'موريرينسي',
      aliases: ['موريرينسي', 'moreirense'],
      leagueKey: 'primeiraliga'),
  AssistantTeam(
      key: 'estoril',
      arabicName: 'إستوريل',
      aliases: ['استوريل', 'estoril'],
      leagueKey: 'primeiraliga'),
  AssistantTeam(
      key: 'casa pia',
      arabicName: 'كاسا بيا',
      aliases: ['كاسا بيا', 'casa pia'],
      leagueKey: 'primeiraliga'),
  AssistantTeam(
      key: 'santa clara',
      arabicName: 'سانتا كلارا',
      aliases: ['سانتا كلارا', 'santa clara'],
      leagueKey: 'primeiraliga'),
  AssistantTeam(
      key: 'nacional',
      arabicName: 'ناسيونال',
      aliases: ['ناسيونال', 'nacional', 'cd nacional'],
      leagueKey: 'primeiraliga'),
  AssistantTeam(
      key: 'estrela amadora',
      arabicName: 'إستريلا أمادورا',
      aliases: ['استريلا امادورا', 'estrela amadora'],
      leagueKey: 'primeiraliga'),
  AssistantTeam(
      key: 'alverca',
      arabicName: 'ألفيركا',
      aliases: ['الفيركا', 'alverca'],
      leagueKey: 'primeiraliga'),
  AssistantTeam(
      key: 'tondela',
      arabicName: 'تونديلا',
      aliases: ['تونديلا', 'tondela'],
      leagueKey: 'primeiraliga'),
  AssistantTeam(
      key: 'boavista',
      arabicName: 'بوافيستا',
      aliases: ['بوافيستا', 'boavista'],
      leagueKey: 'primeiraliga'),
  AssistantTeam(
      key: 'ajax',
      arabicName: 'أياكس',
      aliases: ['اياكس', 'ajax'],
      leagueKey: 'eredivisie'),
  AssistantTeam(
      key: 'psv eindhoven',
      arabicName: 'آيندهوفن',
      aliases: ['ايندهوفن', 'psv eindhoven', 'بي اس في', 'psv'],
      leagueKey: 'eredivisie',
      espnNames: ['psv']),
  AssistantTeam(
      key: 'feyenoord',
      arabicName: 'فينورد',
      aliases: ['فينورد', 'feyenoord', 'فاينورد'],
      leagueKey: 'eredivisie'),
  AssistantTeam(
      key: 'az alkmaar',
      arabicName: 'ألكمار',
      aliases: ['الكمار', 'az alkmaar', 'ايه زد الكمار', 'az'],
      leagueKey: 'eredivisie'),
  AssistantTeam(
      key: 'twente',
      arabicName: 'تفينتي',
      aliases: ['تفينتي', 'twente', 'fc twente'],
      leagueKey: 'eredivisie'),
  AssistantTeam(
      key: 'utrecht',
      arabicName: 'أوتريخت',
      aliases: ['اوتريخت', 'utrecht', 'fc utrecht'],
      leagueKey: 'eredivisie'),
  AssistantTeam(
      key: 'go ahead eagles',
      arabicName: 'غو أهيد إيغلز',
      aliases: ['غو اهيد ايغلز', 'go ahead eagles'],
      leagueKey: 'eredivisie'),
  AssistantTeam(
      key: 'heerenveen',
      arabicName: 'هيرينفين',
      aliases: ['هيرينفين', 'heerenveen'],
      leagueKey: 'eredivisie'),
  AssistantTeam(
      key: 'groningen',
      arabicName: 'غرونينغن',
      aliases: ['غرونينغن', 'groningen'],
      leagueKey: 'eredivisie'),
  AssistantTeam(
      key: 'sparta rotterdam',
      arabicName: 'سبارتا روتردام',
      aliases: ['سبارتا روتردام', 'sparta rotterdam'],
      leagueKey: 'eredivisie'),
  AssistantTeam(
      key: 'nec nijmegen',
      arabicName: 'نيميغن',
      aliases: ['نيميغن', 'nec nijmegen', 'nec'],
      leagueKey: 'eredivisie'),
  AssistantTeam(
      key: 'fortuna sittard',
      arabicName: 'فورتونا سيتارد',
      aliases: ['فورتونا سيتارد', 'fortuna sittard'],
      leagueKey: 'eredivisie'),
  AssistantTeam(
      key: 'zwolle',
      arabicName: 'زفوله',
      aliases: ['زفوله', 'zwolle', 'pec zwolle'],
      leagueKey: 'eredivisie'),
  AssistantTeam(
      key: 'heracles',
      arabicName: 'هيراكليس',
      aliases: ['هيراكليس', 'heracles', 'heracles almelo'],
      leagueKey: 'eredivisie'),
  AssistantTeam(
      key: 'excelsior',
      arabicName: 'إكسلسيور',
      aliases: ['اكسلسيور', 'excelsior'],
      leagueKey: 'eredivisie'),
  AssistantTeam(
      key: 'telstar',
      arabicName: 'تلستار',
      aliases: ['تلستار', 'telstar'],
      leagueKey: 'eredivisie'),
  AssistantTeam(
      key: 'volendam',
      arabicName: 'فولندام',
      aliases: ['فولندام', 'volendam'],
      leagueKey: 'eredivisie'),
  AssistantTeam(
      key: 'nac breda',
      arabicName: 'ناك بريدا',
      aliases: ['ناك بريدا', 'nac breda', 'بريدا'],
      leagueKey: 'eredivisie'),
  AssistantTeam(
      key: 'al-hilal',
      arabicName: 'الهلال',
      aliases: ['الهلال', 'al-hilal', 'الهلال السعودي', 'الزعيم', 'al hilal'],
      leagueKey: 'roshnleague',
      espnNames: ['al hilal']),
  AssistantTeam(
      key: 'al-nassr',
      arabicName: 'النصر',
      aliases: ['النصر', 'al-nassr', 'النصر السعودي', 'العالمي', 'al nassr'],
      leagueKey: 'roshnleague',
      espnNames: ['al nassr']),
  AssistantTeam(
      key: 'al-ittihad',
      arabicName: 'الاتحاد',
      aliases: [
        'الاتحاد',
        'al-ittihad',
        'اتحاد جده',
        'الاتحاد السعودي',
        'العميد',
        'al ittihad'
      ],
      leagueKey: 'roshnleague',
      espnNames: ['al ittihad']),
  AssistantTeam(
      key: 'al-ahli',
      arabicName: 'الأهلي',
      aliases: [
        'الاهلي',
        'al-ahli',
        'الاهلي السعودي',
        'اهلي جده',
        'الراقي',
        'al ahli',
        'al-ahli saudi'
      ],
      leagueKey: 'roshnleague',
      espnNames: ['al ahli', 'al-ahli saudi']),
  AssistantTeam(
      key: 'al-shabab',
      arabicName: 'الشباب',
      aliases: ['الشباب', 'al-shabab', 'الشباب السعودي', 'al shabab'],
      leagueKey: 'roshnleague',
      espnNames: ['al shabab']),
  AssistantTeam(
      key: 'al-qadsiah',
      arabicName: 'القادسية',
      aliases: ['القادسيه', 'al-qadsiah', 'القادسيه السعودي', 'al qadsiah'],
      leagueKey: 'roshnleague',
      espnNames: ['al qadsiah']),
  AssistantTeam(
      key: 'al-ettifaq',
      arabicName: 'الاتفاق',
      aliases: ['الاتفاق', 'al-ettifaq', 'الاتفاق السعودي', 'al ettifaq'],
      leagueKey: 'roshnleague',
      espnNames: ['al ettifaq']),
  AssistantTeam(
      key: 'al-taawoun',
      arabicName: 'التعاون',
      aliases: ['التعاون', 'al-taawoun', 'التعاون السعودي', 'al taawoun'],
      leagueKey: 'roshnleague',
      espnNames: ['al taawoun']),
  AssistantTeam(
      key: 'al-fateh',
      arabicName: 'الفتح',
      aliases: ['الفتح', 'al-fateh', 'الفتح السعودي', 'al fateh'],
      leagueKey: 'roshnleague',
      espnNames: ['al fateh']),
  AssistantTeam(
      key: 'al-fayha',
      arabicName: 'الفيحاء',
      aliases: ['الفيحاء', 'al-fayha', 'al fayha'],
      leagueKey: 'roshnleague',
      espnNames: ['al fayha']),
  AssistantTeam(
      key: 'al-khaleej',
      arabicName: 'الخليج',
      aliases: ['الخليج', 'al-khaleej', 'الخليج السعودي', 'al khaleej'],
      leagueKey: 'roshnleague',
      espnNames: ['al khaleej']),
  AssistantTeam(
      key: 'al-riyadh',
      arabicName: 'الرياض',
      aliases: ['al-riyadh', 'نادي الرياض', 'الرياض السعودي', 'al riyadh'],
      leagueKey: 'roshnleague',
      espnNames: ['al riyadh']),
  AssistantTeam(
      key: 'al-okhdood',
      arabicName: 'الأخدود',
      aliases: ['الاخدود', 'al-okhdood', 'al okhdood'],
      leagueKey: 'roshnleague',
      espnNames: ['al okhdood']),
  AssistantTeam(
      key: 'damac',
      arabicName: 'ضمك',
      aliases: ['ضمك', 'damac'],
      leagueKey: 'roshnleague'),
  AssistantTeam(
      key: 'al-raed',
      arabicName: 'الرائد',
      aliases: ['الرايد', 'al-raed', 'al raed'],
      leagueKey: 'roshnleague',
      espnNames: ['al raed']),
  AssistantTeam(
      key: 'al-wehda',
      arabicName: 'الوحدة',
      aliases: [
        'الوحده',
        'al-wehda',
        'الوحده السعودي',
        'نادي الوحده',
        'al wehda'
      ],
      leagueKey: 'roshnleague',
      espnNames: ['al wehda']),
  AssistantTeam(
      key: 'al-orobah',
      arabicName: 'العروبة',
      aliases: ['العروبه', 'al-orobah', 'العروبه السعودي', 'al orobah'],
      leagueKey: 'roshnleague',
      espnNames: ['al orobah']),
  AssistantTeam(
      key: 'neom',
      arabicName: 'نيوم',
      aliases: ['نيوم', 'neom', 'neom sc'],
      leagueKey: 'roshnleague'),
  AssistantTeam(
      key: 'al-hazem',
      arabicName: 'الحزم',
      aliases: ['الحزم', 'al-hazem', 'al hazem'],
      leagueKey: 'roshnleague',
      espnNames: ['al hazem']),
  AssistantTeam(
      key: 'al-najma',
      arabicName: 'النجمة',
      aliases: ['النجمه', 'al-najma', 'النجمه السعودي', 'al najma'],
      leagueKey: 'roshnleague',
      espnNames: ['al najma']),
  AssistantTeam(
      key: 'al-kholood',
      arabicName: 'الخلود',
      aliases: ['الخلود', 'al-kholood', 'al kholood'],
      leagueKey: 'roshnleague',
      espnNames: ['al kholood']),
  AssistantTeam(
      key: 'al-zawraa',
      arabicName: 'الزوراء',
      aliases: ['الزوراء', 'al-zawraa', 'النوارس', 'al zawraa'],
      leagueKey: 'iraqleague',
      espnNames: ['al zawraa']),
  AssistantTeam(
      key: 'al-quwa al-jawiya',
      arabicName: 'القوة الجوية',
      aliases: [
        'القوه الجويه',
        'al-quwa al-jawiya',
        'الجويه',
        'الصقور',
        'al quwa al jawiya'
      ],
      leagueKey: 'iraqleague',
      espnNames: ['al quwa al jawiya']),
  AssistantTeam(
      key: 'al-shorta',
      arabicName: 'الشرطة',
      aliases: ['الشرطه', 'al-shorta', 'القيثاره', 'al shorta'],
      leagueKey: 'iraqleague',
      espnNames: ['al shorta']),
  AssistantTeam(
      key: 'al-talaba',
      arabicName: 'الطلبة',
      aliases: ['الطلبه', 'al-talaba', 'الانيق', 'al talaba'],
      leagueKey: 'iraqleague',
      espnNames: ['al talaba']),
  AssistantTeam(
      key: 'zakho',
      arabicName: 'زاخو',
      aliases: ['زاخو', 'zakho'],
      leagueKey: 'iraqleague'),
  AssistantTeam(
      key: 'erbil',
      arabicName: 'أربيل',
      aliases: ['اربيل', 'erbil', 'erbil sc'],
      leagueKey: 'iraqleague'),
  AssistantTeam(
      key: 'duhok',
      arabicName: 'دهوك',
      aliases: ['دهوك', 'duhok'],
      leagueKey: 'iraqleague'),
  AssistantTeam(
      key: 'al-najaf',
      arabicName: 'النجف',
      aliases: ['النجف', 'al-najaf', 'al najaf'],
      leagueKey: 'iraqleague',
      espnNames: ['al najaf']),
  AssistantTeam(
      key: 'karbala',
      arabicName: 'كربلاء',
      aliases: ['كربلاء', 'karbala'],
      leagueKey: 'iraqleague'),
  AssistantTeam(
      key: 'al-mina',
      arabicName: 'الميناء',
      aliases: ['الميناء', 'al-mina', 'al mina'],
      leagueKey: 'iraqleague',
      espnNames: ['al mina']),
  AssistantTeam(
      key: 'naft al-wasat',
      arabicName: 'نفط الوسط',
      aliases: ['نفط الوسط', 'naft al-wasat'],
      leagueKey: 'iraqleague'),
  AssistantTeam(
      key: 'al-kahrabaa',
      arabicName: 'الكهرباء',
      aliases: ['الكهرباء', 'al-kahrabaa', 'al kahrabaa'],
      leagueKey: 'iraqleague',
      espnNames: ['al kahrabaa']),
  AssistantTeam(
      key: 'al-hudood',
      arabicName: 'الحدود',
      aliases: ['الحدود', 'al-hudood', 'al hudood'],
      leagueKey: 'iraqleague',
      espnNames: ['al hudood']),
  AssistantTeam(
      key: 'newroz',
      arabicName: 'نوروز',
      aliases: ['نوروز', 'newroz'],
      leagueKey: 'iraqleague'),
  AssistantTeam(
      key: 'al-karma',
      arabicName: 'الكرمة',
      aliases: ['الكرمه', 'al-karma', 'al karma'],
      leagueKey: 'iraqleague',
      espnNames: ['al karma']),
  AssistantTeam(
      key: 'diyala',
      arabicName: 'ديالى',
      aliases: ['ديالي', 'diyala'],
      leagueKey: 'iraqleague'),
  AssistantTeam(
      key: 'al-mosul',
      arabicName: 'الموصل',
      aliases: ['الموصل', 'al-mosul', 'al mosul'],
      leagueKey: 'iraqleague',
      espnNames: ['al mosul']),
  AssistantTeam(
      key: 'amanat baghdad',
      arabicName: 'أمانة بغداد',
      aliases: ['امانه بغداد', 'amanat baghdad'],
      leagueKey: 'iraqleague'),
  AssistantTeam(
      key: 'al-naft',
      arabicName: 'النفط',
      aliases: ['النفط', 'al-naft', 'al naft'],
      leagueKey: 'iraqleague',
      espnNames: ['al naft']),
  AssistantTeam(
      key: 'al-qasim',
      arabicName: 'القاسم',
      aliases: ['القاسم', 'al-qasim', 'al qasim'],
      leagueKey: 'iraqleague',
      espnNames: ['al qasim']),
  AssistantTeam(
      key: 'celtic', arabicName: 'سلتيك', aliases: ['سلتيك', 'celtic']),
  AssistantTeam(
      key: 'rangers', arabicName: 'رينجرز', aliases: ['رينجرز', 'rangers']),
  AssistantTeam(
      key: 'galatasaray',
      arabicName: 'غلطة سراي',
      aliases: ['غلطه سراي', 'galatasaray', 'جالاتا سراي', 'غلطه سراي التركي']),
  AssistantTeam(
      key: 'fenerbahce',
      arabicName: 'فنربخشة',
      aliases: ['فنربخشه', 'fenerbahce', 'فنربخشه التركي']),
  AssistantTeam(
      key: 'besiktas', arabicName: 'بشكتاش', aliases: ['بشكتاش', 'besiktas']),
  AssistantTeam(
      key: 'trabzonspor',
      arabicName: 'طرابزون سبور',
      aliases: ['طرابزون سبور', 'trabzonspor']),
  AssistantTeam(
      key: 'shakhtar donetsk',
      arabicName: 'شاختار دونيتسك',
      aliases: ['شاختار دونيتسك', 'shakhtar donetsk', 'شاختار']),
  AssistantTeam(
      key: 'dynamo kyiv',
      arabicName: 'دينامو كييف',
      aliases: ['دينامو كييف', 'dynamo kyiv']),
  AssistantTeam(
      key: 'club brugge',
      arabicName: 'كلوب بروج',
      aliases: ['كلوب بروج', 'club brugge', 'بروج']),
  AssistantTeam(
      key: 'anderlecht',
      arabicName: 'أندرلخت',
      aliases: ['اندرلخت', 'anderlecht']),
  AssistantTeam(
      key: 'olympiacos',
      arabicName: 'أولمبياكوس',
      aliases: ['اولمبياكوس', 'olympiacos']),
  AssistantTeam(
      key: 'panathinaikos',
      arabicName: 'باناثينايكوس',
      aliases: ['باناثينايكوس', 'panathinaikos']),
  AssistantTeam(
      key: 'red bull salzburg',
      arabicName: 'ريد بول سالزبورغ',
      aliases: [
        'ريد بول سالزبورغ',
        'red bull salzburg',
        'سالزبورغ',
        'salzburg'
      ]),
  AssistantTeam(
      key: 'slavia prague',
      arabicName: 'سلافيا براغ',
      aliases: ['سلافيا براغ', 'slavia prague']),
  AssistantTeam(
      key: 'sparta prague',
      arabicName: 'سبارتا براغ',
      aliases: ['سبارتا براغ', 'sparta prague']),
  AssistantTeam(
      key: 'young boys',
      arabicName: 'يونغ بويز',
      aliases: ['يونغ بويز', 'young boys']),
  AssistantTeam(key: 'red star belgrade', arabicName: 'النجم الأحمر', aliases: [
    'النجم الاحمر',
    'red star belgrade',
    'النجم الاحمر بلغراد',
    'crvena zvezda'
  ]),
  AssistantTeam(
      key: 'copenhagen',
      arabicName: 'كوبنهاغن',
      aliases: ['كوبنهاغن', 'copenhagen', 'fc copenhagen']),
  AssistantTeam(
      key: 'bodo glimt',
      arabicName: 'بودو غليمت',
      aliases: ['بودو غليمت', 'bodo glimt']),
  AssistantTeam(
      key: 'malmo', arabicName: 'مالمو', aliases: ['مالمو', 'malmo', 'malmö']),
  AssistantTeam(
      key: 'al ain',
      arabicName: 'العين',
      aliases: ['العين', 'al ain', 'العين الاماراتي', 'al-ain']),
  AssistantTeam(
      key: 'al sadd',
      arabicName: 'السد',
      aliases: ['السد', 'al sadd', 'السد القطري', 'al-sadd']),
  AssistantTeam(
      key: 'al duhail', arabicName: 'الدحيل', aliases: ['الدحيل', 'al duhail']),
  AssistantTeam(
      key: 'al rayyan',
      arabicName: 'الريان',
      aliases: ['الريان', 'al rayyan', 'الريان القطري']),
  AssistantTeam(
      key: 'inter miami',
      arabicName: 'إنتر ميامي',
      aliases: ['انتر ميامي', 'inter miami']),
  AssistantTeam(
      key: 'zamalek',
      arabicName: 'الزمالك',
      aliases: ['الزمالك', 'zamalek', 'الزمالك المصري']),
  AssistantTeam(
      key: 'esperance tunis',
      arabicName: 'الترجي',
      aliases: ['الترجي', 'esperance tunis', 'الترجي التونسي', 'esperance']),
  AssistantTeam(
      key: 'wydad',
      arabicName: 'الوداد',
      aliases: ['الوداد', 'wydad', 'الوداد المغربي', 'wydad casablanca']),
  AssistantTeam(
      key: 'raja casablanca',
      arabicName: 'الرجاء',
      aliases: ['الرجاء', 'raja casablanca', 'الرجاء المغربي', 'raja']),
  AssistantTeam(
      key: 'al wehdat',
      arabicName: 'الوحدات',
      aliases: ['الوحدات', 'al wehdat', 'الوحدات الاردني']),
  AssistantTeam(
      key: 'persepolis',
      arabicName: 'برسبوليس',
      aliases: ['برسبوليس', 'persepolis']),
  AssistantTeam(
      key: 'esteghlal',
      arabicName: 'استقلال طهران',
      aliases: ['استقلال طهران', 'esteghlal', 'الاستقلال الايراني']),
  AssistantTeam(
      key: 'iraq',
      arabicName: 'العراق',
      aliases: ['العراق', 'iraq', 'منتخب العراق', 'اسود الرافدين'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'argentina',
      arabicName: 'الأرجنتين',
      aliases: ['الارجنتين', 'argentina', 'منتخب الارجنتين', 'التانغو'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'france',
      arabicName: 'فرنسا',
      aliases: ['فرنسا', 'france', 'منتخب فرنسا', 'الديوك'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'england',
      arabicName: 'إنجلترا',
      aliases: [
        'انجلترا',
        'england',
        'منتخب انجلترا',
        'انكلترا',
        'الاسود الثلاثه'
      ],
      isNationalTeam: true),
  AssistantTeam(
      key: 'spain',
      arabicName: 'إسبانيا',
      aliases: ['اسبانيا', 'spain', 'منتخب اسبانيا', 'الماتادور'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'germany',
      arabicName: 'ألمانيا',
      aliases: ['المانيا', 'germany', 'منتخب المانيا', 'المانشافت'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'italy',
      arabicName: 'إيطاليا',
      aliases: ['ايطاليا', 'italy', 'منتخب ايطاليا', 'الاتزوري'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'portugal',
      arabicName: 'البرتغال',
      aliases: ['البرتغال', 'portugal', 'منتخب البرتغال'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'netherlands',
      arabicName: 'هولندا',
      aliases: ['هولندا', 'netherlands', 'منتخب هولندا', 'الطواحين', 'holland'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'belgium',
      arabicName: 'بلجيكا',
      aliases: ['بلجيكا', 'belgium', 'منتخب بلجيكا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'croatia',
      arabicName: 'كرواتيا',
      aliases: ['كرواتيا', 'croatia', 'منتخب كرواتيا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'brazil',
      arabicName: 'البرازيل',
      aliases: ['البرازيل', 'brazil', 'منتخب البرازيل', 'السامبا', 'السيليساو'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'uruguay',
      arabicName: 'أوروغواي',
      aliases: ['اوروغواي', 'uruguay', 'منتخب اوروغواي', 'اوروجواي'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'morocco',
      arabicName: 'المغرب',
      aliases: ['المغرب', 'morocco', 'منتخب المغرب', 'اسود الاطلس'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'egypt',
      arabicName: 'مصر',
      aliases: ['مصر', 'egypt', 'منتخب مصر', 'الفراعنه'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'saudi arabia',
      arabicName: 'السعودية',
      aliases: ['السعوديه', 'saudi arabia', 'منتخب السعوديه', 'الاخضر السعودي'],
      espnNames: ['saudi arabia'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'qatar',
      arabicName: 'قطر',
      aliases: ['قطر', 'qatar', 'منتخب قطر', 'العنابي'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'japan',
      arabicName: 'اليابان',
      aliases: ['اليابان', 'japan', 'منتخب اليابان', 'الساموراي'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'south korea',
      arabicName: 'كوريا الجنوبية',
      aliases: [
        'كوريا الجنوبيه',
        'south korea',
        'منتخب كوريا الجنوبيه',
        'كوريا'
      ],
      espnNames: ['korea republic'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'usa',
      arabicName: 'أمريكا',
      aliases: [
        'امريكا',
        'usa',
        'منتخب امريكا',
        'الولايات المتحده',
        'united states'
      ],
      espnNames: ['united states'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'mexico',
      arabicName: 'المكسيك',
      aliases: ['المكسيك', 'mexico', 'منتخب المكسيك'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'senegal',
      arabicName: 'السنغال',
      aliases: ['السنغال', 'senegal', 'منتخب السنغال'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'nigeria',
      arabicName: 'نيجيريا',
      aliases: ['نيجيريا', 'nigeria', 'منتخب نيجيريا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'cameroon',
      arabicName: 'الكاميرون',
      aliases: ['الكاميرون', 'cameroon', 'منتخب الكاميرون'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'algeria',
      arabicName: 'الجزائر',
      aliases: ['الجزاير', 'algeria', 'منتخب الجزاير', 'الخضر'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'tunisia',
      arabicName: 'تونس',
      aliases: ['تونس', 'tunisia', 'منتخب تونس', 'نسور قرطاج'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'jordan',
      arabicName: 'الأردن',
      aliases: ['الاردن', 'jordan', 'منتخب الاردن', 'النشامي'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'uae',
      arabicName: 'الإمارات',
      aliases: [
        'الامارات',
        'uae',
        'منتخب الامارات',
        'الابيض الاماراتي',
        'united arab emirates'
      ],
      espnNames: ['united arab emirates'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'kuwait',
      arabicName: 'الكويت',
      aliases: ['الكويت', 'kuwait', 'منتخب الكويت', 'الازرق الكويتي'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'oman',
      arabicName: 'عمان',
      aliases: ['عمان', 'oman', 'منتخب عمان', 'سلطنه عمان'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'bahrain',
      arabicName: 'البحرين',
      aliases: ['البحرين', 'bahrain', 'منتخب البحرين'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'syria',
      arabicName: 'سوريا',
      aliases: ['سوريا', 'syria', 'منتخب سوريا', 'نسور قاسيون'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'lebanon',
      arabicName: 'لبنان',
      aliases: ['لبنان', 'lebanon', 'منتخب لبنان'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'palestine',
      arabicName: 'فلسطين',
      aliases: ['فلسطين', 'palestine', 'منتخب فلسطين'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'iran',
      arabicName: 'إيران',
      aliases: ['ايران', 'iran', 'منتخب ايران'],
      espnNames: ['ir iran'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'australia',
      arabicName: 'أستراليا',
      aliases: ['استراليا', 'australia', 'منتخب استراليا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'denmark',
      arabicName: 'الدنمارك',
      aliases: ['الدنمارك', 'denmark', 'منتخب الدنمارك'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'sweden',
      arabicName: 'السويد',
      aliases: ['السويد', 'sweden', 'منتخب السويد'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'norway',
      arabicName: 'النرويج',
      aliases: ['النرويج', 'norway', 'منتخب النرويج'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'poland',
      arabicName: 'بولندا',
      aliases: ['بولندا', 'poland', 'منتخب بولندا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'austria',
      arabicName: 'النمسا',
      aliases: ['النمسا', 'austria', 'منتخب النمسا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'switzerland',
      arabicName: 'سويسرا',
      aliases: ['سويسرا', 'switzerland', 'منتخب سويسرا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'turkey',
      arabicName: 'تركيا',
      aliases: ['تركيا', 'turkey', 'منتخب تركيا', 'turkiye'],
      espnNames: ['türkiye'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'ukraine',
      arabicName: 'أوكرانيا',
      aliases: ['اوكرانيا', 'ukraine', 'منتخب اوكرانيا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'serbia',
      arabicName: 'صربيا',
      aliases: ['صربيا', 'serbia', 'منتخب صربيا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'scotland',
      arabicName: 'اسكتلندا',
      aliases: ['اسكتلندا', 'scotland', 'منتخب اسكتلندا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'wales',
      arabicName: 'ويلز',
      aliases: ['ويلز', 'wales', 'منتخب ويلز'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'ireland',
      arabicName: 'أيرلندا',
      aliases: ['ايرلندا', 'ireland', 'منتخب ايرلندا'],
      espnNames: ['republic of ireland'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'greece',
      arabicName: 'اليونان',
      aliases: ['اليونان', 'greece', 'منتخب اليونان'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'czechia',
      arabicName: 'التشيك',
      aliases: ['التشيك', 'czechia', 'منتخب التشيك', 'czech republic'],
      espnNames: ['czech republic'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'hungary',
      arabicName: 'المجر',
      aliases: ['المجر', 'hungary', 'منتخب المجر'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'romania',
      arabicName: 'رومانيا',
      aliases: ['رومانيا', 'romania', 'منتخب رومانيا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'bulgaria',
      arabicName: 'بلغاريا',
      aliases: ['بلغاريا', 'bulgaria', 'منتخب بلغاريا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'slovakia',
      arabicName: 'سلوفاكيا',
      aliases: ['سلوفاكيا', 'slovakia', 'منتخب سلوفاكيا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'slovenia',
      arabicName: 'سلوفينيا',
      aliases: ['سلوفينيا', 'slovenia', 'منتخب سلوفينيا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'albania',
      arabicName: 'ألبانيا',
      aliases: ['البانيا', 'albania', 'منتخب البانيا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'georgia',
      arabicName: 'جورجيا',
      aliases: ['جورجيا', 'georgia', 'منتخب جورجيا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'iceland',
      arabicName: 'آيسلندا',
      aliases: ['ايسلندا', 'iceland', 'منتخب ايسلندا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'finland',
      arabicName: 'فنلندا',
      aliases: ['فنلندا', 'finland', 'منتخب فنلندا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'new zealand',
      arabicName: 'نيوزيلندا',
      aliases: ['نيوزيلندا', 'new zealand', 'منتخب نيوزيلندا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'canada',
      arabicName: 'كندا',
      aliases: ['كندا', 'canada', 'منتخب كندا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'chile',
      arabicName: 'تشيلي',
      aliases: ['تشيلي', 'chile', 'منتخب تشيلي'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'colombia',
      arabicName: 'كولومبيا',
      aliases: ['كولومبيا', 'colombia', 'منتخب كولومبيا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'peru',
      arabicName: 'بيرو',
      aliases: ['بيرو', 'peru', 'منتخب بيرو'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'ecuador',
      arabicName: 'الإكوادور',
      aliases: ['الاكوادور', 'ecuador', 'منتخب الاكوادور'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'paraguay',
      arabicName: 'باراغواي',
      aliases: ['باراغواي', 'paraguay', 'منتخب باراغواي', 'باراجواي'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'venezuela',
      arabicName: 'فنزويلا',
      aliases: ['فنزويلا', 'venezuela', 'منتخب فنزويلا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'ghana',
      arabicName: 'غانا',
      aliases: ['غانا', 'ghana', 'منتخب غانا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'mali',
      arabicName: 'مالي',
      aliases: ['مالي', 'mali', 'منتخب مالي'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'ivory coast',
      arabicName: 'ساحل العاج',
      aliases: [
        'ساحل العاج',
        'ivory coast',
        'منتخب ساحل العاج',
        'cote divoire'
      ],
      espnNames: ['cote d\'ivoire'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'south africa',
      arabicName: 'جنوب أفريقيا',
      aliases: ['جنوب افريقيا', 'south africa', 'منتخب جنوب افريقيا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'angola',
      arabicName: 'أنغولا',
      aliases: ['انغولا', 'angola', 'منتخب انغولا', 'انجولا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'zambia',
      arabicName: 'زامبيا',
      aliases: ['زامبيا', 'zambia', 'منتخب زامبيا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'sudan',
      arabicName: 'السودان',
      aliases: ['السودان', 'sudan', 'منتخب السودان'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'libya',
      arabicName: 'ليبيا',
      aliases: ['ليبيا', 'libya', 'منتخب ليبيا'],
      isNationalTeam: true),
  AssistantTeam(
      key: 'yemen',
      arabicName: 'اليمن',
      aliases: ['اليمن', 'yemen', 'منتخب اليمن'],
      isNationalTeam: true),
];
