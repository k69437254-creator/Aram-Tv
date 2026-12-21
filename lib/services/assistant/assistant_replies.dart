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
    if (dayDiff == 1) return 'باچر الساعة $time';
    if (dayDiff == -1) return 'البارحة الساعة $time';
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
            'ما گدرت أجيب جدول المباريات هسه، فما أريد أخمّن قناة. اسألني '
                'بعد شوية وراح أتحقق من جديد.',
            'الجدول ما استجاب عندي هسه. جرّب بعد لحظات وراح أجيب قناة '
                'المباراة بتحقق فعلي.',
          ]),
          actions: extra,
        );
      }
      return AssistantReply(
        text: _pick('matchNone', <String>[
          'دوّرت بجدول مباريات التطبيق لليوم والأيام الثلاثة الجاية: '
              'ماكو مباراة قادمة مسجلة لـ${team.arabicName} لحد هسه. '
              'متى ما ظهرت بالجدول راح ألكى قناتها الناقلة رأساً.',
          'ماكو مباراة قادمة لـ${team.arabicName} بجدول التطبيق خلال '
              'الأيام الأربعة الجاية، فماكو قناة أرشحها لك بلا مباراة. '
              'اسألني لاحقاً وراح أعيد البحث.',
        ]),
        actions: extra,
      );
    }

    final found = match;
    _lastTeam = team;
    _lastMatchLabel = '${found.homeTeam} × ${found.awayTeam}';
    _lastSubject = _AssistantSubject.match;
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
          ? 'والجدول بعد ما ذكر قناة ناقلة إلها'
          : 'والقناة الناقلة حسب الجدول: ${found.tvChannels.join('، ')}، '
              'بس هي مو موجودة ضمن قنوات التطبيق هسه';
      return AssistantReply(
        text:
            '${live ? 'مباراة جارية هسه' : 'مباراة ${team.arabicName} القادمة'}: '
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
            '${live ? 'مباراة جارية هسه' : 'مباراة ${team.arabicName} القادمة'}: '
            '${found.homeTeam} × ${found.awayTeam}$leaguePart، $when، '
            'وقناتها داخل التطبيق ${available.first.name}، بس بثها لم '
            'يستجب من فحصته هسه فما أرفقت زراً ما يشتغل.$sourcePart',
        actions: extra,
      );
    }
    _lastChannel = working;
    _lastCinemaWork = null;
    final subtitle = '${found.homeTeam} × ${found.awayTeam}$leaguePart • $when';
    return AssistantReply(
      text: _pick('matchFound', <String>[
        '${live ? 'المباراة جارية هسه' : 'مباراة ${team.arabicName} القادمة'}: '
            '${found.homeTeam} × ${found.awayTeam}$leaguePart، $when، '
            'وتنقلها داخل التطبيق قناة ${working.name} '
            '(تحققت من بثها هسه).$sourcePart',
        'لكيتها لك: ${found.homeTeam} × ${found.awayTeam}$leaguePart، '
            '$when، على ${working.name} داخل التطبيق، وبثها شغال بعد '
            'ما فحصته هسه.$sourcePart',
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
          text: 'ماكو مباريات جارية أو قادمة مسجلة بجدول التطبيق لبقية '
              'اليوم. المصدر: جدول مباريات التطبيق، آخر تحديث '
              '${_timeLabel(feed.savedAt.toLocal())}.',
          actions: _explicitSectionActions(norm),
        );
      }
      final lines = upcoming.map((m) {
        final state =
            m.status == 'live' ? 'مباشرة هسه' : _whenLabel(m.kickoffUtc);
        final score = m.scoreText == null ? '' : ' (${m.scoreText})';
        return '• ${m.homeTeam} × ${m.awayTeam}$score — $state'
            '${m.league.isEmpty ? '' : ' • ${m.league}'}';
      }).join('\n');
      return AssistantReply(
        text: '${_pick('todayMatches', const <String>[
              'مباريات اليوم بجدول التطبيق، هاي هي:',
              'هذا اللي عندي بجدول اليوم:',
            ])}\n$lines\n'
            'المصدر: جدول مباريات التطبيق، آخر تحديث '
            '${_timeLabel(feed.savedAt.toLocal())}. '
            'اسألني عن فريق بعينه وراح أتحقق من قناته الناقلة.',
        actions: _explicitSectionActions(norm),
      );
    } catch (_) {
      return AssistantReply(
        text: 'ما گدرت أجيب جدول مباريات اليوم هسه، فما راح أخمّن مواعيد. '
            'جرّب بعد شوية.',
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
            text: 'ماكو نتائج مسجلة بجدول التطبيق لحد هسه اليوم '
                '(ماكو مباراة جارية أو منتهية بنتيجة). آخر تحديث للجدول '
                '${_timeLabel(feed.savedAt.toLocal())}.',
            actions: extra,
          );
        }
        final lines = withScore.map((m) {
          final state = m.status == 'live' ? 'مباشرة هسه' : 'انتهت';
          return '• ${m.homeTeam} ${m.scoreText} ${m.awayTeam} — $state'
              '${m.league.isEmpty ? '' : ' • ${m.league}'}';
        }).join('\n');
        return AssistantReply(
          text: 'نتائج اليوم لحد هسه:\n$lines\n'
              'المصدر: جدول مباريات التطبيق، آخر تحديث '
              '${_timeLabel(feed.savedAt.toLocal())}.',
          actions: extra,
        );
      } catch (_) {
        return AssistantReply(
          text: 'ما گدرت أجيب نتائج اليوم من جدول التطبيق هسه، فما راح أعرض '
              'أرقاماً مو مؤكدة. جرّب بعد شوية.',
          actions: extra,
        );
      }
    }

    final fact = await _facts.resultFor(team);
    if (fact == null) {
      return AssistantReply(
        text: _pick('resultNone', <String>[
          'دوّرت بجدول مباريات التطبيق وبـESPN عن نتيجة '
              '${team.arabicName} لليوم والبارحة وما لكيت مباراة مسجلة، '
              'فما راح أخترع لك نتيجة. إذا لعب خارج دوريه الأساسي گول لي '
              'بالبطولة وراح أتحقق منها.',
          'ماكو نتيجة مؤكدة عندي لـ${team.arabicName} من جدول التطبيق '
              'ولا من ESPN لليوم والبارحة. اسألني عن مباراته القادمة إذا تريد.',
        ]),
        actions: extra,
      );
    }
    _lastResultFact = fact;
    _lastTeam = team;
    _lastMatchLabel = '${fact.homeTeam} × ${fact.awayTeam}';
    _lastSubject = _AssistantSubject.result;
    final fetched = _timeLabel(fact.fetchedAt.toLocal());
    final leaguePart = fact.league.isEmpty ? '' : ' (${fact.league})';
    if (fact.state == 'scheduled' || !fact.hasScore) {
      return AssistantReply(
        text: 'مباراة ${team.arabicName} لم تبدأ بعد: '
            '${fact.homeTeam} × ${fact.awayTeam}$leaguePart، '
            '${_whenLabel(fact.kickoffUtc)}، فماكو نتيجة لحد هسه.\n'
            'المصدر: ${fact.sourceLabel}، انجلبت $fetched. '
            'اسألني «شنو قناتها؟» وراح أتحقق من بثها.',
        actions: extra,
      );
    }
    final stateLabel = fact.state == 'live'
        ? 'مباشرة هسه${fact.clockLabel == null || fact.clockLabel!.isEmpty ? '' : ' (${fact.clockLabel})'}'
        : 'انتهت';
    final conflict = fact.conflictNote == null ? '' : '\n${fact.conflictNote}';
    final scorersPart =
        fact.scorers.isEmpty ? '' : '\nالمسجلون: ${fact.scorers.join('، ')}';
    var reply = AssistantReply(
      text: '${_pick('resultFound', <String>[
            'نتيجة ${team.arabicName}: ${fact.scoreLine}$leaguePart — $stateLabel.',
            '${fact.scoreLine}$leaguePart، والمباراة $stateLabel.',
          ])}$scorersPart\n'
          'المصدر: ${fact.sourceLabel}، انجلبت $fetched.$conflict',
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
            text: '${reply.text}\nوتنقلها هسه داخل التطبيق '
                '${candidate.name} (تحققت من بثها هسه).',
            actions: <AssistantAction>[
              AssistantAction(
                  label: 'فتح ${candidate.name}', channel: candidate),
              ...extra,
            ],
            channelCard: _channelCardFor(candidate,
                subtitle: '${fact.scoreLine} • مباشرة هسه'),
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
    if (team != null) {
      _lastTeam = team;
      _lastSubject = _AssistantSubject.team;
    }
    final wantsMatchStats =
        AssistantIntentClassifier.matchStatsSignals.any(norm.contains);

    if (wantsMatchStats && team != null) {
      final fact = await _facts.resultFor(team);
      if (fact == null || fact.state == 'scheduled') {
        return AssistantReply(
          text: 'ماكو مباراة جارية أو منتهية حديثاً لـ${team.arabicName} '
              'عندي بإحصائيات مؤكدة هسه، فما راح أخترع أرقام استحواذ أو '
              'تسديدات.',
          actions: extra,
        );
      }
      final stats = await _facts.matchStatistics(fact);
      if (stats.isEmpty) {
        return AssistantReply(
          text: 'نتيجة ${fact.scoreLine} مؤكدة من ${fact.sourceLabel}، '
              'بس إحصائيات المباراة التفصيلية (استحواذ/تسديدات) مو '
              'متاحة من المصدر هسه، فما راح أعرض أرقاماً مو مؤكدة.',
          actions: extra,
        );
      }
      final lines = stats
          .map((s) => '• ${s.label}: ${s.homeValue} — ${s.awayValue}')
          .join('\n');
      return AssistantReply(
        text: 'إحصائيات ${fact.homeTeam} × ${fact.awayTeam} '
            '(${fact.homeScore}-${fact.awayScore}):\n$lines\n'
            'المصدر: ESPN، انجلبت ${_timeLabel(DateTime.now())}. '
            'الأرقام بترتيب صاحب الأرض وبعدين الضيف.',
        actions: extra,
      );
    }

    final leagueKey = intent.leagueKey ?? team?.leagueKey;
    if (leagueKey == null) {
      return AssistantReply(
        text: 'حدّد لي الفريق أو الدوري (مثلاً: «ترتيب ريال مدريد» أو '
            '«ترتيب الدوري الإسباني») وراح أجيب الأرقام من جدول الترتيب '
            'المؤكد، مو من ذاكرتي.',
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
            text: 'جبت جدول ترتيب $leagueLabel من $source وما لكيت '
                '${team.arabicName} بيه، فما راح أعرض مركزاً مو مؤكد.',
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
              'المصدر: $source، انجلبت $fetched.',
          actions: extra,
        );
      }
      final top = entries.take(6).map((e) =>
          '${e.rank}. ${e.teamName} — ${e.points} نقطة (لعب ${e.played})');
      return AssistantReply(
        text: 'صدارة $leagueLabel هسه:\n${top.join('\n')}\n'
            'المصدر: $source، انجلبت $fetched.',
        actions: extra,
      );
    } catch (_) {
      return AssistantReply(
        text: 'ما گدرت أجيب جدول الترتيب هسه من مصدره، فما راح أعرض مراكز أو '
            'نقاطاً مو مؤكدة. جرّب بعد شوية.',
        actions: extra,
      );
    }
  }

  /// أخبار فريق بعينه مصفاة من عناوين قسم الأخبار العربية نفسها.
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
        text: 'ماكو عناوين عربية عن ${team.arabicName} بقسم الأخبار '
            'بهاللحظة؛ القسم يتحدث كل دقيقة، اسألني بعد شوية.',
        actions: _explicitSectionActions(norm),
      );
    }
    _lastNewsItem = mine.first;
    _lastSubject = _AssistantSubject.news;
    final lines =
        mine.map((e) => '• ${e.displayTitle} (${e.source})').join('\n');
    return AssistantReply(
      text: '${_pick('teamNews', <String>[
            'آخر أخبار ${team.arabicName} بقسم الأخبار:',
            'جديد ${team.arabicName} لحد هسه:',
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
          'nextMatch, matchResult, statistics, channel, cinema, recommend, '
          'news, image, section, chat. '
          'nextMatch يعني مباراة فريق قادمة أو قناتها الناقلة، وrecommend '
          'يعني ترشيح فيلم/مسلسل/أنمي من المكتبة، وchannel '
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
}
