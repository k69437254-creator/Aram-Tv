import 'package:flutter_test/flutter_test.dart';
import 'package:aram_tv/services/sports/majed_sport_service.dart';

void main() {
  group('MajedSportService parsing', () {
    test('parses match cards and their live state', () {
      const html = """
        <div class="AY_Match live">
          <a href="/مشاهدة-مباراة-الاتفاق-و-الحزم-بث-مباشر/"></a>
          <span>الاتفاق</span><span>04:25 PM</span><span>0 - 0</span>
          <span>جارية الآن</span><span>الحزم</span>
          <span>السعودية, الدوري السعودي</span>
        </div>
        <div class="AY_Match finished">
          <a href="/مشاهدة-مباراة-برشلونة-و-ريال-مدريد/"></a>
          <span>برشلونة</span><span>انتهت</span>
        </div>
      """;

      final matches = MajedSportService.parseMatchList(
        html,
        day: MajedSportDay.today,
        // 15:00 UTC = 18:00 in Mecca; 16:25 in Cairo is 17:25 in Mecca in winter.
        nowInMecca: DateTime.utc(2026, 12, 14, 15),
      );

      expect(matches, hasLength(1));
      expect(matches.first.title, 'الاتفاق × الحزم');
      expect(matches.first.status, MajedSportMatchStatus.live);
      expect(matches.first.kickoffText, '05:25 PM');
      expect(matches.first.league, 'الدوري السعودي');
      expect(matches.any((match) => match.status == MajedSportMatchStatus.finished), isFalse);
    });

    test('a stale live badge becomes upcoming when Mecca kickoff is still in the future', () {
      const html = '''
        <div class="AY_Match live">
          <a href="/watch-match-stale-live/"></a>
          <span>Team A</span><span>04:25 PM</span><span>جارية الآن</span>
          <span>League</span>
        </div>
      ''';
      final matches = MajedSportService.parseMatchList(
        html,
        day: MajedSportDay.today,
        // 12:00 UTC = 15:00 Mecca, before the 17:25 Mecca kickoff.
        nowInMecca: DateTime.utc(2026, 12, 14, 12),
      );
      expect(matches, hasLength(1));
      expect(matches.single.status, MajedSportMatchStatus.upcoming);
      expect(matches.single.kickoffText, '05:25 PM');
    });

    test('a stale live badge is removed after the maximum match window in Mecca time', () {
      const html = '''
        <div class="AY_Match live">
          <a href="/watch-match-finished-live-badge/"></a>
          <span>Team A</span><span>04:25 PM</span><span>جارية الآن</span>
          <span>League</span>
        </div>
      ''';
      final matches = MajedSportService.parseMatchList(
        html,
        day: MajedSportDay.today,
        // 17:00 UTC = 20:00 Mecca, 2h35 after the converted kickoff.
        nowInMecca: DateTime.utc(2026, 12, 14, 17),
      );
      expect(matches, isEmpty);
    });

    test('extracts kickoff time when adjacent HTML spans have no whitespace', () {
      const html = '''
        <div class="AY_Match live">
          <a href="/watch-match-adjacent-time-spans/"></a>
          <span>Team A</span><span>04:25 PM</span><span>0 - 0</span>
          <span>جارية الآن</span><span>League</span>
        </div>
      ''';
      final matches = MajedSportService.parseMatchList(
        html,
        day: MajedSportDay.today,
        // 12:00 UTC = 15:00 Mecca; this kickoff is 17:25 Mecca in winter.
        nowInMecca: DateTime.utc(2026, 12, 14, 12),
      );
      expect(matches, hasLength(1));
      expect(matches.single.kickoffText, '05:25 PM');
      expect(matches.single.status, MajedSportMatchStatus.upcoming);
    });

    test('preserves literal percent signs in decoded match slugs', () {
      const html = '''
        <div class="AY_Match live">
          <a href="/watch-match-50%25/"></a>
          <span>Test match</span>
        </div>
      ''';

      final matches = MajedSportService.parseMatchList(
        html,
        day: MajedSportDay.today,
      );

      expect(matches, hasLength(1));
      expect(matches.single.title, 'watch match 50%');
    });

    test('ignores links outside the Majed Sport host', () {
      const html = """
        <div class="AY_Match live">
          <a href="https://not-majedsport.example/match"></a>
          <span>Unknown match</span>
        </div>
      """;

      final matches = MajedSportService.parseMatchList(
        html,
        day: MajedSportDay.today,
      );
      expect(matches, isEmpty);
    });

    test('extracts the player page advertised by iframe data-src', () {
      const html = """
        <html><body>
          <iframe data-src="https://yallashot.cyou/player/paris-saint-germain-vs-paris-fc/"></iframe>
        </body></html>
      """;

      final uri = MajedSportService.parsePlayerUri(
        html,
        baseUri: Uri.parse('https://majedsport.lol/match/'),
      );

      expect(uri.host, 'yallashot.cyou');
      expect(uri.path, '/player/paris-saint-germain-vs-paris-fc/');
    });

    test('accepts the current yallashot.surf player host', () {
      const html = """
        <html><body>
          <iframe data-src="https://yallashot.surf/player/najm-bn-aknon-vs-mc-alger/"></iframe>
        </body></html>
      """;

      final uri = MajedSportService.parsePlayerUri(
        html,
        baseUri: Uri.parse('https://majedsport.lol/match/'),
      );

      expect(uri.host, 'yallashot.surf');
      expect(uri.path, '/player/najm-bn-aknon-vs-mc-alger/');
    });

    test('skips an unapproved ad iframe and selects the approved player', () {
      const html = """
        <html><body>
          <iframe src="https://ads.example/promo"></iframe>
          <iframe data-src="https://yallashot.surf/player/zed-vs-petrojet/"></iframe>
        </body></html>
      """;

      final uri = MajedSportService.parsePlayerUri(
        html,
        baseUri: Uri.parse('https://majedsport.lol/match/'),
      );

      expect(uri.host, 'yallashot.surf');
      expect(uri.path, '/player/zed-vs-petrojet/');
    });

    test('rejects player links on unapproved hosts', () {
      const html = """
        <html><body>
          <iframe src="https://unexpected.example/player"></iframe>
        </body></html>
      """;

      expect(
        () => MajedSportService.parsePlayerUri(
          html,
          baseUri: Uri.parse('https://majedsport.lol/match/'),
        ),
        throwsFormatException,
      );
    });

    test('converts Egypt kickoff times to Mecca with seasonal timezone rules', () {
      expect(
        MajedSportService.convertEgyptTimeToMecca(
          '04:25 PM',
          dateInCairo: DateTime(2026, 12, 14),
        ),
        '05:25 PM',
      );
      expect(
        MajedSportService.convertEgyptTimeToMecca(
          '04:25 PM',
          dateInCairo: DateTime(2026, 6, 14),
        ),
        '04:25 PM',
      );
      expect(
        MajedSportService.convertEgyptTimeToMecca(
          '11:30 PM',
          dateInCairo: DateTime(2026, 12, 14),
        ),
        '12:30 AM',
      );
    });

    test('maps yesterday, today, and tomorrow routes', () {
      expect(MajedSportDay.yesterday.path, 'matches-yesterday/');
      expect(MajedSportDay.today.path, 'matches-today/');
      expect(MajedSportDay.tomorrow.path, 'matches-tomorrow/');
    });
  });
}
