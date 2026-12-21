import 'dart:io';

import 'package:aram_tv/services/news/football_news_service.dart';
import 'package:aram_tv/services/sports/match_notifications_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// إشعارات فخمة: خبر بعنوانه الرئيسي فقط وصورته الحقيقية دون
/// متن أو عبارات إضافية، ومباراة بمتنها، أيقونة/لون ذهبي واهتزاز
/// مميز، بلا مصدر خبر ولا مصدر نتائج، وبلا كسر منع التكرار أو
/// الفلترة أو الافتراضيات. ضغط إشعار الخبر يفتح قارئه.
void main() {
  FootballNewsItem news({
    String summary = 'حسم برشلونة صفقة جديدة لتدعيم هجومه قبل إغلاق '
        'سوق الانتقالات، على أن ينضم اللاعب إلى تدريبات الفريق هذا الأسبوع.',
    String source = 'المنتخب',
    List<String> imageUrls = const <String>[
      'https://example.com/photos/barca-signing.jpg',
    ],
  }) =>
      FootballNewsItem(
        id: 'luxury-1',
        source: source,
        title: 'برشلونة يحسم صفقة جديدة قبل إغلاق السوق',
        summary: summary,
        link: 'https://example.com/luxury-1',
        publishedAt: DateTime(2026, 12, 21, 9),
        imageUrl: imageUrls.isEmpty ? null : imageUrls.first,
        imageUrls: imageUrls,
      );

  group('luxury news notification wording', () {
    test('خبر headline only: no body, no extra phrase, real image', () {
      final text = formatNewsNotification(news());
      expect(text.title, '✦ خبر: برشلونة يحسم صفقة جديدة قبل إغلاق السوق');
      // العنوان الرئيسي المهم فقط: لا متن موسّع ولا سوالف ثانية.
      expect(text.body, isEmpty);
      expect(text.summary, isEmpty);
      expect(text.imageUrl, 'https://example.com/photos/barca-signing.jpg');
      // لا مصدر خبر ولا مصدر نتائج في أي جزء ظاهر.
      final visible = '${text.title} ${text.body} ${text.summary}';
      expect(visible, isNot(contains('المنتخب')));
      expect(visible.toUpperCase(), isNot(contains('ESPN')));
    });

    test('summary never reaches the notification, whatever it says', () {
      for (final summary in <String>[
        'المنتخب - أكد برشلونة إتمام الصفقة رسمياً اليوم.',
        'برشلونة يحسم صفقة جديدة قبل إغلاق السوق',
        '',
      ]) {
        final text = formatNewsNotification(news(summary: summary));
        expect(text.body, isEmpty);
        expect(text.summary, isEmpty);
        expect('${text.title} ${text.body} ${text.summary}',
            isNot(contains('اقرأ التفاصيل')));
      }
    });

    test('logo, svg and credentialed images are rejected for BigPicture', () {
      final logoOnly = formatNewsNotification(news(
        imageUrls: const <String>['https://example.com/site-logo.png'],
      ));
      expect(logoOnly.imageUrl, isNull);

      final skipsToReal = formatNewsNotification(news(
        imageUrls: const <String>[
          'https://example.com/icon.svg',
          'https://user:pass@example.com/photo.jpg',
          'https://example.com/photos/real.jpg',
        ],
      ));
      expect(skipsToReal.imageUrl, 'https://example.com/photos/real.jpg');
    });
  });

  group('luxury match notification wording', () {
    MatchEvent event(MatchEventKind kind) => MatchEvent(
          kind: kind,
          match: MatchSnapshot(
            id: 'luxury-match',
            leagueKey: 'laliga',
            homeTeam: 'Barcelona',
            awayTeam: 'Sevilla',
            kickoffUtc: DateTime.utc(2026, 12, 21, 20),
            state: 'in',
            homeScore: 1,
            awayScore: 0,
          ),
          dedupeKey: 'luxury-$kind',
          scorer: 'Lamine Yamal',
          minuteLabel: "23'",
          scoringTeamIsHome: true,
          homeScore: 1,
          awayScore: 0,
        );

    test('every kind: decorated title, multiline body, league summary', () {
      final titles = <MatchEventKind, String>{
        MatchEventKind.kickoff: '✦ انطلاق المباراة: برشلونة ضد إشبيلية',
        MatchEventKind.goal: '⚽ هـدف! برشلونة ضد إشبيلية',
        MatchEventKind.halftime: '✦ نهاية الشوط الأول: برشلونة ضد إشبيلية',
        MatchEventKind.fulltime: '✦ صافرة النهاية: برشلونة ضد إشبيلية',
      };
      for (final kind in MatchEventKind.values) {
        final text = formatMatchNotification(event(kind));
        expect(text.title, titles[kind], reason: '$kind');
        expect(text.body.split('\n'), hasLength(3), reason: '$kind body');
        expect(text.body, contains('الدوري الإسباني'), reason: '$kind');
        expect(text.body, contains('Aram TV'), reason: '$kind');
        expect(text.summary, 'Aram TV ✦ الدوري الإسباني');
        expect(
            '${text.title} ${text.body}'.toUpperCase(), isNot(contains('ESPN')),
            reason: '$kind hides the results source');
      }
    });

    test('goal keeps scorer, minute, both teams and running score', () {
      final text = formatMatchNotification(event(MatchEventKind.goal));
      expect(text.body, contains('سجّل لامين يامال لصالح برشلونة ضد إشبيلية'));
      expect(text.body, contains('الدقيقة 23'));
      expect(text.body, contains('◆ النتيجة الآن: برشلونة 1 - 0 إشبيلية'));
    });
  });

  group('native luxury presentation', () {
    final luxury = File(
            'android/app/src/main/kotlin/com/aramtv/app/LuxuryNotifications.kt')
        .readAsStringSync();
    final matchNative =
        File('android/app/src/main/kotlin/com/aramtv/app/MatchNotifications.kt')
            .readAsStringSync();
    final mainActivity =
        File('android/app/src/main/kotlin/com/aramtv/app/MainActivity.kt')
            .readAsStringSync();

    test('gold icon/color, BigText, BigPicture, vibration, priority', () {
      expect(luxury, contains('R.drawable.ic_notification_aram'));
      expect(luxury, contains('0xFFC99635'));
      expect(luxury, contains('.setColor(GOLD)'));
      expect(luxury, contains('Notification.BigTextStyle()'));
      expect(luxury, contains('Notification.BigPictureStyle()'));
      expect(luxury, contains('.bigPicture(picture)'));
      expect(luxury, contains('vibrationPattern = vibration'));
      expect(luxury, contains('IMPORTANCE_HIGH'));
      expect(luxury, contains('IMPORTANCE_DEFAULT'));
      expect(luxury, contains('PRIORITY_HIGH'));
      expect(
        File('android/app/src/main/res/drawable/ic_notification_aram.xml')
            .existsSync(),
        isTrue,
      );
    });

    test('image download is bounded and failure cannot block the alert', () {
      expect(luxury, contains('IMAGE_CONNECT_TIMEOUT_MS = 4_000'));
      expect(luxury, contains('IMAGE_READ_TIMEOUT_MS = 4_000'));
      expect(luxury, contains('IMAGE_MAX_BYTES = 2_500_000'));
      expect(luxury, contains('inSampleSize'));
      // الإشعار يصل فوراً، والصورة تحديث صامت لاحق لنفس المعرّف.
      expect(luxury, contains('onlyAlertOnce = false'));
      expect(luxury, contains('onlyAlertOnce = true'));
      expect(luxury.toUpperCase(), isNot(contains('ESPN')));
    });

    test('channels, dedupe and wiring are preserved', () {
      // نفس معرّفي القناتين: اختيار المستخدم في إعدادات النظام يبقى.
      expect(luxury, contains('"football_news"'));
      expect(luxury, contains('"match_alerts"'));
      // منع التكرار الأصلي بمفتاح الحدث كما هو.
      expect(matchNative, contains('seen_event_keys'));
      expect(matchNative, contains('if (!seen.add(eventKey)) return false'));
      // تمرير الصورة والملخص من Dart إلى الأصلي.
      expect(mainActivity, contains('call.argument<String>("imageUrl")'));
      expect(mainActivity, contains('call.argument<String>("summary")'));
      // ضغط إشعار الخبر يحمل معرّفه ورابطه ويفتح قارئه داخل التطبيق.
      expect(luxury, contains('EXTRA_NEWS_ID'));
      expect(luxury, contains('putExtra(EXTRA_NEWS_ID, newsId)'));
      expect(mainActivity, contains('"consumePendingNewsOpen"'));
      expect(mainActivity, contains('invokeMethod("openNews", news)'));
      final shell =
          File('lib/presentation/phone/phone_shell.dart').readAsStringSync();
      expect(shell, contains("call.method == 'openNews'"));
      expect(shell, contains('NewsReaderScreen(item: item!)'));
      // متن فارغ لا يُعرض: لا سطر إضافي تحت عنوان الخبر.
      expect(luxury, contains('if (body.isNotBlank())'));
      expect(luxury, contains('if (summary.isNotBlank())'));
      final newsService = File('lib/services/news/football_news_service.dart')
          .readAsStringSync();
      expect(newsService, contains("'imageUrl': text.imageUrl"));
      expect(newsService, contains("'newsId': item.id"));
      expect(newsService, contains("'newsLink': item.link"));
      // الافتراضيات والفلترة لم تُمسّ: ريال مدريد وبرشلونة فقط.
      expect(const FootballNewsPrefs().clubKeys,
          <String>{'real madrid', 'barcelona'});
      expect(const MatchNotificationPrefs().teamKeys,
          <String>{'real madrid', 'barcelona'});
    });
  });
}
