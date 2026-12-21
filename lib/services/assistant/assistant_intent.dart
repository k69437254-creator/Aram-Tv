import 'assistant_teams.dart';

export 'assistant_teams.dart' show AssistantTeam;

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

  /// اسم فريق وحده أو طلب معلومات عنه: ترتيبه وآخر نتيجة وقادمته
  /// وقناتها إن توفرت، من بيانات حقيقية لا من ذاكرة.
  teamInfo,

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

/// لاعب معروف بسؤال أخبار عنه: اسم عربي للعرض وصيغ مطبَّعة
/// (عربية ولاتينية) تدل عليه في كلام المستخدم وفي عناوين الأخبار.
class AssistantPlayer {
  const AssistantPlayer({
    required this.arabicName,
    required this.aliases,
    this.englishName,
  });

  final String arabicName;
  final List<String> aliases;

  /// الاسم الإنجليزي الكامل الشائع (بلا علامات تشكيل لاتينية) لبناء
  /// روابط صفحات إحصائيات اللاعبين المفتوحة والتحقق من هوية الصفحة؛
  /// null إن لم يُعرف، فلا يُختلق اسم بحث.
  final String? englishName;
}

class AssistantIntentResult {
  const AssistantIntentResult({
    required this.intent,
    this.team,
    this.player,
    this.leagueKey,
    this.confident = true,
    this.ambiguous = false,
    this.fromContext = false,
  });

  final AssistantIntent intent;
  final AssistantTeam? team;

  /// لاعب مذكور صراحة في سؤال خبر («هل انتقل مبابي؟»).
  final AssistantPlayer? player;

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

  static const List<AssistantTeam> teams = assistantTeams;

  /// لاعبون يُسأل عن أخبارهم كثيراً؛ الصيغ مطبَّعة كما في الفرق.
  /// القائمة للتعرف والمطابقة فقط، لا حقائق عنهم من الذاكرة أبداً:
  /// خبرهم يُجلب من أخبار التطبيق/الإنترنت ويُتحقق منه قبل عرضه.
  static const List<AssistantPlayer> players = <AssistantPlayer>[
    AssistantPlayer(
        arabicName: 'مبابي',
        englishName: 'Kylian Mbappe',
        aliases: ['مبابي', 'امبابي', 'mbappe', 'mbappé']),
    AssistantPlayer(
        arabicName: 'فينيسيوس',
        englishName: 'Vinicius Junior',
        aliases: [
          'فينيسيوس',
          'فينيسيوس جونيور',
          'فينسيوس',
          'فيني',
          'vinicius',
          'vini'
        ]),
    AssistantPlayer(
        arabicName: 'بيلينغهام',
        englishName: 'Jude Bellingham',
        aliases: ['بيلينغهام', 'بيلنغهام', 'بلينغهام', 'bellingham']),
    AssistantPlayer(
        arabicName: 'لامين يامال',
        englishName: 'Lamine Yamal',
        aliases: ['لامين يامال', 'يامال', 'لامين', 'lamine yamal', 'yamal']),
    AssistantPlayer(
        arabicName: 'هالاند',
        englishName: 'Erling Haaland',
        aliases: ['هالاند', 'هالاندو', 'هلاند', 'هالند', 'haaland']),
    AssistantPlayer(
        arabicName: 'محمد صلاح',
        englishName: 'Mohamed Salah',
        aliases: ['محمد صلاح', 'صلاح', 'salah']),
    AssistantPlayer(
        arabicName: 'كريستيانو رونالدو',
        englishName: 'Cristiano Ronaldo',
        aliases: [
          'كريستيانو رونالدو',
          'رونالدو',
          'الدون',
          'ronaldo',
          'cristiano'
        ]),
    AssistantPlayer(
        arabicName: 'ميسي',
        englishName: 'Lionel Messi',
        aliases: ['ميسي', 'ليونيل ميسي', 'ليو ميسي', 'messi']),
    AssistantPlayer(
        arabicName: 'ليفاندوفسكي',
        englishName: 'Robert Lewandowski',
        aliases: ['ليفاندوفسكي', 'ليفا', 'lewandowski']),
    AssistantPlayer(
        arabicName: 'رافينيا',
        englishName: 'Raphinha',
        aliases: ['رافينيا', 'raphinha']),
    AssistantPlayer(
        arabicName: 'رودريغو',
        englishName: 'Rodrygo',
        aliases: ['رودريغو', 'rodrygo']),
    AssistantPlayer(
        arabicName: 'فالفيردي',
        englishName: 'Federico Valverde',
        aliases: ['فالفيردي', 'valverde']),
    AssistantPlayer(
        arabicName: 'كورتوا',
        englishName: 'Thibaut Courtois',
        aliases: ['كورتوا', 'courtois']),
    AssistantPlayer(
        arabicName: 'أرنولد',
        englishName: 'Trent Alexander-Arnold',
        aliases: ['ارنولد', 'أرنولد', 'trent', 'alexander arnold']),
    AssistantPlayer(
        arabicName: 'دي بروين',
        englishName: 'Kevin De Bruyne',
        aliases: ['دي بروين', 'de bruyne']),
    AssistantPlayer(
        arabicName: 'نيمار',
        englishName: 'Neymar',
        aliases: ['نيمار', 'neymar']),
    AssistantPlayer(
        arabicName: 'بنزيما',
        englishName: 'Karim Benzema',
        aliases: ['بنزيما', 'benzema']),
    AssistantPlayer(
        arabicName: 'ساكا',
        englishName: 'Bukayo Saka',
        aliases: ['ساكا', 'saka']),
    AssistantPlayer(
        arabicName: 'بالمر',
        englishName: 'Cole Palmer',
        aliases: ['بالمر', 'palmer']),
    AssistantPlayer(
        arabicName: 'رودري', englishName: 'Rodri', aliases: ['رودري', 'rodri']),
    // لاعبون يُسأل عنهم معرفياً كثيراً (عمر/نادي/أهداف)؛ التعرف
    // عليهم يربط السؤال بأرقامهم المفتوحة وبحث مُسند، لا بمحادثة عامة.
    AssistantPlayer(
        arabicName: 'هاري كين',
        englishName: 'Harry Kane',
        aliases: ['هاري كين', 'harry kane', 'kane']),
    AssistantPlayer(
        arabicName: 'سون هيونغ مين',
        englishName: 'Son Heung-min',
        aliases: ['سون هيونغ مين', 'سون', 'son heung min', 'son']),
    AssistantPlayer(
        arabicName: 'جمال موسيالا',
        englishName: 'Jamal Musiala',
        aliases: ['موسيالا', 'جمال موسيالا', 'musiala']),
    AssistantPlayer(
        arabicName: 'فلوريان فيرتز',
        englishName: 'Florian Wirtz',
        aliases: ['فيرتز', 'فلوريان فيرتز', 'wirtz']),
    AssistantPlayer(
        arabicName: 'عثمان ديمبيلي',
        englishName: 'Ousmane Dembele',
        aliases: ['ديمبيلي', 'عثمان ديمبيلي', 'dembele']),
    AssistantPlayer(
        arabicName: 'أشرف حكيمي',
        englishName: 'Achraf Hakimi',
        aliases: ['حكيمي', 'اشرف حكيمي', 'hakimi']),
    AssistantPlayer(
        arabicName: 'بيدري', englishName: 'Pedri', aliases: ['بيدري', 'pedri']),
    AssistantPlayer(
        arabicName: 'غافي', englishName: 'Gavi', aliases: ['غافي', 'gavi']),
    AssistantPlayer(
        arabicName: 'ديكلان رايس',
        englishName: 'Declan Rice',
        aliases: ['ديكلان رايس', 'رايس', 'declan rice']),
    AssistantPlayer(
        arabicName: 'برونو فرنانديز',
        englishName: 'Bruno Fernandes',
        aliases: ['برونو فرنانديز', 'برونو', 'bruno fernandes']),
    AssistantPlayer(
        arabicName: 'فيرجيل فان دايك',
        englishName: 'Virgil van Dijk',
        aliases: ['فان دايك', 'فيرجيل فان دايك', 'van dijk']),
    AssistantPlayer(
        arabicName: 'أليسون بيكر',
        englishName: 'Alisson Becker',
        aliases: ['اليسون', 'اليسون بيكر', 'alisson']),
    AssistantPlayer(
        arabicName: 'لويس دياز',
        englishName: 'Luis Diaz',
        aliases: ['لويس دياز', 'luis diaz']),
    AssistantPlayer(
        arabicName: 'ألكسندر إيزاك',
        englishName: 'Alexander Isak',
        aliases: ['ايزاك', 'الكسندر ايزاك', 'isak']),
    AssistantPlayer(
        arabicName: 'مارتن أوديغارد',
        englishName: 'Martin Odegaard',
        aliases: ['اوديغارد', 'مارتن اوديغارد', 'odegaard']),
    AssistantPlayer(
        arabicName: 'لاوتارو مارتينيز',
        englishName: 'Lautaro Martinez',
        aliases: ['لاوتارو', 'لاوتارو مارتينيز', 'lautaro']),
    AssistantPlayer(
        arabicName: 'فيكتور أوسيمين',
        englishName: 'Victor Osimhen',
        aliases: ['اوسيمين', 'فيكتور اوسيمين', 'osimhen']),
    AssistantPlayer(
        arabicName: 'أنطوان غريزمان',
        englishName: 'Antoine Griezmann',
        aliases: ['غريزمان', 'انطوان غريزمان', 'griezmann']),
    AssistantPlayer(
        arabicName: 'خفيتشا كفاراتسخيليا',
        englishName: 'Khvicha Kvaratskhelia',
        aliases: ['كفاراتسخيليا', 'كفارا', 'kvaratskhelia']),
    AssistantPlayer(
        arabicName: 'جيانلويجي دوناروما',
        englishName: 'Gianluigi Donnarumma',
        aliases: ['دوناروما', 'donnarumma']),
    AssistantPlayer(
        arabicName: 'أردا غولر',
        englishName: 'Arda Guler',
        aliases: ['اردا غولر', 'غولر', 'arda guler']),
    AssistantPlayer(
        arabicName: 'إندريك',
        englishName: 'Endrick',
        aliases: ['اندريك', 'endrick']),
    AssistantPlayer(
        arabicName: 'داني أولمو',
        englishName: 'Dani Olmo',
        aliases: ['اولمو', 'داني اولمو', 'olmo']),
    AssistantPlayer(
        arabicName: 'كاسيميرو',
        englishName: 'Casemiro',
        aliases: ['كاسيميرو', 'casemiro']),
    AssistantPlayer(
        arabicName: 'ويليام صاليبا',
        englishName: 'William Saliba',
        aliases: ['صاليبا', 'ويليام صاليبا', 'saliba']),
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
    'دوري نجوم العراق': 'iraqleague',
    'الدوري الاسباني الممتاز': 'laliga',
    'la liga': 'laliga',
    'الدوري الانكليزي': 'premierleague',
    'الدوري الالماني الممتاز': 'bundesliga',
    'الدوري الايطالي الممتاز': 'seriea',
    'الدوري الفرنسي الممتاز': 'ligue1',
    'الدوري البرتغالي الممتاز': 'primeiraliga',
    'الدوري الهولندي الممتاز': 'eredivisie',
    'eredivisie': 'eredivisie',
    'roshn': 'roshnleague',
    'البريمرليغ': 'premierleague',
    'البريمير ليغ': 'premierleague',
    'الدوري الانجليزي الممتاز': 'premierleague',
    'الليغا الاسبانيه': 'laliga',
    'دوري الابطال': 'championsleague',
    'دوري ابطال اوروبا': 'championsleague',
    'ابطال اوروبا': 'championsleague',
    'champions league': 'championsleague',
    'الدوري الاوروبي': 'europaleague',
    'europa league': 'europaleague',
    'كاس العالم': 'worldcup',
    'world cup': 'worldcup',
    'iraqi league': 'iraqleague',
  };

  /// طلب معلومات عن فريق بعينه («معلومات عن إشبيلية»، «شنو وضعها؟»).
  static const infoSignals = <String>[
    'معلومات عن',
    'معلومات',
    'حدثني عن',
    'كلمني عن',
    'احكيلي عن',
    'احكي لي عن',
    'شنو تعرف عن',
    'ماذا تعرف عن',
    'عرفني على',
    'عرفني ب',
    'نبذه عن',
    'شنو وضع',
    'شلون وضع',
    'وضعها',
    'وضعه',
    'شلونها',
    'شلونه',
    'tell me about',
    'info about',
    'information about',
  ];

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
    'احصاييات',
    'احصائيه',
    'احصاييه',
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

  /// إزالة علامات التشكيل اللاتينية حتى يطابق «atlético» و«atletico»
  /// و«köln» و«koln» بصيغة واحدة.
  static String _deaccent(String text) {
    var value = text;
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
    return value;
  }

  /// موضع مطابقة اسم مستعار في النص، أو -1. كلمة واحدة بحدود كلمة
  /// مع سوابق عربية ملتصقة (و/ل/ب/ف) حتى لا يطابق «العراق» داخل
  /// «العراقيه» ولا «ميلان» داخل كلمة أخرى.
  int _aliasIndex(String norm, String alias) {
    if (alias.contains(' ') || alias.contains('-')) {
      return norm.indexOf(alias);
    }
    final match = RegExp(
      r'(^|\s)([ولبف])?' + RegExp.escape(alias) + r'(\s|$)',
    ).firstMatch(norm);
    if (match == null) return -1;
    return match.start +
        (match.group(1)?.length ?? 0) +
        (match.group(2)?.length ?? 0);
  }

  bool _aliasMatches(String norm, String alias) =>
      _aliasIndex(_deaccent(norm), _deaccent(alias)) >= 0;

  /// فهرس الأسماء المفردة: كلمة ← فرقها، يُبنى مرة واحدة حتى لا
  /// يُمسح الكتالوج كله بتعبيرات منتظمة عند كل رسالة.
  static final Map<String, List<(AssistantTeam, String)>> _singleAliasIndex =
      () {
    final index = <String, List<(AssistantTeam, String)>>{};
    for (final team in teams) {
      for (final alias in team.aliases) {
        final clean = _deaccent(alias);
        if (clean.contains(' ') || clean.contains('-')) continue;
        index.putIfAbsent(clean, () => []).add((team, clean));
      }
    }
    return index;
  }();

  /// الأسماء المركبة مع أول كلمة فيها للترشيح السريع.
  static final List<(AssistantTeam, String, String)> _phraseAliases = () {
    final phrases = <(AssistantTeam, String, String)>[];
    for (final team in teams) {
      for (final alias in team.aliases) {
        final clean = _deaccent(alias);
        if (!clean.contains(' ') && !clean.contains('-')) continue;
        phrases.add((team, clean, clean.split(RegExp(r'[ -]')).first));
      }
    }
    return phrases;
  }();

  /// كاش تعرّف محدود: نفس الرسالة تُفحص مرات عدة في الرد الواحد.
  static final Map<String, AssistantTeam?> _teamCache =
      <String, AssistantTeam?>{};

  /// الفريق المذكور في الرسالة: أول فريق يُذكر يفوز (لا الأطول
  /// اسماً)، وعند نفس الموضع الأطول صيغة («انتر ميلان» قبل
  /// «ميلان»، «اتلتيكو مدريد» قبل «مدريد»). إن لم توجد صيغة
  /// دقيقة جُرّبت مطابقة تقريبية للأخطاء الإملائية في سياق
  /// رياضي أو اسم وحده فقط، بشرط أن تكون وحيدة لا تلتبس بغيرها.
  AssistantTeam? findTeam(String norm) {
    if (_teamCache.containsKey(norm)) return _teamCache[norm];
    final result = _findTeamUncached(norm);
    if (_teamCache.length >= 512) _teamCache.clear();
    _teamCache[norm] = result;
    return result;
  }

  AssistantTeam? _findTeamUncached(String norm) {
    final text = _deaccent(norm);
    AssistantTeam? best;
    var bestIndex = 1 << 30;
    var bestLength = -1;
    void consider(AssistantTeam team, String alias, int index) {
      if (index < 0) return;
      if (index < bestIndex ||
          (index == bestIndex && alias.length > bestLength)) {
        best = team;
        bestIndex = index;
        bestLength = alias.length;
      }
    }

    final tokenMatches = RegExp(r'\S+').allMatches(text).toList();
    final tokenSet = <String>{};
    for (final match in tokenMatches) {
      final token = match.group(0)!;
      tokenSet.add(token);
      final direct = _singleAliasIndex[token];
      if (direct != null) {
        for (final (team, alias) in direct) {
          consider(team, alias, match.start);
        }
      }
      // سابقة عربية ملتصقة واحدة (و/ل/ب/ف): «لاشبيليه».
      if (token.length > 2 && 'ولبف'.contains(token[0])) {
        final stripped = token.substring(1);
        tokenSet.add(stripped);
        final prefixed = _singleAliasIndex[stripped];
        if (prefixed != null) {
          for (final (team, alias) in prefixed) {
            consider(team, alias, match.start + 1);
          }
        }
      }
    }
    for (final (team, alias, firstToken) in _phraseAliases) {
      if (!tokenSet.contains(firstToken)) continue;
      consider(team, alias, text.indexOf(alias));
    }
    if (best != null) return best;
    // مطابقة تقريبية فقط بسياق رياضي صريح أو اسم وحده، حتى لا
    // يختطف لقب قريب كلاماً عادياً («العميق» ليست «العميد»).
    final tokens = tokenMatches.map((m) => m.group(0)!).toList();
    final sportsContext = _any(text, const <String>[
      'ترتيب',
      'مركز',
      'نقاط',
      'نتيجه',
      'نتائج',
      'مباراه',
      'مباريات',
      'القادمه',
      'قناه',
      'اخبار',
      'خبر',
      'انتقال',
      'اصابه',
      'دوري',
      'standings',
      'position',
      'result',
      'score',
      'match',
    ]);
    final nameOnly =
        tokens.length <= 3 && subjectWords(text).length == tokens.length;
    if (!sportsContext && !nameOnly) return null;
    return _fuzzyTeam(text);
  }

  /// فهرس تقريبي بحرف أول: أخطاء الإملاء الشائعة لا تبدّل أول حرف.
  static final Map<String, List<(AssistantTeam, String, String)>>
      _fuzzyAliasIndex = () {
    final index = <String, List<(AssistantTeam, String, String)>>{};
    for (final team in teams) {
      for (final alias in team.aliases) {
        final clean = _deaccent(alias);
        if (clean.length < 5) continue;
        index
            .putIfAbsent(clean[0], () => [])
            .add((team, clean, clean.replaceAll(' ', '')));
      }
    }
    return index;
  }();

  /// مطابقة تقريبية لأخطاء إملائية عربية/إنجليزية («اشبيليا»،
  /// «برشلونا»، «تشلسي»، «sevilia»، «مانشستر ستي»): نوافذ ١-٣
  /// كلمات من الرسالة تقارن بالصيغ القريبة طولاً وحرفاً أول،
  /// ولا يُقبل إلا الأقرب الوحيد بفارق عن ثاني أقرب فريق مختلف.
  AssistantTeam? _fuzzyTeam(String norm) {
    final tokens = norm.split(' ').where((w) => w.isNotEmpty).toList();
    if (tokens.isEmpty || tokens.length > 12) return null;
    final windows = <String>{};
    for (var start = 0; start < tokens.length; start++) {
      for (var length = 1;
          length <= 3 && start + length <= tokens.length;
          length++) {
        final parts = tokens.sublist(start, start + length).toList();
        final first = parts.first;
        if (first.length > 4 && 'ولبف'.contains(first[0])) {
          parts[0] = first.substring(1);
        }
        windows.add(parts.join(' '));
        windows.add(parts.join());
      }
    }
    final teamBest = <AssistantTeam, int>{};
    for (final window in windows) {
      if (window.length < 5) continue;
      final candidates = _fuzzyAliasIndex[window[0]];
      if (candidates == null) continue;
      for (final (team, alias, squashed) in candidates) {
        final limit = alias.length <= 7 ? 1 : 2;
        if ((window.length - alias.length).abs() > limit &&
            (window.length - squashed.length).abs() > limit) {
          continue;
        }
        var distance = _editDistance(window, alias, limit);
        final squashedDistance = _editDistance(window, squashed, limit);
        if (squashedDistance < distance) distance = squashedDistance;
        if (distance > limit) continue;
        final current = teamBest[team];
        if (current == null || distance < current) {
          teamBest[team] = distance;
        }
      }
    }
    if (teamBest.isEmpty) return null;
    final sorted = teamBest.entries.toList()
      ..sort((a, b) => a.value.compareTo(b.value));
    // تعادل بين فريقين: لا تخمين، الموضوع يُبحث عنه باسمه كما
    // كتبه المستخدم بدل نسبة الجواب لفريق آخر.
    if (sorted.length > 1 && sorted[1].value <= sorted[0].value) {
      return null;
    }
    return sorted.first.key;
  }

  /// مسافة تحرير (Levenshtein) بحد مبكر: تعود أكبر من [limit]
  /// فور تجاوزه حتى تبقى المطابقة التقريبية رخيصة.
  static int _editDistance(String a, String b, int limit) {
    if ((a.length - b.length).abs() > limit) return limit + 1;
    var previous = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final current = List<int>.filled(b.length + 1, 0)..[0] = i;
      var rowMin = current[0];
      for (var j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        var value = previous[j] + 1;
        if (current[j - 1] + 1 < value) value = current[j - 1] + 1;
        if (previous[j - 1] + cost < value) value = previous[j - 1] + cost;
        current[j] = value;
        if (value < rowMin) rowMin = value;
      }
      if (rowMin > limit) return limit + 1;
      previous = current;
    }
    return previous[b.length];
  }

  /// كلمات لا تصنع موضوعاً وحدها: إشارات القصد والضمائر وكلمات
  /// السؤال. ما يبقى بعد حذفها هو الموضوع الصريح المذكور.
  static const _subjectStopWords = <String>{
    'ترتيب',
    'ترتيبه',
    'ترتيبها',
    'مركز',
    'مركزه',
    'مركزها',
    'نقاط',
    'نقاطه',
    'نقاطها',
    'نقطه',
    'نتيجه',
    'نتيجته',
    'نتيجتها',
    'نتائج',
    'نتايج',
    'مباراه',
    'مباراته',
    'مباراتها',
    'المباراه',
    'القادمه',
    'القادم',
    'الجايه',
    'الجاي',
    'المقبله',
    'قناه',
    'قناته',
    'قناتها',
    'الناقله',
    'متى',
    'شوكت',
    'ايمتى',
    'موعد',
    'موعده',
    'موعدها',
    'مباريات',
    'مبارياته',
    'مبارياتها',
    'اخبار',
    'اخباره',
    'اخبارها',
    'خبر',
    'شنو',
    'شكد',
    'كم',
    'و',
    'في',
    'الدوري',
    'دوري',
    'اليوم',
    'الليله',
    'باجر',
    'بكره',
    'غدا',
    'امس',
    'البارحه',
    'فاز',
    'خسر',
    'تعادل',
    'من',
    'منو',
    'مين',
    'سجل',
    'الهدافين',
    'المسجلين',
    'احصائيات',
    'احصاييات',
    'احصائيه',
    'احصاييه',
    'استحواذ',
    'تسديدات',
    'ركنيات',
    'عنه',
    'عنها',
    'عن',
    'له',
    'لها',
    'عليه',
    'عليها',
    'افتحها',
    'افتحه',
    'شغلها',
    'شغله',
    'غيره',
    'غيرها',
    'التالي',
    'ايضا',
    'هم',
    'همين',
    'بعد',
    'هسه',
    'اريد',
    'ابغى',
    'اعرف',
    'گول',
    'قول',
    'اخبرني',
    'حدثني',
    'كلمني',
    'معلومات',
    'تفاصيل',
    'تفاصيله',
    'تفاصيلها',
    'وين',
    'اين',
    'اشاهد',
    'اتابع',
    'يلعب',
    'تلعب',
    'لعب',
    'اخر',
    'الاخيره',
    'الاخير',
    'ما',
    'ماذا',
    'هل',
    'كيف',
    'شلون',
    'ليش',
    'وضعها',
    'وضعه',
    'وضع',
    'شلونها',
    'شلونه',
    'نبذه',
    'عرفني',
    'على',
    'الى',
    'يا',
    'هو',
    'هي',
    'هذا',
    'هذه',
    'ذاك',
    'صار',
    'حدث',
    'جديد',
    'الجديد',
    'انتقال',
    'انتقل',
    'اصابه',
    'اصيب',
    'مصاب',
    'صفقه',
    'تعاقد',
    'رحيل',
    'غادر',
    'عقده',
    'فريق',
    'الفريق',
    'نادي',
    'النادي',
    'منتخب',
    'المنتخب',
    'كره',
    'القدم',
    'كرة',
    'صداره',
    'المتصدر',
    'المتصدرين',
    'الاول',
    'standings',
    'position',
    'points',
    'result',
    'score',
    'match',
    'next',
    'upcoming',
    'news',
    'channel',
    'when',
    'what',
    'about',
    'info',
    'information',
    'tell',
    'me',
    'the',
    'of',
    'in',
    'league',
    'last',
    'who',
    'won',
    'scored',
  };

  /// كلمات الموضوع الصريح في الرسالة بعد حذف إشارات القصد
  /// والضمائر وكلمات الدوريات المذكورة. فراغها يعني متابعة
  /// سياقية («وترتيبه؟»)، وامتلاؤها يعني موضوعاً جديداً صريحاً
  /// («ترتيب اشبيليه») لا يجوز ابتلاعه بفريق السياق أبداً.
  List<String> subjectWords(String norm) {
    var text = ' ${_deaccent(norm)} ';
    final leaguePhrases = leagueAliases.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final phrase in leaguePhrases) {
      text = text.replaceAll(' ${_deaccent(phrase)} ', ' ');
    }
    final words = <String>[];
    for (final token in text.split(' ')) {
      var word = token.trim();
      if (word.isEmpty) continue;
      if (word.length > 2 && word.startsWith('و')) {
        final stripped = word.substring(1);
        if (_subjectStopWords.contains(stripped)) word = stripped;
      }
      if (_subjectStopWords.contains(word)) continue;
      if (!words.contains(word)) words.add(word);
    }
    return words;
  }

  AssistantPlayer? findPlayer(String norm) {
    final sorted = <(AssistantPlayer, String)>[
      for (final player in players)
        for (final alias in player.aliases) (player, alias),
    ]..sort((a, b) => b.$2.length.compareTo(a.$2.length));
    for (final (player, alias) in sorted) {
      if (_aliasMatches(norm, alias)) return player;
    }
    return null;
  }

  /// إشارات سؤال خبر عن نادٍ/لاعب دون كلمة «خبر» نفسها.
  static const newsTopicSignals = <String>[
    'انتقال',
    'انتقل',
    'ينتقل',
    'صفقه',
    'صفقات',
    'تعاقد',
    'وقع مع',
    'انضم',
    'رحيل',
    'رحل',
    'غادر',
    'يغادر',
    'اصابه',
    'اصيب',
    'مصاب',
    'تجديد عقد',
    'جدد عقد',
    'عقده',
    'فسخ عقد',
    'اعاره',
    'معار',
    'ميركاتو',
    'سوق الانتقالات',
    'transfer',
    'injury',
    'injured',
    'signed',
    'contract',
  ];

  AssistantTeam? teamByKey(String? key) {
    if (key == null) return null;
    for (final team in teams) {
      if (team.key == key) return team;
    }
    return null;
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
    final player = findPlayer(norm);
    final leagueKey = findLeagueKey(norm);
    final wordCount = norm.split(' ').where((w) => w.isNotEmpty).length;
    // حراسة السياق: فريق المحادثة السابق يُورث فقط لمتابعة ضميرية
    // بلا موضوع صريح («وترتيبه؟»، «والقناة؟»). أي موضوع مذكور
    // بالاسم («ترتيب اشبيليه» بعد حديث ريال مدريد) يلغي السياق
    // فوراً، فلا يُجاب أبداً عن فريق آخر غير المطلوب. اللاعب
    // المذكور واسم القناة الصريح والدوري المذكور مواضيع صريحة
    // أيضاً، إلا بضمير فريق صريح («ترتيبه في الدوري الاسباني»).
    final explicitSubject = subjectWords(norm);
    final hasTeamPronoun = _any(norm, const [
      'ترتيبه',
      'ترتيبها',
      'مركزه',
      'مركزها',
      'نقاطه',
      'نقاطها',
      'نتيجته',
      'نتيجتها',
      'مباراته',
      'مباراتها',
      'قناته',
      'قناتها',
      'اخباره',
      'اخبارها',
    ]);
    final shortFollowUp = team == null &&
        player == null &&
        contextTeam != null &&
        wordCount <= 8 &&
        (explicitSubject.isEmpty || hasTeamPronoun) &&
        !(leagueKey != null && !hasTeamPronoun) &&
        !(norm.contains('نتائج') && !hasTeamPronoun);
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
          player: player,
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

    // إحصائيات بإشارة صريحة: بفريق مذكور/سياقي أو دوري مذكور، أو
    // بموضوع صريح لم يُعرف فريقه بعد («ترتيب فريق كذا») فيُبحث
    // عنه باسمه هو — لا بفريق السياق ولا بفريق آخر أبداً.
    if (_any(norm, _statsSignals)) {
      if (effectiveTeam != null || leagueKey != null) {
        return result(AssistantIntent.statistics);
      }
      if (explicitSubject.isNotEmpty) {
        return result(AssistantIntent.statistics,
            confident: false, ambiguous: true);
      }
      return result(AssistantIntent.statistics, confident: false);
    }
    if (_any(norm, _resultSignals)) {
      return result(AssistantIntent.matchResult,
          confident: effectiveTeam != null || norm.contains('نتائج'),
          ambiguous: effectiveTeam == null && explicitSubject.isNotEmpty);
    }

    // سؤال خبر نادٍ/لاعب: كلمة خبر صريحة، أو موضوع خبر (انتقال/
    // إصابة/تجديد/رحيل) مع فريق أو لاعب، أو «شنو صار ويا…» عنهما.
    // النتيجة والإحصائيات أعلاه تسبقانه، والسينما لا تُختطف به.
    if (_any(norm, const ['اخبار', 'خبر', 'news', 'شكو جديد', 'شنو الجديد']) ||
        (!_any(norm, _cinemaSignals) &&
            (effectiveTeam != null || player != null) &&
            (_any(norm, newsTopicSignals) ||
                (_any(norm, const ['شنو صار', 'شصار', 'شنو حدث']) &&
                    !norm.contains('مباراه'))))) {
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

    // سؤال عام عن دولة («ما عاصمة فرنسا؟») ليس سؤالاً عن منتخبها.
    if (team != null &&
        team.isNationalTeam &&
        _any(norm, const [
          'عاصمه',
          'تقع',
          'سكان',
          'عمله',
          'لغه',
          'رئيس',
          'ملك',
          'جغرافيا',
          'طقس',
          'مناخ',
          'سياحه',
          'capital',
          'population',
          'currency',
          'weather',
          'president',
        ])) {
      return result(AssistantIntent.chat, confident: false, withTeam: false);
    }

    // طلب معلومات عن فريق مذكور («معلومات عن اشبيليه»، «شنو وضعها»).
    if (team != null && _any(norm, infoSignals)) {
      return result(AssistantIntent.teamInfo);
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
      return result(AssistantIntent.nextMatch,
          confident: false,
          ambiguous: effectiveTeam == null && explicitSubject.isNotEmpty);
    }
    // اسم فريق وحده («اشبيليه»): يُفهم من قصد السياق السابق إن
    // كان رياضياً (بعد سؤال ترتيب يعني ترتيبه هو)، وإلا طلب
    // معلومات عنه: ترتيبه وآخر نتيجة وقادمته وقناتها. لا هروب
    // ولا جواب عن فريق السياق السابق أبداً. الاسم داخل جملة
    // طويلة بلا إشارة رياضية يبقى محادثة عادية.
    if (team != null && wordCount <= 4) {
      const contextIntents = <AssistantIntent>{
        AssistantIntent.statistics,
        AssistantIntent.matchResult,
        AssistantIntent.nextMatch,
        AssistantIntent.news,
      };
      if (contextIntent != null && contextIntents.contains(contextIntent)) {
        return result(contextIntent, confident: false);
      }
      return result(AssistantIntent.teamInfo, confident: false);
    }
    // اسم صريح وحده بعد حديث رياضي ولم يُعرف فريقه من الكتالوج:
    // يُفهم بقصد السياق ويُبحث عنه باسمه هو، لا بفريق السياق.
    const sportsIntents = <AssistantIntent>{
      AssistantIntent.statistics,
      AssistantIntent.matchResult,
      AssistantIntent.nextMatch,
      AssistantIntent.news,
      AssistantIntent.teamInfo,
    };
    if (team == null &&
        player == null &&
        wordCount <= 3 &&
        explicitSubject.isNotEmpty &&
        contextIntent != null &&
        sportsIntents.contains(contextIntent)) {
      return result(contextIntent, confident: false, ambiguous: true);
    }
    // لاعب مذكور وحده: الأقرب سؤال عن خبره، محلياً أولاً بلا Gemini.
    if (player != null) {
      return result(AssistantIntent.news, confident: false);
    }
    return result(AssistantIntent.chat, confident: false, withTeam: false);
  }
}
