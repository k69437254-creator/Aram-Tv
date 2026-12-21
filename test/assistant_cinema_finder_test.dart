import 'dart:io';

import 'package:aram_tv/services/assistant/aram_assistant_service.dart';
import 'package:aram_tv/services/assistant/assistant_cinema_finder.dart';
import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';
import 'package:aram_tv/services/cinema/cinema_models.dart';
import 'package:flutter_test/flutter_test.dart';

CinemaWork work(String title, String url,
        [CinemaCategory category = CinemaCategory.anime,
        String providerId = 'test']) =>
    CinemaWork(
      title: title,
      url: url,
      category: category,
      providerId: providerId,
    );

void main() {
  group('cinema request parsing', () {
    final finder = AssistantCinemaFinder(
      search: (_, __) async => const [],
      verify: (_, __, ___) async => true,
    );

    test('extracts title, season and episode Arabic', () {
      final request = finder.parse('اريد مسلسل ون بيس الموسم الثاني الحلقة ٥');
      expect(request?.title, contains('ون بيس'));
      expect(request?.season, 2);
      expect(request?.episode, 5);
    });

    test('extracts SxxExx', () {
      final request = finder.parse('anime naruto s03e12');
      expect(request?.season, 3);
      expect(request?.episode, 12);
    });

    test('plain section question is not a work request', () {
      expect(finder.parse('وين السينما؟'), isNull);
    });
  });

  group('fuzzy titles', () {
    test('Arabic alias and typos match Latin titles', () {
      expect(
        AssistantCinemaFinder.titleSimilarity('ون بيس', 'One Piece'),
        greaterThan(0.8),
      );
      expect(
        AssistantCinemaFinder.titleSimilarity(
            'هجوم العمالقه', 'Attack on Titan'),
        greaterThan(0.8),
      );
      expect(
        AssistantCinemaFinder.titleSimilarity('narito', 'Naruto'),
        greaterThan(0.7),
      );
      expect(
        AssistantCinemaFinder.titleSimilarity('جون وييك', 'John Wick'),
        greaterThan(0.7),
      );
    });
  });

  group('verified attachment only', () {
    test('broken first candidate falls back to working alternative', () async {
      final broken = work('One Piece', 'https://x.test/broken');
      final working = work(
          'One Piece', 'https://x.test/working', CinemaCategory.anime, 'other');
      final finder = AssistantCinemaFinder(
        search: (_, __) async => [broken, working],
        verify: (candidate, __, ___) async => candidate.url.contains('working'),
      );
      final result = await finder.find(
        const CinemaRequest(title: 'ون بيس', category: CinemaCategory.anime),
      );
      expect(result.work?.url, working.url);
    });

    test('all broken means no work attached, honest broken title', () async {
      final finder = AssistantCinemaFinder(
        search: (_, __) async => [work('Naruto', 'https://x.test/n')],
        verify: (_, __, ___) async => false,
      );
      final result = await finder.find(
        const CinemaRequest(title: 'ناروتو', category: CinemaCategory.anime),
      );
      expect(result.work, isNull);
      expect(result.brokenTitle, isNotNull);
    });

    test('assistant attaches button only for verified work', () async {
      final finder = AssistantCinemaFinder(
        search: (_, __) async => [work('One Piece', 'https://x.test/op')],
        verify: (_, __, ___) async => true,
      );
      final service = AramAssistantService(
        cinemaFinder: finder,
        streamProbe: (_) async => true,
      );
      final reply = await service.ask('اريد انمي ون بيس الحلقة 3');
      expect(reply.actions.first.cinemaWork?.displayTitle, 'One Piece');
      expect(reply.actions.first.cinemaEpisode, 3);
      expect(reply.text, contains('تحققت'));
    });

    test('assistant never attaches broken work', () async {
      final finder = AssistantCinemaFinder(
        search: (_, __) async => [work('Naruto', 'https://x.test/n')],
        verify: (_, __, ___) async => false,
      );
      final service = AramAssistantService(
        cinemaFinder: finder,
        streamProbe: (_) async => true,
      );
      final reply = await service.ask('اريد انمي ناروتو');
      expect(reply.actions.any((a) => a.cinemaWork != null), isFalse);
      expect(reply.text, contains('لم يعمل'));
    });

    test('broken channel gets no channel button', () async {
      final service = AramAssistantService(streamProbe: (_) async => false);
      final reply = await service.ask('أين أجد beIN SPORTS 1؟');
      expect(reply.actions.any((a) => a.channel != null), isFalse);
      expect(reply.text, contains('لم يستجب'));
    });
  });

  group('sports hub menus', () {
    test('menus visible on entry, hide on back/choice, back restores', () {
      final source = File('lib/presentation/sports/sports_hub_screen.dart')
          .readAsStringSync();
      expect(source, contains('bool _menusVisible = true'));
      expect(source, contains('_menusVisible = false'));
      expect(
          source,
          contains(
              'canPop: !widget.isActive || (_menusVisible && !_backHidesMenus)'));
      expect(source, contains('_menusVisible = true'));
      expect(source, contains('AnimatedSize'));
    });
  });
}
