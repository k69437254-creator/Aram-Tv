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
    'رشح',
    'اقترح',
    'انصحني',
    'ارسل',
    'ابعث',
    'جيب',
    'غيره',
    'غيرها',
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
    if (_containsAny(
        norm, const ['صوره', 'ارسم', 'بوستر', 'ملصق', 'صمم لي', 'بطاقه'])) {
      return null;
    }

    // «غيره/واحد ثاني» بعد ترشيح: ترشيح جديد بنفس القسم والنوع،
    // دون تكرار ما رشحناه قبل.
    if (_lastRecommendCategory != null &&
        _containsAny(norm, const [
          'غيره',
          'غيرها',
          'واحد ثاني',
          'وحده ثانيه',
          'رشح ثاني',
          'بدله',
          'بدلها',
          'ما عجبني',
          'مو عاجبني',
        ])) {
      return _recommendReply(norm, again: true);
    }

    // شرح قصة عمل: صريحاً أو بضمير أو باسم عام («الأنمي»).
    // «ما قصة هذا التطبيق» سؤال عن التطبيق، لا عن عمل سينمائي.
    if (_containsAny(norm, AssistantIntentClassifier.storySignals) &&
        !(norm.contains('التطبيق') &&
            !_containsAny(norm, const ['فيلم', 'مسلسل', 'انمي', 'كرتون']))) {
      return _workStoryReply(q, norm);
    }

    // «خبر ثاني/غيره» بعد بطاقة خبر: البديل التالي المحفوظ نفسه.
    if (_lastSubject == _AssistantSubject.news &&
        _lastNewsAlternatives.isNotEmpty &&
        _containsAny(norm, const [
          'خبر ثاني',
          'خبر اخر',
          'خبر آخر',
          'غيره',
          'غيرها',
          'واحد ثاني',
          'التالي',
        ])) {
      final next = _lastNewsAlternatives.first;
      final rest = _lastNewsAlternatives.skip(1).toList(growable: false);
      _lastNewsItem = next;
      _lastNewsAlternatives = rest;
      return AssistantReply(
        text: 'هذا خبر ثاني قريب من موضوعنا 👇'
            '${rest.isEmpty ? '' : '\nوبعده ${rest.length} خبر ثاني؛ گول «خبر ثاني» مرة ثانية.'}',
        newsCard: AssistantNewsCardData(
          item: next,
          exactMatch: false,
          matchNote: 'خبر قريب من موضوعنا السابق',
        ),
        actions: <AssistantAction>[
          AssistantAction(label: 'قراءة الخبر داخل التطبيق', newsItem: next),
        ],
      );
    }

    // تصحيح صريح («لا أقصد برشلونة»): الفريق الجديد يلغي السابق
    // ويُعاد تنفيذ آخر قصد رياضي عليه، لا جواب عن الفريق الخطأ.
    final correctedTeam = _classifier.findTeam(norm);
    if (correctedTeam != null &&
        correctedTeam != _lastTeam &&
        _containsAny(norm, const [
          'لا اقصد',
          'اقصد',
          'مو هذا',
          'ليس هذا',
          'بدل ذلك',
          'غير الفريق',
        ])) {
      _lastTeam = correctedTeam;
      final result = AssistantIntentResult(
          intent: _lastIntent ?? AssistantIntent.chat,
          team: correctedTeam,
          player: _lastPlayer);
      switch (_lastIntent) {
        case AssistantIntent.matchResult:
          return _resultReply(result, norm);
        case AssistantIntent.statistics:
          return _statisticsReply(result, norm);
        case AssistantIntent.nextMatch:
          return _matchChannelReply(correctedTeam, norm);
        case AssistantIntent.news:
          return _newsReply(result, norm);
        default:
          return AssistantReply(
            text: 'تمام، صحّحتها: قصدك ${correctedTeam.arabicName}. '
                'شنو تريد عنه: آخر نتيجة، مباراته القادمة وقناتها، '
                'ترتيبه، لو آخر أخباره؟',
          );
      }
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
                  'بس المصدر ما ذكر مسجلي الأهداف عندي هسه، '
                  'فما راح أخترع أسماء.'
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
            text: 'اسمها «${work.displayTitle}» — العمل اللي لكيته لك '
                'قبل شوية بالسينما.');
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
      newsCard: AssistantNewsCardData(item: news, exactMatch: true),
      actions: <AssistantAction>[
        AssistantAction(label: 'قراءة الخبر داخل التطبيق', newsItem: news),
      ],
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
          'عن يا عمل تريد القصة؟ اكتب اسمه — فيلم أو مسلسل أو أنمي — '
              'وراح أشرح قصته من بياناته بالتطبيق.',
          'بعدنا ما ذكرنا عملاً بكلامنا. گول لي اسم العمل وأشرح قصته.',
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
        text: 'لكيت «${result.brokenTitle}» بالتطبيق بس مصدر تشغيله '
            'ما اشتغل من فحصته هسه، فما راح أشرح قصة عمل ثاني بداله. '
            'جرّب لاحقاً أو اطلب عملاً ثانياً.',
      );
    }
    return AssistantReply(
      text: 'دوّرت بسينما التطبيق عن «$phrase» وما لكيته هسه، '
          'فما راح أشرح قصة عمل مختلف. تأكد من الاسم أو جرّب صيغة ثانية.',
    );
  }

  /// هل رد Gemini اعتراف بعدم المعرفة اليقينية؟ عندها لا يُعرض
  /// كشرح/نبذة أبداً — الصدق بدل اختلاق قصة لعمل آخر.
  bool _geminiUnsure(String text) =>
      _containsAny(_normalize(text.toLowerCase()), const [
        'لا اعرف',
        'ما اعرف',
        'مو متاكد',
        'غير متاكد',
        'لست متاكد',
        'لا املك معلومات',
        'ما عندي معلومات',
      ]);

  /// بطاقة عرض عمل: نبذتها من وصف المكتبة أولاً، وإن غاب الوصف
  /// فمن Gemini عن هذا العمل بعينه (للعمل الرئيسي فقط عند
  /// [allowGemini]، حتى لا تستهلك البدائل الحصة)، وإلا نبذة فارغة
  /// تعلن البطاقة غيابها بصدق. لا نبذة مختلقة أبداً.
  Future<AssistantWorkCardData> _workCardData(
    CinemaWork work, {
    required String badge,
    int? season,
    int? episode,
    bool isAlternative = false,
    bool allowGemini = true,
    String? synopsisOverride,
    AssistantSynopsisSource? synopsisSourceOverride,
  }) async {
    var synopsis = synopsisOverride ?? assistantWorkSynopsis(work.description);
    var source = synopsisSourceOverride ??
        (synopsis.isEmpty
            ? AssistantSynopsisSource.unavailable
            : AssistantSynopsisSource.library);
    if (synopsis.isEmpty && allowGemini && _pool.hasKeys) {
      final cacheKey =
          '${work.category.name}|${work.displayTitle}|${work.year ?? ''}';
      final cached = _synopsisCache[cacheKey];
      if (cached != null) {
        synopsis = cached;
        source = AssistantSynopsisSource.gemini;
      } else {
        try {
          final text = _sanitize(await _pool
              .generateText(
                'اكتب نبذة قصيرة جداً (جملتان بالكثير) وباللهجة '
                'العراقية فقط عن العمل «${work.displayTitle}» '
                '(${work.category.labelAr}'
                '${work.year == null ? '' : '، ${work.year}'}'
                '${work.genres.isEmpty ? '' : '، ${work.genres.join('، ')}'}) '
                'تشرح فكرته الأساسية فقط دون ما تحرق النهاية أو أي '
                'مفاجأة، ودون اختراع تقييم أو سنة أو أبطال. إذا ما '
                'تعرف هذا العمل بيقين گول بالضبط: ما أعرف هذا العمل '
                'بيقين — ولا تخترع نبذة لعمل ثاني.',
              )
              .timeout(const Duration(seconds: 8)));
          if (text.isNotEmpty && !_geminiUnsure(text)) {
            synopsis = assistantWorkSynopsis(text);
            if (synopsis.isNotEmpty) {
              if (_synopsisCache.length >= 24) _synopsisCache.clear();
              _synopsisCache[cacheKey] = synopsis;
              source = AssistantSynopsisSource.gemini;
            }
          }
        } catch (_) {
          // غياب النبذة يُعلن على البطاقة بصدق أدناه.
        }
      }
    }
    return AssistantWorkCardData(
      work: work,
      badge: badge,
      synopsis: synopsis,
      synopsisSource: source,
      season: season,
      episode: episode,
      isAlternative: isAlternative,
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
      // شرح القصة من بيانات العمل، مع حذف جمل الحرق الصريحة
      // (النهاية/الموت/المفاجأة) حتى عند طلب القصة نفسها.
      final excerpt = assistantWorkSynopsis(description, maxChars: 800);
      if (excerpt.isNotEmpty) {
        return AssistantReply(
          text: 'قصة «${work.displayTitle}» ($meta):\n$excerpt',
          actions: <AssistantAction>[action],
          workCards: <AssistantWorkCardData>[
            await _workCardData(
              work,
              badge: 'قصة العمل',
              season: _lastCinemaSeason,
              episode: _lastCinemaEpisode,
              allowGemini: false,
            ),
          ],
        );
      }
    }
    // لا ملخص ببيانات التطبيق: بحث إنترنت مُسند أولاً (تحقق متقاطع
    // ومصادر)، فلا تُقدَّم ذاكرة النموذج نبذة مؤكدة.
    final groundedStory = await _internetSearchReply(
      cacheKey: 'story|${work.displayTitle}|${work.year ?? ''}',
      query: 'نبذة قصة العمل «${work.displayTitle}» '
          '(${work.category.labelAr}'
          '${work.year == null ? '' : '، ${work.year}'}) '
          'بفقرة أو فقرتين دون حرق النهاية، بتحقق من مصادر موثوقة.',
      intro: 'قصة «${work.displayTitle}» ($meta) — ما لكيت ملخصها '
          'ببيانات التطبيق، فتفقّدت الإنترنت بنفسي:',
    );
    if (groundedStory != null) {
      return AssistantReply(
        text: groundedStory.text,
        actions: <AssistantAction>[action],
        workCards: <AssistantWorkCardData>[
          await _workCardData(
            work,
            badge: 'قصة العمل',
            season: _lastCinemaSeason,
            episode: _lastCinemaEpisode,
            allowGemini: false,
          ),
        ],
      );
    }
    if (_pool.hasKeys) {
      try {
        final text = _sanitize(await _pool
            .generateText(
              'اشرح باختصار وباللهجة العراقية فقط (بلا فصحى ثقيلة '
              'وبلا كلمات شامية أو مصرية) قصة العمل «${work.displayTitle}» '
              '(${work.category.labelAr}'
              '${work.year == null ? '' : '، ${work.year}'}) '
              'دون ما تحرق النهاية أو أي مفاجأة، بفقرة أو فقرتين، '
              'ودون اختراع تقييم أو سنة أو أبطال. إذا ما تعرف العمل '
              'بيقين گول بالضبط: ما أعرف هذا العمل بيقين — ولا '
              'تخترع قصة لعمل ثاني.',
            )
            .timeout(const Duration(seconds: 10)));
        if (text.isNotEmpty && !_geminiUnsure(text)) {
          return AssistantReply(
            text: 'قصة «${work.displayTitle}» ($meta):\n$text',
            actions: <AssistantAction>[action],
            workCards: <AssistantWorkCardData>[
              await _workCardData(
                work,
                badge: 'قصة العمل',
                season: _lastCinemaSeason,
                episode: _lastCinemaEpisode,
                allowGemini: false,
                synopsisOverride: assistantWorkSynopsis(text),
                synopsisSourceOverride: AssistantSynopsisSource.gemini,
              ),
            ],
          );
        }
      } catch (_) {
        // السقوط للصدق المحلي أدناه.
      }
    }
    return AssistantReply(
      text: 'العمل اللي تقصده هو «${work.displayTitle}» ($meta)، وهو '
          'موجود بالتطبيق وتحققت من مصدره، بس بياناته عندي ما بيها '
          'ملخص قصة هسه فما راح أخترع لك واحداً. افتحه من الزر وراح تلكى '
          'تفاصيله بصفحة العمل.',
      actions: <AssistantAction>[action],
      workCards: <AssistantWorkCardData>[
        await _workCardData(
          work,
          badge: 'قصة العمل',
          season: _lastCinemaSeason,
          episode: _lastCinemaEpisode,
          allowGemini: false,
        ),
      ],
    );
  }

  // ------------------------------------------------------------------
  // الترشيح: من مكتبة التطبيق فعلاً وبرابط متحقق منه، لا من ذاكرة.
  // ------------------------------------------------------------------

  /// نوع/مزاج مذكور في الطلب ← مصطلحات تصنيف تُطابق بيانات العمل.
  ({List<String> terms, String label})? _genreFromNorm(String norm) {
    const genres = <(List<String>, List<String>, String)>[
      (['اكشن', 'حماسي', 'قتال', 'ضرب'], ['action', 'اكشن', 'حركة'], 'أكشن'),
      (
        ['كوميدي', 'كوميديا', 'يضحك', 'ضحك', 'خفيف'],
        ['comedy', 'كوميديا', 'كوميدي'],
        'كوميدي'
      ),
      (['رعب', 'يخوف', 'مخيف', 'مرعب'], ['horror', 'رعب'], 'رعب'),
      (['رومانسي', 'غرامي', 'قصه حب'], ['romance', 'رومانسي'], 'رومانسي'),
      (
        ['خيال علمي', 'فضاء'],
        ['science fiction', 'sci-fi', 'خيال علمي'],
        'خيال علمي'
      ),
      (['مغامرات', 'مغامره'], ['adventure', 'مغامرات'], 'مغامرات'),
      (['جريمه', 'عصابات', 'مافيا'], ['crime', 'جريمة'], 'جريمة'),
      (
        ['غموض', 'تشويق', 'اثاره', 'غامض'],
        ['thriller', 'mystery', 'غموض', 'إثارة'],
        'غموض وتشويق'
      ),
      (['عائلي', 'اطفال'], ['family', 'عائلي'], 'عائلي'),
      (
        ['تاريخي', 'حربي', 'حرب'],
        ['history', 'war', 'تاريخي', 'حربي'],
        'تاريخي'
      ),
      (['فانتازيا', 'خيالي', 'سحر'], ['fantasy', 'فانتازيا'], 'فانتازيا'),
      (['حزين', 'يبكي', 'مؤثر', 'دراما'], ['drama', 'دراما'], 'دراما'),
    ];
    for (final (signals, terms, label) in genres) {
      if (_containsAny(norm, signals)) return (terms: terms, label: label);
    }
    return null;
  }

  CinemaCategory _recommendCategory(String norm, {bool again = false}) {
    if (_containsAny(norm, const ['انمي', 'anime'])) {
      return CinemaCategory.anime;
    }
    if (_containsAny(norm, const ['كرتون', 'cartoon'])) {
      return CinemaCategory.cartoon;
    }
    if (_containsAny(norm, const ['دراما اسيويه', 'اسيوي'])) {
      return CinemaCategory.asianDrama;
    }
    if (_containsAny(norm, const ['مسلسل', 'series'])) {
      return CinemaCategory.series;
    }
    if (_containsAny(norm, const ['فيلم', 'فلم', 'movie', 'film'])) {
      return CinemaCategory.movie;
    }
    if (again && _lastRecommendCategory != null) {
      return _lastRecommendCategory!;
    }
    return CinemaCategory.movie;
  }

  String _categorySingular(CinemaCategory category) => switch (category) {
        CinemaCategory.movie => 'فيلم',
        CinemaCategory.series => 'مسلسل',
        CinemaCategory.anime => 'أنمي',
        CinemaCategory.cartoon => 'كرتون',
        CinemaCategory.asianDrama => 'دراما آسيوية',
      };

  /// «رشح لي فلم أكشن»: عمل موجود بالمكتبة، رابطه اشتغل عند فحصه
  /// هسه، وزر فتحه وسبب ترشيح قصير من بياناته الحقيقية.
  Future<AssistantReply> _recommendReply(String norm,
      {bool again = false}) async {
    final category = _recommendCategory(norm, again: again);
    final genre = _genreFromNorm(norm);
    final genreTerms =
        genre?.terms ?? (again ? _lastRecommendGenreTerms : const <String>[]);
    final genreLabel =
        genre?.label ?? (again ? _lastRecommendGenreLabel : null);
    final result = await _cinemaFinder.recommend(
      category: category,
      genreTerms: genreTerms,
      excludeTitles: <String>{
        ..._recommendedTitles,
        if (_lastCinemaWork != null) _lastCinemaWork!.displayTitle,
      },
    );
    final work = result.work;
    if (work == null) {
      if (result.genreUnavailable && genreLabel != null) {
        return AssistantReply(
          text: _pick('recommendGenreMiss', <String>[
            'دوّرت بمكتبة التطبيق عن ${_categorySingular(category)} '
                '$genreLabel رابطه شغال، وما لكيت واحداً أگدر أأكد '
                'تصنيفه ورابطه هسه، فما راح أرشح لك شيئاً من خارج '
                'المكتبة ولا رابطاً ميتاً. تريد أرشح لك أي '
                '${_categorySingular(category)} متوفر، لو نوع ثاني؟',
            'بصراحة: ما ظهر عندي ${_categorySingular(category)} '
                '$genreLabel مؤكد التصنيف والرابط بالمكتبة هاللحظة. '
                'گول لي نوع ثاني، أو أرشح لك من المتوفر فعلاً.',
          ]),
        );
      }
      return AssistantReply(
        text: _pick('recommendMiss', <String>[
          'دوّرت بمكتبة التطبيق هسه وما لكيت ${_categorySingular(category)} '
              'رابطه شغال أگدر أرشحه لك بثقة، فما راح أخترع اسماً من '
              'عندي. جرّب بعد شوية، أو گول لي قسم ثاني.',
          'هاللحظة ما گدرت أتحقق من رابط أي ${_categorySingular(category)} '
              'بالمكتبة، والترشيح عندي لازم يكون متوفراً وشغالاً فعلاً. '
              'أعد الطلب بعد قليل.',
        ]),
      );
    }
    _recommendedTitles.add(work.displayTitle);
    _lastRecommendCategory = category;
    _lastRecommendGenreTerms = genreTerms;
    _lastRecommendGenreLabel = genreLabel;
    _lastCinemaWork = work;
    _lastCinemaSeason = null;
    _lastCinemaEpisode = null;
    _lastWorkQuery = work.displayTitle;
    _lastChannel = null;
    _lastSubject = _AssistantSubject.work;
    final reasonParts = <String>[
      if (genreLabel != null) 'تصنيفه $genreLabel مثل ما طلبت',
      if (work.genres.isNotEmpty && genreLabel == null)
        'من نوع ${work.genres.take(2).join(' و')}',
      if (work.rating != null)
        'تقييمه ${work.rating!.toStringAsFixed(1)} بالمكتبة',
      if (work.year != null) 'من سنة ${work.year}',
    ];
    final reason = reasonParts.isEmpty
        ? 'موجود بمكتبة التطبيق ورابطه شغال'
        : reasonParts.join('، ');
    return AssistantReply(
      text: _pick('recommendFound', <String>[
        'رشحت لك «${work.displayTitle}» — $reason، وتحققت من رابطه '
            'هسه وهو شغال. اضغط الزر وافتحه مباشرة، وإذا ما عجبك گول '
            '«غيره» وأرشح لك واحداً ثانياً.',
        'خوش اختيار أجهزه لك: «${work.displayTitle}» — $reason، '
            'ورابطه متحقق منه وشغال هسه. هذا زر فتحه، و«غيره» تجيب '
            'لك ترشيحاً ثانياً.',
      ]),
      actions: <AssistantAction>[
        AssistantAction(
          label: 'فتح ${work.displayTitle}',
          cinemaWork: work,
        ),
      ],
      workCards: <AssistantWorkCardData>[
        await _workCardData(work, badge: 'ترشيح Aram'),
      ],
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
      'علمني',
      'اشرح لي',
      'اشرحلي',
      'اشرح',
      'كيف',
      'شلون',
      'خطوات',
      'طريقه',
      'طريقة',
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
            'المصدر: ${news.source} بقسم الأخبار',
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

    // 6) صورة ميزة/موضوع في التطبيق بخطواته الحقيقية: صريحاً
    //    («صورة لربط التلفاز») أو بضمير من السياق («كيف اربطه
    //    علمني ارسل صورة» بعد حديث الربط). العنوان هو الموضوع
    //    المحلول وخطواته، لا نص طلب المستخدم أبداً.
    final topic = _topicFromNorm(norm) ??
        ((_hasWord(norm,
                    const ['لها', 'له', 'عليها', 'عليه', 'اربطه', 'اربطها']) ||
                _containsAny(
                    norm, const ['علمني', 'شلون اسويها', 'كيف اسويها']))
            ? _lastAppTopic
            : null);
    final topicCard = _topicCard(topic);
    if (topicCard != null) {
      _lastAppTopic = topic;
      _lastSubject = _AssistantSubject.appTopic;
      return _cardReply(
        topicCard,
        subject: 'بطاقة شرح ${topicCard.title} في تطبيق Aram TV: '
            '${topicCard.detailLines.join('؛ ')}',
      );
    }

    // 7) صورة قسم من أقسام التطبيق.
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

    // 8) موضوع عن التطبيق بوصفه («ملعب كرة قدم»، «شعار التطبيق»):
    //    عنوان البطاقة هو الموضوع المحلول مع محتوى حقيقي عن التطبيق،
    //    لا «ارسم صورة ملعب كرة قدم». وضمير وحده بلا سياق يُسأل عنه.
    final subject = phrase
        .replaceAll(RegExp(r'^(ل|عن|في)\s+'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (subject.isEmpty ||
        _hasWord(subject, const ['لها', 'له', 'عليها', 'عليه']) &&
            subject.split(' ').length <= 2) {
      final contextCard = await _contextSubjectCard();
      if (contextCard != null) return contextCard;
      return AssistantReply(
        text: _pick('imageWhich', const <String>[
          'صورة لشنو بالضبط؟ گول لي الموضوع — نتيجة فريق، قناة، '
              'فيلم، أو ميزة بالتطبيق مثل ربط التلفاز — وأصممها لك '
              'من بياناته الحقيقية.',
          'حدّد لي موضوع الصورة وأجهزها هسه: نتيجة؟ قناة؟ عمل؟ '
              'لو خطوات ميزة بالتطبيق؟',
        ]),
      );
    }

    // موضوع يخص التطبيق وأقسامه ورياضته وسينماه: بطاقة غنية حقيقية.
    if (_isAppImageSubject(subject)) {
      return _cardReply(
        AssistantImageCardData(
          kind: AssistantImageKind.generic,
          title: subject,
          subtitle: 'Aram TV',
          detailLines: _appSubjectDetailLines(subject),
          honestLabel: _localCardLabel,
        ),
        subject: 'بطاقة $subject في تطبيق Aram TV للرياضة والسينما',
      );
    }

    // عنوان عمل بلا كلمة فيلم/مسلسل («صورة افتار»): إن كان بالمكتبة
    // فعلاً ورابطه شغال فهو عن التطبيق وبطاقته من بياناته.
    if (subject.split(' ').length <= 5) {
      final result = await _cinemaFinder.find(CinemaRequest(title: subject));
      final work = result.work;
      if (work != null) {
        _lastCinemaWork = work;
        _lastWorkQuery = subject;
        _lastSubject = _AssistantSubject.work;
        return _cardReply(_workCard(work), subject: _workSubject(work));
      }
    }

    // خارج التطبيق: رفض لطيف بالعراقية وبديل عن التطبيق، بلا بطاقة
    // مكتوب عليها نص الطلب وبلا توليد يستهلك الحصة.
    return AssistantReply(
      text: _pick('imageOutsideApp', <String>[
        'هاي الصورة خارج التطبيق، وأنا أصمم بس صوراً عن Aram TV حتى '
            'تطلع حقيقية ومفيدة إلك. تريد بدلها بطاقة خطوات ربط '
            'التلفاز، لو نتيجة فريقك، لو قسم من أقسام التطبيق؟ گول '
            'لي وأصممها هسه.',
        'ما أگدر أصمم «$subject» لأنها مو عن التطبيق، وشغلي هنا '
            'صور Aram TV الحقيقية: نتيجة، قناة، فيلم من المكتبة، أو '
            'شرح ميزة مثل التفعيل وربط التلفاز. اختر وحدة وأجهزها لك.',
      ]),
    );
  }

  /// هل الموضوع الحر يخص التطبيق فعلاً (أقسامه/رياضته/سينماه/ميزاته)؟
  bool _isAppImageSubject(String subject) => _containsAny(subject, const [
        'تطبيق',
        'ارام',
        'aram',
        'ملعب',
        'كره قدم',
        'كرة قدم',
        'مباراه',
        'رياضه',
        'قناه',
        'قنوات',
        'بث',
        'سينما',
        'فيلم',
        'فلم',
        'مسلسل',
        'انمي',
        'كرتون',
        'جدول',
        'اخبار',
        'اعدادات',
        'تلفاز',
        'تلفزيون',
        'ريموت',
        'شعار',
        'واجهه',
        'مساعد',
        'مشغل',
        'تنزيل',
        'تفعيل',
        'اشتراك',
        'مفضله',
        'تعليق',
        'استوديو',
        'اعلانات',
        'شاشه',
        'هاتف',
      ]);

  List<String> _appSubjectDetailLines(String subject) {
    if (_containsAny(subject, const ['ملعب', 'كره', 'مباراه', 'رياضه'])) {
      return const <String>[
        'قسم رياضة: البث المباشر وجدول المباريات والأخبار',
        'اسألني عن فريقك وأجيب لك مباراته القادمة وقناتها الناقلة',
        'ونتائج المباريات ومسجليها من جدول التطبيق',
      ];
    }
    if (_containsAny(
        subject, const ['سينما', 'فيلم', 'فلم', 'مسلسل', 'انمي', 'كرتون'])) {
      return const <String>[
        'قسم السينما: أفلام ومسلسلات وأنمي وكرتون ودراما آسيوية',
        'اختيار الموسم والحلقة قبل التشغيل، ومفضلة وتنزيلات',
        'گول لي اسم عمل وأتحقق من رابطه وأفتحه لك',
      ];
    }
    return const <String>[
      'Aram TV: رياضة وسينما ومساعد بمكان واحد',
      'رياضة: بث مباشر وجدول مباريات وأخبار كرة قدم عربية',
      'سينما: أفلام ومسلسلات وأنمي بتنزيلات ومفضلة',
      'والمساعد أنا: أوصلك لأي قناة أو مباراة أو فيلم',
    ];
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
      case _AssistantSubject.appTopic:
        final card = _topicCard(_lastAppTopic);
        if (card != null) {
          return _cardReply(card,
              subject: 'بطاقة شرح ${card.title} في تطبيق Aram TV: '
                  '${card.detailLines.join('؛ ')}');
        }
        return null;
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
          text: 'دوّرت بجدول مباريات التطبيق وبكل بطولاته عن نتيجة '
              '${explicitTeam.arabicName} لليوم وأمس وما لكيت مباراة '
              'مسجلة، فما راح أصمم بطاقة نتيجة بأرقام مخترعة. '
              'اسألني عن مباراته القادمة إذا تريد بطاقتها.',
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
            'نتيجة أي فريق؟ بعدنا ما حچينا عن نتيجة بكلامنا. گول لي '
                'اسم الفريق وراح أجيب نتيجته المؤكدة وأصمم بطاقتها.',
            'أي نتيجة تقصد؟ اذكر الفريق وراح أتحقق من نتيجته أولاً وبعدين '
                'أصمم لك بطاقتها الحقيقية هسه.',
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
        ? 'مباشرة هسه${fact.clockLabel == null || fact.clockLabel!.isEmpty ? '' : ' (${fact.clockLabel})'}'
        : fact.state == 'finished'
            ? 'انتهت المباراة'
            : 'بعدها ما بدت';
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
              ? 'المسجلون: مو مذكورين بالمصدر هسه'
              : 'المسجلون: ${fact.scorers.join('، ')}',
        if (!fact.hasScore) _whenLabel(fact.kickoffUtc),
        if (fact.conflictNote != null) fact.conflictNote!,
        'المصدر: ${fact.sourceLabel}، انجلبت '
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
          'مصدر التشغيل: شغال — تم التحقق منه بالتطبيق',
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
            ? 'لكيت «${result.brokenTitle}» بالتطبيق بس مصدره ما '
                'اشتغل من فحصته هسه، فما راح أصمم بطاقة لعمل ثاني بداله.'
            : 'دوّرت بسينما التطبيق عن «$titlePhrase» وما لكيته هسه، '
                'فما راح أصمم بطاقة بعنوان طلبك بدل عمل حقيقي. '
                'تأكد من الاسم وجرّب مرة ثانية.',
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
              ? 'حالة البث: شغال — تم التحقق الآن'
              : 'حالة البث: لم يستجب من فحصته هسه',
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
            if (m.scoreText != null) 'النتيجة هسه: ${m.scoreText}',
            if (m.tvChannels.isNotEmpty)
              'القناة الناقلة حسب الجدول: ${m.tvChannels.first}',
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
      subtitle: 'ماكو مباراة قادمة مسجلة بجدول التطبيق هسه',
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
      // كاش صورة حسب الموضوع المحلول: نفس البطاقة لا تستهلك الحصة مرتين.
      final cached = _imageCache[subject];
      final bytes = cached ??
          await _pool.generateImage(
            'Luxurious dark-gold cinematic artwork for a premium TV app. '
            'Subject to depict: $subject. '
            'Depict that subject itself, not any written request. '
            'Elegant deep black and gold aesthetic, no text, no letters, '
            'no numbers, no logos, no watermarks.',
          );
      if (cached == null && bytes != null && bytes.isNotEmpty) {
        if (_imageCache.length >= 12) _imageCache.clear();
        _imageCache[subject] = bytes;
      }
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
                  'اضغطها للتكبير، ومن زر المشاركة تگدر تحفظها.',
              'هاي صورة مولّدة خصيصاً إلك عن «${card.title}» 👇',
            ])
          : _pick('imageLocal', <String>[
              'صممت لك بطاقة صورة من بيانات «${card.title}» الحقيقية 👇 '
                  'اضغطها للتكبير أو شاركها حتى تحفظها.',
              'هاي بطاقة «${card.title}» ببياناتها الحقيقية من التطبيق 👇',
            ]),
      imagePrompt: subject,
      imageCard: finalCard,
    );
  }
}
