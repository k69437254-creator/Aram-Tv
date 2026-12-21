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
    for (var offset = 0; offset <= 6 && match == null; offset++) {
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
      // خارج جدول الأسبوع: كل بطولات الفريق بنطاق ٣٥ يوماً.
      final wide = await _facts.nextMatchFact(team);
      if (wide != null) {
        _lastTeam = team;
        _lastMatchLabel = '${wide.homeTeam} × ${wide.awayTeam}';
        _lastSubject = _AssistantSubject.match;
        final wideWhen = _whenLabel(wide.kickoffUtc);
        final wideLeague = wide.league.isEmpty ? '' : ' (${wide.league})';
        return AssistantReply(
          text: wide.state == 'live'
              ? 'مباراة ${team.arabicName} جارية هسه: '
                  '${wide.homeTeam} × ${wide.awayTeam}$wideLeague. '
                  'قناتها الناقلة بعدها مو مسجلة بجدول التطبيق عندي، '
                  'فما راح أخمّن قناة.\nالمصدر: ${wide.sourceLabel}، '
                  'انجلبت ${_timeLabel(wide.fetchedAt.toLocal())}.'
              : 'مباراة ${team.arabicName} القادمة: '
                  '${wide.homeTeam} × ${wide.awayTeam}$wideLeague، '
                  '$wideWhen. قناتها الناقلة بعدها مو مسجلة بجدول '
                  'التطبيق عندي هسه، ومتى ما ظهرت بيه أتحقق من بثها '
                  'وأفتحها لك.\nالمصدر: ${wide.sourceLabel}، '
                  'انجلبت ${_timeLabel(wide.fetchedAt.toLocal())}.',
          actions: extra,
        );
      }
      // ولا بكل البطولات: بحث إنترنت مُسند بمصادر موثوقة، لا هروب.
      final internet = await _internetSearchReply(
        cacheKey: 'nextMatch|${team.key}',
        query: 'موعد مباراة ${team.arabicName} القادمة في كرة القدم: '
            'الخصم والبطولة والتاريخ والوقت والقناة الناقلة إن ثبتت، '
            'بتحقق متقاطع من مصادر عربية/رياضية موثوقة.',
        intro: 'ما لكيت مباراة قادمة مسجلة لـ${team.arabicName} '
            'بجدول التطبيق ولا ببطولاته هسه، فتفقّدت الإنترنت بنفسي:',
      );
      if (internet != null) return internet;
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

  /// نتيجة مباراة بتحقق: جدول التطبيق أولاً ومصادر النتائج
  /// متقاطعة معه، بمصدر ووقت، وللفريق المطلوب بعينه.
  Future<AssistantReply> _resultReply(
      AssistantIntentResult intent, String norm) async {
    final extra = _explicitSectionActions(norm);
    final team = intent.team;
    if (team == null) {
      // موضوع صريح لم يُعرف فريقه: نتيجته هو من بحث مُسند، لا
      // نتائج اليوم ولا نتيجة فريق السياق.
      final subject = _classifier.subjectWords(norm).join(' ');
      if (subject.isNotEmpty && !norm.contains('نتائج')) {
        final internet = await _internetSearchReply(
          cacheKey: 'result|subject|$subject',
          query: 'نتيجة آخر مباراة لعبها $subject في كرة القدم: '
              'الخصم والنتيجة والبطولة والتاريخ ومسجلو الأهداف إن '
              'ثبتوا، بتحقق متقاطع من مصادر عربية/رياضية موثوقة. '
              'الفريق المطلوب هو $subject حصراً.',
          intro: 'تفقّدت الإنترنت بنفسي عن نتيجة $subject:',
        );
        if (internet != null) return internet;
        return AssistantReply(
          text: 'دوّرت عن نتيجة $subject وما ثبتت عندي نتيجة '
              'مؤكدة هسه، فما راح أعرض نتيجة فريق ثاني بدلها. '
              'إذا تعرف بطولته أو تاريخ مباراته گوله وأعيد البحث.',
          actions: extra,
        );
      }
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
      // خارج الجدول وكل البطولات: بحث إنترنت مُسند، لا هروب.
      final internet = await _internetSearchReply(
        cacheKey: 'result|${team.key}',
        query: 'نتيجة آخر مباراة لعبها ${team.arabicName} في كرة '
            'القدم: الخصم والنتيجة والبطولة والتاريخ ومسجلو الأهداف '
            'إن ثبتوا، بتحقق متقاطع من مصادر عربية/رياضية موثوقة.',
        intro: 'ما لكيت نتيجة مؤكدة لـ${team.arabicName} بجدول '
            'التطبيق ولا بكل بطولاته هسه، فتفقّدت الإنترنت بنفسي:',
      );
      if (internet != null) return internet;
      return AssistantReply(
        text: _pick('resultNone', <String>[
          'دوّرت بجدول مباريات التطبيق وبكل بطولات '
              '${team.arabicName} لآخر أسبوعين وبالإنترنت، وما ثبتت '
              'عندي نتيجة مؤكدة هسه، فما راح أخترع لك أرقاماً. '
              'إذا تعرف البطولة أو التاريخ گوله وأعيد البحث رأساً.',
          'بحثت فعلاً وما لكيت نتيجة مؤكدة لـ${team.arabicName} '
              'بهاللحظة. اسألني عن مباراته القادمة إذا تريد، أو '
              'حدّد لي البطولة وأتفقّدها بعينها.',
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

  /// اسم فريق وحده أو طلب معلومات عنه: ترتيبه من جدول التطبيق،
  /// وآخر نتيجة مؤكدة، ومباراته القادمة وقناتها الناقلة إن
  /// توفرت بتحقق بث فعلي — كلها للفريق المطلوب بعينه. ما غاب
  /// يُقال بصدق أو يُبحث عنه بالإنترنت المُسند، بلا هروب.
  Future<AssistantReply> _teamInfoReply(AssistantTeam team, String norm) async {
    final extra = _explicitSectionActions(norm);
    _lastTeam = team;
    _lastSubject = _AssistantSubject.team;
    final lines = <String>['${team.arabicName}، هاي أهم معلوماته هسه:'];
    var foundAny = false;

    // الترتيب من جدول ترتيب التطبيق لدوريه الأساسي.
    final leagueKey = team.leagueKey;
    if (leagueKey != null) {
      try {
        final entries = await _facts.standings(leagueKey);
        final entry = _facts.entryForTeam(entries, team);
        if (entry != null) {
          foundAny = true;
          final leagueLabel =
              TvEventsCompetitionFilter.majorLeagueLabels[leagueKey] ??
                  leagueKey;
          lines.add('• الترتيب: المركز ${entry.rank} في $leagueLabel '
              'بـ${entry.points} نقطة (لعب ${entry.played}: فاز '
              '${entry.wins}، تعادل ${entry.draws}، خسر '
              '${entry.losses}، فارق الأهداف '
              '${entry.goalDifference > 0 ? '+' : ''}'
              '${entry.goalDifference}).');
        }
      } catch (_) {
        // غياب الجدول لا يسقط بقية المعلومات.
      }
    }

    // آخر نتيجة مؤكدة من جدول التطبيق ومصادر النتائج.
    final fact = await _facts.resultFor(team);
    if (fact != null && fact.hasScore) {
      foundAny = true;
      _lastResultFact = fact;
      _lastMatchLabel = '${fact.homeTeam} × ${fact.awayTeam}';
      final state = fact.state == 'live' ? 'مباشرة هسه' : 'انتهت';
      final scorers =
          fact.scorers.isEmpty ? '' : ' — المسجلون: ${fact.scorers.join('، ')}';
      lines.add('• آخر نتيجة: ${fact.scoreLine}'
          '${fact.league.isEmpty ? '' : ' (${fact.league})'}، '
          '$state$scorers.');
    }

    // المباراة القادمة وقناتها من جدول التطبيق القريب، بتحقق بث.
    TvEventsMatch? next;
    for (var offset = 0; offset <= 6 && next == null; offset++) {
      try {
        final feed = await _matches.load(
            day: DateTime.now().add(Duration(days: offset)));
        final now = DateTime.now().toUtc();
        final candidates = feed.matches.where((m) {
          return (team.matchesEnglishName(m.homeTeam) ||
                  team.matchesEnglishName(m.awayTeam)) &&
              m.kickoffUtc.isAfter(now.subtract(const Duration(hours: 3))) &&
              m.status != 'finished';
        }).toList()
          ..sort((a, b) => a.kickoffUtc.compareTo(b.kickoffUtc));
        if (candidates.isNotEmpty) next = candidates.first;
      } catch (_) {
        break;
      }
    }
    AssistantChannelCardData? channelCard;
    final actions = <AssistantAction>[...extra];
    if (next != null) {
      foundAny = true;
      _lastMatchLabel = '${next.homeTeam} × ${next.awayTeam}';
      _lastSubject = _AssistantSubject.match;
      final when = _whenLabel(next.kickoffUtc);
      final leaguePart = next.league.isEmpty ? '' : ' (${next.league})';
      final available = TvEventsChannelMatcher.availableChannelsFor(
          next.tvChannels, _channelCatalog());
      Channel? working;
      for (final candidate in available.take(4)) {
        if (await _probe(candidate.streamUrl)) {
          working = candidate;
          break;
        }
      }
      if (working != null) {
        _lastChannel = working;
        lines.add('• المباراة القادمة: ${next.homeTeam} × '
            '${next.awayTeam}$leaguePart، $when، وتنقلها داخل '
            'التطبيق ${working.name} (تحققت من بثها هسه).');
        actions.insert(
            0, AssistantAction(label: 'فتح ${working.name}', channel: working));
        channelCard = _channelCardFor(working,
            subtitle: '${next.homeTeam} × ${next.awayTeam}$leaguePart • $when');
      } else if (next.tvChannels.isNotEmpty) {
        lines.add('• المباراة القادمة: ${next.homeTeam} × '
            '${next.awayTeam}$leaguePart، $when، وقناتها حسب '
            'الجدول: ${next.tvChannels.join('، ')}.');
      } else {
        lines.add('• المباراة القادمة: ${next.homeTeam} × '
            '${next.awayTeam}$leaguePart، $when، وقناتها الناقلة '
            'بعدها مو مسجلة بجدول التطبيق.');
      }
    } else {
      final wide = await _facts.nextMatchFact(team);
      if (wide != null) {
        foundAny = true;
        _lastMatchLabel = '${wide.homeTeam} × ${wide.awayTeam}';
        lines.add('• المباراة القادمة: ${wide.homeTeam} × '
            '${wide.awayTeam}'
            '${wide.league.isEmpty ? '' : ' (${wide.league})'}، '
            '${_whenLabel(wide.kickoffUtc)}، وقناتها الناقلة بعدها '
            'مو مسجلة بجدول التطبيق عندي.');
      }
    }

    if (!foundAny) {
      final internet = await _internetSearchReply(
        cacheKey: 'teamInfo|${team.key}',
        query: 'معلومات محدثة عن ${team.arabicName} (${team.key}) '
            'في كرة القدم: ترتيبه الحالي في دوريه ونقاطه، وآخر '
            'نتيجة لعبها، ومباراته القادمة وموعدها وقناتها الناقلة '
            'إن ثبتت، بتحقق متقاطع من مصادر عربية/رياضية موثوقة. '
            'الفريق المطلوب هو ${team.arabicName} حصراً.',
        intro: 'ما لكيت معلومات مؤكدة عن ${team.arabicName} '
            'بجدول التطبيق هسه، فتفقّدت الإنترنت بنفسي:',
      );
      if (internet != null) return internet;
      return AssistantReply(
        text: 'دوّرت بجدول التطبيق وبالإنترنت عن ${team.arabicName} '
            'وما ثبتت عندي معلومات مؤكدة هسه، فما راح أخترع ترتيباً '
            'أو نتيجة ولا أعرض معلومات فريق ثاني. اسألني بعد شوية '
            'أو حدّد: ترتيبه، آخر نتيجة، لو مباراته القادمة؟',
        actions: extra,
      );
    }
    lines.add('المصدر: جدول مباريات وترتيب التطبيق ومصادر النتائج '
        'الرياضية، انجلبت ${_timeLabel(DateTime.now())}.');
    return AssistantReply(
      text: lines.join('\n'),
      actions: actions,
      channelCard: channelCard,
    );
  }

  /// ترتيب فريق تعذّر من جدول التطبيق (خارج دورياته، أو غائب من
  /// الجدول، أو تعذّر جلب الجدول): بحث إنترنت مُسند عن الفريق
  /// المطلوب بعينه، لا مركز فريق آخر ولا رقم من الذاكرة.
  Future<AssistantReply?> _standingsInternetFallback({
    required String subjectLabel,
    required String cacheKey,
    String? leagueLabel,
  }) {
    return _internetSearchReply(
      cacheKey: cacheKey,
      query: 'ترتيب $subjectLabel الحالي في كرة القدم'
          '${leagueLabel == null ? '' : ' في $leagueLabel'}: المركز '
          'والنقاط والمباريات الملعوبة والفوز والتعادل والخسارة '
          'وفارق الأهداف إن توفرت، بتحقق متقاطع من مصادر عربية/'
          'رياضية موثوقة. الفريق المطلوب هو $subjectLabel حصراً، '
          'لا أي فريق آخر.',
      intro: 'ما ثبت عندي ترتيب $subjectLabel من جدول ترتيب '
          'التطبيق هسه، فتفقّدت الإنترنت بنفسي عن ترتيبه هو:',
    );
  }

  /// إحصائيات: ترتيب/نقاط فريق أو دوري، أو إحصائيات مباراة من مصادر الإحصائيات.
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
            'المصدر: مصادر الإحصائيات الرياضية، انجلبت ${_timeLabel(DateTime.now())}. '
            'الأرقام بترتيب صاحب الأرض وبعدين الضيف.',
        actions: extra,
      );
    }

    final subject = _classifier.subjectWords(norm).join(' ');
    final leagueKey = intent.leagueKey ?? team?.leagueKey;
    // بطولات لا جدول ترتيب لها بالتطبيق (أبطال أوروبا/الدوري
    // الأوروبي/كأس العالم): ترتيبها من بحث مُسند باسمها الصحيح،
    // لا طلب جدول بمفتاح غير مدعوم ولا صدارة دوري آخر بدلها.
    const unsupportedLeagueLabels = <String, String>{
      'championsleague': 'دوري أبطال أوروبا',
      'europaleague': 'الدوري الأوروبي',
      'worldcup': 'كأس العالم',
    };
    final unsupportedLabel =
        leagueKey == null ? null : unsupportedLeagueLabels[leagueKey];
    if (unsupportedLabel != null) {
      final label = team?.arabicName ?? unsupportedLabel;
      final internet = await _standingsInternetFallback(
        subjectLabel: label,
        cacheKey: 'standings|${team?.key ?? leagueKey}|$leagueKey',
        leagueLabel: team == null ? null : unsupportedLabel,
      );
      if (internet != null) return internet;
      return AssistantReply(
        text: 'دوّرت عن ترتيب $label في $unsupportedLabel وما ثبت '
            'عندي رقم مؤكد هسه، فما راح أعرض مراكز من ذاكرتي ولا '
            'ترتيب بطولة ثانية بدلها. جرّب بعد شوية.',
        actions: extra,
      );
    }
    if (leagueKey == null) {
      // فريق خارج دوريات جدول التطبيق (منتخب/نادياً آخر) أو موضوع
      // صريح لم يُعرف: ترتيبه هو من بحث إنترنت مُسند.
      final label = team?.arabicName ?? subject;
      if (label.isNotEmpty) {
        final internet = await _standingsInternetFallback(
          subjectLabel: label,
          cacheKey: 'standings|${team?.key ?? subject}',
        );
        if (internet != null) return internet;
        return AssistantReply(
          text: 'دوّرت عن ترتيب $label وما ثبت عندي رقم مؤكد هسه، '
              'فما راح أعرض مركزاً من ذاكرتي ولا ترتيب فريق ثاني. '
              'جرّب بعد شوية أو حدّد لي دوريه.',
          actions: extra,
        );
      }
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
          : 'مصادر الترتيب الرياضية عبر جدول ترتيب التطبيق';
      final fetched = _timeLabel(DateTime.now());
      // موضوع صريح بلا فريق معروف داخل دوري مذكور: يُطابق باسمه
      // في الجدول نفسه، فإن غاب فبحث إنترنت عنه هو — لا صدارة
      // الدوري ولا فريق آخر بدلاً عنه.
      final effectiveTeam = team ??
          (subject.isEmpty
              ? null
              : AssistantTeam(
                  key: subject,
                  arabicName: subject,
                  aliases: <String>[subject],
                  leagueKey: leagueKey,
                ));
      if (effectiveTeam != null) {
        final entry = _facts.entryForTeam(entries, effectiveTeam);
        if (entry == null) {
          final internet = await _standingsInternetFallback(
            subjectLabel: effectiveTeam.arabicName,
            cacheKey: 'standings|${effectiveTeam.key}|$leagueKey',
            leagueLabel: leagueLabel,
          );
          if (internet != null) return internet;
          return AssistantReply(
            text: 'جبت جدول ترتيب $leagueLabel من $source وما لكيت '
                '${effectiveTeam.arabicName} بيه، ودوّرت بالإنترنت '
                'وما ثبت عندي مركزه هسه، فما راح أعرض مركزاً مو '
                'مؤكد ولا ترتيب فريق ثاني.',
            actions: extra,
          );
        }
        final team = effectiveTeam;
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
      final label = team?.arabicName ?? subject;
      if (label.isNotEmpty) {
        final internet = await _standingsInternetFallback(
          subjectLabel: label,
          cacheKey: 'standings|${team?.key ?? subject}|$leagueKey',
          leagueLabel: TvEventsCompetitionFilter.majorLeagueLabels[leagueKey],
        );
        if (internet != null) return internet;
      }
      return AssistantReply(
        text: 'ما گدرت أجيب جدول الترتيب هسه من مصدره، ودوّرت '
            'بالإنترنت وما ثبت عندي رقم مؤكد، فما راح أعرض مراكز أو '
            'نقاطاً مو مؤكدة. جرّب بعد شوية.',
        actions: extra,
      );
    }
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
          'news, teamInfo, image, section, chat. '
          'nextMatch يعني مباراة فريق قادمة أو قناتها الناقلة، وrecommend '
          'يعني ترشيح فيلم/مسلسل/أنمي من المكتبة، وchannel '
          'يعني بحث قناة باسمها، وteamInfo يعني اسم فريق وحده أو '
          'طلب معلومات عنه. الفريق هو المذكور في الرسالة نفسها '
          'حصراً لا فريق السياق السابق. أجب بسطر واحد فقط بصيغة: '
          'intent=<القصد> team=<الاسم الإنجليزي للفريق أو none>. '
          'لا شرح ولا حقائق إضافية.\n'
          '${history.isEmpty ? '' : 'سياق:\n$history\n'}'
          'الرسالة: $q';
      final text =
          await _pool.generateText(prompt).timeout(const Duration(seconds: 8));
      final intentMatch = RegExp(r'intent\s*=\s*([A-Za-z]+)').firstMatch(text);
      if (intentMatch == null) return null;
      var intent = AssistantIntent.values
          .where((v) => v.name == intentMatch.group(1))
          .firstOrNull;
      if (intent == null) return null;
      // قصد رياضي صريح بإشارة محلية (ترتيب/نتيجة/قادمة/خبر) لا
      // يبدّله النموذج؛ دوره تعريف الفريق المذكور فقط.
      const explicitIntents = <AssistantIntent>{
        AssistantIntent.statistics,
        AssistantIntent.matchResult,
        AssistantIntent.nextMatch,
        AssistantIntent.news,
        AssistantIntent.teamInfo,
      };
      if (explicitIntents.contains(local.intent)) intent = local.intent;
      final teamMatch =
          RegExp(r'team\s*=\s*([^\n]+)').firstMatch(text)?.group(1)?.trim();
      // فريق مذكور صراحة محلياً لا يُستبدل أبداً بفريق آخر.
      AssistantTeam? team = local.team;
      if (team == null &&
          teamMatch != null &&
          teamMatch.toLowerCase() != 'none') {
        AssistantTeam? best;
        var bestScore = -1;
        for (final candidate in AssistantIntentClassifier.teams) {
          final score = candidate.englishMatchScore(teamMatch);
          if (score > bestScore) {
            bestScore = score;
            best = candidate;
          }
        }
        if (best != null && bestScore >= 0) {
          team = best;
        } else if (RegExp(r"^[A-Za-z][A-Za-z .'-]{1,60}$")
            .hasMatch(teamMatch)) {
          // فريق خارج الكتالوج: يُعرَّف باسمه الإنجليزي كما هو
          // ويُبحث عنه في كل البطولات/الإنترنت، لا يُستبدل بغيره.
          final subject =
              _classifier.subjectWords(_normalize(q.toLowerCase())).join(' ');
          team = AssistantTeam(
            key: teamMatch.toLowerCase(),
            arabicName: subject.isEmpty ? teamMatch : subject,
            aliases: <String>[
              teamMatch.toLowerCase(),
              if (subject.isNotEmpty) subject,
            ],
            leagueKey: local.leagueKey,
          );
        }
      }
      return AssistantIntentResult(
        intent: intent,
        team: team,
        player: local.player,
        leagueKey: local.leagueKey,
        confident: false,
      );
    } catch (_) {
      return null;
    }
  }
}
