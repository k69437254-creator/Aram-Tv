/// تصنيف قصد حقيقي لرسائل مساعد Aram.
///
/// الفكرة المركزية: «اين اجد قناة ريال مدريد القادمة» قصدها مباراة
/// ريال مدريد القادمة وقناتها الناقلة، لا بحث عن قناة اسمها «ريال مدريد».
/// المصنّف محلي حتمي قوي (إشارات + فريق + سياق متابعة)، ويُستعان بـ
/// Gemini في الخدمة فقط عند الغموض الحقيقي، والحقائق دائماً من التطبيق.
///
/// المدخل متوقَّع مطبَّعاً (أحرف صغيرة، ة→ه، همزات موحدة، بلا ترقيم)
/// كما تنتجه خدمة المساعد؛ الأسماء المستعارة هنا بصيغتها المطبَّعة.
enum AssistantIntent {
  /// مباراة قادمة لفريق وقناتها الناقلة.
  nextMatch,

  /// نتيجة مباراة (انتهت أو مباشرة).
  matchResult,

  /// إحصائيات: ترتيب/نقاط فريق أو إحصائيات مباراة.
  statistics,

  /// بحث عن قناة باسمها.
  channel,

  /// فيلم/مسلسل/أنمي/حلقة.
  cinema,

  /// ترشيح فيلم/مسلسل/أنمي من المكتبة («رشح لي فلم»، «شنو أشاهد؟»).
  recommend,

  /// أخبار كرة القدم.
  news,

  /// طلب صورة/بطاقة مصممة.
  image,

  /// قسم من أقسام التطبيق.
  section,

  /// شرح قصة/تفاصيل عمل سينمائي (غالباً متابعة لعمل ذُكر قبل قليل).
  workStory,

  /// سؤال عن التطبيق نفسه: تلفاز/تفعيل/تنزيلات/إعدادات/المطوّر...
  appQuestion,

  /// محادثة عامة.
  chat,
}

/// فريق معروف: مفتاح بحث إنجليزي يطابق أسماء الجدول/ESPN، واسم عربي
/// للعرض، ودوريه الأساسي (مفتاح جدول الترتيب) إن عُرف.
class AssistantTeam {
  const AssistantTeam({
    required this.key,
    required this.arabicName,
    required this.aliases,
    this.leagueKey,
    this.espnNames = const <String>[],
  });

  /// جزء من الاسم الإنجليزي كما يظهر في جدول المباريات (أحرف صغيرة).
  final String key;
  final String arabicName;

  /// صيغ مطبَّعة (عربية وإنجليزية) تدل على الفريق في كلام المستخدم.
  final List<String> aliases;

  /// مفتاح الدوري في LeagueStandingsService (laliga/premierleague/...).
  final String? leagueKey;

  /// أسماء بديلة كما تسميه ESPN/جدول الترتيب إن اختلفت عن [key].
  final List<String> espnNames;

  bool matchesEnglishName(String name) {
    final lower = name.toLowerCase();
    if (lower.contains(key)) return true;
    return espnNames.any((n) => lower.contains(n.toLowerCase()));
  }
}

class AssistantIntentResult {
  const AssistantIntentResult({
    required this.intent,
    this.team,
    this.leagueKey,
    this.confident = true,
    this.ambiguous = false,
    this.fromContext = false,
  });

  final AssistantIntent intent;
  final AssistantTeam? team;

  /// دوري مذكور صراحة («ترتيب الدوري الإسباني») بمفتاح جدول الترتيب.
  final String? leagueKey;

  /// إشارة صريحة وجدت؛ إن كانت false فهذا تخمين سياقي/افتراضي.
  final bool confident;

  /// غموض حقيقي يستحق تصنيف Gemini إن توفرت مفاتيحه.
  final bool ambiguous;

  /// الفريق جاء من سياق المحادثة لا من الرسالة نفسها.
  final bool fromContext;
}

class AssistantIntentClassifier {
  const AssistantIntentClassifier();

  static const List<AssistantTeam> teams = <AssistantTeam>[
    AssistantTeam(
      key: 'real madrid',
      arabicName: 'ريال مدريد',
      aliases: ['ريال مدريد', 'الملكي', 'الريال', 'real madrid', 'madrid'],
      leagueKey: 'laliga',
    ),
    AssistantTeam(
      key: 'barcelona',
      arabicName: 'برشلونة',
      aliases: ['برشلونه', 'البرشا', 'برشا', 'البارسا', 'barcelona', 'barca'],
      leagueKey: 'laliga',
    ),
    AssistantTeam(
      key: 'atlético madrid',
      arabicName: 'أتلتيكو مدريد',
      aliases: ['اتلتيكو مدريد', 'اتلتيكو', 'atletico'],
      leagueKey: 'laliga',
      espnNames: ['atletico madrid', 'atlético de madrid'],
    ),
    AssistantTeam(
      key: 'manchester city',
      arabicName: 'مانشستر سيتي',
      aliases: ['مانشستر سيتي', 'السيتي', 'manchester city', 'man city'],
      leagueKey: 'premierleague',
    ),
    AssistantTeam(
      key: 'manchester united',
      arabicName: 'مانشستر يونايتد',
      aliases: [
        'مانشستر يونايتد',
        'اليونايتد',
        'الشياطين الحمر',
        'manchester united',
        'man utd'
      ],
      leagueKey: 'premierleague',
    ),
    AssistantTeam(
      key: 'liverpool',
      arabicName: 'ليفربول',
      aliases: ['ليفربول', 'الريدز', 'liverpool'],
      leagueKey: 'premierleague',
    ),
    AssistantTeam(
      key: 'arsenal',
      arabicName: 'أرسنال',
      aliases: ['ارسنال', 'الغانرز', 'المدفعجيه', 'arsenal'],
      leagueKey: 'premierleague',
    ),
    AssistantTeam(
      key: 'chelsea',
      arabicName: 'تشيلسي',
      aliases: ['تشيلسي', 'البلوز', 'chelsea'],
      leagueKey: 'premierleague',
    ),
    AssistantTeam(
      key: 'tottenham',
      arabicName: 'توتنهام',
      aliases: ['توتنهام', 'tottenham', 'spurs'],
      leagueKey: 'premierleague',
    ),
    AssistantTeam(
      key: 'bayern',
      arabicName: 'بايرن ميونخ',
      aliases: ['بايرن ميونخ', 'بايرن', 'البافاري', 'bayern'],
      leagueKey: 'bundesliga',
      espnNames: ['bayern munich'],
    ),
    AssistantTeam(
      key: 'dortmund',
      arabicName: 'بوروسيا دورتموند',
      aliases: ['دورتموند', 'dortmund'],
      leagueKey: 'bundesliga',
      espnNames: ['borussia dortmund'],
    ),
    AssistantTeam(
      key: 'paris saint',
      arabicName: 'باريس سان جيرمان',
      aliases: ['باريس سان جيرمان', 'باريس', 'psg', 'paris saint'],
      leagueKey: 'ligue1',
      espnNames: ['paris saint-germain'],
    ),
    AssistantTeam(
      key: 'inter',
      arabicName: 'إنتر ميلان',
      aliases: ['انتر ميلان', 'انتر', 'النيراتزوري', 'inter'],
      leagueKey: 'seriea',
      espnNames: ['internazionale'],
    ),
    AssistantTeam(
      key: 'milan',
      arabicName: 'ميلان',
      aliases: ['ميلان', 'الروسونيري', 'ac milan', 'milan'],
      leagueKey: 'seriea',
    ),
    AssistantTeam(
      key: 'juventus',
      arabicName: 'يوفنتوس',
      aliases: ['يوفنتوس', 'اليوفي', 'البيانكونيري', 'juventus'],
      leagueKey: 'seriea',
    ),
    AssistantTeam(
      key: 'napoli',
      arabicName: 'نابولي',
      aliases: ['نابولي', 'napoli'],
      leagueKey: 'seriea',
    ),
    AssistantTeam(
      key: 'porto',
      arabicName: 'بورتو',
      aliases: ['بورتو', 'porto'],
      leagueKey: 'primeiraliga',
      espnNames: ['fc porto'],
    ),
    AssistantTeam(
      key: 'benfica',
      arabicName: 'بنفيكا',
      aliases: ['بنفيكا', 'benfica'],
      leagueKey: 'primeiraliga',
    ),
    AssistantTeam(
      key: 'ajax',
      arabicName: 'أياكس',
      aliases: ['اياكس', 'ajax'],
      leagueKey: 'eredivisie',
    ),
    AssistantTeam(
      key: 'al-hilal',
      arabicName: 'الهلال',
      aliases: ['الهلال', 'al hilal', 'al-hilal'],
      leagueKey: 'roshnleague',
      espnNames: ['al hilal'],
    ),
    AssistantTeam(
      key: 'al-nassr',
      arabicName: 'النصر',
      aliases: ['النصر', 'al nassr', 'al-nassr'],
      leagueKey: 'roshnleague',
      espnNames: ['al nassr'],
    ),
    AssistantTeam(
      key: 'iraq',
      arabicName: 'العراق',
      aliases: ['منتخب العراق', 'العراق', 'iraq'],
      leagueKey: 'iraqleague',
    ),
  ];

  /// دوريات مذكورة بالعربية → مفتاح جدول الترتيب.
  static const Map<String, String> leagueAliases = <String, String>{
    'الدوري الاسباني': 'laliga',
    'الليغا': 'laliga',
    'laliga': 'laliga',
    'الدوري الانجليزي': 'premierleague',
    'البريميرليغ': 'premierleague',
    'premier league': 'premierleague',
    'الدوري الالماني': 'bundesliga',
    'البوندسليغا': 'bundesliga',
    'bundesliga': 'bundesliga',
    'الدوري الايطالي': 'seriea',
    'الكالتشيو': 'seriea',
    'serie a': 'seriea',
    'الدوري الفرنسي': 'ligue1',
    'ligue 1': 'ligue1',
    'الدوري البرتغالي': 'primeiraliga',
    'الدوري الهولندي': 'eredivisie',
    'دوري روشن': 'roshnleague',
    'الدوري السعودي': 'roshnleague',
    'الدوري العراقي': 'iraqleague',
  };

  static const _upcomingSignals = <String>[
    'القادمه',
    'القادم',
    'الجايه',
    'المقبله',
    'متى يلعب',
    'متى تلعب',
    'متى مباراه',
    'متى المباراه',
    'موعد مباراه',
    'موعد المباراه',
    'مباراته القادمه',
    'مباراتها القادمه',
    'next match',
    'upcoming',
    'when does',
    'when is the match',
    'شوكت يلعب',
    'شوكت تلعب',
    'شوكت مباراه',
    'باجر يلعب',
    'بكره يلعب',
    'غدا يلعب',
    'المباراه الجايه',
    'مباراه باجر',
    'مباراه بكره',
    'متى يلعبون',
    'ايمتى يلعب',
  ];

  static const _matchSignals = <String>[
    'مباراه',
    'مباراته',
    'مباراتها',
    'تنقل',
    'ينقل',
    'الناقله',
    'وين اشوف',
    'اين اشاهد',
    'وين اتابع',
    'الليله',
    'اليوم',
    'match',
    'game tonight',
  ];

  static const _resultSignals = <String>[
    'نتيجه',
    'النتيجه',
    'كم انتهت',
    'انتهت مباراه',
    'اخر مباراه',
    'المباراه الاخيره',
    'فاز',
    'خسر',
    'تعادل',
    'كم كم',
    'السكور',
    'نتائج',
    'score',
    'result',
    'last match',
    'who won',
    'شكد انتهت',
    'شكد صارت',
    'كم صارت',
    'من فاز',
    'منو فاز',
    'مين فاز',
    'النتيجه النهائيه',
    'من سجل',
    'منو سجل',
    'مين سجل',
    'الهدافين',
    'المسجلين',
    'سجل الاهداف',
    'who scored',
    'goalscorers',
    'scorers',
  ];

  static const _statsSignals = <String>[
    'احصائيات',
    'احصائيه',
    'ترتيب',
    'مركز',
    'نقاط',
    'كم نقطه',
    'فارق الاهداف',
    'استحواذ',
    'تسديدات',
    'ركنيات',
    'stats',
    'statistics',
    'standings',
    'position',
    'points',
    'possession',
  ];

  /// إحصائيات مباراة بعينها لا جدول ترتيب.
  static const matchStatsSignals = <String>[
    'استحواذ',
    'تسديدات',
    'ركنيات',
    'possession',
    'shots',
    'corners',
  ];

  static const _imageSignals = <String>[
    'صوره',
    'ارسم',
    'صمم لي',
    'صمملي',
    'بطاقه صوره',
    'سوي لي بطاقه',
    'بوستر',
    'ملصق',
    'image',
    'poster',
    'picture',
    'draw',
    'خلفيه',
    'wallpaper',
  ];

  /// ترشيح عمل من المكتبة، بنوع/مزاج أو بدونه. «رشح» وحدها مع عمل
  /// سينمائي أو فعل مشاهدة، حتى لا تُختطف أسئلة عامة فيها «اقترح».
  static const recommendSignals = <String>[
    'رشح لي',
    'رشحلي',
    'رشح',
    'ترشيح',
    'اقترح لي',
    'اقترحلي',
    'انصحني ب',
    'انصحني',
    'اختر لي',
    'اخترلي',
    'شنو اشاهد',
    'شنو اتفرج',
    'شنو اشوف',
    'ايش اشاهد',
    'ماذا اشاهد',
    'شنو تنصحني',
    'تنصحني اشاهد',
    'اريد شي اشاهده',
    'اريد شيء اشاهده',
    'recommend',
    'suggest',
    'what should i watch',
  ];

  static const _cinemaSignals = <String>[
    'فيلم',
    'فلم',
    'مسلسل',
    'انمي',
    'حلقه',
    'موسم',
    'كرتون',
    'دراما',
    'movie',
    'series',
    'anime',
    'episode',
    'cartoon',
  ];

  /// شرح قصة/تفاصيل عمل: «اشرح قصة الأنمي»، «شنو قصته؟»، «عن شنو يدور؟».
  static const storySignals = <String>[
    'اشرح قصه',
    'اشرحلي قصه',
    'احكيلي قصه',
    'احكي قصه',
    'شنو قصه',
    'ما قصه',
    'قصته',
    'قصتها',
    'عن شنو يدور',
    'عن ماذا يدور',
    'يدور حول',
    'ملخص العمل',
    'ملخص الفيلم',
    'ملخص المسلسل',
    'ملخص الانمي',
    'نبذه عن',
    'تفاصيل العمل',
    'تفاصيل الفيلم',
    'explain the story',
    'what is it about',
    'synopsis',
    'plot of',
  ];

  /// سؤال عن التطبيق نفسه بأي صياغة، لا بعبارات محفوظة فقط.
  static const appQuestionSignals = <String>[
    'تلفاز',
    'تلفزيون',
    'تفعيل',
    'اشتراك',
    'مجاني',
    'بفلوس',
    'سعر التطبيق',
    'حساب في التطبيق',
    'تسجيل دخول',
    'انشاء حساب',
    'اقتران',
    'ريموت',
    'تحديث التطبيق',
    'رقابه ابويه',
    'استوديو ارام',
    'تنزيلات',
    'دون انترنت',
    'بدون انترنت',
    'اين هو ارام',
    'وين ارام',
    'ارام وين',
    'اين ارام',
    // ضمائر متابعة عن ميزة في التطبيق تُحل من آخر موضوع («كيف اربطه؟»).
    'اربطه',
    'اربطها',
    'علمني',
    'علّمني',
    'شلون اسويها',
    'شلون اسويه',
    'كيف اسويها',
    'كيف اسويه',
    'activation code',
    'pairing',
    'android tv',
  ];

  /// ضمائر/إشارات متابعة تُحل من سياق المحادثة لا من الرسالة وحدها.
  static const followUpPronouns = <String>[
    'قصته',
    'قصتها',
    'افتحها',
    'افتحه',
    'شغلها',
    'شغله',
    'لها',
    'له',
    'عليها',
    'عليه',
    'منها',
    'منه',
    'تفاصيله',
    'تفاصيلها',
    'اربطه',
    'اربطها',
    'علمني',
    'غيره',
    'غيرها',
    'واحد ثاني',
    'open it',
    'play it',
  ];

  /// أسماء قنوات صريحة: وجودها يعني بحث قناة باسمها حتى لو ذُكر فريق.
  static const _channelNameSignals = <String>[
    'bein',
    'بين سبورت',
    'بي ان',
    'shahid',
    'ماكس',
    'max',
    'اكسترا',
    'xtra',
    'الكاس',
    'alkass',
    'العراقيه',
    'فوكس',
    'fox',
  ];

  AssistantTeam? findTeam(String norm) {
    // الأطول أولاً: «اتلتيكو مدريد» قبل «مدريد»، و«انتر ميلان» قبل «ميلان».
    final sorted = <(AssistantTeam, String)>[
      for (final team in teams)
        for (final alias in team.aliases) (team, alias),
    ]..sort((a, b) => b.$2.length.compareTo(a.$2.length));
    for (final (team, alias) in sorted) {
      if (_aliasMatches(norm, alias)) return team;
    }
    return null;
  }

  AssistantTeam? teamByKey(String? key) {
    if (key == null) return null;
    for (final team in teams) {
      if (team.key == key) return team;
    }
    return null;
  }

  bool _aliasMatches(String norm, String alias) {
    if (alias.contains(' ') || alias.contains('-')) {
      return norm.contains(alias);
    }
    // كلمة واحدة: حدود كلمة مع سوابق عربية ملتصقة (و/ل/ب/ف) حتى لا
    // يطابق «العراق» داخل «العراقيه» (قناة) ولا «ميلان» داخل كلمة أخرى.
    final pattern = RegExp(
      r'(^|\s)[ولبف]?' + RegExp.escape(alias) + r'(\s|$)',
    );
    return pattern.hasMatch(norm);
  }

  String? findLeagueKey(String norm) {
    final sorted = leagueAliases.entries.toList()
      ..sort((a, b) => b.key.length.compareTo(a.key.length));
    for (final entry in sorted) {
      if (norm.contains(entry.key)) return entry.value;
    }
    return null;
  }

  bool _any(String norm, List<String> signals) => signals.any(norm.contains);

  /// تصنيف رسالة مطبَّعة، مع فريق/قصد السياق للمتابعات القصيرة
  /// («والقناة؟»، «متى؟»، «وترتيبه؟»).
  AssistantIntentResult classify(
    String norm, {
    AssistantTeam? contextTeam,
    AssistantIntent? contextIntent,
  }) {
    final team = findTeam(norm);
    final leagueKey = findLeagueKey(norm);
    final wordCount = norm.split(' ').where((w) => w.isNotEmpty).length;
    final shortFollowUp = team == null && contextTeam != null && wordCount <= 6;
    final effectiveTeam = team ?? (shortFollowUp ? contextTeam : null);
    final fromContext = team == null && effectiveTeam != null;

    AssistantIntentResult result(
      AssistantIntent intent, {
      bool confident = true,
      bool ambiguous = false,
      bool withTeam = true,
    }) =>
        AssistantIntentResult(
          intent: intent,
          team: withTeam ? effectiveTeam : null,
          leagueKey: leagueKey,
          confident: confident,
          ambiguous: ambiguous,
          fromContext: fromContext,
        );

    // صورة صريحة تسبق كل شيء: «صورة قناة بين سبورت» طلب صورة لا فتح قناة.
    if (_any(norm, _imageSignals)) return result(AssistantIntent.image);

    // شرح قصة عمل: متابعة سياقية غالباً، لا بحث جديد بكلمات الشرح.
    if (_any(norm, storySignals) &&
        (_any(norm, _cinemaSignals) ||
            norm.contains('قصته') ||
            norm.contains('قصتها') ||
            norm.contains('يدور'))) {
      return result(AssistantIntent.workStory, withTeam: false);
    }

    // سؤال عن التطبيق نفسه (تلفاز/تفعيل/اشتراك...): لا يُختطف كنتيجة
    // مباراة بسبب فريق من السياق، ويُجاب من كتالوج الحقائق.
    if (_any(norm, appQuestionSignals)) {
      return result(AssistantIntent.appQuestion, withTeam: false);
    }

    // ترشيح عمل من المكتبة: «رشح لي فلم» ليست بحثاً عن عنوان اسمه
    // «رشح لي»، و«شنو أشاهد الليلة» ليست مباراة ولا قناة.
    if (_any(norm, recommendSignals) &&
        (_any(norm, _cinemaSignals) ||
            _any(norm, const [
              'اشاهد',
              'اتفرج',
              'اشوف',
              'رشح',
              'ترشيح',
              'انصحني',
              'recommend',
              'suggest',
              'watch'
            ])) &&
        !(norm.contains('قناه') && !_any(norm, _cinemaSignals))) {
      return result(AssistantIntent.recommend, withTeam: false);
    }

    final hasChannelWord = norm.contains('قناه') || norm.contains('channel');
    // «شاهد» اسم قناة فقط ككلمة مستقلة؛ «اشاهد/تشاهد» فعل مشاهدة.
    final hasChannelName = _any(norm, _channelNameSignals) ||
        RegExp(r'(^|\s)(شاهد|شاهيد)(\s|\d|$)').hasMatch(norm) ||
        RegExp(r'قناه\s+\S+\s*\d').hasMatch(norm);

    // إحصائيات/نتيجة بإشارة صريحة، بفريق أو دوري أو سياق.
    if (_any(norm, _statsSignals) &&
        (effectiveTeam != null || leagueKey != null)) {
      return result(AssistantIntent.statistics);
    }
    if (_any(norm, _resultSignals)) {
      return result(AssistantIntent.matchResult,
          confident: effectiveTeam != null || norm.contains('نتائج'));
    }

    if (_any(norm, const ['اخبار', 'خبر', 'news', 'شكو جديد', 'شنو الجديد'])) {
      return result(AssistantIntent.news);
    }

    // قلب البند: فريق + (قادمة/مباراة/نقل/موعد) = مباراة قادمة وقناتها،
    // حتى لو وردت كلمة «قناة» («اين اجد قناة ريال مدريد القادمة»).
    // الاستثناء الوحيد: اسم قناة صريح («قناة بين سبورت 1») فهو بحث قناة.
    if (effectiveTeam != null &&
        !hasChannelName &&
        (_any(norm, _upcomingSignals) || _any(norm, _matchSignals))) {
      return result(AssistantIntent.nextMatch);
    }
    // «اين اجد/وين قناة ريال مدريد» دون كلمة مباراة: سؤال «أين أشاهد»
    // لا بحث عن قناة باسم الفريق، ما لم يقل «ابحث/دوّر عن قناة».
    if (effectiveTeam != null &&
        hasChannelWord &&
        !hasChannelName &&
        _any(norm, const ['اين اجد', 'وين', 'اين', 'where']) &&
        !_any(norm, const ['ابحث', 'دور', 'search', 'find'])) {
      return result(AssistantIntent.nextMatch);
    }
    // متابعة قصيرة بعد حديث عن فريق: «متى؟» «والقناة؟»
    if (fromContext &&
        (norm.contains('متى') || hasChannelWord || norm.contains('موعد'))) {
      return result(AssistantIntent.nextMatch, confident: false);
    }

    if (hasChannelWord || hasChannelName) {
      // «ابحث عن قناة ريال مدريد» بلا إشارة مباراة: بحث قناة باسمها،
      // لكنه غامض بما يكفي لاستشارة Gemini إن توفرت.
      return result(AssistantIntent.channel,
          ambiguous: effectiveTeam != null && !hasChannelName);
    }
    if (_any(norm, _cinemaSignals)) return result(AssistantIntent.cinema);
    if (_any(norm, const [
      'قسم',
      'افتح السينما',
      'افتح الاخبار',
      'افتح الجدول',
      'افتح البث',
      'افتح الاعدادات'
    ])) {
      return result(AssistantIntent.section);
    }
    if (_any(norm, _upcomingSignals) || norm.contains('مباريات')) {
      return result(AssistantIntent.nextMatch, confident: false);
    }
    // فريق مذكور وحده بلا أي إشارة: غامض فعلاً (مباراة؟ نتيجة؟ خبر؟).
    if (team != null) {
      return result(
        contextIntent == AssistantIntent.matchResult
            ? AssistantIntent.matchResult
            : AssistantIntent.nextMatch,
        confident: false,
        ambiguous: true,
      );
    }
    return result(AssistantIntent.chat, confident: false, withTeam: false);
  }
}
