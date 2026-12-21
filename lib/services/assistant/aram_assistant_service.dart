import '../../data/local/bein_sports_channels.dart';
import '../../data/models/models.dart';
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

/// مساعد Aram: مربوط بالتطبيق كله ويعرف أقسامه وقنواته.
/// الأسئلة عن أماكن التطبيق والقنوات والمباريات تُجاب محلياً من بيانات
/// التطبيق الحقيقية دائماً؛ وGemini (إن حُقنت مفاتيحه) يصيغ ويوسّع
/// ضمن نفس الحقائق دون اختلاق قنوات غير موجودة.
class AramAssistantService {
  AramAssistantService({
    GeminiKeyPool? pool,
    TvEventsMatchService? matches,
    AssistantCinemaFinder? cinemaFinder,
    Future<bool> Function(String url)? streamProbe,
  })  : _pool = pool ?? GeminiKeyPool.instance,
        _matches = matches ?? TvEventsMatchService(),
        _cinemaFinder = cinemaFinder ?? AssistantCinemaFinder(),
        _streamProbe = streamProbe ?? probeStreamUrl;

  final GeminiKeyPool _pool;
  final TvEventsMatchService _matches;
  final AssistantCinemaFinder _cinemaFinder;

  /// تحقق فعلي سريع من بث قناة قبل إرفاق زرها: لا قناة تالفة.
  final Future<bool> Function(String url) _streamProbe;

  bool get hasGemini => _pool.hasKeys;

  static const _catalog = '''
مطوّر التطبيق: Aram Aoyal.
أقسام تطبيق Aram TV:
- رياضة: داخله البث المباشر (قنوات آرام مقفلة مؤقتاً للصيانة، القنوات المفتوحة، beIN SPORTS، VIP2، Flash، قنوات رياضية عربية، VIP3)، وجدول المباريات، والأخبار.
- سينما: أفلام ومسلسلات وأنمي وكرتون ودراما آسيوية، مع اختيار الموسم والحلقة، وتنزيلات ومكتبة.
- المساعد: هذه المحادثة.
- الإعلانات، والإعدادات.
قنوات beIN SPORTS داخل التطبيق: beIN SPORTS 1 إلى 9، وMAX 1 إلى 4، وXtra 1 و2، وbeIN Sports News.
''';

  Future<AssistantReply> ask(String question) async {
    final q = question.trim();
    final lower = q.toLowerCase();

    // سؤال المطوّر بأي صيغة: جواب محلي حتمي قبل Gemini دائماً.
    if (_asksDeveloper(lower)) {
      return const AssistantReply(text: 'مطوّر التطبيق هو Aram Aoyal.');
    }

    // أسرار التطبيق لا تُكشف أبداً: مصادر/روابط بث/مفاتيح/كود/بنية داخلية.
    if (_asksSecret(lower)) {
      return const AssistantReply(
        text: 'هذا من تفاصيل التطبيق الداخلية ولا أشاركه. '
            'لكن أستطيع مساعدتك في كل ما يخص الاستخدام: القنوات، '
            'المباريات، الأخبار، الأفلام والمسلسلات، وأقسام التطبيق.',
      );
    }

    // شرح فكرة التطبيق عند الطلب.
    if (_containsAny(lower, const [
      'فكرة التطبيق',
      'ما هذا التطبيق',
      'شنو هذا التطبيق',
      'اشرح التطبيق',
      'كيف يعمل التطبيق',
      'شلون يشتغل التطبيق',
      'ماذا يقدم التطبيق',
    ])) {
      return const AssistantReply(
        text: 'Aram TV تطبيق يجمع لك كل شيء في مكان واحد:\n'
            '• رياضة: بث مباشر للقنوات، جدول مباريات بقنواتها الناقلة، '
            'وأخبار كرة قدم مترجمة تتحدث كل دقيقة.\n'
            '• سينما: أفلام ومسلسلات وأنمي مع اختيار الموسم والحلقة.\n'
            '• المساعد: أنا، أدلّك على أي قناة أو قسم وأفتحه لك.\n'
            'اسألني عن أي شيء داخل التطبيق وسأوصلك إليه.',
        actions: <AssistantAction>[
          AssistantAction(
              label: 'رياضة', destination: AssistantDestination.sportsLive),
          AssistantAction(
              label: 'السينما', destination: AssistantDestination.cinema),
          AssistantAction(
              label: 'الأخبار', destination: AssistantDestination.footballNews),
        ],
      );
    }

    // آخر الأخبار من قسم الأخبار نفسه، مترجمة كما تظهر للمستخدم.
    if (_containsAny(lower, const [
      'اخر الاخبار',
      'آخر الأخبار',
      'اخر اخبار',
      'جديد الاخبار',
      'latest news',
    ])) {
      final items = FootballNewsService.instance.items
          .where((e) => e.isTranslated)
          .take(5)
          .toList();
      if (items.isNotEmpty) {
        final lines =
            items.map((e) => '• ${e.displayTitle} (${e.source})').join('\n');
        return AssistantReply(
          text: 'آخر أخبار كرة القدم:\n$lines',
          actions: const <AssistantAction>[
            AssistantAction(
                label: 'فتح الأخبار',
                destination: AssistantDestination.footballNews),
          ],
        );
      }
    }

    // طلب صورة: بطاقة مرسومة داخل المحادثة.
    if (_containsAny(
        lower, const ['صورة', 'ارسم', 'image', 'poster', 'ملصق'])) {
      return AssistantReply(
        text: 'جهّزت لك بطاقة صورة داخل المحادثة 👇',
        imagePrompt: q,
      );
    }

    // أين أجد قناة معينة؟
    final channel = _findChannel(lower);
    if (channel != null &&
        _containsAny(lower, const [
          'اين',
          'أين',
          'وين',
          'اجد',
          'أجد',
          'قناة',
          'channel',
          'افتح',
          'شغل',
          'شغّل'
        ])) {
      final works = await _streamProbe(channel.streamUrl)
          .timeout(const Duration(seconds: 7), onTimeout: () => false)
          .catchError((_) => false);
      if (!works) {
        return AssistantReply(
          text:
              'قناة ${channel.name} موجودة في: رياضة ← البث المباشر ← beIN SPORTS، '
              'لكن بثها لم يستجب عند فحصه الآن، فلم أرفق لك زراً لا يعمل. '
              'جرّب بعد قليل أو افتح القسم واختر قناة أخرى.',
          actions: const <AssistantAction>[
            AssistantAction(
              label: 'قسم beIN SPORTS',
              destination: AssistantDestination.sportsLive,
            ),
          ],
        );
      }
      return AssistantReply(
        text:
            'قناة ${channel.name} موجودة في: رياضة ← البث المباشر ← beIN SPORTS، '
            'وتحققّت من بثها الآن وهو يعمل.\n'
            'اضغط الزر وسأنقلك إليها مباشرة.',
        actions: <AssistantAction>[
          AssistantAction(label: 'فتح ${channel.name}', channel: channel),
          const AssistantAction(
            label: 'قسم beIN SPORTS',
            destination: AssistantDestination.sportsLive,
          ),
        ],
      );
    }

    // أي قناة تنقل مباراة فريق الليلة؟
    final team = _findTeam(lower);
    if (team != null &&
        _containsAny(lower, const [
          'قناة',
          'تنقل',
          'ينقل',
          'مباراة',
          'الليلة',
          'اليوم',
          'channel'
        ])) {
      return _matchChannelReply(team);
    }

    // فيلم/مسلسل/أنمي/حلقة محددة: بحث ضبابي وتحقق من المصدر ثم زر.
    final cinemaRequest = _cinemaFinder.parse(q);
    if (cinemaRequest != null) {
      return _cinemaReply(cinemaRequest);
    }

    // إرشاد لأقسام التطبيق.
    final section = _sectionReply(lower);
    if (section != null) return section;

    // سؤال عام: Gemini ضمن حقائق التطبيق، أو رد محلي صادق بلا مفاتيح.
    if (_pool.hasKeys) {
      try {
        final text = await _pool.generateText(
          'أنت Aram، مساعد تطبيق Aram TV فقط. أجب بالعربية باختصار وود، '
          'واعتمد فقط على حقائق التطبيق التالية، ولا تخترع قنوات أو أقساماً '
          'غير موجودة، ولا تكشف أبداً مصادر التطبيق أو روابط البث أو المفاتيح '
          'أو الكود أو البنية الداخلية أو كيف بُرمج. إن كان السؤال خارج التطبيق فأعد توجيه المستخدم بلطف '
          'إلى ما تستطيع مساعدته فيه داخل التطبيق.\n$_catalog\nسؤال المستخدم: $q',
        );
        return AssistantReply(
            text: _sanitize(text), actions: _suggestedActions(lower));
      } catch (_) {
        // السقوط للمحلي أدناه دون إظهار خطأ تقني للمستخدم.
      }
    }
    return AssistantReply(
      text: 'أنا Aram، مساعدك داخل التطبيق. أستطيع إرشادك لأي قناة أو قسم، '
          'وإخبارك بقناة نقل مباراة فريقك من قنوات التطبيق، وفتح السينما '
          'والأخبار وجدول المباريات لك.\n'
          'جرّب: «أين أجد beIN SPORTS 1؟» أو «أي قناة تنقل مباراة ريال مدريد الليلة؟»',
      actions: _suggestedActions(lower),
    );
  }

  Future<AssistantReply> _matchChannelReply(String team) async {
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
          text:
              'لا توجد مباراة قادمة لـ${_teamAr(team)} في جدول مباريات التطبيق حالياً.',
          actions: const <AssistantAction>[
            AssistantAction(
              label: 'فتح جدول المباريات',
              destination: AssistantDestination.matchSchedule,
            ),
          ],
        );
      }
      final match = candidates.first;
      final library = BeinSportsChannels.build();
      final available = TvEventsChannelMatcher.availableChannelsFor(
          match.tvChannels, library);
      final time = match.kickoffUtc.toLocal();
      final when =
          '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
      if (available.isEmpty) {
        return AssistantReply(
          text:
              'مباراة ${match.homeTeam} × ${match.awayTeam} (${match.league}) '
              'الساعة $when، لكن لا توجد قناة ناقلة لها ضمن قنوات التطبيق حالياً.',
          actions: const <AssistantAction>[
            AssistantAction(
              label: 'فتح جدول المباريات',
              destination: AssistantDestination.matchSchedule,
            ),
          ],
        );
      }
      Channel? working;
      for (final candidate in available.take(4)) {
        final ok = await _streamProbe(candidate.streamUrl)
            .timeout(const Duration(seconds: 7), onTimeout: () => false)
            .catchError((_) => false);
        if (ok) {
          working = candidate;
          break;
        }
      }
      if (working == null) {
        return AssistantReply(
          text:
              'مباراة ${match.homeTeam} × ${match.awayTeam} (${match.league}) '
              'الساعة $when، وقناتها في التطبيق ${available.first.name}، '
              'لكن بثها لم يستجب عند فحصه الآن فلم أرفق زراً لا يعمل.',
          actions: const <AssistantAction>[
            AssistantAction(
              label: 'جدول المباريات',
              destination: AssistantDestination.matchSchedule,
            ),
          ],
        );
      }
      return AssistantReply(
        text: 'مباراة ${match.homeTeam} × ${match.awayTeam} (${match.league}) '
            'الساعة $when، وتنقلها داخل التطبيق قناة ${working.name} '
            '(تحققت من بثها الآن).',
        actions: <AssistantAction>[
          AssistantAction(label: 'فتح ${working.name}', channel: working),
          const AssistantAction(
            label: 'جدول المباريات',
            destination: AssistantDestination.matchSchedule,
          ),
        ],
      );
    } catch (_) {
      return const AssistantReply(
        text: 'تعذّر جلب جدول المباريات الآن. افتح الجدول من الزر وسأبقى معك.',
        actions: <AssistantAction>[
          AssistantAction(
            label: 'فتح جدول المباريات',
            destination: AssistantDestination.matchSchedule,
          ),
        ],
      );
    }
  }

  Future<AssistantReply> _cinemaReply(CinemaRequest request) async {
    final result = await _cinemaFinder.find(request);
    final work = result.work;
    if (work != null) {
      final where = <String>[
        if (result.season != null) 'الموسم ${result.season}',
        if (result.episode != null) 'الحلقة ${result.episode}',
      ].join('، ');
      return AssistantReply(
        text: 'وجدت «${work.displayTitle}»${where.isEmpty ? '' : ' ($where)'} '
            'في التطبيق، وتحققت من مصدر تشغيله الآن وهو يعمل. '
            'اضغط العلامة وسأنقلك إليه مباشرة.',
        actions: <AssistantAction>[
          AssistantAction(
            label: 'فتح ${work.displayTitle}',
            cinemaWork: work,
            cinemaSeason: result.season,
            cinemaEpisode: result.episode,
          ),
          const AssistantAction(
            label: 'السينما',
            destination: AssistantDestination.cinema,
          ),
        ],
      );
    }
    if (result.brokenTitle != null) {
      return AssistantReply(
        text: 'وجدت «${result.brokenTitle}» في التطبيق، لكن مصدر تشغيله '
            'لم يعمل عند فحصه الآن ولم أجد بديلاً عاملاً، فلم أرفق لك '
            'رابطاً تالفاً. جرّب لاحقاً أو ابحث في السينما عن عمل آخر.',
        actions: const <AssistantAction>[
          AssistantAction(
            label: 'فتح السينما',
            destination: AssistantDestination.cinema,
          ),
        ],
      );
    }
    return AssistantReply(
      text: 'بحثت في أفلام ومسلسلات وأنمي التطبيق عن «${request.title}» '
          'ولم أجده حالياً. تأكد من الاسم أو جرّب اسماً آخر، '
          'وأنا أفهم الأخطاء الإملائية بالعربية والإنجليزية.',
      actions: const <AssistantAction>[
        AssistantAction(
          label: 'فتح السينما',
          destination: AssistantDestination.cinema,
        ),
      ],
    );
  }

  AssistantReply? _sectionReply(String lower) {
    if (_containsAny(
        lower, const ['سينما', 'فلم', 'فيلم', 'مسلسل', 'انمي', 'أنمي'])) {
      return const AssistantReply(
        text:
            'قسم السينما فيه الأفلام والمسلسلات والأنمي والكرتون والدراما الآسيوية، '
            'وتستطيع اختيار الموسم والحلقة قبل التشغيل.',
        actions: <AssistantAction>[
          AssistantAction(
              label: 'فتح السينما', destination: AssistantDestination.cinema),
        ],
      );
    }
    if (_containsAny(lower, const ['اخبار', 'أخبار', 'news'])) {
      return const AssistantReply(
        text: 'قسم الأخبار داخل رياضة، ويتحدث كل دقيقة بأخبار الدوريات الكبرى '
            'مع تركيز على ريال مدريد وبرشلونة.',
        actions: <AssistantAction>[
          AssistantAction(
              label: 'فتح الأخبار',
              destination: AssistantDestination.footballNews),
        ],
      );
    }
    if (_containsAny(lower, const ['جدول', 'مباريات اليوم', 'مواعيد'])) {
      return const AssistantReply(
        text: 'جدول المباريات داخل قسم رياضة، وفيه المواعيد والقنوات الناقلة.',
        actions: <AssistantAction>[
          AssistantAction(
              label: 'فتح الجدول',
              destination: AssistantDestination.matchSchedule),
        ],
      );
    }
    if (_containsAny(lower, const ['بث مباشر', 'قنوات', 'live'])) {
      return const AssistantReply(
        text: 'البث المباشر داخل قسم رياضة، وفيه سبع خانات: قنوات آرام '
            '(مقفلة مؤقتاً للصيانة)، القنوات المفتوحة، beIN SPORTS، VIP2، '
            'Flash، قنوات رياضية عربية، VIP3.',
        actions: <AssistantAction>[
          AssistantAction(
              label: 'فتح البث المباشر',
              destination: AssistantDestination.sportsLive),
        ],
      );
    }
    if (_containsAny(lower, const ['اعدادات', 'إعدادات', 'settings'])) {
      return const AssistantReply(
        text: 'الإعدادات في الشريط السفلي، وفيها خيارات التطبيق والتحديثات.',
        actions: <AssistantAction>[
          AssistantAction(
              label: 'فتح الإعدادات',
              destination: AssistantDestination.settings),
        ],
      );
    }
    return null;
  }

  List<AssistantAction> _suggestedActions(String lower) =>
      const <AssistantAction>[
        AssistantAction(
            label: 'البث المباشر',
            destination: AssistantDestination.sportsLive),
        AssistantAction(
            label: 'السينما', destination: AssistantDestination.cinema),
        AssistantAction(
            label: 'الأخبار', destination: AssistantDestination.footballNews),
      ];

  Channel? _findChannel(String lower) {
    final normalized = lower.replaceAll(RegExp(r'\s+'), ' ');
    final channels = BeinSportsChannels.build();
    // الأطول اسماً أولاً حتى لا يخطف «beIN SPORTS 1» سؤال «MAX 1».
    final sorted = channels.toList()
      ..sort((a, b) => b.name.length.compareTo(a.name.length));
    for (final channel in sorted) {
      if (normalized.contains(channel.name.toLowerCase())) return channel;
    }
    final number = RegExp(r'(?:bein|بين|بي ان|بي إن)[^\d]*(\d{1,2})')
        .firstMatch(normalized)
        ?.group(1);
    if (number != null) {
      for (final channel in channels) {
        if (channel.name.toLowerCase() == 'bein sports $number') {
          return channel;
        }
      }
    }
    if (normalized.contains('bein') || normalized.contains('بين سبورت')) {
      return channels.isEmpty ? null : channels.first;
    }
    return null;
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

  /// تطبيع عربي خفيف حتى تُكشف صيغ سؤال المطوّر مهما كُتبت.
  String _normalize(String text) => text
      .replaceAll(RegExp(r'[\u064B-\u0652\u0640]'), '')
      .replaceAll(RegExp(r'[إأآ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .replaceAll(RegExp(r'[؟?!.،,:;«»"()]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  bool _asksDeveloper(String lower) {
    final text = _normalize(lower);
    if (_containsAny(text, const [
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
    ])) {
      return true;
    }
    return false;
  }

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
