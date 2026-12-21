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
import 'assistant_cards.dart';
import 'assistant_cinema_finder.dart';
import 'assistant_intent.dart';
import 'assistant_sports_facts.dart';
import 'gemini_key_pool.dart';

export 'assistant_cards.dart';
export 'assistant_intent.dart'
    show AssistantIntent, AssistantIntentClassifier, AssistantTeam;

part 'assistant_app_knowledge.dart';
part 'assistant_context.dart';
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
  });

  final String label;
  final AssistantDestination? destination;
  final Channel? channel;
  final String? url;

  /// عمل سينمائي تحققنا من مصدر تشغيله؛ الزر ينقل إليه مباشرة.
  final CinemaWork? cinemaWork;
  final int? cinemaSeason;
  final int? cinemaEpisode;
}

class AssistantReply {
  const AssistantReply({
    required this.text,
    this.actions = const <AssistantAction>[],
    this.imagePrompt,
    this.channelCard,
    this.imageCard,
  });

  final String text;
  final List<AssistantAction> actions;

  /// عند طلب صورة: وصف الطلب الأصلي (يبقى للتوافق).
  final String? imagePrompt;

  /// بطاقة فتح قناة فخمة بحالة بث متحقق منها الآن، إن وجدت نتيجة قناة.
  final AssistantChannelCardData? channelCard;

  /// بطاقة صورة مكان/نتيجة داخل المحادثة، مولّدة أو مصممة محلياً بصدق.
  final AssistantImageCardData? imageCard;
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
  })  : _pool = pool ?? GeminiKeyPool.instance,
        _matches = matches ?? TvEventsMatchService(),
        _cinemaFinder = cinemaFinder ?? AssistantCinemaFinder(),
        _facts = sportsFacts ??
            AssistantSportsFacts(matches: matches ?? TvEventsMatchService()),
        _streamProbe = streamProbe ?? probeStreamUrl,
        _channelCatalogOverride = channelCatalog;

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

  bool get hasGemini => _pool.hasKeys;

  /// سياق المحادثة داخل الخدمة: آخر الأدوار ليفهم المتابعة ولا يكرر نفسه.
  final List<_Turn> _history = <_Turn>[];
  final Map<String, int> _variantCursor = <String, int>{};
  Channel? _lastChannel;

  /// سياق قصد للمتابعة: آخر فريق وقصد رياضي («والقناة؟» «وترتيبه؟»).
  AssistantTeam? _lastTeam;
  AssistantIntent? _lastIntent;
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

  /// ترشيحات سابقة حتى لا يتكرر نفس العمل عند «غيره/واحد ثاني».
  final Set<String> _recommendedTitles = <String>{};
  CinemaCategory? _lastRecommendCategory;
  List<String> _lastRecommendGenreTerms = const <String>[];
  String? _lastRecommendGenreLabel;

  /// كاش ترشيد حصة Gemini: نفس السؤال/التصنيف/موضوع الصورة لا
  /// يُعاد نداؤه. الردود المحلية المحسومة لا تلمس Gemini أصلاً.
  final Map<String, String> _generalCache = <String, String>{};
  final Map<String, AssistantIntentResult> _classifyCache =
      <String, AssistantIntentResult>{};
  final Map<String, Uint8List> _imageCache = <String, Uint8List>{};

  static const _catalog = _AssistantAppKnowledge.appCatalog;

  /// تنويع صياغات محلي بالتناوب: نفس السؤال لا يأخذ نفس الرد المنسوخ.
  String _pick(String key, List<String> options) {
    final index = _variantCursor[key] ?? 0;
    _variantCursor[key] = index + 1;
    return options[index % options.length];
  }

  Future<AssistantReply> ask(String question) async {
    final reply = await _ask(question.trim());
    _history.add(_Turn(true, question.trim()));
    _history.add(_Turn(false, reply.text));
    if (_history.length > 24) {
      _history.removeRange(0, _history.length - 24);
    }
    return reply;
  }

  Future<AssistantReply> _ask(String q) async {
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
          'مطوّر التطبيق هو Aram Aoyal، هذا أكيد.',
          'اللي طوّر Aram TV هو Aram Aoyal.',
          'صاحب هالتطبيق ومطوّره: Aram Aoyal.',
          'Aram Aoyal هو اللي بنى هالتطبيق وطوّره.',
          'سؤال سهل 😄 مطوّر التطبيق هو Aram Aoyal.',
        ]),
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
              'Aram Aoyal؛ ذاك مطوّر التطبيق، وأنا رفيقك داخل التطبيق هسه.',
        ]),
      );
    }

    // أسرار التطبيق لا تُكشف أبداً: مصادر/روابط بث/مفاتيح/كود/بنية داخلية.
    if (_asksSecret(lower)) {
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

    // محادثة طبيعية قصيرة: تحية/حال/شكر/وداع/نكتة/حالة المستخدم.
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
        _classifier.findTeam(norm) == null) {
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

    // متابعة من سياق المحادثة: «اشرح قصة الأنمي» بعد عمل، «افتحها»
    // بعد قناة/عمل، «من سجل؟» بعد نتيجة، «اشرح الخبر» بعد أخبار.
    // الضمير يُحل من آخر موضوع حقيقي، لا من بحث بكلمات الرسالة.
    final followUp = await _contextFollowUpReply(q, norm);
    if (followUp != null) return followUp;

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
    _lastIntent = intent.intent;

    switch (intent.intent) {
      case AssistantIntent.nextMatch:
        if (intent.team != null) {
          return _matchChannelReply(intent.team!, norm);
        }
        if (_containsAny(norm, const ['مباريات', 'مباراه'])) {
          return _todayMatchesReply(norm);
        }
      case AssistantIntent.matchResult:
        return _resultReply(intent, norm);
      case AssistantIntent.statistics:
        return _statisticsReply(intent, norm);
      case AssistantIntent.news:
        if (intent.team != null) return _teamNewsReply(intent.team!, norm);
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

    // محادثة عامة: Gemini بسياق المحادثة إن وجدت مفاتيح، وإلا بديل محلي متنوع.
    if (_pool.hasKeys) {
      final cached = _generalCache[norm];
      if (cached != null) return AssistantReply(text: cached);
      try {
        final text = _sanitize(await _pool.generateText(_generalPrompt(q)));
        if (_generalCache.length >= 24) _generalCache.clear();
        _generalCache[norm] = text;
        return AssistantReply(text: text);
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
          'هلا',
          'اهلا',
          'hello',
          'hey',
        ]) ||
        norm == 'hi') {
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
    return 'أنت Aram، مساعد تطبيق Aram TV ورفيق محادثة ذكي ومبدع. '
        'فكّر بقصد المستخدم وسياق المحادثة قبل ما ترد، وتحادث طبيعياً '
        'وبود وبأسلوب متجدد: لا تكرر صياغات ردودك السابقة ولا تنسخها، '
        'ورد على معنى كلامه لا على كلماته بس، واسأل متابعة لطيفة أحياناً. '
        'ركّز غالباً على التطبيق وشنو بيه، بس لا تقيّد نفسك كلياً: '
        'الأسئلة العامة البسيطة جاوبها باختصار وذكاء وبعدين اربطها بلطف '
        'باللي تگدر تسويه هنا إذا ناسب.\n'
        'اللغة إلزامية: اللهجة العراقية فقط، سليمة وواضحة، بلا فصحى '
        'ثقيلة وبلا أي كلمة شامية أو مصرية، وبلا خلط لهجات. استعمل '
        'طبيعياً كلمات مثل: هسه، شلون، تريد، راح، يلا، خوش، كلش، '
        'گول لي، دوّرت، لكيت، بعد شوية — دون إفراط مبتذل. أسماء '
        'الأعمال والقنوات والفرق تبقى كما هي دون تغيير.\n'
        'حدود لا تُتجاوز أبداً: لا تكشف مصادر التطبيق أو روابط البث أو '
        'المفاتيح أو الكود أو البنية الداخلية أو كيف بُرمج، ولا تخترع '
        'قنوات أو أقساماً أو أزراراً غير موجودة، ولا تدّعِ أنك فتحت أو '
        'نفذت شيئاً. مطوّر التطبيق هو Aram Aoyal وأنت المساعد Aram ولست '
        'المطوّر؛ إن سُئلت عن المطوّر فجوابك دائماً Aram Aoyal.\n'
        'حقائق التطبيق:\n$_catalog'
        '${history.isEmpty ? '' : 'سياق المحادثة حتى الآن:\n$history\n'}'
        'رسالة المستخدم الآن: $q';
  }

  String _localGeneralFallback(String q) => _pick('fallback', <String>[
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
      );
    }
    return null;
  }

  Future<bool> _probe(String url) => _streamProbe(url)
      .timeout(const Duration(seconds: 7), onTimeout: () => false)
      .catchError((_) => false);

  Future<AssistantReply> _cinemaReply(
      CinemaRequest request, String norm) async {
    _lastWorkQuery = request.title;
    final extra = _explicitSectionActions(norm);
    final result = await _cinemaFinder.find(request);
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
            'إذا تريد واحداً منها اضغط زره المكتوب عليه «بديل».';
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
              'الآسيوية، وتگدر تختار الموسم والحلقة قبل التشغيل.',
          'السينما تجمع الأفلام والمسلسلات والأنمي والكرتون والدراما '
              'الآسيوية، ويا اختيار الموسم والحلقة قبل ما يبدي التشغيل.',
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
          'البث المباشر داخل قسم رياضة، وبيه سبع خانات: قنوات آرام '
              '(مقفلة مؤقتاً للصيانة)، القنوات المفتوحة، beIN SPORTS، VIP2، '
              'Flash، قنوات رياضية عربية، VIP3.',
          'قنوات البث المباشر داخل رياضة بسبع خانات: قنوات آرام (مقفلة '
              'مؤقتاً للصيانة)، المفتوحة، beIN SPORTS، VIP2، Flash، '
              'قنوات رياضية عربية، VIP3.',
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
      ]);

  /// تنقية أي رد: لا روابط بث/مفاتيح/روابط خارجية تتسرب للمستخدم.
  String _sanitize(String text) {
    var clean = text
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
