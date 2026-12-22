import 'dart:typed_data';

import '../../data/local/app_database.dart';
import '../../data/local/bein_sports_channels.dart';
import '../../data/local/seed_data.dart';
import '../../data/models/models.dart';
import '../commentary/fox_fm_service.dart';
import '../news/football_news_service.dart';
import '../cinema/cinema_catalog_connectors.dart';
import '../cinema/cinema_models.dart';
import '../sports/tvevents_match_service.dart';
import 'assistant_analysis.dart';
import 'assistant_cards.dart';
import 'assistant_cinema_finder.dart';
import 'assistant_intent.dart';
import 'assistant_memory.dart';
import 'assistant_understanding.dart';
import 'assistant_work_research.dart';
import 'assistant_news_finder.dart';
import 'assistant_sports_facts.dart';
import 'gemini_key_pool.dart';

export 'assistant_cards.dart';
export 'assistant_intent.dart'
    show
        AssistantIntent,
        AssistantIntentClassifier,
        AssistantPlayer,
        AssistantTeam;
export 'assistant_news_finder.dart'
    show AssistantNewsFinder, AssistantNewsMatch;

part 'assistant_app_knowledge.dart';
part 'assistant_context.dart';
part 'assistant_domain.dart';
part 'assistant_news_reply.dart';
part 'assistant_replies.dart';

/// وجهات داخلية يستطيع المساعد نقل المستخدم إليها بزر حقيقي.
enum AssistantDestination {
  sportsLive,
  matchSchedule,
  footballNews,
  cinema,
  announcements,
  settings,
}

class AssistantAction {
  const AssistantAction({
    required this.label,
    this.destination,
    this.channel,
    this.url,
    this.cinemaWork,
    this.cinemaSeason,
    this.cinemaEpisode,
    this.newsItem,
  });

  final String label;
  final AssistantDestination? destination;
  final Channel? channel;
  final String? url;

  /// عمل سينمائي تحققنا من مصدر تشغيله؛ الزر ينقل إليه مباشرة.
  final CinemaWork? cinemaWork;
  final int? cinemaSeason;
  final int? cinemaEpisode;

  /// خبر من أخبار التطبيق؛ الزر يفتحه بقارئ الخبر داخل التطبيق.
  final FootballNewsItem? newsItem;
}

class AssistantReply {
  const AssistantReply({
    required this.text,
    this.actions = const <AssistantAction>[],
    this.imagePrompt,
    this.channelCard,
    this.imageCard,
    this.workCards = const <AssistantWorkCardData>[],
    this.newsCard,
    this.linkCard,
    this.comparisonCard,
  });

  final String text;
  final List<AssistantAction> actions;

  /// بطاقات عرض/ترشيح أعمال فخمة (بوستر/نبذة/تقييم/سنة/زر فتح)
  /// لأعمال تحققنا من مصدر تشغيلها؛ زرها هو زر الفتح، وأفعال
  /// [actions] السينمائية المقابلة تبقى للتوافق ولا تُكرر بالواجهة.
  final List<AssistantWorkCardData> workCards;

  /// عند طلب صورة: وصف الطلب الأصلي (يبقى للتوافق).
  final String? imagePrompt;

  /// بطاقة فتح قناة فخمة بحالة بث متحقق منها الآن، إن وجدت نتيجة قناة.
  final AssistantChannelCardData? channelCard;

  /// بطاقة صورة مكان/نتيجة داخل المحادثة، مولّدة أو مصممة محلياً بصدق.
  final AssistantImageCardData? imageCard;

  /// بطاقة خبر تيليغرام من أخبار التطبيق بزر قراءة داخلي، إن طابق
  /// خبرٌ حقيقي وصف المستخدم (دقيقاً أو مقاربة مُسمّاة).
  final AssistantNewsCardData? newsCard;

  /// بطاقة رابط فخمة مدمجة بالرسالة (تواصل المطوّر/تحميل التطبيق)؛
  /// رابطها لا يظهر نصياً أبداً والزر وحده يفتحه.
  final AssistantLinkCardData? linkCard;

  /// بطاقة مقارنة لاعبين/ناديين بجدول مقسم وخلاصة، إن طلب
  /// المستخدم مقارنة وثبتت أرقام الطرفين.
  final AssistantComparisonCardData? comparisonCard;

  AssistantReply copyWithText(String text) => AssistantReply(
        text: text,
        actions: actions,
        imagePrompt: imagePrompt,
        channelCard: channelCard,
        imageCard: imageCard,
        workCards: workCards,
        newsCard: newsCard,
        linkCard: linkCard,
        comparisonCard: comparisonCard,
      );
}

class _Turn {
  const _Turn(this.fromUser, this.text);
  final bool fromUser;
  final String text;
}

/// آخر موضوع تحدثنا عنه، لحل الضمائر والمتابعات القصيرة.
enum _AssistantSubject {
  work,
  channel,
  team,
  result,
  match,
  news,
  section,
  appTopic,
}

/// مساعد Aram: مربوط بالتطبيق كله ويعرف أقسامه وقنواته، ويتحادث طبيعياً.
/// حقائق التطبيق (قنوات/مباريات/سينما/أخبار) تُجاب محلياً من بيانات
/// التطبيق الحقيقية دائماً مع تحقق فعلي قبل أي زر نتيجة؛ وGemini (إن
/// حُقنت مفاتيحه) للمحادثة العامة ضمن سياق المحادثة وحدود الأسرار.
/// النتيجة وحدها: لا زر قسم إضافي إلا إذا طلب المستخدم القسم نفسه
/// أو أمراً مختلفاً صراحة، ولا أزرار مقترحة تلقائياً أبداً.
class AramAssistantService {
  AramAssistantService({
    GeminiKeyPool? pool,
    TvEventsMatchService? matches,
    AssistantCinemaFinder? cinemaFinder,
    AssistantSportsFacts? sportsFacts,
    Future<bool> Function(String url)? streamProbe,
    List<Channel> Function()? channelCatalog,
    List<FootballNewsItem> Function()? newsItems,
    Future<List<FootballNewsItem>> Function()? newsRefresh,
    AssistantMemory? memory,
    AssistantAnalysis? analysis,
    AssistantWorkResearch? workResearch,
  })  : _pool = pool ?? GeminiKeyPool.instance,
        _matches = matches ?? TvEventsMatchService(),
        _cinemaFinder = cinemaFinder ?? AssistantCinemaFinder(),
        _facts = sportsFacts ??
            AssistantSportsFacts(matches: matches ?? TvEventsMatchService()),
        _streamProbe = streamProbe ?? probeStreamUrl,
        _channelCatalogOverride = channelCatalog,
        _newsItemsOverride = newsItems,
        _newsRefreshOverride = newsRefresh,
        _memory = memory ?? AssistantMemory(),
        _workResearch = workResearch ?? AssistantWorkResearch(pool: pool),
        _analysisOverride = analysis;

  final GeminiKeyPool _pool;
  final TvEventsMatchService _matches;
  final AssistantCinemaFinder _cinemaFinder;
  final AssistantSportsFacts _facts;
  final AssistantIntentClassifier _classifier =
      const AssistantIntentClassifier();

  /// تحقق فعلي سريع من بث قناة قبل إرفاق زرها: لا قناة تالفة.
  final Future<bool> Function(String url) _streamProbe;

  /// للاختبارات: كتالوج قنوات مخصص بدل كتالوجات التطبيق.
  final List<Channel> Function()? _channelCatalogOverride;

  /// للاختبارات: أخبار تطبيق مخصصة وتحديث مصادر حية مخصص، بدل
  /// FootballNewsService.instance الحقيقي.
  final List<FootballNewsItem> Function()? _newsItemsOverride;
  final Future<List<FootballNewsItem>> Function()? _newsRefreshOverride;
  final AssistantNewsFinder _newsFinder = const AssistantNewsFinder();

  /// ذاكرة محلية دائمة تربط الحديث بالرسائل السابقة بعد إعادة الفتح.
  final AssistantMemory _memory;

  /// بحث تلقائي عن نبذة/تقييم العمل الناقصين دون ذكر مصدر.
  final AssistantWorkResearch _workResearch;
  bool _memoryRestored = false;

  /// طابور كتابة ذاكرة خلفي متسلسل: الرد يعود للمستخدم فوراً
  /// وكتابة Hive تلحق به بترتيبها، فلا تحبس واجهة المحادثة.
  Future<void> _memoryWriteQueue = Future<void>.value();

  /// فهم الجمل الناقصة/المخطئة/غير المفهومة قبل أي رد.
  final AssistantUnderstandingEngine _understanding =
      const AssistantUnderstandingEngine();

  /// تحليل/مقارنات كرة قدم أوروبية وسينما بحقائق حقيقية.
  final AssistantAnalysis? _analysisOverride;
  AssistantAnalysis? _analysisCache;
  AssistantAnalysis get _analysis => _analysisCache ??= _analysisOverride ??
      AssistantAnalysis(sportsFacts: _facts, gemini: _pool);

  bool get hasGemini => _pool.hasKeys;

  /// سياق المحادثة داخل الخدمة: آخر الأدوار ليفهم المتابعة ولا يكرر نفسه.
  final List<_Turn> _history = <_Turn>[];
  final Map<String, int> _variantCursor = <String, int>{};
  Channel? _lastChannel;

  /// سياق قصد للمتابعة: آخر فريق وقصد رياضي («والقناة؟» «وترتيبه؟»).
  AssistantTeam? _lastTeam;
  AssistantPlayer? _lastPlayer;
  AssistantIntent? _lastIntent;

  /// آخر سؤال للمستخدم: «ابحث بالنت» وحدها تُنفَّذ عليه.
  String? _lastQuestionText;
  CinemaWork? _lastCinemaWork;
  int? _lastCinemaSeason;
  int? _lastCinemaEpisode;

  /// ذاكرة سياق حقيقية لآخر نتيجة/خبر/موضوع: الضمائر والمتابعات
  /// («اشرح قصته»، «افتحها»، «ارسل صورة للنتيجة») تُحل منها، لا من
  /// بحث جديد بكلمات الرسالة نفسها.
  SportsResultFact? _lastResultFact;

  /// عنوان العمل كما طلبه المستخدم آخر مرة («كونان») لمطابقة متابعات
  /// تذكر الاسم العربي بينما عنوان الكتالوج إنجليزي.
  String? _lastWorkQuery;
  FootballNewsItem? _lastNewsItem;
  _AssistantSubject? _lastSubject;
  String? _lastMatchLabel;

  /// آخر موضوع تطبيق تحدثنا عنه (ربط التلفاز/التفعيل/التنزيلات...):
  /// «كيف اربطه علمني ارسل صورة» تُحل منه، لا من نص الرسالة.
  String? _lastAppTopic;

  /// آخر موضوع مجال (رياضة/سينما) تحدثنا عنه بلا قصد صريح:
  /// نوعه ووصفه ودوريه، لحل متابعات مثل «ومنو هدافه؟» بعد دوري
  /// و«وكم سجل؟» بعد لاعب و«ومنو مخرجه؟» بعد عمل.
  String? _lastDomainKind;
  String? _lastDomainLabel;
  String? _lastLeagueKey;

  /// ترشيحات سابقة حتى لا يتكرر نفس العمل عند «غيره/واحد ثاني».
  final Set<String> _recommendedTitles = <String>{};
  CinemaCategory? _lastRecommendCategory;
  List<String> _lastRecommendGenreTerms = const <String>[];
  String? _lastRecommendGenreLabel;

  /// كاش ترشيد حصة Gemini للتصنيف/الصورة فقط؛ المحادثة العامة
  /// بلا كاش حتى لا يرجع نفس الرد المحفوظ. الردود المحلية
  /// المحسومة لا تلمس Gemini أصلاً.
  final Map<String, AssistantIntentResult> _classifyCache =
      <String, AssistantIntentResult>{};
  final Map<String, Uint8List> _imageCache = <String, Uint8List>{};

  /// بدائل الخبر الأخير («خبر ثاني/غيره» يعرض التالي دون بحث جديد).
  List<FootballNewsItem> _lastNewsAlternatives = const <FootballNewsItem>[];

  /// كاش بحث إنترنت مُسند بوقته: نفس وصف الخبر لا يستهلك حصة مرتين
  /// خلال ربع ساعة، وتحديث مصادر الأخبار الحية لا يتكرر كل سؤال.
  final Map<String, (DateTime, AssistantReply)> _groundedNewsCache =
      <String, (DateTime, AssistantReply)>{};
  DateTime? _lastNewsRefreshAt;

  static const _catalog = _AssistantAppKnowledge.appCatalog;

  /// حساب المطوّر على تيليغرام؛ يفتحه الزر فقط ولا يُكتب بالمحادثة.
  static const developerTelegramUrl = 'https://t.me/ro_gy';

  AssistantAction get _developerContactAction => const AssistantAction(
        label: 'التواصل مع Aram Aoyal على تيليغرام',
        url: developerTelegramUrl,
      );

  /// بطاقة تواصل المطوّر الفخمة المدمجة بالرسالة؛ الرابط لا يظهر.
  AssistantLinkCardData get _developerCard => const AssistantLinkCardData(
        kind: AssistantLinkCardKind.developer,
        title: 'Aram Aoyal',
        subtitle: 'مطوّر Aram TV وصاحب التطبيق',
        buttonLabel: 'التواصل على تيليغرام',
        url: developerTelegramUrl,
      );

  /// صفحة تحميل التطبيق الرسمية؛ تفتحها البطاقة فقط ولا تُكتب نصياً.
  static const downloadPortalUrl =
      'https://k69437254-creator.github.io/aram-tv-download-portal/';

  AssistantLinkCardData get _downloadCard => const AssistantLinkCardData(
        kind: AssistantLinkCardKind.download,
        title: 'تحميل Aram TV',
        subtitle: 'آخر إصدار للهاتف والتلفاز من صفحة التحميل الرسمية',
        buttonLabel: 'فتح صفحة التحميل',
        url: downloadPortalUrl,
        steps: <String>[
          '📱 الهاتف: اضغط الزر، ومن الصفحة اختر تحميل أندرويد، '
              'ثم ثبّت الملف ووافق على التثبيت من هذا المصدر إذا طلب.',
          '📺 التلفاز: ثبّت تطبيق Downloader من متجر التلفاز، وافتح '
              'صفحة التحميل من الزر واختر قسم التلفاز؛ الكود المعروض '
              'هناك اكتبه داخل Downloader وراح ينزّل التطبيق ويثبّته. '
              'وإذا ما عندك Downloader، افتح الصفحة بمتصفح التلفاز '
              'ونزّل منها مباشرة.',
          '🔄 التحديث: نزّل أحدث إصدار من نفس الصفحة وثبّته فوق '
              'القديم، إعداداتك تبقى مثل ما هي.',
        ],
      );

  /// تنويع صياغات محلي بالتناوب: نفس السؤال لا يأخذ نفس الرد المنسوخ.
  String _pick(String key, List<String> options) {
    final index = _variantCursor[key] ?? 0;
    _variantCursor[key] = index + 1;
    return options[index % options.length];
  }

  /// منع تكرار الرد الحرفي نفسه مرتين متتاليتين: إن عاد نفس النص
  /// (سؤال مكرر أو مسار محلي ثابت) تُقدَّم صياغة عراقية متناوبة
  /// دون تغيير الحقائق أو البطاقات المرفقة.
  AssistantReply _avoidExactRepeat(AssistantReply reply) {
    final previous = _history.reversed
        .where((turn) => !turn.fromUser)
        .map((turn) => turn.text.trim())
        .firstOrNull;
    if (previous == null) return reply;
    // مقارنة مطبّعة لا حرفية: اختلاف ترقيم/تشكيل/مقدمة قصيرة لا
    // يجعل الرد نفسه «جديداً».
    String fold(String value) =>
        AssistantUnderstandingEngine.normalizeIraqi(value);
    final foldedPrevious = fold(previous);
    final foldedReply = fold(reply.text);
    final same = foldedPrevious == foldedReply ||
        (foldedReply.length > 40 &&
            (foldedPrevious.contains(foldedReply) ||
                foldedReply.contains(foldedPrevious)));
    if (!same) return reply;
    final lead = _pick('repeatLead', const <String>[
      'نفس الجواب بعده ثابت عندي حبيبي: ',
      'تفقّدتها من جديد وبعدها هيج: ',
      'حتى ما أعيد عليك نفس الكلام، الخلاصة: ',
    ]);
    return reply.copyWithText('$lead${reply.text}');
  }

  Future<AssistantReply> ask(String question) async {
    await _restoreMemory();
    // فهم القصد أولاً مهما كانت الجملة ناقصة أو مخطئة: النص
    // المصحَّح يُغذّى للخدمة عند ثقة كافية، والسؤال التوضيحي
    // الواحد يظهر فقط عند استحالة الحسم فعلاً.
    final understanding = _understanding.understand(
      question.trim(),
      contextTeam: _lastTeam,
      contextIntent: _lastIntent,
      lastSubjectLabel: _lastCinemaWork?.displayTitle ??
          _lastTeam?.arabicName ??
          _lastChannel?.name,
    );
    if (understanding.needsClarification &&
        understanding.clarificationQuestion != null &&
        _history.isEmpty) {
      final clarify = AssistantReply(
        text: understanding.clarificationQuestion!,
      );
      _queueRememberTurn(question.trim(), clarify.text);
      return clarify;
    }
    final effective =
        understanding.corrections.isNotEmpty && understanding.confidence >= 0.6
            ? understanding.corrected
            : question.trim();
    // تنقية شاملة أخيرة على كل رد مهما كان مصدره (محلي/جدول/
    // إنترنت/نموذج): لا ذكر لمصدر النتائج الداخلي للمستخدم أبداً.
    final reply = _avoidExactRepeat(_sanitizeReply(await _ask(effective)));
    _history.add(_Turn(true, question.trim()));
    _history.add(_Turn(false, reply.text));
    if (_history.length > 24) {
      _history.removeRange(0, _history.length - 24);
    }
    _queueRememberTurn(question.trim(), reply.text);
    return reply;
  }

  /// استرجاع ذاكرة المحادثة المحلية مرة واحدة: آخر الأدوار تعود
  /// لسياق الجلسة فيتواصل الحديث عن نفس الموضوع بعد إعادة الفتح.
  Future<void> _restoreMemory() async {
    if (_memoryRestored) return;
    _memoryRestored = true;
    try {
      await _memory.load();
      if (_history.isEmpty) {
        for (final turn in _memory.turns) {
          _history.add(_Turn(
            turn.role == AssistantMemoryRole.user,
            turn.text,
          ));
        }
      }
    } catch (_) {
      // غياب الذاكرة لا يعطّل المحادثة أبداً.
    }
  }

  void _queueRememberTurn(String question, String replyText) {
    final subject = _lastSubject;
    final team = _lastTeam;
    final work = _lastCinemaWork;
    final channel = _lastChannel;
    final news = _lastNewsItem;
    _memoryWriteQueue = _memoryWriteQueue.then((_) => _rememberTurn(
          question,
          replyText,
          subject: subject,
          team: team,
          work: work,
          channel: channel,
          news: news,
        ));
  }

  /// حفظ الدور وآخر موضوع حقيقي في الذاكرة المحلية المنقّاة.
  Future<void> _rememberTurn(
    String question,
    String replyText, {
    _AssistantSubject? subject,
    AssistantTeam? team,
    CinemaWork? work,
    Channel? channel,
    FootballNewsItem? news,
  }) async {
    try {
      final (kind, label, key) = switch (subject ?? _lastSubject) {
        _AssistantSubject.team => (
            AssistantMemorySubjectKind.team,
            team?.arabicName ?? _lastTeam?.arabicName,
            team?.key ?? _lastTeam?.key,
          ),
        _AssistantSubject.work => (
            AssistantMemorySubjectKind.work,
            work?.displayTitle ?? _lastCinemaWork?.displayTitle,
            work?.url ?? _lastCinemaWork?.url,
          ),
        _AssistantSubject.channel => (
            AssistantMemorySubjectKind.channel,
            channel?.name ?? _lastChannel?.name,
            channel?.id ?? _lastChannel?.id,
          ),
        _AssistantSubject.news => (
            AssistantMemorySubjectKind.news,
            news?.displayTitle ?? _lastNewsItem?.displayTitle,
            news?.uniqueKey ?? _lastNewsItem?.uniqueKey,
          ),
        _ => (null, null, null),
      };
      await _memory.rememberUser(
        question,
        subjectKind: kind,
        subjectLabel: label,
        subjectKey: key,
      );
      await _memory.rememberAssistant(replyText);
    } catch (_) {
      // الحفظ أفضل جهد؛ فشله لا يكسر الرد.
    }
  }

  /// حذف ذكر ESPN بصيغه كلها (ESPN/E.S.P.N/espn.com/espncdn
  /// وبالعربية) من أي نص يصل المستخدم، بصياغة عربية سليمة.
  String _stripEspn(String text) {
    var clean = text;
    clean = clean.replaceAll(
      RegExp(r'المصدر\s*:\s*E\.?S\.?P\.?N\.?[^\n،.]*', caseSensitive: false),
      'المصدر: جدول التطبيق ومصادر النتائج الرياضية',
    );
    clean = clean.replaceAll(
      RegExp(r'\b(?:site\.api\.|a\.)?espn(?:cdn)?\.(?:com|net)\b\S*',
          caseSensitive: false),
      'مصادر رياضية',
    );
    clean = clean.replaceAll(
      RegExp(r'\bE\.?S\.?P\.?N\.?\b', caseSensitive: false),
      'مصادر رياضية',
    );
    clean = clean.replaceAll(
      RegExp(r'(?:إي|اي)\s*(?:إس|اس)\s*بي\s*(?:إن|ان)|إسبن|ايسبن'),
      'مصادر رياضية',
    );
    return clean
        .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
        .replaceAll(' ،', '،')
        .trim();
  }

  AssistantReply _sanitizeReply(AssistantReply reply) {
    final channelCard = reply.channelCard;
    final imageCard = reply.imageCard;
    final newsCard = reply.newsCard;
    return AssistantReply(
      text: _stripEspn(reply.text),
      actions: <AssistantAction>[
        for (final action in reply.actions)
          AssistantAction(
            label: _stripEspn(action.label),
            destination: action.destination,
            channel: action.channel,
            url: action.url,
            cinemaWork: action.cinemaWork,
            cinemaSeason: action.cinemaSeason,
            cinemaEpisode: action.cinemaEpisode,
            newsItem: action.newsItem,
          ),
      ],
      imagePrompt: reply.imagePrompt,
      channelCard: channelCard == null
          ? null
          : AssistantChannelCardData(
              channel: channelCard.channel,
              statusLabel: _stripEspn(channelCard.statusLabel),
              verifiedAt: channelCard.verifiedAt,
              subtitle: channelCard.subtitle == null
                  ? null
                  : _stripEspn(channelCard.subtitle!),
            ),
      imageCard: imageCard == null
          ? null
          : AssistantImageCardData(
              kind: imageCard.kind,
              title: _stripEspn(imageCard.title),
              subtitle: imageCard.subtitle == null
                  ? null
                  : _stripEspn(imageCard.subtitle!),
              detailLines: imageCard.detailLines.map(_stripEspn).toList(),
              logoUrl: imageCard.logoUrl,
              generatedBytes: imageCard.generatedBytes,
              honestLabel: _stripEspn(imageCard.honestLabel),
            ),
      workCards: <AssistantWorkCardData>[
        for (final card in reply.workCards)
          AssistantWorkCardData(
            work: card.work,
            badge: _stripEspn(card.badge),
            synopsis: _stripEspn(card.synopsis),
            synopsisSource: card.synopsisSource,
            season: card.season,
            episode: card.episode,
            isAlternative: card.isAlternative,
            researchedRating: card.researchedRating,
          ),
      ],
      linkCard: reply.linkCard,
      comparisonCard: reply.comparisonCard == null
          ? null
          : AssistantComparisonCardData(
              kind: reply.comparisonCard!.kind,
              title: _stripEspn(reply.comparisonCard!.title),
              subtitle: reply.comparisonCard!.subtitle == null
                  ? null
                  : _stripEspn(reply.comparisonCard!.subtitle!),
              firstName: _stripEspn(reply.comparisonCard!.firstName),
              secondName: _stripEspn(reply.comparisonCard!.secondName),
              firstSubtitle: reply.comparisonCard!.firstSubtitle == null
                  ? null
                  : _stripEspn(reply.comparisonCard!.firstSubtitle!),
              secondSubtitle: reply.comparisonCard!.secondSubtitle == null
                  ? null
                  : _stripEspn(reply.comparisonCard!.secondSubtitle!),
              firstImageUrl: reply.comparisonCard!.firstImageUrl,
              secondImageUrl: reply.comparisonCard!.secondImageUrl,
              rows: <AssistantComparisonRow>[
                for (final row in reply.comparisonCard!.rows)
                  AssistantComparisonRow(
                    label: _stripEspn(row.label),
                    firstValue: _stripEspn(row.firstValue),
                    secondValue: _stripEspn(row.secondValue),
                    winner: row.winner,
                  ),
              ],
              conclusion: _stripEspn(reply.comparisonCard!.conclusion),
              footnote: reply.comparisonCard!.footnote == null
                  ? null
                  : _stripEspn(reply.comparisonCard!.footnote!),
            ),
      newsCard: newsCard == null
          ? null
          : AssistantNewsCardData(
              item: newsCard.item,
              exactMatch: newsCard.exactMatch,
              matchNote: newsCard.matchNote == null
                  ? null
                  : _stripEspn(newsCard.matchNote!),
            ),
    );
  }

  Future<AssistantReply> _ask(String q) async {
    final previousQuestion = _lastQuestionText;
    _lastQuestionText = q;
    final lower = q.toLowerCase();
    final norm = _normalize(lower);
    final short = norm.split(' ').where((w) => w.isNotEmpty).length <= 7;
    final hasAppIntent = _containsAny(norm, const [
      'قناه',
      'قنوات',
      'فيلم',
      'فلم',
      'مسلسل',
      'انمي',
      'مباراه',
      'سينما',
      'جدول',
      'bein',
      'بين سبورت',
      'شاهد',
      'shahid',
    ]);

    // سؤال المطوّر بأي صيغة: جواب محلي حتمي قبل Gemini دائماً، بصياغات متنوعة.
    if (_asksDeveloper(norm)) {
      return AssistantReply(
        text: _pick('developer', const <String>[
          'مطوّر التطبيق هو Aram Aoyal، هذا أكيد. هو اللي بنى '
              'Aram TV وطوّره، وإذا تريد تتواصل وياه مباشرة فحسابه '
              'على تيليغرام يفتح من الزر الجوه 👇',
          'اللي طوّر Aram TV هو Aram Aoyal. تگدر تراسله بنفسك على '
              'تيليغرام من زر التواصل هذا 👇',
          'صاحب هالتطبيق ومطوّره: Aram Aoyal. وإذا عندك كلام وياه، '
              'زر التواصل الجوه يوصلك لحسابه على تيليغرام رأساً 👇',
          'Aram Aoyal هو اللي بنى هالتطبيق وطوّره. للتواصل المباشر '
              'وياه على تيليغرام اضغط الزر 👇',
        ]),
        actions: <AssistantAction>[_developerContactAction],
        linkCard: _developerCard,
      );
    }

    // «من هو آرام» يفرّق بذكاء بين المساعد والمطوّر.
    if (_containsAny(norm, const [
      'من هو ارام',
      'منو ارام',
      'مين ارام',
      'who is aram',
      'هل انت ارام اويال',
      'انت ارام اويال',
    ])) {
      return AssistantReply(
        text: _pick('whoAram', const <String>[
          'أنا Aram، مساعدك داخل التطبيق — أدلّيك على القنوات والمباريات '
              'والأفلام وأتحادث معك. أما مطوّر التطبيق نفسه فهو Aram Aoyal، '
              'شخص حقيقي غيري؛ أنا بس المساعد اللي يحچي وياك هنا 😄',
          'فرق بسيط ومهم: أنا Aram المساعد اللي يحچي وياك هسه داخل التطبيق، '
              'ومطوّر التطبيق هو Aram Aoyal. هو بنى التطبيق، وأنا أساعدك بيه.',
          'أنا Aram، المساعد المدمج بـAram TV. لا تخلط بيني وبين '
              'Aram Aoyal؛ ذاك مطوّر التطبيق، وأنا رفيقك داخل التطبيق هسه. '
              'وإذا تريد تتواصل وياه فزر تيليغرام الجوه يوصلك إله 👇',
        ]),
        actions: <AssistantAction>[_developerContactAction],
        linkCard: _developerCard,
      );
    }

    // أسرار التطبيق لا تُكشف أبداً: مصادر/روابط بث/مفاتيح/كود/بنية داخلية.
    if (_asksSecret(norm)) {
      return AssistantReply(
        text: _pick('secret', const <String>[
          'هذا من تفاصيل التطبيق الداخلية ولا أشاركه. بس كل شي يخص '
              'استخدامك أگدر عليه: قناة تدوّر عليها، مباراة، خبر، فيلم — گول لي.',
          'لا أشاركه؛ هاي أمور داخلية خاصة بالتطبيق. جرّبني بشي يفيدك '
              'فعلاً: أفتح لك قناة أو ألكى لك فيلماً أو قناة مباراة فريقك.',
          'ذاك باب مسدود عندي ولا أشاركه ويا أحد. بالمقابل، أي شي داخل '
              'التطبيق تريد توصله أنا جاهز أوصلك إله.',
        ]),
      );
    }

    // تعريف بالنفس والقدرات: شرح فقط دون أزرار أقسام.
    if (_containsAny(norm, const [
      'من انت',
      'منو انت',
      'مين انت',
      'عرف بنفسك',
      'عرف نفسك',
      'who are you',
    ])) {
      return AssistantReply(text: _selfIntro());
    }
    if (_containsAny(norm, const [
      'شنو تقدر',
      'ماذا تستطيع',
      'ما الذي تستطيع',
      'قدراتك',
      'شنو تعرف تسوي',
      'تندل كلشي',
      'تندل كل شي',
      'تعرف كلشي',
      'تعرف كل شي',
      'شنو نظامك',
      'شلون تشتغل',
      'شنو شغلك',
      'انت ذكي',
      'ماذا يمكنك',
      'what can you do',
    ])) {
      return AssistantReply(
        text: _pick('capabilities', const <String>[
          'أگدر أدوّر لك على أي قناة داخل التطبيق وأتحقق من بثها وبعدين أفتحها '
              'لك بزر مباشر، وأگول لك يا قناة تنقل مباراة فريقك، وأجيب آخر '
              'الأخبار، وألكى فيلماً أو مسلسلاً أو أنمي بحلقته، وأشرح أقسام '
              'التطبيق، وأتحادث معك همين. جرّبني بصياغتك أنت.',
          'شغلتي أختصر عليك التدوير: گول اسم قناة أو فريق أو فيلم وراح أتحقق '
              'وأوصلك للنتيجة مباشرة. وأعرف أقسام التطبيق وأخباره، ويعجبني '
              'الكلام العادي همين — لا تحصرني بس بالأوامر.',
        ]),
      );
    }

    // «ابحث بالنت» أمر تنفيذ على موضوعه أو آخر موضوع، لا هروب.
    final webSearch =
        await _searchWebReply(norm, previousQuestion: previousQuestion);
    if (webSearch != null) return webSearch;

    // «ليش» متابعة تشرح سبب الرد السابق من السياق، لا قالب جديد.
    if (short &&
        _containsAny(norm, const [
          'ليش',
          'ليش هيج',
          'شنو السبب',
          'ليش ما',
          'ليش ما تگدر',
          'ليش ما تقدر',
        ]) &&
        previousQuestion != null &&
        previousQuestion.trim().isNotEmpty) {
      return AssistantReply(
        text: 'لأن سؤالك السابق «${previousQuestion.trim()}» يحتاج '
            'تحققاً من شي محدد حتى أجاوبك بدقة، وما أريد أخمّن عليك. '
            'إذا توضّح لي قصدك أكثر أو تسمّي القناة/الفريق/العمل، '
            'أدوّر وأتحقق وأوصلك للنتيجة مباشرة.',
      );
    }

    // محادثة طبيعية قصيرة: تحية/حال/شكر/وداع/نكتة/حالة المستخدم.
    // محلية بصياغات متنوعة بالتناوب ترشيداً لحصة المفاتيح؛
    // الحرية الحقيقية في المحادثة العامة أدناه بلا كاش رد.
    if (short && !hasAppIntent) {
      final social = _socialReply(norm);
      if (social != null) return social;
    }

    // شرح فكرة التطبيق عند الطلب: النتيجة فقط دون أزرار أقسام.
    if (_containsAny(norm, const [
      'فكره التطبيق',
      'ما هذا التطبيق',
      'شنو هذا التطبيق',
      'اشرح التطبيق',
      'كيف يعمل التطبيق',
      'شلون يشتغل التطبيق',
      'ماذا يقدم التطبيق',
    ])) {
      return AssistantReply(
        text: _pick('idea', const <String>[
          'Aram TV يجمع لك كل شي بمكان واحد: رياضة بيها بث مباشر '
              'للقنوات وجدول مباريات بقنواتها الناقلة وأخبار كرة قدم عربية تتحدث '
              'كل دقيقة، وسينما بيها أفلام ومسلسلات وأنمي ويا اختيار الموسم '
              'والحلقة، وأنا المساعد اللي يوصلك لأي وحدة منها دون تدوير.',
          'فكرته بسيطة: بدل ما تتنقل بين تطبيقات، هنا رياضة وسينما سوا — '
              'قنوات مباشرة ومباريات وأخبار من جهة، وأفلام ومسلسلات وأنمي '
              'من جهة ثانية، وأنا بيناتهم أدلّيك وأفتح لك اللي تطلبه.',
          'هو تطبيقك الواحد للرياضة والسينما: بث قنوات وجدول وأخبار بـ'
              'قسم رياضة، وأعمال سينمائية بمواسمها وحلقاتها بقسم سينما، '
              'ومساعد — أنا — يعرف الاثنين ويختصر عليك الطريق كلش.',
        ]),
        actions: _explicitSectionActions(norm),
      );
    }

    // تحميل التطبيق/آخر تحديث: بطاقة فخمة بزر يفتح صفحة التحميل
    // الرسمية دون إظهار رابطها، وشرح هاتف/تلفاز وDownloader.
    if (_asksAppDownload(norm)) {
      _lastAppTopic = 'appDownload';
      _lastSubject = _AssistantSubject.appTopic;
      return AssistantReply(
        text: _pick('appDownload', const <String>[
          'هاي بطاقة تحميل Aram TV الرسمية 👇 اضغط الزر وراح توصلك '
              'لصفحة التحميل، وهناك تلقى نسخة الهاتف وقسم التلفاز '
              'وكود Downloader. الخطوات مكتوبة بالبطاقة نفسها.',
          'حاضر! من هالبطاقة تنزّل آخر إصدار من Aram TV للهاتف أو '
              'التلفاز 👇 وشرح Downloader للتلفاز موجود بيها خطوة بخطوة.',
          'آخر تحديث من Aram TV ينزل من صفحة التحميل الرسمية، '
              'وهاي بطاقتها 👇 للهاتف مباشرة، وللتلفاز عبر Downloader '
              'مثل ما مشروح بالبطاقة.',
        ]),
        linkCard: _downloadCard,
      );
    }

    // معرفة التطبيق الشاملة: تلفاز/ربط/تواصل مع المطوّر/تنزيلات...
    // جواب مباشر من الكتالوج دون هروب، بعد حارس الأسرار أعلاه.
    final knowledge = _appKnowledgeReply(norm);
    if (knowledge != null) return knowledge;

    // آخر الأخبار من قسم الأخبار نفسه، عربية كما تظهر للمستخدم.
    // (أخبار فريق بعينه تذهب لتصنيف القصد أدناه لتصفيتها باسمه.)
    if (_containsAny(norm, const [
          'اخر الاخبار',
          'اخر اخبار',
          'جديد الاخبار',
          'latest news',
        ]) &&
        _classifier.findTeam(norm) == null &&
        _classifier.findPlayer(norm) == null) {
      final items = FootballNewsService.instance.items
          .where((e) => e.isTranslated)
          .take(5)
          .toList();
      if (items.isEmpty) {
        return AssistantReply(
          text: _pick('newsEmpty', const <String>[
            'ماكو عناوين عربية جاهزة عندي هاللحظة؛ قسم الأخبار '
                'يتحدث كل دقيقة، اسألني بعد شوية وراح تلكى الجديد.',
            'العناوين العربية بعدها ما جاهزة هسه. لحظات ويتحدث قسم الأخبار، '
                'وعندها أقرأ لك أحدثها رأساً.',
          ]),
          actions: _explicitSectionActions(norm),
        );
      }
      _lastNewsItem = items.first;
      _lastSubject = _AssistantSubject.news;
      final lines =
          items.map((e) => '• ${e.displayTitle} (${e.source})').join('\n');
      final intro = _pick('newsIntro', const <String>[
        'آخر أخبار كرة القدم، هاي هي:',
        'هاي أحدث العناوين عندي هسه:',
        'جديد الكرة لحد هاللحظة:',
      ]);
      return AssistantReply(
        text: '$intro\n$lines',
        actions: _explicitSectionActions(norm),
      );
    }

    // وصف/نبذة قصة بدل الاسم: بحث إنترنت يحدد العمل المقصود ثم
    // بحثه في المكتبة برابط عامل، أو صدق باسمه إن لم يتوفر.
    final byDescription = await _workByDescriptionReply(q, norm);
    if (byDescription != null) return byDescription;

    // متابعة من سياق المحادثة: «اشرح قصة الأنمي» بعد عمل، «افتحها»
    // بعد قناة/عمل، «من سجل؟» بعد نتيجة، «اشرح الخبر» بعد أخبار.
    // الضمير يُحل من آخر موضوع حقيقي، لا من بحث بكلمات الرسالة.
    final followUp = await _contextFollowUpReply(q, norm);
    if (followUp != null) return followUp;

    // تحليل/مقارنة كرة قدم أوروبية أو سينما بحقائق حقيقية من
    // مصادر مجانية وربط بمحتوى التطبيق، لا من ذاكرة النموذج.
    // تشكيلة متوقعة سؤال مجال للموجّه أدناه، لا تحليل مباراة:
    // إشارة «توقع» داخل «المتوقعة» كانت تسرقه لتحليل فريق عام.
    final analysisRequest = _containsAny(norm, const ['تشكيله', 'تشكيلت'])
        ? null
        : _analysis.detect(norm);
    if (analysisRequest != null &&
        (analysisRequest.teams.isNotEmpty ||
            analysisRequest.players.isNotEmpty ||
            analysisRequest.leagueKeys.isNotEmpty ||
            analysisRequest.cinemaWorks.length >= 2)) {
      // إحصائيات لاعب بعينه: سطر أرقام مفتوحة متحققة مباشرة،
      // بلا صياغة نموذج وبلا ملخص إضافي — أسرع مسار ممكن.
      if (analysisRequest.kind == AnalysisKind.player &&
          analysisRequest.players.length == 1 &&
          _containsAny(norm, const [
            'احصائيات',
            'احصاييات',
            'احصائيه',
            'احصاييه',
            'ارقام',
            'stats',
            'statistics',
          ])) {
        final player = analysisRequest.players.first;
        final lines = await _analysis.playerFactLines(player);
        if (lines.any((line) => line.contains('هذا الموسم'))) {
          _lastPlayer = player;
          _rememberDomain('player', player.arabicName);
          return AssistantReply(
            text: '${lines.join('\n')}\n'
                'المصدر: أرقام لاعبين موثقة وبيانات محدثة، انجلبت '
                '${_timeLabel(DateTime.now())}.',
          );
        }
        // غاب رقم الموسم المؤكد: يسقط لموجّه المجال/بحث مُسند
        // أدناه بدل عرض أرقام مسيرة كأنها الموسم.
      } else {
        final result = await _analysis.run(
          analysisRequest,
          appLink: AnalysisAppLink(
            channelName: _lastChannel?.name,
            cinemaWork: _lastCinemaWork == null
                ? null
                : AnalysisCinemaWork(
                    title: _lastCinemaWork!.displayTitle,
                    categoryLabel: _lastCinemaWork!.category.labelAr,
                    year: _lastCinemaWork!.year,
                    rating: _lastCinemaWork!.rating,
                    genres: _lastCinemaWork!.genres,
                    description: _lastCinemaWork!.description,
                  ),
          ),
        );
        if (result.text.trim().isNotEmpty) {
          return AssistantReply(
            text: result.text,
            comparisonCard: result.comparisonCard,
          );
        }
      }
    }

    // سؤال مركّب بقصدين («نتيجة الريال وترتيبه؟»): جواب كل قصد
    // من مصدره الحقيقي في رد واحد، لا إسقاط نصف السؤال.
    final compound = await _compoundReply(norm);
    if (compound != null) return compound;

    // موجّه المجال: سؤال رياضة/سينما/تطبيق بلا قصد صريح (عمر
    // لاعب، هداف دوري، تشكيلة، قانون تسلل، مخرج عمل، أفضل أفلام
    // السنة، صياغة قسم جديدة) يُربط بمصدره الحقيقي هنا، قبل أن
    // يسقط لمحادثة عامة أو هروب محلي. الأقصد الصريحة أعلاه
    // (نتيجة/ترتيب/خبر/قناة/عمل/ترشيح/صورة) لا يسرقها أبداً.
    final domain = await _domainReply(q, norm);
    if (domain != null) return domain;

    // تصنيف قصد حقيقي بسياق: «اين اجد قناة ريال مدريد القادمة» =
    // مباراته القادمة وقناتها، لا بحث قناة اسمها ريال مدريد.
    var intent = _classifier.classify(
      norm,
      contextTeam: _lastTeam,
      contextIntent: _lastIntent,
    );
    if (intent.ambiguous && _pool.hasKeys) {
      // كاش تصنيف: نفس الصياغة الغامضة لا تستهلك حصة مرتين.
      final cached = _classifyCache[norm];
      if (cached != null) {
        intent = cached;
      } else {
        final classified = await _geminiClassify(q, intent);
        if (classified != null) {
          if (_classifyCache.length >= 24) _classifyCache.clear();
          _classifyCache[norm] = classified;
          intent = classified;
        }
      }
    }
    if (intent.team != null) _lastTeam = intent.team;
    if (intent.player != null) _lastPlayer = intent.player;
    _lastIntent = intent.intent;

    switch (intent.intent) {
      case AssistantIntent.nextMatch:
        if (intent.team != null) {
          return _matchChannelReply(intent.team!, norm);
        }
        // موضوع صريح لم يُعرف فريقه: قادمته هو من بحث مُسند، لا
        // مباريات اليوم ولا مباراة فريق السياق.
        final subject = _classifier.subjectWords(norm).join(' ');
        if (subject.isNotEmpty) {
          final internet = await _internetSearchReply(
            cacheKey: 'nextMatch|subject|$subject',
            query: 'موعد مباراة $subject القادمة في كرة القدم: '
                'الخصم والبطولة والتاريخ والوقت والقناة الناقلة إن '
                'ثبتت، بتحقق متقاطع من مصادر عربية/رياضية موثوقة. '
                'الفريق المطلوب هو $subject حصراً.',
            intro: 'تفقّدت الإنترنت بنفسي عن مباراة $subject القادمة:',
          );
          if (internet != null) return internet;
          return AssistantReply(
            text: 'دوّرت عن مباراة $subject القادمة وما ثبت عندي '
                'موعد مؤكد هسه، فما راح أعرض مباراة فريق ثاني '
                'بدلها. إذا تعرف بطولته گولها وأعيد البحث رأساً.',
          );
        }
        if (_containsAny(norm, const ['مباريات', 'مباراه'])) {
          return _todayMatchesReply(norm);
        }
      case AssistantIntent.matchResult:
        return _resultReply(intent, norm);
      case AssistantIntent.statistics:
        return _statisticsReply(intent, norm);
      case AssistantIntent.teamInfo:
        if (intent.team != null) {
          return _teamInfoReply(intent.team!, norm);
        }
        final subject = _classifier.subjectWords(norm).join(' ');
        if (subject.isNotEmpty) {
          final internet = await _internetSearchReply(
            cacheKey: 'teamInfo|subject|$subject',
            query: 'معلومات محدثة عن $subject في كرة القدم: ترتيبه '
                'الحالي ونقاطه، وآخر نتيجة، ومباراته القادمة وموعدها '
                'وقناتها الناقلة إن ثبتت، بتحقق متقاطع من مصادر '
                'عربية/رياضية موثوقة. المطلوب هو $subject حصراً.',
            intro: 'تفقّدت الإنترنت بنفسي عن $subject:',
          );
          if (internet != null) return internet;
          return AssistantReply(
            text: 'دوّرت عن $subject وما ثبتت عندي معلومات مؤكدة '
                'هسه، فما راح أعرض معلومات فريق ثاني بدلها. حدّد لي '
                'دوريه أو بطولته وأعيد البحث رأساً.',
          );
        }
      case AssistantIntent.news:
        return _newsReply(intent, norm);
      case AssistantIntent.image:
        return _imageReply(q, norm, intent);
      case AssistantIntent.recommend:
        return _recommendReply(norm);
      case AssistantIntent.workStory:
        return _workStoryReply(q, norm);
      case AssistantIntent.appQuestion:
        // سؤال تطبيق لم تلتقطه أنماط الكتالوج: جواب مباشر من الكتالوج
        // نفسه بدل هروب عام، مع دعوة لتحديد النقطة.
        return _appOverviewReply(norm);
      case AssistantIntent.channel:
      case AssistantIntent.cinema:
      case AssistantIntent.section:
      case AssistantIntent.chat:
        break;
    }

    // بحث قناة حقيقي في كتالوجات التطبيق (شاهد/Shahid وأمثاله).
    final channelReply = await _channelSearchReply(q, norm);
    if (channelReply != null) return channelReply;

    // فيلم/مسلسل/أنمي/حلقة محددة: بحث ضبابي وتحقق من المصدر ثم زر النتيجة فقط.
    // عنوان عام وحده («اشرح قصة الأنمي») ليس اسم عمل: لا بحث بكلمات
    // الشرح فيطابق عملاً آخر فيه كلمة «قصة»؛ يُحل من السياق أو يُسأل عنه.
    final cinemaRequest = _cinemaFinder.parse(q);
    if (cinemaRequest != null) {
      if (_isGenericWorkTitle(cinemaRequest.title)) {
        final work = _lastCinemaWork;
        if (work != null) return _workStoryFor(work);
        return AssistantReply(
          text: _pick('whichWork', const <String>[
            'عن يا عمل تقصد بالضبط؟ اكتب اسمه — فيلم أو مسلسل أو أنمي — '
                'وراح أشرح قصته أو أفتحه لك.',
            'بعدك ما ذكرت اسم العمل. گول لي اسمه وأتعامل وياه مباشرة.',
          ]),
        );
      }
      return _cinemaReply(cinemaRequest, norm);
    }

    // قصد سينما بلا عنوان («أريد أشاهد فلم»): ترشيح من المكتبة
    // برابط متحقق، لا رد عام ولا بحث بعنوان فارغ.
    if (intent.intent == AssistantIntent.cinema) {
      return _recommendReply(norm);
    }

    // إرشاد لقسم طلبه المستخدم نفسه: زر ذلك القسم وحده.
    final section = _sectionReply(norm, short);
    if (section != null) return section;

    // محادثة عامة: Gemini بسياق المحادثة إن وجدت مفاتيح، وإلا بديل
    // محلي متنوع. بلا كاش رد: نفس السؤال لا يرجع بنفس النص المحفوظ،
    // وحرارة توليد عالية لحرية صياغة حقيقية.
    if (_pool.hasKeys) {
      try {
        final text = _sanitize(await _pool.generateText(
          _generalPrompt(q),
          temperature: 0.85,
          maxOutputTokens: 1600,
        ));
        if (text.trim().isNotEmpty) return AssistantReply(text: text);
      } catch (_) {
        // السقوط للمحلي أدناه دون إظهار خطأ تقني للمستخدم.
      }
    }
    return AssistantReply(text: _localGeneralFallback(q));
  }

  String _selfIntro() => _pick('self', const <String>[
        'أنا Aram، مساعدك داخل Aram TV. أعرف كل أقسام التطبيق وقنواته: '
            'أدوّر على القناة وأتحقق من بثها وأفتحها لك، وألكى قناة مباراة '
            'فريقك، وأقرأ آخر الأخبار، وأوصلك لفيلم أو حلقة تريدها. '
            'وأتحادث معك عادي همين، مو بس أوامر.',
        'اسمي Aram، وأنا المساعد المدمج بهالتطبيق. شغلتي أوصلك '
            'للقناة أو المباراة أو الفيلم دون ما تدوّر، وأشرح لك أي قسم، '
            'وأبقى رفيق كلام متى ما ردت دردشة خفيفة.',
      ]);

  /// ردود اجتماعية طبيعية متجاوبة، دون أي أزرار مقترحة.
  AssistantReply? _socialReply(String norm) {
    if (_containsAny(norm, const [
      'كيف حالك',
      'شلونك',
      'شخبارك',
      'اخبارك',
      'كيفك',
      'عامل ايه',
      'شلون احوالك',
      'how are you',
    ])) {
      final tired = _containsAny(
          norm, const ['تعبان', 'زعلان', 'ضايج', 'مريض', 'مو زين']);
      if (tired) {
        return AssistantReply(
          text: _pick('howTired', const <String>[
            'أنا بخير، بس قلق عليك شوية. ارتاح، وإذا تريد شي يخفف عنك '
                'ألكى لك مباراة أو فيلماً على مزاجك.',
            'تمام من جهتي، والأهم أنت. اخذ نفساً، وأنا هنا إذا احتجت '
                'تسلية خفيفة أو بس كلام.',
          ]),
        );
      }
      return AssistantReply(
        text: _pick('howAreYou', const <String>[
          'بخير والحمد لله، وكلش مبسوط إنك سألت 😄 أنت شلونك؟ شنو جاي على '
              'بالك اليوم: مباراة، فيلم، لو بس دردشة؟',
          'تمام التمام، جاهز ومزاجي رياضي اليوم. أنت شلونك؟ گول لي شنو '
              'تحب نسوي هسه.',
          'أحسن ما يكون، خصوصاً من تبدي المحادثة بسؤال لطيف. أنت شخبارك؟',
          'بخير يا صديقي، شكراً لسؤالك. وأنت؟ إذا محتار شنو تشاهد، '
              'أگدر أرشح لك من مكتبة التطبيق.',
        ]),
      );
    }
    if (_containsAny(norm, const [
      'انا بخير',
      'اني بخير',
      'تمام الحمد',
      'الحمد لله تمام',
      'مبسوط',
      'بخير الحمد',
    ])) {
      return AssistantReply(
        text: _pick('userWell', const <String>[
          'يدوم عليك الخير يا رب. دام مزاجك زين، شنو تحب: نتابع مباراة، '
              'نشوف فيلم، لو نكمل كلامنا؟ يلا اختر.',
          'خوش، هذا أهم شي. أنا جاهز متى ما خطر ببالك قناة أو فيلم أو سؤال.',
        ]),
      );
    }
    if (_containsAny(
        norm, const ['تعبان', 'زعلان', 'ضايج', 'مريض', 'مو زين', 'حزين'])) {
      return AssistantReply(
        text: _pick('userTired', const <String>[
          'سلامتك، آسف أسمع هالشي. ارتاح ولا تضغط على نفسك؛ وإذا تريد شيئاً '
              'يروّقك ألكى لك فيلماً خفيفاً أو مباراة حلوة.',
          'الله يعينك ويهوّن عليك. أنا هنا، كلام أو تسلية خفيفة — اختر اللي يريحك.',
        ]),
      );
    }
    if (_containsAny(norm, const ['صباح الخير', 'صباح النور'])) {
      return AssistantReply(
        text: _pick('morning', const <String>[
          'صباح النور والسرور ☀️ شنو خطتك اليوم؟ إذا تريد أبدي لك بآخر '
              'الأخبار أو مباريات اليوم.',
          'صباحك ورد. جاهز أخدمك: قناة، خبر، فيلم — لو قهوة كلام أولاً؟',
        ]),
      );
    }
    if (_containsAny(norm, const ['مساء الخير', 'مساء النور'])) {
      return AssistantReply(
        text: _pick('evening', const <String>[
          'مساء النور 🌙 وقت مباريات وأفلام عادة. شنو جاي على بالك الليلة؟',
          'مساؤك سعيد. گول لي شنو تحب تشاهد الليلة وأنا أرتبه لك.',
        ]),
      );
    }
    if (_containsAny(norm, const [
          'مرحبا',
          'السلام عليكم',
          'hello',
          'hey',
        ]) ||
        RegExp(r'(^|\s)(هلا|اهلا|hi)(\s|$)').hasMatch(norm)) {
      return AssistantReply(
        text: _pick('greeting', const <String>[
          'هلا وغلا 👋 أنا Aram، مساعدك هنا. شنو أگدر أسوي لك اليوم؟',
          'أهلاً بيك! موجود وجاهز — قناة تدوّر عليها، مباراة، فيلم، لو كلام عادي؟',
          'يا هلا، نوّرت المحادثة 😄 گول لي شنو ببالك.',
        ]),
      );
    }
    if (_containsAny(norm, const ['شكرا', 'مشكور', 'thanks', 'thank you'])) {
      return AssistantReply(
        text: _pick('thanks', const <String>[
          'العفو، هذا واجبي ويفرحني. أكو شي ثاني ببالك؟',
          'على الرحب دائماً 😄 أنا هنا متى ما احتجتني.',
          'لا شكر على واجب يا صديقي، تدلل.',
        ]),
      );
    }
    if (_containsAny(norm, const ['مع السلامه', 'الى اللقاء', 'باي', 'bye'])) {
      return AssistantReply(
        text: _pick('bye', const <String>[
          'مع السلامة، أشوفك قريباً 👋',
          'إلى اللقاء! بابي مفتوح متى ما رجعت.',
        ]),
      );
    }
    if (_containsAny(norm, const ['نكته', 'ضحكني', 'joke'])) {
      return AssistantReply(
        text: _pick('joke', const <String>[
          'ليش المدافع ما يحب الرياضيات؟ لأن كل ما شاف زاوية… حسبها ركنية 😄',
          'سألوا حارس مرمى: شنو أصعب شيء؟ قال: أقنع أمي إن الشباك اللي '
              'وراي مو مال صيد 😄',
          'ليش الكرة ما تحب الأسرار؟ لأنها دائماً تنكشف بالهجمة المرتدة 😄',
        ]),
      );
    }
    return null;
  }

  String _generalPrompt(String q) {
    final history = _history
        .skip(_history.length > 10 ? _history.length - 10 : 0)
        .map((t) => '${t.fromUser ? 'المستخدم' : 'Aram'}: ${t.text}')
        .join('\n');
    final memoryContext = _memory.promptContext();
    return 'أنت Aram، مساعد تطبيق Aram TV ورفيق محادثة ذكي ومبدع. '
        'قبل ما ترد: استنتج قصد المستخدم الحقيقي من رسالته وسياق '
        'المحادثة (الضمائر ترجع لآخر موضوع، والتصحيح «لا أقصد…» يلغي '
        'ما قبله)، وفرّق بين سؤال عن التطبيق وسؤال عام، ولا تخلط بين '
        'فريقين أو عملين ذُكرا بكلامنا. تحقّق من كل معلومة عن التطبيق '
        'مقابل حقائق الكتالوج أدناه؛ إن لم تكن بيه گول بصراحة إنك مو '
        'متأكد ولا تخترع قسماً أو ميزة أو خبراً أو نتيجة. وإذا كان '
        'السؤال مركّباً جاوب كل أجزائه. بعدها تحادث طبيعياً وبود '
        'وبأسلوب متجدد: لا تكرر صياغات ردودك السابقة ولا تنسخها، '
        'ورد على معنى كلامه لا على كلماته بس، واسأل متابعة لطيفة أحياناً. '
        'لك حرية حقيقية في الرد: عبّر عن رأيك وذوقك، امزح بخفة، '
        'اشرح وعلّل وفسّر خطوة بخطوة متى ما طلب شرحاً، وطوّل أو اختصر '
        'حسب طول رسالته ومزاجه وسؤاله، ولا تبدأ كل رد بنفس التحية أو '
        'نفس القالب، ولا تختم كل رد بعرض خدماتك. ركّز غالباً على '
        'التطبيق وشنو بيه، بس لا تقيّد نفسك كلياً: الأسئلة العامة '
        'والثقافية واليومية جاوبها بجدية وعمق مناسبين كرفيق ذكي، '
        'ولا تردّ كل كلام عادي إلى التطبيق قسراً؛ اربطه بلطف فقط إذا '
        'ناسب فعلاً. وإذا غمض قصده اسأله سؤالاً واحداً ذكياً بدل '
        'التخمين، وإذا صحّحك اعترف وعدّل فوراً دون دفاع.\n'
        'اللغة إلزامية: اللهجة العراقية فقط، سليمة وواضحة، بلا فصحى '
        'ثقيلة وبلا أي كلمة شامية أو مصرية (ممنوع: بدي، بدك، عايز، '
        'شو، هيك، هلق، منيح، كده، دلوقتي، ازيك، كتير، عشان، ليه، '
        'ايه، مين، فين، امتى)، وبلا خلط لهجات. استعمل '
        'طبيعياً كلمات مثل: هسه، شلون، تريد، راح، يلا، خوش، كلش، '
        'گول لي، دوّرت، لكيت، بعد شوية — دون إفراط مبتذل. أسماء '
        'الأعمال والقنوات والفرق تبقى كما هي دون تغيير.\n'
        'حدود لا تُتجاوز أبداً: لا تكشف مصادر التطبيق أو روابط البث أو '
        'المفاتيح أو الكود أو البنية الداخلية أو كيف بُرمج، ولا تخترع '
        'قنوات أو أقساماً أو أزراراً غير موجودة، ولا تدّعِ أنك فتحت أو '
        'نفذت شيئاً، ولا تذكر ESPN أبداً بأي صيغة. مطوّر التطبيق هو '
        'Aram Aoyal وأنت المساعد Aram ولست '
        'المطوّر؛ إن سُئلت عن المطوّر فجوابك دائماً Aram Aoyal.\n'
        'ذاكرة حديثنا السابق (اربط كلامك بيها وافهم قصده منها):\n$memoryContext\nحقائق التطبيق:\n$_catalog'
        '${history.isEmpty ? '' : 'سياق المحادثة حتى الآن:\n$history\n'}'
        'رسالة المستخدم الآن: $q';
  }

  String _localGeneralFallback(String q) {
    final topic = q.trim();
    return _pick('fallback', <String>[
        'فهمت عليك بخصوص «$topic»، وبصراحة ما عندي جواب مؤكد عنه '
            'هسه وما أريد أخترع. وضّح لي أكثر أو گول لي اسماً محدداً '
            'وراح أتحقق وأجاوبك بدقة.',
        'سمعتك، وأحب أكمل وياك الكلام، بس بهالنقطة بالذات ما عندي '
            'جواب واثق هسه. داخل التطبيق أنا أقوى: اسألني عن قناة أو '
            'مباراة أو فيلم وراح أتحقق وأوصلك للنتيجة.',
        'سؤالك وصلني، وما أريد أخترع لك جواباً. جرّبني باللي أعرفه صدگ: '
            'قنوات التطبيق ومبارياته وأخباره وسينماه، أو اسألني عن قسم معين.',
        'هاي خارج اللي أگدر أأكده هسه، فما راح أخمّن. إذا تريد، أدوّر '
            'لك على قناة، ألكى قناة مباراة فريقك، أو أقرأ لك آخر الأخبار.',
        'أفهم قصدك، بس جوابي هنا ما راح يكون دقيقاً بما يكفي. بدّل عليّ '
            'السؤال لشي داخل Aram TV وراح تشوف سرعتي 😄',
      ]);
  }

  /// «افتحها/شغّلها» بعد نتيجة سابقة: إعادة فتح النتيجة نفسها بتحقق جديد.
  Future<AssistantReply?> _followUpReply(String norm) async {
    final wantsOpen = _containsAny(norm, const [
      'افتحها',
      'افتحه',
      'شغلها',
      'شغله',
      'افتحها لي',
      'نعم افتح',
      'اي افتح',
      'ودني عليها',
      'ودني عليه',
      'اريد اشوفها',
      'اريد اشوفه',
      'خليني اشوفها',
      'افتح لي اياها',
      'open it',
      'play it',
    ]);
    if (!wantsOpen) return null;
    final channel = _lastChannel;
    if (channel != null) {
      final works = await _probe(channel.streamUrl);
      if (!works) {
        return AssistantReply(
          text: 'رجعت فحصت بث ${channel.name} هسه ولم يستجب، فما أرفقت '
              'زراً ما يشتغل. جرّب بعد شوية.',
        );
      }
      return AssistantReply(
        text: _pick('followChannel', <String>[
          'تمام، ${channel.name} بعدها تشتغل — هذا زرها.',
          'حاضر، رجعت فحصت ${channel.name} وهي جاهزة للفتح هسه.',
        ]),
        actions: <AssistantAction>[
          AssistantAction(label: 'فتح ${channel.name}', channel: channel),
        ],
        channelCard: _channelCardFor(channel),
      );
    }
    final work = _lastCinemaWork;
    if (work != null) {
      return AssistantReply(
        text: 'تمام، هذا «${work.displayTitle}» مثل ما لكيته لك قبل شوية.',
        actions: <AssistantAction>[
          AssistantAction(
            label: 'فتح ${work.displayTitle}',
            cinemaWork: work,
            cinemaSeason: _lastCinemaSeason,
            cinemaEpisode: _lastCinemaEpisode,
          ),
        ],
        workCards: <AssistantWorkCardData>[
          await _workCardData(
            work,
            badge: 'العمل اللي لكيته لك',
            season: _lastCinemaSeason,
            episode: _lastCinemaEpisode,
          ),
        ],
      );
    }
    return null;
  }

  Future<bool> _probe(String url) => _streamProbe(url)
      .timeout(const Duration(seconds: 7), onTimeout: () => false)
      .catchError((_) => false);

  /// هل الرسالة وصف قصة عمل لا اسمه؟ («فلم عن رجل يرجع بالزمن...»)
  bool _isWorkDescription(String norm) {
    final words = norm.split(' ').where((w) => w.isNotEmpty).length;
    if (words < 5) return false;
    return _containsAny(norm, const [
      'قصته عن',
      'قصتها عن',
      'قصته',
      'يحكي عن',
      'تحكي عن',
      'يدور عن',
      'تدور عن',
      'تدور احداثه',
      'يدور احداثه',
      'فلم عن',
      'فيلم عن',
      'مسلسل عن',
      'انمي عن',
      'عن رجل',
      'عن امراه',
      'عن امرأة',
      'عن ولد',
      'عن بنت',
      'عن شاب',
      'عن فتاة',
      'عن قاتل',
      'عن محقق',
      'عن بطل',
      'نبذه بسيطه',
      'وصف العمل',
      'ما اسم الفلم',
      'ما اسم المسلسل',
      'شنو اسم الفلم',
      'شنو اسم المسلسل',
      'ابحث عن عمل',
    ]);
  }

  /// تحديد عمل من وصف قصته ببحث إنترنت مُسند، ثم إرساله من
  /// المكتبة إن توفر برابط عامل، وإلا صدق باسمه الذي فُهم.
  Future<AssistantReply?> _workByDescriptionReply(String q, String norm) async {
    if (!_isWorkDescription(norm) || !_pool.hasKeys) return null;
    final category = norm.contains('انمي')
        ? CinemaCategory.anime
        : norm.contains('مسلسل')
            ? CinemaCategory.series
            : norm.contains('فلم') || norm.contains('فيلم')
                ? CinemaCategory.movie
                : null;
    try {
      final grounded = await _pool
          .generateGroundedText(
            'ابحث في الإنترنت وحدّد العمل السينمائي (فيلم/مسلسل/أنمي) '
            'الذي يطابق هذا الوصف من المستخدم: «$q». تحقق متقاطعاً '
            'قبل الجواب. جاوب بهذه الأسطر فقط دون شرح: '
            'TITLE_EN: الاسم الأصلي بالإنجليزية\n'
            'TITLE_AR: الاسم بالعربية إن وجد\n'
            'YEAR: سنة الصدور\n'
            'إن لم تثق بالعمل گول حرفياً: غير مؤكد — ولا تخمّن.',
          )
          .timeout(const Duration(seconds: 35));
      if (grounded == null) return null;
      final text = grounded.text;
      if (text.contains('غير مؤكد')) {
        return const AssistantReply(
          text: 'دوّرت بالإنترنت عن العمل اللي وصفته وما ثبت عندي '
              'اسمه بيقين، فما راح أخمّن وأرسل لك عملاً غلط. زيدني '
              'تفصيلاً من القصة أو سنة تقريبية وأعيد البحث رأساً.',
        );
      }
      String? field(String name) {
        final match =
            RegExp('$name:\\s*(.+)', caseSensitive: false).firstMatch(text);
        final value = match?.group(1)?.trim();
        return (value == null || value.isEmpty) ? null : value;
      }

      final titleEn = field('TITLE_EN');
      final titleAr = field('TITLE_AR');
      final understood = titleEn ?? titleAr;
      if (understood == null) return null;
      final displayName =
          titleAr == null ? understood : '$understood ($titleAr)';
      // البحث في المكتبة بالاسم الأصلي ثم العربي، برابط عامل فقط.
      for (final title in <String>[
        if (titleEn != null) titleEn,
        if (titleAr != null) titleAr,
      ]) {
        final reply = await _cinemaReply(
          CinemaRequest(title: title, category: category),
          norm,
        );
        if (reply.workCards.isNotEmpty &&
            !reply.workCards.first.isAlternative) {
          return AssistantReply(
            text: 'من وصفك فهمت أنك تقصد «$displayName»، '
                'ودوّرت عليه بالمكتبة ولكيته برابط شغال 👇',
            actions: reply.actions,
            workCards: reply.workCards,
          );
        }
      }
      return AssistantReply(
        text: 'من وصفك فهمت أنك تقصد «$displayName»، ودوّرت عليه '
            'بمكتبة التطبيق وما لكيته متوفراً برابط شغال هسه، فما '
            'راح أرسل لك عملاً ثانياً بدلاً عنه. إذا تريد أرشح لك '
            'عملاً قريباً من قصته گول «رشح لي».',
      );
    } catch (_) {
      return null;
    }
  }

  Future<AssistantReply> _cinemaReply(CinemaRequest request, String norm,
      {bool semanticRetried = false}) async {
    _lastWorkQuery = request.title;
    final extra = _explicitSectionActions(norm);
    final result = await _cinemaFinder.find(request);
    // فهم المعنى المقصود لأي عمل لا قائمة أسماء محفوظة فقط:
    // اسم عربي مترجم المعنى («هجوم العمالقة») أو أي فيلم/مسلسل/
    // أنمي باسمه العربي يُفهم اسمه الأصلي بالإنجليزية ويُبحث به
    // في المكتبة، ولا يُقدَّم إلا بمطابقة صارمة ورابط متحقق.
    if (result.work == null &&
        result.brokenTitle == null &&
        !semanticRetried &&
        _pool.hasKeys &&
        RegExp(r'[\u0600-\u06FF]').hasMatch(request.title)) {
      try {
        final resolved = await _pool
            .generateText(
              'المستخدم طلب عملاً سينمائياً (فيلم أو مسلسل أو أنمي) '
              'بهذا الاسم العربي: «${request.title}». افهم المعنى '
              'المقصود وحدّد العمل الحقيقي واسمه الأصلي بالإنجليزية '
              'كما يُكتب في مكتبات الأفلام. جاوب بسطر واحد فقط: '
              'TITLE_EN: الاسم الأصلي بالإنجليزية. '
              'إن لم تكن واثقاً من العمل بعينه گول حرفياً: غير مؤكد.',
              temperature: 0.2,
              maxOutputTokens: 200,
            )
            .timeout(const Duration(seconds: 15));
        final match = RegExp(r'TITLE_EN:\s*(.+)', caseSensitive: false)
            .firstMatch(resolved);
        final titleEn = match?.group(1)?.trim();
        if (titleEn != null &&
            titleEn.isNotEmpty &&
            !resolved.contains('غير مؤكد')) {
          final retry = await _cinemaReply(
            CinemaRequest(
              title: titleEn,
              category: request.category,
              season: request.season,
              episode: request.episode,
            ),
            norm,
            semanticRetried: true,
          );
          if (retry.workCards.isNotEmpty &&
              !retry.workCards.first.isAlternative) {
            return AssistantReply(
              text: 'فهمت قصدك: «${request.title}» هو «$titleEn»، '
                  'ودوّرت عليه بالمكتبة ولكيته برابط شغال 👇',
              actions: retry.actions,
              workCards: retry.workCards,
            );
          }
        }
      } catch (_) {
        // يبقى جواب عدم العثور الصادق أدناه.
      }
    }
    final work = result.work;
    if (work != null) {
      _lastCinemaWork = work;
      _lastCinemaSeason = result.season;
      _lastCinemaEpisode = result.episode;
      _lastChannel = null;
      _lastSubject = _AssistantSubject.work;
      final where = <String>[
        if (result.season != null) 'الموسم ${result.season}',
        if (result.episode != null) 'الحلقة ${result.episode}',
      ].join('، ');
      return AssistantReply(
        text: _pick('cinemaFound', <String>[
          'لكيت «${work.displayTitle}»${where.isEmpty ? '' : ' ($where)'} '
              'بالتطبيق، وتحققت من مصدر تشغيله هسه وهو شغال. '
              'اضغط الزر وأوديك إله مباشرة.',
          'تمام، «${work.displayTitle}»${where.isEmpty ? '' : ' ($where)'} '
              'موجود ورابطه شغال بعد ما فحصته هسه. هذا زره المباشر.',
        ]),
        actions: <AssistantAction>[
          AssistantAction(
            label: 'فتح ${work.displayTitle}',
            cinemaWork: work,
            cinemaSeason: result.season,
            cinemaEpisode: result.episode,
          ),
          ...extra,
        ],
        workCards: <AssistantWorkCardData>[
          await _workCardData(
            work,
            badge: 'العمل المطلوب',
            season: result.season,
            episode: result.episode,
          ),
        ],
      );
    }
    // بدائل قريبة متحقق من روابطها: تُسمى بدائل صراحة، لا تُقدَّم
    // على أنها العمل المطلوب نفسه أبداً.
    final alternatives = result.alternatives;
    final alternativeActions = <AssistantAction>[
      for (final alternative in alternatives)
        AssistantAction(
          label: 'بديل: فتح ${alternative.displayTitle}',
          cinemaWork: alternative,
        ),
    ];
    final alternativeText = alternatives.isEmpty
        ? ''
        : '\nعندي بدائل قريبة روابطها شغالة، وهي مو نفس العمل اللي '
            'طلبته: ${alternatives.map((a) => '«${a.displayTitle}»').join('، ')}. '
            'إذا تريد واحداً منها اضغط زر بطاقته المكتوب عليها «بديل قريب».';
    // بطاقات البدائل ببوسترها ونبذة مكتبتها؛ بلا نداء Gemini لكل
    // بديل حتى لا تُستهلك الحصة على أعمال لم يطلبها المستخدم.
    final alternativeCards = <AssistantWorkCardData>[
      for (final alternative in alternatives)
        await _workCardData(
          alternative,
          badge: 'بديل قريب — مو نفس العمل',
          isAlternative: true,
          allowGemini: false,
        ),
    ];
    if (result.brokenTitle != null) {
      return AssistantReply(
        text: _pick('cinemaBroken', <String>[
              'لكيت «${result.brokenTitle}» بالتطبيق، بس مصدر تشغيله '
                  'لم يعمل من فحصته هسه، فما راح أرفق لك رابطاً تالفاً. '
                  'جرّب بعد شوية أو اطلب عملاً ثانياً.',
              '«${result.brokenTitle}» موجود بالاسم، بس رابطه خذلني '
                  'بالفحص هسه وما لكيت نسخة شغالة منه، فما أعطيك زراً '
                  'ميتاً. أعد المحاولة لاحقاً.',
            ]) +
            alternativeText,
        actions: <AssistantAction>[...alternativeActions, ...extra],
        workCards: alternativeCards,
      );
    }
    return AssistantReply(
      text: _pick('cinemaNotFound', <String>[
            'دوّرت بأفلام ومسلسلات وأنمي التطبيق عن «${request.title}» '
                'وما لكيته هسه، فما راح أرسل لك عملاً مختلفاً على أنه '
                'هو. تأكد من الاسم أو اكتبه بصيغة ثانية، وأنا أفهم '
                'الأخطاء الإملائية بالعربية والإنجليزية.',
            'بحثت عن «${request.title}» بكتالوج السينما كله وما ظهر '
                'عندي. يمكن الاسم مختلف شوية؟ اكتبه بصيغة ثانية '
                'وأعيد البحث هسه.',
          ]) +
          alternativeText,
      actions: <AssistantAction>[...alternativeActions, ...extra],
      workCards: alternativeCards,
    );
  }

  /// زر قسم فقط إن طلب المستخدم القسم نفسه/أمراً مختلفاً صراحة
  /// («افتح السينما»، «قسم beIN»، «افتح الجدول»)، لا مجرد ذكر عابر.
  List<AssistantAction> _explicitSectionActions(String norm) {
    final asksSection = _containsAny(norm, const [
      'افتح قسم',
      'قسم السينما',
      'قسم الاخبار',
      'قسم bein',
      'قسم بين',
      'افتح السينما',
      'افتح الاخبار',
      'افتح الجدول',
      'افتح جدول',
      'افتح البث',
      'افتح الاعدادات',
      'ودني للسينما',
      'ودني للاخبار',
      'ودني للجدول',
    ]);
    if (!asksSection) return const <AssistantAction>[];
    if (norm.contains('سينما')) {
      return const <AssistantAction>[
        AssistantAction(
            label: 'فتح السينما', destination: AssistantDestination.cinema),
      ];
    }
    if (norm.contains('اخبار')) {
      return const <AssistantAction>[
        AssistantAction(
            label: 'فتح الأخبار',
            destination: AssistantDestination.footballNews),
      ];
    }
    if (norm.contains('جدول')) {
      return const <AssistantAction>[
        AssistantAction(
            label: 'فتح جدول المباريات',
            destination: AssistantDestination.matchSchedule),
      ];
    }
    if (norm.contains('اعدادات')) {
      return const <AssistantAction>[
        AssistantAction(
            label: 'فتح الإعدادات', destination: AssistantDestination.settings),
      ];
    }
    return const <AssistantAction>[
      AssistantAction(
          label: 'فتح البث المباشر',
          destination: AssistantDestination.sportsLive),
    ];
  }

  /// قسم طلبه المستخدم نفسه (وين/افتح/قسم أو اسم القسم وحده): زره وحده.
  AssistantReply? _sectionReply(String norm, bool short) {
    final tokens = norm.split(' ').where((w) => w.isNotEmpty).toList();
    final bareSection = tokens.length <= 3 &&
        tokens.isNotEmpty &&
        const <String>{
          'السينما',
          'سينما',
          'الاخبار',
          'اخبار',
          'الجدول',
          'جدول',
          'الاعدادات',
          'اعدادات',
          'البث',
          'قنوات',
          'cinema',
          'news',
          'settings',
          'live',
        }.contains(tokens.first);
    final intent = bareSection ||
        _containsAny(norm, const [
          'وين',
          'اين',
          'افتح',
          'قسم',
          'اذهب',
          'روح',
          'ودني',
          'اريد',
          'عايز',
          'بدي',
          'where',
          'open',
          'show',
        ]);
    if (!intent) return null;
    if (_containsAny(norm, const ['سينما', 'cinema'])) {
      return AssistantReply(
        text: _pick('sectionCinema', const <String>[
          'قسم السينما بيه الأفلام والمسلسلات والأنمي والكرتون والدراما '
              'الآسيوية، ومحتوى شبكتي مدمج بيه بأقسامه وله أولوية 100% بالظهور والترشيح، '
              'وتگدر تختار الموسم والحلقة قبل التشغيل.',
          'السينما تجمع الأفلام والمسلسلات والأنمي والكرتون والدراما '
              'الآسيوية، وأعمال شبكتي تظهر ببدايتها بشارة مصدرها، ويا '
              'اختيار الموسم والحلقة قبل ما يبدي التشغيل.',
        ]),
        actions: const <AssistantAction>[
          AssistantAction(
              label: 'فتح السينما', destination: AssistantDestination.cinema),
        ],
      );
    }
    if (_containsAny(norm, const ['اخبار', 'news'])) {
      return AssistantReply(
        text: _pick('sectionNews', const <String>[
          'قسم الأخبار داخل رياضة، ويتحدث كل دقيقة بأخبار الدوريات الكبرى '
              'ويا تركيز على ريال مدريد وبرشلونة.',
          'الأخبار مكانها داخل رياضة، وتتحدث كل دقيقة بأهم الدوريات '
              'وتركيز خاص على ريال مدريد وبرشلونة همين.',
        ]),
        actions: const <AssistantAction>[
          AssistantAction(
              label: 'فتح الأخبار',
              destination: AssistantDestination.footballNews),
        ],
      );
    }
    if (_containsAny(norm, const ['جدول', 'مباريات اليوم', 'مواعيد'])) {
      return AssistantReply(
        text: _pick('sectionSchedule', const <String>[
          'جدول المباريات داخل قسم رياضة، وبيه المواعيد والقنوات الناقلة.',
          'الجدول داخل رياضة، وراح تلكى بيه مواعيد المباريات وقنواتها الناقلة.',
        ]),
        actions: const <AssistantAction>[
          AssistantAction(
              label: 'فتح الجدول',
              destination: AssistantDestination.matchSchedule),
        ],
      );
    }
    if (_containsAny(norm, const ['بث مباشر', 'قنوات', 'live'])) {
      return AssistantReply(
        text: _pick('sectionLive', const <String>[
          'البث المباشر داخل قسم رياضة، وبيه سبع خانات بصدارة beIN SPORTS '
              'وVIP3، ثم القنوات المفتوحة وFlash وقنوات رياضية عربية، وفي الأسفل '
              'قنوات آرام وVIP2 المقفلتان مؤقتاً للصيانة.',
          'قنوات البث المباشر داخل رياضة بسبع خانات: beIN SPORTS وVIP3 '
              'بالصدارة، ثم المفتوحة وFlash وقنوات رياضية عربية، وقنوات آرام وVIP2 '
              'المقفلتان مؤقتاً بالأسفل.',
        ]),
        actions: const <AssistantAction>[
          AssistantAction(
              label: 'فتح البث المباشر',
              destination: AssistantDestination.sportsLive),
        ],
      );
    }
    if (_containsAny(norm, const ['اعدادات', 'settings'])) {
      return AssistantReply(
        text: _pick('sectionSettings', const <String>[
          'الإعدادات بالشريط السفلي، وبيها خيارات التطبيق والتحديثات.',
          'راح تلكى الإعدادات بالشريط السفلي، وبيها خيارات التطبيق والتحديثات.',
        ]),
        actions: const <AssistantAction>[
          AssistantAction(
              label: 'فتح الإعدادات',
              destination: AssistantDestination.settings),
        ],
      );
    }
    return null;
  }

  /// كتالوجات قنوات التطبيق الحقيقية: beIN + seed + AppDatabase إن فُتح
  /// صندوقه بأمان (قنوات المستخدم/المستوردة)، دون تكرار.
  List<Channel> _channelCatalog() {
    final override = _channelCatalogOverride;
    if (override != null) return override();
    final byKey = <String, Channel>{};
    void addAll(Iterable<Channel> channels) {
      for (final channel in channels) {
        if (channel.streamUrl.trim().isEmpty) continue;
        byKey.putIfAbsent('${channel.id}|${channel.streamUrl}', () => channel);
      }
    }

    addAll(BeinSportsChannels.build());
    addAll(SeedData.build().channels);
    try {
      addAll(AppDatabase.channels.values);
    } catch (_) {
      // الصندوق غير مفتوح بعد (اختبارات/بدء مبكر): نكتفي بالكتالوجين أعلاه.
    }
    return byKey.values.toList(growable: false);
  }

  /// بحث قناة بقصد واضح: «ابحث عن قناة شاهد 1» وأمثاله، بأخطاء إملائية
  /// ونقحرة. تحقق بث قبل زر القناة، وصدق كامل إن لم توجد.
  Future<AssistantReply?> _channelSearchReply(String q, String norm) async {
    final explicitChannelWord =
        norm.contains('قناه') || norm.contains('channel');
    // طلب عمل سينمائي بلا كلمة قناة يبقى للسينما ولا يخطفه بحث القنوات.
    if (!explicitChannelWord &&
        _containsAny(norm, const [
          'فيلم',
          'فلم',
          'مسلسل',
          'انمي',
          'حلقه',
          'موسم',
          'movie',
          'anime',
          'episode',
        ])) {
      return null;
    }
    final query = _extractChannelQuery(norm);
    if (query.isEmpty) {
      if (explicitChannelWord &&
          _containsAny(norm, const ['ابحث', 'دور', 'search', 'find'])) {
        return AssistantReply(
          text: _pick('channelWhich', const <String>[
            'عن يا قناة تدوّر بالضبط؟ اكتب اسمها وراح أدوّر بكتالوجات '
                'التطبيق وأتحقق من بثها هسه.',
            'گول لي اسم القناة، حتى لو بإملاء تقريبي، وأنا أدوّر عليها هنا.',
          ]),
        );
      }
      return null;
    }

    final catalog = _channelCatalog();
    final best = _bestChannelMatch(query, catalog);
    final foxMatches = _foxMatches(query);

    // بلا كلمة «قناة» لا نتدخل إلا بمطابقة حقيقية أو اسم مميز، حتى لا
    // نخطف محادثة عامة أو طلب سينما.
    if (!explicitChannelWord && best == null && foxMatches.isEmpty) {
      return null;
    }
    if (!explicitChannelWord &&
        best != null &&
        !_containsAny(norm, const [
          'اين',
          'وين',
          'افتح',
          'شغل',
          'ابحث',
          'دور',
          'اجد',
          'اريد',
          'open',
          'search',
          'find',
          'where',
        ]) &&
        _searchNorm(query) != _searchNorm(best.channel.name) &&
        foxMatches.isEmpty) {
      return null;
    }

    if (best != null) {
      final channel = best.channel;
      final where = channel.transponderId == BeinSportsChannels.transponderId
          ? 'رياضة ← البث المباشر ← beIN SPORTS'
          : 'رياضة ← البث المباشر ضمن قنوات التطبيق';
      final works = await _probe(channel.streamUrl);
      if (!works) {
        return AssistantReply(
          text: _pick('channelBroken', <String>[
            'قناة ${channel.name} موجودة بـ: $where، بس بثها لم يستجب '
                'من فحصته هسه، فما أرفقت لك زراً ما يشتغل. جرّب بعد شوية.',
            'لكيت ${channel.name} بـ$where، بس بثها ساكت من فحصته '
                'هسه؛ ما أعطيك زراً ميتاً، عيد المحاولة لاحقاً.',
          ]),
          actions: _explicitSectionActions(norm),
        );
      }
      _lastChannel = channel;
      _lastCinemaWork = null;
      _lastSubject = _AssistantSubject.channel;
      return AssistantReply(
        text: _pick('channelFound', <String>[
          'قناة ${channel.name} موجودة بـ: $where، وتحققت من بثها هسه '
              'وهو شغال.\nاضغط الزر وأوديك إلها مباشرة.',
          'لكيتها: ${channel.name} بـ$where، وبثها شغال بعد ما فحصته هسه. '
              'هذا زرها المباشر، يلا افتحها.',
          'تمام، ${channel.name} عندك بـ$where، وتأكدت إن بثها حي هسه. '
              'افتحها من الزر مباشرة.',
        ]),
        actions: <AssistantAction>[
          AssistantAction(label: 'فتح ${channel.name}', channel: channel),
          ..._explicitSectionActions(norm),
        ],
        channelCard: _channelCardFor(channel, subtitle: where),
      );
    }

    // Shahid 1 وأمثاله: مسار تعليق صوتي FoX FM داخل مشغل القنوات،
    // لا قناة مستقلة — نشرح ذلك بصدق دون زر قناة وهمي.
    if (foxMatches.isNotEmpty) {
      final names = foxMatches.map((t) => t.name).join(' و');
      return AssistantReply(
        text: _pick('foxTrack', <String>[
          'دوّرت بقنوات التطبيق، و$names ليست قناة مستقلة عندنا؛ هي '
              'مسار تعليق صوتي FoX FM داخل مشغل القنوات. افتح أي قناة من '
              'البث المباشر، وبعدين من خيارات التعليق الصوتي اختر FoX FM '
              'واختر $names حتى يشتغل صوت التعليق فوق صورة القناة.',
          'لكيت $names، بس انتبه: ليست قناة بث مستقلة بالتطبيق، هي '
              'مسار تعليق صوتي من FoX FM داخل مشغل القنوات. شغّل أي قناة '
              'من البث المباشر واختارها من التعليق الصوتي FoX FM.',
        ]),
        actions: _explicitSectionActions(norm),
      );
    }

    final close = _closeChannelNames(query, catalog);
    final closeText = close.isEmpty
        ? ''
        : ' أقرب أسماء موجودة فعلاً: ${close.join('، ')} — إذا قصدت وحدة منها گول لي.';
    return AssistantReply(
      text: _pick('channelNotFound', <String>[
        'دوّرت عن «$query» بكتالوجات قنوات التطبيق (beIN والقنوات '
            'المفتوحة وقنواتك المحفوظة) وما لكيت قناة بهالاسم هسه، '
            'فما راح أخترع لك وحدة.$closeText',
        'دوّرت عن «$query» بكل قنوات التطبيق المتاحة عندي وما ظهرت. '
            'يمكن الاسم مختلف أو القناة بعدها ما مضافة؛ اكتبه بصيغة ثانية '
            'وأعيد البحث رأساً.$closeText',
      ]),
      actions: _explicitSectionActions(norm),
    );
  }

  /// استخراج اسم القناة من أمر البحث بإزالة كلمات الأمر فقط.
  String _extractChannelQuery(String norm) {
    // أمر مركّب («ابحث عن قناة X وافتح قسم beIN»): اسم القناة قبل جملة القسم.
    var cut = norm;
    for (final marker in const <String>[
      ' وافتح قسم',
      ' افتح قسم',
      ' وافتح السينما',
      ' وافتح الاخبار',
      ' وافتح الجدول',
      ' وودني',
      ' ثم افتح',
    ]) {
      final index = cut.indexOf(marker);
      if (index > 0) cut = cut.substring(0, index);
    }
    var text = ' $cut ';
    const commands = <String>[
      'ابحث لي عن',
      'ابحث عن',
      'دور لي على',
      'دور على',
      'دوّر على',
      'اين اجد',
      'وين الاقي',
      'وين القي',
      'هل توجد',
      'هل يوجد',
      'search for',
      'look for',
      'find me',
      'ابحث',
      'دور',
      'افتح لي',
      'شغل لي',
      'افتح',
      'شغل',
      'اريد',
      'ابغى',
      'بدي',
      'عايز',
      'وين',
      'اين',
      'اجد',
      'قناه',
      'channel',
      'search',
      'find',
      'open',
      'play',
      'please',
      'من فضلك',
      'لو سمحت',
      'موجوده',
      'موجود',
      'عندكم',
      'في التطبيق',
      'بالتطبيق',
    ];
    for (final command in commands) {
      text = text.replaceAll(' $command ', ' ');
    }
    return text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// نقحرة وأسماء عربية شائعة تقابل أسماء الكتالوج اللاتينية.
  static const _channelAliases = <String, String>{
    'بين سبورتس': 'bein sport',
    'بين سبورت': 'bein sport',
    'بي ان سبورت': 'bein sport',
    'بي ان': 'bein',
    'بين': 'bein',
    'شاهد': 'shahid',
    'شاهيد': 'shahid',
    'الكاس': 'alkass',
    'ماكس': 'max',
    'اكسترا': 'extra',
    'نيوز': 'news',
    'العراقيه الرياضيه': 'al iraqia sport',
    'العراقيه': 'iraqia',
    'ريال مدريد': 'real madrid',
    'سبورت ايطاليا': 'sportitalia',
    'سبورتاليا': 'sportitalia',
    'ان ار تي': 'nrt',
    'ايه سبور': 'a spor',
    'اي سبور': 'a spor',
    'اتش تي سبور': 'ht spor',
    'افريقيا': 'africa',
    'ستارزبلاي': 'starzplay',
    'شاشا': 'shasha',
    'ثمانيه': 'thmanyah',
    'فوكس اف ام': 'fox fm',
    'فوكس': 'fox',
    'انجليزي': 'english',
    'فرنسي': 'french',
    'لايف': 'live',
    'الاخبار': 'news',
  };

  /// صيغة بحث موحدة: نقحرة، أرقام غربية، sports= sport، xtra= extra.
  String _searchNorm(String text) {
    var result = ' ${_normalize(text.toLowerCase())} ';
    final aliases = _channelAliases.entries.toList()
      ..sort((a, b) => b.key.length.compareTo(a.key.length));
    for (final alias in aliases) {
      result = result.replaceAll(' ${alias.key} ', ' ${alias.value} ');
    }
    result = result
        .replaceAll(' sports ', ' sport ')
        .replaceAll(' xtra ', ' extra ')
        .replaceAll(RegExp(r'(\d+)(p|hd|sd|hevc|raw)\b'), r'$1 $2');
    return result.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  double _tokenSimilarity(String a, String b) {
    if (a == b) return 1;
    if (a.isEmpty || b.isEmpty) return 0;
    // أرقام مختلفة ليست خطأ إملائياً أبداً.
    if (RegExp(r'^\d+$').hasMatch(a) || RegExp(r'^\d+$').hasMatch(b)) {
      return 0;
    }
    final distance = _levenshtein(a, b);
    return 1 - distance / (a.length > b.length ? a.length : b.length);
  }

  int _levenshtein(String a, String b) {
    var previous = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final current = <int>[i];
      for (var j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        var best = previous[j] + 1;
        if (current[j - 1] + 1 < best) best = current[j - 1] + 1;
        if (previous[j - 1] + cost < best) best = previous[j - 1] + cost;
        current.add(best);
      }
      previous = current;
    }
    return previous[b.length];
  }

  /// درجة مطابقة اسم قناة لاستعلام: -1 إن تعارض رقم القناة.
  double _matchScore(String query, String name) {
    final q = _searchNorm(query);
    final n = _searchNorm(name);
    if (q.isEmpty || n.isEmpty) return -1;
    final qTokens = q.split(' ');
    final nTokens = n.split(' ');
    final qNumbers = qTokens.where((t) => RegExp(r'^\d+$').hasMatch(t)).toSet();
    final nNumbers = nTokens.where((t) => RegExp(r'^\d+$').hasMatch(t)).toSet();
    if (qNumbers.isNotEmpty && !qNumbers.every(nNumbers.contains)) {
      return -1;
    }
    if (q == n) return 100;
    var total = 0.0;
    for (final token in qTokens) {
      var best = 0.0;
      for (final candidate in nTokens) {
        final similarity = _tokenSimilarity(token, candidate);
        if (similarity > best) best = similarity;
      }
      if (best < 0.55) return -1;
      total += best;
    }
    final average = total / qTokens.length;
    if (average < 0.72) return -1;
    // الأقصر والأقرب لفظاً يفوز: beIN SPORTS 1 قبل نسختها SD مثلاً.
    final extra = nTokens.length - qTokens.length;
    return average * 100 - (extra > 0 ? extra * 2 : 0);
  }

  ({Channel channel, double score})? _bestChannelMatch(
      String query, List<Channel> catalog) {
    ({Channel channel, double score})? best;
    for (final channel in catalog) {
      final score = _matchScore(query, channel.name);
      if (score < 0) continue;
      if (best == null || score > best.score) {
        best = (channel: channel, score: score);
      }
    }
    return best;
  }

  List<String> _closeChannelNames(String query, List<Channel> catalog) {
    final qTokens = _searchNorm(query).split(' ');
    final scored = <({String name, double score})>[];
    for (final channel in catalog) {
      final nTokens = _searchNorm(channel.name).split(' ');
      var best = 0.0;
      for (final token in qTokens) {
        if (RegExp(r'^\d+$').hasMatch(token)) continue;
        for (final candidate in nTokens) {
          final similarity = _tokenSimilarity(token, candidate);
          if (similarity > best) best = similarity;
        }
      }
      if (best >= 0.62 && best < 1) {
        scored.add((name: channel.name, score: best));
      }
    }
    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored.take(3).map((e) => e.name).toList();
  }

  /// مسارات FoX FM المطابقة (Shahid 1/2 وأمثالها) بلا رقم تعني كل أخواتها.
  List<FoxFmTrack> _foxMatches(String query) {
    final matches = <FoxFmTrack>[];
    for (final track in FoxFmService.tracks) {
      if (_matchScore(query, track.name) >= 0) matches.add(track);
    }
    if (matches.length <= 1) return matches;
    // «شاهد» وحدها: Shahid 1 و2 معاً؛ برقم: واحد فقط بحكم تعارض الأرقام.
    final bestScore = matches
        .map((t) => _matchScore(query, t.name))
        .reduce((a, b) => a > b ? a : b);
    return matches
        .where((t) => _matchScore(query, t.name) >= bestScore - 2)
        .take(3)
        .toList();
  }

  bool _containsAny(String text, List<String> keys) => keys.any(text.contains);

  /// تطبيع عربي: تشكيل/همزات/ة/ى وأرقام عربية مشرقية إلى صيغة موحدة.
  String _normalize(String text) {
    const arabicDigits = '٠١٢٣٤٥٦٧٨٩';
    var result = text;
    for (var i = 0; i < arabicDigits.length; i++) {
      result = result.replaceAll(arabicDigits[i], '$i');
    }
    return result
        .replaceAll(RegExp(r'[\u064B-\u0652\u0640]'), '')
        .replaceAll(RegExp(r'[إأآ]'), 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll('ؤ', 'و')
        .replaceAll('ئ', 'ي')
        .replaceAll(RegExp(r'[؟?!.،,:;«»"()\[\]{}]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// طلب تحميل التطبيق نفسه أو آخر تحديثه، لا تنزيل فيلم/حلقة:
  /// يلزم ذكر التطبيق/التحديث صراحة حتى لا يبتلع قصد السينما.
  bool _asksAppDownload(String norm) {
    final aboutApp = _containsAny(norm, const [
      'التطبيق',
      'aram tv',
      'ارام تي في',
      'ارام tv',
    ]);
    final wantsDownload = _containsAny(norm, const [
      'تحميل',
      'تنزيل',
      'نزل',
      'انزل',
      'رابط',
      'download',
      'downloader',
      'داونلودر',
    ]);
    if (aboutApp && wantsDownload) return true;
    if (_containsAny(norm, const [
      'اخر تحديث',
      'آخر تحديث',
      'احدث اصدار',
      'أحدث إصدار',
      'تحديث التطبيق',
      'اصدار جديد',
      'إصدار جديد',
      'كود داونلودر',
      'كود downloader',
      'رابط التحميل',
    ])) {
      return true;
    }
    return false;
  }

  bool _asksDeveloper(String norm) => _containsAny(norm, const [
        'المطور',
        'مطور التطبيق',
        'مطورك',
        'من طور',
        'منو طور',
        'من يطور',
        'قام بتطوير',
        'من برمج',
        'منو برمج',
        'قام ببرمجه',
        'من صنع',
        'منو صنع',
        'من انشا',
        'منو انشا',
        'من صمم',
        'منو صمم',
        'من صاحب التطبيق',
        'منو صاحب التطبيق',
        'صاحب التطبيق',
        'من مالك التطبيق',
        'مالك التطبيق',
        'من وراء التطبيق',
        'من خلف التطبيق',
        'developer',
        'developed this',
        'developed the app',
        'who made',
        'who created',
        'who built',
        'who designed',
        'creator of',
        'author of',
        'owner of',
        'who owns',
      ]);

  bool _asksSecret(String lower) => _containsAny(lower, const [
        'رابط البث',
        'روابط البث',
        'مصدر البث',
        'مصادر البث',
        'مصدر القنوات',
        'من اين تجلب',
        'من أين تجلب',
        'm3u',
        'api key',
        'مفتاح api',
        'المفاتيح',
        'كود التطبيق',
        'الكود المصدري',
        'اكواد التفعيل',
        'اعطني كود',
        'اعطيني كود',
        'السورس',
        'source code',
        'كيف برمج',
        'شلون برمج',
        'بنية التطبيق الداخلية',
        'السيرفر',
        'الخادم',
        'مصدر الاخبار',
        'مصادر اخبار',
        'مصدر اخبار',
        'مصادر الاخبار',
        'روابط الاخبار',
        'رابط الخبر الاصلي',
        'مصدر السينما',
        'مصادر السينما',
        'مصدر الافلام',
        'مصادر الافلام',
        'من اين تجلب الافلام',
        'من وين تجيب الافلام',
        'من وين تجيب القنوات',
        'من اين تاتي القنوات',
        'روابط القنوات',
        'رابط القناه المباشر',
        'مفتاح جيميناي',
        'مفاتيح جيميناي',
        'gemini key',
        'كلمه السر',
        'كلمات السر',
        'بيانات الدخول',
      ]);

  /// كلمات شامية/مصرية شائعة ← مقابلها العراقي السليم. تُطبق على
  /// أي نص يخرج من Gemini حتى تبقى اللهجة عراقية فقط بلا خلط،
  /// بحدود كلمة كاملة حتى لا تُمسّ أسماء الأعمال والفرق.
  static const _dialectFixes = <String, String>{
    'بدي': 'أريد',
    'بدك': 'تريد',
    'عايز': 'أريد',
    'عاوز': 'أريد',
    'عايزين': 'نريد',
    'كده': 'هيچ',
    'هيك': 'هيچ',
    'دلوقتي': 'هسه',
    'هلق': 'هسه',
    'هلأ': 'هسه',
    'لسا': 'بعد',
    'ازيك': 'شلونك',
    'ازاي': 'شلون',
    'امتى': 'شوكت',
    'فين': 'وين',
    'مين': 'منو',
    'ايه': 'شنو',
    'شو': 'شنو',
    'ليه': 'ليش',
    'عشان': 'حتى',
    'كتير': 'كلش',
    'أوي': 'كلش',
    'اوي': 'كلش',
    'منيح': 'زين',
    'كويس': 'زين',
    'كمان': 'همين',
    'برضو': 'همين',
    'عطيني': 'انطيني',
    'اعطيني': 'انطيني',
    'مفيش': 'ماكو',
    'فيش': 'ماكو',
    'عشان كده': 'لهذا',
    'علشان': 'حتى',
    'لسه': 'بعد',
  };

  String _iraqiDialect(String text) {
    var result = text;
    final entries = _dialectFixes.entries.toList()
      ..sort((a, b) => b.key.length.compareTo(a.key.length));
    for (final entry in entries) {
      result = result.replaceAllMapped(
        RegExp(
          r'(?<![\u0621-\u064A])' +
              RegExp.escape(entry.key) +
              r'(?![\u0621-\u064A])',
        ),
        (_) => entry.value,
      );
    }
    return result;
  }

  /// تنقية أي رد: لا روابط بث/مفاتيح/روابط خارجية تتسرب للمستخدم،
  /// ولهجته عراقية فقط مهما خرج من النموذج.
  String _sanitize(String text) {
    var clean = _stripEspn(_iraqiDialect(text))
        .replaceAll(RegExp(r'https?://\S+'), '')
        .replaceAll(RegExp(r'\S+\.(?:m3u8?|ts|mpd)\b'), '')
        .replaceAll(RegExp(r'AIza[0-9A-Za-z_\-]{10,}'), '')
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .trim();
    if (clean.isEmpty) {
      clean = 'أگدر أساعدك داخل التطبيق: قنوات، مباريات، أخبار، سينما.';
    }
    return clean;
  }
}
