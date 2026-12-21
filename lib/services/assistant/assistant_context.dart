part of 'aram_assistant_service.dart';

/// ذاكرة سياق المحادثة وحل المتابعات والضمائر، وصور تطابق الطلب
/// الحقيقي لا نص الرسالة.
///
/// القاعدة: «اشرح قصة الأنمي» بعد العثور على كونان تعني كونان نفسه،
/// و«ارسل صورة للنتيجة» تعني بطاقة نتيجة حقيقية بالفريقين والنتيجة
/// والمسجلين من بيانات متحققة — لا بطاقة مكتوب عليها عبارة الطلب.
extension _AssistantContext on AramAssistantService {
  static const _localCardLabel = 'بطاقة مصممة داخل التطبيق من بيانات '
      'حقيقية — ليست صورة مولّدة ولا لقطة شاشة';

  /// كلمات لا تصنع اسم عمل وحدها: بقاؤها عنوان بحث يطابق أعمالاً أخرى
  /// فيها كلمة «قصة» مثلاً، وهو أصل خطأ «قصة النبي موسى» بدل كونان.
  static const _genericWorkWords = <String>{
    'اشرح',
    'اشرحلي',
    'احكي',
    'احكيلي',
    'قصه',
    'ملخص',
    'نبذه',
    'تفاصيل',
    'عن',
    'شنو',
    'ما',
    'ماذا',
    'هذا',
    'هذه',
    'العمل',
    'الفيلم',
    'المسلسل',
    'الانمي',
    'الكرتون',
    'يدور',
    'حول',
    'لي',
    'اريد',
    'ابغى',
    'ممكن',
    'قصته',
    'قصتها',
    'تفاصيله',
    'تفاصيلها',
    'هو',
    'هي',
    'the',
    'story',
    'explain',
    'about',
    'plot',
    'synopsis',
  };

  /// ضمير ككلمة مستقلة، لا جزءاً من كلمة أخرى («كلها» ليست «لها»).
  bool _hasWord(String norm, List<String> words) {
    final tokens = norm.split(' ').where((w) => w.isNotEmpty).toSet();
    return words.any(tokens.contains);
  }

  bool _isGenericWorkTitle(String title) {
    final tokens = _normalize(title.toLowerCase())
        .split(' ')
        .where((w) => w.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return true;
    return tokens.every(_genericWorkWords.contains);
  }

  /// متابعات تُحل من آخر موضوع حقيقي قبل أي تصنيف/بحث جديد.
  /// طلبات الصورة تذهب لمسار الصورة الذي يحل ضمائرها بنفسه.
  Future<AssistantReply?> _contextFollowUpReply(String q, String norm) async {
    if (_containsAny(norm, const ['صوره', 'ارسم', 'بوستر', 'ملصق'])) {
      return null;
    }

    // شرح قصة عمل: صريحاً أو بضمير أو باسم عام («الأنمي»).
    // «ما قصة هذا التطبيق» سؤال عن التطبيق، لا عن عمل سينمائي.
    if (_containsAny(norm, AssistantIntentClassifier.storySignals) &&
        !(norm.contains('التطبيق') &&
            !_containsAny(norm, const ['فيلم', 'مسلسل', 'انمي', 'كرتون']))) {
      return _workStoryReply(q, norm);
    }

    // تفاصيل الخبر الأخير الذي قرأناه.
    final news = _lastNewsItem;
    if (news != null &&
        _containsAny(norm, const [
          'اشرح الخبر',
          'تفاصيل الخبر',
          'افتح الخبر',
          'شنو الخبر',
          'ما الخبر',
          'اكمل الخبر',
        ])) {
      return _newsDetailReply(news, norm);
    }

    // «من سجل؟» بعد نتيجة دون ذكر فريق جديد: من الحقيقة المحفوظة،
    // أو إعادة جلب لفريق السياق إن لم تحمل المسجلين.
    final explicitTeam = _classifier.findTeam(norm);
    if (explicitTeam == null &&
        _containsAny(norm, const [
          'من سجل',
          'منو سجل',
          'مين سجل',
          'الهدافين',
          'المسجلين',
          'سجل الاهداف',
          'who scored',
        ]) &&
        (_lastResultFact != null || _lastTeam != null)) {
      var fact = _lastResultFact;
      if ((fact == null || fact.scorers.isEmpty) && _lastTeam != null) {
        fact = await _facts.resultFor(_lastTeam!) ?? fact;
        if (fact != null) _lastResultFact = fact;
      }
      if (fact != null && fact.hasScore) {
        return AssistantReply(
          text: fact.scorers.isEmpty
              ? 'نتيجة ${fact.scoreLine} مؤكدة من ${fact.sourceLabel}، '
                  'لكن المصدر لم يذكر مسجلي الأهداف عندي الآن، '
                  'فلن أخترع أسماء.'
              : 'مسجلو أهداف ${fact.homeTeam} × ${fact.awayTeam} '
                  '(${fact.homeScore}-${fact.awayScore}): '
                  '${fact.scorers.join('، ')}.\n'
                  'المصدر: ${fact.sourceLabel}.',
        );
      }
    }

    // «شنو اسمها؟» عن آخر عمل/قناة.
    if (_containsAny(
        norm, const ['شنو اسمها', 'ما اسمها', 'شنو اسمه', 'ما اسمه'])) {
      final work = _lastCinemaWork;
      if (_lastSubject == _AssistantSubject.work && work != null) {
        return AssistantReply(
            text: 'اسمها «${work.displayTitle}» — العمل الذي وجدته لك '
                'قبل قليل في السينما.');
      }
      final channel = _lastChannel;
      if (channel != null) {
        return AssistantReply(text: 'اسمها ${channel.name}.');
      }
    }

    // «افتحها/شغّلها/ودني عليها» بعد نتيجة قناة/عمل.
    return _followUpReply(norm);
  }

  AssistantReply _newsDetailReply(FootballNewsItem news, String norm) {
    final body = news.displayReaderBody.trim();
    final excerpt =
        body.length > 700 ? '${body.substring(0, 700).trim()}…' : body;
    return AssistantReply(
      text: 'الخبر من ${news.source}: ${news.displayTitle}'
          '${excerpt.isEmpty ? '' : '\n$excerpt'}',
      actions: norm.contains('افتح')
          ? const <AssistantAction>[
              AssistantAction(
                  label: 'فتح الأخبار',
                  destination: AssistantDestination.footballNews),
            ]
          : const <AssistantAction>[],
    );
  }

  /// عبارة العمل الصريحة في طلب الشرح بعد إزالة كلمات الشرح نفسها.
  String _storyTitlePhrase(String norm) {
    var text = ' $norm ';
    for (final word in const <String>[
      'اشرحلي',
      'اشرح',
      'احكيلي',
      'احكي',
      'قصه',
      'ملخص',
      'نبذه',
      'تفاصيل',
      'عن شنو يدور',
      'عن ماذا يدور',
      'يدور حول',
      'شنو',
      'ماذا',
      'عن',
      'لي',
      'اريد',
      'ممكن',
      'explain',
      'the story of',
      'story of',
      'about',
    ]) {
      text = text.replaceAll(' $word ', ' ');
    }
    return text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  bool _matchesLastWorkQuery(String phrase) {
    final last = _lastWorkQuery;
    if (last == null || phrase.isEmpty) return false;
    final a = _normalize(phrase.toLowerCase());
    final b = _normalize(last.toLowerCase());
    return a == b || a.contains(b) || b.contains(a);
  }

  /// شرح قصة عمل: من سياق آخر عمل عند الضمير/الاسم العام، أو ببحث
  /// متحقق عند ذكر اسم صريح مختلف. لا بحث أبداً بكلمات الشرح.
  Future<AssistantReply> _workStoryReply(String q, String norm) async {
    final phrase = _storyTitlePhrase(norm);
    final generic = _isGenericWorkTitle(phrase);
    final lastWork = _lastCinemaWork;

    if (generic || _matchesLastWorkQuery(phrase)) {
      if (lastWork != null) return _workStoryFor(lastWork);
      return AssistantReply(
        text: _pick('whichWorkStory', const <String>[
          'عن أي عمل تريد القصة؟ اكتب اسمه — فيلم أو مسلسل أو أنمي — '
              'وسأشرح قصته من بياناته في التطبيق.',
          'لم نذكر عملاً بعد في كلامنا. قل لي اسم العمل وسأشرح قصته.',
        ]),
      );
    }

    // اسم صريح: بحث متحقق عنه هو، لا عن كلمات الشرح.
    final request = _cinemaFinder.parse(phrase) ??
        CinemaRequest(title: phrase, category: lastWork?.category);
    final result = await _cinemaFinder.find(request);
    final work = result.work;
    if (work != null) {
      _lastCinemaWork = work;
      _lastCinemaSeason = result.season;
      _lastCinemaEpisode = result.episode;
      _lastWorkQuery = request.title;
      _lastChannel = null;
      _lastSubject = _AssistantSubject.work;
      return _workStoryFor(work);
    }
    if (result.brokenTitle != null) {
      return AssistantReply(
        text: 'وجدت «${result.brokenTitle}» في التطبيق لكن مصدر تشغيله '
            'لم يعمل عند فحصه الآن، فلم أشرح قصة عمل آخر بدلاً عنه. '
            'جرّب لاحقاً أو اطلب عملاً آخر.',
      );
    }
    return AssistantReply(
      text: 'بحثت في سينما التطبيق عن «$phrase» ولم أجده حالياً، '
          'فلن أشرح قصة عمل مختلف. تأكد من الاسم أو جرّب صيغة أخرى.',
    );
  }

  /// قصة العمل من بياناته الحقيقية في التطبيق؛ وإن غاب الملخص منها
  /// فشرح Gemini عن هذا العمل بعينه، وإلا صدق كامل دون اختراع.
  Future<AssistantReply> _workStoryFor(CinemaWork work) async {
    final meta = <String>[
      work.category.labelAr,
      if (work.year != null) '${work.year}',
      if (work.rating != null) 'التقييم ${work.rating!.toStringAsFixed(1)}',
      if (work.genres.isNotEmpty) work.genres.join('، '),
    ].join(' • ');
    final description = work.description.trim();
    final action = AssistantAction(
      label: 'فتح ${work.displayTitle}',
      cinemaWork: work,
      cinemaSeason: _lastCinemaSeason,
      cinemaEpisode: _lastCinemaEpisode,
    );
    if (description.isNotEmpty) {
      final excerpt = description.length > 800
          ? '${description.substring(0, 800).trim()}…'
          : description;
      return AssistantReply(
        text: 'قصة «${work.displayTitle}» ($meta):\n$excerpt',
        actions: <AssistantAction>[action],
      );
    }
    if (_pool.hasKeys) {
      try {
        final text = _sanitize(await _pool
            .generateText(
              'اشرح باختصار وبالعربية قصة العمل «${work.displayTitle}» '
              '(${work.category.labelAr}'
              '${work.year == null ? '' : '، ${work.year}'}) '
              'دون حرق النهاية، في فقرة أو فقرتين. إن لم تعرف العمل '
              'بيقين فقل ذلك صراحة ولا تخترع قصة لعمل آخر.',
            )
            .timeout(const Duration(seconds: 10)));
        if (text.isNotEmpty &&
            !_containsAny(text, const ['لا أعرف', 'لا اعرف', 'غير متأكد'])) {
          return AssistantReply(
            text: 'قصة «${work.displayTitle}» ($meta):\n$text',
            actions: <AssistantAction>[action],
          );
        }
      } catch (_) {
        // السقوط للصدق المحلي أدناه.
      }
    }
    return AssistantReply(
      text: 'العمل الذي تقصده هو «${work.displayTitle}» ($meta)، وهو '
          'موجود في التطبيق وتحققت من مصدره، لكن بياناته عندي لا تحمل '
          'ملخص قصة الآن فلن أخترع لك واحداً. افتحه من الزر وستجد '
          'تفاصيله في صفحة العمل.',
      actions: <AssistantAction>[action],
    );
  }

  // ------------------------------------------------------------------
  // الصور: الموضوع الحقيقي للطلب، لا نص الرسالة.
  // ------------------------------------------------------------------

  /// عبارة الموضوع بعد إزالة أفعال الطلب: «لا اقصد صورة لنتيجة الريال»
  /// تصبح «لنتيجه الريال»، و«ارسم صورة ملعب» تصبح «ملعب».
  String _imageSubjectPhrase(String norm) {
    var text = ' $norm ';
    for (final word in const <String>[
      'لا اقصد',
      'اقصد',
      'ارسل لي',
      'ابعث لي',
      'ارسل',
      'ابعث',
      'سوي لي',
      'اعمل لي',
      'اصنع لي',
      'صمم لي',
      'ارسم لي',
      'سوي',
      'اعمل',
      'اصنع',
      'صمم',
      'ارسم',
      'اريد',
      'ابغى',
      'بدي',
      'عايز',
      'ممكن',
      'من فضلك',
      'لو سمحت',
      'صوره',
      'بوستر',
      'ملصق',
      'بطاقه',
      'خلفيه',
      'لي',
      'send me',
      'send',
      'make',
      'draw',
      'create',
      'image',
      'picture',
      'poster',
      'please',
      'of',
    ]) {
      text = text.replaceAll(' $word ', ' ');
    }
    return text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  bool _wantsResultImage(String norm, String phrase) =>
      _containsAny(norm, const ['نتيجه', 'السكور', 'score', 'result']) ||
      (phrase.isEmpty && _lastSubject == _AssistantSubject.result);

  /// صورة تطابق الطلب: نتيجة حقيقية/عمل/قناة/خبر/قسم ببياناتها،
  /// أو موضوع حر بوصفه. عبارة الطلب نفسها لا تُكتب على البطاقة أبداً،
  /// ووصف توليد Gemini من الموضوع المحلول لا من نص الرسالة.
  Future<AssistantReply> _imageReply(
    String q,
    String norm,
    AssistantIntentResult intent,
  ) async {
    final phrase = _imageSubjectPhrase(norm);
    final explicitTeam = _classifier.findTeam(norm);

    // 1) صورة نتيجة: بطاقة نتيجة حقيقية من سياق آخر نتيجة أو بحث
    //    متحقّق جديد لفريق مذكور/سياقي.
    if (_wantsResultImage(norm, phrase)) {
      final reply = await _resultImageReply(explicitTeam);
      if (reply != null) return reply;
    }

    // 2) صورة عمل: بضمير/اسم عام من السياق، أو اسم صريح ببحث متحقق.
    final workReply = await _workImageReply(norm, phrase);
    if (workReply != null) return workReply;

    // 3) صورة خبر من آخر خبر قرأناه.
    final news = _lastNewsItem;
    if (news != null &&
        (_containsAny(norm, const ['للخبر', 'الخبر']) ||
            _hasWord(norm, const ['لها', 'له'])) &&
        _lastSubject == _AssistantSubject.news) {
      return _cardReply(
        AssistantImageCardData(
          kind: AssistantImageKind.section,
          title: news.displayTitle,
          subtitle: 'أخبار كرة القدم • ${news.source}',
          detailLines: <String>[
            if (news.displaySummary.isNotEmpty)
              news.displaySummary.length > 160
                  ? '${news.displaySummary.substring(0, 160).trim()}…'
                  : news.displaySummary,
            'المصدر: ${news.source} في قسم الأخبار',
          ],
          logoUrl: news.imageUrl,
          honestLabel: _localCardLabel,
        ),
        subject: 'بطاقة خبر كرة قدم: ${news.displayTitle} (${news.source})',
      );
    }

    // 4) صورة قناة باسمها أو بضمير عن آخر قناة.
    final channelReply = await _channelImageReply(norm, phrase);
    if (channelReply != null) return channelReply;

    // 5) صورة فريق/مباراة قادمة.
    final team = explicitTeam ??
        ((_containsAny(norm, const ['مباراه', 'القادمه', 'القادم']) ||
                _hasWord(norm, const ['له', 'لها']))
            ? _lastTeam
            : null);
    if (team != null) {
      return _cardReply(await _matchCard(team),
          subject: 'بطاقة مباراة ${team.arabicName} القادمة');
    }

    // 6) صورة قسم من أقسام التطبيق.
    const sections = <String, (String, String)>{
      'سينما': ('السينما', 'أفلام ومسلسلات وأنمي وكرتون ودراما آسيوية'),
      'اخبار': ('الأخبار', 'أخبار كرة القدم العربية وتتحدث كل دقيقة'),
      'جدول': ('جدول المباريات', 'المواعيد والقنوات الناقلة والنتائج'),
      'بث': ('البث المباشر', 'قنوات رياضية عربية وعالمية داخل رياضة'),
      'اعدادات': ('الإعدادات', 'استوديو آرام والربط بالتلفاز والدعم'),
      'اعلانات': ('الإعلانات', 'آخر أخبار آرام وتنبيهات القنوات الناقلة'),
    };
    for (final entry in sections.entries) {
      if (norm.contains(entry.key)) {
        return _cardReply(
          AssistantImageCardData(
            kind: AssistantImageKind.section,
            title: entry.value.$1,
            subtitle: 'Aram TV',
            detailLines: <String>[entry.value.$2],
            honestLabel: _localCardLabel,
          ),
          subject: 'بطاقة قسم ${entry.value.$1} في تطبيق Aram TV: '
              '${entry.value.$2}',
        );
      }
    }

    // 7) موضوع حر: عنوان البطاقة هو الموضوع نفسه («ملعب كرة قدم»)،
    //    لا «ارسم صورة ملعب كرة قدم». وضمير وحده بلا سياق يُسأل عنه.
    final subject = phrase.replaceAll(RegExp(r'^(ل|عن|في)\s+'), '').trim();
    if (subject.isEmpty ||
        _hasWord(subject, const ['لها', 'له', 'عليها', 'عليه']) &&
            subject.split(' ').length <= 2) {
      final contextCard = await _contextSubjectCard();
      if (contextCard != null) return contextCard;
      return AssistantReply(
        text: _pick('imageWhich', const <String>[
          'صورة لأي شيء بالضبط؟ قل لي الموضوع — نتيجة فريق، قناة، '
              'فيلم، أو أي وصف — وسأصممها لك من بياناته الحقيقية.',
          'حدّد لي موضوع الصورة وسأجهزها فوراً: نتيجة؟ قناة؟ عمل؟ '
              'أم وصف حر؟',
        ]),
      );
    }
    return _cardReply(
      AssistantImageCardData(
        kind: AssistantImageKind.generic,
        title: subject,
        subtitle: 'بطاقة من وصفك',
        honestLabel: _localCardLabel,
      ),
      subject: subject,
    );
  }

  /// بطاقة آخر موضوع معروف عند ضمير وحده («ارسل صورة لها»).
  Future<AssistantReply?> _contextSubjectCard() async {
    switch (_lastSubject) {
      case _AssistantSubject.result:
        return _resultImageReply(null);
      case _AssistantSubject.work:
        final work = _lastCinemaWork;
        if (work != null) {
          return _cardReply(_workCard(work), subject: _workSubject(work));
        }
      case _AssistantSubject.channel:
        final channel = _lastChannel;
        if (channel != null) {
          return _channelCardReply(channel);
        }
      case _AssistantSubject.match:
      case _AssistantSubject.team:
        final team = _lastTeam;
        if (team != null) {
          return _cardReply(await _matchCard(team),
              subject: 'بطاقة مباراة ${_lastMatchLabel ?? team.arabicName}');
        }
      case _AssistantSubject.news:
      case _AssistantSubject.section:
      case null:
        return null;
    }
    return null;
  }

  /// بطاقة نتيجة حقيقية؛ null إن لم توجد نتيجة مؤكدة أصلاً (عندها
  /// يكمل المسار أو يجيب بصدق دون أرقام مخترعة).
  Future<AssistantReply?> _resultImageReply(AssistantTeam? explicitTeam) async {
    SportsResultFact? fact;
    if (explicitTeam != null) {
      // فريق مذكور صراحة («نتيجة الريال»): بحث متحقّق جديد له هو.
      fact = await _facts.resultFor(explicitTeam);
      if (fact == null) {
        return AssistantReply(
          text: 'بحثت في جدول مباريات التطبيق وفي ESPN عن نتيجة '
              '${explicitTeam.arabicName} لليوم وأمس ولم أجد مباراة '
              'مسجلة، فلن أصمم بطاقة نتيجة بأرقام مخترعة. '
              'اسألني عن مباراته القادمة إن أردت بطاقتها.',
        );
      }
    } else {
      fact = _lastResultFact;
      if (fact == null && _lastTeam != null) {
        fact = await _facts.resultFor(_lastTeam!);
      }
      if (fact == null) {
        return AssistantReply(
          text: _pick('imageResultWhich', const <String>[
            'نتيجة أي فريق؟ لم نتحدث عن نتيجة بعد في كلامنا. قل لي '
                'اسم الفريق وسأجلب نتيجته المؤكدة وأصمم بطاقتها.',
            'أي نتيجة تقصد؟ اذكر الفريق وسأتحقق من نتيجته أولاً ثم '
                'أصمم لك بطاقتها الحقيقية.',
          ]),
        );
      }
    }
    _lastResultFact = fact;
    _lastSubject = _AssistantSubject.result;
    _lastMatchLabel = '${fact.homeTeam} × ${fact.awayTeam}';
    return _cardReply(
      _resultCard(fact),
      subject: 'بطاقة نتيجة مباراة ${fact.homeTeam} ضد ${fact.awayTeam}'
          '${fact.league.isEmpty ? '' : ' في ${fact.league}'}، '
          'مشهد ملعب كرة قدم احتفالي',
    );
  }

  AssistantImageCardData _resultCard(SportsResultFact fact) {
    final stateLabel = fact.state == 'live'
        ? 'مباشرة الآن${fact.clockLabel == null || fact.clockLabel!.isEmpty ? '' : ' (${fact.clockLabel})'}'
        : fact.state == 'finished'
            ? 'انتهت المباراة'
            : 'لم تبدأ بعد';
    return AssistantImageCardData(
      kind: AssistantImageKind.match,
      // العنوان هو النتيجة نفسها، لا عبارة طلب المستخدم.
      title: fact.hasScore
          ? '${fact.homeTeam} ${fact.homeScore} - ${fact.awayScore} '
              '${fact.awayTeam}'
          : '${fact.homeTeam} × ${fact.awayTeam}',
      subtitle: <String>[
        if (fact.league.isNotEmpty) fact.league,
        stateLabel,
      ].join(' • '),
      detailLines: <String>[
        if (fact.hasScore)
          fact.scorers.isEmpty
              ? 'المسجلون: غير مذكورين في المصدر الآن'
              : 'المسجلون: ${fact.scorers.join('، ')}',
        if (!fact.hasScore) _whenLabel(fact.kickoffUtc),
        if (fact.conflictNote != null) fact.conflictNote!,
        'المصدر: ${fact.sourceLabel}، جُلبت '
            '${_timeLabel(fact.fetchedAt.toLocal())}',
      ],
      honestLabel: _localCardLabel,
    );
  }

  String _workSubject(CinemaWork work) =>
      'ملصق ${work.category.labelAr} «${work.displayTitle}»'
      '${work.year == null ? '' : ' (${work.year})'}'
      '${work.genres.isEmpty ? '' : '، ${work.genres.join('، ')}'}';

  AssistantImageCardData _workCard(CinemaWork work) => AssistantImageCardData(
        kind: AssistantImageKind.cinema,
        title: work.displayTitle,
        subtitle: <String>[
          work.category.labelAr,
          if (work.year != null) '${work.year}',
          'سينما Aram TV',
        ].join(' • '),
        detailLines: <String>[
          if (work.rating != null)
            'التقييم: ${work.rating!.toStringAsFixed(1)}',
          if (work.genres.isNotEmpty) work.genres.join('، '),
          if (_lastCinemaSeason != null) 'الموسم $_lastCinemaSeason',
          if (_lastCinemaEpisode != null) 'الحلقة $_lastCinemaEpisode',
          'مصدر التشغيل: يعمل — تم التحقق منه في التطبيق',
        ],
        logoUrl: work.posterUrl,
        honestLabel: _localCardLabel,
      );

  Future<AssistantReply?> _workImageReply(String norm, String phrase) async {
    final cinemaWord = _containsAny(norm, const [
      'فيلم',
      'فلم',
      'مسلسل',
      'انمي',
      'كرتون',
      'دراما',
      'حلقه',
      'movie',
      'anime',
      'series',
      'episode',
      'cartoon',
    ]);
    final pronoun = _hasWord(norm, const [
          'لها',
          'له',
          'للفيلم',
          'للانمي',
          'للمسلسل',
          'للعمل',
        ]) ||
        _containsAny(norm, const ['للفيلم', 'للانمي', 'للمسلسل', 'للعمل']);
    if (!cinemaWord && !pronoun) return null;

    // ضمير/اسم عام مع عمل معروف في السياق: صورة ذلك العمل بعينه.
    final lastWork = _lastCinemaWork;
    final titlePhrase = phrase
        .replaceAll(
            RegExp(r'\b(فيلم|فلم|مسلسل|انمي|كرتون|دراما|حلقه|موسم)\b'), ' ')
        .replaceAll(RegExp(r'^(ل|عن)\s+'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (lastWork != null &&
        (pronoun ||
            _isGenericWorkTitle(titlePhrase) ||
            _matchesLastWorkQuery(titlePhrase))) {
      return _cardReply(_workCard(lastWork), subject: _workSubject(lastWork));
    }
    if (!cinemaWord || _isGenericWorkTitle(titlePhrase)) return null;

    // اسم صريح: بحث متحقق، وبطاقة من بيانات العمل الحقيقية.
    final request =
        _cinemaFinder.parse(phrase) ?? CinemaRequest(title: titlePhrase);
    final result = await _cinemaFinder.find(request);
    final work = result.work;
    if (work == null) {
      return AssistantReply(
        text: result.brokenTitle != null
            ? 'وجدت «${result.brokenTitle}» في التطبيق لكن مصدره لم '
                'يعمل عند فحصه الآن، فلن أصمم بطاقة لعمل آخر بدلاً عنه.'
            : 'بحثت في سينما التطبيق عن «$titlePhrase» ولم أجده حالياً، '
                'فلن أصمم بطاقة بعنوان طلبك بدلاً من عمل حقيقي. '
                'تأكد من الاسم.',
      );
    }
    _lastCinemaWork = work;
    _lastCinemaSeason = result.season;
    _lastCinemaEpisode = result.episode;
    _lastWorkQuery = request.title;
    _lastSubject = _AssistantSubject.work;
    return _cardReply(_workCard(work), subject: _workSubject(work));
  }

  Future<AssistantReply> _channelCardReply(Channel channel) async {
    final works = await _probe(channel.streamUrl);
    final where = channel.transponderId == BeinSportsChannels.transponderId
        ? 'رياضة ← البث المباشر ← beIN SPORTS'
        : 'رياضة ← البث المباشر';
    return _cardReply(
      AssistantImageCardData(
        kind: AssistantImageKind.channel,
        title: channel.name,
        subtitle: where,
        detailLines: <String>[
          works
              ? 'حالة البث: يعمل — تم التحقق الآن'
              : 'حالة البث: لم يستجب عند الفحص الآن',
        ],
        logoUrl: channel.logoUrl,
        honestLabel: _localCardLabel,
      ),
      subject: 'بطاقة قناة ${channel.name} الرياضية في تطبيق Aram TV',
    );
  }

  Future<AssistantReply?> _channelImageReply(String norm, String phrase) async {
    if ((_containsAny(norm, const ['للقناه']) ||
            _hasWord(norm, const ['لها'])) &&
        _lastSubject == _AssistantSubject.channel &&
        _lastChannel != null) {
      return _channelCardReply(_lastChannel!);
    }
    final query = _extractChannelQuery(phrase);
    if (query.isEmpty) return null;
    final best = _bestChannelMatch(query, _channelCatalog());
    if (best == null) return null;
    // بلا كلمة قناة ولا اسم مميز لا نخطف موضوعاً حراً («ملعب كرة قدم»).
    if (!norm.contains('قناه') &&
        _searchNorm(query) != _searchNorm(best.channel.name)) {
      return null;
    }
    _lastChannel = best.channel;
    _lastSubject = _AssistantSubject.channel;
    return _channelCardReply(best.channel);
  }

  /// بطاقة مباراة فريق قادمة من جدول التطبيق، أو صدق بغيابها.
  Future<AssistantImageCardData> _matchCard(AssistantTeam team) async {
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
        _lastMatchLabel = '${m.homeTeam} × ${m.awayTeam}';
        _lastSubject = _AssistantSubject.match;
        return AssistantImageCardData(
          kind: AssistantImageKind.match,
          title: '${m.homeTeam} × ${m.awayTeam}',
          subtitle: m.league.isEmpty ? 'مباراة قادمة' : m.league,
          detailLines: <String>[
            _whenLabel(m.kickoffUtc),
            if (m.scoreText != null) 'النتيجة الحالية: ${m.scoreText}',
            if (m.tvChannels.isNotEmpty)
              'القناة الناقلة بحسب الجدول: ${m.tvChannels.first}',
            'المصدر: جدول مباريات التطبيق',
          ],
          honestLabel: _localCardLabel,
        );
      }
    } catch (_) {
      // نسقط لبطاقة الفريق الصادقة أدناه.
    }
    return AssistantImageCardData(
      kind: AssistantImageKind.match,
      title: team.arabicName,
      subtitle: 'لا مباراة قادمة مسجلة في جدول التطبيق حالياً',
      honestLabel: _localCardLabel,
    );
  }

  /// إرفاق البطاقة، مع توليد Gemini عند دعمه فعلاً بوصف الموضوع
  /// المحلول ([subject]) — لا بنسخ نص رسالة المستخدم — ودون أي نص
  /// مكتوب داخل الصورة المولّدة؛ البيانات الحقيقية على البطاقة نفسها.
  Future<AssistantReply> _cardReply(
    AssistantImageCardData card, {
    required String subject,
  }) async {
    var finalCard = card;
    var generated = false;
    if (_pool.hasKeys) {
      final bytes = await _pool.generateImage(
        'Luxurious dark-gold cinematic artwork for a premium TV app. '
        'Subject to depict: $subject. '
        'Depict that subject itself, not any written request. '
        'Elegant deep black and gold aesthetic, no text, no letters, '
        'no numbers, no logos, no watermarks.',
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
          honestLabel: 'صورة مولّدة بـ Gemini عن «${card.title}» '
              '— ليست لقطة شاشة، وبيانات البطاقة من التطبيق',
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
              'صممت لك بطاقة صورة من بيانات «${card.title}» الحقيقية 👇 '
                  'اضغطها للتكبير أو شاركها للحفظ.',
              'هذه بطاقة «${card.title}» ببياناتها الحقيقية من التطبيق 👇',
            ]),
      imagePrompt: subject,
      imageCard: finalCard,
    );
  }
}
