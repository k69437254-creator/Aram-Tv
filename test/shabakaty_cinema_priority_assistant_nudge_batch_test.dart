import 'dart:io';

import 'package:aram_tv/presentation/assistant/assistant_nudge.dart';
import 'package:aram_tv/services/assistant/assistant_cinema_finder.dart';
import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';
import 'package:aram_tv/services/cinema/cinema_models.dart';
import 'package:flutter_test/flutter_test.dart';

CinemaWork work(
  String title,
  String providerId, {
  CinemaCategory category = CinemaCategory.movie,
  double? rating,
}) =>
    CinemaWork(
      title: title,
      url: 'https://example.com/$providerId/${title.hashCode}',
      category: category,
      providerId: providerId,
      posterUrl: 'https://example.com/poster.jpg',
      year: 2026,
      rating: rating,
    );

void main() {
  group('أولوية شبكتي داخل سينما', () {
    test('الكتالوج والبحث: شبكتي أولاً بترتيب مستقر والشارة ظاهرة', () {
      final cleaned = cleanCinemaWorks(<CinemaWork>[
        work('Akwam One', 'akwam'),
        work('Shabakaty One', 'cinemana'),
        work('Other One', 'mycima'),
        work('Shabakaty Two', 'cinemana'),
      ]);
      expect(
        cleaned.map((w) => w.title).toList(),
        <String>['Shabakaty One', 'Shabakaty Two', 'Akwam One', 'Other One'],
      );
      expect(cinemaProviderLabel('cinemana'), 'شبكتي');
      expect(cinemaProviderLabel('akwam'), 'Akwam');
    });

    test('موصّل شبكتي أول موصّلات الأفلام والمسلسلات والأنمي', () {
      for (final category in <CinemaCategory>[
        CinemaCategory.movie,
        CinemaCategory.series,
        CinemaCategory.anime,
      ]) {
        expect(
          CinemaCatalogConnectors.forCategory(category).first.id,
          'cinemana',
          reason: category.name,
        );
      }
      final provider = cinemaProviderById('cinemana')!;
      expect(provider.categories, contains(CinemaCategory.anime));
    });

    test('لا تبويب شبكتي في هيكل الهاتف والمحتوى داخل سينما', () {
      final shell =
          File('lib/presentation/phone/phone_shell.dart').readAsStringSync();
      expect(shell, isNot(contains("labelKey: 'shabakaty'")));
      expect(shell, contains('CinemaScreen'));
    });
  });

  group('مساعد يعرف المحتوى الجديد ويرشّح شبكتي أولاً', () {
    test('ترشيح شبكتي قبل الأعلى تقييماً من مصدر آخر', () async {
      final finder = AssistantCinemaFinder(
        browse: (_) async => <CinemaWork>[
          work('Akwam Hit', 'akwam', rating: 9.5),
          work('Shabakaty Hit', 'cinemana', rating: 7.0),
        ],
        verify: (_, __, ___) async => true,
      );
      final result = await finder.recommend(category: CinemaCategory.movie);
      expect(result.work?.providerId, 'cinemana');
    });

    test('رابط شبكتي التالف يتخطى لمصدر آخر شغال', () async {
      final finder = AssistantCinemaFinder(
        browse: (_) async => <CinemaWork>[
          work('Shabakaty Broken', 'cinemana', rating: 9.0),
          work('Akwam Working', 'akwam', rating: 7.0),
        ],
        verify: (candidate, _, __) async => candidate.providerId != 'cinemana',
      );
      final result = await finder.recommend(category: CinemaCategory.movie);
      expect(result.work?.providerId, 'akwam');
    });

    test('العمل المطلوب بعينه: نسخة شبكتي العاملة قبل غيرها', () async {
      final finder = AssistantCinemaFinder(
        search: (_, __) async => <CinemaWork>[
          work('Dexter', 'akwam', category: CinemaCategory.series),
          work('Dexter', 'cinemana', category: CinemaCategory.series),
        ],
        verify: (_, __, ___) async => true,
      );
      final result = await finder.find(
        const CinemaRequest(title: 'ديكستر', category: CinemaCategory.series),
      );
      expect(result.work?.providerId, 'cinemana');
    });

    test('معرفة التطبيق: شبكتي داخل سينما لا قسم مستقل', () {
      final knowledge =
          File('lib/services/assistant/assistant_app_knowledge.dart')
              .readAsStringSync();
      expect(knowledge, contains('محتوى شبكتي مدمج داخل سينما نفسها'));
      expect(knowledge, contains('شارة مصدره «شبكتي» ظاهرة'));
    });
  });

  group('رسالة المساعد المنبثقة', () {
    test('بعد ثلاث دقائق تصفح فقط ومرة واحدة بالجلسة', () {
      expect(
        AssistantNudgePolicy.shouldShow(
          browsedFor: const Duration(minutes: 2, seconds: 59),
          alreadyShown: false,
          inAssistant: false,
          shellIsCurrentRoute: true,
        ),
        isFalse,
      );
      expect(
        AssistantNudgePolicy.shouldShow(
          browsedFor: const Duration(minutes: 3),
          alreadyShown: false,
          inAssistant: false,
          shellIsCurrentRoute: true,
        ),
        isTrue,
      );
      expect(
        AssistantNudgePolicy.shouldShow(
          browsedFor: const Duration(minutes: 10),
          alreadyShown: true,
          inAssistant: false,
          shellIsCurrentRoute: true,
        ),
        isFalse,
      );
      expect(
        AssistantNudgePolicy.shouldShow(
          browsedFor: const Duration(minutes: 10),
          alreadyShown: false,
          inAssistant: true,
          shellIsCurrentRoute: true,
        ),
        isFalse,
      );
      expect(
        AssistantNudgePolicy.shouldShow(
          browsedFor: const Duration(minutes: 10),
          alreadyShown: false,
          inAssistant: false,
          shellIsCurrentRoute: false,
        ),
        isFalse,
      );
      expect(
        AssistantNudgePolicy.message,
        'شكلك تايه يالحبيب، تحب ادليك عن الي تريده؟',
      );
    });

    test('الضغط يدخل المساعد والسحب يخفيها', () {
      final shell =
          File('lib/presentation/phone/phone_shell.dart').readAsStringSync();
      final banner = File('lib/presentation/assistant/assistant_nudge.dart')
          .readAsStringSync();
      expect(shell, contains('_selectTab(2)'));
      expect(banner, contains('DismissDirection.horizontal'));
      expect(banner, contains('Icons.smart_toy_rounded'));
    });
  });
}
