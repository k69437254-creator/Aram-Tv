import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../sports/league_standings_service.dart';
import 'assistant_cards.dart';
import 'assistant_intent.dart';
import 'assistant_teams.dart';
import 'assistant_sports_facts.dart';
import 'gemini_key_pool.dart';

/// أدوات تحليل كرة قدم أوروبية وسينما للمساعد (وحدة مستقلة).
///
/// مصادر الحقائق — كلها مجانية وبلا مفاتيح مدفوعة:
/// 1) [AssistantSportsFacts] القائمة: جدول مباريات التطبيق + مصادر
///    نتائج عامة بلا مفتاح + جدول الترتيب القائم (نتائج أخيرة/قادمة/
///    ترتيب/إحصائيات مباراة/مسجلون/قنوات ناقلة من الجدول).
/// 2) صفحات إحصائيات لاعبين مفتوحة بلا مفتاح (جلب HTML وتحليله:
///    أرقام الموسم والمسيرة)، وويكيبيديا الإنجليزية (infobox) احتياطاً
///    لأرقام الدوري/الدولي، والعربية (REST summary) لخلفية لاعب.
/// 3) بحث إنترنت مُسند عبر [GeminiKeyPool.generateGroundedText] عند
///    الحاجة (إحصائيات لاعب هذا الموسم، عمل سينمائي ناقص البيانات)،
///    ولا يُقبل إلا بإسناد فعلي كما تضمنه تلك الدالة.
/// 4) بيانات مكتبة السينما يمررها المستدعي في [AnalysisCinemaWork].
///
/// الصياغة: Gemini بالمفاتيح المحقونة إن توفرت، مقيداً بالحقائق
/// المجلوبة حرفياً (مع فحص أرقام الرد ضد الحقائق)، وبديل محلي صادق
/// من الحقائق نفسها عند غياب النموذج/فشله/تجاوزه. لا اختلاق أبداً،
/// ولا ذكر لأسماء مصادر داخلية في أي نص يصل المستخدم.

enum AnalysisKind {
  /// تحليل مواجهة بين فريقين (قادمة أو أخيرة).
  match,

  /// تحليل فريق واحد (مستوى/ترتيب/نتائج).
  team,

  /// تحليل لاعب واحد.
  player,

  /// مقارنة ناديين.
  teamComparison,

  /// مقارنة لاعبين.
  playerComparison,

  /// مقارنة دوريين.
  leagueComparison,

  /// تحليل عمل سينمائي واحد من المكتبة.
  cinemaWork,

  /// مقارنة عملين سينمائيين من المكتبة.
  cinemaComparison,
}

/// عمل من مكتبة السينما يمرره المستدعي (لا اعتماد على نماذج السينما
/// الداخلية حتى تبقى الوحدة مستقلة وقابلة للاختبار).
class AnalysisCinemaWork {
  const AnalysisCinemaWork({
    required this.title,
    this.year,
    this.rating,
    this.genres = const <String>[],
    this.description = '',
    this.categoryLabel,
    this.inLibrary = true,
  });

  final String title;
  final int? year;
  final double? rating;
  final List<String> genres;
  final String description;

  /// «فيلم»/«مسلسل»/«أنمي» إن عرفها المستدعي.
  final String? categoryLabel;

  /// موجود فعلاً بمكتبة التطبيق (يُعرض كربط، لا يُدّعى غير ذلك).
  final bool inLibrary;
}

/// ربط النتيجة بمحتوى التطبيق يمرره المستدعي: قناة ناقلة و/أو عمل
/// بالمكتبة. ما لا يمرَّر لا يُختلق؛ قنوات جدول المباريات المجلوبة
/// تُستعمل تلقائياً إن غاب [channelName].
class AnalysisAppLink {
  const AnalysisAppLink({this.channelName, this.cinemaWork});

  final String? channelName;
  final AnalysisCinemaWork? cinemaWork;
}

/// طلب تحليل/مقارنة مكتشف من نص المستخدم.
class AnalysisRequest {
  const AnalysisRequest({
    required this.kind,
    required this.rawText,
    this.teams = const <AssistantTeam>[],
    this.players = const <AssistantPlayer>[],
    this.leagueKeys = const <String>[],
    this.cinemaWorks = const <AnalysisCinemaWork>[],
  });

  final AnalysisKind kind;
  final String rawText;
  final List<AssistantTeam> teams;
  final List<AssistantPlayer> players;

  /// مفاتيح دوريات جدول الترتيب (laliga/premierleague/...).
  final List<String> leagueKeys;
  final List<AnalysisCinemaWork> cinemaWorks;

  String get signature => <String>[
        kind.name,
        ...teams.map((t) => t.key),
        ...players.map((p) => p.arabicName),
        ...leagueKeys,
        ...cinemaWorks.map((w) => w.title),
      ].join('|');
}

/// نتيجة التحليل الجاهزة للعرض.
class AnalysisResult {
  const AnalysisResult({
    required this.kind,
    required this.text,
    required this.factsUsed,
    required this.usedModel,
    this.groundedSources = const <String>[],
    this.fromCache = false,
    this.comparisonCard,
  });

  final AnalysisKind kind;

  /// نص عراقي جاهز للمستخدم، بلا أسماء مصادر داخلية.
  final String text;

  /// الحقائق المجلوبة فعلاً التي بُني عليها النص (للشفافية/الاختبار).
  final List<String> factsUsed;

  /// true إن صاغه النموذج واجتاز فحص الأرقام، false للبديل المحلي.
  final bool usedModel;

  /// أسماء مصادر البحث المُسند إن استُعمل (منقّاة من المصادر الداخلية).
  final List<String> groundedSources;
  final bool fromCache;

  /// بطاقة جدول مقارنة لاعبين/ناديين إن ثبتت أرقام الطرفين؛
  /// null لأي تحليل آخر أو عند تعذر طرف (لا بطاقة ناقصة مضللة).
  final AssistantComparisonCardData? comparisonCard;
}

/// أرقام لاعب مجلوبة فعلاً من صفحة إحصائيات مفتوحة و/أو infobox
/// ويكيبيديا الإنجليزية و/أو بحث مُسند. كل حقل null يعني «غير مؤكد»
/// ولا يُعرض ولا يُقارن أبداً.
class _PlayerStats {
  String? club;
  String? position;
  String? nationalTeam;
  int? age;
  String? height;

  /// أرقام هذا الموسم بكل المسابقات (نادي + منتخب).
  int? seasonApps;
  int? seasonMinutes;
  int? seasonGoals;
  int? seasonAssists;
  double? rating;

  /// أرقام المسيرة كلها.
  int? careerApps;
  int? careerGoals;
  int? careerAssists;
  int? caps;
  int? trophies;

  /// احتياط ويكيبيديا: مجموع مباريات/أهداف الدوري بالمسيرة،
  /// والمباريات/الأهداف الدولية — نطاق مختلف عن أرقام الموسم
  /// فلا تُخلط معها في صف واحد.
  int? leagueApps;
  int? leagueGoals;
  int? intlApps;
  int? intlGoals;

  /// مصادر البحث المُسند إن ساهم (منقّاة لاحقاً قبل العرض).
  final List<String> groundedSources = <String>[];

  int? get contributions => seasonGoals == null || seasonAssists == null
      ? null
      : seasonGoals! + seasonAssists!;

  double? get minutesPerContribution {
    final total = contributions;
    if (total == null || total <= 0 || seasonMinutes == null) return null;
    return seasonMinutes! / total;
  }

  int? get internationalApps => caps ?? intlApps;

  bool get hasSeasonCore =>
      seasonApps != null && seasonGoals != null && seasonAssists != null;

  /// حد أدنى لبناء صفوف مقارنة رقمية صادقة لهذا الطرف.
  bool get hasNumericCore =>
      hasSeasonCore ||
      (careerGoals != null && careerAssists != null) ||
      (leagueApps != null && leagueGoals != null);

  /// يملأ الحقول الناقصة فقط من [other]؛ الموجود لا يُستبدل.
  void fillFrom(_PlayerStats other) {
    club ??= other.club;
    position ??= other.position;
    nationalTeam ??= other.nationalTeam;
    age ??= other.age;
    height ??= other.height;
    seasonApps ??= other.seasonApps;
    seasonMinutes ??= other.seasonMinutes;
    seasonGoals ??= other.seasonGoals;
    seasonAssists ??= other.seasonAssists;
    rating ??= other.rating;
    careerApps ??= other.careerApps;
    careerGoals ??= other.careerGoals;
    careerAssists ??= other.careerAssists;
    caps ??= other.caps;
    trophies ??= other.trophies;
    leagueApps ??= other.leagueApps;
    leagueGoals ??= other.leagueGoals;
    intlApps ??= other.intlApps;
    intlGoals ??= other.intlGoals;
    groundedSources.addAll(other.groundedSources);
  }
}

typedef AnalysisResultFn = Future<SportsResultFact?> Function(
    AssistantTeam team);
typedef AnalysisStandingsFn = Future<List<LeagueStandingEntry>> Function(
    String leagueKey);
typedef AnalysisStatsFn = Future<List<MatchStatLine>> Function(
    SportsResultFact fact);
typedef AnalysisTextModel = Future<String> Function(String prompt);
typedef AnalysisGroundedModel = Future<GeminiGroundedReply?> Function(
    String prompt);
typedef AnalysisJsonFetcher = Future<String> Function(Uri uri);

class AssistantAnalysis {
  AssistantAnalysis({
    AssistantSportsFacts? sportsFacts,
    GeminiKeyPool? gemini,
    AnalysisResultFn? resultFor,
    AnalysisResultFn? nextMatchFor,
    AnalysisStandingsFn? standingsFor,
    AnalysisStatsFn? matchStatsFor,
    AnalysisTextModel? textModel,
    AnalysisGroundedModel? groundedModel,
    AnalysisJsonFetcher? fetchJson,
    DateTime Function()? now,
    this.cacheTtl = const Duration(minutes: 5),
    this.factTimeout = const Duration(seconds: 12),
  })  : _facts = sportsFacts ?? AssistantSportsFacts(),
        _gemini = gemini,
        _resultForOverride = resultFor,
        _nextMatchOverride = nextMatchFor,
        _standingsOverride = standingsFor,
        _statsOverride = matchStatsFor,
        _textModelOverride = textModel,
        _groundedOverride = groundedModel,
        _fetchJson = fetchJson ?? _defaultFetchJson,
        _now = now ?? DateTime.now;

  final AssistantSportsFacts _facts;
  final GeminiKeyPool? _gemini;
  final AnalysisResultFn? _resultForOverride;
  final AnalysisResultFn? _nextMatchOverride;
  final AnalysisStandingsFn? _standingsOverride;
  final AnalysisStatsFn? _statsOverride;
  final AnalysisTextModel? _textModelOverride;
  final AnalysisGroundedModel? _groundedOverride;
  final AnalysisJsonFetcher _fetchJson;
  final DateTime Function() _now;

  /// كاش قصير للحقائق والنتيجة ترشيداً للنداءات وحصة المفاتيح.
  final Duration cacheTtl;

  /// مهلة كل مصدر حقيقة على حدة؛ تعذّره لا يُسقط التحليل كله.
  final Duration factTimeout;

  final Map<String, (DateTime, List<String>, List<String>)> _factsCache =
      <String, (DateTime, List<String>, List<String>)>{};
  final Map<String, (DateTime, AnalysisResult)> _resultCache =
      <String, (DateTime, AnalysisResult)>{};
  final Map<String, (DateTime, _PlayerStats?)> _playerStatsCache =
      <String, (DateTime, _PlayerStats?)>{};
  final Map<String, Future<_PlayerStats?>> _playerStatsInFlight =
      <String, Future<_PlayerStats?>>{};

  /// كاش روابط صور المقارنة فقط (لا بايتات): الصورة الثابتة تُحفظ
  /// يوماً، والتعذر المؤقت مدة كاش الحقائق القصيرة، مع دمج
  /// الطلبات المتزامنة للطرف نفسه حتى لا تتكرر الشبكة.
  final Map<String, (DateTime, String?)> _comparisonImageCache =
      <String, (DateTime, String?)>{};
  final Map<String, Future<String?>> _comparisonImageInFlight =
      <String, Future<String?>>{};

  // ------------------------------------------------------------------
  // كشف الطلب
  // ------------------------------------------------------------------

  static const List<String> _analysisSignals = <String>[
    'حلل',
    'تحليل',
    'قارن',
    'مقارنه',
    'منو الافضل',
    'من الافضل',
    'ايهما افضل',
    'افضل من',
    'منو اقوي',
    'من اقوي',
    'منو يفوز',
    'من يفوز',
    'توقع',
    'نقاط القوه',
    'نقاط الضعف',
    'قوه وضعف',
    ' vs ',
    ' versus ',
    'احسن من',
    'منو الاحسن',
    'شنو رايك ب',
    'رايك بمباراه',
    'رايك بفريق',
    'رايك بلاعب',
    'رايك بفلم',
    'رايك بفيلم',
    'رايك بمسلسل',
    'اداء',
    'مستوي',
    'شلون مستوي',
    'شلون اداء',
    'احصائيات',
    'احصاييات',
    'احصائيه',
    'احصاييه',
    'ارقام',
    'statistics',
    'stats',
  ];

  /// دوريات قابلة للمقارنة بمفاتيح جدول الترتيب القائم + صيغها المطبعة.
  static const Map<String, List<String>> leagueAliases = <String, List<String>>{
    'laliga': <String>['الدوري الاسباني', 'لاليغا', 'لا ليغا', 'laliga'],
    'premierleague': <String>[
      'الدوري الانجليزي',
      'البريميرليغ',
      'البريمير ليغ',
      'premier league'
    ],
    'bundesliga': <String>['الدوري الالماني', 'البوندسليغا', 'bundesliga'],
    'seriea': <String>['الدوري الايطالي', 'الكالتشيو', 'serie a'],
    'ligue1': <String>['الدوري الفرنسي', 'ليغ 1', 'ligue 1'],
    'primeiraliga': <String>['الدوري البرتغالي'],
    'eredivisie': <String>['الدوري الهولندي'],
    'roshnleague': <String>['الدوري السعودي', 'دوري روشن'],
    'iraqleague': <String>['الدوري العراقي'],
  };

  static const Map<String, String> leagueArabicNames = <String, String>{
    'laliga': 'الدوري الإسباني',
    'premierleague': 'الدوري الإنجليزي',
    'bundesliga': 'الدوري الألماني',
    'seriea': 'الدوري الإيطالي',
    'ligue1': 'الدوري الفرنسي',
    'primeiraliga': 'الدوري البرتغالي',
    'eredivisie': 'الدوري الهولندي',
    'roshnleague': 'دوري روشن السعودي',
    'iraqleague': 'الدوري العراقي',
  };

  /// تطبيع دفاعي: المدخل متوقع مطبّعاً من خدمة المساعد، لكن الوحدة
  /// لا تنكسر إن وصلها نص خام.
  static String normalize(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r'[\u064B-\u0652\u0640]'), '')
      .replaceAll(RegExp(r'[إأآ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ي')
      .replaceAll(RegExp(r'[؟?!،,.:؛;()\[\]"]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  bool _hasSignal(String normalized) {
    final padded = ' $normalized ';
    return _analysisSignals.any((s) => padded.contains(s));
  }

  /// موضع عبارة بحدود كلمات، مع قبول بادئات عربية ملتصقة شائعة
  /// (و/ب/ل: «وبرشلونه»، «بريال مدريد»). يعيد (بداية العبارة، طولها).
  (int, int)? _findPhrase(String padded, String phrase) {
    for (final prefix in const <String>[' ', ' و', ' ب', ' ل']) {
      final index = padded.indexOf('$prefix$phrase ');
      if (index >= 0) return (index + prefix.length, phrase.length);
    }
    return null;
  }

  /// فرق مذكورة بترتيب ظهورها، بأطول صيغة مطابقة ودون تداخل
  /// («إنتر ميلان» لا تُحتسب ميلان أيضاً).
  List<AssistantTeam> _teamsIn(String normalized) {
    final padded = ' $normalized ';
    final hits = <(int, int, AssistantTeam)>[]; // start, length, team
    for (final team in assistantTeams) {
      var bestStart = -1;
      var bestLength = 0;
      for (final alias in team.aliases) {
        final phrase = normalize(alias);
        if (phrase.length < 3) continue;
        final found = _findPhrase(padded, phrase);
        if (found != null && phrase.length > bestLength) {
          bestStart = found.$1;
          bestLength = phrase.length;
        }
      }
      if (bestStart >= 0) hits.add((bestStart, bestLength, team));
    }
    hits.sort((a, b) {
      final byLength = b.$2.compareTo(a.$2);
      return byLength != 0 ? byLength : a.$1.compareTo(b.$1);
    });
    final taken = <(int, int)>[];
    final chosen = <(int, AssistantTeam)>[];
    for (final hit in hits) {
      final start = hit.$1;
      final end = start + hit.$2;
      final overlaps = taken.any((range) => start < range.$2 && end > range.$1);
      if (overlaps) continue;
      taken.add((start, end));
      chosen.add((start, hit.$3));
    }
    chosen.sort((a, b) => a.$1.compareTo(b.$1));
    return chosen.map((c) => c.$2).take(2).toList(growable: false);
  }

  List<AssistantPlayer> _playersIn(String normalized) {
    final padded = ' $normalized ';
    final hits = <(int, int, AssistantPlayer)>[];
    for (final player in AssistantIntentClassifier.players) {
      var bestStart = -1;
      var bestLength = 0;
      for (final alias in player.aliases) {
        final phrase = normalize(alias);
        if (phrase.length < 3) continue;
        final found = _findPhrase(padded, phrase);
        if (found != null && phrase.length > bestLength) {
          bestStart = found.$1;
          bestLength = phrase.length;
        }
      }
      if (bestStart >= 0) hits.add((bestStart, bestLength, player));
    }
    hits.sort((a, b) {
      final byLength = b.$2.compareTo(a.$2);
      return byLength != 0 ? byLength : a.$1.compareTo(b.$1);
    });
    final taken = <(int, int)>[];
    final chosen = <(int, AssistantPlayer)>[];
    for (final hit in hits) {
      final start = hit.$1;
      final end = start + hit.$2;
      if (taken.any((range) => start < range.$2 && end > range.$1)) {
        continue;
      }
      taken.add((start, end));
      chosen.add((start, hit.$3));
    }
    chosen.sort((a, b) => a.$1.compareTo(b.$1));
    return chosen.map((c) => c.$2).take(2).toList(growable: false);
  }

  List<String> _leaguesIn(String normalized) {
    final padded = ' $normalized ';
    final hits = <(int, String)>[];
    leagueAliases.forEach((key, aliases) {
      for (final alias in aliases) {
        final found = _findPhrase(padded, normalize(alias));
        if (found != null) {
          hits.add((found.$1, key));
          break;
        }
      }
    });
    hits.sort((a, b) => a.$1.compareTo(b.$1));
    final seen = <String>{};
    return hits
        .map((h) => h.$2)
        .where(seen.add)
        .take(2)
        .toList(growable: false);
  }

  List<AnalysisCinemaWork> _cinemaIn(
      String normalized, List<AnalysisCinemaWork> libraryWorks) {
    final hits = <(int, AnalysisCinemaWork)>[];
    for (final work in libraryWorks) {
      final title = normalize(work.title);
      if (title.length < 3) continue;
      final index = normalized.indexOf(title);
      if (index >= 0) hits.add((index, work));
    }
    hits.sort((a, b) => a.$1.compareTo(b.$1));
    return hits.map((h) => h.$2).take(2).toList(growable: false);
  }

  static const Set<String> _unknownNameStopWords = <String>{
    'the',
    'best',
    'player',
    'players',
    'stats',
    'stat',
    'football',
    'season',
    'career',
    'goals',
    'this',
    'statistics',
    'assists',
    'appearances',
    'who',
    'is',
    'better',
    'compare',
    'comparison',
  };

  /// زوج أسماء لاتينية غير معروفة من صيغة مقارنة صريحة حصراً:
  /// «قارن بين harry kane و son heung-min» أو «harry kane vs son».
  /// كل اسم 1-4 كلمات لاتينية؛ غير ذلك null.
  List<AssistantPlayer>? _unknownEnglishPair(String normalized) {
    const namePattern = r"([a-z][a-z'\-]+(?: [a-z][a-z'\-]+){0,3})";
    final patterns = <RegExp>[
      RegExp('قارن بين $namePattern و $namePattern'),
      RegExp('مقارنه بين $namePattern و $namePattern'),
      RegExp('$namePattern vs $namePattern'),
    ];
    for (final pattern in patterns) {
      final match = pattern.firstMatch(normalized);
      if (match == null) continue;
      final first = _cleanUnknownName(match.group(1)!);
      final second = _cleanUnknownName(match.group(2)!);
      if (first == null || second == null || first == second) continue;
      return <AssistantPlayer>[
        AssistantPlayer(
            arabicName: first,
            englishName: first,
            aliases: <String>[first.toLowerCase()]),
        AssistantPlayer(
            arabicName: second,
            englishName: second,
            aliases: <String>[second.toLowerCase()]),
      ];
    }
    return null;
  }

  String? _cleanUnknownName(String raw) {
    final words = raw
        .split(' ')
        .where((w) => w.isNotEmpty && !_unknownNameStopWords.contains(w))
        .toList(growable: false);
    if (words.isEmpty || words.length > 4) return null;
    if (words.any((w) => w.replaceAll(RegExp(r"['\-]"), '').length < 2)) {
      return null;
    }
    // تكبير أول حرف فقط: «Heung-min» لا «Heung-Min».
    String titleWord(String word) =>
        word.isEmpty ? word : '${word[0].toUpperCase()}${word.substring(1)}';
    return words.map(titleWord).join(' ');
  }

  /// لاعب إنجليزي غير معروف بصيغة إحصائيات صريحة حصراً:
  /// «احصائيات Harry Kane هذا الموسم» أو «Harry Kane stats».
  /// هوية الصفحة تُتحقق قبل أي رقم، فالاسم الخاطئ لا ينتج أرقاماً.
  AssistantPlayer? _unknownEnglishStatsPlayer(String normalized) {
    const namePattern = r"([a-z][a-z'\-]+(?: [a-z][a-z'\-]+){0,3})";
    final patterns = <RegExp>[
      RegExp('(?:احصائيات|احصاييات|احصائيه|احصاييه|ارقام) $namePattern'),
      RegExp('(?:stats|statistics) (?:of|for) $namePattern'),
      RegExp('$namePattern (?:stats|statistics)(?: this season)?\$'),
    ];
    for (final pattern in patterns) {
      final match = pattern.firstMatch(normalized);
      if (match == null) continue;
      final name = _cleanUnknownName(match.group(1)!);
      if (name == null) continue;
      return AssistantPlayer(
        arabicName: name,
        englishName: name,
        aliases: <String>[name.toLowerCase()],
      );
    }
    return null;
  }

  /// كشف طلب تحليل/مقارنة من نص (مطبّع أو خام). يعيد null إن لم يكن
  /// الطلب تحليلاً صريحاً أو لم يُعرف موضوعه — لا سرقة لقصد آخر.
  AnalysisRequest? detect(
    String text, {
    List<AnalysisCinemaWork> libraryWorks = const <AnalysisCinemaWork>[],
  }) {
    final normalized = normalize(text);
    if (normalized.isEmpty || !_hasSignal(normalized)) return null;
    final compareSignal = normalized.contains('قارن') ||
        normalized.contains('مقارنه') ||
        normalized.contains('الافضل') ||
        normalized.contains('افضل من') ||
        normalized.contains('احسن من') ||
        normalized.contains('اقوي');
    final matchSignal = normalized.contains('مباراه') ||
        normalized.contains('مواجهه') ||
        normalized.contains('ضد') ||
        normalized.contains(' vs ') ||
        normalized.contains('يفوز') ||
        normalized.contains('توقع');

    final cinema = _cinemaIn(normalized, libraryWorks);
    if (cinema.length >= 2) {
      return AnalysisRequest(
          kind: AnalysisKind.cinemaComparison,
          rawText: text,
          cinemaWorks: cinema);
    }
    if (cinema.length == 1 &&
        (normalized.contains('فلم') ||
            normalized.contains('فيلم') ||
            normalized.contains('مسلسل') ||
            normalized.contains('انمي') ||
            compareSignal ||
            normalized.contains('حلل') ||
            normalized.contains('تحليل'))) {
      return AnalysisRequest(
          kind: AnalysisKind.cinemaWork, rawText: text, cinemaWorks: cinema);
    }

    final players = _playersIn(normalized);
    if (players.length >= 2) {
      return AnalysisRequest(
          kind: AnalysisKind.playerComparison, rawText: text, players: players);
    }

    // إحصائيات لاعب إنجليزي غير معروف بصيغة صريحة: نفس مسار
    // الأرقام المفتوحة المتحققة، لا بحثاً عاماً بطيئاً.
    if (players.isEmpty) {
      final unknownStats = _unknownEnglishStatsPlayer(normalized);
      if (unknownStats != null) {
        return AnalysisRequest(
            kind: AnalysisKind.player,
            rawText: text,
            players: <AssistantPlayer>[unknownStats]);
      }
    }
    // «احصائيات ريال مدريد/المباراة» وحدها ليست تحليلاً: مسار
    // الإحصائيات القائم يملك الترتيب وإحصائيات المباراة، فلا سرقة.
    final statsOnly = _analysisSignals
        .where((signal) => !const <String>{
              'احصائيات',
              'احصاييات',
              'احصائيه',
              'احصاييه',
              'ارقام',
              'statistics',
              'stats',
            }.contains(signal))
        .every((signal) => !' $normalized '.contains(signal));
    if (statsOnly && players.isEmpty && cinema.isEmpty) return null;

    final leagues = _leaguesIn(normalized);
    if (leagues.length >= 2) {
      return AnalysisRequest(
          kind: AnalysisKind.leagueComparison,
          rawText: text,
          leagueKeys: leagues);
    }

    final teams = _teamsIn(normalized);
    if (teams.length >= 2) {
      return AnalysisRequest(
        kind: matchSignal && !compareSignal
            ? AnalysisKind.match
            : AnalysisKind.teamComparison,
        rawText: text,
        teams: teams,
      );
    }
    // اسمان إنجليزيان غير معروفين بصيغة صريحة «قارن بين X و Y» أو
    // «X vs Y» فقط، وبعد استبعاد المعروفين/الأندية/الدوريات/السينما
    // حتى لا تُسرق قصد آخر؛ هوية كل اسم تُتحقق من صفحته قبل أي رقم.
    final unknownPair = _unknownEnglishPair(normalized);
    if (unknownPair != null) {
      return AnalysisRequest(
          kind: AnalysisKind.playerComparison,
          rawText: text,
          players: unknownPair);
    }
    if (players.length == 1 && teams.isEmpty) {
      return AnalysisRequest(
          kind: AnalysisKind.player, rawText: text, players: players);
    }
    if (teams.length == 1) {
      return AnalysisRequest(
          kind: AnalysisKind.team,
          rawText: text,
          teams: teams,
          players: players);
    }
    if (players.length == 1) {
      return AnalysisRequest(
          kind: AnalysisKind.player, rawText: text, players: players);
    }
    return null;
  }

  // ------------------------------------------------------------------
  // التنفيذ
  // ------------------------------------------------------------------

  /// كشف + تنفيذ بخطوة واحدة؛ null إن لم يكن الطلب تحليلاً.
  Future<AnalysisResult?> analyze(
    String text, {
    List<AnalysisCinemaWork> libraryWorks = const <AnalysisCinemaWork>[],
    AnalysisAppLink? appLink,
  }) async {
    final request = detect(text, libraryWorks: libraryWorks);
    if (request == null) return null;
    return run(request, appLink: appLink);
  }

  Future<AnalysisResult> run(
    AnalysisRequest request, {
    AnalysisAppLink? appLink,
  }) async {
    final linkKey =
        '${appLink?.channelName ?? ''}|${appLink?.cinemaWork?.title ?? ''}';
    final cacheKey = '${request.signature}#$linkKey';
    final cached = _resultCache[cacheKey];
    if (cached != null && _now().difference(cached.$1) < cacheTtl) {
      final r = cached.$2;
      return AnalysisResult(
        kind: r.kind,
        text: r.text,
        factsUsed: r.factsUsed,
        usedModel: r.usedModel,
        groundedSources: r.groundedSources,
        fromCache: true,
        comparisonCard: r.comparisonCard,
      );
    }

    // مقارنتا اللاعبين/الأندية: بطاقة جدول بأرقام مثبتة وخلاصة محلية
    // محسوبة منها (بلا نموذج وبلا حصة)، أو اعتراف صادق عند تعذر طرف.
    if (request.kind == AnalysisKind.playerComparison &&
        request.players.length >= 2) {
      final result = await _playerComparisonResult(request);
      _resultCache[cacheKey] = (_now(), result);
      return result;
    }
    if (request.kind == AnalysisKind.teamComparison &&
        request.teams.length >= 2) {
      final result = await _teamComparisonResult(request);
      if (result != null) {
        _resultCache[cacheKey] = (_now(), result);
        return result;
      }
      // تعذر جدول أحد الناديين: يسقط للتحليل العام بالحقائق المتاحة
      // أدناه بدل بطاقة ناقصة مضللة.
    }

    final (facts, groundedSources) = await _gatherFacts(request);
    final linkLine = _appLinkLine(request, appLink, facts);
    final allFacts = <String>[...facts, if (linkLine != null) linkLine];

    String? modelText;
    if (allFacts.isNotEmpty) {
      modelText = await _composeWithModel(request, allFacts);
    }
    final text = modelText ?? _composeLocally(request, facts, linkLine);
    final result = AnalysisResult(
      kind: request.kind,
      text: _sanitize(text),
      factsUsed: List<String>.unmodifiable(allFacts),
      usedModel: modelText != null,
      groundedSources: groundedSources
          .map(_sanitize)
          .where((s) => s.trim().isNotEmpty)
          .toList(growable: false),
    );
    _resultCache[cacheKey] = (_now(), result);
    return result;
  }

  String? _appLinkLine(
      AnalysisRequest request, AnalysisAppLink? appLink, List<String> facts) {
    final parts = <String>[];
    final channel = appLink?.channelName?.trim();
    if (channel != null && channel.isNotEmpty) {
      parts.add('القناة الناقلة بالتطبيق: $channel');
    }
    final work = appLink?.cinemaWork;
    if (work != null && work.inLibrary) {
      parts.add('«${work.title}» موجود بمكتبة السينما بالتطبيق');
    }
    if (parts.isEmpty) return null;
    return parts.join('، ');
  }

  // ------------------------------------------------------------------
  // جمع الحقائق
  // ------------------------------------------------------------------

  Future<(List<String>, List<String>)> _gatherFacts(
      AnalysisRequest request) async {
    final cached = _factsCache[request.signature];
    if (cached != null && _now().difference(cached.$1) < cacheTtl) {
      return (cached.$2, cached.$3);
    }
    final facts = <String>[];
    final sources = <String>[];
    switch (request.kind) {
      case AnalysisKind.team:
        if (request.players.isEmpty) {
          facts.addAll(await _teamFacts(request.teams.first));
        } else {
          // حقائق الفريق واللاعب مستقلة: بالتوازي لا متسلسلة.
          final both = await Future.wait<Object>(<Future<Object>>[
            _teamFacts(request.teams.first),
            _playerFacts(request.players.first),
          ]);
          facts.addAll(both[0] as List<String>);
          final playerResult = both[1] as (List<String>, List<String>);
          facts.addAll(playerResult.$1);
          sources.addAll(playerResult.$2);
        }
      case AnalysisKind.match:
      case AnalysisKind.teamComparison:
        final both = await Future.wait(<Future<List<String>>>[
          _teamFacts(request.teams[0], includeNext: true),
          _teamFacts(request.teams[1], includeNext: true),
        ]);
        facts
          ..addAll(both[0])
          ..addAll(both[1]);
        final headToHead = await _headToHeadFact(request.teams);
        if (headToHead != null) facts.add(headToHead);
      case AnalysisKind.player:
        final (playerFacts, playerSources) =
            await _playerFacts(request.players.first);
        facts.addAll(playerFacts);
        sources.addAll(playerSources);
      case AnalysisKind.playerComparison:
        final allPlayers = await Future.wait(
            request.players.map(_playerFacts).toList(growable: false));
        for (final (playerFacts, playerSources) in allPlayers) {
          facts.addAll(playerFacts);
          sources.addAll(playerSources);
        }
      case AnalysisKind.leagueComparison:
        final allLeagues = await Future.wait(
            request.leagueKeys.map(_leagueFacts).toList(growable: false));
        for (final leagueFacts in allLeagues) {
          facts.addAll(leagueFacts);
        }
      case AnalysisKind.cinemaWork:
      case AnalysisKind.cinemaComparison:
        for (final work in request.cinemaWorks) {
          facts.add(_cinemaFactLine(work));
        }
        final needsGrounded = request.cinemaWorks
            .any((w) => w.rating == null || w.description.trim().isEmpty);
        if (needsGrounded) {
          final titles =
              request.cinemaWorks.map((w) => '«${w.title}»').join(' و');
          final grounded = await _grounded(
              'ابحث عن $titles: سنة الإصدار، التقييم، النوع، ونبذة قصيرة '
              'بلا حرق للأحداث. أجب بالعربية وبأرقام مؤكدة فقط.');
          if (grounded != null) {
            facts.add('معلومات بحث مُسند: ${grounded.text.trim()}');
            sources.addAll(grounded.sourceNames);
          }
        }
    }
    final cleanFacts = facts
        .map(_sanitize)
        .where((f) => f.trim().isNotEmpty)
        .toList(growable: false);
    _factsCache[request.signature] = (_now(), cleanFacts, sources);
    return (cleanFacts, sources);
  }

  Future<T?> _guard<T>(Future<T?> future) async {
    try {
      return await future.timeout(factTimeout);
    } catch (_) {
      return null;
    }
  }

  Future<SportsResultFact?> _resultFor(AssistantTeam team) =>
      _guard((_resultForOverride ?? _facts.resultFor)(team));

  Future<SportsResultFact?> _nextMatchFor(AssistantTeam team) =>
      _guard((_nextMatchOverride ?? _facts.nextMatchFact)(team));

  Future<List<LeagueStandingEntry>> _standingsFor(String leagueKey) async {
    final entries =
        await _guard((_standingsOverride ?? _facts.standings)(leagueKey));
    return entries ?? const <LeagueStandingEntry>[];
  }

  Future<List<MatchStatLine>> _statsFor(SportsResultFact fact) async {
    final stats =
        await _guard((_statsOverride ?? _facts.matchStatistics)(fact));
    return stats ?? const <MatchStatLine>[];
  }

  String _baghdadTime(DateTime utc) {
    final local = utc.toUtc().add(const Duration(hours: 3));
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(local.day)}/${two(local.month)} الساعة '
        '${two(local.hour)}:${two(local.minute)} بتوقيت بغداد';
  }

  String _resultLine(String label, SportsResultFact fact) {
    final buffer = StringBuffer(label);
    if (fact.hasScore) {
      buffer.write(': ${fact.homeTeam} ${fact.homeScore} - '
          '${fact.awayScore} ${fact.awayTeam}');
    } else {
      buffer.write(': ${fact.homeTeam} × ${fact.awayTeam}');
    }
    if (fact.league.trim().isNotEmpty) buffer.write(' (${fact.league})');
    switch (fact.state) {
      case 'live':
        buffer.write('، جارية الآن');
        if (fact.clockLabel != null && fact.clockLabel!.isNotEmpty) {
          buffer.write(' (${fact.clockLabel})');
        }
      case 'finished':
        buffer.write('، انتهت');
      default:
        buffer.write('، موعدها ${_baghdadTime(fact.kickoffUtc)}');
    }
    if (fact.scorers.isNotEmpty) {
      buffer.write('، المسجلون: ${fact.scorers.join('، ')}');
    }
    if (fact.tvChannels.isNotEmpty) {
      buffer.write('، القنوات الناقلة بالتطبيق: ${fact.tvChannels.join('، ')}');
    }
    if (fact.conflictNote != null) buffer.write('. ${fact.conflictNote}');
    return buffer.toString();
  }

  /// صف الفريق بعينه من جدول دوريه بأفضل مطابقة اسم؛ null إن لم
  /// يطابق أي صف (لا يُنسب مركز فريق آخر له أبداً).
  LeagueStandingEntry? _bestStandingEntry(
      AssistantTeam team, List<LeagueStandingEntry> entries) {
    LeagueStandingEntry? entry;
    var bestScore = -1;
    for (final candidate in entries) {
      final score = team.standingsMatchScore(candidate.teamName);
      if (score > bestScore) {
        bestScore = score;
        entry = candidate;
      }
    }
    return bestScore >= 0 ? entry : null;
  }

  /// (صف الترتيب، متصدر الدوري) لفريق من جدول دوريه الحي القائم.
  Future<(LeagueStandingEntry?, LeagueStandingEntry?)> _standingEntryFor(
      AssistantTeam team) async {
    final leagueKey = team.leagueKey;
    if (leagueKey == null) return (null, null);
    final entries = await _standingsFor(leagueKey);
    if (entries.isEmpty) return (null, null);
    return (_bestStandingEntry(team, entries), entries.first);
  }

  /// حقائق فريق: ترتيبه بعينه، آخر نتيجة، القادمة، إحصائيات آخر مباراة.
  Future<List<String>> _teamFacts(AssistantTeam team,
      {bool includeNext = true}) async {
    final facts = <String>[];
    final leagueKey = team.leagueKey;
    final results = await Future.wait<Object?>(<Future<Object?>>[
      leagueKey == null
          ? Future<Object?>.value(null)
          : _standingsFor(leagueKey),
      _resultFor(team),
      includeNext ? _nextMatchFor(team) : Future<Object?>.value(null),
    ]);
    final entries = results[0] as List<LeagueStandingEntry>?;
    if (entries != null && entries.isNotEmpty && leagueKey != null) {
      final entry = _bestStandingEntry(team, entries);
      if (entry != null) {
        final leader = entries.first;
        final gap = leader.points - entry.points;
        facts.add('${team.arabicName} بالمركز ${entry.rank} في '
            '${leagueArabicNames[leagueKey] ?? leagueKey}: '
            '${entry.points} نقطة من ${entry.played} مباراة '
            '(${entry.wins} فوز، ${entry.draws} تعادل، ${entry.losses} خسارة)، '
            'فارق الأهداف ${entry.goalDifference >= 0 ? '+' : ''}'
            '${entry.goalDifference}'
            '${entry.rank == 1 ? '، وهو المتصدر' : '، بفارق $gap نقطة عن المتصدر ${leader.teamName}'}');
      }
    }
    final last = results[1] as SportsResultFact?;
    if (last != null) {
      facts.add(_resultLine('آخر مباراة لـ${team.arabicName}', last));
      if (last.state != 'scheduled') {
        final stats = await _statsFor(last);
        if (stats.isNotEmpty) {
          final statsLine = stats
              .map((s) => '${s.label} ${s.homeValue}-${s.awayValue}')
              .join('، ');
          facts.add('إحصائيات تلك المباراة (${last.homeTeam} × '
              '${last.awayTeam}): $statsLine');
        }
      }
    }
    final next = results[2] as SportsResultFact?;
    if (next != null && (last == null || next.kickoffUtc != last.kickoffUtc)) {
      facts.add(_resultLine('المباراة القادمة لـ${team.arabicName}', next));
    }
    return facts;
  }

  /// مواجهة مباشرة قادمة/أخيرة بين الفريقين إن ظهرت بجدول أيٍّ منهما.
  Future<String?> _headToHeadFact(List<AssistantTeam> teams) async {
    final candidates = await Future.wait(<Future<SportsResultFact?>>[
      _nextMatchFor(teams[0]),
      _resultFor(teams[0]),
    ]);
    for (final fact in candidates) {
      if (fact == null) continue;
      final involvesBoth = (teams[0].matchesEnglishName(fact.homeTeam) ||
              teams[0].matchesEnglishName(fact.awayTeam)) &&
          (teams[1].matchesEnglishName(fact.homeTeam) ||
              teams[1].matchesEnglishName(fact.awayTeam));
      if (involvesBoth) {
        return _resultLine(
            'المواجهة المباشرة بين ${teams[0].arabicName} و'
            '${teams[1].arabicName}',
            fact);
      }
    }
    return null;
  }

  /// حقائق دوري من جدول ترتيبه: المتصدر، فارق القمة، معدل النقاط.
  Future<List<String>> _leagueFacts(String leagueKey) async {
    final entries = await _standingsFor(leagueKey);
    final name = leagueArabicNames[leagueKey] ?? leagueKey;
    if (entries.isEmpty) return const <String>[];
    final leader = entries.first;
    final fourth = entries.length >= 4 ? entries[3] : entries.last;
    final totalPoints = entries.fold<int>(0, (sum, e) => sum + e.points);
    final average = (totalPoints / entries.length).toStringAsFixed(1);
    final facts = <String>[
      '$name: ${entries.length} فريقاً، المتصدر ${leader.teamName} '
          'بـ${leader.points} نقطة من ${leader.played} مباراة، '
          'والرابع ${fourth.teamName} بـ${fourth.points} نقطة '
          '(فارق القمة ${leader.points - fourth.points} نقطة)، '
          'ومعدل نقاط الفرق $average نقطة',
    ];
    final topScorerGap = entries
        .map((e) => e.goalDifference)
        .fold<int>(0, (a, b) => a > b ? a : b);
    facts.add('أعلى فارق أهداف في $name هو +$topScorerGap');
    return facts;
  }

  /// حقائق لاعب: أرقام صفحات إحصائيات مفتوحة بلا مفتاح أولاً،
  /// وخلفية ويكيبيديا العربية، وبحث مُسند فقط عند نقص الأرقام
  /// (ترشيداً لحصة المفاتيح) أو لغياب أي حقيقة.
  /// سطر/سطور حقائق لاعب سريعة لسؤال جانب أو إحصائيات: أرقام
  /// مفتوحة متحققة فقط، بلا صياغة نموذج وبلا ملخص موسوعي إلا
  /// لجانب تعريفي. هذا هو مسار «احصائيات لامين هذا الموسم»:
  /// مصدرا الأرقام بالتوازي، وكاش، وبحث مُسند فقط إن غاب الموسم.
  Future<List<String>> playerFactLines(
    AssistantPlayer player, {
    bool includeBio = false,
  }) async {
    final statsFuture =
        _playerStats(player, allowGrounded: true, requireSeason: !includeBio);
    final wikiFuture = includeBio
        ? _wikipediaSummary(player.arabicName)
        : Future<String?>.value(null);
    final both = await Future.wait<Object?>(<Future<Object?>>[
      statsFuture,
      wikiFuture,
    ]);
    final stats = both[0] as _PlayerStats?;
    final wiki = both[1] as String?;
    final facts = <String>[];
    if (stats != null &&
        (stats.hasNumericCore ||
            stats.club != null ||
            stats.age != null ||
            stats.position != null)) {
      facts.add(_playerStatsFactLine(player, stats));
    }
    if (wiki != null) facts.add('${player.arabicName}: $wiki');
    return facts
        .map(_sanitize)
        .where((f) => f.trim().isNotEmpty)
        .toList(growable: false);
  }

  Future<(List<String>, List<String>)> _playerFacts(
      AssistantPlayer player) async {
    final facts = <String>[];
    final sources = <String>[];
    // الأرقام والملخص مستقلان: لا ينتظر أحدهما الآخر.
    final both = await Future.wait<Object?>(<Future<Object?>>[
      _playerStats(player),
      _wikipediaSummary(player.arabicName),
    ]);
    final stats = both[0] as _PlayerStats?;
    final wiki = both[1] as String?;
    if (stats != null &&
        (stats.hasNumericCore ||
            stats.club != null ||
            stats.age != null ||
            stats.position != null)) {
      facts.add(_playerStatsFactLine(player, stats));
    }
    if (wiki != null) facts.add('${player.arabicName}: $wiki');
    if (stats == null || !stats.hasNumericCore) {
      final grounded = await _grounded(
          'ابحث عن اللاعب ${player.arabicName} هذا الموسم: ناديه الحالي، '
          'عدد أهدافه وصناعاته ومبارياته إن توفرت بأرقام مؤكدة، وآخر '
          'أخباره المهمة. أجب بالعربية باختصار، ولا تذكر رقماً غير مؤكد.');
      if (grounded != null) {
        facts.add('معلومات بحث مُسند عن ${player.arabicName}: '
            '${grounded.text.trim()}');
        sources.addAll(grounded.sourceNames);
      }
    }
    return (facts, sources);
  }

  String _cinemaFactLine(AnalysisCinemaWork work) {
    final parts = <String>['«${work.title}»'];
    if (work.categoryLabel != null) parts.add(work.categoryLabel!);
    if (work.year != null) parts.add('سنة ${work.year}');
    if (work.rating != null) {
      parts.add('تقييمه ${work.rating!.toStringAsFixed(1)}');
    }
    if (work.genres.isNotEmpty) parts.add('نوعه ${work.genres.join('، ')}');
    if (work.description.trim().isNotEmpty) {
      final desc = work.description.trim();
      parts.add(
          'نبذته: ${desc.length > 280 ? '${desc.substring(0, 280)}…' : desc}');
    }
    parts.add(work.inLibrary
        ? 'موجود بمكتبة السينما بالتطبيق'
        : 'غير مؤكد وجوده بمكتبة التطبيق');
    return parts.join('، ');
  }

  // ------------------------------------------------------------------
  // أرقام اللاعبين: صفحات إحصائيات مفتوحة بلا مفتاح + احتياطات
  // ------------------------------------------------------------------

  String _playerStatsFactLine(AssistantPlayer player, _PlayerStats stats) {
    final parts = <String>[];
    final club = stats.club == null ? null : _arabicClubName(stats.club!);
    // هوية اللاعب الحالية بعناوين صريحة (ناديه/عمره/مركزه) حتى
    // تُجاب أسئلة المجال المعرفية من الأرقام المفتوحة نفسها، لا
    // من ذاكرة النموذج، وحتى يتحقق المستدعي أن الحقيقة تجيب
    // السؤال المطلوب بعينه قبل عرضها.
    final bio = <String>[
      if (club != null) 'ناديه الحالي: $club',
      if (stats.age != null) 'عمره: ${stats.age} سنة',
      if (stats.position != null && stats.position!.trim().isNotEmpty)
        'مركزه: ${_arabicPosition(stats.position!)}',
      if (stats.nationalTeam != null && stats.nationalTeam!.trim().isNotEmpty)
        'منتخبه: ${_arabicNationalName(stats.nationalTeam!)}',
      if (stats.height != null && stats.height!.trim().isNotEmpty)
        'طوله: ${stats.height}',
    ];
    parts.add(
        '${player.arabicName}${bio.isEmpty ? '' : ' — ${bio.join('، ')}'}');
    if (stats.hasSeasonCore) {
      parts.add('هذا الموسم ${stats.seasonApps} مباراة'
          '${stats.seasonMinutes == null ? '' : ' و${stats.seasonMinutes} دقيقة'}، '
          '${stats.seasonGoals} هدف و${stats.seasonAssists} صناعة'
          '${stats.rating == null ? '' : '، تقييمه ${stats.rating!.toStringAsFixed(2)}'}');
    }
    if (stats.careerGoals != null && stats.careerAssists != null) {
      parts.add('بالمسيرة ${stats.careerGoals} هدف و'
          '${stats.careerAssists} صناعة'
          '${stats.internationalApps == null ? '' : ' و${stats.internationalApps} مباراة دولية'}'
          '${stats.trophies == null ? '' : ' و${stats.trophies} لقب'}');
    } else if (stats.leagueApps != null && stats.leagueGoals != null) {
      parts.add('بالدوري عبر مسيرته ${stats.leagueApps} مباراة و'
          '${stats.leagueGoals} هدف'
          '${stats.internationalApps == null ? '' : '، ودولياً ${stats.internationalApps} مباراة'}'
          '${stats.intlGoals == null ? '' : ' و${stats.intlGoals} هدف'}');
    }
    return parts.join(': ');
  }

  /// أرقام لاعب من صفحات مفتوحة بلا مفتاح: صفحة إحصائيات
  /// موسم/مسيرة وinfobox ويكيبيديا الإنجليزية بالتوازي (لا
  /// متسلسلتين)، ثم بحث مُسند مقيد إن سُمح ولسّا ناقصاً.
  /// النجاح يُكاش 30 دقيقة والتعذر مدة الكاش القصيرة، والطلبات
  /// المتزامنة للاعب نفسه تُدمج بطلب شبكة واحد.
  Future<_PlayerStats?> _playerStats(
    AssistantPlayer player, {
    bool allowGrounded = false,
    bool requireSeason = false,
  }) async {
    final key = (player.englishName ?? player.arabicName).toLowerCase();
    final cached = _playerStatsCache[key];
    if (cached != null) {
      final ttl = cached.$2 == null
          ? cacheTtl
          : (cacheTtl > const Duration(minutes: 30)
              ? cacheTtl
              : const Duration(minutes: 30));
      if (_now().difference(cached.$1) < ttl) {
        var stats = cached.$2;
        if (allowGrounded &&
            (stats == null ||
                (requireSeason
                    ? !stats.hasSeasonCore
                    : !stats.hasNumericCore))) {
          final grounded = await _groundedPlayerStats(player);
          if (grounded != null) {
            if (stats == null) {
              stats = grounded;
            } else {
              stats.fillFrom(grounded);
            }
            _playerStatsCache[key] = (_now(), stats);
          }
        }
        return stats;
      }
    }
    final inFlight = _playerStatsInFlight[key];
    if (inFlight != null) {
      final stats = await inFlight;
      if (allowGrounded &&
          (stats == null ||
              (requireSeason ? !stats.hasSeasonCore : !stats.hasNumericCore))) {
        final grounded = await _groundedPlayerStats(player);
        if (grounded != null) {
          if (stats == null) {
            _playerStatsCache[key] = (_now(), grounded);
            return grounded;
          }
          stats.fillFrom(grounded);
          _playerStatsCache[key] = (_now(), stats);
        }
      }
      return stats;
    }
    final future = () async {
      // المصدران مستقلان ويكملان بعضهما (موسم/مسيرة + عمر/طول/
      // نادٍ): تشغيلهما معاً يختصر زمن الرد إلى الأبطأ منهما فقط
      // بدل مجموعهما، وهو الفرق الأكبر على اتصال بطيء.
      final both = await Future.wait<_PlayerStats?>(<Future<_PlayerStats?>>[
        _futbalyStats(player),
        _wikipediaInfoboxStats(player),
      ]);
      var stats = both[0];
      final wiki = both[1];
      if (wiki != null) {
        if (stats == null) {
          stats = wiki;
        } else {
          stats.fillFrom(wiki);
        }
      }
      _playerStatsCache[key] = (_now(), stats);
      return stats;
    }();
    _playerStatsInFlight[key] = future;
    try {
      var stats = await future;
      if (allowGrounded &&
          (stats == null ||
              (requireSeason ? !stats.hasSeasonCore : !stats.hasNumericCore))) {
        final grounded = await _groundedPlayerStats(player);
        if (grounded != null) {
          if (stats == null) {
            stats = grounded;
          } else {
            stats.fillFrom(grounded);
          }
          _playerStatsCache[key] = (_now(), stats);
        }
      }
      return stats;
    } finally {
      if (identical(_playerStatsInFlight[key], future)) {
        _playerStatsInFlight.remove(key);
      }
    }
  }

  Future<String?> _fetchPage(String host, String path,
      {Map<String, String>? query, Duration? timeout}) async {
    try {
      final uri = Uri.https(host, path, query);
      final body = await _fetchJson(uri).timeout(timeout ?? factTimeout);
      return body.trim().isEmpty ? null : body;
    } catch (_) {
      return null;
    }
  }

  List<String> _slugCandidates(String englishName) {
    final folded = _accentFold(englishName);
    final tokens = folded.split(' ').where((t) => t.isNotEmpty).toList();
    if (tokens.isEmpty) return const <String>[];
    final candidates = <String>[tokens.join('-')];
    if (tokens.length >= 2) {
      final last = tokens.last;
      if (last.length >= 4 && last != 'junior') candidates.add(last);
      final first = tokens.first;
      if (tokens.length == 2 && first.length >= 5) candidates.add(first);
    }
    return candidates.toSet().toList(growable: false);
  }

  /// مهلة صفحات اللاعب المفتوحة: 8 ثوانٍ كحد أقصى حتى لا يحبس
  /// مصدر ميت الرد كله على اتصال بطيء؛ المصدر الآخر يعمل بالتوازي.
  Duration get _playerPageTimeout => factTimeout > const Duration(seconds: 8)
      ? const Duration(seconds: 8)
      : factTimeout;

  Future<_PlayerStats?> _futbalyStats(AssistantPlayer player) async {
    final englishName = player.englishName;
    if (englishName == null || englishName.trim().isEmpty) return null;
    for (final slug in _slugCandidates(englishName)) {
      final body = await _fetchPage('futbaly.com', '/players/$slug',
          timeout: _playerPageTimeout);
      if (body == null) continue;
      final stats = _parseFutbalyPage(body, englishName);
      if (stats != null) return stats;
    }
    return null;
  }

  /// تحليل صفحة لاعب منظمة: جملة موسم «made X appearances ... played
  /// Y minutes ... with G goals and A assists ... average match
  /// rating» وجملة مسيرة «Across his career he has X appearances,
  /// G goals and A assists, C caps ... T trophies» ونادٍ/مركز/منتخب.
  /// تُرفض الصفحة إن لم يظهر اسم اللاعب بمقدمتها أو أرقامها غير معقولة.
  _PlayerStats? _parseFutbalyPage(String html, String englishName) {
    final text = _stripHtml(html);
    if (!_identityInHead(text, englishName)) return null;
    final stats = _PlayerStats();

    final intro = RegExp(
      r'\(([^,()]{2,40}),\s*([^()]{2,40})\)\s+plays for\s+(.+?)\s+in the\s+[^.]+\.',
      caseSensitive: false,
    ).firstMatch(text);
    if (intro != null) {
      stats.position = _cleanName(intro.group(1));
      stats.nationalTeam = _cleanName(intro.group(2));
      stats.club = _cleanName(intro.group(3));
    }

    final season = RegExp(
      r'This season (?:he|she) has made ([\d,]+) appearances?'
      r'(?:\s*\([\d,]+ starts?\))?\s+and played ([\d,]+) minutes'
      r'[^.]*?\bwith ([\d,]+) goals? and ([\d,]+) assists?',
      caseSensitive: false,
    ).firstMatch(text);
    if (season != null) {
      stats.seasonApps = _saneInt(_parseIntToken(season.group(1)), 0, 90);
      stats.seasonMinutes = _saneInt(_parseIntToken(season.group(2)), 0, 10000);
      stats.seasonGoals = _saneInt(_parseIntToken(season.group(3)), 0, 130);
      stats.seasonAssists = _saneInt(_parseIntToken(season.group(4)), 0, 130);
    } else {
      final alt = RegExp(
        r'has played ([\d,]+) minutes in ([\d,]+) appearances? this season'
        r',?\s+with ([\d,]+) goals? and ([\d,]+) assists?',
        caseSensitive: false,
      ).firstMatch(text);
      if (alt != null) {
        stats.seasonMinutes = _saneInt(_parseIntToken(alt.group(1)), 0, 10000);
        stats.seasonApps = _saneInt(_parseIntToken(alt.group(2)), 0, 90);
        stats.seasonGoals = _saneInt(_parseIntToken(alt.group(3)), 0, 130);
        stats.seasonAssists = _saneInt(_parseIntToken(alt.group(4)), 0, 130);
      }
    }
    final rating = RegExp(r'average match rating is\s*(\d+(?:\.\d+)?)',
            caseSensitive: false)
        .firstMatch(text);
    if (rating != null) {
      final value = double.tryParse(rating.group(1)!);
      if (value != null && value >= 4 && value <= 10) stats.rating = value;
    }

    final career = RegExp(
      r'Across (?:his|her) career (?:he|she) has ([\d,]+) appearances?,'
      r'\s*([\d,]+) goals? and ([\d,]+) assists?'
      r'(?:,\s*([\d,]+) caps? for ([^,.]+?))?'
      r'(?:\s+and ([\d,]+) troph(?:y|ies))?\.',
      caseSensitive: false,
    ).firstMatch(text);
    if (career != null) {
      stats.careerApps = _saneInt(_parseIntToken(career.group(1)), 0, 1600);
      stats.careerGoals = _saneInt(_parseIntToken(career.group(2)), 0, 1300);
      stats.careerAssists = _saneInt(_parseIntToken(career.group(3)), 0, 900);
      stats.caps = _saneInt(_parseIntToken(career.group(4)), 0, 260);
      stats.nationalTeam ??= _cleanName(career.group(5));
      stats.trophies = _saneInt(_parseIntToken(career.group(6)), 0, 80);
    }

    return stats.hasNumericCore ? stats : null;
  }

  /// احتياط ويكيبيديا الإنجليزية: infobox (النادي الحالي/المركز/
  /// العمر/الطول/مباريات وأهداف الدوري والدولي بالمسيرة) عبر API
  /// عام بلا مفتاح يعيد HTML القسم الأول فقط.
  Future<_PlayerStats?> _wikipediaInfoboxStats(AssistantPlayer player) async {
    final englishName = player.englishName;
    if (englishName == null || englishName.trim().isEmpty) return null;
    final body = await _fetchPage('en.wikipedia.org', '/w/api.php',
        timeout: _playerPageTimeout,
        query: {
          'action': 'parse',
          'page': englishName,
          'prop': 'text',
          'section': '0',
          'format': 'json',
          'redirects': '1',
        });
    if (body == null) return null;
    var html = body;
    if (body.trimLeft().startsWith('{')) {
      try {
        final decoded = jsonDecode(body);
        final text = decoded is Map ? decoded['parse'] : null;
        final inner = text is Map ? text['text'] : null;
        final value = inner is Map ? inner['*'] : null;
        if (value is! String || value.isEmpty) return null;
        html = value;
      } catch (_) {
        return null;
      }
    }
    return _parseWikipediaInfobox(html, englishName);
  }

  _PlayerStats? _parseWikipediaInfobox(String html, String englishName) {
    final text = _stripHtml(html);
    if (!_identityInHead(text, englishName, headLength: 9000)) return null;
    final stats = _PlayerStats();
    String? section;
    var leagueApps = 0;
    var leagueGoals = 0;
    var leagueRows = 0;
    var intlApps = 0;
    var intlGoals = 0;
    var intlRows = 0;

    for (final rowMatch
        in RegExp(r'<tr[^>]*>(.*?)</tr>', dotAll: true, caseSensitive: false)
            .allMatches(html)) {
      final cells = RegExp(r'<t[hd][^>]*>(.*?)</t[hd]>',
              dotAll: true, caseSensitive: false)
          .allMatches(rowMatch.group(1)!)
          .map((c) => _stripHtml(c.group(1)!))
          .toList(growable: false);
      if (cells.isEmpty) continue;
      if (cells.length == 1) {
        final header = cells.first.toLowerCase();
        section = header == 'senior career'
            ? 'senior'
            : header == 'national team'
                ? 'national'
                : null;
        continue;
      }
      if (cells.length == 2) {
        final label = cells[0].toLowerCase();
        final value = cells[1].replaceAll(RegExp(r'\[\d+\]'), '').trim();
        if (label == 'current team') {
          stats.club ??= _cleanName(value);
        } else if (label.startsWith('position')) {
          stats.position ??= _cleanName(value.split(',').first);
        } else if (label == 'date of birth') {
          final age = RegExp(r'age\s*(\d{1,2})').firstMatch(value);
          stats.age ??= _saneInt(
              age == null ? null : int.tryParse(age.group(1)!), 14, 65);
        } else if (label == 'height') {
          final height = RegExp(r'(\d\.\d{2})\s*m').firstMatch(value);
          if (height != null) stats.height ??= '${height.group(1)} م';
        }
        continue;
      }
      if (cells.length >= 4 && section != null) {
        final apps = _saneInt(_parseIntToken(cells[2]), 0, 900);
        final goals = _saneInt(
            _parseIntToken(cells[3].replaceAll(RegExp(r'[()]'), '')), 0, 700);
        if (apps == null || goals == null) continue;
        if (section == 'senior') {
          leagueApps += apps;
          leagueGoals += goals;
          leagueRows++;
        } else {
          intlApps += apps;
          intlGoals += goals;
          intlRows++;
          stats.nationalTeam ??= _cleanName(cells[1]);
        }
      }
    }
    if (leagueRows > 0) {
      stats.leagueApps = _saneInt(leagueApps, 0, 1200);
      stats.leagueGoals = _saneInt(leagueGoals, 0, 1000);
      if (stats.leagueApps == null) stats.leagueGoals = null;
    }
    if (intlRows > 0) {
      stats.intlApps = _saneInt(intlApps, 0, 260);
      stats.intlGoals = _saneInt(intlGoals, 0, 200);
      if (stats.intlApps == null) stats.intlGoals = null;
    }
    if (!stats.hasNumericCore && stats.club == null) return null;
    return stats;
  }

  /// احتياط أخير: بحث مُسند بصيغة أسطر موسومة صارمة تُحلَّل أرقامها
  /// وتُفحص معقوليتها؛ أي رقم خارج الصيغة لا يدخل البطاقة أبداً.
  Future<_PlayerStats?> _groundedPlayerStats(AssistantPlayer player) async {
    final who = player.englishName == null
        ? player.arabicName
        : '${player.arabicName} (${player.englishName})';
    final reply = await _grounded(
        'ابحث عن اللاعب $who وأجب بالعربية بهذه الأسطر فقط، واكتب '
        '«غير مؤكد» بدل أي قيمة لا تجدها مؤكدة، ولا تخمّن أبداً:\n'
        'النادي: اسم ناديه الحالي\n'
        'المركز: مركزه\n'
        'مباريات هذا الموسم: عدد مبارياته بكل المسابقات مع النادي والمنتخب\n'
        'أهداف هذا الموسم: عدد أهدافه بكل المسابقات\n'
        'صناعات هذا الموسم: عدد صناعاته بكل المسابقات\n'
        'مباريات دولية: مجموع مبارياته مع منتخبه\n'
        'ألقاب: مجموع ألقابه الرسمية');
    if (reply == null) return null;
    final text = _latinDigits(reply.text);
    final stats = _PlayerStats()
      ..club = _groundedLine(text, 'النادي')
      ..position = _groundedLine(text, 'المركز')
      ..seasonApps = _groundedInt(text, 'مباريات هذا الموسم', 0, 90)
      ..seasonGoals = _groundedInt(text, 'أهداف هذا الموسم', 0, 130)
      ..seasonAssists = _groundedInt(text, 'صناعات هذا الموسم', 0, 130)
      ..caps = _groundedInt(text, 'مباريات دولية', 0, 260)
      ..trophies = _groundedInt(text, 'ألقاب', 0, 80)
      ..groundedSources.addAll(reply.sourceNames);
    if (stats.seasonGoals == null ||
        (stats.seasonApps == null && stats.seasonAssists == null)) {
      return null;
    }
    return stats;
  }

  String? _groundedLine(String text, String label) {
    final match = RegExp('$label\\s*[:：]\\s*([^\\n]+)').firstMatch(text);
    if (match == null) return null;
    final value = match.group(1)!.replaceAll('*', '').trim();
    if (value.isEmpty || value.contains('غير مؤكد') || value.length > 50) {
      return null;
    }
    return value;
  }

  int? _groundedInt(String text, String label, int min, int max) {
    final match = RegExp('$label\\s*[:：]\\s*([\\d,]+)').firstMatch(text);
    if (match == null) return null;
    return _saneInt(_parseIntToken(match.group(1)), min, max);
  }

  String _latinDigits(String text) {
    const arabic = '٠١٢٣٤٥٦٧٨٩';
    var result = text;
    for (var i = 0; i < arabic.length; i++) {
      result = result.replaceAll(arabic[i], '$i');
    }
    return result;
  }

  bool _identityInHead(String text, String englishName,
      {int headLength = 6000}) {
    final folded = _accentFold(text);
    final head =
        folded.length > headLength ? folded.substring(0, headLength) : folded;
    final name = _accentFold(englishName);
    if (name.isEmpty) return false;
    return ' $head '.contains(' $name ');
  }

  /// طيّ علامات لاتينية وأحرف كبيرة وترقيم لمقارنة الهوية والـslug.
  String _accentFold(String text) {
    var value = text.toLowerCase();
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
      'ğ': 'g',
      'ş': 's',
      'ı': 'i',
      'ž': 'z',
      'č': 'c',
      'ć': 'c',
      'š': 's',
      'đ': 'd',
      'ł': 'l',
      'ř': 'r',
      'ý': 'y',
    };
    accents.forEach((from, to) => value = value.replaceAll(from, to));
    return value.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
  }

  String _stripHtml(String html) {
    var text = html
        .replaceAll(
            RegExp(r'<script\b[^>]*>.*?</script>',
                dotAll: true, caseSensitive: false),
            ' ')
        .replaceAll(
            RegExp(r'<style\b[^>]*>.*?</style>',
                dotAll: true, caseSensitive: false),
            ' ')
        .replaceAll(RegExp(r'<[^>]+>'), ' ');
    text = text
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'");
    text = text.replaceAllMapped(RegExp(r'&#(\d+);'), (match) {
      final code = int.tryParse(match.group(1)!);
      return code == null ? ' ' : String.fromCharCode(code);
    });
    return text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  int? _parseIntToken(String? token) {
    if (token == null) return null;
    return int.tryParse(token.replaceAll(',', '').trim());
  }

  int? _saneInt(int? value, int min, int max) =>
      value == null || value < min || value > max ? null : value;

  String? _cleanName(String? raw) {
    if (raw == null) return null;
    final value = raw
        .replaceAll(RegExp(r'\[\d+\]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (value.isEmpty || value.length > 60) return null;
    return value;
  }

  String _arabicClubName(String club) {
    for (final team in assistantTeams) {
      if (!team.isNationalTeam && team.matchesEnglishName(club)) {
        return team.arabicName;
      }
    }
    return club;
  }

  String _arabicNationalName(String country) {
    const names = <String, String>{
      'france': 'فرنسا',
      'norway': 'النرويج',
      'england': 'إنجلترا',
      'spain': 'إسبانيا',
      'portugal': 'البرتغال',
      'argentina': 'الأرجنتين',
      'brazil': 'البرازيل',
      'germany': 'ألمانيا',
      'netherlands': 'هولندا',
      'belgium': 'بلجيكا',
      'egypt': 'مصر',
      'poland': 'بولندا',
      'croatia': 'كرواتيا',
      'italy': 'إيطاليا',
      'uruguay': 'الأوروغواي',
      'colombia': 'كولومبيا',
      'senegal': 'السنغال',
      'morocco': 'المغرب',
      'algeria': 'الجزائر',
      'tunisia': 'تونس',
      'iraq': 'العراق',
      'saudi arabia': 'السعودية',
      'japan': 'اليابان',
      'south korea': 'كوريا الجنوبية',
      'korea republic': 'كوريا الجنوبية',
      'united states': 'أمريكا',
      'mexico': 'المكسيك',
      'denmark': 'الدنمارك',
      'sweden': 'السويد',
      'austria': 'النمسا',
      'switzerland': 'سويسرا',
      'turkey': 'تركيا',
      'türkiye': 'تركيا',
      'wales': 'ويلز',
      'scotland': 'اسكتلندا',
      'ireland': 'إيرلندا',
      'nigeria': 'نيجيريا',
      'ghana': 'غانا',
      'cameroon': 'الكاميرون',
      'ivory coast': 'ساحل العاج',
      'serbia': 'صربيا',
      'ukraine': 'أوكرانيا',
      'russia': 'روسيا',
      'czech republic': 'التشيك',
      'czechia': 'التشيك',
      'hungary': 'هنغاريا',
      'greece': 'اليونان',
      'romania': 'رومانيا',
      'slovakia': 'سلوفاكيا',
      'slovenia': 'سلوفينيا',
      'georgia': 'جورجيا',
      'canada': 'كندا',
      'australia': 'أستراليا',
      'iran': 'إيران',
      'qatar': 'قطر',
      'united arab emirates': 'الإمارات',
      'jordan': 'الأردن',
      'lebanon': 'لبنان',
      'syria': 'سوريا',
      'palestine': 'فلسطين',
      'kuwait': 'الكويت',
      'oman': 'عُمان',
      'bahrain': 'البحرين',
      'yemen': 'اليمن',
      'libya': 'ليبيا',
      'sudan': 'السودان',
    };
    return names[country.trim().toLowerCase()] ?? country;
  }

  String _arabicPosition(String position) {
    final key = position.trim().toLowerCase();
    const names = <String, String>{
      'forward': 'مهاجم',
      'striker': 'مهاجم صريح',
      'centre-forward': 'مهاجم صريح',
      'center-forward': 'مهاجم صريح',
      'second striker': 'مهاجم ثانٍ',
      'winger': 'جناح',
      'left winger': 'جناح أيسر',
      'right winger': 'جناح أيمن',
      'midfielder': 'وسط',
      'attacking midfielder': 'وسط هجومي',
      'central midfielder': 'وسط',
      'defensive midfielder': 'وسط دفاعي',
      'left midfielder': 'وسط أيسر',
      'right midfielder': 'وسط أيمن',
      'defender': 'مدافع',
      'centre-back': 'قلب دفاع',
      'center-back': 'قلب دفاع',
      'full-back': 'ظهير',
      'left-back': 'ظهير أيسر',
      'right-back': 'ظهير أيمن',
      'wing-back': 'ظهير جناح',
      'goalkeeper': 'حارس مرمى',
      'مهاجم': 'مهاجم',
      'جناح': 'جناح',
      'وسط': 'وسط',
      'مدافع': 'مدافع',
      'حارس مرمى': 'حارس مرمى',
    };
    return names[key] ?? position;
  }

  // ------------------------------------------------------------------
  // صور مصغرة لبطاقة المقارنة: صورة لاعب/شعار نادٍ حقيقيان
  // ------------------------------------------------------------------

  /// صورة اللاعب من صفحة موسوعية مفتوحة بلا مفتاح، بعد تحقق
  /// عنوان الصفحة ووصفها حتى لا تظهر صورة شخص آخر. التعذر يعيد
  /// null فتعرض البطاقة بديلها الأنيق ولا تتأثر الأرقام.
  Future<String?> _playerImageUrl(AssistantPlayer player) {
    final englishName = player.englishName?.trim() ?? '';
    final cacheKey =
        'player:${englishName.isEmpty ? player.arabicName : englishName}'
            .toLowerCase();
    return _cachedComparisonImage(cacheKey, () async {
      if (englishName.isNotEmpty) {
        final image = await _wikipediaThumbnail(
          host: 'en.wikipedia.org',
          titles: <String>[englishName],
          scorePage: (title, description) {
            final foldedTitle = _accentFold(title);
            final foldedName = _accentFold(englishName);
            final exact = foldedTitle == foldedName;
            final contains = ' $foldedTitle '.contains(' $foldedName ');
            if (!exact && !contains) return -1;
            final desc = description.toLowerCase();
            final footballer = desc.contains('footballer') ||
                desc.contains('soccer player') ||
                desc.contains('football player');
            if (!exact && !footballer) return -1;
            return (exact ? 100 : 60) + (footballer ? 50 : 0);
          },
        );
        if (image != null) return image;
      }
      return _wikipediaThumbnail(
        host: 'ar.wikipedia.org',
        titles: <String>[player.arabicName],
        scorePage: (title, description) {
          final normalizedTitle = AssistantTeam.normalizeArabicName(title);
          final normalizedName =
              AssistantTeam.normalizeArabicName(player.arabicName);
          if (!normalizedTitle.contains(normalizedName)) return -1;
          final desc = AssistantTeam.normalizeArabicName(description);
          final footballer = desc.contains('لاعب كره قدم') ||
              desc.contains('لاعبه كره قدم') ||
              desc.contains('حارس مرمي');
          return footballer ? 120 : -1;
        },
      );
    });
  }

  /// شعار النادي من صف الترتيب الحي نفسه أولاً (بيانات التطبيق
  /// القائمة)، وإن غاب أو لم يكن صورة نقطية صالحة فمن صفحة
  /// موسوعية مفتوحة بلا مفتاح بعد تحقق أنه نادٍ لا مدينة/معنى آخر.
  Future<String?> _clubImageUrl(AssistantTeam team, String? standingsLogo) {
    final logo = standingsLogo?.trim();
    if (logo != null && _isUsableComparisonImageUrl(logo)) {
      return Future<String?>.value(logo);
    }
    return _cachedComparisonImage('club:${team.key}', () async {
      final candidates = _clubImageTitleCandidates(team);
      final candidateNorms = candidates
          .map(AssistantTeam.normalizeEnglishName)
          .where((value) => value.isNotEmpty)
          .toSet();
      final keyNorm = AssistantTeam.normalizeEnglishName(team.key);
      return _wikipediaThumbnail(
        host: 'en.wikipedia.org',
        titles: candidates,
        scorePage: (title, description) {
          final titleNorm = AssistantTeam.normalizeEnglishName(title);
          final identity = titleNorm == keyNorm ||
              ' $titleNorm '.contains(' $keyNorm ') ||
              candidateNorms.contains(titleNorm);
          if (!identity) return -1;
          final desc = description.toLowerCase();
          final footballClub = desc.contains('football club') ||
              desc.contains('soccer club') ||
              desc.contains('association football');
          if (!footballClub) return -1;
          return 100 +
              (candidateNorms.contains(titleNorm) ? 30 : 0) +
              (titleNorm.contains(keyNorm) ? 20 : 0);
        },
      );
    });
  }

  List<String> _clubImageTitleCandidates(AssistantTeam team) {
    String titleCase(String value) {
      const acronyms = <String>{'fc', 'afc', 'cf', 'sc', 'ac', 'rc', 'cd'};
      return value.trim().split(RegExp(r'\s+')).map((word) {
        return word.split('-').map((part) {
          if (part.isEmpty) return part;
          final lower = part.toLowerCase();
          if (acronyms.contains(lower)) return lower.toUpperCase();
          if (part != lower) return part;
          return '${part[0].toUpperCase()}${part.substring(1)}';
        }).join('-');
      }).join(' ');
    }

    final raw = <String>[
      ...team.espnNames,
      team.key,
      '${team.key} FC',
      'FC ${team.key}',
      ...team.aliases.where(
        (alias) => RegExp(r'^[a-z0-9 .&-]+$', caseSensitive: false)
            .hasMatch(alias.trim()),
      ),
    ];
    final seen = <String>{};
    final candidates = <String>[];
    for (final value in raw) {
      final candidate = titleCase(value);
      final folded = _accentFold(candidate);
      if (candidate.isEmpty || !seen.add(folded)) continue;
      candidates.add(candidate);
      if (candidates.length >= 10) break;
    }
    return candidates;
  }

  Future<String?> _cachedComparisonImage(
    String key,
    Future<String?> Function() load,
  ) {
    final cached = _comparisonImageCache[key];
    if (cached != null) {
      final lifetime = cached.$2 == null ? cacheTtl : const Duration(hours: 24);
      if (_now().difference(cached.$1) < lifetime) {
        return Future<String?>.value(cached.$2);
      }
    }
    return _comparisonImageInFlight.putIfAbsent(key, () async {
      try {
        final image = await load();
        _comparisonImageCache[key] = (_now(), image);
        return image;
      } catch (_) {
        _comparisonImageCache[key] = (_now(), null);
        return null;
      } finally {
        _comparisonImageInFlight.remove(key);
      }
    });
  }

  /// مصغرة صفحة موسوعية بعرض 240px من API عام بلا مفتاح؛ تُقبل
  /// فقط صورة نقطية من مضيف الصور نفسه وبعد درجة هوية موجبة من
  /// [scorePage] لعنوان الصفحة ووصفها القصير.
  Future<String?> _wikipediaThumbnail({
    required String host,
    required List<String> titles,
    required int Function(String title, String description) scorePage,
  }) async {
    if (titles.isEmpty) return null;
    final uri = Uri.https(host, '/w/api.php', <String, String>{
      'action': 'query',
      'titles': titles.join('|'),
      'prop': 'pageimages|description',
      'piprop': 'thumbnail',
      'pithumbsize': '240',
      'pilicense': 'any',
      'redirects': '1',
      'format': 'json',
      'formatversion': '2',
    });
    final timeout = factTimeout > const Duration(seconds: 6)
        ? const Duration(seconds: 6)
        : factTimeout;
    final body = await _fetchJson(uri).timeout(timeout);
    final decoded = jsonDecode(body);
    if (decoded is! Map) return null;
    final query = decoded['query'];
    if (query is! Map) return null;
    final rawPages = query['pages'];
    final pages = <Map<dynamic, dynamic>>[];
    if (rawPages is List) {
      pages.addAll(rawPages.whereType<Map<dynamic, dynamic>>());
    } else if (rawPages is Map) {
      pages.addAll(rawPages.values.whereType<Map<dynamic, dynamic>>());
    }

    String? bestImage;
    var bestScore = -1;
    for (final page in pages) {
      if (page.containsKey('missing')) continue;
      final title = page['title']?.toString().trim() ?? '';
      final description = page['description']?.toString().trim() ?? '';
      final thumbnail = page['thumbnail'];
      if (title.isEmpty || thumbnail is! Map) continue;
      final source = thumbnail['source']?.toString().trim() ?? '';
      if (!_isUsableComparisonImageUrl(source, wikimediaOnly: true)) {
        continue;
      }
      final score = scorePage(title, description);
      if (score > bestScore) {
        bestScore = score;
        bestImage = source;
      }
    }
    return bestScore >= 0 ? bestImage : null;
  }

  bool _isUsableComparisonImageUrl(String value, {bool wikimediaOnly = false}) {
    final uri = Uri.tryParse(value);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      return false;
    }
    if (wikimediaOnly && uri.host != 'upload.wikimedia.org') return false;
    final path = uri.path.toLowerCase();
    if (path.endsWith('.svg')) return false;
    if (wikimediaOnly) {
      return path.endsWith('.jpg') ||
          path.endsWith('.jpeg') ||
          path.endsWith('.png') ||
          path.endsWith('.webp');
    }
    return true;
  }

  // ------------------------------------------------------------------
  // بطاقة مقارنة اللاعبين
  // ------------------------------------------------------------------

  AssistantComparisonWinner _winner(num first, num second,
      {bool lowerBetter = false}) {
    if (first == second) return AssistantComparisonWinner.tie;
    final firstWins = lowerBetter ? first < second : first > second;
    return firstWins
        ? AssistantComparisonWinner.first
        : AssistantComparisonWinner.second;
  }

  Future<AnalysisResult> _playerComparisonResult(
      AnalysisRequest request) async {
    final first = request.players[0];
    final second = request.players[1];
    final statsFuture = Future.wait(<Future<_PlayerStats?>>[
      _playerStats(first, allowGrounded: true),
      _playerStats(second, allowGrounded: true),
    ]);
    // الصور تُجلب بالتوازي مع الأرقام، وفشلها لا يمنع البطاقة.
    final imagesFuture = Future.wait(<Future<String?>>[
      _playerImageUrl(first),
      _playerImageUrl(second),
    ]);
    final both = await statsFuture;
    final images = await imagesFuture;
    final a = both[0];
    final b = both[1];
    final facts = <String>[
      if (a != null && a.hasNumericCore) _playerStatsFactLine(first, a),
      if (b != null && b.hasNumericCore) _playerStatsFactLine(second, b),
    ];
    final sources = <String>[
      ...?a?.groundedSources,
      ...?b?.groundedSources,
    ].map(_sanitize).where((s) => s.trim().isNotEmpty).toList(growable: false);

    AnalysisResult honest(String text) => AnalysisResult(
          kind: request.kind,
          text: _sanitize(text),
          factsUsed: List<String>.unmodifiable(
              facts.map(_sanitize).toList(growable: false)),
          usedModel: false,
          groundedSources: sources,
        );

    if (a == null || b == null || !a.hasNumericCore || !b.hasNumericCore) {
      final missing = <String>[
        if (a == null || !a.hasNumericCore) first.arabicName,
        if (b == null || !b.hasNumericCore) second.arabicName,
      ];
      final verified = facts.isEmpty ? '' : '\n${facts.join('\n')}';
      return honest('حاولت أجلب أرقام مؤكدة عن ${first.arabicName} '
          'و${second.arabicName} هسه، بس ما گدرت أتأكد من أرقام '
          '${missing.join(' و')}، فما أبني لك جدول مقارنة ناقص يضللك '
          'ولا أختلق أرقام.$verified\nجرّب بعد شوية وإن شاء الله تثبت.');
    }

    final rows = _playerComparisonRows(a, b);
    final numericRows =
        rows.where((r) => r.winner != AssistantComparisonWinner.none).length;
    if (numericRows < 2) {
      return honest('وصلتني أرقام ${first.arabicName} و${second.arabicName} '
          'بس بنطاقات مختلفة ما تتقارن بعدل، فما أبني لك جدول مضلل.\n'
          '${facts.join('\n')}');
    }

    final conclusion = _playerConclusion(first, second, a, b);
    String? subtitleOf(_PlayerStats stats) {
      final parts = <String>[
        if (stats.club != null) _arabicClubName(stats.club!),
        if (stats.position != null) _arabicPosition(stats.position!),
      ];
      return parts.isEmpty ? null : parts.join(' • ');
    }

    final card = AssistantComparisonCardData(
      kind: AssistantComparisonKind.player,
      title: 'مقارنة ${first.arabicName} و${second.arabicName}',
      subtitle: a.hasSeasonCore && b.hasSeasonCore
          ? 'أرقام هذا الموسم والمسيرة'
          : 'أرقام المسيرة حتى آخر تحديث',
      firstName: first.arabicName,
      secondName: second.arabicName,
      firstSubtitle: subtitleOf(a),
      secondSubtitle: subtitleOf(b),
      firstImageUrl: images[0],
      secondImageUrl: images[1],
      rows: rows,
      conclusion: _sanitize(conclusion),
      footnote: a.hasSeasonCore && b.hasSeasonCore
          ? 'أرقام الموسم بكل المسابقات مع النادي والمنتخب حتى آخر تحديث.'
          : 'الأرقام بنطاقها المكتوب بكل صف حتى آخر تحديث.',
    );
    return AnalysisResult(
      kind: request.kind,
      text: _sanitize('قارنت لك بين ${first.arabicName} '
          'و${second.arabicName} بالأرقام الحالية، والجدول جوّه بيه '
          'التفاصيل والخلاصة.'),
      factsUsed: List<String>.unmodifiable(
          facts.map(_sanitize).toList(growable: false)),
      usedModel: false,
      groundedSources: sources,
      comparisonCard: card,
    );
  }

  List<AssistantComparisonRow> _playerComparisonRows(
      _PlayerStats a, _PlayerStats b) {
    final rows = <AssistantComparisonRow>[];
    void textRow(String label, String? first, String? second) {
      if (first == null || second == null) return;
      if (first.trim().isEmpty || second.trim().isEmpty) return;
      rows.add(AssistantComparisonRow(
          label: label, firstValue: first, secondValue: second));
    }

    void numericRow(String label, num? first, num? second,
        {bool lowerBetter = false, String Function(num)? format}) {
      if (first == null || second == null) return;
      final fmt = format ?? (num v) => '${v.round()}';
      rows.add(AssistantComparisonRow(
        label: label,
        firstValue: fmt(first),
        secondValue: fmt(second),
        winner: _winner(first, second, lowerBetter: lowerBetter),
      ));
    }

    textRow('النادي', a.club == null ? null : _arabicClubName(a.club!),
        b.club == null ? null : _arabicClubName(b.club!));
    textRow('المركز', a.position == null ? null : _arabicPosition(a.position!),
        b.position == null ? null : _arabicPosition(b.position!));
    textRow(
        'المنتخب',
        a.nationalTeam == null ? null : _arabicNationalName(a.nationalTeam!),
        b.nationalTeam == null ? null : _arabicNationalName(b.nationalTeam!));
    textRow('العمر', a.age?.toString(), b.age?.toString());
    textRow('الطول', a.height, b.height);
    numericRow('مباريات هذا الموسم', a.seasonApps, b.seasonApps);
    numericRow('دقائق هذا الموسم', a.seasonMinutes, b.seasonMinutes);
    numericRow('أهداف هذا الموسم', a.seasonGoals, b.seasonGoals);
    numericRow('صناعات هذا الموسم', a.seasonAssists, b.seasonAssists);
    numericRow('مساهمات هذا الموسم', a.contributions, b.contributions);
    numericRow(
        'دقيقة لكل مساهمة', a.minutesPerContribution, b.minutesPerContribution,
        lowerBetter: true);
    numericRow('التقييم', a.rating, b.rating,
        format: (v) => v.toStringAsFixed(2));
    numericRow('أهداف المسيرة', a.careerGoals, b.careerGoals);
    numericRow('صناعات المسيرة', a.careerAssists, b.careerAssists);
    numericRow('مباريات دولية', a.internationalApps, b.internationalApps);
    numericRow('ألقاب', a.trophies, b.trophies);
    numericRow('مباريات الدوري بالمسيرة', a.leagueApps, b.leagueApps);
    numericRow('أهداف الدوري بالمسيرة', a.leagueGoals, b.leagueGoals);
    numericRow('أهداف دولية', a.intlGoals, b.intlGoals);
    return rows;
  }

  /// خلاصة عراقية محسوبة محلياً من الأرقام نفسها: منو متفوق
  /// تهديفاً وصناعة ومساهمة وكفاءة، وحكم مجمل بعدّ الجوانب.
  String _playerConclusion(AssistantPlayer first, AssistantPlayer second,
      _PlayerStats a, _PlayerStats b) {
    final sentences = <String>[];
    var firstWins = 0;
    var secondWins = 0;
    void tally(num? x, num? y, {bool lowerBetter = false}) {
      if (x == null || y == null || x == y) return;
      if (lowerBetter ? x < y : x > y) {
        firstWins++;
      } else {
        secondWins++;
      }
    }

    String lead(String label, num x, num y,
        {String unit = '', bool lowerBetter = false}) {
      if (x == y) return '$label متعادلين بـ${x.round()}$unit لكل واحد';
      final leader = (lowerBetter ? x < y : x > y) ? first : second;
      return '$label ${leader.arabicName} متقدم '
          '(${x.round()}$unit مقابل ${y.round()}$unit)';
    }

    if (a.seasonGoals != null && b.seasonGoals != null) {
      sentences.add(lead('تهديفياً هالموسم', a.seasonGoals!, b.seasonGoals!,
          unit: ' هدف'));
    }
    if (a.seasonAssists != null && b.seasonAssists != null) {
      sentences.add(lead('وبالصناعة', a.seasonAssists!, b.seasonAssists!,
          unit: ' صناعة'));
    }
    if (a.contributions != null && b.contributions != null) {
      sentences.add(lead(
          'وبالمساهمات الكلية', a.contributions!, b.contributions!,
          unit: ' مساهمة'));
    }
    final aMpc = a.minutesPerContribution;
    final bMpc = b.minutesPerContribution;
    if (aMpc != null && bMpc != null && (aMpc - bMpc).abs() >= 3) {
      final leader = aMpc < bMpc ? first : second;
      sentences.add('و${leader.arabicName} أكفأ بالوقت، يحتاج دقائق أقل '
          'لكل مساهمة (${aMpc.round()} مقابل ${bMpc.round()} دقيقة)');
    }
    if (a.rating != null &&
        b.rating != null &&
        (a.rating! - b.rating!).abs() >= 0.05) {
      final leader = a.rating! > b.rating! ? first : second;
      sentences.add('وتقييم ${leader.arabicName} أعلى شوية '
          '(${a.rating!.toStringAsFixed(2)} مقابل '
          '${b.rating!.toStringAsFixed(2)})');
    }
    if (a.careerGoals != null && b.careerGoals != null) {
      sentences.add(lead('وبأهداف المسيرة', a.careerGoals!, b.careerGoals!,
          unit: ' هدف'));
    }
    if (a.trophies != null && b.trophies != null && a.trophies != b.trophies) {
      sentences.add(lead('وبالألقاب', a.trophies!, b.trophies!, unit: ' لقب'));
    }
    if (sentences.isEmpty && a.leagueGoals != null && b.leagueGoals != null) {
      sentences.add(lead(
          'بأهداف الدوري عبر المسيرة', a.leagueGoals!, b.leagueGoals!,
          unit: ' هدف'));
      if (a.intlGoals != null && b.intlGoals != null) {
        sentences.add(lead('وبالأهداف الدولية', a.intlGoals!, b.intlGoals!,
            unit: ' هدف'));
      }
    }

    tally(a.seasonGoals, b.seasonGoals);
    tally(a.seasonAssists, b.seasonAssists);
    tally(a.contributions, b.contributions);
    tally(aMpc, bMpc, lowerBetter: true);
    tally(a.rating, b.rating);
    tally(a.careerGoals, b.careerGoals);
    tally(a.trophies, b.trophies);
    tally(a.leagueGoals, b.leagueGoals);
    tally(a.intlGoals, b.intlGoals);

    final String verdict;
    if (firstWins == secondWins) {
      verdict = 'بالمجمل متقاربين كلش، وكل واحد متفوق بجانب، '
          'فالأفضلية تعتمد على شنو تفضّل أنت.';
    } else {
      final leader = firstWins > secondWins ? first : second;
      final other = firstWins > secondWins ? second : first;
      verdict = 'بالمجمل الأرقام الحالية تميل لـ${leader.arabicName}، '
          'بس ${other.arabicName} يبقى قريب ومو بعيد عنه.';
    }
    return '${sentences.join('، ')}. $verdict';
  }

  // ------------------------------------------------------------------
  // بطاقة مقارنة الأندية من بيانات الترتيب الحية القائمة
  // ------------------------------------------------------------------

  Future<AnalysisResult?> _teamComparisonResult(AnalysisRequest request) async {
    final first = request.teams[0];
    final second = request.teams[1];
    final standings = await Future
        .wait(<Future<(LeagueStandingEntry?, LeagueStandingEntry?)>>[
      _standingEntryFor(first),
      _standingEntryFor(second),
    ]);
    final a = standings[0].$1;
    final b = standings[1].$1;
    if (a == null || b == null) return null;

    final lastsFuture = Future.wait(<Future<SportsResultFact?>>[
      _resultFor(first),
      _resultFor(second),
    ]);
    final nextsFuture = Future.wait(<Future<SportsResultFact?>>[
      _nextMatchFor(first),
      _nextMatchFor(second),
    ]);
    // شعار صف الترتيب الحي أولاً؛ الاحتياط المفتوح بالتوازي فقط
    // عند غيابه، وفشل الصورة لا يمنع بطاقة الأرقام.
    final imagesFuture = Future.wait(<Future<String?>>[
      _clubImageUrl(first, a.logoUrl),
      _clubImageUrl(second, b.logoUrl),
    ]);
    final lasts = await lastsFuture;
    final nexts = await nextsFuture;
    final images = await imagesFuture;

    final rows = <AssistantComparisonRow>[];
    void numericRow(String label, num firstValue, num secondValue,
        {bool lowerBetter = false,
        bool descriptive = false,
        String Function(num)? format}) {
      final fmt = format ?? (num v) => '${v.round()}';
      rows.add(AssistantComparisonRow(
        label: label,
        firstValue: fmt(firstValue),
        secondValue: fmt(secondValue),
        winner: descriptive
            ? AssistantComparisonWinner.none
            : _winner(firstValue, secondValue, lowerBetter: lowerBetter),
      ));
    }

    double pointsPerGame(LeagueStandingEntry e) =>
        e.played == 0 ? 0 : e.points / e.played;
    double winPercent(LeagueStandingEntry e) =>
        e.played == 0 ? 0 : e.wins * 100 / e.played;
    String signed(num v) => v > 0 ? '+${v.round()}' : '${v.round()}';

    numericRow('المركز بالدوري', a.rank, b.rank, lowerBetter: true);
    numericRow('النقاط', a.points, b.points);
    numericRow('لعب', a.played, b.played, descriptive: true);
    numericRow('فوز', a.wins, b.wins);
    numericRow('تعادل', a.draws, b.draws, descriptive: true);
    numericRow('خسارة', a.losses, b.losses, lowerBetter: true);
    numericRow('فارق الأهداف', a.goalDifference, b.goalDifference,
        format: signed);
    numericRow('نقاط لكل مباراة', pointsPerGame(a), pointsPerGame(b),
        format: (v) => v.toStringAsFixed(2));
    numericRow('نسبة الفوز', winPercent(a), winPercent(b),
        format: (v) => '${v.toStringAsFixed(0)}٪');

    final lastA = lasts[0];
    final lastB = lasts[1];
    if (lastA != null && lastB != null && lastA.hasScore && lastB.hasScore) {
      rows.add(AssistantComparisonRow(
        label: 'آخر نتيجة',
        firstValue: _shortResult(first, lastA),
        secondValue: _shortResult(second, lastB),
      ));
    }
    final nextA = nexts[0];
    final nextB = nexts[1];
    if (nextA != null && nextB != null) {
      rows.add(AssistantComparisonRow(
        label: 'المباراة القادمة',
        firstValue: _shortNext(first, nextA),
        secondValue: _shortNext(second, nextB),
      ));
    }

    final sameLeague =
        first.leagueKey != null && first.leagueKey == second.leagueKey;
    final conclusion = _clubConclusion(first, second, a, b, sameLeague);
    final facts = <String>[
      '${first.arabicName} بالمركز ${a.rank} في '
          '${leagueArabicNames[first.leagueKey] ?? first.leagueKey}: '
          '${a.points} نقطة من ${a.played} مباراة',
      '${second.arabicName} بالمركز ${b.rank} في '
          '${leagueArabicNames[second.leagueKey] ?? second.leagueKey}: '
          '${b.points} نقطة من ${b.played} مباراة',
      if (lastA != null) _resultLine('آخر مباراة لـ${first.arabicName}', lastA),
      if (lastB != null)
        _resultLine('آخر مباراة لـ${second.arabicName}', lastB),
      if (nextA != null)
        _resultLine('المباراة القادمة لـ${first.arabicName}', nextA),
      if (nextB != null)
        _resultLine('المباراة القادمة لـ${second.arabicName}', nextB),
    ];

    final card = AssistantComparisonCardData(
      kind: AssistantComparisonKind.club,
      title: 'مقارنة ${first.arabicName} و${second.arabicName}',
      subtitle: sameLeague
          ? 'أرقام ${leagueArabicNames[first.leagueKey] ?? ''} الحالية'
          : 'أرقام كل فريق بدوريه',
      firstName: first.arabicName,
      secondName: second.arabicName,
      firstSubtitle: leagueArabicNames[first.leagueKey],
      secondSubtitle: leagueArabicNames[second.leagueKey],
      firstImageUrl: images[0],
      secondImageUrl: images[1],
      rows: rows,
      conclusion: _sanitize(conclusion),
      footnote: sameLeague
          ? 'الأرقام حتى آخر تحديث لجدول الترتيب.'
          : 'المركز والنقاط من دوري كل فريق، فالمقارنة الأعدل '
              'بنقاط كل مباراة ونسبة الفوز.',
    );
    return AnalysisResult(
      kind: request.kind,
      text: _sanitize('قارنت لك بين ${first.arabicName} '
          'و${second.arabicName} بأرقام الترتيب الحالية، والجدول جوّه '
          'بيه التفاصيل والخلاصة.'),
      factsUsed: List<String>.unmodifiable(
          facts.map(_sanitize).toList(growable: false)),
      usedModel: false,
      comparisonCard: card,
    );
  }

  String _shortResult(AssistantTeam team, SportsResultFact fact) {
    final isHome = team.matchesEnglishName(fact.homeTeam);
    final isAway = team.matchesEnglishName(fact.awayTeam);
    if (!isHome && !isAway) {
      return '${fact.homeTeam} ${fact.homeScore}-${fact.awayScore} '
          '${fact.awayTeam}';
    }
    final own = isHome ? fact.homeScore! : fact.awayScore!;
    final other = isHome ? fact.awayScore! : fact.homeScore!;
    final opponent = isHome ? fact.awayTeam : fact.homeTeam;
    final opponentArabic = _arabicClubName(opponent);
    if (own > other) return 'فاز $own-$other على $opponentArabic';
    if (own < other) return 'خسر $own-$other أمام $opponentArabic';
    return 'تعادل $own-$other مع $opponentArabic';
  }

  String _shortNext(AssistantTeam team, SportsResultFact fact) {
    final isHome = team.matchesEnglishName(fact.homeTeam);
    final opponent = isHome ? fact.awayTeam : fact.homeTeam;
    final when = _baghdadTime(fact.kickoffUtc).replaceAll(' بتوقيت بغداد', '');
    return 'ضد ${_arabicClubName(opponent)} • $when';
  }

  String _clubConclusion(AssistantTeam first, AssistantTeam second,
      LeagueStandingEntry a, LeagueStandingEntry b, bool sameLeague) {
    double ppg(LeagueStandingEntry e) =>
        e.played == 0 ? 0 : e.points / e.played;
    double winPct(LeagueStandingEntry e) =>
        e.played == 0 ? 0 : e.wins * 100 / e.played;
    final sentences = <String>[];
    if (sameLeague && a.rank != b.rank) {
      final leader = a.rank < b.rank ? first : second;
      sentences.add('بالترتيب ${leader.arabicName} متقدم '
          '(المركز ${a.rank} مقابل ${b.rank}، '
          '${a.points} نقطة مقابل ${b.points})');
    }
    final aPpg = ppg(a);
    final bPpg = ppg(b);
    if ((aPpg - bPpg).abs() >= 0.01) {
      final leader = aPpg > bPpg ? first : second;
      sentences.add('${leader.arabicName} يجمع نقاط أكثر بكل مباراة '
          '(${aPpg.toStringAsFixed(2)} مقابل ${bPpg.toStringAsFixed(2)})');
    } else {
      sentences.add('متعادلين تقريباً بنقاط كل مباراة '
          '(${aPpg.toStringAsFixed(2)} لكل واحد)');
    }
    if ((winPct(a) - winPct(b)).abs() >= 1) {
      final leader = winPct(a) > winPct(b) ? first : second;
      sentences.add('ونسبة فوز ${leader.arabicName} أعلى '
          '(${winPct(a).toStringAsFixed(0)}٪ مقابل '
          '${winPct(b).toStringAsFixed(0)}٪)');
    }
    if (a.goalDifference != b.goalDifference) {
      final leader = a.goalDifference > b.goalDifference ? first : second;
      sentences.add('وفارق أهداف ${leader.arabicName} أحسن '
          '(${a.goalDifference >= 0 ? '+' : ''}${a.goalDifference} مقابل '
          '${b.goalDifference >= 0 ? '+' : ''}${b.goalDifference})');
    }
    var firstWins = 0;
    var secondWins = 0;
    void tally(num x, num y, {bool lowerBetter = false}) {
      if (x == y) return;
      if (lowerBetter ? x < y : x > y) {
        firstWins++;
      } else {
        secondWins++;
      }
    }

    tally(aPpg, bPpg);
    tally(winPct(a), winPct(b));
    tally(a.goalDifference, b.goalDifference);
    tally(a.losses, b.losses, lowerBetter: true);
    if (sameLeague) tally(a.rank, b.rank, lowerBetter: true);
    final String verdict;
    if (firstWins == secondWins) {
      verdict = 'بالمجمل متقاربين كلش بالأرقام الحالية، '
          'وكل واحد متفوق بجانب.';
    } else {
      final leader = firstWins > secondWins ? first : second;
      final other = firstWins > secondWins ? second : first;
      verdict = 'بالمجمل أرقام هالموسم تميل لـ${leader.arabicName}، '
          'بس ${other.arabicName} يبقى قريب ومو بعيد عنه.';
    }
    return '${sentences.join('، ')}. $verdict';
  }

  // ------------------------------------------------------------------
  // ويكيبيديا والبحث المُسند
  // ------------------------------------------------------------------

  static Future<String> _defaultFetchJson(Uri uri) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request =
          await client.getUrl(uri).timeout(const Duration(seconds: 10));
      request.headers
        ..set(HttpHeaders.acceptHeader, 'text/html,application/json')
        ..set(HttpHeaders.userAgentHeader, 'AramTV-Assistant/1.0');
      final response =
          await request.close().timeout(const Duration(seconds: 10));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>();
        throw HttpException('HTTP ${response.statusCode}', uri: uri);
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 10))) {
        // صفحات HTML الإحصائية أكبر من ردود JSON؛ سقف محدود بعد.
        if (bytes.length + chunk.length > 4 * 1024 * 1024) {
          throw const FormatException('Response too large.');
        }
        bytes.addAll(chunk);
      }
      return utf8.decode(bytes, allowMalformed: true);
    } finally {
      client.close(force: true);
    }
  }

  /// ملخص ويكيبيديا العربية (REST بلا مفتاح)؛ null عند أي تعذر.
  Future<String?> _wikipediaSummary(String title) async {
    try {
      final uri = Uri.https(
        'ar.wikipedia.org',
        '/api/rest_v1/page/summary/${Uri.encodeComponent(title)}',
      );
      final body = await _fetchJson(uri).timeout(factTimeout);
      final decoded = jsonDecode(body);
      if (decoded is! Map) return null;
      if ((decoded['type'] ?? '').toString() == 'disambiguation') {
        return null;
      }
      final extract = (decoded['extract'] ?? '').toString().trim();
      if (extract.isEmpty) return null;
      return extract.length > 420 ? '${extract.substring(0, 420)}…' : extract;
    } catch (_) {
      return null;
    }
  }

  Future<GeminiGroundedReply?> _grounded(String prompt) async {
    try {
      final override = _groundedOverride;
      if (override != null) {
        return await override(prompt).timeout(const Duration(seconds: 35));
      }
      final gemini = _gemini;
      if (gemini == null || !gemini.hasKeys) return null;
      return await gemini
          .generateGroundedText(prompt)
          .timeout(const Duration(seconds: 35));
    } catch (_) {
      return null;
    }
  }

  // ------------------------------------------------------------------
  // الصياغة
  // ------------------------------------------------------------------

  String _subjectLabel(AnalysisRequest request) {
    switch (request.kind) {
      case AnalysisKind.match:
        return 'مباراة ${request.teams[0].arabicName} و'
            '${request.teams[1].arabicName}';
      case AnalysisKind.team:
        return 'فريق ${request.teams.first.arabicName}';
      case AnalysisKind.player:
        return 'اللاعب ${request.players.first.arabicName}';
      case AnalysisKind.teamComparison:
        return 'مقارنة ${request.teams[0].arabicName} و'
            '${request.teams[1].arabicName}';
      case AnalysisKind.playerComparison:
        return 'مقارنة ${request.players[0].arabicName} و'
            '${request.players[1].arabicName}';
      case AnalysisKind.leagueComparison:
        return 'مقارنة '
            '${request.leagueKeys.map((k) => leagueArabicNames[k] ?? k).join(' و')}';
      case AnalysisKind.cinemaWork:
        return 'عمل «${request.cinemaWorks.first.title}»';
      case AnalysisKind.cinemaComparison:
        return 'مقارنة «${request.cinemaWorks[0].title}» و'
            '«${request.cinemaWorks[1].title}»';
    }
  }

  Future<String?> _composeWithModel(
      AnalysisRequest request, List<String> facts) async {
    final prompt = StringBuffer()
      ..writeln('أنت مساعد تطبيق Aram TV. اكتب تحليلاً باللهجة العراقية '
          'الواضحة عن ${_subjectLabel(request)}، بطلب المستخدم: '
          '«${request.rawText}».')
      ..writeln('قواعد صارمة:')
      ..writeln('- استعمل فقط الحقائق التالية؛ ممنوع أي رقم أو اسم أو '
          'حدث غير موجود فيها، وممنوع التخمين كحقيقة.')
      ..writeln('- إن توقعت نتيجة مباراة قادمة فسمِّه رأياً حذراً مبنياً '
          'على الأرقام المعطاة فقط.')
      ..writeln('- لا تذكر أسماء مصادر أو مواقع أو روابط أبداً.')
      ..writeln('- بنية قصيرة: خلاصة، ثم نقاط قوة/ضعف أو فروق، ثم '
          'ربط بالتطبيق إن وُجدت حقيقة عنه.')
      ..writeln('الحقائق:')
      ..writeAll(facts.map((f) => '- $f'), '\n');
    try {
      final override = _textModelOverride;
      final String reply;
      if (override != null) {
        reply = await override(prompt.toString())
            .timeout(const Duration(seconds: 35));
      } else {
        final gemini = _gemini;
        if (gemini == null || !gemini.hasKeys) return null;
        reply = await gemini
            .generateText(prompt.toString())
            .timeout(const Duration(seconds: 35));
      }
      final clean = _sanitize(reply).trim();
      if (clean.length < 40) return null;
      if (!_numbersGrounded(clean, facts)) return null;
      return clean;
    } catch (_) {
      return null;
    }
  }

  /// كل رقم كبير بالرد يجب أن يوجد بالحقائق؛ أرقام صغيرة (ترقيم/نقاط
  /// مباراة) مسموحة. تجاوزٌ يعني اختلاقاً محتملاً فيُرفض الرد كله.
  bool _numbersGrounded(String text, List<String> facts) {
    final factNumbers = <String>{};
    for (final fact in facts) {
      for (final match in RegExp(r'\d+(?:\.\d+)?').allMatches(fact)) {
        factNumbers.add(match.group(0)!);
        final value = double.tryParse(match.group(0)!);
        if (value != null) {
          factNumbers.add(value.toStringAsFixed(0));
          factNumbers.add(value.toStringAsFixed(1));
        }
      }
    }
    for (final match in RegExp(r'\d+(?:\.\d+)?').allMatches(text)) {
      final token = match.group(0)!;
      final value = double.tryParse(token) ?? 0;
      if (value <= 10 && !token.contains('.')) continue;
      if (factNumbers.contains(token)) continue;
      if (factNumbers.contains(value.toStringAsFixed(0))) continue;
      if (factNumbers.contains(value.toStringAsFixed(1))) continue;
      return false;
    }
    return true;
  }

  /// بديل محلي صادق: الحقائق نفسها مرتبة، واعتراف صريح عند غيابها.
  String _composeLocally(
      AnalysisRequest request, List<String> facts, String? linkLine) {
    final subject = _subjectLabel(request);
    if (facts.isEmpty) {
      return 'حاولت أجلب بيانات حقيقية عن $subject هسه وما گدرت أوصل '
          'لشي مؤكد، فما أريد أختلق لك أرقام. جرّب بعد شوية أو اسألني '
          'عن نتيجته/ترتيبه مباشرة.'
          '${linkLine != null ? '\n$linkLine.' : ''}';
    }
    final buffer = StringBuffer('تحليل $subject بناءً على أحدث بيانات '
        'وصلتني:\n');
    for (final fact in facts) {
      buffer.writeln('• $fact');
    }
    buffer.write('هاي الصورة من الأرقام الحالية؛ أي توقع أبعد من ذلك '
        'يبقى رأياً لا حقيقة.');
    if (linkLine != null) buffer.write('\n$linkLine.');
    return buffer.toString();
  }

  /// تنقية أي ذكر لمصادر داخلية قبل وصول النص للمستخدم.
  static String _sanitize(String text) => text
      .replaceAll(RegExp(r'espn', caseSensitive: false), 'مصادر النتائج')
      .replaceAll(RegExp(r'site\.api\.\S+', caseSensitive: false), '')
      .replaceAll(RegExp(r'https?://\S+'), '')
      .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
      .trim();
}
