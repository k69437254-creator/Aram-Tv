import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../sports/league_standings_service.dart';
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
/// 2) ويكيبيديا (REST summary، بلا مفتاح) لخلفية لاعب/نادٍ/دوري.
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
      );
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
        facts.addAll(await _teamFacts(request.teams.first));
        if (request.players.isNotEmpty) {
          final (playerFacts, playerSources) =
              await _playerFacts(request.players.first);
          facts.addAll(playerFacts);
          sources.addAll(playerSources);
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
        for (final player in request.players) {
          final (playerFacts, playerSources) = await _playerFacts(player);
          facts.addAll(playerFacts);
          sources.addAll(playerSources);
        }
      case AnalysisKind.leagueComparison:
        for (final key in request.leagueKeys) {
          facts.addAll(await _leagueFacts(key));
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
      LeagueStandingEntry? entry;
      var bestScore = -1;
      for (final candidate in entries) {
        final score = team.standingsMatchScore(candidate.teamName);
        if (score > bestScore) {
          bestScore = score;
          entry = candidate;
        }
      }
      if (entry != null && bestScore >= 0) {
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

  /// حقائق لاعب: خلفية ويكيبيديا بلا مفتاح + بحث مُسند للموسم الحالي.
  Future<(List<String>, List<String>)> _playerFacts(
      AssistantPlayer player) async {
    final facts = <String>[];
    final sources = <String>[];
    final wiki = await _wikipediaSummary(player.arabicName);
    if (wiki != null) facts.add('${player.arabicName}: $wiki');
    final grounded = await _grounded(
        'ابحث عن اللاعب ${player.arabicName} هذا الموسم: ناديه الحالي، '
        'عدد أهدافه وصناعاته ومبارياته إن توفرت بأرقام مؤكدة، وآخر '
        'أخباره المهمة. أجب بالعربية باختصار، ولا تذكر رقماً غير مؤكد.');
    if (grounded != null) {
      facts.add('معلومات بحث مُسند عن ${player.arabicName}: '
          '${grounded.text.trim()}');
      sources.addAll(grounded.sourceNames);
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
  // ويكيبيديا والبحث المُسند
  // ------------------------------------------------------------------

  static Future<String> _defaultFetchJson(Uri uri) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request =
          await client.getUrl(uri).timeout(const Duration(seconds: 10));
      request.headers
        ..set(HttpHeaders.acceptHeader, 'application/json')
        ..set(HttpHeaders.userAgentHeader, 'AramTV-Assistant/1.0');
      final response =
          await request.close().timeout(const Duration(seconds: 10));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>();
        throw HttpException('HTTP ${response.statusCode}', uri: uri);
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 10))) {
        if (bytes.length + chunk.length > 1024 * 1024) {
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
