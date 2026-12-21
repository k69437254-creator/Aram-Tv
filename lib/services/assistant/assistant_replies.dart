part of 'aram_assistant_service.dart';

/// ردود القصد الرياضي والصورة: مباراة قادمة/نتيجة/إحصائيات/أخبار فريق/
/// صورة مكان، وتصنيف/صياغة Gemini المقيدة بحقائق التطبيق فقط.
extension _AssistantReplies on AramAssistantService {
  String _timeLabel(DateTime local) =>
      '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';

  /// «اليوم 21:00» / «غداً 21:00» / «السبت 27/12 الساعة 21:00» محلياً.
  String _whenLabel(DateTime kickoffUtc) {
    final local = kickoffUtc.toLocal();
    final now = DateTime.now();
    final dayDiff = DateTime(local.year, local.month, local.day)
        .difference(DateTime(now.year, now.month, now.day))
        .inDays;
    final time = _timeLabel(local);
    if (dayDiff == 0) return 'اليوم الساعة $time';
    if (dayDiff == 1) return 'غداً الساعة $time';
    if (dayDiff == -1) return 'أمس الساعة $time';
    const weekdays = <String>[
      'الاثنين',
      'الثلاثاء',
      'الأربعاء',
      'الخميس',
      'الجمعة',
      'السبت',
      'الأحد',
    ];
    return '${weekdays[local.weekday - 1]} ${local.day}/${local.month} '
        'الساعة $time';
  }

  AssistantChannelCardData _channelCardFor(
    Channel channel, {
    String? subtitle,
  }) =>
      AssistantChannelCardData(
        channel: channel,
        statusLabel: 'البث يعمل — تم التحقق الآن',
        verifiedAt: DateTime.now(),
        subtitle: subtitle,
      );

  /// مباراة الفريق القادمة وقناتها الناقلة داخل التطبيق بتحقق بث فعلي.
  /// يبحث في جدول اليوم ثم الأيام الثلاثة التالية قبل إعلان الغياب.
  Future<AssistantReply> _matchChannelReply(
      AssistantTeam team, String norm) async {
    final extra = _explicitSectionActions(norm);
    TvEventsMatch? match;
    TvEventsFeed? feed;
    var loadFailed = false;
    for (var offset = 0; offset <= 3 && match == null; offset++) {
      try {
        final dayFeed = await _matches.load(
            day: DateTime.now().add(Duration(days: offset)));
        feed = dayFeed;
        final now = DateTime.now().toUtc();
        final candidates = dayFeed.matches.where((m) {
          return (team.matchesEnglishName(m.homeTeam) ||
                  team.matchesEnglishName(m.awayTeam)) &&
              m.kickoffUtc.isAfter(now.subtract(const Duration(hours: 3))) &&
              m.status != 'finished';
        }).toList()
          ..sort((a, b) => a.kickoffUtc.compareTo(b.kickoffUtc));
        if (candidates.isNotEmpty) match = candidates.first;
      } catch (_) {
        loadFailed = true;
        break;
      }
    }
    if (match == null) {
      if (loadFailed && feed == null) {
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
      return AssistantReply(
        text: _pick('matchNone', <String>[
          'بحثت في جدول مباريات التطبيق لليوم والأيام الثلاثة القادمة: '
              'لا مباراة قادمة مسجلة لـ${team.arabicName} حتى الآن. '
              'متى ظهرت في الجدول سأجد قناتها الناقلة فوراً.',
          'لا مباراة قادمة لـ${team.arabicName} في جدول التطبيق خلال '
              'الأيام الأربعة القادمة، فلا قناة أرشحها لك بلا مباراة. '
              'اسألني لاحقاً وسأعيد البحث.',
        ]),
        actions: extra,
      );
    }

    final found = match;
    final when = _whenLabel(found.kickoffUtc);
    final live = found.status == 'live';
    final leaguePart = found.league.isEmpty ? '' : ' (${found.league})';
    final sourcePart = feed == null
        ? ''
        : '\nالمصدر: جدول مباريات التطبيق، آخر تحديث '
            '${_timeLabel(feed.savedAt.toLocal())}.';
    final available = TvEventsChannelMatcher.availableChannelsFor(
        found.tvChannels, _channelCatalog());
    if (available.isEmpty) {
      final named = found.tvChannels.isEmpty
          ? 'ولم يذكر الجدول قناة ناقلة لها بعد'
          : 'والقناة الناقلة بحسب الجدول: ${found.tvChannels.join('، ')}، '
              'لكنها غير موجودة ضمن قنوات التطبيق حالياً';
      return AssistantReply(
        text:
            '${live ? 'مباراة جارية الآن' : 'مباراة ${team.arabicName} القادمة'}: '
            '${found.homeTeam} × ${found.awayTeam}$leaguePart، $when، '
            '$named.$sourcePart',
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
        text:
            '${live ? 'مباراة جارية الآن' : 'مباراة ${team.arabicName} القادمة'}: '
            '${found.homeTeam} × ${found.awayTeam}$leaguePart، $when، '
            'وقناتها داخل التطبيق ${available.first.name}، لكن بثها لم '
            'يستجب عند فحصه الآن فلم أرفق زراً لا يعمل.$sourcePart',
        actions: extra,
      );
    }
    _lastChannel = working;
    _lastCinemaWork = null;
    final subtitle = '${found.homeTeam} × ${found.awayTeam}$leaguePart • $when';
    return AssistantReply(
      text: _pick('matchFound', <String>[
        '${live ? 'المباراة جارية الآن' : 'مباراة ${team.arabicName} القادمة'}: '
            '${found.homeTeam} × ${found.awayTeam}$leaguePart، $when، '
            'وتنقلها داخل التطبيق قناة ${working.name} '
            '(تحققت من بثها الآن).$sourcePart',
        'وجدتها لك: ${found.homeTeam} × ${found.awayTeam}$leaguePart، '
            '$when، على ${working.name} داخل التطبيق، وبثها يعمل بعد '
            'فحصي الآن.$sourcePart',
      ]),
      actions: <AssistantAction>[
        AssistantAction(label: 'فتح ${working.name}', channel: working),
        ...extra,
      ],
      channelCard: _channelCardFor(working, subtitle: subtitle),
    );
  }

  /// مباريات اليوم من الجدول نفسه (جارية/قادمة) دون أزرار أقسام زائدة.
  Future<AssistantReply> _todayMatchesReply(String norm) async {
    try {
      final feed = await _matches.load();
      final now = DateTime.now().toUtc();
      final upcoming = feed.matches
          .where((m) =>
              m.status == 'live' ||
              (m.status != 'finished' &&
                  m.kickoffUtc.isAfter(now.subtract(const Duration(hours: 3)))))
          .take(8)
          .toList();
      if (upcoming.isEmpty) {
        return AssistantReply(
          text: 'لا مباريات جارية أو قادمة مسجلة في جدول التطبيق لبقية '
              'اليوم. المصدر: جدول مباريات التطبيق، آخر تحديث '
              '${_timeLabel(feed.savedAt.toLocal())}.',
          actions: _explicitSectionActions(norm),
        );
      }
      final lines = upcoming.map((m) {
        final state =
            m.status == 'live' ? 'مباشرة الآن' : _whenLabel(m.kickoffUtc);
        final score = m.scoreText == null ? '' : ' (${m.scoreText})';
        return '• ${m.homeTeam} × ${m.awayTeam}$score — $state'
            '${m.league.isEmpty ? '' : ' • ${m.league}'}';
      }).join('\n');
      return AssistantReply(
        text: '${_pick('todayMatches', const <String>[
              'مباريات اليوم في جدول التطبيق:',
              'هذا ما عندي في جدول اليوم:',
            ])}\n$lines\n'
            'المصدر: جدول مباريات التطبيق، آخر تحديث '
            '${_timeLabel(feed.savedAt.toLocal())}. '
            'اسألني عن فريق بعينه وسأتحقق من قناته الناقلة.',
        actions: _explicitSectionActions(norm),
      );
    } catch (_) {
      return AssistantReply(
        text: 'تعذّر جلب جدول مباريات اليوم الآن، فلا أخمّن مواعيد. '
            'جرّب بعد قليل.',
        actions: _explicitSectionActions(norm),
      );
    }
  }

  /// نتيجة مباراة بتحقق: جدول التطبيق أولاً وESPN متقاطعاً، بمصدر ووقت.
  Future<AssistantReply> _resultReply(
      AssistantIntentResult intent, String norm) async {
    final extra = _explicitSectionActions(norm);
    final team = intent.team;
    if (team == null) {
      // «نتائج اليوم»: من جدول التطبيق فقط وبمصدره المعلن.
      try {
        final (feed, matches) = await _facts.todayMatches();
        final withScore =
            matches.where((m) => m.scoreText != null).take(8).toList();
        if (withScore.isEmpty) {
          return AssistantReply(
            text: 'لا نتائج مسجلة في جدول التطبيق حتى الآن اليوم '
                '(لا مباراة جارية أو منتهية بنتيجة). آخر تحديث للجدول '
                '${_timeLabel(feed.savedAt.toLocal())}.',
            actions: extra,
          );
        }
        final lines = withScore.map((m) {
          final state = m.status == 'live' ? 'مباشرة' : 'انتهت';
          return '• ${m.homeTeam} ${m.scoreText} ${m.awayTeam} — $state'
              '${m.league.isEmpty ? '' : ' • ${m.league}'}';
        }).join('\n');
        return AssistantReply(
          text: 'نتائج اليوم حتى الآن:\n$lines\n'
              'المصدر: جدول مباريات التطبيق، آخر تحديث '
              '${_timeLabel(feed.savedAt.toLocal())}.',
          actions: extra,
        );
      } catch (_) {
        return AssistantReply(
          text: 'تعذّر جلب نتائج اليوم من جدول التطبيق الآن، فلا أعرض '
              'أرقاماً غير مؤكدة. جرّب بعد قليل.',
          actions: extra,
        );
      }
    }

    final fact = await _facts.resultFor(team);
    if (fact == null) {
      return AssistantReply(
        text: _pick('resultNone', <String>[
          'بحثت في جدول مباريات التطبيق وفي ESPN عن نتيجة '
              '${team.arabicName} لليوم وأمس ولم أجد مباراة مسجلة، '
              'فلن أخترع لك نتيجة. إن لعب خارج دوريه الأساسي أخبرني '
              'بالبطولة وسأتحقق منها.',
          'لا نتيجة مؤكدة عندي لـ${team.arabicName} من جدول التطبيق '
              'ولا من ESPN لليوم وأمس. اسألني عن مباراته القادمة إن أردت.',
        ]),
        actions: extra,
      );
    }
    final fetched = _timeLabel(fact.fetchedAt.toLocal());
    final leaguePart = fact.league.isEmpty ? '' : ' (${fact.league})';
    if (fact.state == 'scheduled' || !fact.hasScore) {
      return AssistantReply(
        text: 'مباراة ${team.arabicName} لم تبدأ بعد: '
            '${fact.homeTeam} × ${fact.awayTeam}$leaguePart، '
            '${_whenLabel(fact.kickoffUtc)}، فلا نتيجة حتى الآن.\n'
            'المصدر: ${fact.sourceLabel}، جُلبت $fetched. '
            'اسألني «ما قناتها؟» وسأتحقق من بثها.',
        actions: extra,
      );
    }
    final stateLabel = fact.state == 'live'
        ? 'مباشرة الآن${fact.clockLabel == null || fact.clockLabel!.isEmpty ? '' : ' (${fact.clockLabel})'}'
        : 'انتهت';
    final conflict = fact.conflictNote == null ? '' : '\n${fact.conflictNote}';
    var reply = AssistantReply(
      text: '${_pick('resultFound', <String>[
            'نتيجة ${team.arabicName}: ${fact.scoreLine}$leaguePart — $stateLabel.',
            '${fact.scoreLine}$leaguePart، والمباراة $stateLabel.',
          ])}\n'
          'المصدر: ${fact.sourceLabel}، جُلبت $fetched.$conflict',
      actions: extra,
    );
    // مباراة جارية: بطاقة قناتها المتحقق منها مفيدة فعلاً، لا زر قسم.
    if (fact.state == 'live' && fact.tvChannels.isNotEmpty) {
      final available = TvEventsChannelMatcher.availableChannelsFor(
          fact.tvChannels, _channelCatalog());
      for (final candidate in available.take(3)) {
        if (await _probe(candidate.streamUrl)) {
          _lastChannel = candidate;
          reply = AssistantReply(
            text: '${reply.text}\nوتنقلها الآن داخل التطبيق '
                '${candidate.name} (تحققت من بثها).',
            actions: <AssistantAction>[
              AssistantAction(
                  label: 'فتح ${candidate.name}', channel: candidate),
              ...extra,
            ],
            channelCard: _channelCardFor(candidate,
                subtitle: '${fact.scoreLine} • مباشرة الآن'),
          );
          break;
        }
      }
    }
    return reply;
  }

  /// إحصائيات: ترتيب/نقاط فريق أو دوري، أو إحصائيات مباراة من ESPN.
  Future<AssistantReply> _statisticsReply(
      AssistantIntentResult intent, String norm) async {
    final extra = _explicitSectionActions(norm);
    final team = intent.team;
    final wantsMatchStats =
        AssistantIntentClassifier.matchStatsSignals.any(norm.contains);

    if (wantsMatchStats && team != null) {
      final fact = await _facts.resultFor(team);
      if (fact == null || fact.state == 'scheduled') {
        return AssistantReply(
          text: 'لا مباراة جارية أو منتهية حديثاً لـ${team.arabicName} '
              'عندي بإحصائيات مؤكدة الآن، فلن أخترع أرقام استحواذ أو '
              'تسديدات.',
          actions: extra,
        );
      }
      final stats = await _facts.matchStatistics(fact);
      if (stats.isEmpty) {
        return AssistantReply(
          text: 'نتيجة ${fact.scoreLine} مؤكدة من ${fact.sourceLabel}، '
              'لكن إحصائيات المباراة التفصيلية (استحواذ/تسديدات) غير '
              'متاحة من المصدر الآن، فلا أعرض أرقاماً غير مؤكدة.',
          actions: extra,
        );
      }
      final lines = stats
          .map((s) => '• ${s.label}: ${s.homeValue} — ${s.awayValue}')
          .join('\n');
      return AssistantReply(
        text: 'إحصائيات ${fact.homeTeam} × ${fact.awayTeam} '
            '(${fact.homeScore}-${fact.awayScore}):\n$lines\n'
            'المصدر: ESPN، جُلبت ${_timeLabel(DateTime.now())}. '
            'الأرقام بترتيب صاحب الأرض ثم الضيف.',
        actions: extra,
      );
    }

    final leagueKey = intent.leagueKey ?? team?.leagueKey;
    if (leagueKey == null) {
      return AssistantReply(
        text: 'حدّد لي الفريق أو الدوري (مثلاً: «ترتيب ريال مدريد» أو '
            '«ترتيب الدوري الإسباني») وسأجلب الأرقام من جدول الترتيب '
            'المؤكد، لا من ذاكرتي.',
        actions: extra,
      );
    }
    try {
      final entries = await _facts.standings(leagueKey);
      final leagueLabel =
          TvEventsCompetitionFilter.majorLeagueLabels[leagueKey] ?? leagueKey;
      final source = leagueKey == 'iraqleague'
          ? 'جدول ترتيب الدوري العراقي في التطبيق'
          : 'ESPN عبر جدول ترتيب التطبيق';
      final fetched = _timeLabel(DateTime.now());
      if (team != null) {
        final entry = _facts.entryForTeam(entries, team);
        if (entry == null) {
          return AssistantReply(
            text: 'جلبت جدول ترتيب $leagueLabel من $source ولم أجد '
                '${team.arabicName} فيه، فلا أعرض مركزاً غير مؤكد.',
            actions: extra,
          );
        }
        return AssistantReply(
          text: '${_pick('statsTeam', <String>[
                '${team.arabicName} في $leagueLabel: المركز ${entry.rank} '
                    'بـ${entry.points} نقطة.',
                'مركز ${team.arabicName} في $leagueLabel هو ${entry.rank}، '
                    'ونقاطه ${entry.points}.',
              ])}\n'
              'لعب ${entry.played}: فاز ${entry.wins}، تعادل ${entry.draws}، '
              'خسر ${entry.losses}، فارق الأهداف '
              '${entry.goalDifference > 0 ? '+' : ''}${entry.goalDifference}.\n'
              'المصدر: $source، جُلبت $fetched.',
          actions: extra,
        );
      }
      final top = entries.take(6).map((e) =>
          '${e.rank}. ${e.teamName} — ${e.points} نقطة (لعب ${e.played})');
      return AssistantReply(
        text: 'صدارة $leagueLabel الآن:\n${top.join('\n')}\n'
            'المصدر: $source، جُلبت $fetched.',
        actions: extra,
      );
    } catch (_) {
      return AssistantReply(
        text: 'تعذّر جلب جدول الترتيب الآن من مصدره، فلا أعرض مراكز أو '
            'نقاطاً غير مؤكدة. جرّب بعد قليل.',
        actions: extra,
      );
    }
  }

  /// أخبار فريق بعينه مصفاة من عناوين قسم الأخبار المترجمة نفسها.
  AssistantReply _teamNewsReply(AssistantTeam team, String norm) {
    final items = FootballNewsService.instance.items
        .where((e) => e.isTranslated)
        .toList();
    final mine = items
        .where((e) =>
            e.displayTitle.contains(team.arabicName) ||
            e.displayTitle.toLowerCase().contains(team.key))
        .take(5)
        .toList();
    if (mine.isEmpty) {
      return AssistantReply(
        text: 'لا عناوين مترجمة عن ${team.arabicName} في قسم الأخبار '
            'في هذه اللحظة؛ القسم يتحدث كل دقيقة، اسألني بعد قليل.',
        actions: _explicitSectionActions(norm),
      );
    }
    final lines =
        mine.map((e) => '• ${e.displayTitle} (${e.source})').join('\n');
    return AssistantReply(
      text: '${_pick('teamNews', <String>[
            'آخر أخبار ${team.arabicName} في قسم الأخبار:',
            'جديد ${team.arabicName} حتى الآن:',
          ])}\n$lines',
      actions: _explicitSectionActions(norm),
    );
  }

  /// تصنيف Gemini عند الغموض فقط، بمخرجات مقيدة تُتحقق محلياً.
  /// الحقائق بعدها من التطبيق دائماً؛ Gemini لا يخترع قناة أو نتيجة.
  Future<AssistantIntentResult?> _geminiClassify(
    String q,
    AssistantIntentResult local,
  ) async {
    try {
      final history = _history
          .skip(_history.length > 6 ? _history.length - 6 : 0)
          .map((t) => '${t.fromUser ? 'المستخدم' : 'Aram'}: ${t.text}')
          .join('\n');
      final prompt = 'صنّف قصد رسالة مستخدم تطبيق Aram TV إلى واحد فقط من: '
          'nextMatch, matchResult, statistics, channel, cinema, news, '
          'image, section, chat. '
          'nextMatch يعني مباراة فريق قادمة أو قناتها الناقلة، وchannel '
          'يعني بحث قناة باسمها. أجب بسطر واحد فقط بصيغة: '
          'intent=<القصد> team=<الاسم الإنجليزي للفريق أو none>. '
          'لا شرح ولا حقائق إضافية.\n'
          '${history.isEmpty ? '' : 'سياق:\n$history\n'}'
          'الرسالة: $q';
      final text =
          await _pool.generateText(prompt).timeout(const Duration(seconds: 8));
      final intentMatch = RegExp(r'intent\s*=\s*([A-Za-z]+)').firstMatch(text);
      if (intentMatch == null) return null;
      final intent = AssistantIntent.values
          .where((v) => v.name == intentMatch.group(1))
          .firstOrNull;
      if (intent == null) return null;
      final teamMatch =
          RegExp(r'team\s*=\s*([^\n]+)').firstMatch(text)?.group(1)?.trim();
      AssistantTeam? team = local.team;
      if (teamMatch != null && teamMatch.toLowerCase() != 'none') {
        for (final candidate in AssistantIntentClassifier.teams) {
          if (candidate.matchesEnglishName(teamMatch)) {
            team = candidate;
            break;
          }
        }
      }
      return AssistantIntentResult(
        intent: intent,
        team: team,
        leagueKey: local.leagueKey,
        confident: false,
      );
    } catch (_) {
      return null;
    }
  }

  /// صياغة Gemini اختيارية لرد حقائقي، بحارس أرقام صارم: أي رقم
  /// جديد أو مفقود أو رابط يعيد النص المحلي الأصلي كما هو.
  Future<AssistantReply> _maybeRephrase(AssistantReply reply) async {
    if (!_pool.hasKeys) return reply;
    try {
      final prompt = 'أعد صياغة هذا الرد بالعربية بأسلوب طبيعي متجدد دون '
          'تكرار، مع الحفاظ على كل الأرقام والأسماء والمصدر والوقت كما '
          'هي حرفياً، ودون إضافة أي حقيقة أو رقم أو رابط جديد، وبنفس '
          'عدد الأسطر تقريباً. أجب بالنص المعاد صياغته فقط.\n'
          'الرد:\n${reply.text}';
      final text = _sanitize(
          await _pool.generateText(prompt).timeout(const Duration(seconds: 8)));
      if (!_sameNumbers(reply.text, text)) return reply;
      if (text.length < reply.text.length ~/ 2) return reply;
      return AssistantReply(
        text: text,
        actions: reply.actions,
        imagePrompt: reply.imagePrompt,
        channelCard: reply.channelCard,
        imageCard: reply.imageCard,
      );
    } catch (_) {
      return reply;
    }
  }

  bool _sameNumbers(String a, String b) {
    List<String> numbers(String s) =>
        RegExp(r'\d+').allMatches(s).map((m) => m.group(0)!).toList()..sort();
    final na = numbers(a);
    final nb = numbers(b);
    if (na.length != nb.length) return false;
    for (var i = 0; i < na.length; i++) {
      if (na[i] != nb[i]) return false;
    }
    return true;
  }

  /// صورة مكان داخل التطبيق: Gemini إن دعمه المفتاح فعلاً، وإلا بطاقة
  /// مصممة محلياً من بيانات المكان الحقيقية بتسمية صادقة.
  Future<AssistantReply> _imageReply(
    String q,
    String norm,
    AssistantIntentResult intent,
  ) async {
    final card = await _placeCard(q, norm, intent);
    AssistantImageCardData finalCard = card;
    var generated = false;
    if (_pool.hasKeys) {
      final bytes = await _pool.generateImage(
        'Luxurious dark-gold cinematic poster inside a premium TV app, '
        'subject: ${card.title}. ${card.subtitle ?? ''} '
        'Elegant Arabic-app aesthetic, deep black and gold, no text, '
        'no logos, no watermarks.',
      );
      if (bytes != null && bytes.isNotEmpty) {
        generated = true;
        finalCard = AssistantImageCardData(
          kind: card.kind,
          title: card.title,
          subtitle: card.subtitle,
          detailLines: card.detailLines,
          logoUrl: card.logoUrl,
          generatedBytes: bytes,
          honestLabel: 'صورة مولّدة بـ Gemini مستوحاة من «${card.title}» '
              'داخل التطبيق — ليست لقطة شاشة',
        );
      }
    }
    return AssistantReply(
      text: generated
          ? _pick('imageGenerated', <String>[
              'ولّدت لك صورة بـ Gemini عن «${card.title}» 👇 '
                  'اضغطها للتكبير، ومن زر المشاركة تستطيع حفظها.',
              'هذه صورة مولّدة خصيصاً لك عن «${card.title}» 👇',
            ])
          : _pick('imageLocal', <String>[
              'صممت لك بطاقة صورة داخل التطبيق من بيانات '
                  '«${card.title}» الحقيقية 👇 اضغطها للتكبير أو شاركها '
                  'للحفظ.',
              'هذه بطاقة مصممة محلياً ل«${card.title}» ببياناتها '
                  'الحقيقية من التطبيق 👇',
            ]),
      imagePrompt: q,
      imageCard: finalCard,
    );
  }

  /// بيانات المكان الحقيقية للبطاقة: قناة متحقق منها/عمل سينمائي/
  /// مباراة قادمة/قسم، أو وصف المستخدم نفسه بصدق إن لم يُعرف مكان.
  Future<AssistantImageCardData> _placeCard(
    String q,
    String norm,
    AssistantIntentResult intent,
  ) async {
    const localLabel = 'بطاقة مصممة داخل التطبيق من بيانات حقيقية — '
        'ليست صورة مولّدة ولا لقطة شاشة';

    // مباراة فريق قادمة.
    final team = intent.team;
    if (team != null &&
        _containsAny(norm, const ['مباراه', 'القادمه', 'القادم'])) {
      try {
        final feed = await _matches.load();
        final now = DateTime.now().toUtc();
        final candidates = feed.matches.where((m) {
          return (team.matchesEnglishName(m.homeTeam) ||
                  team.matchesEnglishName(m.awayTeam)) &&
              m.kickoffUtc.isAfter(now.subtract(const Duration(hours: 3)));
        }).toList()
          ..sort((a, b) => a.kickoffUtc.compareTo(b.kickoffUtc));
        if (candidates.isNotEmpty) {
          final m = candidates.first;
          return AssistantImageCardData(
            kind: AssistantImageKind.match,
            title: '${m.homeTeam} × ${m.awayTeam}',
            subtitle: m.league.isEmpty ? 'مباراة قادمة' : m.league,
            detailLines: <String>[
              _whenLabel(m.kickoffUtc),
              if (m.tvChannels.isNotEmpty)
                'القناة الناقلة بحسب الجدول: ${m.tvChannels.first}',
              'المصدر: جدول مباريات التطبيق',
            ],
            honestLabel: localLabel,
          );
        }
      } catch (_) {
        // نسقط لبطاقة الفريق العامة أدناه بصدق.
      }
      return AssistantImageCardData(
        kind: AssistantImageKind.match,
        title: team.arabicName,
        subtitle: 'لا مباراة قادمة مسجلة في جدول التطبيق حالياً',
        honestLabel: localLabel,
      );
    }

    // قناة باسمها: بحث حقيقي + تحقق بث قبل ادعاء الحالة على البطاقة.
    final channelQuery = _extractChannelQuery(norm
        .replaceAll('صوره', ' ')
        .replaceAll('ارسم', ' ')
        .replaceAll('صمم', ' ')
        .replaceAll('اعمل', ' ')
        .replaceAll('اصنع', ' ')
        .replaceAll('بوستر', ' ')
        .replaceAll('ملصق', ' '));
    if (channelQuery.isNotEmpty) {
      final best = _bestChannelMatch(channelQuery, _channelCatalog());
      if (best != null) {
        final channel = best.channel;
        final works = await _probe(channel.streamUrl);
        final where = channel.transponderId == BeinSportsChannels.transponderId
            ? 'رياضة ← البث المباشر ← beIN SPORTS'
            : 'رياضة ← البث المباشر';
        return AssistantImageCardData(
          kind: AssistantImageKind.channel,
          title: channel.name,
          subtitle: where,
          detailLines: <String>[
            works
                ? 'حالة البث: يعمل — تم التحقق الآن'
                : 'حالة البث: لم يستجب عند الفحص الآن',
          ],
          logoUrl: channel.logoUrl,
          honestLabel: localLabel,
        );
      }
    }

    // عمل سينمائي متحقق من مصدره.
    final cinemaRequest = _cinemaFinder.parse(q);
    if (cinemaRequest != null) {
      final result = await _cinemaFinder.find(cinemaRequest);
      final work = result.work;
      if (work != null) {
        return AssistantImageCardData(
          kind: AssistantImageKind.cinema,
          title: work.displayTitle,
          subtitle: 'سينما Aram TV',
          detailLines: <String>[
            if (result.season != null) 'الموسم ${result.season}',
            if (result.episode != null) 'الحلقة ${result.episode}',
            'مصدر التشغيل: يعمل — تم التحقق الآن',
          ],
          honestLabel: localLabel,
        );
      }
    }

    // قسم من أقسام التطبيق.
    const sections = <String, (String, String)>{
      'سينما': ('السينما', 'أفلام ومسلسلات وأنمي وكرتون ودراما آسيوية'),
      'اخبار': ('الأخبار', 'أخبار كرة القدم مترجمة وتتحدث كل دقيقة'),
      'جدول': ('جدول المباريات', 'المواعيد والقنوات الناقلة والنتائج'),
      'بث': ('البث المباشر', 'قنوات رياضية عربية وعالمية داخل رياضة'),
      'اعدادات': ('الإعدادات', 'استوديو آرام والربط بالتلفاز والدعم'),
      'اعلانات': ('الإعلانات', 'آخر أخبار آرام وتنبيهات القنوات الناقلة'),
    };
    for (final entry in sections.entries) {
      if (norm.contains(entry.key)) {
        return AssistantImageCardData(
          kind: AssistantImageKind.section,
          title: entry.value.$1,
          subtitle: 'Aram TV',
          detailLines: <String>[entry.value.$2],
          honestLabel: localLabel,
        );
      }
    }

    // وصف حر: البطاقة تحمل وصف المستخدم نفسه دون ادعاء مكان معروف.
    final title = q
        .replaceAll(RegExp(r'^(ارسم|صمم|اعمل|اصنع)?\s*(لي)?\s*صورة\s*'), '')
        .trim();
    return AssistantImageCardData(
      kind: AssistantImageKind.generic,
      title: title.isEmpty ? 'Aram TV' : title,
      subtitle: 'بطاقة من وصفك',
      honestLabel: localLabel,
    );
  }
}
