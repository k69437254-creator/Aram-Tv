import 'package:flutter_test/flutter_test.dart';
import 'package:aram_tv/services/sports/majed_sport_service.dart';
import 'package:aram_tv/services/sports/sir_tv_service.dart';

void main() {
  group('SirTvService parsing', () {
    test('parses match cards into the shared Aram match model', () {
      const html = '''
        <main>
          <div class="match-card live">
            <a class="match-link" href="/matches/watch-al-ahly-vs-al-ittihad-2026-12-15/">
              <img alt="الأهلي" src="/wp-content/uploads/home.webp">
              <img alt="الاتحاد" src="/wp-content/uploads/away.webp">
              <span class="match-time">18:30</span>
              <span class="match-status">جارية الآن</span>
              <span class="league-name">الدوري السعودي</span>
            </a>
          </div>
          <div class="match-card finished">
            <a href="/matches/watch-old-match/">
              <img alt="برشلونة" src="/wp-content/uploads/barcelona.webp">
              <img alt="ريال مدريد" src="/wp-content/uploads/real.webp">
              <span>انتهت</span>
            </a>
          </div>
        </main>
      ''';

      final matches = SirTvService.parseSirMatchList(
        html,
        day: MajedSportDay.today,
        baseUri: Uri.parse('https://tvsiiir.co/today-matches/'),
      );

      expect(matches, hasLength(1));
      expect(matches.single.title, 'الأهلي × الاتحاد');
      expect(matches.single.status, MajedSportMatchStatus.live);
      expect(matches.single.kickoffText, '18:30');
      expect(matches.single.league, 'الدوري السعودي');
      expect(matches.single.pageUri.path, '/matches/watch-al-ahly-vs-al-ittihad-2026-12-15/');
    });

    test('does not turn the home page, listing paths, or team-logo files into matches', () {
      const html = '''
        <div class="match-card"><a href="/"><img alt="الأهلي"></a></div>
        <div class="match-card"><a href="/today-matches/"><img alt="الاتحاد"></a></div>
        <div class="match-card"><a href="/wp-content/uploads/club.webp"><img alt="الزمالك"></a></div>
      ''';

      final matches = SirTvService.parseSirMatchList(
        html,
        day: MajedSportDay.today,
        baseUri: Uri.parse('https://tvsiiir.co/today-matches/'),
      );

      expect(matches, isEmpty);
    });

    test('rejects match links outside the Sir TV source hosts', () {
      const html = '''
        <div class="match-card">
          <a href="https://unexpected.example/matches/watch-a-vs-b/">Match</a>
        </div>
      ''';

      expect(
        SirTvService.parseSirMatchList(
          html,
          day: MajedSportDay.today,
          baseUri: Uri.parse('https://tvsiiir.co/today-matches/'),
        ),
        isEmpty,
      );
    });

    test('extracts the dedicated player iframe rather than an advertisement', () {
      const html = '''
        <iframe class="ad-banner" src="https://ads.example/banner"></iframe>
        <div class="match-player">
          <iframe data-src="https://w8.siiir.tv/embed/match-123"></iframe>
        </div>
      ''';

      final playerUri = SirTvService.parseSirPlayerUri(
        html,
        baseUri: Uri.parse('https://tvsiiir.co/matches/watch-match-123/'),
      );

      expect(playerUri.host, 'w8.siiir.tv');
      expect(playerUri.path, '/embed/match-123');
    });

    test('lists a future match even when its player URL is not published yet', () {
      const listing = '''
        <div class="match-card">
          <a href="/matches/al-ahli-jeddah-vs-al-ettifaq-2026-12-15/">
            <img alt="الأهلي"><img alt="الاتفاق">
            <span>18:30</span><span>لم تبدأ بعد</span>
          </a>
        </div>
      ''';
      final matches = SirTvService.parseSirMatchList(
        listing,
        day: MajedSportDay.today,
        baseUri: Uri.parse('https://tvsiiir.co/today-matches/'),
      );
      expect(matches, hasLength(1));
      expect(matches.single.title, 'الأهلي × الاتفاق');
      expect(matches.single.status, MajedSportMatchStatus.upcoming);
      expect(
        () => SirTvService.parseSirPlayerUri(
          '<html><body><p>البث لم يبدأ بعد</p></body></html>',
          baseUri: matches.single.pageUri,
        ),
        throwsFormatException,
      );
    });

    test('uses the match archive only for the selected date and keeps Arabic team names', () {
      const archive = '''
        <main>
          <article><h2><a href="/matches/espanyol-vs-celta-vigo-2026-12-14/">تفاصيل وموعد مباراة إسبانيول و سيلتا فيجو بتاريخ 2026-12-14 في دوري الدوري الإسباني</a></h2></article>
          <article><h2><a href="/matches/al-ahli-jeddah-vs-al-ettifaq-2026-12-15/">تفاصيل وموعد مباراة الأهلي و الاتفاق بتاريخ 2026-12-15 في دوري الدوري السعودي</a></h2></article>
        </main>
      ''';
      final matches = SirTvService.parseSirArchiveMatchList(
        archive,
        day: MajedSportDay.today,
        baseUri: Uri.parse('https://tvsiiir.co/matches/'),
        now: DateTime(2026, 12, 15, 3),
      );
      expect(matches, hasLength(1));
      expect(matches.single.title, 'الأهلي × الاتفاق');
      expect(matches.single.pageUri.path, contains('2026-12-15'));
      expect(
        SirTvService.parseSirArchiveMatchList(
          archive,
          day: MajedSportDay.yesterday,
          baseUri: Uri.parse('https://tvsiiir.co/matches/'),
          now: DateTime(2026, 12, 15, 3),
        ),
        isEmpty,
      );
    });

    test('does not guess an unrelated iframe as the playback target', () {
      const html = '''
        <html><body>
          <iframe id="social-widget" src="https://widgets.example/content"></iframe>
          <iframe id="tracking-frame" src="https://metrics.example/frame"></iframe>
        </body></html>
      ''';

      expect(
        () => SirTvService.parseSirPlayerUri(
          html,
          baseUri: Uri.parse('https://tvsiiir.co/matches/watch-match-123/'),
        ),
        throwsFormatException,
      );
    });

    test('rejects a match page that contains no player target', () {
      expect(
        () => SirTvService.parseSirPlayerUri(
          '<html><body><p>Match details only</p></body></html>',
          baseUri: Uri.parse('https://tvsiiir.co/matches/watch-match-123/'),
        ),
        throwsFormatException,
      );
    });

    test('maps Sir TV yesterday, today, and tomorrow listing routes', () {
      expect(SirTvService.matchesPageUri(MajedSportDay.yesterday).path, '/yesterday-matches/');
      expect(SirTvService.matchesPageUri(MajedSportDay.today).path, '/today-matches/');
      expect(SirTvService.matchesPageUri(MajedSportDay.tomorrow).path, '/tomorrow-matches/');
    });
  });
}
