part of 'aram_assistant_service.dart';

/// موجّه مجال الرياضة والسينما والتطبيق.
///
/// الفجوة التي يسدّها: سؤال مجال لا يطابق قصداً صريحاً (نتيجة/
/// ترتيب/خبر/قناة/عمل/ترشيح) كان يسقط لمحادثة Gemini العامة بلا
/// بحث مُسند أو لبديل محلي هروبي — «كم عمر هالاند؟» كانت تُقرأ
/// سؤال خبر، و«منو مخرج فيلم كذا؟» بحثاً عن عمل اسمه «مخرج كذا»،
/// و«منو هداف الدوري؟» و«شنو قانون التسلل؟» محادثة عامة.
///
/// القاعدة هنا: كل سؤال مجال يُربط بمصدره الحقيقي قبل المحادثة
/// العامة — لاعب معروف بأرقامه المفتوحة عبر التحليل القائم،
/// فريق/دوري ببيانات التطبيق الحية (ترتيب/قادمة/أخبار)، عمل
/// سينمائي بمكتبة التطبيق أولاً، وسؤال معرفي/حديث ببحث إنترنت
/// مُسند قائم بصياغة دقيقة. الربط بالتطبيق (قناة/عمل/قسم) يُذكر
/// فقط إن ثبت، ولا أسرار ولا ذكر لمصدر النتائج الداخلي. الكلام
/// الاجتماعي والأسئلة العامة خارج المجال لا تُسرق أبداً: بلا
/// إشارة مجال واضحة أو سياق مجال سابق يعود الموجّه بـnull.
extension _AssistantDomain on AramAssistantService {
  void _rememberDomain(String kind, String label, {String? leagueKey}) {
    _lastDomainKind = kind;
    _lastDomainLabel = label;
    if (leagueKey != null) _lastLeagueKey = leagueKey;
  }

  bool _domainHas(String norm, List<String> signals) =>
      _containsAny(norm, signals);

  /// بحث مُسند قائم أو صدق محدد بالمجال مع بديل داخل التطبيق —
  /// لا هروب عام لسؤال مجال أبداً.
  Future<AssistantReply> _groundedDomain({
    required String norm,
    required String query,
    required String intro,
    required String honest,
    List<AssistantAction> actions = const <AssistantAction>[],
    List<AssistantWorkCardData> workCards = const <AssistantWorkCardData>[],
  }) async {
    final internet = await _internetSearchReply(
      cacheKey: 'domain|$norm',
      query: query,
      intro: intro,
    );
    if (internet != null) {
      return AssistantReply(
        text: internet.text,
        actions: actions,
        workCards: workCards,
      );
    }
    return AssistantReply(
      text: honest,
      actions: actions,
      workCards: workCards,
    );
  }

  Future<AssistantReply?> _domainReply(String q, String norm) async {
    final player = _classifier.findPlayer(norm);
    final team = _classifier.findTeam(norm);
    final leagueKey = _classifier.findLeagueKey(norm);
    final words = norm.split(' ').where((w) => w.isNotEmpty).length;

    // متابعات سياق المجال أولاً: ضميرها يُحل من آخر موضوع حقيقي
    // («وكم سجل؟» بعد لاعب، «ومنو مخرجه؟» بعد عمل).
    final followUp = await _domainFollowUp(q, norm, player, team, leagueKey);
    if (followUp != null) return followUp;

    // أسئلة أقسام/ميزات التطبيق بصياغات جديدة لم تلتقطها معرفة
    // التطبيق القائمة، قبل أي سرقة بقصد قناة/سينما.
    final app = _domainAppReply(norm, player, team);
    if (app != null) return app;

    if (_domainDefersToExisting(norm, player, team)) return null;

    // مقارنة طرفين بصياغة «منو أفضل X لو Y» لم يلتقطها كشف
    // التحليل: أرقام الطرفين من التحليل القائم، لا رأي عام.
    final comparison = await _domainComparison(norm);
    if (comparison != null) return comparison;

    // لاعب معروف + جانب معرفي/رقمي.
    if (player != null) {
      final aspect = _playerAspect(norm);
      if (aspect != null) {
        return _playerDomainReply(q, norm, player, aspect);
      }
      // اسم لاعب داخل سؤال عام بلا جانب: لا سرقة («أحب هالاند»).
      if (!_domainHas(norm, const ['لاعب', 'كره', 'كرة', 'هدف', 'مباراه'])) {
        return null;
      }
    }
    // لاعب غير معروف بالاسم مع كلمة لاعب وجانب واضح.
    final unknownPlayer = _unknownPlayerName(norm);
    if (unknownPlayer != null && _playerAspect(norm) != null) {
      return _groundedDomain(
        norm: norm,
        query: 'جواب دقيق ومحدث عن سؤال المستخدم: «$q». اللاعب '
            'المقصود هو $unknownPlayer حصراً في كرة القدم؛ اذكر '
            'ناديه الحالي والموسم أو التاريخ إن كان الجواب رقمياً '
            'أو متغيراً، بتحقق متقاطع من مصادر رياضية موثوقة.',
        intro: 'تفقّدت الإنترنت بنفسي عن $unknownPlayer:',
        honest: 'دوّرت بالإنترنت عن $unknownPlayer وما ثبت عندي '
            'جواب مؤكد هسه، فما راح أخمّن. إذا تعرف ناديه أو اسمه '
            'الكامل گوله وأعيد البحث، أو اسألني عن آخر أخباره من '
            'أخبار التطبيق.',
      );
    }

    // إحصائيات لاعب عربي غير معروف بالقائمة: بحث مُسند باسمه هو،
    // لا إحصائيات فريق/مباراة ولا لاعب آخر.
    if (player == null && team == null && leagueKey == null) {
      final statsName = _unknownArabicStatsName(norm);
      if (statsName != null) {
        return _groundedDomain(
          norm: norm,
          query: 'ابحث عن إحصائيات اللاعب $statsName هذا الموسم في '
              'كرة القدم: ناديه الحالي، مبارياته وأهدافه وصناعاته '
              'بأرقام مؤكدة مع تحديد النطاق والموسم، بتحقق متقاطع '
              'من مصادر إحصائيات لاعبين موثوقة. اللاعب هو $statsName حصراً.',
          intro: 'تفقّدت الإنترنت بنفسي عن إحصائيات $statsName:',
          honest: 'دوّرت عن إحصائيات $statsName وما ثبتت عندي أرقام '
              'مؤكدة هسه، فما راح أخمّن. إذا تعرف ناديه أو اسمه '
              'الكامل بالإنجليزي گوله وأجيب أرقامه رأساً.',
        );
      }
    }

    // فريق/دوري + جانب معرفي (تشكيلة/مدرب/هداف/متصدر...).
    final teamLeague = await _teamLeagueDomain(q, norm, team, leagueKey);
    if (teamLeague != null) return teamLeague;

    // قوانين ومفاهيم كرة القدم الثابتة: شرح محلي دقيق بلا حصة.
    final rule = _footballRuleReply(norm);
    if (rule != null) return rule;

    // سينما: أفضل أعمال فترة، أعمال ممثل/مخرج، جانب عمل بعينه،
    // مفاهيم سينمائية، ثم سؤال سينمائي عام بموضوع صريح.
    final cinema = await _cinemaDomain(q, norm);
    if (cinema != null) return cinema;

    // رياضة عامة بموضوع صريح أو سياق مباراة: بحث مُسند بصياغة
    // السؤال نفسه، لا محادثة عامة بلا إسناد.
    final sports = await _sportsGenericDomain(q, norm, team, leagueKey);
    if (sports != null) return sports;

    // سؤال صريح عن التطبيق لم تلتقطه الأنماط: نظرة الكتالوج.
    if (_domainHas(norm, const ['التطبيق', 'بالبرنامج', 'هذا البرنامج']) &&
        _domainHas(norm, const [
          'شنو',
          'شلون',
          'كيف',
          'ليش',
          'وين',
          'اين',
          'اكو',
          'يوجد',
          'هل',
          'ممكن',
          'اقدر',
        ]) &&
        words <= 14) {
      return _appOverviewReply(norm);
    }
    return null;
  }

  /// أقصد صريحة تملكها المسارات القائمة؛ الموجّه لا يسرقها.
  /// جوانب المجال (هداف/تشكيلة/مخرج/عمر لاعب) ليست منها.
  bool _domainDefersToExisting(
      String norm, AssistantPlayer? player, AssistantTeam? team) {
    if (_domainHas(norm, const [
      'صوره',
      'ارسم',
      'بوستر',
      'ملصق',
      'خلفيه',
      'image',
      'poster',
    ])) {
      return true;
    }
    if (_domainHas(norm, AssistantIntentClassifier.storySignals)) {
      return true;
    }
    // ترشيح صريح من المكتبة.
    if (_domainHas(norm, AssistantIntentClassifier.recommendSignals) &&
        _domainHas(norm, const [
          'رشح',
          'ترشيح',
          'اقترح',
          'انصحني',
          'اشاهد',
          'اتفرج',
          'اشوف',
          'recommend',
          'suggest',
          'watch',
        ])) {
      return true;
    }
    // خبر صريح عن نادٍ/لاعب. جانب معرفي صريح (عمر/راتب/عقد
    // لاعب، غيابات فريق) يبقى للموجّه ما لم تُذكر كلمة خبر/
    // انتقال/إصابة نفسها.
    final knowledgeAspect = (player != null && _playerAspect(norm) != null) ||
        (team != null && _teamAspect(norm) != null);
    if ((team != null || player != null) &&
        (_domainHas(norm, const ['خبر', 'اخبار', 'news']) ||
            (!knowledgeAspect &&
                _domainHas(
                    norm, AssistantIntentClassifier.newsTopicSignals)))) {
      return true;
    }
    // نتيجة/ترتيب/قادمة صريحة لفريق، عدا جوانب المجال.
    final domainAspect = _domainHas(norm, const [
      'تشكيله',
      'تشكيلت',
      'كلاسيكو',
      'ديربي',
      'هداف',
      'مدرب',
      'متصدر',
      'ملعب',
      'القاب',
      'بطولات الفريق',
      'تاسس',
    ]);
    if (team != null && !domainAspect) {
      if (_domainHas(norm, const [
        'نتيجه',
        'كم انتهت',
        'من فاز',
        'منو فاز',
        'السكور',
        'ترتيب',
        'مركز',
        'نقاط',
        'القادمه',
        'متى يلعب',
        'متى تلعب',
        'شوكت يلعب',
        'موعد مباراه',
        'score',
        'standings',
      ])) {
        return true;
      }
    }
    // بحث قناة باسمها.
    if (_domainHas(norm, const ['قناه', 'channel']) &&
        _domainHas(norm, const [
          'ابحث',
          'دور',
          'افتح',
          'شغل',
          'وين',
          'اين',
          'bein',
          'بين سبورت',
          'shahid',
          'search',
          'open',
        ])) {
      return true;
    }
    // طلب عمل بعينه بلا جانب معرفي: بحث المكتبة القائم.
    if (_domainHas(norm, const [
          'فيلم',
          'فلم',
          'مسلسل',
          'انمي',
          'كرتون',
          'movie',
          'series',
          'anime',
        ]) &&
        _cinemaAspect(norm) == null &&
        _domainHas(norm, const [
          'اريد',
          'افتح',
          'شغل',
          'ابحث',
          'دور',
          'وين',
          'اين',
          'عندكم',
          'جيب',
          'ارسل',
          'open',
          'find',
          'watch',
        ])) {
      return true;
    }
    return false;
  }

  // ------------------------------------------------------------------
  // متابعات السياق
  // ------------------------------------------------------------------

  Future<AssistantReply?> _domainFollowUp(
    String q,
    String norm,
    AssistantPlayer? player,
    AssistantTeam? team,
    String? leagueKey,
  ) async {
    final words = norm.split(' ').where((w) => w.isNotEmpty).length;
    final short = words <= 7;

    // «ووين ألكاه بالتطبيق؟» بعد عمل/لاعب/فريق/قناة.
    if (short &&
        _domainHas(norm, const [
          'وين الكاه',
          'وين الكاها',
          'اين اجده',
          'اين اجدها',
          'وين اشوفه',
          'وين اشوفها',
          'وين موجود',
          'موجود بالتطبيق',
          'موجود عندكم',
          'الكاه بالتطبيق',
          'الكاها بالتطبيق',
        ]) &&
        player == null &&
        team == null) {
      final work = _lastCinemaWork;
      final workQuery = _lastWorkQuery;
      if (work != null) {
        return AssistantReply(
          text: '«${work.displayTitle}» موجود بمكتبة سينما التطبيق '
              'وتحققت من مصدر تشغيله قبل شوية؛ افتحه من الزر '
              'مباشرة، أو من قسم السينما وابحث باسمه.',
          actions: <AssistantAction>[
            AssistantAction(
              label: 'فتح ${work.displayTitle}',
              cinemaWork: work,
              cinemaSeason: _lastCinemaSeason,
              cinemaEpisode: _lastCinemaEpisode,
            ),
          ],
          workCards: <AssistantWorkCardData>[
            await _workCardData(
              work,
              badge: 'من مكتبة التطبيق',
              season: _lastCinemaSeason,
              episode: _lastCinemaEpisode,
              allowGemini: false,
            ),
          ],
        );
      }
      if (workQuery != null && workQuery.trim().isNotEmpty) {
        return _cinemaReply(
          CinemaRequest(title: workQuery),
          norm,
        );
      }
      if (_lastPlayer != null) {
        return _newsReply(
          AssistantIntentResult(
              intent: AssistantIntent.news, player: _lastPlayer),
          'اخبار ${_lastPlayer!.arabicName}',
        );
      }
      if (_lastTeam != null) {
        return _matchChannelReply(_lastTeam!, norm);
      }
      if (_lastChannel != null) {
        final channel = _lastChannel!;
        final works = await _probe(channel.streamUrl);
        if (!works) {
          return AssistantReply(
            text: 'قناة ${channel.name} بثها لم يستجب من فحصته هسه، '
                'فما أرفقت زراً ما يشتغل. جرّب بعد شوية.',
          );
        }
        return AssistantReply(
          text: 'قناة ${channel.name} موجودة بالبث المباشر داخل '
              'رياضة، وتحققت من بثها هسه وهو شغال.',
          actions: <AssistantAction>[
            AssistantAction(label: 'فتح ${channel.name}', channel: channel),
          ],
          channelCard: _channelCardFor(channel),
        );
      }
      return null;
    }

    // متابعة لاعب بضمير: «وكم سجل؟» «وكم عمره؟» «وين يلعب هسه؟»
    if (player == null && team == null && _lastPlayer != null && short) {
      final aspect = _playerAspect(norm);
      if (aspect != null &&
          _domainHas(norm, const [
            'سجل',
            'صنع',
            'عمره',
            'ناديه',
            'مركزه',
            'طوله',
            'اهدافه',
            'صناعاته',
            'القابه',
            'يلعب',
            'قيمته',
            'راتبه',
            'عقده',
            'جنسيته',
            'رقمه',
          ])) {
        return _playerDomainReply(q, norm, _lastPlayer!, aspect);
      }
    }

    // متابعة عمل بضمير: «ومنو مخرجه؟» «منو بطله؟» «كم تقييمه؟»
    if (short &&
        (_lastCinemaWork != null || _lastWorkQuery != null) &&
        player == null &&
        team == null) {
      final aspect = _cinemaAspect(norm);
      if (aspect != null &&
          _domainHas(norm, const [
            'مخرجه',
            'مخرجها',
            'بطله',
            'بطلها',
            'ممثلينه',
            'تقييمه',
            'تقييمها',
            'نزل',
            'مواسمه',
            'حلقاته',
            'نوعه',
            'نهايته',
            'يستاهل',
          ])) {
        return _workDomainReply(q, norm, aspect, titleOverride: null);
      }
    }

    // متابعة فريق بضمير: «ومنو مدربهم؟» «وتشكيلتهم؟»
    if (team == null && player == null && _lastTeam != null && short) {
      if (_domainHas(norm, const [
        'مدربهم',
        'مدربه',
        'تشكيلتهم',
        'تشكيلته',
        'ملعبهم',
        'ملعبه',
        'القابهم',
        'القابه',
        'بطولاتهم',
      ])) {
        return _teamLeagueDomain(q, norm, _lastTeam, _lastTeam!.leagueKey);
      }
    }

    // متابعة دوري بضمير: «ومنو هدافه؟» «ومنو متصدره؟»
    if (leagueKey == null &&
        team == null &&
        player == null &&
        _lastLeagueKey != null &&
        short &&
        _domainHas(norm, const [
          'هدافه',
          'هدافها',
          'متصدره',
          'متصدرها',
          'كم فريق بيه',
          'كم فريق فيه',
        ])) {
      return _teamLeagueDomain(q, norm, null, _lastLeagueKey);
    }
    return null;
  }

  // ------------------------------------------------------------------
  // لاعب
  // ------------------------------------------------------------------

  /// جانب سؤال اللاعب، أو null إن لم يكن سؤالاً معرفياً عنه.
  String? _playerAspect(String norm) {
    if (_domainHas(norm, const [
      'كم عمر',
      'عمره',
      'عمرها',
      'مواليد',
      'تاريخ ميلاد',
      'متى ولد',
      'how old',
      'age of',
    ])) {
      return 'age';
    }
    if (_domainHas(norm, const [
      'ناديه السابق',
      'فريقه السابق',
      'لعب وين قبل',
      'وين لعب قبل',
      'previous club',
    ])) {
      return 'prevClub';
    }
    if (_domainHas(norm, const [
      'وين يلعب',
      'اين يلعب',
      'يلعب وين',
      'يلعب اين',
      'ناديه الحالي',
      'فريقه الحالي',
      'ناديه',
      'فريقه',
      'لاي نادي',
      'لأي نادي',
      'مع يا فريق',
      'مع اي فريق',
      'where does',
      'which club',
      'current club',
    ])) {
      return 'club';
    }
    if (_domainHas(
        norm, const ['مركزه', 'مركز اللاعب', 'شنو مركزه', 'position'])) {
      return 'position';
    }
    if (_domainHas(norm, const ['كم طول', 'طوله', 'height'])) return 'height';
    if (_domainHas(
        norm, const ['جنسيته', 'من يا بلد', 'من اي بلد', 'nationality'])) {
      return 'nationality';
    }
    if (_domainHas(norm, const [
      'كم سجل',
      'كم هدف',
      'اهدافه',
      'عدد اهداف',
      'سجل كم',
      'how many goals',
      'goals has',
    ])) {
      return 'goals';
    }
    if (_domainHas(norm, const [
      'كم صنع',
      'صناعاته',
      'اسيست',
      'تمريرات حاسمه',
      'how many assists',
    ])) {
      return 'assists';
    }
    if (_domainHas(norm, const [
      'احصائيات',
      'احصاييات',
      'احصائيه',
      'احصاييه',
      'احصائياته',
      'احصايياته',
      'ارقام',
      'ارقامه',
      'كم مباراه لعب',
      'مبارياته',
      'تقييمه كلاعب',
      'stats',
      'statistics',
    ])) {
      return 'stats';
    }
    if (_domainHas(norm, const [
      'كم لقب',
      'القابه',
      'بطولات حقق',
      'كم بطوله',
      'كرات ذهبيه',
      'كره ذهبيه',
      'حذاء ذهبي',
      'trophies',
    ])) {
      return 'trophies';
    }
    if (_domainHas(norm, const ['قيمته السوقيه', 'قيمته', 'market value'])) {
      return 'value';
    }
    if (_domainHas(
        norm, const ['راتبه', 'كم راتب', 'عقده', 'salary', 'contract'])) {
      return 'contract';
    }
    if (_domainHas(norm, const ['رقم قميصه', 'رقمه', 'shirt number'])) {
      return 'number';
    }
    if (_domainHas(norm, const [
      'من هو',
      'منو هو',
      'معلومات عن',
      'حدثني عن',
      'شنو تعرف عن',
      'who is',
      'tell me about',
    ])) {
      return 'bio';
    }
    return null;
  }

  /// اسم لاعب غير معروف بعد كلمة لاعب («كم عمر اللاعب فلان؟»).
  String? _unknownPlayerName(String norm) {
    final match = RegExp(r'(?:اللاعب|لاعب)\s+([\u0600-\u06FFa-z ]{3,40})$')
        .firstMatch(norm.trim());
    if (match == null) return null;
    var name = match.group(1)!.trim();
    for (final stop in const <String>[
      'كم',
      'شنو',
      'منو',
      'وين',
      'اين',
      'هسه',
      'الان',
      'هذا الموسم',
      'الموسم',
    ]) {
      name = name.replaceAll(RegExp('(^| )$stop( |\$)'), ' ').trim();
    }
    name = name.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (name.length < 3 || name.split(' ').length > 4) return null;
    if (_classifier.findTeam(name) != null) return null;
    return name;
  }

  /// اسم لاعب عربي بعد «احصائيات/ارقام» مباشرة، مع رفض
  /// المباراة/الفريق/الدوري حتى لا تُسرق إحصائياتها.
  String? _unknownArabicStatsName(String norm) {
    final match =
        RegExp(r'^(?:احصائيات|احصاييات|احصائيه|احصاييه|ارقام)\s+(.+)$')
            .firstMatch(norm.trim());
    if (match == null) return null;
    var name = match.group(1)!.trim();
    for (final stop in const <String>[
      'هذا الموسم',
      'الموسم الحالي',
      'الموسم',
      'هالموسم',
      'في الدوري',
      'بالدوري',
    ]) {
      if (name.endsWith(' $stop')) {
        name = name.substring(0, name.length - stop.length - 1).trim();
      }
    }
    if (name.isEmpty || name.split(' ').length > 4) return null;
    if (_domainHas(name, const [
      'مباراه',
      'المباراه',
      'فريق',
      'الفريق',
      'دوري',
      'الدوري',
      'ترتيب',
      'استحواذ',
      'تسديدات',
    ])) {
      return null;
    }
    if (_classifier.findTeam(name) != null) return null;
    return name;
  }

  Future<AssistantReply> _playerDomainReply(
    String q,
    String norm,
    AssistantPlayer player,
    String aspect,
  ) async {
    _lastPlayer = player;
    _rememberDomain('player', player.arabicName);

    // جوانب تجيبها أرقام اللاعب المفتوحة عبر التحليل القائم.
    final analysisMarkers = <String, String>{
      'age': 'عمره:',
      'club': 'ناديه الحالي:',
      'position': 'مركزه:',
      'height': 'طوله:',
      'nationality': 'منتخبه:',
      'goals': 'هدف',
      'assists': 'صناع',
      'stats': 'هذا الموسم',
      'trophies': 'لقب',
      'bio': player.arabicName,
    };
    final marker = analysisMarkers[aspect];
    if (marker != null) {
      try {
        // مسار سريع: أرقام مفتوحة متحققة مباشرة، بلا صياغة
        // نموذج؛ الملخص التعريفي فقط لجانب bio.
        final factLines = await _analysis.playerFactLines(
          player,
          includeBio: aspect == 'bio',
        );
        final answering = factLines.where((f) => f.contains(marker)).toList();
        if (answering.isNotEmpty) {
          final lines = aspect == 'bio' ? factLines : answering;
          return AssistantReply(
            text: '${lines.join('\n')}\n'
                'المصدر: أرقام لاعبين موثقة وبيانات محدثة، انجلبت '
                '${_timeLabel(DateTime.now())}. '
                'وإذا تريد آخر أخباره گول «آخر خبر عن '
                '${player.arabicName}» وراح أدوّر بأخبار التطبيق أولاً.',
          );
        }
      } catch (_) {
        // السقوط للبحث المُسند الدقيق أدناه.
      }
    }

    final aspectLabel = switch (aspect) {
      'age' => 'عمره وتاريخ ميلاده',
      'club' => 'ناديه الحالي هسه',
      'prevClub' => 'ناديه السابق وتاريخ انتقاله منه',
      'position' => 'مركزه بالملعب',
      'height' => 'طوله',
      'nationality' => 'جنسيته ومنتخبه',
      'goals' => 'عدد أهدافه هذا الموسم وبمسيرته، مع تحديد النطاق',
      'assists' => 'عدد صناعاته هذا الموسم وبمسيرته، مع تحديد النطاق',
      'stats' => 'أرقامه هذا الموسم: مباريات وأهداف وصناعات',
      'trophies' => 'ألقابه وبطولاته',
      'value' => 'قيمته السوقية الحالية وتاريخ تقديرها',
      'contract' => 'راتبه ومدة عقده إن ثبتا علناً',
      'number' => 'رقم قميصه الحالي',
      _ => 'معلومات محدثة عنه: ناديه ومركزه وأرقامه',
    };
    return _groundedDomain(
      norm: norm,
      query: 'جواب دقيق ومحدث عن سؤال المستخدم: «$q». المطلوب '
          'حصراً $aspectLabel للاعب ${player.arabicName} في كرة '
          'القدم، مع التاريخ أو الموسم إن كان الجواب متغيراً، '
          'بتحقق متقاطع من مصادر رياضية موثوقة.',
      intro: 'تفقّدت الإنترنت بنفسي عن ${player.arabicName}:',
      honest: 'دوّرت بأرقام ${player.arabicName} الموثقة وبالإنترنت '
          'وما ثبت عندي جواب مؤكد عن سؤالك هسه، فما راح أخمّن. '
          'بديل داخل التطبيق: اسألني «آخر خبر عن ${player.arabicName}» '
          'وراح أدوّر بأخبار التطبيق أولاً، أو حدّد لي الموسم/البطولة '
          'وأعيد البحث رأساً.',
    );
  }

  // ------------------------------------------------------------------
  // مقارنة بصياغة مجال
  // ------------------------------------------------------------------

  Future<AssistantReply?> _domainComparison(String norm) async {
    if (!_domainHas(norm, const [
      'افضل',
      'احسن',
      'اقوي',
      'اقوى',
      'better',
    ])) {
      return null;
    }
    final players = <AssistantPlayer>[];
    for (final candidate in AssistantIntentClassifier.players) {
      if (candidate.aliases.any((a) => norm.contains(a))) {
        if (!players.contains(candidate)) players.add(candidate);
      }
      if (players.length == 2) break;
    }
    if (players.length == 2) {
      final result = await _analysis.run(AnalysisRequest(
        kind: AnalysisKind.playerComparison,
        rawText: norm,
        players: players,
      ));
      if (result.text.trim().isNotEmpty) {
        _lastPlayer = players.first;
        _rememberDomain('player', players.first.arabicName);
        return AssistantReply(
          text: result.text,
          comparisonCard: result.comparisonCard,
        );
      }
    }
    return null;
  }

  // ------------------------------------------------------------------
  // فريق / دوري
  // ------------------------------------------------------------------

  static const _leagueLabels = <String, String>{
    'laliga': 'الدوري الإسباني',
    'premierleague': 'الدوري الإنجليزي',
    'bundesliga': 'الدوري الألماني',
    'seriea': 'الدوري الإيطالي',
    'ligue1': 'الدوري الفرنسي',
    'primeiraliga': 'الدوري البرتغالي',
    'eredivisie': 'الدوري الهولندي',
    'roshnleague': 'دوري روشن السعودي',
    'iraqleague': 'الدوري العراقي',
    'championsleague': 'دوري أبطال أوروبا',
    'europaleague': 'الدوري الأوروبي',
    'worldcup': 'كأس العالم',
  };

  Future<AssistantReply?> _teamLeagueDomain(
    String q,
    String norm,
    AssistantTeam? team,
    String? leagueKey,
  ) async {
    final leagueLabel = leagueKey == null ? null : _leagueLabels[leagueKey];

    // هداف/صانع دوري أو بطولة: بحث مُسند بالموسم الحالي.
    if (_domainHas(norm, const [
          'هداف الدوري',
          'هداف البطوله',
          'ترتيب الهدافين',
          'اكثر من سجل',
          'اكثر لاعب سجل',
          'منو الهداف',
          'منو هداف',
          'من هداف',
          'من الهداف',
          'هدافه',
          'هدافها',
          'top scorer',
        ]) &&
        (leagueKey != null ||
            team != null ||
            _domainHas(norm, const ['دوري', 'بطوله', 'league']))) {
      final subject = leagueLabel ??
          (team == null
              ? 'الدوري المقصود'
              : (norm.contains('دوري')
                  ? 'دوري ${team.arabicName}'
                  : 'فريق ${team.arabicName}'));
      if (leagueKey != null) {
        _rememberDomain('league', subject, leagueKey: leagueKey);
      }
      return _groundedDomain(
        norm: norm,
        query: 'من هو هداف $subject في كرة القدم بالموسم الحالي '
            'حتى اليوم: اسمه وناديه وعدد أهدافه، وأقرب منافسيه إن '
            'توفر، بتحقق متقاطع من مصادر رياضية موثوقة. المطلوب '
            '$subject حصراً لا أي دوري آخر.',
        intro: 'تفقّدت الإنترنت بنفسي عن هداف $subject:',
        honest: 'دوّرت بالإنترنت عن هداف $subject وما ثبت عندي '
            'رقم مؤكد هسه، فما راح أخمّن اسماً. بديل داخل التطبيق: '
            'اسألني عن ترتيب $subject أو آخر أخباره من قسم الأخبار.',
      );
    }
    if (_domainHas(norm, const [
          'اكثر من صنع',
          'اكثر لاعب صنع',
          'صانع اهداف الدوري',
          'ترتيب الصناع',
          'most assists',
        ]) &&
        (leagueKey != null || _domainHas(norm, const ['دوري', 'league']))) {
      final subject = leagueLabel ?? 'الدوري المقصود';
      if (leagueKey != null) {
        _rememberDomain('league', subject, leagueKey: leagueKey);
      }
      return _groundedDomain(
        norm: norm,
        query: 'من هو أكثر لاعب صناعة للأهداف في $subject بالموسم '
            'الحالي حتى اليوم: اسمه وناديه وعدد صناعاته، بتحقق '
            'متقاطع من مصادر رياضية موثوقة.',
        intro: 'تفقّدت الإنترنت بنفسي عن صنّاع $subject:',
        honest: 'دوّرت بالإنترنت وما ثبت عندي رقم صناعات مؤكد '
            'لـ$subject هسه، فما راح أخمّن. اسألني عن ترتيب الدوري '
            'من جدول التطبيق إذا تريد.',
      );
    }

    // متصدر/أرقام دوري من جدول ترتيب التطبيق الحي مباشرة.
    final standingsAspect = _domainHas(norm, const [
      'متصدر',
      'منو الاول',
      'من الاول',
      'اكثر فريق فاز',
      'اقل فريق خسر',
      'افضل فارق اهداف',
      'كم فريق بالدوري',
      'كم فريق بيه',
      'كم فريق فيه',
      'عدد فرق الدوري',
    ]);
    if (standingsAspect && leagueKey != null && leagueLabel != null) {
      _rememberDomain('league', leagueLabel, leagueKey: leagueKey);
      const supported = <String>{
        'laliga',
        'premierleague',
        'bundesliga',
        'seriea',
        'ligue1',
        'primeiraliga',
        'eredivisie',
        'roshnleague',
        'iraqleague',
      };
      if (supported.contains(leagueKey)) {
        try {
          final entries = await _facts.standings(leagueKey);
          if (entries.isNotEmpty) {
            final String answer;
            if (_domainHas(norm, const ['كم فريق', 'عدد فرق'])) {
              answer = '$leagueLabel بيه ${entries.length} فريقاً '
                  'بجدول الترتيب الحالي، ومتصدره ${entries.first.teamName} '
                  'بـ${entries.first.points} نقطة.';
            } else if (norm.contains('اكثر فريق فاز')) {
              final best = entries.reduce((a, b) => b.wins > a.wins ? b : a);
              answer = 'أكثر فريق فاز بـ$leagueLabel هسه هو '
                  '${best.teamName} بـ${best.wins} فوز من '
                  '${best.played} مباراة.';
            } else if (norm.contains('اقل فريق خسر')) {
              final best =
                  entries.reduce((a, b) => b.losses < a.losses ? b : a);
              answer = 'أقل فريق خسر بـ$leagueLabel هسه هو '
                  '${best.teamName} بـ${best.losses} خسارة من '
                  '${best.played} مباراة.';
            } else if (norm.contains('افضل فارق اهداف')) {
              final best = entries.reduce(
                  (a, b) => b.goalDifference > a.goalDifference ? b : a);
              answer = 'أفضل فارق أهداف بـ$leagueLabel هسه عند '
                  '${best.teamName}: '
                  '${best.goalDifference > 0 ? '+' : ''}'
                  '${best.goalDifference}.';
            } else {
              final top = entries.first;
              answer = 'متصدر $leagueLabel هسه هو ${top.teamName} '
                  'بـ${top.points} نقطة من ${top.played} مباراة '
                  '(${top.wins} فوز، ${top.draws} تعادل، '
                  '${top.losses} خسارة).';
            }
            return AssistantReply(
              text: '$answer\nالمصدر: جدول ترتيب التطبيق، انجلبت '
                  '${_timeLabel(DateTime.now())}.',
            );
          }
        } catch (_) {
          // السقوط للبحث المُسند أدناه.
        }
      }
      return _groundedDomain(
        norm: norm,
        query: 'جواب دقيق ومحدث عن سؤال المستخدم: «$q» بخصوص '
            '$leagueLabel في كرة القدم حتى اليوم، بتحقق متقاطع من '
            'مصادر رياضية موثوقة.',
        intro: 'تفقّدت الإنترنت بنفسي عن $leagueLabel:',
        honest: 'دوّرت بجدول ترتيب التطبيق وبالإنترنت عن '
            '$leagueLabel وما ثبت عندي جواب مؤكد هسه، فما راح '
            'أعرض أرقاماً من ذاكرتي. جرّب بعد شوية.',
      );
    }

    // تشكيلة فريق (متوقعة/أساسية): قادمته من التطبيق أولاً ثم بحث.
    if (_domainHas(norm, const ['تشكيله', 'تشكيلت', 'lineup', 'starting xi']) &&
        (team != null || _domainHas(norm, const ['مباراه', 'فريق', 'منتخب']))) {
      final subject =
          team?.arabicName ?? _classifier.subjectWords(norm).join(' ');
      if (subject.trim().isEmpty) return null;
      var appContext = '';
      if (team != null) {
        _lastTeam = team;
        _rememberDomain('team', team.arabicName, leagueKey: team.leagueKey);
        try {
          final next = await _facts.nextMatchFact(team);
          if (next != null) {
            _lastMatchLabel = '${next.homeTeam} × ${next.awayTeam}';
            appContext = 'مباراته القادمة بجدول التطبيق: '
                '${next.homeTeam} × ${next.awayTeam}'
                '${next.league.isEmpty ? '' : ' (${next.league})'}، '
                '${_whenLabel(next.kickoffUtc)}. ';
          }
        } catch (_) {
          // بلا قادمة مؤكدة: البحث وحده بصدق.
        }
      }
      return _groundedDomain(
        norm: norm,
        query: 'تشكيلة $subject في كرة القدم لمباراته القادمة: '
            'إن أُعلنت التشكيلة الرسمية فاذكرها وسمِّها رسمية، '
            'وإن لم تُعلن فاذكر التشكيلة المتوقعة وسمِّها متوقعة '
            'صراحة مع أبرز الغيابات إن ثبتت، بتحقق متقاطع من '
            'مصادر رياضية موثوقة. الفريق المطلوب هو $subject حصراً.',
        intro: '$appContextتفقّدت الإنترنت بنفسي عن تشكيلة $subject:',
        honest: '$appContextدوّرت بالإنترنت عن تشكيلة $subject '
            'وما ثبتت عندي تشكيلة مؤكدة هسه، فما راح أخترع أسماء. '
            'التشكيلة الرسمية عادة تُعلن قبل المباراة بساعة تقريباً؛ '
            'اسألني وقتها أو عن قناة المباراة من جدول التطبيق.',
      );
    }

    // جوانب فريق معرفية: مدرب/ملعب/تأسيس/ألقاب/أرقام قياسية.
    if (team != null) {
      final aspect = _teamAspect(norm);
      if (aspect != null) {
        _lastTeam = team;
        _rememberDomain('team', team.arabicName, leagueKey: team.leagueKey);
        return _groundedDomain(
          norm: norm,
          query: 'جواب دقيق ومحدث عن سؤال المستخدم: «$q». المطلوب '
              'حصراً $aspect لفريق ${team.arabicName} في كرة القدم، '
              'مع التاريخ إن كان الجواب متغيراً، بتحقق متقاطع من '
              'مصادر رياضية موثوقة. الفريق المطلوب هو '
              '${team.arabicName} حصراً لا أي فريق آخر.',
          intro: 'تفقّدت الإنترنت بنفسي عن ${team.arabicName}:',
          honest: 'دوّرت بالإنترنت عن ${team.arabicName} وما ثبت '
              'عندي جواب مؤكد هسه، فما راح أخمّن ولا أعرض معلومة '
              'فريق ثاني. بديل داخل التطبيق: اسألني عن ترتيبه أو '
              'آخر نتيجة أو مباراته القادمة وقناتها.',
        );
      }
    }

    // نظام/مواعيد دوري أو بطولة.
    if (leagueKey != null &&
        _domainHas(norm, const [
          'نظام',
          'متى يبدي',
          'متى يبدأ',
          'متى ينتهي',
          'شوكت يبدي',
          'هبوط',
          'تاهل',
          'تأهل',
          'كم جوله',
          'عدد الجولات',
          'حامل اللقب',
          'بطل الموسم الماضي',
          'منو البطل',
          'من البطل',
        ])) {
      _rememberDomain('league', leagueLabel!, leagueKey: leagueKey);
      return _groundedDomain(
        norm: norm,
        query: 'جواب دقيق ومحدث عن سؤال المستخدم: «$q» بخصوص '
            '$leagueLabel في كرة القدم، مع الموسم أو التاريخ، '
            'بتحقق متقاطع من مصادر رياضية موثوقة.',
        intro: 'تفقّدت الإنترنت بنفسي عن $leagueLabel:',
        honest: 'دوّرت بالإنترنت عن $leagueLabel وما ثبت عندي جواب '
            'مؤكد هسه، فما راح أخمّن. بديل داخل التطبيق: جدول '
            'المباريات والأخبار بيها مبارياته وآخر مستجداته.',
      );
    }

    // كلاسيكو/ديربي قادم: جدول التطبيق أولاً إن عُرف الطرفان.
    if (_domainHas(norm, const ['كلاسيكو', 'clasico'])) {
      final real = _classifier.findTeam('ريال مدريد');
      final barca = _classifier.findTeam('برشلونه');
      if (real != null && barca != null) {
        for (var offset = 0; offset <= 13; offset++) {
          try {
            final feed = await _matches.load(
                day: DateTime.now().add(Duration(days: offset)));
            final now = DateTime.now().toUtc();
            final found = feed.matches.where((m) {
              final pair = <String>[m.homeTeam, m.awayTeam];
              return pair.any(real.matchesEnglishName) &&
                  pair.any(barca.matchesEnglishName) &&
                  m.kickoffUtc
                      .isAfter(now.subtract(const Duration(hours: 3))) &&
                  m.status != 'finished';
            }).toList()
              ..sort((a, b) => a.kickoffUtc.compareTo(b.kickoffUtc));
            if (found.isNotEmpty) {
              final match = found.first;
              _lastTeam = real;
              _lastMatchLabel = '${match.homeTeam} × ${match.awayTeam}';
              _lastSubject = _AssistantSubject.match;
              final available = TvEventsChannelMatcher.availableChannelsFor(
                  match.tvChannels, _channelCatalog());
              Channel? working;
              for (final candidate in available.take(4)) {
                if (await _probe(candidate.streamUrl)) {
                  working = candidate;
                  break;
                }
              }
              if (working != null) {
                _lastChannel = working;
                return AssistantReply(
                  text: 'الكلاسيكو القادم بجدول التطبيق: '
                      '${match.homeTeam} × ${match.awayTeam}'
                      '${match.league.isEmpty ? '' : ' (${match.league})'}، '
                      '${_whenLabel(match.kickoffUtc)}، وتنقله داخل '
                      'التطبيق ${working.name} (تحققت من بثها هسه).',
                  actions: <AssistantAction>[
                    AssistantAction(
                        label: 'فتح ${working.name}', channel: working),
                  ],
                  channelCard: _channelCardFor(working,
                      subtitle:
                          '${match.homeTeam} × ${match.awayTeam} • ${_whenLabel(match.kickoffUtc)}'),
                );
              }
              return AssistantReply(
                text: 'الكلاسيكو القادم بجدول التطبيق: '
                    '${match.homeTeam} × ${match.awayTeam}'
                    '${match.league.isEmpty ? '' : ' (${match.league})'}، '
                    '${_whenLabel(match.kickoffUtc)}'
                    '${match.tvChannels.isEmpty ? '، وقناته الناقلة بعدها مو مسجلة بالجدول' : '، وقناته حسب الجدول: ${match.tvChannels.join('، ')}'}.',
              );
            }
          } catch (_) {
            break;
          }
        }
      }
      return _groundedDomain(
        norm: norm,
        query: 'موعد الكلاسيكو القادم بين ريال مدريد وبرشلونة في '
            'كرة القدم: البطولة والتاريخ والوقت والقناة الناقلة إن '
            'ثبتت، بتحقق متقاطع من مصادر رياضية موثوقة.',
        intro: 'ما لكيت كلاسيكو قريباً بجدول التطبيق، فتفقّدت الإنترنت بنفسي:',
        honest: 'دوّرت بجدول التطبيق وبالإنترنت عن الكلاسيكو '
            'القادم وما ثبت عندي موعد مؤكد هسه، فما راح أخمّن '
            'تاريخاً. متى ما ظهر بجدول المباريات راح ألكى قناته رأساً.',
      );
    }
    if (_domainHas(norm, const ['ديربي', 'derby']) &&
        _domainHas(norm, const ['متى', 'شوكت', 'القادم', 'موعد', 'next'])) {
      final subject = _classifier.subjectWords(norm).join(' ');
      return _groundedDomain(
        norm: norm,
        query: 'جواب دقيق عن سؤال المستخدم: «$q» بخصوص مباراة '
            'الديربي المقصودة في كرة القدم: الطرفان والبطولة '
            'والتاريخ والوقت والقناة الناقلة إن ثبتت، بتحقق متقاطع '
            'من مصادر رياضية موثوقة.',
        intro:
            'تفقّدت الإنترنت بنفسي عن الديربي${subject.isEmpty ? '' : ' ($subject)'}:',
        honest: 'دوّرت بالإنترنت عن الديربي المقصود وما ثبت عندي '
            'موعد مؤكد هسه. حدّد لي المدينة أو الفريقين وأعيد '
            'البحث، أو اسألني عن مباراة فريق بعينه من جدول التطبيق.',
      );
    }
    return null;
  }

  String? _teamAspect(String norm) {
    if (_domainHas(norm, const [
      'منو مدرب',
      'من مدرب',
      'مدربهم',
      'مدربه',
      'المدير الفني',
      'coach',
      'manager',
    ])) {
      return 'مدربه الحالي';
    }
    if (_domainHas(norm, const ['ملعبهم', 'ملعبه', 'اسم ملعب', 'stadium'])) {
      return 'ملعبه وسعته';
    }
    if (_domainHas(norm, const ['تاسس', 'تأسس', 'سنه تاسيس', 'founded'])) {
      return 'سنة تأسيسه';
    }
    if (_domainHas(norm, const [
      'كم لقب',
      'القابهم',
      'القابه',
      'كم بطوله حقق',
      'بطولاته',
      'trophies',
    ])) {
      return 'عدد ألقابه وبطولاته';
    }
    if (_domainHas(norm, const ['رئيس النادي', 'رئيسهم', 'مالك النادي'])) {
      return 'رئيسه أو مالكه الحالي';
    }
    if (_domainHas(norm, const [
      'هدافه التاريخي',
      'الهداف التاريخي',
      'اكثر لاعب شارك',
      'اكثر لاعب لعب',
    ])) {
      return 'أرقامه القياسية التاريخية المطلوبة';
    }
    if (_domainHas(norm, const ['اغلي صفقه', 'أغلى صفقة', 'اغلى لاعب عندهم'])) {
      return 'أغلى صفقاته';
    }
    if (_domainHas(
        norm, const ['قيمه تشكيلته', 'قيمة تشكيلته', 'قيمه الفريق'])) {
      return 'القيمة السوقية لتشكيلته الحالية وتاريخ تقديرها';
    }
    if (_domainHas(
        norm, const ['غيابات', 'المصابين عندهم', 'منو مصاب عندهم'])) {
      return 'غياباته وإصاباته الحالية قبل مباراته القادمة';
    }
    return null;
  }

  // ------------------------------------------------------------------
  // قوانين ومفاهيم كرة القدم
  // ------------------------------------------------------------------

  AssistantReply? _footballRuleReply(String norm) {
    const rules = <(List<String>, String)>[
      (
        ['تسلل', 'اوفسايد', 'اوف سايد', 'offside'],
        'قانون التسلل باختصار: اللاعب يكون متسللاً إذا استلم الكرة '
            'وهو أقرب لخط مرمى الخصم من الكرة ومن ثاني آخر مدافع '
            'لحظة تمرير الكرة إليه، ويتدخل باللعب. مو تسلل إذا كان '
            'بمستوى ثاني آخر مدافع أو خلف الكرة، ولا تسلل من رمية '
            'تماس أو ركنية أو ضربة مرمى. العقوبة: ضربة حرة غير '
            'مباشرة للخصم من مكان التسلل.',
      ),
      (
        ['لمسه يد', 'لمسة يد', 'handball'],
        'لمسة اليد تُحتسب إذا لمست الكرة يد اللاعب أو ذراعه وكبّرت '
            'حجم جسمه بشكل غير طبيعي، أو لمسها متعمداً، أو سجل '
            'هدفاً بيده حتى لو بلا قصد. اليد القريبة من الجسم '
            'بوضع طبيعي غالباً ما تنحسب. داخل منطقة الجزاء تصير '
            'ركلة جزاء، وخارجها ضربة حرة مباشرة.',
      ),
      (
        ['ركله جزاء', 'ركلة جزاء', 'ضربه جزاء', 'بلنتي', 'بنلتي', 'penalty'],
        'ركلة الجزاء تنحسب إذا ارتكب مدافع مخالفة تستوجب ضربة حرة '
            'مباشرة داخل منطقة جزاء فريقه. تُسدد من نقطة الجزاء '
            'على بعد 11 متراً، والحارس لازم يبقى على خط المرمى أو '
            'فوقه لحظة التسديد، وبقية اللاعبين خارج المنطقة حتى '
            'تُلعب الكرة.',
      ),
      (
        [
          'بطاقه صفراء',
          'بطاقة صفراء',
          'بطاقه حمراء',
          'بطاقة حمراء',
          'yellow card',
          'red card'
        ],
        'البطاقة الصفراء إنذار، واثنتان بنفس المباراة يعنيان طرداً. '
            'الحمراء المباشرة طرد فوري، وتكون للعب العنيف أو منع '
            'فرصة هدف محققة بمخالفة أو سلوك مشين. الفريق المطرود '
            'منه لاعب يكمل المباراة ناقصاً دون تعويضه.',
      ),
      (
        ['وقت بدل ضائع', 'بدل ضائع', 'الوقت الضائع', 'stoppage time'],
        'الوقت بدل الضائع يعوّض توقفات الشوط: تبديلات وإصابات '
            'واحتفال أهداف ومراجعات VAR وإضاعة وقت. الحكم يرفع '
            'الحد الأدنى، ويگدر يزيد عليه إذا صار توقف جديد خلاله، '
            'فالرقم المرفوع مو نهاية مضمونة بالثانية.',
      ),
      (
        ['ركله ركنيه', 'ضربه ركنيه', 'ركنيه', 'corner kick'],
        'الركنية تنحسب إذا عبرت الكرة خط المرمى بعد ما لمسها آخر '
            'لاعب من الفريق المدافع دون هدف. تُنفذ من قوس الركنية، '
            'ويگدر ينسجل منها هدف مباشرة، وماكو تسلل من الركنية نفسها.',
      ),
      (
        ['ضربه حره', 'ركله حره', 'free kick'],
        'الضربة الحرة نوعان: مباشرة يگدر ينسجل منها هدف رأساً '
            '(مثل مخالفات الالتحام ولمسة اليد)، وغير مباشرة لازم '
            'تلمس لاعباً ثانياً قبل الهدف (مثل التسلل). حائط الصد '
            'يقف على بعد 9.15 متر من الكرة.',
      ),
      (
        ['ركلات ترجيح', 'ضربات ترجيح', 'penalty shootout'],
        'ركلات الترجيح تحسم مباريات خروج المغلوب إذا استمر التعادل '
            'بعد الوقت الأصلي والإضافي بحسب نظام البطولة: خمس '
            'ركلات لكل فريق بالتناوب، وإذا استمر التعادل ركلات '
            'مفاجئة حتى يتقدم فريق. هي مو جزء من نتيجة المباراة '
            'نفسها إحصائياً.',
      ),
      (
        ['اشواط اضافيه', 'شوط اضافي', 'وقت اضافي', 'extra time'],
        'الوقت الإضافي شوطان من 15 دقيقة بمباريات خروج المغلوب '
            'إذا تعادل الفريقان، بحسب نظام البطولة؛ بعض البطولات '
            'تروح لركلات الترجيح مباشرة. الهدف الذهبي ملغي من زمان، '
            'فاللعب يكمل الشوطين كاملين.',
      ),
      (
        ['هدف خارج الارض', 'قاعده الهدف', 'away goals'],
        'قاعدة الهدف خارج الأرض أُلغيت بالبطولات الأوروبية من '
            'موسم 2021-22: التعادل بمجموع الذهاب والإياب يروح '
            'لوقت إضافي ثم ركلات ترجيح، دون أفضلية لهدف الضيف.',
      ),
      (
        ['تقنيه خط المرمي', 'خط المرمي', 'goal line technology'],
        'تقنية خط المرمى تحسم عبور الكرة خط المرمى بكامله بكاميرات '
            'وحساسات، وترسل إشارة فورية لساعة الحكم. الهدف ينحسب '
            'فقط إذا عبرت الكرة بكامل محيطها الخط بين القائمين '
            'وتحت العارضة.',
      ),
      (
        ['كم تبديل', 'عدد التبديلات', 'قانون التبديلات'],
        'بأغلب البطولات الحالية مسموح بخمسة تبديلات بثلاث فرص '
            'توقف، إضافة لاستراحة الشوطين، وتبديل سادس بالوقت '
            'الإضافي ببعض البطولات. تبديل الارتجاج إله قاعدة خاصة '
            'ببطولات كثيرة.',
      ),
      (
        ['مهاجم وهمي', 'false nine'],
        'المهاجم الوهمي مهاجم صريح بالتشكيلة لكنه يرجع للخلف '
            'لوسط الملعب بدل البقاء عند المدافعين، فيسحب قلب دفاع '
            'ويفتح مساحة للأجنحة والقادمين من الخلف. يحتاج أجنحة '
            'سريعة تدخل العمق حتى ينجح.',
      ),
      (
        ['لاعب ارتكاز', 'محور الوسط', 'شنو يعني ارتكاز'],
        'لاعب الارتكاز هو محور الوسط الدفاعي گدام قلبي الدفاع: '
            'يقطع الهجمات، يغطي تقدم الظهيرين، ويبدأ بناء اللعب '
            'بتمريرات قصيرة آمنة. بخطة 4-3-3 غالباً واحد، وبـ4-2-3-1 '
            'اثنان يتقاسمان القطع والبناء.',
      ),
      (
        ['صانع العاب', 'صانع ألعاب', 'playmaker'],
        'صانع الألعاب هو لاعب الوسط الهجومي اللي يصنع الفرص '
            'بتمريرات بين الخطوط، غالباً خلف المهاجم برقم 10 '
            'كلاسيكياً. شغلته الربط بين الوسط والهجوم واختيار '
            'التمريرة الأخيرة، مو بس التسجيل.',
      ),
      (
        ['ضغط عالي', 'high press'],
        'الضغط العالي يعني الفريق يدافع بمهاجميه من مناطق الخصم '
            'الأولى لاسترجاع الكرة قريباً من مرماه وبناء هجمة '
            'قصيرة. يحتاج لياقة وتنسيقاً، وخطورته المساحة خلف '
            'الدفاع المتقدم إذا كُسر الضغط بتمريرة واحدة.',
      ),
      (
        ['هجمه مرتده', 'هجمة مرتدة', 'counter attack'],
        'الهجمة المرتدة انتقال سريع من الدفاع للهجوم فور استرجاع '
            'الكرة، قبل ما يرجع الخصم لتنظيمه. تعتمد على تمريرة '
            'أولى سريعة وسرعة الأجنحة والمهاجم بمساحات مفتوحة.',
      ),
    ];
    for (final (signals, answer) in rules) {
      if (_domainHas(norm, signals)) {
        _rememberDomain('sports', signals.first);
        return AssistantReply(
          text: '$answer\nوتگدر تشوف تطبيقها بمباريات قسم رياضة '
              'بالتطبيق؛ اسألني عن مباراة فريقك وقناتها إذا تريد.',
        );
      }
    }
    // VAR يحتاج سياق كرة حتى لا يُسرق كلام عام.
    if (_domainHas(norm,
            const ['قانون الفار', 'حكم الفيديو', 'تقنيه الفار', 'var ']) ||
        norm.trim() == 'var' ||
        _domainHas(norm, const ['شنو يعني var', 'ما هو var'])) {
      _rememberDomain('sports', 'VAR');
      return const AssistantReply(
        text: 'الـVAR حكم فيديو يساعد حكم الساحة بأربع حالات فقط: '
            'هدف أو لا، ركلة جزاء أو لا، بطاقة حمراء مباشرة، وخطأ '
            'بهوية اللاعب المعاقب. يتدخل عند خطأ واضح وصريح، '
            'والقرار الأخير لحكم الساحة اللي يگدر يراجع الشاشة بنفسه.',
      );
    }
    // خطة رقمية: 4-3-3 وأمثالها.
    final formation = RegExp(r'\b([3-5])-([1-5])-([1-4])\b').firstMatch(norm);
    if (formation != null &&
        _domainHas(norm, const ['خطه', 'خطة', 'تشكيله', 'شنو يعني', 'اشرح'])) {
      final d = formation.group(1);
      final m = formation.group(2);
      final f = formation.group(3);
      _rememberDomain('sports', 'formation');
      return AssistantReply(
        text: 'خطة $d-$m-$f يعني $d مدافعين و$m لاعبي وسط و$f '
            'مهاجمين، غير الحارس. الرقم الأول للدفاع والأخير '
            'للهجوم؛ التوازن يتبدل بأدوار الأظهرة والأجنحة: '
            'أظهرة متقدمة تخليها هجومية، ووسط متراجع يخليها دفاعية.',
      );
    }
    return null;
  }

  // ------------------------------------------------------------------
  // سينما
  // ------------------------------------------------------------------

  String? _cinemaAspect(String norm) {
    if (_domainHas(norm, const [
      'منو مخرج',
      'من مخرج',
      'مخرجه',
      'مخرجها',
      'اخراج من',
      'who directed',
      'director of',
    ])) {
      return 'director';
    }
    if (_domainHas(norm, const [
      'منو بطل',
      'من بطل',
      'بطله',
      'بطلها',
      'ممثلين',
      'طاقم العمل',
      'كاست',
      'cast of',
      'starring',
      'who stars',
    ])) {
      return 'cast';
    }
    if (_domainHas(
        norm, const ['منو كاتب', 'من كاتب', 'مؤلف العمل', 'writer of'])) {
      return 'writer';
    }
    if (_domainHas(
        norm, const ['كم تقييم', 'تقييمه', 'تقييمها', 'rating of'])) {
      return 'rating';
    }
    if (_domainHas(norm, const [
      'يا سنه نزل',
      'سنه صدور',
      'متى نزل',
      'متى صدر',
      'تاريخ اصدار',
      'release year',
      'when was',
    ])) {
      return 'year';
    }
    if (_domainHas(norm, const [
      'كم موسم',
      'عدد المواسم',
      'كم حلقه',
      'عدد الحلقات',
      'مواسمه',
      'حلقاته',
      'how many seasons',
      'how many episodes',
    ])) {
      return 'seasons';
    }
    if (_domainHas(
        norm, const ['مده الفيلم', 'كم مدته', 'طول الفيلم', 'runtime'])) {
      return 'runtime';
    }
    if (_domainHas(
        norm, const ['شنو نوعه', 'نوع العمل', 'تصنيفه', 'genre of'])) {
      return 'genre';
    }
    if (_domainHas(norm, const [
      'جزء ثاني',
      'جزء جديد',
      'موسم جديد',
      'تكمله',
      'متى ينزل الجزء',
      'sequel',
      'new season',
    ])) {
      return 'sequel';
    }
    if (_domainHas(
        norm, const ['شنو نهايه', 'نهايته', 'نهايتها', 'ending of'])) {
      return 'ending';
    }
    if (_domainHas(norm, const [
      'يستاهل المشاهده',
      'يستاهل اشوفه',
      'حلو لو لا',
      'worth watching'
    ])) {
      return 'worth';
    }
    if (_domainHas(norm, const [
          'معلومات عن',
          'شنو تعرف عن',
          'حدثني عن',
          'tell me about',
        ]) &&
        _domainHas(norm, const [
          'فيلم',
          'فلم',
          'مسلسل',
          'انمي',
          'كرتون',
          'movie',
          'series',
          'anime',
        ])) {
      return 'info';
    }
    return null;
  }

  /// عنوان العمل بعد إزالة كلمات الجانب والسؤال.
  String _workTitleFromNorm(String norm) {
    var text = ' $norm ';
    const strip = <String>[
      'منو مخرج',
      'من مخرج',
      'مخرجه',
      'مخرجها',
      'مخرج',
      'اخراج',
      'منو بطل',
      'من بطل',
      'بطله',
      'بطلها',
      'بطل',
      'ممثلين',
      'طاقم العمل',
      'طاقم',
      'كاست',
      'منو كاتب',
      'كاتب',
      'مؤلف',
      'كم تقييم',
      'تقييمه',
      'تقييمها',
      'تقييم',
      'يا سنه نزل',
      'سنه صدور',
      'متى نزل',
      'متى صدر',
      'تاريخ اصدار',
      'كم موسم',
      'عدد المواسم',
      'كم حلقه',
      'عدد الحلقات',
      'مواسمه',
      'حلقاته',
      'مده الفيلم',
      'كم مدته',
      'طول الفيلم',
      'شنو نوعه',
      'نوع العمل',
      'تصنيفه',
      'جزء ثاني',
      'جزء جديد',
      'موسم جديد',
      'تكمله',
      'متى ينزل الجزء',
      'شنو نهايه',
      'نهايته',
      'نهايتها',
      'نهايه',
      'يستاهل المشاهده',
      'يستاهل اشوفه',
      'يستاهل',
      'معلومات عن',
      'شنو تعرف عن',
      'حدثني عن',
      'فيلم',
      'فلم',
      'مسلسل',
      'انمي',
      'كرتون',
      'دراما',
      'العمل',
      'هذا',
      'هذه',
      'هو',
      'هي',
      'ومنو',
      'وشنو',
      'وكم',
      'ومتى',
      'ووين',
      'منو',
      'من',
      'شنو',
      'ما',
      'كم',
      'متى',
      'وين',
      'اين',
      'هل',
      'يا',
      'عن',
      'لي',
      'اريد',
      'اعرف',
      'گول',
      'قول',
      'who directed',
      'director of',
      'cast of',
      'starring',
      'rating of',
      'how many seasons',
      'how many episodes',
      'movie',
      'film',
      'series',
      'anime',
      'the',
      'of',
      'is',
      'what',
      'who',
      'when',
    ];
    final sorted = strip.toList()..sort((a, b) => b.length.compareTo(a.length));
    for (final phrase in sorted) {
      text = text.replaceAll(' $phrase ', ' ');
    }
    return text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  CinemaCategory? _workCategoryFromNorm(String norm) {
    if (_domainHas(norm, const ['انمي', 'anime'])) {
      return CinemaCategory.anime;
    }
    if (_domainHas(norm, const ['مسلسل', 'series', 'دراما'])) {
      return CinemaCategory.series;
    }
    if (_domainHas(norm, const ['كرتون', 'cartoon'])) {
      return CinemaCategory.cartoon;
    }
    if (_domainHas(norm, const ['فيلم', 'فلم', 'movie', 'film'])) {
      return CinemaCategory.movie;
    }
    return null;
  }

  Future<AssistantReply?> _cinemaDomain(String q, String norm) async {
    // أفضل أعمال فترة: قائمة معرفية ببحث مُسند، لا ترشيح مكتبة.
    if (_domainHas(
                norm, const ['افضل', 'اعلى تقييما', 'اشهر', 'top', 'best']) &&
            _domainHas(norm, const [
              'افلام',
              'مسلسلات',
              'انميات',
              'اعمال',
              'movies',
              'films',
              'series',
            ]) &&
            _domainHas(norm, const [
              'السنه',
              'العام',
              'سنه',
              'عام',
              'التاريخ',
              'كل الاوقات',
              'of the year',
              'of all time',
            ]) ||
        _domainHas(norm, const [
          'افضل افلام 20',
          'افضل مسلسلات 20',
          'best movies of',
          'best series of',
        ])) {
      final year = DateTime.now().year;
      _rememberDomain('cinema', 'best works');
      return _groundedDomain(
        norm: norm,
        query: 'جواب دقيق عن سؤال المستخدم: «$q». اذكر قائمة '
            'مختصرة بأبرز الأعمال المطلوبة مع سنة كل عمل وتقييمه '
            'إن ثبت، ووضّح معيار الاختيار (تقييمات نقدية/جماهيرية) '
            'وإن كانت السنة المقصودة هي $year فاذكر أن القائمة '
            'حتى اليوم وقد تتغير. بتحقق متقاطع من مصادر سينمائية موثوقة.',
        intro: 'تفقّدت الإنترنت بنفسي عن أفضل الأعمال المطلوبة:',
        honest: 'دوّرت بالإنترنت وما ثبتت عندي قائمة مؤكدة هسه، '
            'فما راح أخترع عناوين. بديل داخل التطبيق: گول «رشح لي '
            'فيلم» وراح أرشح لك عملاً موجوداً بمكتبة السينما '
            'برابط متحقق منه.',
      );
    }

    // أعمال ممثل/مخرج بعينه.
    if (_domainHas(norm, const [
          'افلام الممثل',
          'افلام المخرج',
          'اعمال الممثل',
          'اعمال المخرج',
          'شنو افلام',
          'ما هي افلام',
          'movies by',
          'films by',
        ]) &&
        !_domainHas(norm, const ['افضل'])) {
      _rememberDomain('cinema', 'filmography');
      return _groundedDomain(
        norm: norm,
        query: 'جواب دقيق عن سؤال المستخدم: «$q» في السينما: '
            'أبرز الأعمال المطلوبة مع سنة كل عمل، بتحقق متقاطع '
            'من مصادر سينمائية موثوقة.',
        intro: 'تفقّدت الإنترنت بنفسي:',
        honest: 'دوّرت بالإنترنت وما ثبتت عندي قائمة مؤكدة هسه، '
            'فما راح أخترع عناوين. إذا تريد عملاً بعينه من أعماله '
            'گول اسمه وراح أدوّر عليه بمكتبة التطبيق أولاً.',
      );
    }

    // جانب عمل بعينه أو بضمير السياق.
    final aspect = _cinemaAspect(norm);
    if (aspect != null) {
      return _workDomainReply(q, norm, aspect, titleOverride: null);
    }

    // مفاهيم سينمائية ثابتة.
    final concept = _cinemaConceptReply(norm);
    if (concept != null) return concept;

    // سؤال سينمائي عام بموضوع صريح: مكتبة أولاً إن كان عنواناً،
    // وإلا بحث مُسند بصياغة السؤال.
    if (_domainHas(norm, const [
          'فيلم',
          'فلم',
          'مسلسل',
          'انمي',
          'كرتون',
          'سينما',
          'movie',
          'series',
          'anime',
          'cinema',
        ]) &&
        _domainHas(norm, const [
          'شنو',
          'منو',
          'كم',
          'متى',
          'ليش',
          'هل',
          'شلون',
          'what',
          'who',
          'when',
          'how',
        ])) {
      final title = _workTitleFromNorm(norm);
      if (title.isNotEmpty && !_isGenericWorkTitle(title)) {
        return _workDomainReply(q, norm, 'info', titleOverride: title);
      }
      _rememberDomain('cinema', 'cinema question');
      return _groundedDomain(
        norm: norm,
        query: 'جواب دقيق عن سؤال المستخدم السينمائي: «$q»، '
            'بتحقق متقاطع من مصادر سينمائية موثوقة، مع السنة أو '
            'التاريخ إن كان الجواب متغيراً.',
        intro: 'تفقّدت الإنترنت بنفسي عن سؤالك السينمائي:',
        honest: 'دوّرت بالإنترنت وما ثبت عندي جواب مؤكد هسه، فما '
            'راح أخمّن. بديل داخل التطبيق: گول اسم عمل بعينه وراح '
            'أدوّر عليه بمكتبة السينما أولاً، أو اطلب ترشيحاً منها.',
      );
    }
    return null;
  }

  AssistantReply? _cinemaConceptReply(String norm) {
    const concepts = <(List<String>, String)>[
      (
        ['الفرق بين الدبلجه والترجمه', 'دبلجه لو ترجمه', 'شنو يعني دبلجه'],
        'الدبلجة تبدّل أصوات الممثلين بأصوات بلغة ثانية، والترجمة '
            'تبقي الصوت الأصلي وتكتب النص أسفل الشاشة. توفر أي '
            'منهما يعتمد على نسخة العمل نفسه؛ بصفحة العمل بالسينما '
            'تشوف المتوفر فعلاً قبل التشغيل.',
      ),
      (
        ['الفرق بين الانمي والمانغا', 'شنو يعني مانغا', 'انمي لو مانغا'],
        'المانغا قصص مصورة يابانية تُقرأ، والأنمي أعمال رسوم '
            'متحركة يابانية تُشاهد، وغالباً الأنمي مقتبس من مانغا '
            'مشهورة. بقسم السينما عندك الأنمي للمشاهدة بمواسمه وحلقاته.',
      ),
      (
        ['شنو يعني ريميك', 'معنى ريميك', 'remake'],
        'الريميك إعادة إنتاج عمل قديم بنسخة جديدة بممثلين '
            'وإخراج جدد، مو مجرد تحسين صورة. أما الريماستر فهو '
            'نفس العمل الأصلي بصورة وصوت محسّنين.',
      ),
      (
        ['شنو يعني 4k', 'جوده 4k', 'الفرق بين 1080 و4k', '1080p'],
        'الأرقام دقة الصورة: 1080p تعني 1920×1080 بكسل، و4K '
            'تعني تقريباً 3840×2160، أي تفاصيل أكثر بأربع مرات '
            'تقريباً. الفرق يبين أكثر على شاشة كبيرة ونت سريع؛ '
            'وبالسينما تختار جودة التشغيل بحسب نسخة العمل ونتك.',
      ),
      (
        ['شنو يعني فيلم وثائقي', 'معنى وثائقي'],
        'الفيلم الوثائقي يعرض وقائع وأشخاصاً حقيقيين بهدف '
            'التوثيق والشرح، مو قصة تمثيلية مخترعة، وإن كان '
            'يستعمل إعادة تمثيل أحياناً لتوضيح حدث.',
      ),
    ];
    for (final (signals, answer) in concepts) {
      if (_domainHas(norm, signals)) {
        _rememberDomain('cinema', signals.first);
        return AssistantReply(text: answer);
      }
    }
    return null;
  }

  /// جانب عمل: مكتبة التطبيق أولاً، ثم بياناتها المحلية إن أجابت،
  /// وإلا بحث مُسند عن العمل نفسه مع بطاقته إن ثبت وجوده.
  Future<AssistantReply> _workDomainReply(
    String q,
    String norm,
    String aspect, {
    required String? titleOverride,
  }) async {
    final title = titleOverride ?? _workTitleFromNorm(norm);
    final lastWork = _lastCinemaWork;
    CinemaWork? work;
    var brokenTitle = false;
    var searchedLibrary = false;

    if (title.isEmpty || _isGenericWorkTitle(title)) {
      work = lastWork;
      if (work == null && _lastWorkQuery != null) {
        searchedLibrary = true;
        final result =
            await _cinemaFinder.find(CinemaRequest(title: _lastWorkQuery!));
        work = result.work;
        brokenTitle = result.brokenTitle != null;
      }
    } else if (_matchesLastWorkQuery(title) && lastWork != null) {
      work = lastWork;
    } else {
      searchedLibrary = true;
      final result = await _cinemaFinder.find(CinemaRequest(
        title: title,
        category: _workCategoryFromNorm(norm),
      ));
      work = result.work;
      brokenTitle = result.brokenTitle != null;
    }

    if (work == null && title.isEmpty && _lastWorkQuery == null) {
      return const AssistantReply(
        text: 'عن يا عمل تقصد بالضبط؟ اكتب اسمه — فيلم أو مسلسل '
            'أو أنمي — وراح أدوّر عليه بمكتبة التطبيق أولاً وأجاوبك '
            'عن مخرجه أو بطله أو تقييمه من مصدر مؤكد.',
      );
    }

    final displayTitle = work?.displayTitle ??
        (title.isNotEmpty ? title : _lastWorkQuery ?? 'العمل');
    _rememberDomain('work', displayTitle);
    if (work != null) {
      _lastCinemaWork = work;
      _lastWorkQuery = title.isNotEmpty ? title : work.displayTitle;
      _lastChannel = null;
      _lastSubject = _AssistantSubject.work;
    } else if (title.isNotEmpty) {
      _lastWorkQuery = title;
    }

    final actions = <AssistantAction>[
      if (work != null)
        AssistantAction(
          label: 'فتح ${work.displayTitle}',
          cinemaWork: work,
          cinemaSeason: _lastCinemaSeason,
          cinemaEpisode: _lastCinemaEpisode,
        ),
    ];
    final cards = <AssistantWorkCardData>[
      if (work != null)
        await _workCardData(
          work,
          badge: 'من مكتبة التطبيق',
          season: _lastCinemaSeason,
          episode: _lastCinemaEpisode,
          allowGemini: false,
        ),
    ];
    final libraryNote = work != null
        ? '«${work.displayTitle}» موجود بمكتبة سينما التطبيق '
            'وتحققت من مصدر تشغيله هسه. '
        : brokenTitle
            ? 'لكيت «$displayTitle» بمكتبة التطبيق بس مصدر تشغيله '
                'ما اشتغل من فحصته هسه، فما أرفقت زراً ميتاً. '
            : searchedLibrary
                ? 'دوّرت عن «$displayTitle» بمكتبة سينما التطبيق '
                    'وما لكيته متوفراً برابط شغال هسه. '
                : '';

    // جوانب تجيبها بيانات المكتبة نفسها بلا بحث ولا حصة.
    if (work != null) {
      final local = switch (aspect) {
        'year' => work.year == null
            ? null
            : '«${work.displayTitle}» صدر سنة ${work.year} '
                'حسب بيانات مكتبة التطبيق.',
        'rating' => work.rating == null
            ? null
            : 'تقييم «${work.displayTitle}» بالمكتبة '
                '${work.rating!.toStringAsFixed(1)}'
                '${work.year == null ? '' : '، وهو من سنة ${work.year}'}.',
        'genre' => work.genres.isEmpty
            ? null
            : 'نوع «${work.displayTitle}» حسب بيانات المكتبة: '
                '${work.genres.join('، ')}.',
        'worth' => _worthLocalText(work),
        'info' => _workInfoLocalText(work),
        _ => null,
      };
      if (local != null) {
        return AssistantReply(
          text: '$libraryNote$local',
          actions: actions,
          workCards: cards,
        );
      }
    }

    final aspectLabel = switch (aspect) {
      'director' => 'مخرجه',
      'cast' => 'أبطاله وطاقم تمثيله الرئيسي',
      'writer' => 'كاتبه أو مؤلفه',
      'rating' => 'تقييمه ومصدر التقييم',
      'year' => 'سنة وتاريخ صدوره',
      'seasons' => 'عدد مواسمه وحلقاته حتى اليوم',
      'runtime' => 'مدة عرضه',
      'genre' => 'نوعه وتصنيفه',
      'sequel' => 'جزؤه أو موسمه الجديد وموعد صدوره إن أُعلن رسمياً',
      'ending' => 'نهايته، مع تنبيه حرق صريح ببداية الجواب',
      'worth' => 'هل يستاهل المشاهدة بحسب تقييماته وآراء النقاد، '
          'دون حرق الأحداث',
      _ => 'معلوماته الأساسية ونبذته دون حرق النهاية',
    };
    return _groundedDomain(
      norm: norm,
      query: 'جواب دقيق عن سؤال المستخدم: «$q». المطلوب حصراً '
          '$aspectLabel للعمل «$displayTitle»'
          '${work?.year == null ? '' : ' (${work!.year})'} '
          'في السينما/التلفزيون، بتحقق متقاطع من مصادر سينمائية '
          'موثوقة. العمل المقصود هو «$displayTitle» حصراً لا عمل '
          'آخر بنفس الاسم؛ إن التبس الاسم اذكر السنة للتمييز.',
      intro: '$libraryNoteتفقّدت الإنترنت بنفسي عن «$displayTitle»:',
      honest: '$libraryNoteدوّرت بالإنترنت عن «$displayTitle» '
          'وما ثبت عندي جواب مؤكد عن سؤالك هسه، فما راح أخترع '
          'اسماً أو رقماً.'
          '${work != null ? ' العمل نفسه موجود بالمكتبة وتگدر تفتحه من الزر وتشوف تفاصيله بصفحة العمل.' : ' إذا تريد أرشح لك عملاً قريباً موجوداً بمكتبة التطبيق گول «رشح لي».'}',
      actions: actions,
      workCards: cards,
    );
  }

  String? _worthLocalText(CinemaWork work) {
    final rating = work.rating;
    final synopsis = assistantWorkSynopsis(work.description);
    if (rating == null && synopsis.isEmpty && work.genres.isEmpty) {
      return null;
    }
    final verdict = rating == null
        ? 'ما عندي تقييم مؤكد إله بالمكتبة حتى أحكم برقم'
        : rating >= 7.5
            ? 'تقييمه بالمكتبة ${rating.toStringAsFixed(1)}، '
                'وهذا رقم قوي يخليه يستاهل المشاهدة غالباً'
            : rating >= 6
                ? 'تقييمه بالمكتبة ${rating.toStringAsFixed(1)}، '
                    'يعني متوسط إلى جيد؛ يستاهل إذا يعجبك نوعه'
                : 'تقييمه بالمكتبة ${rating.toStringAsFixed(1)}، '
                    'وهو رقم متواضع؛ شوفه بس إذا قصته تهمك';
    final genre = work.genres.isEmpty ? '' : ' نوعه ${work.genres.join('، ')}.';
    final story = synopsis.isEmpty ? '' : '\nنبذته: $synopsis';
    return '$verdict.$genre$story';
  }

  String? _workInfoLocalText(CinemaWork work) {
    final synopsis = assistantWorkSynopsis(work.description, maxChars: 700);
    final meta = <String>[
      work.category.labelAr,
      if (work.year != null) 'سنة ${work.year}',
      if (work.rating != null) 'تقييمه ${work.rating!.toStringAsFixed(1)}',
      if (work.genres.isNotEmpty) work.genres.join('، '),
    ].join(' • ');
    if (synopsis.isEmpty && work.year == null && work.rating == null) {
      return null;
    }
    return '«${work.displayTitle}» ($meta)'
        '${synopsis.isEmpty ? '.' : ':\n$synopsis'}';
  }

  // ------------------------------------------------------------------
  // رياضة عامة
  // ------------------------------------------------------------------

  Future<AssistantReply?> _sportsGenericDomain(
    String q,
    String norm,
    AssistantTeam? team,
    String? leagueKey,
  ) async {
    // أفضل/أغلى/أسرع لاعب: بحث مُسند بمعيار وتاريخ، لا ذوق عام.
    if (_domainHas(norm, const [
          'افضل لاعب',
          'احسن لاعب',
          'اغلي لاعب',
          'أغلى لاعب',
          'اسرع لاعب',
          'أسرع لاعب',
          'best player',
          'most expensive player',
        ]) &&
        _domainHas(norm, const [
          'بالعالم',
          'في العالم',
          'بالدوري',
          'بالتاريخ',
          'هسه',
          'الان',
          'حاليا',
          'in the world',
          'right now',
        ])) {
      _rememberDomain('sports', 'best player');
      return _groundedDomain(
        norm: norm,
        query: 'جواب دقيق ومحدث عن سؤال المستخدم: «$q» في كرة '
            'القدم حتى اليوم، مع المعيار المعتمد (جوائز/أرقام/'
            'قيمة سوقية/سرعة مقاسة) وتاريخه، وذكر أن الأفضلية '
            'الفنية رأي يختلف باختلاف المعيار إن كان السؤال عن '
            'الأفضل. بتحقق متقاطع من مصادر رياضية موثوقة.',
        intro: 'تفقّدت الإنترنت بنفسي:',
        honest: 'دوّرت بالإنترنت وما ثبت عندي جواب مؤكد بمعيار '
            'واضح هسه، فما راح أقدّم رأياً على أنه حقيقة. حدّد لي '
            'المعيار (أهداف هذا الموسم/جوائز/قيمة سوقية) وأعيد البحث.',
      );
    }

    final sportsSignal = _domainHas(norm, const [
      'كره قدم',
      'كرة قدم',
      'دوري',
      'بطوله',
      'منتخب',
      'لاعب',
      'مدرب',
      'حكم المباراه',
      'ملعب',
      'مباراه',
      'هدف',
      'football',
      'soccer',
      'league',
      'player',
    ]);
    final questionSignal = _domainHas(norm, const [
      'شنو',
      'منو',
      'كم',
      'متى',
      'شوكت',
      'ليش',
      'شلون',
      'هل',
      'وين',
      'اين',
      'what',
      'who',
      'when',
      'how',
      'why',
    ]);
    if (!sportsSignal || !questionSignal) return null;
    final subject = _classifier.subjectWords(norm);
    final hasContext = _lastMatchLabel != null ||
        _lastTeam != null ||
        _lastPlayer != null ||
        _lastDomainKind == 'sports' ||
        _lastDomainKind == 'team' ||
        _lastDomainKind == 'league' ||
        _lastDomainKind == 'player';
    if (subject.isEmpty && !hasContext && team == null && leagueKey == null) {
      return null;
    }
    _rememberDomain('sports', subject.join(' '), leagueKey: leagueKey);
    var liveNote = '';
    if (team != null) {
      try {
        final fact = await _facts.resultFor(team);
        if (fact != null && fact.hasScore) {
          liveNote = ' آخر نتيجة مؤكدة بجدول التطبيق: '
              '${fact.scoreLine}'
              '${fact.league.isEmpty ? '' : ' (${fact.league})'}'
              '${fact.scorers.isEmpty ? '' : '، المسجلون: ${fact.scorers.join('، ')}'}.';
        }
      } catch (_) {
        // بلا نتيجة حية مؤكدة: البحث وحده بصدق.
      }
    }
    final contextNote = _lastMatchLabel != null
        ? ' سياق حديثنا الأخير: مباراة $_lastMatchLabel.'
        : (_lastDomainLabel != null && _lastDomainLabel!.isNotEmpty
            ? ' سياق حديثنا الأخير: $_lastDomainLabel.'
            : '');
    return _groundedDomain(
      norm: norm,
      query: 'جواب دقيق ومحدث عن سؤال المستخدم الرياضي: «$q» '
          'في كرة القدم.$contextNote$liveNote اذكر التاريخ أو الموسم إن '
          'كان الجواب متغيراً، بتحقق متقاطع من مصادر رياضية موثوقة.',
      intro: 'تفقّدت الإنترنت بنفسي عن سؤالك الرياضي:',
      honest: 'دوّرت بالإنترنت عن سؤالك الرياضي وما ثبت عندي جواب '
          'مؤكد هسه، فما راح أخمّن. بديل داخل التطبيق: اسألني عن '
          'فريق أو دوري بعينه (ترتيب/نتيجة/قادمة/أخبار) وراح '
          'أجيبه من بيانات التطبيق الحية، أو زيدني تفصيلاً وأعيد البحث.',
    );
  }

  // ------------------------------------------------------------------
  // أقسام وميزات التطبيق بصياغات جديدة
  // ------------------------------------------------------------------

  AssistantReply? _domainAppReply(
    String norm,
    AssistantPlayer? player,
    AssistantTeam? team,
  ) {
    // سؤال لاعب/فريق معرفي لا تسرقه صياغة تطبيق عابرة.
    if (player != null && _playerAspect(norm) != null) return null;
    if (team != null &&
        (_teamAspect(norm) != null ||
            norm.contains('تشكيله') ||
            norm.contains('هداف'))) {
      return null;
    }

    // خانات البث والفرق بينها وقنوات آرام المقفلة.
    if (_domainHas(norm, const [
          'قنوات ارام مقفله',
          'قنوات ارام ليش',
          'ليش قنوات ارام',
          'خانات البث',
          'الفرق بين vip',
          'فرق vip',
          'شنو يعني vip',
          'شنو vip2',
          'شنو vip3',
          'شنو flash',
          'شنو فلاش',
        ]) ||
        (norm.contains('vip') &&
            _domainHas(norm, const ['فرق', 'شنو', 'ليش', 'يعني']))) {
      _lastAppTopic = 'howToUse';
      _lastSubject = _AssistantSubject.appTopic;
      return const AssistantReply(
        text: 'البث المباشر داخل رياضة بيه سبع خانات بصدارة beIN SPORTS '
            'وVIP3، ثم القنوات المفتوحة وFlash وقنوات رياضية عربية، وفي الأسفل '
            'جداً قنوات آرام وVIP2، وكلتاهما مقفلة مؤقتاً للصيانة دون حذف محتواهما. الخانات تجميع لقنوات مختلفة بمكان واحد؛ '
            'اللي يهمك عملياً هو القناة نفسها وبثها. گول لي اسم '
            'قناة تدوّر عليها وراح أدوّر بكتالوجات التطبيق كلها '
            'وأتحقق من بثها هسه قبل ما أفتحها لك.',
        actions: <AssistantAction>[
          AssistantAction(
              label: 'فتح البث المباشر',
              destination: AssistantDestination.sportsLive),
        ],
      );
    }

    // قناة لا تعمل/تقطيع/صوت وصورة: تشخيص صادق بلا اختراع إعدادات.
    if (_domainHas(norm, const [
          'القناه ما تشتغل',
          'قناه ما تشتغل',
          'البث يقطع',
          'يقطع البث',
          'الصوره تعلق',
          'يعلق البث',
          'صوت بدون صوره',
          'صوره بدون صوت',
          'شاشه سوداء',
          'الشاشه سوده',
        ]) ||
        (_domainHas(norm, const ['فيلم', 'مسلسل', 'انمي']) &&
            _domainHas(norm, const ['يقطع', 'يعلق', 'ما يشتغل']))) {
      _lastSubject = _AssistantSubject.appTopic;
      return const AssistantReply(
        text: 'جرّب بالترتيب: تأكد من نتك بسرعة ثانية، ارجع '
            'وافتح القناة أو العمل من جديد، وجرّب قناة أو عملاً '
            'ثانياً حتى تعرف العطل من المصدر لو من الاتصال. إذا '
            'الصوت شغال والصورة واقفة أو العكس، أعد تشغيل المشغل '
            'وغيّر جودة التشغيل إن توفرت بنسخة العمل. وگول لي اسم '
            'القناة أو العمل وراح أفحص مصدره هسه بنفسي قبل ما '
            'أعطيك زره.',
      );
    }

    // إضافة/حذف/استيراد قنوات: لا استوديو في الإعدادات بعد الآن.
    if (_domainHas(norm, const [
      'اضيف قناه',
      'اضافه قناه',
      'اضيف قنوات',
      'احذف قناه',
      'حذف قناه',
      'استيراد قنوات',
      'استورد قنوات',
    ])) {
      _lastAppTopic = 'settings';
      _lastSubject = _AssistantSubject.appTopic;
      return const AssistantReply(
        text: 'قسم استوديو آرام انحذف من الإعدادات، فما عاد أكو '
            'إدارة أقمار وترددات وقنوات أو استيراد مكتبة من هناك. '
            'الإعدادات هسه مرتبة: إشعارات، ربط بالتلفاز، واجهة '
            'المطوّر، حول التطبيق، رقابة أبوية، ومنفذ ربط محلي.',
        actions: <AssistantAction>[
          AssistantAction(
              label: 'فتح الإعدادات',
              destination: AssistantDestination.settings),
        ],
      );
    }

    // مفضلة: أعمال السينما، لا وعد بمفضلة قنوات غير مؤكدة.
    if (_domainHas(
            norm, const ['اضيف للمفضله', 'اضيفه للمفضله', 'احفظ بالمفضله']) ||
        (norm.contains('مفضله') && _domainHas(norm, const ['قناه', 'قنوات']))) {
      _lastAppTopic = 'favorites';
      _lastSubject = _AssistantSubject.appTopic;
      return const AssistantReply(
        text: 'المفضلة المؤكدة عندي بالتطبيق لأعمال السينما: افتح '
            'صفحة تفاصيل الفيلم أو المسلسل واضغط قلب المفضلة، '
            'وراح تلكاه بقسم السينما بالمفضلة، و«تابع المشاهدة» '
            'يكمّل لك من مكان توقفك. أما حفظ قناة بعينها فما عندي '
            'ميزة مؤكدة إله بالكتالوج هسه.',
        actions: <AssistantAction>[
          AssistantAction(
              label: 'فتح السينما', destination: AssistantDestination.cinema),
        ],
      );
    }

    // اللي نزّلته/حذف تنزيل/مساحة.
    if (_domainHas(norm, const [
      'وين اللي نزلته',
      'اللي نزلته وين',
      'اللي نزلته',
      'احذف تنزيل',
      'حذف التنزيلات',
      'مساحه التنزيلات',
      'وين تنزيلاتي',
    ])) {
      _lastAppTopic = 'downloads';
      _lastSubject = _AssistantSubject.appTopic;
      return const AssistantReply(
        text: 'اللي نزّلته تلكاه بمكتبة التنزيلات داخل قسم '
            'السينما، ويا حالة كل تنزيل، وتشاهده دون إنترنت. حذف '
            'تنزيل أو إدارة مساحته تكون من مكتبة التنزيلات نفسها '
            'حتى يتحرر مكان على جهازك.',
        actions: <AssistantAction>[
          AssistantAction(
              label: 'فتح السينما', destination: AssistantDestination.cinema),
        ],
      );
    }

    // بحث السينما وجودة وترجمة/دبلجة وإعادة/ملخصات.
    if (_domainHas(norm, const [
      'اكو بحث بالسينما',
      'بحث بالسينما',
      'شلون ادور على فيلم',
      'كيف ابحث عن فيلم',
    ])) {
      return const AssistantReply(
        text: 'نعم، قسم السينما بيه بحث عن الأفلام والمسلسلات '
            'والأنمي والكرتون والدراما الآسيوية. والأسهل: گول لي '
            'اسم العمل هنا، حتى لو بالعربية أو بإملاء تقريبي، '
            'وراح أدوّر بالمكتبة وأتحقق من رابط تشغيله وأفتحه لك بزر.',
        actions: <AssistantAction>[
          AssistantAction(
              label: 'فتح السينما', destination: AssistantDestination.cinema),
        ],
      );
    }
    if (_domainHas(norm, const [
      'اغير الجوده',
      'تغيير الجوده',
      'جوده التشغيل',
      'جوده الفيلم',
      'جوده البث',
    ])) {
      return const AssistantReply(
        text: 'جودة التشغيل تعتمد على نسخة العمل أو القناة '
            'ومتوفرة بصفحة العمل/المشغل بالسينما إن دعمها المصدر؛ '
            'إذا النت ضعيف اختر جودة أقل حتى يقل التقطيع، وإذا '
            'نتك قوي اختر الأعلى. ما أگدر أعدك بجودة ما توفرها '
            'نسخة العمل نفسها.',
      );
    }
    if (_domainHas(norm, const [
          'ترجمه الفيلم',
          'دبلجه الفيلم',
          'مترجم لو مدبلج',
          'اكو ترجمه',
          'اكو دبلجه',
        ]) &&
        _cinemaAspect(norm) == null) {
      return const AssistantReply(
        text: 'الترجمة أو الدبلجة تعتمد على نسخة كل عمل بالمكتبة، '
            'مو إعداداً واحداً لكل السينما. گول لي اسم العمل وراح '
            'أدوّر عليه بالمكتبة وأفتحه لك، وبصفحة العمل والمشغل '
            'تشوف المتوفر فعلاً قبل ما تبدي.',
      );
    }
    if (_domainHas(norm, const [
      'اعاده المباراه',
      'إعادة المباراة',
      'ملخص المباراه',
      'ملخصات المباريات',
      'اهداف المباراه فيديو',
    ])) {
      return const AssistantReply(
        text: 'ما عندي قسم إعادة أو ملخصات فيديو مؤكد بكتالوج '
            'التطبيق، فما راح أعدك بيه. اللي أگدر عليه هسه: نتيجة '
            'المباراة ومسجلوها من جدول التطبيق، وآخر أخبارها من '
            'قسم الأخبار، وقناة مباراة فريقك القادمة بتحقق بث فعلي.',
      );
    }

    // وين جدول الترتيب.
    if (_domainHas(norm, const [
      'وين جدول الترتيب',
      'اين جدول الترتيب',
      'وين الترتيب بالتطبيق',
      'جدول ترتيب الدوريات وين',
    ])) {
      return const AssistantReply(
        text: 'جدول ترتيب الدوريات داخل رياضة ← جدول المباريات، '
            'ويا مواعيد المباريات وقنواتها الناقلة ونتائجها. '
            'واسألني هنا عن ترتيب أي فريق أو دوري وراح أجيبه من '
            'جدول الترتيب مباشرة.',
        actions: <AssistantAction>[
          AssistantAction(
              label: 'فتح جدول المباريات',
              destination: AssistantDestination.matchSchedule),
        ],
      );
    }

    // إشعارات لا تصل: تشخيص من إعدادات التطبيق القائمة.
    if (_domainHas(norm, const [
      'ما توصلني اشعارات',
      'الاشعارات ما توصل',
      'ما يجيني اشعار',
      'اشعار الهدف ما يوصل',
    ])) {
      _lastAppTopic = 'notifications';
      _lastSubject = _AssistantSubject.appTopic;
      return const AssistantReply(
        text: 'تأكد من ثلاث شغلات: الإعدادات ← إشعارات المباريات '
            'مفعّلة واخترت النادي نفسه، و«إشعارات الأخبار» إذا '
            'قصدك أخباراً، وإذن الإشعارات للتطبيق من إعدادات '
            'هاتفك موقوف لو مفعّل. بعدها راح يوصلك تنبيه الانطلاق '
            'والهدف والشوط والنهاية للأندية المختارة.',
        actions: <AssistantAction>[
          AssistantAction(
              label: 'فتح الإعدادات',
              destination: AssistantDestination.settings),
        ],
      );
    }

    // مظهر/لغة/خط: لا اختراع ميزة غير مؤكدة.
    if (_domainHas(norm, const [
          'وضع ليلي',
          'الوضع الليلي',
          'اغير الثيم',
          'تغيير اللغه',
          'لغه التطبيق',
          'حجم الخط',
          'تكبير الخط',
        ]) &&
        _domainHas(norm, const ['تطبيق', 'اكو', 'شلون', 'كيف', 'وين'])) {
      return const AssistantReply(
        text: 'ما عندي إعداد مؤكد للوضع الليلي أو لغة التطبيق أو '
            'حجم الخط بكتالوج التطبيق، فما راح أخترع لك مكاناً. '
            'اللي موجود بالإعدادات مرتباً: إشعارات المباريات '
            'والأخبار والربط بالتلفاز والرقابة الأبوية وواجهة '
            'المطوّر. افتح الإعدادات من الزر وشوف المتوفر بجهازك.',
        actions: <AssistantAction>[
          AssistantAction(
              label: 'فتح الإعدادات',
              destination: AssistantDestination.settings),
        ],
      );
    }

    // شنو بيه قسم كذا بصياغات جديدة.
    final sectionContents = <(List<String>, String, AssistantDestination)>[
      (
        [
          'شنو بيه قسم السينما',
          'شنو اكو بالسينما',
          'ماذا يوجد في السينما',
          'قسم السينما شنو بيه'
        ],
        'قسم السينما بيه أفلام ومسلسلات وأنمي وكرتون ودراما '
            'آسيوية، ومحتوى شبكتي مدمج بيه وله أولوية 100% بالظهور والترشيح، '
            'ويا بحث، والعمل الأصلي وحده بالقائمة وداخله تختار الموسم ثم الحلقة، '
            'ومفضلة وتابع مشاهدة وتنزيلات دون إنترنت.',
        AssistantDestination.cinema,
      ),
      (
        [
          'شنو بيه قسم رياضه',
          'شنو اكو برياضه',
          'قسم الرياضه شنو بيه',
          'شنو بيه الرياضه'
        ],
        'قسم رياضة بيه ثلاث خانات: البث المباشر بسبع خانات '
            'قنوات، وجدول المباريات بمواعيده وقنواته الناقلة '
            'وترتيب الدوريات، والأخبار العربية لكرة القدم وتتحدث كل دقيقة.',
        AssistantDestination.sportsLive,
      ),
      (
        [
          'شنو بيه قسم الاعلانات',
          'شنو اكو بالاعلانات',
          'قسم الاعلانات شنو بيه'
        ],
        'قسم الإعلانات بيه آخر أخبار آرام وتنبيهات القنوات '
            'الناقلة، بتصنيفات مثل عام وتنبيه وميزة جديدة وتحديث '
            'وصيانة، ويا الإعلانات السابقة.',
        AssistantDestination.announcements,
      ),
      (
        ['شنو بيه الاعدادات', 'شنو اكو بالاعدادات', 'قسم الاعدادات شنو بيه'],
        'الإعدادات مرتبة: إشعارات المباريات والأخبار أولاً، ثم '
            'الربط بالتلفاز وواجهة المطوّر وحول التطبيق، وبعدها '
            'الرقابة الأبوية ومنفذ الربط المحلي. لا استوديو آرام بيها.',
        AssistantDestination.settings,
      ),
      (
        ['شنو بيه قسم الاخبار', 'شنو اكو بالاخبار', 'قسم الاخبار شنو بيه'],
        'قسم الأخبار داخل رياضة، وبيه أخبار كرة قدم عربية باسم '
            'الصحيفة وشعارها تُقرأ داخل التطبيق وتتحدث كل دقيقة، '
            'وإشعاراتها حسب الأندية اللي تختارها.',
        AssistantDestination.footballNews,
      ),
    ];
    for (final (signals, answer, destination) in sectionContents) {
      if (_domainHas(norm, signals)) {
        _lastSubject = _AssistantSubject.section;
        return AssistantReply(
          text: answer,
          actions: <AssistantAction>[
            AssistantAction(
              label: switch (destination) {
                AssistantDestination.cinema => 'فتح السينما',
                AssistantDestination.sportsLive => 'فتح البث المباشر',
                AssistantDestination.announcements => 'فتح الإعلانات',
                AssistantDestination.settings => 'فتح الإعدادات',
                AssistantDestination.footballNews => 'فتح الأخبار',
                AssistantDestination.matchSchedule => 'فتح الجدول',
              },
              destination: destination,
            ),
          ],
        );
      }
    }
    return null;
  }
}
