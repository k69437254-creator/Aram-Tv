import 'dart:async';
import 'dart:io';

import '../cinema/cinema_catalog_connectors.dart';
import '../cinema/cinema_models.dart';

/// طلب عمل سينمائي مستخرج من سؤال المستخدم.
class CinemaRequest {
  const CinemaRequest({
    required this.title,
    this.category,
    this.season,
    this.episode,
  });

  final String title;
  final CinemaCategory? category;
  final int? season;
  final int? episode;
}

class CinemaFindResult {
  const CinemaFindResult({
    this.work,
    this.season,
    this.episode,
    this.brokenTitle,
    this.notFound = false,
  });

  /// عمل تحققنا فعلياً من مصدر تشغيله قبل إرفاق زره.
  final CinemaWork? work;
  final int? season;
  final int? episode;

  /// وُجد العمل لكن مصدره لم يعمل ولم يوجد بديل عامل.
  final String? brokenTitle;
  final bool notFound;
}

typedef CinemaSearchFn = Future<List<CinemaWork>> Function(
  String query,
  CinemaCategory category,
);
typedef CinemaVerifyFn = Future<bool> Function(
  CinemaWork work,
  int? season,
  int? episode,
);

/// بحث المساعد عن فيلم/مسلسل/أنمي/حلقة داخل كتالوج السينما الحقيقي،
/// بفهم الأخطاء الإملائية عربياً وإنجليزياً، وبالتحقق الفعلي السريع
/// من مصدر التشغيل قبل إرفاق أي زر: لا قناة تالفة ولا عمل تالف.
class AssistantCinemaFinder {
  AssistantCinemaFinder({CinemaSearchFn? search, CinemaVerifyFn? verify})
      : _search = search ?? _defaultSearch,
        _verify = verify ?? _defaultVerify;

  final CinemaSearchFn _search;
  final CinemaVerifyFn _verify;

  static const _ordinals = <String, int>{
    'الاول': 1,
    'الأول': 1,
    'الثاني': 2,
    'الثالث': 3,
    'الرابع': 4,
    'الخامس': 5,
    'السادس': 6,
    'السابع': 7,
    'الثامن': 8,
    'التاسع': 9,
    'العاشر': 10,
  };

  /// أسماء شائعة عربياً/بنقحرة تقابل اسم العمل الأصلي في الكتالوج.
  static const _aliases = <String, String>{
    'ون بيس': 'one piece',
    'وان بيس': 'one piece',
    'ناروتو': 'naruto',
    'بوروتو': 'boruto',
    'هجوم العمالقه': 'attack on titan',
    'هجوم العمالقة': 'attack on titan',
    'اتاك اون تايتن': 'attack on titan',
    'قاتل الشياطين': 'demon slayer',
    'ديمون سلاير': 'demon slayer',
    'جوجوتسو': 'jujutsu kaisen',
    'دراغون بول': 'dragon ball',
    'دراجون بول': 'dragon ball',
    'المحقق كونان': 'detective conan',
    'كونان': 'detective conan',
    'لعبه الحبار': 'squid game',
    'لعبة الحبار': 'squid game',
    'بريكينغ باد': 'breaking bad',
    'بريكنق باد': 'breaking bad',
    'صراع العروش': 'game of thrones',
    'قيم اوف ثرونز': 'game of thrones',
    'جون ويك': 'john wick',
    'افنجرز': 'avengers',
    'المنتقمون': 'avengers',
    'سبايدر مان': 'spider man',
    'الرجل العنكبوت': 'spider man',
    'باتمان': 'batman',
    'جوكر': 'joker',
    'انترستيلر': 'interstellar',
    'هاري بوتر': 'harry potter',
    'سيد الخواتم': 'lord of the rings',
    'السرعه والغضب': 'fast and furious',
    'فاست اند فيوريوس': 'fast and furious',
    'ون بنش مان': 'one punch man',
    'هنتر': 'hunter x hunter',
    'القناص': 'hunter x hunter',
    'بليتش': 'bleach',
    'فيري تيل': 'fairy tail',
    'طوكيو غول': 'tokyo ghoul',
    'ديث نوت': 'death note',
    'مذكره الموت': 'death note',
    'بلاك كلوفر': 'black clover',
    'ماي هيرو اكاديميا': 'my hero academia',
    'اكاديميه بطلي': 'my hero academia',
  };

  /// هل السؤال عن عمل سينمائي محدد؟ يعيد الطلب أو null.
  CinemaRequest? parse(String question) {
    final raw = _arabicDigits(question.trim());
    final lower = raw.toLowerCase();
    final hasKeyword = RegExp(
      r'فيلم|فلم|مسلسل|انمي|أنمي|كرتون|دراما|حلقه|حلقة|موسم|اشاهد|أشاهد|اتفرج|movie|film|series|anime|episode|season|cartoon|watch',
    ).hasMatch(lower);
    if (!hasKeyword) return null;

    int? season;
    int? episode;
    final se = RegExp(r's(\d{1,2})\s*e(\d{1,3})').firstMatch(lower);
    if (se != null) {
      season = int.parse(se.group(1)!);
      episode = int.parse(se.group(2)!);
    }
    season ??= _numberAfter(lower, const ['الموسم', 'موسم', 'season']);
    episode ??= _numberAfter(
        lower, const ['الحلقه', 'الحلقة', 'حلقه', 'حلقة', 'episode', 'ep']);

    CinemaCategory? category;
    if (RegExp(r'انمي|أنمي|anime').hasMatch(lower)) {
      category = CinemaCategory.anime;
    } else if (RegExp(r'مسلسل|series|دراما').hasMatch(lower)) {
      category = CinemaCategory.series;
    } else if (RegExp(r'فيلم|فلم|movie|film').hasMatch(lower)) {
      category = CinemaCategory.movie;
    } else if (RegExp(r'كرتون|cartoon').hasMatch(lower)) {
      category = CinemaCategory.cartoon;
    }

    var title = ' $lower ';
    // إزالة عبارات السؤال والكلمات المفتاحية والموسم/الحلقة من الاسم.
    title = title.replaceAll(
      RegExp(r's\d{1,2}\s*e\d{1,3}'),
      ' ',
    );
    for (final word in const [
      'اين اجد',
      'أين أجد',
      'وين الاقي',
      'وين ألاقي',
      'ابحث عن',
      'ابحثلي عن',
      'اريد اشاهد',
      'أريد أشاهد',
      'اريد اتفرج',
      'بدي اشاهد',
      'عايز اشاهد',
      'هل يوجد',
      'عندكم',
      'في التطبيق',
      'داخل التطبيق',
      'افتح لي',
      'افتح',
      'شغل لي',
      'شغل',
      'شغّل',
      'اعرض لي',
      'اعرض',
      'دلني على',
      'ارشدني الى',
      'الموسم',
      'موسم',
      'الحلقه',
      'الحلقة',
      'حلقه',
      'حلقة',
      'فيلم',
      'فلم',
      'مسلسل',
      'انمي',
      'أنمي',
      'كرتون',
      'دراما',
      'movie',
      'film',
      'series',
      'anime',
      'episode',
      'season',
      'cartoon',
      'watch',
      'find',
      'open',
      'play',
      'please',
      'من فضلك',
      'لو سمحت',
      'اريد',
      'أريد',
      'بدي',
      'عايز',
      'ابغى',
      'أبغى',
      'ممكن',
      'الاول',
      'الأول',
      'الثاني',
      'الثالث',
      'الرابع',
      'الخامس',
      'السادس',
      'السابع',
      'الثامن',
      'التاسع',
      'العاشر',
    ]) {
      title = title.replaceAll(' $word ', ' ');
    }
    title = title
        .replaceAll(RegExp(r'[؟?!.،,:;«»"()\-]'), ' ')
        .replaceAll(RegExp(r'\b\d{1,3}\b'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (title.length < 2) return null;
    return CinemaRequest(
      title: title,
      category: category,
      season: season,
      episode: episode,
    );
  }

  int? _numberAfter(String text, List<String> keys) {
    for (final key in keys) {
      final match = RegExp('$key\\s*(\\d{1,3})').firstMatch(text);
      if (match != null) return int.parse(match.group(1)!);
      for (final entry in _ordinals.entries) {
        if (text.contains('$key ${entry.key}')) return entry.value;
      }
    }
    return null;
  }

  String _arabicDigits(String text) {
    const eastern = '٠١٢٣٤٥٦٧٨٩';
    var out = text;
    for (var i = 0; i < eastern.length; i++) {
      out = out.replaceAll(eastern[i], '$i');
    }
    return out;
  }

  /// تطبيع للمقارنة الضبابية: همزات/تاء/تشكيل/علامات.
  static String normalizeTitle(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r'[\u064B-\u0652\u0640]'), '')
      .replaceAll(RegExp(r'[إأآ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ي')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// نقحرة عربية تقريبية لمطابقة اسم عربي مكتوب خطأ مع اسم لاتيني.
  static String transliterate(String text) {
    const map = <String, String>{
      'ا': 'a',
      'ب': 'b',
      'ت': 't',
      'ث': 'th',
      'ج': 'j',
      'ح': 'h',
      'خ': 'kh',
      'د': 'd',
      'ذ': 'z',
      'ر': 'r',
      'ز': 'z',
      'س': 's',
      'ش': 'sh',
      'ص': 's',
      'ض': 'd',
      'ط': 't',
      'ظ': 'z',
      'ع': 'a',
      'غ': 'gh',
      'ف': 'f',
      'ق': 'q',
      'ك': 'k',
      'ل': 'l',
      'م': 'm',
      'ن': 'n',
      'ه': 'h',
      'و': 'w',
      'ي': 'y',
      'ة': 'a',
      'ى': 'a',
      'ؤ': 'w',
      'ئ': 'y',
      'ء': '',
    };
    final buffer = StringBuffer();
    for (final ch in normalizeTitle(text).split('')) {
      buffer.write(map[ch] ?? ch);
    }
    return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static int _levenshtein(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;
    var prev = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        cur[j] = [
          cur[j - 1] + 1,
          prev[j] + 1,
          prev[j - 1] + cost,
        ].reduce((x, y) => x < y ? x : y);
      }
      prev = cur;
    }
    return prev[b.length];
  }

  /// تشابه 0..1 يتحمل أخطاء إملائية عربية وإنجليزية.
  static double titleSimilarity(String query, String candidate) {
    final q = normalizeTitle(query);
    final c = normalizeTitle(cleanCinemaTitle(candidate));
    if (q.isEmpty || c.isEmpty) return 0;
    if (q == c) return 1;
    var best = 0.0;
    void consider(String a, String b) {
      if (a.isEmpty || b.isEmpty) return;
      if (b.contains(a) || a.contains(b)) {
        final ratio = (a.length < b.length ? a.length : b.length) /
            (a.length > b.length ? a.length : b.length);
        best = best > 0.75 + ratio * 0.25 ? best : 0.75 + ratio * 0.25;
      }
      final dist = _levenshtein(a, b);
      final sim = 1 - dist / (a.length > b.length ? a.length : b.length);
      if (sim > best) best = sim;
      // تشابه كلمات: كل كلمة سؤال تقابل أقرب كلمة في الاسم.
      final qa = a.split(' ');
      final cb = b.split(' ');
      if (qa.isNotEmpty && cb.isNotEmpty) {
        var sum = 0.0;
        for (final word in qa) {
          var wordBest = 0.0;
          for (final other in cb) {
            final d = _levenshtein(word, other);
            final s = 1 -
                d / (word.length > other.length ? word.length : other.length);
            if (s > wordBest) wordBest = s;
          }
          sum += wordBest;
        }
        final tokenSim = sum / qa.length;
        if (tokenSim > best) best = tokenSim;
      }
    }

    consider(q, c);
    consider(transliterate(q), c);
    consider(q, transliterate(c));
    final alias = _aliases[q];
    if (alias != null) consider(alias, c);
    // اسم عربي مكتوب بخطأ إملائي يقابل مفتاح اسم شائع قريب منه.
    for (final entry in _aliases.entries) {
      final key = normalizeTitle(entry.key);
      final dist = _levenshtein(q, key);
      final sim = 1 - dist / (q.length > key.length ? q.length : key.length);
      if (sim >= 0.78) consider(entry.value, c);
    }
    return best;
  }

  List<String> _queryVariants(String title) {
    final normalized = normalizeTitle(title);
    final variants = <String>[title];
    final alias = _aliases[normalized];
    if (alias != null && !variants.contains(alias)) variants.add(alias);
    final translit = transliterate(title);
    if (translit.isNotEmpty && !variants.contains(translit)) {
      variants.add(translit);
    }
    return variants;
  }

  List<CinemaCategory> _categories(CinemaRequest request) =>
      switch (request.category) {
        CinemaCategory.anime => const [
            CinemaCategory.anime,
            CinemaCategory.series,
          ],
        CinemaCategory.series => const [
            CinemaCategory.series,
            CinemaCategory.anime,
          ],
        CinemaCategory.movie => const [CinemaCategory.movie],
        CinemaCategory.cartoon => const [
            CinemaCategory.cartoon,
            CinemaCategory.anime,
          ],
        _ => const [
            CinemaCategory.movie,
            CinemaCategory.series,
            CinemaCategory.anime,
          ],
      };

  Future<CinemaFindResult> find(CinemaRequest request) async {
    final categories = _categories(request);
    final scored = <String, (CinemaWork, double)>{};

    Future<void> runVariant(String variant) async {
      final jobs = <Future<List<CinemaWork>>>[
        for (final category in categories)
          _search(variant, category)
              .timeout(const Duration(seconds: 9),
                  onTimeout: () => const <CinemaWork>[])
              .catchError((_) => const <CinemaWork>[]),
      ];
      final results = await Future.wait(jobs);
      for (final work in cleanCinemaWorks(results.expand((e) => e))) {
        if (isBlockedCinemaTitle(work.title)) continue;
        final score = titleSimilarity(request.title, work.title);
        final previous = scored[work.url];
        if (previous == null || score > previous.$2) {
          scored[work.url] = (work, score);
        }
      }
    }

    final variants = _queryVariants(request.title);
    await runVariant(variants.first);
    double bestScore() =>
        scored.values.fold(0.0, (best, e) => e.$2 > best ? e.$2 : best);
    // إن لم تكفِ الصيغة الأولى جرّب الاسم الأصلي/النقحرة (أخطاء إملائية).
    for (final variant in variants.skip(1)) {
      if (bestScore() >= 0.72) break;
      await runVariant(variant);
    }

    final candidates = scored.values.where((e) => e.$2 >= 0.45).toList()
      ..sort((a, b) => b.$2.compareTo(a.$2));
    if (candidates.isEmpty) return const CinemaFindResult(notFound: true);

    // تحقق فعلي من مصدر التشغيل قبل إرفاق الزر؛ التالف يُتخطى لبديل عامل.
    String? broken;
    for (final candidate in candidates.take(5)) {
      final work = candidate.$1;
      bool ok;
      try {
        ok = await _verify(work, request.season, request.episode)
            .timeout(const Duration(seconds: 30), onTimeout: () => false);
      } catch (_) {
        ok = false;
      }
      if (ok) {
        return CinemaFindResult(
          work: work,
          season: request.season,
          episode: request.episode,
        );
      }
      broken ??= work.displayTitle;
    }
    return CinemaFindResult(brokenTitle: broken);
  }

  static Future<List<CinemaWork>> _defaultSearch(
    String query,
    CinemaCategory category,
  ) async {
    final jobs = <Future<List<CinemaWork>>>[
      for (final connector in CinemaCatalogConnectors.forCategory(category))
        connector
            .search(query, category)
            .timeout(const Duration(seconds: 8),
                onTimeout: () => const <CinemaWork>[])
            .catchError((_) => const <CinemaWork>[]),
    ];
    final responses = await Future.wait(jobs);
    return responses.expand((e) => e).toList();
  }

  /// تحقق فعلي سريع: تفاصيل العمل، وجود الموسم/الحلقة المطلوبة،
  /// استخراج مصدر تشغيل، ثم فحص استجابة المصدر نفسه.
  static Future<bool> _defaultVerify(
    CinemaWork work,
    int? season,
    int? episode,
  ) async {
    final connector = CinemaCatalogConnectors.forWork(work);
    if (connector == null) return false;
    final details = await connector.details(work).timeout(
          const Duration(seconds: 14),
        );
    String pageUrl = work.url;
    if (episode != null || season != null) {
      CinemaEpisode? found;
      for (final s in details.seasons) {
        if (season != null && s.number != season) continue;
        for (final e in s.episodes) {
          if (episode == null || e.number == episode) {
            found = e;
            break;
          }
        }
        if (found != null) break;
      }
      if (found == null) return false;
      pageUrl = found.url;
    }
    final sources = await connector.resolve(pageUrl).timeout(
          const Duration(seconds: 18),
        );
    if (sources.isEmpty) return false;
    for (final source in sources.take(3)) {
      if (await probeStreamUrl(source.url, headers: source.headers)) {
        return true;
      }
      for (final fallback in source.fallbackUrls.take(2)) {
        if (await probeStreamUrl(fallback, headers: source.headers)) {
          return true;
        }
      }
    }
    return false;
  }
}

/// فحص سريع فعلي لرابط تشغيل/بث: طلب جزئي ومهلة قصيرة.
/// يقبل 200/206 فقط؛ أي فشل يعني لا يُرفق الزر.
Future<bool> probeStreamUrl(
  String url, {
  Map<String, String> headers = const <String, String>{},
  Duration timeout = const Duration(seconds: 6),
}) async {
  final uri = Uri.tryParse(url);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
    return false;
  }
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final request = await client.getUrl(uri).timeout(timeout);
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-1023');
    request.headers.set(
        HttpHeaders.userAgentHeader, 'Mozilla/5.0 (Linux; Android 13) AramTV');
    headers.forEach((key, value) {
      try {
        request.headers.set(key, value);
      } catch (_) {}
    });
    final response = await request.close().timeout(timeout);
    await response.drain<void>().timeout(timeout).catchError((_) {});
    return response.statusCode == 200 || response.statusCode == 206;
  } catch (_) {
    return false;
  } finally {
    client.close(force: true);
  }
}
