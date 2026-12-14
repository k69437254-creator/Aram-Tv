import 'package:flutter_test/flutter_test.dart';
import 'package:aram_tv/services/sports/majed_sport_ad_filter.dart';

void main() {
  group('MajedSportAdFilter', () {
    test('parses domain blocking rules from EasyList format', () {
      final rule = MajedSportAdFilter.parseDomainRule(
        '||ads.example.test^\$script,third-party',
      );
      expect(rule, isNotNull);
      expect(rule!.domain, 'ads.example.test');
      expect(rule.exception, isFalse);
    });

    test('parses allow exceptions and ignores path rules', () {
      final exception = MajedSportAdFilter.parseDomainRule(
        '@@||media.example.test^\$media',
      );
      final pathRule = MajedSportAdFilter.parseDomainRule(
        '||cdn.example.test/ads/banner.js^',
      );
      expect(exception, isNotNull);
      expect(exception!.domain, 'media.example.test');
      expect(exception.exception, isTrue);
      expect(pathRule, isNull);
    });

    test('blocks common third-party ad domains using built-in rules', () {
      final filter = MajedSportAdFilter.forTesting();
      expect(filter.shouldBlock(Uri.parse('https://pagead2.googlesyndication.com/pagead/js/ads.js')), isTrue);
      expect(filter.shouldBlock(Uri.parse('https://yallashot.cyou/player/sample-match/')), isFalse);
    });

    test('parses AdGuard hosts-file entries', () {
      final filter = MajedSportAdFilter.forTesting(
        filterText: '0.0.0.0 ads-host.example.test tracker.example.test\n127.0.0.1 metrics.example.test\n',
      );
      expect(filter.shouldBlock(Uri.parse('https://ads-host.example.test/banner.js')), isTrue);
      expect(filter.shouldBlock(Uri.parse('https://sub.tracker.example.test/pixel')), isTrue);
      expect(filter.shouldBlock(Uri.parse('https://metrics.example.test/pixel')), isTrue);
    });

    test('blocks a listed domain and its subdomains', () {
      final filter = MajedSportAdFilter.forTesting(filterText: '||ads.example.test^\n');
      expect(filter.shouldBlock(Uri.parse('https://ads.example.test/ad.js')), isTrue);
      expect(filter.shouldBlock(Uri.parse('https://sub.ads.example.test/ad.js')), isTrue);
      expect(filter.shouldBlock(Uri.parse('https://notads.example.test/ad.js')), isFalse);
    });

    test('honors filter exceptions and protects the Majed player', () {
      final filter = MajedSportAdFilter.forTesting(
        filterText: '||ads.example.test^\n@@||ads.example.test^\$document\n',
      );
      expect(filter.shouldBlock(Uri.parse('https://ads.example.test/ad.js')), isFalse);
      expect(filter.shouldBlock(Uri.parse('https://yallashot.cyou/player/sample-match/')), isFalse);
    });

    test('keeps official match and player hosts allowed even if a remote list flags them', () {
      final filter = MajedSportAdFilter.forTesting(
        filterText: '||majedsport.lat^\n||yallashot.cyou^\n||yallashot.surf^\n',
      );
      expect(
        filter.shouldBlock(Uri.parse('https://majedsport.lat/matches-today/')),
        isFalse,
      );
      expect(
        filter.shouldBlock(Uri.parse('https://yallashot.cyou/player/match/')),
        isFalse,
      );
      expect(
        filter.shouldBlock(Uri.parse('https://yallashot.surf/player/match/')),
        isFalse,
      );
      expect(
        filter.shouldBlockEmbeddedDocument(Uri.parse('https://yallashot.cyou/player/match/')),
        isFalse,
      );
      expect(
        filter.shouldBlockPlayerSubresource(Uri.parse('https://yallashot.cyou/assets/player.js')),
        isFalse,
      );
      expect(
        filter.shouldBlockPlayerSubresource(Uri.parse('https://yallashot.surf/assets/player.js')),
        isFalse,
      );
    });

    test('honors filter exceptions for embedded documents on known ad hosts', () {
      final filter = MajedSportAdFilter.forTesting(
        filterText: '@@||doubleclick.net^\n',
      );
      expect(
        filter.shouldBlockEmbeddedDocument(Uri.parse('https://doubleclick.net/frame')),
        isFalse,
      );
    });

    test('allows player frames and scripts needed by anti-adblock providers', () {
      final filter = MajedSportAdFilter.forTesting(
        filterText: '||stream-host.example.test^\n'
            '||doubleclick.net^\n',
      );
      expect(
        filter.shouldBlockEmbeddedDocument(
          Uri.parse('https://stream-host.example.test/embed/player'),
        ),
        isFalse,
      );
      expect(
        filter.shouldBlockEmbeddedDocument(
          Uri.parse('https://doubleclick.net/frame'),
        ),
        isFalse,
      );
      expect(
        filter.shouldBlockPlayerSubresource(
          Uri.parse('https://doubleclick.net/ad.js'),
        ),
        isFalse,
      );
      expect(
        filter.shouldBlockPlayerSubresource(
          Uri.parse('https://pagead2.googlesyndication.com/pagead/js/ads.js'),
        ),
        isFalse,
      );
    });

    test('never blocks common video and HLS media resources', () {
      final filter = MajedSportAdFilter.forTesting(filterText: '||stream-adlisted.example.test^\n');
      expect(filter.shouldBlock(Uri.parse('https://stream-adlisted.example.test/live/index.m3u8')), isFalse);
      expect(filter.shouldBlock(Uri.parse('https://stream-adlisted.example.test/segment-001.ts')), isFalse);
      expect(filter.shouldBlock(Uri.parse('https://stream-adlisted.example.test/video.mp4')), isFalse);
    });

    test('protects Sir TV portal hosts from remote blocklist rules', () {
      final filter = MajedSportAdFilter.forTesting(
        filterText: '||tvsiiir.co^\n||www.tvsiiir.co^\n||w8.siiir.tv^\n',
      );
      expect(filter.shouldBlock(Uri.parse('https://tvsiiir.co/')), isFalse);
      expect(filter.shouldBlock(Uri.parse('https://www.tvsiiir.co/matches-today/')), isFalse);
      expect(filter.shouldBlock(Uri.parse('https://w8.siiir.tv/')), isFalse);
    });
  });
}
