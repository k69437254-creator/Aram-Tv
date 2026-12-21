import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../assistant/assistant_intent.dart';
import 'league_standings_service.dart';
import 'notification_clubs.dart';

export 'notification_clubs.dart';

/// إشعارات مباريات فورية من Aram TV: بداية المباراة، هدف (بالمسجل
/// والدقيقة)، نهاية الشوط الأول، نهاية المباراة بالنتيجة.
///
/// مصدر النتائج الحية مخفي عن المستخدم ولا يُذكر في أي إشعار: نفس
/// مضيف النتائج العام بلا مفتاح المستعمل أصلاً في
/// assistant_sports_facts (scoreboard لكل دوري). الإشعارات إشعارات
/// نظام هاتف عبر قناة أندرويد محلية، ولا تظهر في قسم الإعلانات.
///
/// الفحص سريع (20 ثانية) أثناء المباريات الجارية/القريبة فقط، ويتباطأ
/// خارجها. في الخلفية تتولى جدولة أندرويد (WorkManager) إعادة الفحص
/// حتى لو أُغلق التطبيق من قائمة المهام؛ الإغلاق التام القسري أو
/// تقييد البطارية الصارم قد يؤخّر الإشعار رغم ذلك.

/// دوري قابل للمتابعة: مفتاح داخلي، اسم عربي للعرض، وكود المصدر.
class MatchLeague {
  const MatchLeague(this.key, this.arabicName, this.code);
  final String key;
  final String arabicName;

  /// كود الدوري عند مصدر النتائج؛ لا يُعرض للمستخدم.
  final String code;
}

/// الدوريات المتاحة للمتابعة. أكواد الدوريات الأساسية من خدمة جدول
/// الترتيب القائمة نفسها، مضافاً إليها بطولتا أوروبا كما في حقائق
/// المساعد الرياضية.
const List<MatchLeague> matchNotificationLeagues = <MatchLeague>[
  MatchLeague('laliga', 'الدوري الإسباني', 'esp.1'),
  MatchLeague('premierleague', 'الدوري الإنجليزي', 'eng.1'),
  MatchLeague('championsleague', 'دوري أبطال أوروبا', 'uefa.champions'),
  MatchLeague('europaleague', 'الدوري الأوروبي', 'uefa.europa'),
  MatchLeague('seriea', 'الدوري الإيطالي', 'ita.1'),
  MatchLeague('bundesliga', 'الدوري الألماني', 'ger.1'),
  MatchLeague('ligue1', 'الدوري الفرنسي', 'fra.1'),
  MatchLeague('roshnleague', 'دوري روشن السعودي', 'ksa.1'),
  MatchLeague('primeiraliga', 'الدوري البرتغالي', 'por.1'),
  MatchLeague('eredivisie', 'الدوري الهولندي', 'ned.1'),
];

/// البطولتان الافتراضيتان لإشعارات المباريات: دوري الناديين
/// الافتراضيين ودوري أبطال أوروبا حيث يلعبان أيضاً. إضافة نادٍ
/// آخر تفعّل بطولته معه، والمستخدم يعدّل البطولات بحرية.
const Set<String> defaultMatchNotificationLeagueKeys = <String>{
  'laliga',
  'championsleague',
};

/// افتراضي الصيغة السابقة (تسعة أندية وسبع بطولات). لقطة محفوظة
/// تطابقه حرفياً تعني أن المستخدم لم يختر أنديته بنفسه بل حُفظ
/// الافتراضي القديم كما هو (مثلاً عند تبديل مفتاح التفعيل)،
/// فتُرحَّل إلى الافتراضي الجديد. أي اختيار مختلف محفوظ، أو
/// تعطيل صريح، يبقى كما هو تماماً ولا يُقلب.
const Set<String> _legacyDefaultMatchClubKeys = <String>{
  'real madrid',
  'barcelona',
  'manchester city',
  'arsenal',
  'manchester united',
  'newcastle',
  'chelsea',
  'bayern',
  'paris saint',
};
const Set<String> _legacyDefaultMatchLeagueKeys = <String>{
  'laliga',
  'premierleague',
  'championsleague',
  'europaleague',
  'bundesliga',
  'ligue1',
  'roshnleague',
};

bool _sameKeys(Set<String> a, Set<String> b) =>
    a.length == b.length && a.containsAll(b);

/// تفضيلات إشعارات المباريات: تفعيل/تعطيل، بطولات مختارة، وأندية
/// مختارة. الافتراضي ريال مدريد وبرشلونة فقط؛ المستخدم يضيف
/// أندية أخرى أو يحذف منهما من الإعدادات، ومباراة لا طرف فيها
/// من أنديته لا تُشعَر أبداً.
class MatchNotificationPrefs {
  const MatchNotificationPrefs({
    this.enabled = true,
    this.leagueKeys = defaultMatchNotificationLeagueKeys,
    this.teamKeys = defaultMatchNotificationClubKeys,
  });

  final bool enabled;
  final Set<String> leagueKeys;

  /// مفاتيح الأندية المختارة من كتالوج الإشعارات. فارغة تعني أن
  /// المستخدم حذف كل أنديته، فلا إشعارات مباريات حتى يضيف نادياً.
  final Set<String> teamKeys;

  MatchNotificationPrefs copyWith({
    bool? enabled,
    Set<String>? leagueKeys,
    Set<String>? teamKeys,
  }) =>
      MatchNotificationPrefs(
        enabled: enabled ?? this.enabled,
        leagueKeys: leagueKeys ?? this.leagueKeys,
        teamKeys: teamKeys ?? this.teamKeys,
      );

  bool accepts(MatchSnapshot match) {
    if (!enabled || !leagueKeys.contains(match.leagueKey)) return false;
    if (teamKeys.isEmpty) return false;
    // كتالوج الإشعارات أولاً (يضم نيوكاسل وغيره مما لا يغطيه قاموس
    // المساعد)، ثم قاموس التطبيق احتياطاً لمفاتيح محفوظة قديمة.
    final clubMatch = notificationClubs.any((club) =>
        teamKeys.contains(club.key) &&
        (club.matchesEnglishName(match.homeTeam) ||
            club.matchesEnglishName(match.awayTeam)));
    if (clubMatch) return true;
    return AssistantIntentClassifier.teams.any((team) =>
        teamKeys.contains(team.key) &&
        (team.matchesEnglishName(match.homeTeam) ||
            team.matchesEnglishName(match.awayTeam)));
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'enabled': enabled,
        'leagues': leagueKeys.toList(),
        'teams': teamKeys.toList(),
        // الصيغة 3: الافتراضي ريال مدريد وبرشلونة. ما يُحفظ بها
        // اختيار صريح كامل يُحترم حرفياً عند إعادة القراءة، حتى
        // لو أعاد المستخدم اختيار أندية الافتراضي القديم التسعة.
        'clubsVersion': 3,
      };

  static MatchNotificationPrefs fromJson(Object? raw) {
    // لا حفظ سابق إطلاقاً: الافتراضي الجديد كما هو.
    if (raw is! Map) return const MatchNotificationPrefs();
    Set<String>? stringsOrNull(Object? value) =>
        value is List ? value.map((e) => e.toString()).toSet() : null;
    final savedLeagues = stringsOrNull(raw['leagues'])
        ?.where((k) => matchNotificationLeagues.any((l) => l.key == k))
        .toSet();
    final savedTeams = stringsOrNull(raw['teams']);
    // تعطيل صريح محفوظ يُحترم في كل الصيغ ولا يُقلب أبداً.
    final enabled = raw['enabled'] != false;
    final version = raw['clubsVersion'];

    if (version == 3) {
      // اختيار صريح بالصيغة الحالية: يُحترم حرفياً، بما فيه حذف
      // كل الأندية أو كل البطولات. الغائب فقط يأخذ الافتراضي.
      return MatchNotificationPrefs(
        enabled: enabled,
        leagueKeys: savedLeagues ?? defaultMatchNotificationLeagueKeys,
        teamKeys: savedTeams ?? defaultMatchNotificationClubKeys,
      );
    }

    if (version == 2) {
      // صيغة الافتراضي القديم: لقطة تطابق التسعة حرفياً لم تكن
      // اختياراً صريحاً للأندية فتصبح ريال مدريد وبرشلونة، ومعها
      // بطولاتها السبع القديمة إن طابقت الافتراضي القديم حرفياً.
      // أي مجموعة مختلفة اختيار صريح يبقى كما هو تماماً.
      final teams = savedTeams ?? defaultMatchNotificationClubKeys;
      final migratedDefault =
          savedTeams != null && _sameKeys(teams, _legacyDefaultMatchClubKeys);
      final leagues = savedLeagues ?? defaultMatchNotificationLeagueKeys;
      return MatchNotificationPrefs(
        enabled: enabled,
        leagueKeys:
            migratedDefault && _sameKeys(leagues, _legacyDefaultMatchLeagueKeys)
                ? defaultMatchNotificationLeagueKeys
                : leagues,
        teamKeys: migratedDefault ? defaultMatchNotificationClubKeys : teams,
      );
    }

    // صيغة أقدم: «بلا فرق» كانت تعني كل الفرق، فتصبح الآن ريال
    // مدريد وبرشلونة. فرق صريحة سابقة تبقى، وبطولات محفوظة تبقى
    // كما هي؛ وإن غابت البطولات تُفعَّل بطولات الأندية المختارة
    // حتى لا يُحجب إشعار نادٍ اختاره المستخدم بنفسه.
    final teams = (savedTeams == null || savedTeams.isEmpty)
        ? defaultMatchNotificationClubKeys
        : savedTeams;
    return MatchNotificationPrefs(
      enabled: enabled,
      leagueKeys: savedLeagues ??
          <String>{
            ...defaultMatchNotificationLeagueKeys,
            for (final key in teams)
              if (notificationClubByKey(key) != null)
                notificationClubByKey(key)!.leagueKey,
          },
      teamKeys: teams,
    );
  }
}

/// هدف واحد كما ورد في تفاصيل المباراة عند المصدر.
class MatchGoalDetail {
  const MatchGoalDetail({
    required this.teamId,
    required this.scorer,
    required this.minuteLabel,
    this.minuteValue = 0,
  });

  final String teamId;
  final String scorer;

  /// مثل "23'" أو "45'+2'".
  final String minuteLabel;
  final double minuteValue;
}

/// لقطة مباراة واحدة من مصدر النتائج الحية.
class MatchSnapshot {
  const MatchSnapshot({
    required this.id,
    required this.leagueKey,
    required this.homeTeam,
    required this.awayTeam,
    required this.kickoffUtc,
    required this.state,
    this.statusName = '',
    this.statusDetail = '',
    this.period = 0,
    this.clockLabel = '',
    this.homeTeamId = '',
    this.awayTeamId = '',
    this.homeScore,
    this.awayScore,
    this.goals = const <MatchGoalDetail>[],
  });

  final String id;
  final String leagueKey;
  final String homeTeam;
  final String awayTeam;
  final DateTime kickoffUtc;

  /// pre / in / post كما عند المصدر.
  final String state;
  final String statusName;
  final String statusDetail;
  final int period;
  final String clockLabel;
  final String homeTeamId;
  final String awayTeamId;
  final int? homeScore;
  final int? awayScore;
  final List<MatchGoalDetail> goals;

  String get key => '$leagueKey:$id';
  bool get isLive => state == 'in';
  bool get isFinished => state == 'post';
  bool get isScheduled => state == 'pre';
  bool get isHalftime =>
      statusName.toUpperCase().contains('HALFTIME') ||
      statusDetail.trim().toLowerCase() == 'halftime' ||
      statusDetail.trim().toUpperCase() == 'HT';
  bool get isPostponedOrCanceled {
    final name = statusName.toUpperCase();
    return name.contains('POSTPONED') ||
        name.contains('CANCELED') ||
        name.contains('CANCELLED') ||
        name.contains('ABANDONED');
  }

  /// دقيقة اللعب التقريبية من ساعة المصدر ("67'" → 67).
  int? get clockMinute {
    final match = RegExp(r'(\d+)').firstMatch(clockLabel);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'leagueKey': leagueKey,
        'homeTeam': homeTeam,
        'awayTeam': awayTeam,
        'kickoffUtc': kickoffUtc.toIso8601String(),
        'state': state,
        'statusName': statusName,
        'statusDetail': statusDetail,
        'period': period,
        'clockLabel': clockLabel,
        'homeTeamId': homeTeamId,
        'awayTeamId': awayTeamId,
        'homeScore': homeScore,
        'awayScore': awayScore,
      };

  static MatchSnapshot? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = (raw['id'] ?? '').toString();
    final leagueKey = (raw['leagueKey'] ?? '').toString();
    if (id.isEmpty || leagueKey.isEmpty) return null;
    int? score(Object? v) => v is num ? v.toInt() : int.tryParse('$v');
    return MatchSnapshot(
      id: id,
      leagueKey: leagueKey,
      homeTeam: (raw['homeTeam'] ?? '').toString(),
      awayTeam: (raw['awayTeam'] ?? '').toString(),
      kickoffUtc:
          DateTime.tryParse((raw['kickoffUtc'] ?? '').toString())?.toUtc() ??
              DateTime.now().toUtc(),
      state: (raw['state'] ?? 'pre').toString(),
      statusName: (raw['statusName'] ?? '').toString(),
      statusDetail: (raw['statusDetail'] ?? '').toString(),
      period: raw['period'] is num ? (raw['period'] as num).toInt() : 0,
      clockLabel: (raw['clockLabel'] ?? '').toString(),
      homeTeamId: (raw['homeTeamId'] ?? '').toString(),
      awayTeamId: (raw['awayTeamId'] ?? '').toString(),
      homeScore: score(raw['homeScore']),
      awayScore: score(raw['awayScore']),
    );
  }
}

enum MatchEventKind { kickoff, goal, halftime, fulltime }

/// حدث مباراة يستحق إشعاراً، بمفتاح منع تكرار ثابت.
class MatchEvent {
  const MatchEvent({
    required this.kind,
    required this.match,
    required this.dedupeKey,
    this.scorer,
    this.minuteLabel,
    this.scoringTeamIsHome,
    this.homeScore,
    this.awayScore,
  });

  final MatchEventKind kind;
  final MatchSnapshot match;
  final String dedupeKey;
  final String? scorer;
  final String? minuteLabel;
  final bool? scoringTeamIsHome;

  /// النتيجة بعد الحدث (للأهداف والشوطين).
  final int? homeScore;
  final int? awayScore;
}

/// نتيجة كشف الأحداث: أحداث جديدة + حالة محدثة للحفظ.
class MatchDetectionResult {
  const MatchDetectionResult(this.events, this.snapshots, this.seenKeys);
  final List<MatchEvent> events;
  final Map<String, MatchSnapshot> snapshots;
  final Set<String> seenKeys;
}

/// أسماء فرق عربية إضافية فوق قاموس التطبيق (فرق تظهر في الدوريات
/// المتابعة ولا يغطيها قاموس المساعد). المفتاح جزء من الاسم الإنجليزي.
const Map<String, String> _extraTeamNamesAr = <String, String>{
  'sevilla': 'إشبيلية',
  'real betis': 'ريال بيتيس',
  'real sociedad': 'ريال سوسيداد',
  'villarreal': 'فياريال',
  'athletic club': 'أتلتيك بيلباو',
  'athletic bilbao': 'أتلتيك بيلباو',
  'valencia': 'فالنسيا',
  'girona': 'جيرونا',
  'getafe': 'خيتافي',
  'osasuna': 'أوساسونا',
  'celta': 'سيلتا فيغو',
  'rayo vallecano': 'رايو فاليكانو',
  'mallorca': 'مايوركا',
  'las palmas': 'لاس بالماس',
  'alaves': 'ألافيس',
  'alavés': 'ألافيس',
  'leganes': 'ليغانيس',
  'leganés': 'ليغانيس',
  'espanyol': 'إسبانيول',
  'valladolid': 'بلد الوليد',
  'newcastle': 'نيوكاسل يونايتد',
  'aston villa': 'أستون فيلا',
  'west ham': 'وست هام يونايتد',
  'brighton': 'برايتون',
  'wolves': 'وولفرهامبتون',
  'wolverhampton': 'وولفرهامبتون',
  'everton': 'إيفرتون',
  'fulham': 'فولهام',
  'bournemouth': 'بورنموث',
  'brentford': 'برينتفورد',
  'nottingham forest': 'نوتنغهام فورست',
  'crystal palace': 'كريستال بالاس',
  'leicester': 'ليستر سيتي',
  'southampton': 'ساوثهامبتون',
  'ipswich': 'إيبسويتش تاون',
  'leeds': 'ليدز يونايتد',
  'sunderland': 'سندرلاند',
  'burnley': 'بيرنلي',
  'roma': 'روما',
  'lazio': 'لاتسيو',
  'atalanta': 'أتالانتا',
  'fiorentina': 'فيورنتينا',
  'bologna': 'بولونيا',
  'torino': 'تورينو',
  'udinese': 'أودينيزي',
  'genoa': 'جنوى',
  'como': 'كومو',
  'leverkusen': 'باير ليفركوزن',
  'rb leipzig': 'لايبزيغ',
  'stuttgart': 'شتوتغارت',
  'frankfurt': 'آينتراخت فرانكفورت',
  'wolfsburg': 'فولفسبورغ',
  'freiburg': 'فرايبورغ',
  'mainz': 'ماينز',
  'werder bremen': 'فيردر بريمن',
  'monchengladbach': 'بوروسيا مونشنغلادباخ',
  'mönchengladbach': 'بوروسيا مونشنغلادباخ',
  'marseille': 'مارسيليا',
  'monaco': 'موناكو',
  'lille': 'ليل',
  'lyon': 'ليون',
  'nice': 'نيس',
  'lens': 'لانس',
  'sporting cp': 'سبورتينغ لشبونة',
  'sporting lisbon': 'سبورتينغ لشبونة',
  'braga': 'براغا',
  'psv': 'آيندهوفن',
  'feyenoord': 'فاينورد',
  'al-ittihad': 'الاتحاد',
  'al ittihad': 'الاتحاد',
  'al-ahli': 'الأهلي',
  'al ahli': 'الأهلي',
  'al-shabab': 'الشباب',
  'al shabab': 'الشباب',
  'al-ettifaq': 'الاتفاق',
  'al-qadsiah': 'القادسية',
  'al-taawoun': 'التعاون',
  'al-fateh': 'الفتح',
  'al-fayha': 'الفيحاء',
  'al-raed': 'الرائد',
  'al-riyadh': 'الرياض',
  'al-khaleej': 'الخليج',
  'al-akhdood': 'الأخدود',
  'al-wehda': 'الوحدة',
  'damac': 'ضمك',
  'al-orobah': 'العروبة',
  'al-kholood': 'الخلود',
  'neom': 'نيوم',
  'al-hazem': 'الحزم',
  'al-najma': 'النجمة',
};

/// أسماء مسجلين مشهورين بالعربية؛ غير المعروف يبقى كما ورد.
const Map<String, String> _playerNamesAr = <String, String>{
  'kylian mbappe': 'كيليان مبابي',
  'kylian mbappé': 'كيليان مبابي',
  'erling haaland': 'إرلينغ هالاند',
  'robert lewandowski': 'روبرت ليفاندوفسكي',
  'lamine yamal': 'لامين يامال',
  'vinicius junior': 'فينيسيوس جونيور',
  'vinícius júnior': 'فينيسيوس جونيور',
  'rodrygo': 'رودريغو',
  'jude bellingham': 'جود بيلينغهام',
  'mohamed salah': 'محمد صلاح',
  'harry kane': 'هاري كين',
  'bukayo saka': 'بوكايو ساكا',
  'cole palmer': 'كول بالمر',
  'cristiano ronaldo': 'كريستيانو رونالدو',
  'lionel messi': 'ليونيل ميسي',
  'neymar': 'نيمار',
  'karim benzema': 'كريم بنزيما',
  'sadio mane': 'ساديو ماني',
  'sadio mané': 'ساديو ماني',
  'raphinha': 'رافينيا',
  'pedri': 'بيدري',
  'gavi': 'غافي',
  'dani olmo': 'داني أولمو',
  'ferran torres': 'فيران توريس',
  'marcus rashford': 'ماركوس راشفورد',
  'bruno fernandes': 'برونو فيرنانديز',
  'bernardo silva': 'برناردو سيلفا',
  'phil foden': 'فيل فودين',
  'kevin de bruyne': 'كيفن دي بروين',
  'son heung-min': 'سون هيونغ مين',
  'alexander isak': 'ألكسندر إيزاك',
  'ollie watkins': 'أولي واتكينز',
  'dominic solanke': 'دومينيك سولانكي',
  'julian alvarez': 'خوليان ألفاريز',
  'julián álvarez': 'خوليان ألفاريز',
  'antoine griezmann': 'أنطوان غريزمان',
  'lautaro martinez': 'لاوتارو مارتينيز',
  'lautaro martínez': 'لاوتارو مارتينيز',
  'rafael leao': 'رافائيل لياو',
  'rafael leão': 'رافائيل لياو',
  'victor osimhen': 'فيكتور أوسيمين',
  'jamal musiala': 'جمال موسيالا',
  'florian wirtz': 'فلوريان فيرتز',
  'ousmane dembele': 'عثمان ديمبيلي',
  'ousmane dembélé': 'عثمان ديمبيلي',
  'khvicha kvaratskhelia': 'خفيتشا كفاراتسخيليا',
  'ivan toney': 'إيفان توني',
  'riyad mahrez': 'رياض محرز',
  'roberto firmino': 'روبرتو فيرمينو',
  'jhon duran': 'جون دوران',
  'jhon durán': 'جون دوران',
};

/// اسم الفريق بالعربية من قاموس التطبيق أولاً ثم الإضافات، وإلا
/// الاسم كما ورد من المصدر.
String arabicTeamName(String englishName) {
  for (final team in AssistantIntentClassifier.teams) {
    if (team.matchesEnglishName(englishName)) return team.arabicName;
  }
  final lower = englishName.toLowerCase().trim();
  for (final entry in _extraTeamNamesAr.entries) {
    if (lower.contains(entry.key)) return entry.value;
  }
  return englishName.trim();
}

String arabicPlayerName(String name) {
  final lower = name.toLowerCase().trim();
  return _playerNamesAr[lower] ?? name.trim();
}

String arabicLeagueName(String leagueKey) {
  for (final league in matchNotificationLeagues) {
    if (league.key == leagueKey) return league.arabicName;
  }
  return 'كرة القدم';
}

/// تحليل scoreboard مصدر النتائج لدوري واحد: كل مبارياته بلقطات.
List<MatchSnapshot> parseMatchScoreboard(String body, String leagueKey) {
  final decoded = jsonDecode(body);
  if (decoded is! Map) return const <MatchSnapshot>[];
  final events = decoded['events'];
  if (events is! List) return const <MatchSnapshot>[];
  final result = <MatchSnapshot>[];
  for (final event in events) {
    if (event is! Map) continue;
    final competitions = event['competitions'];
    if (competitions is! List || competitions.isEmpty) continue;
    final competition = competitions.first;
    if (competition is! Map) continue;
    final competitors = competition['competitors'];
    if (competitors is! List || competitors.length < 2) continue;
    Map? home;
    Map? away;
    for (final competitor in competitors) {
      if (competitor is! Map) continue;
      if (competitor['homeAway'] == 'home') home = competitor;
      if (competitor['homeAway'] == 'away') away = competitor;
    }
    home ??= competitors.first as Map;
    away ??= competitors.last as Map;
    String nameOf(Map c) =>
        ((c['team'] as Map?)?['displayName'] ?? '').toString().trim();
    String idOf(Map c) =>
        ((c['team'] as Map?)?['id'] ?? c['id'] ?? '').toString().trim();
    final homeName = nameOf(home);
    final awayName = nameOf(away);
    if (homeName.isEmpty || awayName.isEmpty) continue;
    int? scoreOf(Map c) {
      final value = int.tryParse((c['score'] ?? '').toString());
      return (value != null && value >= 0 && value <= 99) ? value : null;
    }

    final status = (competition['status'] as Map?) ??
        (event['status'] as Map?) ??
        const <String, dynamic>{};
    final type = (status['type'] as Map?) ?? const <String, dynamic>{};
    final state = (type['state'] ?? 'pre').toString();
    final goals = <MatchGoalDetail>[];
    final details = competition['details'];
    if (details is List) {
      for (final detail in details) {
        if (detail is! Map) continue;
        if (detail['scoringPlay'] != true) continue;
        final clock = detail['clock'];
        final athletes = detail['athletesInvolved'];
        var scorer = '';
        if (athletes is List && athletes.isNotEmpty && athletes.first is Map) {
          scorer =
              ((athletes.first as Map)['displayName'] ?? '').toString().trim();
        }
        goals.add(MatchGoalDetail(
          teamId: ((detail['team'] as Map?)?['id'] ?? '').toString().trim(),
          scorer: scorer,
          minuteLabel: clock is Map
              ? (clock['displayValue'] ?? '').toString().trim()
              : '',
          minuteValue: clock is Map && clock['value'] is num
              ? (clock['value'] as num).toDouble()
              : 0,
        ));
      }
      goals.sort((a, b) => a.minuteValue.compareTo(b.minuteValue));
    }
    result.add(MatchSnapshot(
      id: (event['id'] ?? '').toString().trim(),
      leagueKey: leagueKey,
      homeTeam: homeName,
      awayTeam: awayName,
      kickoffUtc:
          DateTime.tryParse((event['date'] ?? '').toString())?.toUtc() ??
              DateTime.now().toUtc(),
      state: state,
      statusName: (type['name'] ?? '').toString(),
      statusDetail: (type['detail'] ?? type['shortDetail'] ?? '').toString(),
      period: status['period'] is num ? (status['period'] as num).toInt() : 0,
      clockLabel: (status['displayClock'] ?? '').toString().trim(),
      homeTeamId: idOf(home),
      awayTeamId: idOf(away),
      homeScore: state == 'pre' ? null : scoreOf(home),
      awayScore: state == 'pre' ? null : scoreOf(away),
      goals: goals,
    ));
  }
  return result.where((m) => m.id.isNotEmpty).toList();
}

/// كشف أحداث جديدة بمقارنة اللقطات الحالية بالسابقة المحفوظة، مع
/// منع تكرار بمفاتيح أحداث محفوظة. أول رؤية لمباراة جارية منذ زمن أو
/// منتهية تُبذر بصمت (لا إشعارات عن ماضٍ فات)، لكن أي حدث بعدها
/// يُشعَر فوراً. أول رؤية في أول 3 دقائق تُشعِر ببداية المباراة.
MatchDetectionResult detectMatchEvents({
  required Map<String, MatchSnapshot> previous,
  required List<MatchSnapshot> current,
  required Set<String> seenKeys,
  required DateTime now,
}) {
  final events = <MatchEvent>[];
  final snapshots = <String, MatchSnapshot>{};
  final seen = <String>{...seenKeys};

  void emit(MatchEvent event) {
    if (seen.add(event.dedupeKey)) events.add(event);
  }

  void seed(MatchSnapshot match, String kind) => seen.add('${match.key}:$kind');

  for (final match in current) {
    snapshots[match.key] = match;
    if (match.isPostponedOrCanceled) continue;
    final before = previous[match.key];
    final home = match.homeScore ?? 0;
    final away = match.awayScore ?? 0;

    if (before == null) {
      // أول رؤية: بذر صامت لما فات، إلا بداية قريبة جداً.
      if (match.isLive && (match.clockMinute ?? 99) <= 3) {
        emit(MatchEvent(
          kind: MatchEventKind.kickoff,
          match: match,
          dedupeKey: '${match.key}:kickoff',
          homeScore: home,
          awayScore: away,
        ));
      } else if (!match.isScheduled) {
        seed(match, 'kickoff');
      }
      if (match.isHalftime || match.period >= 2 || match.isFinished) {
        seed(match, 'halftime');
      }
      if (match.isFinished) seed(match, 'fulltime');
      for (final goal in match.goals) {
        seen.add(_goalKey(match, goal));
      }
      if (match.goals.isEmpty && (home > 0 || away > 0)) {
        seen.add('${match.key}:goal:$home-$away');
      }
      continue;
    }

    // بداية المباراة: مجدولة → جارية.
    if (before.isScheduled && (match.isLive || match.isFinished)) {
      emit(MatchEvent(
        kind: MatchEventKind.kickoff,
        match: match,
        dedupeKey: '${match.key}:kickoff',
        homeScore: home,
        awayScore: away,
      ));
    }

    // أهداف: زيادة نتيجة أي فريق عن اللقطة السابقة.
    final beforeHome = before.homeScore ?? 0;
    final beforeAway = before.awayScore ?? 0;
    if (!match.isScheduled && (home > beforeHome || away > beforeAway)) {
      _emitGoals(match, beforeHome, beforeAway, home, away, emit);
    }

    // نهاية الشوط الأول.
    if (match.isHalftime && !before.isHalftime) {
      emit(MatchEvent(
        kind: MatchEventKind.halftime,
        match: match,
        dedupeKey: '${match.key}:halftime',
        homeScore: home,
        awayScore: away,
      ));
    }

    // نهاية المباراة.
    if (match.isFinished && !before.isFinished) {
      emit(MatchEvent(
        kind: MatchEventKind.fulltime,
        match: match,
        dedupeKey: '${match.key}:fulltime',
        homeScore: home,
        awayScore: away,
      ));
    }
  }

  // لقطات مباريات لم تعد في الجلب الحالي: تبقى ما دامت حديثة حتى لا
  // تضيع انتقالاتها، ثم تُنظَّف.
  for (final entry in previous.entries) {
    if (snapshots.containsKey(entry.key)) continue;
    if (now.difference(entry.value.kickoffUtc) < const Duration(hours: 12)) {
      snapshots[entry.key] = entry.value;
    }
  }
  return MatchDetectionResult(events, snapshots, seen);
}

String _goalKey(MatchSnapshot match, MatchGoalDetail goal) =>
    '${match.key}:goal:${goal.teamId}:${goal.scorer.toLowerCase()}:'
    '${goal.minuteLabel}';

void _emitGoals(
  MatchSnapshot match,
  int beforeHome,
  int beforeAway,
  int home,
  int away,
  void Function(MatchEvent) emit,
) {
  // أهداف التفاصيل مرتبة زمنياً؛ نأخذ ما يتجاوز مجموع الأهداف
  // السابق حتى نسمّي المسجل والدقيقة لكل هدف جديد.
  final totalBefore = beforeHome + beforeAway;
  final newDetails = match.goals.length > totalBefore
      ? match.goals.sublist(totalBefore)
      : const <MatchGoalDetail>[];
  var runningHome = beforeHome;
  var runningAway = beforeAway;
  var detailIndex = 0;
  while (runningHome < home || runningAway < away) {
    MatchGoalDetail? detail;
    if (detailIndex < newDetails.length) detail = newDetails[detailIndex++];
    bool scoringHome;
    if (detail != null && detail.teamId.isNotEmpty) {
      scoringHome = detail.teamId == match.homeTeamId;
      // تفصيل لفريق اكتملت زيادته أصلاً (تصحيح نتيجة): تجاوزه.
      if (scoringHome && runningHome >= home && runningAway < away) {
        scoringHome = false;
      } else if (!scoringHome && runningAway >= away && runningHome < home) {
        scoringHome = true;
      }
    } else {
      scoringHome = runningHome < home;
    }
    if (scoringHome) {
      runningHome++;
    } else {
      runningAway++;
    }
    emit(MatchEvent(
      kind: MatchEventKind.goal,
      match: match,
      dedupeKey: detail != null && detail.scorer.isNotEmpty
          ? _goalKey(match, detail)
          : '${match.key}:goal:$runningHome-$runningAway',
      scorer: detail?.scorer,
      minuteLabel: detail?.minuteLabel,
      scoringTeamIsHome: scoringHome,
      homeScore: runningHome,
      awayScore: runningAway,
    ));
  }
}

/// صياغة إشعار الحدث بشكل فخم مميز: عنوان مزيّن، ومتن موسّع
/// متعدد الأسطر يليق بـ BigText (الحدث، ثم النتيجة بارزة، ثم
/// البطولة). الفريقان حاضران دائماً، ولا يُذكر مصدر النتائج
/// أبداً؛ الإشعار من Aram TV وحده.
({String title, String body, String summary}) formatMatchNotification(
    MatchEvent event) {
  final home = arabicTeamName(event.match.homeTeam);
  final away = arabicTeamName(event.match.awayTeam);
  final league = arabicLeagueName(event.match.leagueKey);
  final homeScore = event.homeScore ?? event.match.homeScore ?? 0;
  final awayScore = event.awayScore ?? event.match.awayScore ?? 0;
  final scoreLine = '$home $homeScore - $awayScore $away';
  final summary = 'Aram TV ✦ $league';
  switch (event.kind) {
    case MatchEventKind.kickoff:
      return (
        title: '✦ انطلاق المباراة: $home ضد $away',
        body: 'انطلقت المواجهة الآن، والحماس بدأ 🏟️\n'
            '◆ $home × $away\n'
            '🏆 $league • تابعها لحظة بلحظة في Aram TV',
        summary: summary,
      );
    case MatchEventKind.goal:
      final scoring = (event.scoringTeamIsHome ?? true) ? home : away;
      final other = (event.scoringTeamIsHome ?? true) ? away : home;
      final scorer = (event.scorer ?? '').trim();
      final minute = (event.minuteLabel ?? '').trim();
      final minuteText =
          minute.isEmpty ? '' : ' في الدقيقة ${minute.replaceAll("'", '')}';
      final scorerText = scorer.isEmpty
          ? 'هدف لصالح $scoring ضد $other$minuteText'
          : 'سجّل ${arabicPlayerName(scorer)} لصالح $scoring ضد '
              '$other$minuteText';
      return (
        title: '⚽ هـدف! $home ضد $away',
        body: '$scorerText ⚽\n'
            '◆ النتيجة الآن: $scoreLine\n'
            '🏆 $league • Aram TV',
        summary: summary,
      );
    case MatchEventKind.halftime:
      return (
        title: '✦ نهاية الشوط الأول: $home ضد $away',
        body: 'استراحة قصيرة بعد شوط حافل ⏸️\n'
            '◆ النتيجة: $scoreLine\n'
            '🏆 $league • يعود الحماس بعد قليل في Aram TV',
        summary: summary,
      );
    case MatchEventKind.fulltime:
      return (
        title: '✦ صافرة النهاية: $home ضد $away',
        body: 'انتهت المواجهة وحُسمت النتيجة 🏁\n'
            '◆ النتيجة النهائية: $scoreLine\n'
            '🏆 $league • Aram TV',
        summary: summary,
      );
  }
}

/// مهلة الفحص التالي: سريعة أثناء الجاري/القريب فقط.
Duration nextMatchPollDelay(List<MatchSnapshot> matches, DateTime now) {
  var nearestKickoff = const Duration(days: 365);
  for (final match in matches) {
    if (match.isPostponedOrCanceled || match.isFinished) continue;
    if (match.isLive) return const Duration(seconds: 20);
    final until = match.kickoffUtc.difference(now.toUtc());
    if (until >= const Duration(minutes: -5) && until < nearestKickoff) {
      nearestKickoff = until;
    }
  }
  if (nearestKickoff <= const Duration(minutes: 10)) {
    return const Duration(seconds: 30);
  }
  if (nearestKickoff <= const Duration(minutes: 60)) {
    return const Duration(minutes: 2);
  }
  return const Duration(minutes: 10);
}

/// خدمة الفحص والإشعار. تعمل في الواجهة بمؤقّت متكيّف، وفي الخلفية
/// عبر مدخل [matchNotificationBackgroundMain] الذي تستدعيه جدولة
/// أندرويد؛ الحالة ومنع التكرار محفوظان في app_settings.
class MatchNotificationsService with WidgetsBindingObserver {
  MatchNotificationsService._();

  static final MatchNotificationsService instance =
      MatchNotificationsService._();

  static const MethodChannel _channel =
      MethodChannel('aramtv/match_notifications');
  static const String _prefsKey = 'match_notifications_prefs_v1';
  static const String _stateKey = 'match_notifications_state_v1';
  static const String _seenKey = 'match_notifications_seen_v1';

  Timer? _timer;
  bool _polling = false;
  bool _started = false;
  bool _foreground = true;

  Box<dynamic> get _settings => Hive.box<dynamic>('app_settings');

  MatchNotificationPrefs get prefs {
    try {
      return MatchNotificationPrefs.fromJson(_settings.get(_prefsKey));
    } catch (_) {
      return const MatchNotificationPrefs();
    }
  }

  Future<void> savePrefs(MatchNotificationPrefs value) async {
    await _settings.put(_prefsKey, value.toJson());
    if (!value.enabled) {
      _timer?.cancel();
      _timer = null;
      await _invokeNative('cancelMatchCheck');
      return;
    }
    await pollOnce();
  }

  /// بدء الفحص في الواجهة + جدولة فحص الخلفية احتياطاً عند الإغلاق.
  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    if (!prefs.enabled) return;
    unawaited(pollOnce());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      if (prefs.enabled) unawaited(pollOnce());
    } else {
      // الخلفية تتولاها جدولة أندرويد؛ لا مؤقّت واجهة يزاحمها.
      _timer?.cancel();
      _timer = null;
    }
  }

  /// دورة فحص واحدة: جلب دوريات مختارة، كشف، إشعار، حفظ حالة،
  /// وجدولة الفحص التالي (واجهة وخلفية). آمنة عند أي فشل شبكي.
  Future<void> pollOnce() async {
    if (_polling) return;
    _polling = true;
    try {
      final currentPrefs = prefs;
      if (!currentPrefs.enabled) {
        await _invokeNative('cancelMatchCheck');
        return;
      }
      final previous = _loadSnapshots();
      final now = DateTime.now().toUtc();
      final fetched = <MatchSnapshot>[];
      final failedLeagues = <String>{};
      final leagues = matchNotificationLeagues
          .where((l) => currentPrefs.leagueKeys.contains(l.key))
          .toList();
      await Future.wait(leagues.map((league) async {
        try {
          final body = await _fetchScoreboard(league, now);
          fetched.addAll(parseMatchScoreboard(body, league.key));
        } catch (_) {
          failedLeagues.add(league.key);
        }
      }));
      // مباريات قريبة زمنياً ومقبولة بالتفضيلات فقط؛ دوري فشل جلبه
      // يحتفظ بلقطاته السابقة حتى لا تُختلق انتقالات.
      final current = <MatchSnapshot>[
        for (final match in fetched)
          if (currentPrefs.accepts(match) &&
              match.kickoffUtc
                  .isAfter(now.subtract(const Duration(hours: 8))) &&
              match.kickoffUtc.isBefore(now.add(const Duration(hours: 36))))
            match,
        for (final snapshot in previous.values)
          if (failedLeagues.contains(snapshot.leagueKey) &&
              currentPrefs.accepts(snapshot))
            snapshot,
      ];
      final result = detectMatchEvents(
        previous: previous,
        current: current,
        seenKeys: _loadSeen(),
        now: now,
      );
      for (final event in result.events) {
        final text = formatMatchNotification(event);
        await _invokeNative('showMatchNotification', <String, dynamic>{
          'id': event.dedupeKey.hashCode & 0x7fffffff,
          'title': text.title,
          'body': text.body,
          'summary': text.summary,
          'eventKey': event.dedupeKey,
        });
      }
      await _saveState(result);
      final delay = nextMatchPollDelay(current, now);
      await _invokeNative('scheduleMatchCheck', <String, dynamic>{
        'delaySeconds': delay.inSeconds,
      });
      if (_foreground) {
        _timer?.cancel();
        _timer = Timer(delay, () => unawaited(pollOnce()));
      }
    } catch (_) {
      // فشل عابر: جدولة إعادة بعد دقيقتين دون إسقاط التطبيق.
      await _invokeNative('scheduleMatchCheck', <String, dynamic>{
        'delaySeconds': 120,
      });
      if (_foreground) {
        _timer?.cancel();
        _timer = Timer(const Duration(minutes: 2), () => unawaited(pollOnce()));
      }
    } finally {
      _polling = false;
    }
  }

  Future<String> _fetchScoreboard(MatchLeague league, DateTime nowUtc) async {
    String stamp(DateTime day) => '${day.year.toString().padLeft(4, '0')}'
        '${day.month.toString().padLeft(2, '0')}'
        '${day.day.toString().padLeft(2, '0')}';
    // أمس واليوم (UTC) في طلب واحد: مباراة بدأت قبل منتصف الليل
    // وما زالت جارية لا تضيع.
    final dates =
        '${stamp(nowUtc.subtract(const Duration(days: 1)))}-${stamp(nowUtc)}';
    final uri = Uri.https(
      'site.api.espn.com',
      '/apis/site/v2/sports/soccer/${league.code}/scoreboard',
      <String, String>{'dates': dates, 'limit': '200'},
    );
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request =
          await client.getUrl(uri).timeout(const Duration(seconds: 10));
      request.headers
        ..set(HttpHeaders.acceptHeader, 'application/json')
        ..set(HttpHeaders.userAgentHeader, 'AramTV/1.0');
      final response =
          await request.close().timeout(const Duration(seconds: 10));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>();
        throw HttpException('HTTP ${response.statusCode}', uri: uri);
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 10))) {
        if (bytes.length + chunk.length > 4 * 1024 * 1024) {
          throw const FormatException('Scoreboard response too large.');
        }
        bytes.addAll(chunk);
      }
      return utf8.decode(bytes, allowMalformed: true);
    } finally {
      client.close(force: true);
    }
  }

  Map<String, MatchSnapshot> _loadSnapshots() {
    try {
      final raw = _settings.get(_stateKey);
      if (raw is Map) {
        final result = <String, MatchSnapshot>{};
        for (final value in raw.values) {
          final snapshot = MatchSnapshot.fromJson(value);
          if (snapshot != null) result[snapshot.key] = snapshot;
        }
        return result;
      }
    } catch (_) {}
    return <String, MatchSnapshot>{};
  }

  Set<String> _loadSeen() {
    try {
      final raw = _settings.get(_seenKey);
      if (raw is List) return raw.map((e) => e.toString()).toSet();
    } catch (_) {}
    return <String>{};
  }

  Future<void> _saveState(MatchDetectionResult result) async {
    await _settings.put(_stateKey, <String, dynamic>{
      for (final entry in result.snapshots.entries)
        entry.key: entry.value.toJson(),
    });
    final seen = result.seenKeys.toList();
    await _settings.put(
        _seenKey, seen.length > 800 ? seen.sublist(seen.length - 800) : seen);
  }

  Future<void> _invokeNative(String method,
      [Map<String, dynamic>? arguments]) async {
    try {
      await _channel.invokeMethod<dynamic>(method, arguments);
    } catch (_) {
      // منصة بلا قناة (تلفاز/اختبار): الإشعار يتعذر بصمت دون كسر شيء.
    }
  }
}

/// مدخل فحص الخلفية: تستدعيه جدولة أندرويد (WorkManager) بمحرك
/// Flutter خلفي حتى لو كان التطبيق مغلقاً من المهام. يفحص مرة،
/// يجدول الفحص التالي بحسب قرب المباريات، ثم يبلّغ الانتهاء.
@pragma('vm:entry-point')
Future<void> matchNotificationBackgroundMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('aramtv/match_notifications');
  try {
    await Hive.initFlutter();
    if (!Hive.isBoxOpen('app_settings')) {
      await Hive.openBox<dynamic>('app_settings');
    }
    await MatchNotificationsService.instance.pollOnce();
  } catch (_) {
    // إعادة جدولة احتياطية عند أي فشل تهيئة.
    try {
      await channel.invokeMethod<dynamic>(
          'scheduleMatchCheck', <String, dynamic>{'delaySeconds': 900});
    } catch (_) {}
  } finally {
    try {
      await channel.invokeMethod<dynamic>('backgroundCheckDone');
    } catch (_) {}
  }
}

/// تأكيد أن أكواد الدوريات الأساسية هي أكواد خدمة الترتيب القائمة
/// نفسها (لا مصدر ثانٍ منفصل). يُستعمل في الاختبارات.
bool matchLeagueCodesMatchStandingsService() {
  for (final entry in LeagueStandingsService.espnCodes.entries) {
    MatchLeague? league;
    for (final candidate in matchNotificationLeagues) {
      if (candidate.key == entry.key) league = candidate;
    }
    if (league == null || league.code != entry.value) return false;
  }
  return true;
}
