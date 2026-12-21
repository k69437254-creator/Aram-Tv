import 'dart:convert';

import 'package:aram_tv/services/assistant/aram_assistant_service.dart';
import 'package:aram_tv/services/assistant/assistant_analysis.dart';
import 'package:aram_tv/services/assistant/gemini_key_pool.dart';
import 'package:flutter_test/flutter_test.dart';

String _futbaly(String name, String club, int goals, int assists) => '''
<html><head><title>$name stats, goals this season and games</title></head>
<body><h1>$name</h1>
<p>$name (forward, Spain) plays for $club in the LaLiga.
This season he has made 24 appearances (22 starts) and played
1900 minutes in all matches for club and country, with $goals
goals and $assists assists: a goal or assist every 70 minutes.
His average match rating is 7.90.</p>
<p>Across his career he has 150 appearances, 60 goals and
55 assists, 30 caps for Spain and 5 trophies.</p>
</body></html>''';

String _infobox(String name, String club) {
  final html = '''
<table class="infobox vcard">
<tr><th colspan="2">$name</th></tr>
<tr><th>Date of birth</th><td>13 July 2007 (age 18)</td></tr>
<tr><th>Height</th><td>1.80 m (5 ft 11 in)</td></tr>
<tr><th>Position(s)</th><td>Forward</td></tr>
<tr><th>Current team</th><td>$club</td></tr>
<tr><th colspan="4">Senior career</th></tr>
<tr><td>2023–</td><td>$club</td><td>100</td><td>(40)</td></tr>
<tr><th colspan="4">National team</th></tr>
<tr><td>2023–</td><td>Spain</td><td>30</td><td>(10)</td></tr>
</table><p>$name is a professional footballer.</p>''';
  return jsonEncode(<String, dynamic>{
    'parse': <String, dynamic>{
      'text': <String, dynamic>{'*': html},
    },
  });
}

void main() {
  group('player stats intent', () {
    final analysis = AssistantAnalysis(
      fetchJson: (_) async => throw Exception('offline'),
    );

    test('احصائيات لامين هذا الموسم is a player stats request', () {
      final request = analysis.detect('احصائيات لامين هذا الموسم');
      expect(request, isNotNull);
      expect(request!.kind, AnalysisKind.player);
      expect(request.players.single.arabicName, 'لامين يامال');
      expect(request.players.single.englishName, 'Lamine Yamal');
    });

    test('unknown english player stats are generalized', () {
      for (final text in <String>[
        'احصائيات Harry Kane هذا الموسم',
        'Harry Kane stats this season',
        'statistics of Harry Kane',
      ]) {
        final request = analysis.detect(text);
        expect(request, isNotNull, reason: text);
        expect(request!.kind, AnalysisKind.player, reason: text);
        expect(request.players.single.englishName, 'Harry Kane', reason: text);
      }
    });

    test('team/match statistics are not stolen by player analysis', () {
      expect(analysis.detect('احصائيات ريال مدريد'), isNull);
      expect(analysis.detect('احصائيات المباراة'), isNull);
    });
  });

  group('player stats speed', () {
    test('open sources run in parallel, no model, then cache is instant',
        () async {
      var fetches = 0;
      var modelCalls = 0;
      var groundedCalls = 0;
      final analysis = AssistantAnalysis(
        fetchJson: (uri) async {
          fetches++;
          await Future<void>.delayed(const Duration(milliseconds: 300));
          if (uri.host == 'futbaly.com') {
            return _futbaly('Lamine Yamal', 'Barcelona', 14, 13);
          }
          if (uri.host == 'en.wikipedia.org') {
            return _infobox('Lamine Yamal', 'Barcelona');
          }
          throw Exception('HTTP 404');
        },
        textModel: (_) async {
          modelCalls++;
          return 'model';
        },
        groundedModel: (_) async {
          groundedCalls++;
          return null;
        },
      );
      final player = AssistantIntentClassifier.players
          .firstWhere((p) => p.englishName == 'Lamine Yamal');

      final watch = Stopwatch()..start();
      final lines = await analysis.playerFactLines(player);
      watch.stop();

      expect(lines.join('\n'), contains('هذا الموسم 24 مباراة'));
      expect(lines.join('\n'), contains('14 هدف و13 صناعة'));
      expect(lines.join('\n'), contains('عمره: 18 سنة'));
      // مصدران 300ms بالتوازي: أقل بكثير من مجموعهما المتسلسل 600ms.
      expect(watch.elapsedMilliseconds, lessThan(520));
      expect(modelCalls, 0);
      expect(groundedCalls, 0);
      final fetchesAfterFirst = fetches;

      final cachedWatch = Stopwatch()..start();
      final cached = await analysis.playerFactLines(player);
      cachedWatch.stop();
      expect(cached, lines);
      expect(fetches, fetchesAfterFirst);
      expect(cachedWatch.elapsedMilliseconds, lessThan(80));
    });

    test('assistant answers Lamine stats directly without a model', () async {
      var modelCalls = 0;
      final analysis = AssistantAnalysis(
        fetchJson: (uri) async {
          if (uri.host == 'futbaly.com') {
            return _futbaly('Lamine Yamal', 'Barcelona', 14, 13);
          }
          if (uri.host == 'en.wikipedia.org') {
            return _infobox('Lamine Yamal', 'Barcelona');
          }
          throw Exception('HTTP 404');
        },
        textModel: (_) async {
          modelCalls++;
          return 'model';
        },
      );
      final service = AramAssistantService(
        pool: GeminiKeyPool.forTest(const <String>[],
            transport: (_, __) async => const GeminiReply('')),
        analysis: analysis,
        channelCatalog: () => const [],
        newsItems: () => const [],
      );
      final reply = await service.ask('احصائيات لامين هذا الموسم');
      expect(reply.text, contains('لامين يامال'));
      expect(reply.text, contains('هذا الموسم 24 مباراة'));
      expect(reply.text, contains('14 هدف و13 صناعة'));
      expect(modelCalls, 0);
    });
  });
}
