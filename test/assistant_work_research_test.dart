import 'dart:async';
import 'dart:convert';

import 'package:aram_tv/services/assistant/assistant_work_research.dart';
import 'package:aram_tv/services/assistant/gemini_key_pool.dart';
import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';
import 'package:aram_tv/services/cinema/cinema_models.dart';
import 'package:flutter_test/flutter_test.dart';

CinemaWork work({
  String title = 'Frieren',
  CinemaCategory category = CinemaCategory.anime,
  int? year = 2023,
  double? rating,
  String description = '',
}) =>
    CinemaWork(
      title: title,
      url: 'https://example.test/work',
      category: category,
      providerId: 'test',
      year: year,
      rating: rating,
      description: description,
    );

/// مجمّع Gemini وهمي: يعدّ طلبات البحث المُسند ويعيد نصاً معدّاً.
class FakeGemini {
  FakeGemini(this.reply);

  String? reply;
  int groundedCalls = 0;
  String lastPrompt = '';

  GeminiKeyPool get pool => GeminiKeyPool.forTest(
        const <String>['fake-key'],
        transport: (_, __) async => const GeminiReply(''),
        groundedTransport: (_, prompt) async {
          groundedCalls++;
          lastPrompt = prompt;
          final text = reply;
          if (text == null) return null;
          return GeminiGroundedReply(text, const <String>['مصدر مخفي']);
        },
      );
}

/// HTTP وهمي يوجّه حسب المضيف ويعدّ الطلبات.
class FakeHttp {
  FakeHttp(this.handlers);

  final Map<String, Future<String> Function(Uri uri)> handlers;
  final List<Uri> calls = <Uri>[];

  Future<String> get(Uri uri) {
    calls.add(uri);
    final handler = handlers[uri.host];
    if (handler == null) {
      return Future<String>.error(StateError('no fake for ${uri.host}'));
    }
    return handler(uri);
  }
}

String jikanBody(List<Map<String, dynamic>> data) =>
    jsonEncode(<String, dynamic>{'data': data});

Map<String, dynamic> jikanItem({
  String title = 'Frieren',
  int? year = 2023,
  Object? score = 9.34,
  String? synopsis = 'An elf mage journeys with former companions and '
      'learns what a short human life truly means to those around her.',
}) =>
    <String, dynamic>{
      'title': title,
      'title_english': title,
      'year': year,
      'score': score,
      'synopsis': synopsis,
    };

AssistantWorkResearch researchWith({
  required FakeHttp http,
  FakeGemini? gemini,
  WorkResearchCache? cache,
  DateTime Function()? now,
  Duration freeSourceTimeout = const Duration(seconds: 8),
}) =>
    AssistantWorkResearch(
      pool: (gemini ?? FakeGemini(null)).pool,
      httpGet: http.get,
      cache: cache ?? InMemoryWorkResearchCache(),
      now: now,
      freeSourceTimeout: freeSourceTimeout,
    );

void main() {
  group('ترشيد الحصة', () {
    test('لا بحث إن وُجدت النبذة والتقييم في المكتبة', () async {
      final http = FakeHttp(<String, Future<String> Function(Uri)>{});
      final gemini = FakeGemini('{"found":true}');
      final research = researchWith(http: http, gemini: gemini);
      final result = await research.research(work(
        rating: 8.8,
        description: 'نبذة موجودة أصلاً في بيانات المكتبة عن العمل '
            'وفكرته الأساسية دون أي حرق للنهاية إطلاقاً.',
      ));
      expect(result, isNull);
      expect(http.calls, isEmpty);
      expect(gemini.groundedCalls, 0);
    });

    test('لا بحث إن لم يُطلب الناقص', () async {
      final http = FakeHttp(<String, Future<String> Function(Uri)>{});
      final research = researchWith(http: http);
      final result = await research.research(
        work(rating: 8.0),
        needSynopsis: false,
      );
      expect(result, isNull);
      expect(http.calls, isEmpty);
    });

    test('طلب مجاني واحد يجلب النبذة والتقييم، والثاني من الكاش الدائم',
        () async {
      final cache = InMemoryWorkResearchCache();
      final http = FakeHttp(<String, Future<String> Function(Uri)>{
        'api.jikan.moe': (_) async => jikanBody(<Map<String, dynamic>>[
              jikanItem(
                synopsis: 'An elf mage journeys with former companions '
                    'and learns what a short human life means. '
                    'In the end she dies at the end alone. '
                    '[Written by MAL Rewrite]',
              ),
            ]),
      });
      final gemini = FakeGemini(null);
      final first = await researchWith(http: http, gemini: gemini, cache: cache)
          .research(work());
      expect(first, isNotNull);
      expect(first!.rating, 9.3);
      expect(first.synopsis, contains('elf mage'));
      expect(first.synopsis, isNot(contains('dies')));
      expect(first.synopsis, isNot(contains('MAL Rewrite')));
      expect(first.year, 2023);
      expect(http.calls, hasLength(1));
      expect(http.calls.single.host, 'api.jikan.moe');
      expect(gemini.groundedCalls, 0);

      // نسخة جديدة بنفس الكاش: لا شبكة إطلاقاً.
      final second =
          await researchWith(http: http, gemini: gemini, cache: cache)
              .research(work());
      expect(second?.rating, 9.3);
      expect(second?.synopsis, first.synopsis);
      expect(http.calls, hasLength(1));
      expect(gemini.groundedCalls, 0);
    });

    test('طلبات متزامنة للعمل نفسه تُدمج في بحث واحد', () async {
      final http = FakeHttp(<String, Future<String> Function(Uri)>{
        'api.jikan.moe': (_) async {
          await Future<void>.delayed(const Duration(milliseconds: 30));
          return jikanBody(<Map<String, dynamic>>[jikanItem()]);
        },
      });
      final research = researchWith(http: http);
      final results = await Future.wait(<Future<WorkResearchResult?>>[
        research.research(work()),
        research.research(work()),
        research.research(work()),
      ]);
      expect(results.every((r) => r?.rating == 9.3), isTrue);
      expect(http.calls, hasLength(1));
    });
  });

  group('المصادر المجانية والتحقق من الهوية', () {
    test('مسلسل: السنة تحسم بين عملين بنفس العنوان وHTML يُنظّف', () async {
      final http = FakeHttp(<String, Future<String> Function(Uri)>{
        'api.tvmaze.com': (_) async => jsonEncode(<Map<String, dynamic>>[
              <String, dynamic>{
                'show': <String, dynamic>{
                  'name': 'The Office',
                  'premiered': '2001-07-09',
                  'rating': <String, dynamic>{'average': 8.5},
                  'summary': '<p>A British office comedy about a '
                      'delusional manager and his long suffering staff.</p>',
                },
              },
              <String, dynamic>{
                'show': <String, dynamic>{
                  'name': 'The Office',
                  'premiered': '2005-03-24',
                  'rating': <String, dynamic>{'average': 9.0},
                  'summary': '<p>An American mockumentary about '
                      'employees at a paper company in Scranton, '
                      'Pennsylvania.</p>',
                },
              },
            ]),
      });
      final result = await researchWith(http: http).research(work(
        title: 'The Office',
        category: CinemaCategory.series,
        year: 2005,
      ));
      expect(result?.rating, 9.0);
      expect(result?.synopsis, contains('American mockumentary'));
      expect(result?.synopsis, isNot(contains('<p>')));
    });

    test('عنوان مختلف لا يُقبل ولو كان وحيداً، فيسقط لـ Gemini', () async {
      final http = FakeHttp(<String, Future<String> Function(Uri)>{
        'api.jikan.moe': (_) async => jikanBody(<Map<String, dynamic>>[
              jikanItem(title: 'Frieren: Beyond Journey End Special'),
            ]),
      });
      final gemini = FakeGemini(jsonEncode(<String, dynamic>{
        'found': true,
        'title': 'Frieren',
        'year': 2023,
        'synopsis': 'ساحرة تعيش عمراً طويلاً وتتعلم قيمة الوقت القصير '
            'بحياة البشر من رفاقها القدامى بهدوء.',
        'rating': 9.3,
      }));
      final result =
          await researchWith(http: http, gemini: gemini).research(work());
      expect(gemini.groundedCalls, 1);
      expect(gemini.lastPrompt, contains('Frieren'));
      expect(gemini.lastPrompt, contains('2023'));
      expect(result?.rating, 9.3);
      expect(result?.synopsis, contains('ساحرة'));
    });

    test('غموض نفس العنوان بسنوات مختلفة وبلا سنة مكتبة: رفض', () async {
      final http = FakeHttp(<String, Future<String> Function(Uri)>{
        'api.tvmaze.com': (_) async => jsonEncode(<Map<String, dynamic>>[
              for (final year in <int>[2001, 2005])
                <String, dynamic>{
                  'show': <String, dynamic>{
                    'name': 'The Office',
                    'premiered': '$year-01-01',
                    'rating': <String, dynamic>{'average': 8.0},
                    'summary': '<p>A workplace comedy series about an '
                        'office and its eccentric employees daily.</p>',
                  },
                },
            ]),
      });
      final gemini = FakeGemini('{"found":false}');
      final result = await researchWith(http: http, gemini: gemini).research(
        work(title: 'The Office', category: CinemaCategory.series, year: null),
      );
      expect(result, isNull);
    });

    test('تقييم خارج 0..10 يُرفض وتبقى النبذة', () async {
      final http = FakeHttp(<String, Future<String> Function(Uri)>{
        'api.jikan.moe': (_) async =>
            jikanBody(<Map<String, dynamic>>[jikanItem(score: 11.5)]),
      });
      final gemini = FakeGemini(jsonEncode(<String, dynamic>{
        'found': true,
        'title': 'Frieren',
        'year': 2023,
        'synopsis': null,
        'rating': null,
      }));
      final result =
          await researchWith(http: http, gemini: gemini).research(work());
      expect(result?.synopsis, contains('elf mage'));
      expect(result?.rating, isNull);
      // Gemini سُئل عن التقييم فقط، لا النبذة الموجودة.
      expect(gemini.lastPrompt, contains('"synopsis":null'));
    });

    test('نبذة حرق فقط تُرفض ويُكمل Gemini النبذة وحدها', () async {
      final http = FakeHttp(<String, Future<String> Function(Uri)>{
        'api.jikan.moe': (_) async => jikanBody(<Map<String, dynamic>>[
              jikanItem(
                  synopsis: 'في النهاية يموت الجميع وتنكشف '
                      'المفاجأة أن البطل هو الشرير الحقيقي طوال الوقت.'),
            ]),
      });
      final gemini = FakeGemini(jsonEncode(<String, dynamic>{
        'found': true,
        'title': 'Frieren',
        'year': 2023,
        'synopsis': 'ساحرة تعيش عمراً طويلاً وتتعلم قيمة الوقت القصير '
            'بحياة البشر من رفاقها القدامى بهدوء.',
        'rating': null,
      }));
      final result =
          await researchWith(http: http, gemini: gemini).research(work());
      expect(result?.rating, 9.3);
      expect(result?.synopsis, contains('ساحرة'));
      expect(result?.synopsis, isNot(contains('يموت')));
      expect(gemini.lastPrompt, contains('"rating":null'));
    });

    test('اشتراط نبذة عربية: الإنجليزية لا تُحتسب والتقييم يبقى', () async {
      final http = FakeHttp(<String, Future<String> Function(Uri)>{
        'api.jikan.moe': (_) async =>
            jikanBody(<Map<String, dynamic>>[jikanItem()]),
      });
      final gemini = FakeGemini(jsonEncode(<String, dynamic>{
        'found': true,
        'title': 'Frieren',
        'year': 2023,
        'synopsis': 'ساحرة تعيش عمراً طويلاً وتتعلم قيمة الوقت القصير '
            'بحياة البشر من رفاقها القدامى بهدوء.',
        'rating': null,
      }));
      final result = await researchWith(http: http, gemini: gemini)
          .research(work(), requireArabicSynopsis: true);
      expect(result?.rating, 9.3);
      expect(result?.synopsis, contains('ساحرة'));
      expect(gemini.groundedCalls, 1);
    });
  });

  group('الفيلم', () {
    test('نبذة فقط: Wikipedia مجاناً بلا Gemini وبلا OMDb', () async {
      final http = FakeHttp(<String, Future<String> Function(Uri)>{
        'en.wikipedia.org': (_) async => jsonEncode(<String, dynamic>{
              'query': <String, dynamic>{
                'pages': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'title': 'Dune (film)',
                    'description': '2021 film by Denis Villeneuve',
                    'extract': 'Dune is a 2021 epic science fiction film. '
                        'Paul Atreides travels to the desert planet '
                        'Arrakis, the only source of a valuable spice.',
                  },
                ],
              },
            }),
      });
      final gemini = FakeGemini(null);
      final result = await researchWith(http: http, gemini: gemini).research(
        work(title: 'Dune', category: CinemaCategory.movie, year: 2021),
        needRating: false,
      );
      expect(result?.synopsis, contains('Paul Atreides'));
      expect(result?.rating, isNull);
      expect(gemini.groundedCalls, 0);
      expect(http.calls.map((u) => u.host), isNot(contains('www.omdbapi.com')));
    });

    test('نبذة وتقييم معاً: طلب Gemini واحد ولا طلبات مجانية قبله', () async {
      final http = FakeHttp(<String, Future<String> Function(Uri)>{});
      final gemini = FakeGemini(jsonEncode(<String, dynamic>{
        'found': true,
        'title': 'Dune',
        'year': 2021,
        'synopsis': 'شاب من عائلة نبيلة يسافر لكوكب صحراوي خطير '
            'يُستخرج منه أثمن مورد بالكون كله.',
        'rating': 8.0,
      }));
      final result = await researchWith(http: http, gemini: gemini).research(
        work(title: 'Dune', category: CinemaCategory.movie, year: 2021),
      );
      expect(result?.rating, 8.0);
      expect(result?.synopsis, contains('كوكب صحراوي'));
      expect(http.calls, isEmpty);
      expect(gemini.groundedCalls, 1);
    });

    test('سنة فيلم مختلفة من Gemini ترفض النتيجة كلها', () async {
      final http = FakeHttp(<String, Future<String> Function(Uri)>{
        'en.wikipedia.org': (_) async => jsonEncode(<String, dynamic>{
              'query': <String, dynamic>{'pages': <dynamic>[]}
            }),
        'itunes.apple.com': (_) async =>
            jsonEncode(<String, dynamic>{'results': <dynamic>[]}),
      });
      final gemini = FakeGemini(jsonEncode(<String, dynamic>{
        'found': true,
        'title': 'Dune',
        'year': 1984,
        'synopsis': 'شاب من عائلة نبيلة يسافر لكوكب صحراوي خطير '
            'يُستخرج منه أثمن مورد بالكون كله.',
        'rating': 6.3,
      }));
      final result = await researchWith(http: http, gemini: gemini).research(
        work(title: 'Dune', category: CinemaCategory.movie, year: 2021),
      );
      expect(result, isNull);
    });
  });

  group('الكاش السلبي والفشل الصامت', () {
    test('found:false يُكاش سلبياً فلا يُعاد البحث', () async {
      final cache = InMemoryWorkResearchCache();
      final http = FakeHttp(<String, Future<String> Function(Uri)>{
        'api.jikan.moe': (_) async => jikanBody(<Map<String, dynamic>>[]),
      });
      final gemini = FakeGemini('{"found":false}');
      final first = await researchWith(http: http, gemini: gemini, cache: cache)
          .research(work());
      expect(first, isNull);
      expect(http.calls, hasLength(1));
      expect(gemini.groundedCalls, 1);

      final second =
          await researchWith(http: http, gemini: gemini, cache: cache)
              .research(work());
      expect(second, isNull);
      expect(http.calls, hasLength(1));
      expect(gemini.groundedCalls, 1);
    });

    test('كاش جزئي بغياب مثبت للتقييم يعيد النبذة بلا شبكة', () async {
      final cache = InMemoryWorkResearchCache();
      final now = DateTime(2026, 12, 21);
      await cache.write(
        AssistantWorkResearch.cacheKeyFor(work()),
        <String, dynamic>{
          'v': 1,
          'synopsis': 'An elf mage journeys with former companions and '
              'learns what a short human life truly means.',
          'rating': null,
          'year': 2023,
          'at': now.millisecondsSinceEpoch,
          'synopsisMissAt': null,
          'ratingMissAt': now.millisecondsSinceEpoch,
        },
      );
      final http = FakeHttp(<String, Future<String> Function(Uri)>{});
      final result =
          await researchWith(http: http, cache: cache, now: () => now)
              .research(work());
      expect(result?.synopsis, contains('elf mage'));
      expect(result?.rating, isNull);
      expect(http.calls, isEmpty);
    });

    test('فشل شبكي كامل: null صامت وتهدئة جلسة ثم إعادة بعدها', () async {
      var now = DateTime(2026, 12, 21, 10);
      final http = FakeHttp(<String, Future<String> Function(Uri)>{
        'api.jikan.moe': (_) async => throw StateError('offline'),
      });
      final gemini = FakeGemini(null);
      final research = researchWith(http: http, gemini: gemini, now: () => now);
      expect(await research.research(work()), isNull);
      expect(http.calls, hasLength(1));
      expect(gemini.groundedCalls, 1);

      // فوراً: تهدئة، بلا طلبات جديدة.
      expect(await research.research(work()), isNull);
      expect(http.calls, hasLength(1));
      expect(gemini.groundedCalls, 1);

      // بعد التهدئة: محاولة جديدة (لا كاش سلبي دائم لفشل عابر).
      // نقل Gemini لا يُستدعى ثانية لأن المجمّع نفسه يبرّد مفتاحه
      // دقيقة حقيقية بعد رد بحث فارغ، وهذا ترشيد مقصود منه.
      now = now.add(const Duration(minutes: 11));
      expect(await research.research(work()), isNull);
      expect(http.calls, hasLength(2));
      expect(gemini.groundedCalls, 1);
    });

    test('مهلة المصدر المجاني لا تعلّق البحث', () async {
      final http = FakeHttp(<String, Future<String> Function(Uri)>{
        'api.jikan.moe': (_) => Completer<String>().future,
      });
      final research = researchWith(
        http: http,
        freeSourceTimeout: const Duration(milliseconds: 50),
      );
      final result =
          await research.research(work()).timeout(const Duration(seconds: 5));
      expect(result, isNull);
    });

    test('جواب Gemini غير JSON يُرفض بصمت', () async {
      final http = FakeHttp(<String, Future<String> Function(Uri)>{
        'api.jikan.moe': (_) async => jikanBody(<Map<String, dynamic>>[]),
      });
      final gemini = FakeGemini('ما لكيت شي مؤكد عن هذا العمل هسه.');
      final result =
          await researchWith(http: http, gemini: gemini).research(work());
      expect(result, isNull);
    });

    test('نبذة Gemini تذكر مصدراً تُرفض وحدها ويبقى التقييم', () async {
      final http = FakeHttp(<String, Future<String> Function(Uri)>{
        'api.jikan.moe': (_) async => jikanBody(<Map<String, dynamic>>[]),
      });
      final gemini = FakeGemini(jsonEncode(<String, dynamic>{
        'found': true,
        'title': 'Frieren',
        'year': 2023,
        'synopsis': 'حسب ويكيبيديا ساحرة تعيش عمراً طويلاً وتتعلم '
            'قيمة الوقت القصير بحياة البشر من رفاقها.',
        'rating': 9.3,
      }));
      final result =
          await researchWith(http: http, gemini: gemini).research(work());
      expect(result?.synopsis, isNull);
      expect(result?.rating, 9.3);
    });
  });
}
