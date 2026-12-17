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

    test('ignores links outside the source origin', () {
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

    test('accepts same-origin match links on a redirected replacement domain', () {
      const html = """
        <div class="AY_Match live">
          <a href="/watch-match-on-new-domain/"></a>
          <span>Team A</span><span>جارية الآن</span>
        </div>
      """;
      final matches = MajedSportService.parseMatchList(
        html,
        day: MajedSportDay.today,
        baseUri: Uri.parse('https://new-majed-domain.example/matches-today/'),
      );
      expect(matches, hasLength(1));
      expect(matches.single.pageUri.host, 'new-majed-domain.example');
    });

    test('falls back to the HTTPS match page when JavaScript creates the player', () {
      const html = '''
        <html><body>
          <div id="player-root"></div>
          <script>
            document.getElementById('player-root').appendChild(document.createElement('iframe'));
          </script>
        </body></html>
      ''';
      final pageUri = Uri.parse('https://new-majed-domain.example/watch-match/');
      final uri = MajedSportService.parsePlayerUriOrMatchPage(
        html,
        pageUri: pageUri,
      );
      expect(uri, pageUri);
    });

    test('prefers an extracted player URL over the match-page fallback', () {
      const html = '''
        <html><body>
          <iframe data-src="https://new-provider.example/embed/opaque?id=42"></iframe>
        </body></html>
      ''';
      final pageUri = Uri.parse('https://new-majed-domain.example/watch-match/');
      final uri = MajedSportService.parsePlayerUriOrMatchPage(
        html,
        pageUri: pageUri,
      );
      expect(uri.host, 'new-provider.example');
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

    test('rejects opaque third-party iframes without player indicators', () {
      const html = """
        <html><body>
          <iframe src="https://unexpected.example/opaque/asset"></iframe>
          <iframe src="https://ads.example/player/match"></iframe>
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

    test('discovers a player on a previously unknown HTTPS domain', () {
      const html = """
        <html><body>
          <iframe id="match-player" data-src="https://new-provider.example/embed/opaque?id=42"></iframe>
        </body></html>
      """;

      final uri = MajedSportService.parsePlayerUri(
        html,
        baseUri: Uri.parse('https://new-majed-domain.example/match/'),
      );
      expect(uri.host, 'new-provider.example');
      expect(uri.path, '/embed/opaque');
      expect(uri.queryParameters['id'], '42');
    });

    test('rejects player iframe URLs on nonstandard ports and IP literals', () {
      for (final playerUrl in <String>[
        'https://new-provider.example:8443/embed/player',
        'https://192.0.2.10/embed/player',
      ]) {
        final html = '<iframe src="$playerUrl" id="match-player"></iframe>';
        expect(
          () => MajedSportService.parsePlayerUri(
            html,
            baseUri: Uri.parse('https://new-majed-domain.example/match/'),
          ),
          throwsFormatException,
          reason: 'must reject unsafe player URL: $playerUrl',
        );
      }
    });

    test('allows match-page redirects only to known safe site hosts', () {
      final knownHosts = <String>{
        'majedsport.lol',
        'www.majedsport.lol',
        'new-majed-domain.example',
      };

      expect(
        MajedSportService.isKnownSiteRedirectTarget(
          Uri.parse('https://new-majed-domain.example/watch-match/'),
          knownHosts,
        ),
        isTrue,
      );
      expect(
        MajedSportService.isKnownSiteRedirectTarget(
          Uri.parse('https://unrelated.example/watch-match/'),
          knownHosts,
        ),
        isFalse,
      );
      expect(
        MajedSportService.isKnownSiteRedirectTarget(
          Uri.parse('http://majedsport.lol/watch-match/'),
          knownHosts,
        ),
        isFalse,
      );
      expect(
        MajedSportService.isKnownSiteRedirectTarget(
          Uri.parse('https://majedsport.lol:8443/watch-match/'),
          knownHosts,
        ),
        isFalse,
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

    test('extracts only the two labelled team crests from a Majed match card', () {
      const html = '''
        <div class="AY_Match live">
          <a href="/watch-match-al-hilal-vs-al-nassr/"></a>
          <img alt="Al Hilal" src="/assets/al-hilal.png">
          <img title="Al Nassr" data-src="/assets/al-nassr.png">
          <img alt="Logo" src="/assets/league-logo.png">
          <span>جارية الآن</span><span>الدوري السعودي</span>
        </div>
      ''';

      final matches = MajedSportService.parseMatchList(
        html,
        day: MajedSportDay.today,
        baseUri: Uri.parse('https://majedsport.lol/matches-today/'),
      );

      expect(matches, hasLength(1));
      expect(matches.single.teamLogoUrls, <String>[
        'https://majedsport.lol/assets/al-nassr.png',
        'https://majedsport.lol/assets/al-hilal.png',
      ]);
    });

    test('maps yesterday, today, and tomorrow routes', () {
      expect(MajedSportDay.yesterday.path, 'matches-yesterday/');
      expect(MajedSportDay.today.path, 'matches-today/');
      expect(MajedSportDay.tomorrow.path, 'matches-tomorrow/');
    });
  });
}
