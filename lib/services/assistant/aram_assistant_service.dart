import '../../data/local/app_database.dart';
import '../../data/local/bein_sports_channels.dart';
import '../../data/local/seed_data.dart';
import '../../data/models/models.dart';
import '../commentary/fox_fm_service.dart';
import '../news/football_news_service.dart';
import '../cinema/cinema_catalog_connectors.dart';
import '../sports/tvevents_match_service.dart';
import 'assistant_cinema_finder.dart';
import 'gemini_key_pool.dart';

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
  });

  final String text;
  final List<AssistantAction> actions;

  /// عند طلب صورة: بطاقة صورة تُرسم داخل المحادثة من هذا الوصف.
  final String? imagePrompt;
}

class _Turn {
  const _Turn(this.fromUser, this.text);
  final bool fromUser;
  final String text;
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
    Future<bool> Function(String url)? streamProbe,
    List<Channel> Function()? channelCatalog,
  })  : _pool = pool ?? GeminiKeyPool.instance,
        _matches = matches ?? TvEventsMatchService(),
        _cinemaFinder = cinemaFinder ?? AssistantCinemaFinder(),
        _streamProbe = streamProbe ?? probeStreamUrl,
        _channelCatalogOverride = channelCatalog;

  final GeminiKeyPool _pool;
  final TvEventsMatchService _matches;
  final AssistantCinemaFinder _cinemaFinder;

  /// تحقق فعلي سريع من بث قناة قبل إرفاق زرها: لا قناة تالفة.
  final Future<bool> Function(String url) _streamProbe;

  /// للاختبارات: كتالوج قنوات مخصص بدل كتالوجات التطبيق.
  final List<Channel> Function()? _channelCatalogOverride;

  bool get hasGemini => _pool.hasKeys;

  /// سياق المحادثة داخل الخدمة: آخر الأدوار ليفهم المتابعة ولا يكرر نفسه.
  final List<_Turn> _history = <_Turn>[];
  final Map<String, int> _variantCursor = <String, int>{};
  Channel? _lastChannel;
  CinemaWork? _lastCinemaWork;
  int? _lastCinemaSeason;
  int? _lastCinemaEpisode;

  static const _catalog = '''
مطوّر التطبيق: Aram Aoyal. أنت Aram المساعد داخل التطبيق، ولست المطوّر.
أقسام تطبيق Aram TV:
- رياضة: داخله البث المباشر (قنوات آرام مقفلة مؤقتاً للصيانة، القنوات المفتوحة، beIN SPORTS، VIP2، Flash، قنوات رياضية عربية، VIP3)، وجدول المباريات، والأخبار.
- سينما: أفلام ومسلسلات وأنمي وكرتون ودراما آسيوية، مع اختيار الموسم والحلقة، وتنزيلات ومكتبة.
- المساعد: هذه المحادثة.
- الإعلانات، والإعدادات.
قنوات beIN SPORTS داخل التطبيق: beIN SPORTS 1 إلى 9، وMAX 1 إلى 4، وXtra 1 و2، وbeIN Sports News.
Shahid 1 وShahid 2 ليستا قناتين مستقلتين؛ هما مسارا تعليق صوتي FoX FM داخل مشغل القنوات.
''';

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
          'مطوّر التطبيق هو Aram Aoyal.',
          'الذي طوّر Aram TV هو Aram Aoyal.',
          'صاحب هذا التطبيق ومطوّره: Aram Aoyal.',
          'Aram Aoyal هو من بنى هذا التطبيق وطوّره.',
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
          'أنا Aram، مساعدك داخل التطبيق — أدلّك على القنوات والمباريات '
              'والأفلام وأتحادث معك. أما مطوّر التطبيق نفسه فهو Aram Aoyal، '
              'شخص حقيقي غيري؛ أنا صوته المساعد هنا إن صح التعبير 😄',
          'فرق بسيط ومهم: أنا Aram المساعد الذي يكلمك الآن داخل التطبيق، '
              'ومطوّر التطبيق هو Aram Aoyal. هو بنى التطبيق، وأنا أساعدك فيه.',
          'أنا Aram، المساعد المدمج في Aram TV. لا تخلط بيني وبين '
              'Aram Aoyal؛ ذاك مطوّر التطبيق، وأنا رفيقك داخل التطبيق.',
        ]),
      );
    }

    // أسرار التطبيق لا تُكشف أبداً: مصادر/روابط بث/مفاتيح/كود/بنية داخلية.
    if (_asksSecret(lower)) {
      return AssistantReply(
        text: _pick('secret', const <String>[
          'هذا من تفاصيل التطبيق الداخلية ولا أشاركه. لكن كل ما يخص '
              'استخدامك أقدر عليه: قناة تبحث عنها، مباراة، خبر، فيلم — قل لي.',
          'لا أشاركه؛ هذه أمور داخلية خاصة بالتطبيق. جرّبني في شيء يفيدك '
              'فعلاً: أفتح لك قناة أو أجد لك فيلماً أو قناة مباراة فريقك.',
          'ذاك باب مغلق عندي ولا أشاركه مع أحد. بالمقابل، أي شيء داخل '
              'التطبيق تريد الوصول إليه أنا جاهز أوصلك له.',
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
          'أقدر أبحث لك عن أي قناة داخل التطبيق وأتحقق من بثها ثم أفتحها '
              'لك بزر مباشر، وأخبرك أي قناة تنقل مباراة فريقك، وأجلب آخر '
              'الأخبار، وأجد فيلماً أو مسلسلاً أو أنمي بحلقته، وأشرح أقسام '
              'التطبيق، وأتحادث معك أيضاً. جرّبني بصياغتك أنت.',
          'شغلتي أختصر عليك التدوير: قل اسم قناة أو فريق أو فيلم وسأتحقق '
              'وأوصلك للنتيجة مباشرة. وأعرف أقسام التطبيق وأخباره، ويسعدني '
              'الكلام العادي أيضاً — لا تحصرني في الأوامر.',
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
          'Aram TV يجمع لك كل شيء في مكان واحد: رياضة فيها بث مباشر '
              'للقنوات وجدول مباريات بقنواتها الناقلة وأخبار مترجمة تتحدث '
              'كل دقيقة، وسينما فيها أفلام ومسلسلات وأنمي مع اختيار الموسم '
              'والحلقة، وأنا المساعد الذي يوصلك لأي منها دون تدوير.',
          'فكرته بسيطة: بدل ما تتنقل بين تطبيقات، هنا رياضة وسينما معاً — '
              'قنوات مباشرة ومباريات وأخبار من جهة، وأفلام ومسلسلات وأنمي '
              'من جهة ثانية، وأنا بينهما أدلّك وأفتح لك ما تطلب.',
          'هو تطبيقك الواحد للرياضة والسينما: بث قنوات وجدول وأخبار في '
              'قسم رياضة، وأعمال سينمائية بمواسمها وحلقاتها في قسم سينما، '
              'ومساعد — أنا — يعرف الاثنين ويختصر عليك الطريق.',
        ]),
        actions: _explicitSectionActions(norm),
      );
    }

    // آخر الأخبار من قسم الأخبار نفسه، مترجمة كما تظهر للمستخدم.
    if (_containsAny(norm, const [
      'اخر الاخبار',
      'اخر اخبار',
      'جديد الاخبار',
      'latest news',
    ])) {
      final items = FootballNewsService.instance.items
          .where((e) => e.isTranslated)
          .take(5)
          .toList();
      if (items.isEmpty) {
        return AssistantReply(
          text: _pick('newsEmpty', const <String>[
            'لا توجد عناوين مترجمة جاهزة عندي في هذه اللحظة؛ قسم الأخبار '
                'يتحدث كل دقيقة، اسألني بعد قليل وستجد الجديد.',
            'العناوين المترجمة لم تجهز بعد الآن. لحظات ويتحدث قسم الأخبار، '
                'وعندها أقرأ لك أحدثها فوراً.',
          ]),
          actions: _explicitSectionActions(norm),
        );
      }
      final lines =
          items.map((e) => '• ${e.displayTitle} (${e.source})').join('\n');
      final intro = _pick('newsIntro', const <String>[
        'آخر أخبار كرة القدم:',
        'هذه أحدث العناوين عندي الآن:',
        'جديد الكرة حتى هذه اللحظة:',
      ]);
      return AssistantReply(
        text: '$intro\n$lines',
        actions: _explicitSectionActions(norm),
      );
    }

    // متابعة من سياق المحادثة: «افتحها» بعد نتيجة قناة/عمل.
    final followUp = await _followUpReply(norm);
    if (followUp != null) return followUp;

    // أي قناة تنقل مباراة فريق؟ قبل بحث القناة العام حتى لا يخطفه.
    final team = _findTeam(lower);
    if (team != null &&
        _containsAny(norm,
            const ['تنقل', 'ينقل', 'مباراه', 'الليله', 'اليوم', 'channel'])) {
      return _matchChannelReply(team, norm);
    }

    // بحث قناة حقيقي في كتالوجات التطبيق (شاهد/Shahid وأمثاله).
    final channelReply = await _channelSearchReply(q, norm);
    if (channelReply != null) return channelReply;

    // فيلم/مسلسل/أنمي/حلقة محددة: بحث ضبابي وتحقق من المصدر ثم زر النتيجة فقط.
    final cinemaRequest = _cinemaFinder.parse(q);
    if (cinemaRequest != null) {
      return _cinemaReply(cinemaRequest, norm);
    }

    // طلب صورة: بطاقة مرسومة داخل المحادثة.
    if (_containsAny(
        lower, const ['صورة', 'ارسم', 'image', 'poster', 'ملصق'])) {
      return AssistantReply(
        text: _pick('image', const <String>[
          'جهّزت لك بطاقة صورة داخل المحادثة 👇',
          'هذه بطاقتك، رسمتها لك هنا 👇',
          'تمام، صنعت لك بطاقة من وصفك 👇',
        ]),
        imagePrompt: q,
      );
    }

    // إرشاد لقسم طلبه المستخدم نفسه: زر ذلك القسم وحده.
    final section = _sectionReply(norm, short);
    if (section != null) return section;

    // محادثة عامة: Gemini بسياق المحادثة إن وجدت مفاتيح، وإلا بديل محلي متنوع.
    if (_pool.hasKeys) {
      try {
        final text = await _pool.generateText(_generalPrompt(q));
        return AssistantReply(text: _sanitize(text));
      } catch (_) {
        // السقوط للمحلي أدناه دون إظهار خطأ تقني للمستخدم.
      }
    }
    return AssistantReply(text: _localGeneralFallback(q));
  }

  String _selfIntro() => _pick('self', const <String>[
        'أنا Aram، مساعدك داخل Aram TV. أعرف كل أقسام التطبيق وقنواته: '
            'أبحث عن القناة وأتحقق من بثها وأفتحها لك، وأجد قناة مباراة '
            'فريقك، وأقرأ آخر الأخبار، وأصل بك لفيلم أو حلقة تريدها. '
            'وأتحادث معك عادياً أيضاً، لا أوامر فقط.',
        'اسمي Aram، وأنا المساعد المدمج في هذا التطبيق. شغلتي أوصلك '
            'للقناة أو المباراة أو الفيلم دون ما تدوّر، وأشرح لك أي قسم، '
            'وأبقى رفيق كلام متى ما أردت دردشة خفيفة.',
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
            'أنا بخير، بس قلق عليك شوية. ارتاح، وإن أردت شيئاً يخفف عنك '
                'أجد لك مباراة أو فيلماً على مزاجك.',
            'تمام من جهتي، والأهم أنت. خذ نفساً، وأنا هنا إن احتجت '
                'تسلية خفيفة أو مجرد كلام.',
          ]),
        );
      }
      return AssistantReply(
        text: _pick('howAreYou', const <String>[
          'بخير والحمد لله، ومبسوط إنك سألت 😄 أنت شلونك؟ شنو جاي على '
              'بالك اليوم: مباراة، فيلم، لو بس دردشة؟',
          'تمام التمام، جاهز ومزاجي رياضي اليوم. أنت كيفك؟ قل لي شنو '
              'تحب نسوي.',
          'أحسن ما يكون، خصوصاً لما تبدأ المحادثة بسؤال لطيف. أنت شخبارك؟',
          'بخير يا صديقي، شكراً لسؤالك. وأنت؟ إن كنت محتاراً شنو تشاهد، '
              'أقدر أقترح عليك من التطبيق.',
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
              'نشوف فيلم، لو نكمل كلامنا؟',
          'حلو، هذا أهم شيء. أنا جاهز متى ما خطر ببالك قناة أو فيلم أو سؤال.',
        ]),
      );
    }
    if (_containsAny(
        norm, const ['تعبان', 'زعلان', 'ضايج', 'مريض', 'مو زين', 'حزين'])) {
      return AssistantReply(
        text: _pick('userTired', const <String>[
          'سلامتك، آسف أسمع هذا. ارتاح ولا تضغط على نفسك؛ وإن أردت شيئاً '
              'يروّقك أجد لك فيلماً خفيفاً أو مباراة حلوة.',
          'الله يعينك ويهون عليك. أنا هنا، كلام أو تسلية خفيفة — اختر ما يريحك.',
        ]),
      );
    }
    if (_containsAny(norm, const ['صباح الخير', 'صباح النور'])) {
      return AssistantReply(
        text: _pick('morning', const <String>[
          'صباح النور والسرور ☀️ شنو خطتك اليوم؟ إن أردت أبدأ لك بآخر '
              'الأخبار أو مباريات اليوم.',
          'صباحك ورد. جاهز أخدمك: قناة، خبر، فيلم — أو قهوة كلام أولاً؟',
        ]),
      );
    }
    if (_containsAny(norm, const ['مساء الخير', 'مساء النور'])) {
      return AssistantReply(
        text: _pick('evening', const <String>[
          'مساء النور 🌙 وقت مباريات وأفلام عادة. شنو جاي على بالك الليلة؟',
          'مساؤك سعيد. قل لي شنو تحب تشاهد الليلة وأنا أرتبه لك.',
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
          'هلا وغلا 👋 أنا Aram، مساعدك هنا. شنو أقدر أسوي لك اليوم؟',
          'أهلاً بك! موجود وجاهز — قناة تدور عليها، مباراة، فيلم، لو كلام عادي؟',
          'يا هلا، نورت المحادثة 😄 قل لي شنو ببالك.',
        ]),
      );
    }
    if (_containsAny(norm, const ['شكرا', 'مشكور', 'thanks', 'thank you'])) {
      return AssistantReply(
        text: _pick('thanks', const <String>[
          'العفو، هذا واجبي ويسعدني. أي شيء ثانٍ ببالك؟',
          'على الرحب دائماً 😄 أنا هنا متى احتجتني.',
          'لا شكر على واجب يا صديقي.',
        ]),
      );
    }
    if (_containsAny(norm, const ['مع السلامه', 'الى اللقاء', 'باي', 'bye'])) {
      return AssistantReply(
        text: _pick('bye', const <String>[
          'مع السلامة، أراك قريباً 👋',
          'إلى اللقاء! بابي مفتوح متى رجعت.',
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
        'تحادث طبيعياً وبود وبأسلوب متجدد: لا تكرر صياغات ردودك السابقة '
        'ولا تنسخها، ورد على معنى كلام المستخدم وسياق المحادثة، واسأل '
        'متابعة لطيفة أحياناً. ركّز غالباً على التطبيق وما فيه، لكن لا '
        'تقيّد نفسك كلياً: الأسئلة العامة البسيطة أجب عنها باختصار وذكاء '
        'ثم اربطها بلطف بما تستطيع فعله هنا إن ناسب. أجب بلغة المستخدم '
        'ولهجته قدر الإمكان وباختصار غير مخل.\n'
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
        'سمعتك، وأحب أكمل معك الكلام، بس بهذه النقطة بالذات ما عندي '
            'جواب واثق الآن. داخل التطبيق أنا أقوى: اسألني عن قناة أو '
            'مباراة أو فيلم وسأتحقق وأوصلك للنتيجة.',
        'سؤالك وصلني، ولا أريد أخترع لك جواباً. جرّبني فيما أعرفه حقاً: '
            'قنوات التطبيق ومبارياته وأخباره وسينماه، أو اسألني عن قسم معين.',
        'هذه خارج ما أستطيع تأكيده حالياً، فما راح أخمّن. إن أردت، أبحث '
            'لك عن قناة، أجد قناة مباراة فريقك، أو أقرأ لك آخر الأخبار.',
        'أفهم قصدك، لكن جوابي هنا لن يكون دقيقاً بما يكفي. بدّل عليّ '
            'السؤال لشيء داخل Aram TV وستشوف سرعتي 😄',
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
      'open it',
    ]);
    if (!wantsOpen) return null;
    final channel = _lastChannel;
    if (channel != null) {
      final works = await _probe(channel.streamUrl);
      if (!works) {
        return AssistantReply(
          text: 'رجعت فحصت بث ${channel.name} الآن ولم يستجب، فما أرفقت '
              'زراً لا يعمل. جرّب بعد قليل.',
        );
      }
      return AssistantReply(
        text: _pick('followChannel', <String>[
          'تمام، ${channel.name} ما زال بثها يعمل — هذا زرها.',
          'حاضر، أعدت فحص ${channel.name} وهي جاهزة للفتح.',
        ]),
        actions: <AssistantAction>[
          AssistantAction(label: 'فتح ${channel.name}', channel: channel),
        ],
      );
    }
    final work = _lastCinemaWork;
    if (work != null) {
      return AssistantReply(
        text: 'تمام، هذا «${work.displayTitle}» كما وجدته لك قبل قليل.',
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

  Future<AssistantReply> _matchChannelReply(String team, String norm) async {
    final extra = _explicitSectionActions(norm);
    try {
      final feed = await _matches.load();
      final now = DateTime.now().toUtc();
      final candidates = feed.matches.where((match) {
        final text = '${match.homeTeam} ${match.awayTeam}'.toLowerCase();
        return text.contains(team) &&
            match.kickoffUtc.isAfter(now.subtract(const Duration(hours: 3)));
      }).toList()
        ..sort((a, b) => a.kickoffUtc.compareTo(b.kickoffUtc));
      if (candidates.isEmpty) {
        return AssistantReply(
          text: _pick('matchNone', <String>[
            'لا توجد مباراة قادمة لـ${_teamAr(team)} في جدول مباريات '
                'التطبيق حالياً. إن ظهرت مباراة جديدة سأجد قناتها لك.',
            'بحثت في الجدول: ${_teamAr(team)} بلا مباراة قادمة مسجلة '
                'حالياً، فلا قناة أرشحها لك بلا مباراة.',
          ]),
          actions: extra,
        );
      }
      final match = candidates.first;
      final available = TvEventsChannelMatcher.availableChannelsFor(
          match.tvChannels, _channelCatalog());
      final time = match.kickoffUtc.toLocal();
      final when =
          '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
      if (available.isEmpty) {
        return AssistantReply(
          text: 'مباراة ${match.homeTeam} × ${match.awayTeam} '
              '(${match.league}) الساعة $when، لكن لا توجد قناة ناقلة لها '
              'ضمن قنوات التطبيق حالياً.',
          actions: extra,
        );
      }
      Channel? working;
      for (final candidate in available.take(4)) {
        if (await _probe(candidate.streamUrl)) {
          working = candidate;
          break;
        }
      }
      if (working == null) {
        return AssistantReply(
          text: 'مباراة ${match.homeTeam} × ${match.awayTeam} '
              '(${match.league}) الساعة $when، وقناتها في التطبيق '
              '${available.first.name}، لكن بثها لم يستجب عند فحصه الآن '
              'فلم أرفق زراً لا يعمل.',
          actions: extra,
        );
      }
      _lastChannel = working;
      _lastCinemaWork = null;
      return AssistantReply(
        text: _pick('matchFound', <String>[
          'مباراة ${match.homeTeam} × ${match.awayTeam} (${match.league}) '
              'الساعة $when، وتنقلها داخل التطبيق قناة ${working.name} '
              '(تحققت من بثها الآن).',
          'وجدتها لك: ${match.homeTeam} × ${match.awayTeam} (${match.league}) '
              'الساعة $when على ${working.name} داخل التطبيق، وبثها يعمل '
              'بعد فحصي الآن.',
        ]),
        actions: <AssistantAction>[
          AssistantAction(label: 'فتح ${working.name}', channel: working),
          ...extra,
        ],
      );
    } catch (_) {
      return AssistantReply(
        text: _pick('matchError', const <String>[
          'تعذّر جلب جدول المباريات الآن، فلا أريد أخمّن قناة. اسألني '
              'بعد قليل وسأتحقق من جديد.',
          'الجدول لم يستجب عندي الآن. جرّب بعد لحظات وسأجلب قناة '
              'المباراة بتحقق فعلي.',
        ]),
        actions: extra,
      );
    }
  }

  Future<AssistantReply> _cinemaReply(
      CinemaRequest request, String norm) async {
    final extra = _explicitSectionActions(norm);
    final result = await _cinemaFinder.find(request);
    final work = result.work;
    if (work != null) {
      _lastCinemaWork = work;
      _lastCinemaSeason = result.season;
      _lastCinemaEpisode = result.episode;
      _lastChannel = null;
      final where = <String>[
        if (result.season != null) 'الموسم ${result.season}',
        if (result.episode != null) 'الحلقة ${result.episode}',
      ].join('، ');
      return AssistantReply(
        text: _pick('cinemaFound', <String>[
          'وجدت «${work.displayTitle}»${where.isEmpty ? '' : ' ($where)'} '
              'في التطبيق، وتحققت من مصدر تشغيله الآن وهو يعمل. '
              'اضغط الزر وسأنقلك إليه مباشرة.',
          'تمام، «${work.displayTitle}»${where.isEmpty ? '' : ' ($where)'} '
              'موجود ومصدره يعمل بعد فحصي الآن. هذا زره المباشر.',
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
    if (result.brokenTitle != null) {
      return AssistantReply(
        text: _pick('cinemaBroken', <String>[
          'وجدت «${result.brokenTitle}» في التطبيق، لكن مصدر تشغيله '
              'لم يعمل عند فحصه الآن ولم أجد بديلاً عاملاً، فلم أرفق لك '
              'رابطاً تالفاً. جرّب لاحقاً أو اطلب عملاً آخر.',
          '«${result.brokenTitle}» موجود بالاسم، لكن مصدره خذلني عند '
              'الفحص ولا بديل عاملاً الآن، فما أعطيك زراً ميتاً. '
              'أعد المحاولة لاحقاً.',
        ]),
        actions: extra,
      );
    }
    return AssistantReply(
      text: _pick('cinemaNotFound', <String>[
        'بحثت في أفلام ومسلسلات وأنمي التطبيق عن «${request.title}» '
            'ولم أجده حالياً. تأكد من الاسم أو جرّب اسماً آخر، '
            'وأنا أفهم الأخطاء الإملائية بالعربية والإنجليزية.',
        'دوّرت عن «${request.title}» في كتالوج السينما كله وما ظهر لي. '
            'ربما الاسم مختلف قليلاً؟ اكتبه بصيغة ثانية وسأعيد البحث.',
      ]),
      actions: extra,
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
          'قسم السينما فيه الأفلام والمسلسلات والأنمي والكرتون والدراما '
              'الآسيوية، وتستطيع اختيار الموسم والحلقة قبل التشغيل.',
          'السينما تجمع الأفلام والمسلسلات والأنمي والكرتون والدراما '
              'الآسيوية، مع اختيار الموسم والحلقة قبل ما يبدأ التشغيل.',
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
              'مع تركيز على ريال مدريد وبرشلونة.',
          'الأخبار مكانها داخل رياضة، وتتحدث كل دقيقة بأهم الدوريات '
              'وتركيز خاص على ريال مدريد وبرشلونة.',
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
          'جدول المباريات داخل قسم رياضة، وفيه المواعيد والقنوات الناقلة.',
          'الجدول داخل رياضة، وستجد فيه مواعيد المباريات وقنواتها الناقلة.',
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
          'البث المباشر داخل قسم رياضة، وفيه سبع خانات: قنوات آرام '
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
          'الإعدادات في الشريط السفلي، وفيها خيارات التطبيق والتحديثات.',
          'ستجد الإعدادات في الشريط السفلي، بخيارات التطبيق والتحديثات.',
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
            'عن أي قناة تبحث بالضبط؟ اكتب اسمها وسأدوّر في كتالوجات '
                'التطبيق وأتحقق من بثها.',
            'قل لي اسم القناة، حتى لو بإملاء تقريبي، وأنا أبحث عنها هنا.',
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
            'قناة ${channel.name} موجودة في: $where، لكن بثها لم يستجب '
                'عند فحصه الآن، فلم أرفق لك زراً لا يعمل. جرّب بعد قليل.',
            'وجدت ${channel.name} في $where، غير أن بثها صامت عند فحصي '
                'الآن؛ ما أعطيك زراً ميتاً، أعد المحاولة لاحقاً.',
          ]),
          actions: _explicitSectionActions(norm),
        );
      }
      _lastChannel = channel;
      _lastCinemaWork = null;
      return AssistantReply(
        text: _pick('channelFound', <String>[
          'قناة ${channel.name} موجودة في: $where، وتحققت من بثها الآن '
              'وهو يعمل.\nاضغط الزر وسأنقلك إليها مباشرة.',
          'وجدتها: ${channel.name} في $where، وبثها يعمل بعد فحصي الآن. '
              'هذا زرها المباشر.',
          'تمام، ${channel.name} عندك في $where، وتأكدت أن بثها حي الآن. '
              'افتحها من الزر.',
        ]),
        actions: <AssistantAction>[
          AssistantAction(label: 'فتح ${channel.name}', channel: channel),
          ..._explicitSectionActions(norm),
        ],
      );
    }

    // Shahid 1 وأمثاله: مسار تعليق صوتي FoX FM داخل مشغل القنوات،
    // لا قناة مستقلة — نشرح ذلك بصدق دون زر قناة وهمي.
    if (foxMatches.isNotEmpty) {
      final names = foxMatches.map((t) => t.name).join(' و');
      return AssistantReply(
        text: _pick('foxTrack', <String>[
          'بحثت في قنوات التطبيق، و$names ليست قناة مستقلة عندنا؛ هي '
              'مسار تعليق صوتي FoX FM داخل مشغل القنوات. افتح أي قناة من '
              'البث المباشر، ثم من خيارات التعليق الصوتي اختر FoX FM '
              'واختر $names ليعمل صوت التعليق فوق صورة القناة.',
          'وجدت $names، لكن انتبه: ليست قناة بث مستقلة في التطبيق، بل '
              'مسار تعليق صوتي من FoX FM داخل مشغل القنوات. شغّل أي قناة '
              'من البث المباشر واخترها من التعليق الصوتي FoX FM.',
        ]),
        actions: _explicitSectionActions(norm),
      );
    }

    final close = _closeChannelNames(query, catalog);
    final closeText = close.isEmpty
        ? ''
        : ' أقرب أسماء موجودة فعلاً: ${close.join('، ')} — إن قصدت أحدها قل لي.';
    return AssistantReply(
      text: _pick('channelNotFound', <String>[
        'بحثت عن «$query» في كتالوجات قنوات التطبيق (beIN والقنوات '
            'المفتوحة وقنواتك المحفوظة) ولم أجد قناة بهذا الاسم حالياً، '
            'فلن أخترع لك واحدة.$closeText',
        'دوّرت عن «$query» في كل قنوات التطبيق المتاحة عندي وما ظهرت. '
            'ربما الاسم مختلف أو القناة غير مضافة بعد؛ اكتبه بصيغة ثانية '
            'وأعيد البحث فوراً.$closeText',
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

  String? _findTeam(String lower) {
    const teams = <String, List<String>>{
      'real madrid': ['ريال مدريد', 'الملكي', 'real madrid', 'madrid'],
      'barcelona': ['برشلونة', 'برشا', 'barcelona', 'barca'],
      'manchester city': ['مانشستر سيتي', 'السيتي', 'manchester city'],
      'manchester united': ['مانشستر يونايتد', 'manchester united'],
      'liverpool': ['ليفربول', 'liverpool'],
      'arsenal': ['ارسنال', 'أرسنال', 'arsenal'],
      'chelsea': ['تشيلسي', 'chelsea'],
      'bayern': ['بايرن', 'bayern'],
      'paris saint': ['باريس', 'psg', 'paris'],
      'inter': ['انتر', 'إنتر', 'inter'],
      'milan': ['ميلان', 'milan'],
      'juventus': ['يوفنتوس', 'juventus'],
      'atlético': ['اتلتيكو', 'أتلتيكو', 'atletico'],
    };
    for (final entry in teams.entries) {
      if (entry.value.any(lower.contains)) return entry.key;
    }
    return null;
  }

  String _teamAr(String team) => switch (team) {
        'real madrid' => 'ريال مدريد',
        'barcelona' => 'برشلونة',
        _ => team,
      };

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
        'الكود',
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
      clean = 'أستطيع مساعدتك داخل التطبيق: قنوات، مباريات، أخبار، سينما.';
    }
    return clean;
  }
}
