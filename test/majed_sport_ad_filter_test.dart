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

      expect(
        filter.shouldBlock(
          Uri.parse('https://pagead2.googlesyndication.com/pagead/js/ads.js'),
        ),
        isTrue,
      );
      expect(
        filter.shouldBlock(
          Uri.parse('https://yallashot.cyou/player/sample-match/'),
        ),
        isFalse,
      );
    });

    test('blocks a listed domain and its subdomains', () {
      final filter = MajedSportAdFilter.forTesting(
        filterText: '||ads.example.test^\n',
      );

      expect(
        filter.shouldBlock(Uri.parse('https://ads.example.test/ad.js')),
        isTrue,
      );
      expect(
        filter.shouldBlock(Uri.parse('https://sub.ads.example.test/ad.js')),
        isTrue,
      );
      expect(
        filter.shouldBlock(Uri.parse('https://notads.example.test/ad.js')),
        isFalse,
      );
    });

    test('honors filter exceptions and protects the Majed player', () {
      final filter = MajedSportAdFilter.forTesting(
        filterText: '||ads.example.test^\n'
            '@@||ads.example.test^\$document\n',
      );

      expect(
        filter.shouldBlock(Uri.parse('https://ads.example.test/ad.js')),
        isFalse,
      );
      expect(
        filter.shouldBlock(
          Uri.parse('https://yallashot.cyou/player/sample-match/'),
        ),
        isFalse,
      );
    });

    test('never blocks common video and HLS media resources', () {
      final filter = MajedSportAdFilter.forTesting(
        filterText: '||stream-adlisted.example.test^\n',
      );

      expect(
        filter.shouldBlock(
          Uri.parse('https://stream-adlisted.example.test/live/index.m3u8'),
        ),
        isFalse,
      );
      expect(
        filter.shouldBlock(
          Uri.parse('https://stream-adlisted.example.test/segment-001.ts'),
        ),
        isFalse,
      );
      expect(
        filter.shouldBlock(
          Uri.parse('https://stream-adlisted.example.test/video.mp4'),
        ),
        isFalse,
      );
    });
  });
}
