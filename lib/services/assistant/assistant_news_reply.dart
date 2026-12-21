part of 'aram_assistant_service.dart';

/// خبر نادٍ/لاعب وبطاقة تيليغرام، وبحث إنترنت مُسند عند الضرورة،
/// وأسئلة مركّبة، وتنفيذ «ابحث بالنت» على آخر موضوع.
///
/// الترتيب الصارم لترشيد الحصة والصدق: أخبار التطبيق أولاً، ثم
/// تحديث مصادر الأخبار الحية وإعادة البحث فيها، ثم بحث إنترنت
/// مُسند بمفاتيح Gemini الموجودة (بلا مفاتيح إضافية) مع كاش،
/// وصدق كامل إن لم يثبت شيء. لا هروب عام ولا اختلاق أبداً.
extension _AssistantNewsReply on AramAssistantService {
  List<FootballNewsItem> _currentNewsItems() =>
      _newsItemsOverride?.call() ?? FootballNewsService.instance.items;

  /// تحديث مصادر الأخبار الحية مرة واحدة كل دقيقة كحد أقصى من
  /// المساعد (القسم نفسه يحدث كل دقيقة أصلاً)، بمهلة صريحة.
  Future<List<FootballNewsItem>> _refreshLiveNews() async {
    final now = DateTime.now();
    final last = _lastNewsRefreshAt;
    if (last != null && now.difference(last) < const Duration(minutes: 1)) {
      return _currentNewsItems();
    }
    _lastNewsRefreshAt = now;
    try {
      final refresh = _newsRefreshOverride;
      final items = refresh != null
          ? await refresh().timeout(const Duration(seconds: 15))
          : await FootballNewsService.instance
              .refresh()
              .timeout(const Duration(seconds: 15));
      return items;
    } catch (_) {
      return _currentNewsItems();
    }
  }

  AssistantReply _newsCardReply(
    AssistantNewsMatch match, {
    required String subjectLabel,
    required bool afterRefresh,
    List<AssistantNewsMatch> alternatives = const <AssistantNewsMatch>[],
  }) {
    final item = match.item;
    _lastNewsItem = item;
    _lastSubject = _AssistantSubject.news;
    _lastNewsAlternatives =
        alternatives.skip(1).map((m) => m.item).toList(growable: false);
    final exact = match.exact;
    final intro = exact
        ? _pick('newsExact', <String>[
            'لكيت لك خبر $subjectLabel بأخبار التطبيق، وهذا هو 👇',
            'هذا أحدث خبر يطابق وصفك عن $subjectLabel 👇',
          ])
        : _pick('newsClose', <String>[
            'ما لكيت خبراً يطابق كل وصفك حرفياً، بس هذا أقرب خبر '
                'عن $subjectLabel بأخبار التطبيق 👇',
            'أقرب ما عندي لوصفك عن $subjectLabel هو هالخبر، '
                'وهو مقارب مو مطابق بالكامل 👇',
          ]);
    final refreshed = afterRefresh
        ? '\nحدّثت مصادر الأخبار الحية هسه ودوّرت بيها من جديد.'
        : '';
    final more = _lastNewsAlternatives.isEmpty
        ? ''
        : '\nوعندي ${_lastNewsAlternatives.length} خبر ثاني قريب؛ '
            'گول «خبر ثاني» وأعرضه لك.';
    return AssistantReply(
      text: '$intro$refreshed$more',
      newsCard: AssistantNewsCardData(
        item: item,
        exactMatch: exact,
        matchNote: exact ? null : 'أقرب خبر لوصفك — مقارب، مو مطابق بالكامل',
      ),
      actions: <AssistantAction>[
        AssistantAction(label: 'قراءة الخبر داخل التطبيق', newsItem: item),
      ],
    );
  }

  /// سؤال خبر نادٍ/لاعب/موضوع: بطاقة الخبر المطابق من التطبيق،
  /// فإن غاب فتحديث حي ثم بحث إنترنت مُسند، فإن لم يثبت فصدق.
  Future<AssistantReply> _newsReply(
      AssistantIntentResult intent, String norm) async {
    final team = intent.team;
    final player = intent.player ?? _classifier.findPlayer(norm);
    if (team != null) _lastTeam = team;
    if (player != null) _lastPlayer = player;
    final terms =
        AssistantNewsFinder.subjectTerms(norm, team: team, player: player);
    final subjectLabel = player?.arabicName ??
        team?.arabicName ??
        (terms.isEmpty ? 'كرة القدم' : terms.join(' '));

    // بلا نادٍ/لاعب/وصف: آخر العناوين قائمة كما هي.
    if (team == null && player == null && terms.isEmpty) {
      return _latestNewsListReply(norm);
    }

    // 1) أخبار التطبيق الحالية أولاً، بلا أي نداء شبكي أو حصة.
    var matches = _newsFinder.search(_currentNewsItems(),
        norm: norm, team: team, player: player);
    if (matches.isNotEmpty) {
      return _newsCardReply(matches.first,
          subjectLabel: subjectLabel,
          afterRefresh: false,
          alternatives: matches);
    }

    // 2) تحديث مصادر الأخبار الحية وإعادة البحث فيها.
    final refreshedItems = await _refreshLiveNews();
    matches = _newsFinder.search(refreshedItems,
        norm: norm, team: team, player: player);
    if (matches.isNotEmpty) {
      return _newsCardReply(matches.first,
          subjectLabel: subjectLabel,
          afterRefresh: true,
          alternatives: matches);
    }

    // 3) بحث إنترنت مُسند بمفاتيح Gemini الموجودة، بكاش ربع ساعة.
    final internet = await _internetSearchReply(
      cacheKey: 'news|$norm',
      query:
          'آخر خبر موثوق عن $subjectLabel${terms.isEmpty ? '' : ' بخصوص: ${terms.join(' ')}'} '
          'في كرة القدم، مع تاريخ الخبر ووقته إن توفرا، والتحقق من '
          'أكثر من مصدر عربي أو رياضي موثوق وذكر أي تعارض بين المصادر.',
      intro: 'ما لكيت خبر $subjectLabel بأخبار التطبيق حتى بعد ما '
          'حدّثت مصادرها الحية هسه، فتفقّدت الإنترنت بنفسي:',
    );
    if (internet != null) return internet;

    // 4) صدق كامل: بحثنا فعلاً ولم يثبت، مع أقرب عنوان بلا تقديمه نتيجة.
    final nearest = _newsFinder.nearestHeadline(refreshedItems,
        norm: norm, team: team, player: player);
    final nearestText = nearest == null
        ? ''
        : '\nأقرب عنوان عندي هسه هو «${nearest.displayTitle}» '
            '(${nearest.source})، بس هو ما يطابق وصفك فما قدّمته لك نتيجة.';
    return AssistantReply(
      text: _pick('newsNotProven', <String>[
        'دوّرت بأخبار التطبيق وحدّثت مصادرها الحية وتفقّدت الإنترنت '
            'عن خبر $subjectLabel، وما ثبت عندي خبر يطابق وصفك '
            'هسه، فما راح أخترع لك واحداً.$nearestText\n'
            'إذا عندك تفصيل ثاني (بطولة/تاريخ/اسم ثاني) گوله '
            'وأعيد البحث رأساً، أو اسألني عن آخر الأخبار.',
        'بحثت فعلاً: أخبار التطبيق أولاً، وبعدها تحديث حي، وبعدها '
            'الإنترنت، وما لكيت خبراً مؤكداً عن $subjectLabel '
            'يطابق وصفك بهاللحظة.$nearestText',
      ]),
      actions: _explicitSectionActions(norm),
    );
  }

  AssistantReply _latestNewsListReply(String norm) {
    final items =
        _currentNewsItems().where((e) => e.isTranslated).take(5).toList();
    if (items.isEmpty) {
      return AssistantReply(
        text: 'ماكو عناوين عربية جاهزة عندي هاللحظة؛ قسم الأخبار '
            'يتحدث كل دقيقة، اسألني بعد شوية وراح تلكى الجديد.',
        actions: _explicitSectionActions(norm),
      );
    }
    _lastNewsItem = items.first;
    _lastSubject = _AssistantSubject.news;
    _lastNewsAlternatives = items.skip(1).toList(growable: false);
    final lines =
        items.map((e) => '• ${e.displayTitle} (${e.source})').join('\n');
    return AssistantReply(
      text: '${_pick('newsIntro', const <String>[
            'آخر أخبار كرة القدم، هاي هي:',
            'هاي أحدث العناوين عندي هسه:',
            'جديد الكرة لحد هاللحظة:',
          ])}\n$lines',
      actions: _explicitSectionActions(norm),
    );
  }

  /// بحث إنترنت مُسند عام (خبر/نتيجة/موعد/نبذة/غيره يخص التطبيق):
  /// بمفاتيح Gemini الموجودة فقط، كاش ١٥ دقيقة، تحقق متقاطع مطلوب
  /// في الموجه، ومصادر ووقت في الرد. null إن لم يدعمه المفتاح أو
  /// لم يحمل الجواب إسناداً فعلياً أو قال النموذج إنه غير مؤكد.
  Future<AssistantReply?> _internetSearchReply({
    required String cacheKey,
    required String query,
    required String intro,
  }) async {
    if (!_pool.hasKeys) return null;
    final cached = _groundedNewsCache[cacheKey];
    if (cached != null &&
        DateTime.now().difference(cached.$1) < const Duration(minutes: 15)) {
      return cached.$2;
    }
    final now = DateTime.now();
    final prompt = 'ابحث في الإنترنت الآن وتحقق متقاطعاً من أكثر من '
        'مصدر عربي أو رياضي موثوق قبل ما تجاوب. التاريخ والوقت '
        'الحاليان: ${now.day}/${now.month}/${now.year} '
        '${_timeLabel(now)} بتوقيت المستخدم.\n'
        'المطلوب: $query\n'
        'قواعد صارمة: جاوب باللهجة العراقية فقط وباختصار دقيق، '
        'واذكر التاريخ/الوقت إن كان جزءاً من الجواب. لا تذكر روابط '
        'ولا تذكر ESPN أبداً. إن تعارضت المصادر اذكر التعارض صراحة. '
        'إن لم تجد معلومة مؤكدة من البحث گول حرفياً: «غير مؤكد» '
        'ولا تخمّن ولا تخترع.';
    try {
      final grounded = await _pool
          .generateGroundedText(prompt)
          .timeout(const Duration(seconds: 35));
      if (grounded == null) return null;
      final text = _sanitize(grounded.text);
      if (text.isEmpty || text.contains('غير مؤكد')) return null;
      final sources = grounded.sourceNames
          .where((name) => !name.toLowerCase().contains('espn'))
          .take(4)
          .toList();
      final sourceLine = sources.isEmpty
          ? 'المصادر: بحث إنترنت مُسند، انجلب ${_timeLabel(DateTime.now())}.'
          : 'المصادر: ${sources.join('، ')}'
              '${sources.length == 1 ? ' (مصدر واحد، خذه بحذر)' : ''}، '
              'انجلب ${_timeLabel(DateTime.now())}.';
      final reply = AssistantReply(text: '$intro\n$text\n$sourceLine');
      if (_groundedNewsCache.length >= 24) _groundedNewsCache.clear();
      _groundedNewsCache[cacheKey] = (DateTime.now(), reply);
      return reply;
    } catch (_) {
      return null;
    }
  }

  /// «ابحث بالنت» ومتابعاتها: تنفيذ فعلي على الموضوع المذكور أو
  /// آخر موضوع بالمحادثة، لا هروب ولا سؤال عام.
  Future<AssistantReply?> _searchWebReply(
    String norm, {
    required String? previousQuestion,
  }) async {
    final asksWeb = _containsAny(norm, const [
      'ابحث بالنت',
      'ابحث في النت',
      'ابحث بالانترنت',
      'ابحث في الانترنت',
      'ابحث اونلاين',
      'دور بالنت',
      'دوّر بالنت',
      'دور بالانترنت',
      'ابحث عنه بالنت',
      'ابحث عنها بالنت',
      'search online',
      'search the internet',
      'search the web',
    ]);
    if (!asksWeb) return null;

    // موضوع صريح في أمر البحث يلغي فريق/لاعب السياق، فلا يُنسب
    // البحث لفريق آخر غير المذكور.
    final explicitTeam = _classifier.findTeam(norm);
    final explicitPlayer = _classifier.findPlayer(norm);
    final hasExplicitSubject = explicitTeam != null ||
        explicitPlayer != null ||
        _classifier
            .subjectWords(norm)
            .where((w) => !const <String>{
                  'ابحث',
                  'بالنت',
                  'بالانترنت',
                  'اونلاين',
                  'دور',
                  'عنه',
                  'عنها',
                }.contains(w))
            .isNotEmpty;
    final team = explicitTeam ?? (hasExplicitSubject ? null : _lastTeam);
    final player = explicitPlayer ?? (hasExplicitSubject ? null : _lastPlayer);
    // موضوع صريح بعد أمر البحث («ابحث بالنت عن انتقال مبابي»).
    var subject = norm;
    for (final phrase in const <String>[
      'ابحث بالنت عن',
      'ابحث في النت عن',
      'ابحث بالانترنت عن',
      'ابحث في الانترنت عن',
      'ابحث اونلاين عن',
      'دور بالنت عن',
      'ابحث بالنت',
      'ابحث في النت',
      'ابحث بالانترنت',
      'ابحث في الانترنت',
      'ابحث اونلاين',
      'دور بالنت',
      'ابحث عنه',
      'ابحث عنها',
      'ابحث',
      'دور',
      'عن',
    ]) {
      subject = subject.replaceAll(phrase, ' ');
    }
    subject = subject.replaceAll(RegExp(r'\s+'), ' ').trim();

    final String query;
    final String label;
    if (subject.split(' ').where((w) => w.length >= 3).isNotEmpty &&
        subject != 'عنه' &&
        subject != 'عنها') {
      label = subject;
      query = 'معلومة موثوقة ومحدثة عن: $subject، مع التاريخ/الوقت '
          'إن لزم والتحقق من أكثر من مصدر موثوق.';
    } else if (previousQuestion != null && previousQuestion.trim().isNotEmpty) {
      // آخر موضوع بالمحادثة هو المقصود بـ«ابحث بالنت» وحدها.
      label = 'موضوعنا الأخير';
      query = 'جواب موثوق ومحدث عن سؤال المستخدم السابق: '
          '«$previousQuestion»'
          '${team == null ? '' : ' (الفريق: ${team.arabicName})'}'
          '${player == null ? '' : ' (اللاعب: ${player.arabicName})'}'
          '، مع التاريخ/الوقت إن لزم والتحقق من أكثر من مصدر موثوق.';
    } else {
      return const AssistantReply(
        text: 'حاضر، أبحث لك بالإنترنت هسه — بس عن شنو بالضبط؟ '
            'گول لي اسم النادي أو اللاعب أو الموضوع وراح أتفقده '
            'بمصادر موثوقة وأرجع لك بالمؤكد ومصدره.',
      );
    }

    // إن كان الموضوع خبراً، أخبار التطبيق تسبق الإنترنت دائماً.
    if (team != null || player != null) {
      final matches = _newsFinder.search(_currentNewsItems(),
          norm: norm, team: team, player: player);
      if (matches.isNotEmpty &&
          _containsAny(norm, const ['خبر', 'اخبار', 'انتقال', 'اصابه'])) {
        return _newsCardReply(matches.first,
            subjectLabel: player?.arabicName ?? team!.arabicName,
            afterRefresh: false,
            alternatives: matches);
      }
    }

    final internet = await _internetSearchReply(
      cacheKey: 'web|$label|${previousQuestion ?? ''}',
      query: query,
      intro: 'بحثت بالإنترنت هسه عن $label، وهذا المؤكد:',
    );
    if (internet != null) return internet;
    return AssistantReply(
      text: 'بحثت بالإنترنت عن $label وما ثبت عندي جواب مؤكد '
          'بمصادر موثوقة هسه، فما راح أخمّن. جرّب تضيف تفصيلاً '
          '(اسم بطولة/تاريخ/اسم كامل) وأعيد البحث رأساً.',
    );
  }

  /// سؤال مركّب بقصدين رياضيين: جواب كل قصد من مصدره في رد واحد.
  Future<AssistantReply?> _compoundReply(String norm) async {
    final hasConjunction = RegExp(r'\sو\S').hasMatch(norm) ||
        _containsAny(norm, const [' ثم ', ' وايضا ', ' وهم ']);
    if (!hasConjunction) return null;
    // موضوع صريح جديد لا يرث فريق السياق: «نتيجة اشبيليه وترتيبها»
    // بعد حديث ريال مدريد تعني إشبيلية وحدها في القصدين.
    final explicitTeam = _classifier.findTeam(norm);
    final explicitPlayer = _classifier.findPlayer(norm);
    final hasExplicitSubject = explicitTeam != null ||
        explicitPlayer != null ||
        _classifier.subjectWords(norm).isNotEmpty;
    final team = explicitTeam ?? (hasExplicitSubject ? null : _lastTeam);
    final player = explicitPlayer ?? (hasExplicitSubject ? null : _lastPlayer);
    if (team == null && player == null) return null;

    final groups = <(AssistantIntent, int)>[];
    void addGroup(AssistantIntent intent, List<String> signals) {
      var best = -1;
      for (final signal in signals) {
        final index = norm.indexOf(signal);
        if (index >= 0 && (best < 0 || index < best)) best = index;
      }
      if (best >= 0) groups.add((intent, best));
    }

    addGroup(AssistantIntent.matchResult, const [
      'نتيجه',
      'كم انتهت',
      'اخر مباراه',
      'من فاز',
      'منو فاز',
      'السكور',
    ]);
    addGroup(AssistantIntent.statistics, const [
      'ترتيب',
      'مركز',
      'نقاط',
      'احصائيات',
      'احصاييات',
    ]);
    addGroup(AssistantIntent.nextMatch, const [
      'القادمه',
      'متى يلعب',
      'متى تلعب',
      'موعد مباراه',
      'مباراته الجايه',
      'المباراه الجايه',
    ]);
    addGroup(AssistantIntent.news, const [
      'اخبار',
      'خبر',
      'انتقال',
      'اصابه',
      'شنو صار',
    ]);
    // قصدان مختلفان على الأقل، وموعد/نتيجة يحتاجان فريقاً معروفاً.
    final distinct = groups.map((g) => g.$1).toSet();
    if (distinct.length < 2) return null;
    if (team == null && distinct.any((i) => i != AssistantIntent.news)) {
      return null;
    }
    groups.sort((a, b) => a.$2.compareTo(b.$2));

    final texts = <String>[];
    final actions = <AssistantAction>[];
    AssistantChannelCardData? channelCard;
    AssistantNewsCardData? newsCard;
    for (final (intent, _) in groups) {
      final result =
          AssistantIntentResult(intent: intent, team: team, player: player);
      final reply = switch (intent) {
        AssistantIntent.matchResult => await _resultReply(result, norm),
        AssistantIntent.statistics => await _statisticsReply(result, norm),
        AssistantIntent.nextMatch => await _matchChannelReply(team!, norm),
        AssistantIntent.news => await _newsReply(result, norm),
        _ => null,
      };
      if (reply == null) continue;
      texts.add(reply.text);
      for (final action in reply.actions) {
        if (!actions.any((a) => a.label == action.label)) {
          actions.add(action);
        }
      }
      channelCard ??= reply.channelCard;
      newsCard ??= reply.newsCard;
    }
    if (texts.length < 2) return null;
    if (team != null) _lastTeam = team;
    if (player != null) _lastPlayer = player;
    return AssistantReply(
      text: texts.join('\n\n'),
      actions: actions,
      channelCard: channelCard,
      newsCard: newsCard,
    );
  }
}
