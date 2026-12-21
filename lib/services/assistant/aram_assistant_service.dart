import '../../data/local/bein_sports_channels.dart';
import '../../data/models/models.dart';
import '../sports/tvevents_match_service.dart';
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
  });

  final String label;
  final AssistantDestination? destination;
  final Channel? channel;
  final String? url;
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
  AramAssistantService({GeminiKeyPool? pool, TvEventsMatchService? matches})
      : _pool = pool ?? GeminiKeyPool.instance,
        _matches = matches ?? TvEventsMatchService();

  final GeminiKeyPool _pool;
  final TvEventsMatchService _matches;

  bool get hasGemini => _pool.hasKeys;

  static const _catalog = '''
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
      return AssistantReply(
        text:
            'قناة ${channel.name} موجودة في: رياضة ← البث المباشر ← beIN SPORTS.\n'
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

    // إرشاد لأقسام التطبيق.
    final section = _sectionReply(lower);
    if (section != null) return section;

    // سؤال عام: Gemini ضمن حقائق التطبيق، أو رد محلي صادق بلا مفاتيح.
    if (_pool.hasKeys) {
      try {
        final text = await _pool.generateText(
          'أنت Aram، مساعد تطبيق Aram TV فقط. أجب بالعربية باختصار وود، '
          'واعتمد فقط على حقائق التطبيق التالية، ولا تخترع قنوات أو أقساماً '
          'غير موجودة. إن كان السؤال خارج التطبيق فأعد توجيه المستخدم بلطف '
          'إلى ما تستطيع مساعدته فيه داخل التطبيق.\n$_catalog\nسؤال المستخدم: $q',
        );
        return AssistantReply(text: text, actions: _suggestedActions(lower));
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
      return AssistantReply(
        text: 'مباراة ${match.homeTeam} × ${match.awayTeam} (${match.league}) '
            'الساعة $when، وتنقلها داخل التطبيق قناة ${available.first.name}.',
        actions: <AssistantAction>[
          AssistantAction(
              label: 'فتح ${available.first.name}', channel: available.first),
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
}
