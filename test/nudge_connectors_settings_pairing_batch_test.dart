import 'dart:io';

import 'package:aram_tv/presentation/assistant/assistant_nudge.dart';
import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';
import 'package:aram_tv/services/cinema/cinema_models.dart';
import 'package:flutter_test/flutter_test.dart';

CinemaWork _work(
  String title, {
  String provider = 'carateen',
  String? poster,
  CinemaCategory category = CinemaCategory.anime,
}) => CinemaWork(
  title: title,
  url: 'https://example.com/${title.hashCode}',
  category: category,
  providerId: provider,
  posterUrl: poster,
);

void main() {
  test('assistant nudge stays 30 seconds', () {
    expect(AssistantNudgePolicy.visibleFor, const Duration(seconds: 30));
    expect(AssistantNudgePolicy.browseDelay, const Duration(minutes: 3));
  });

  test('fake/ad/date cinema cards are removed', () {
    final cleaned = cleanCinemaWorks(<CinemaWork>[
      _work('2026-12-17 شارع الأنمي'),
      _work('انضم الى قناتنا على تيليجرام'),
      _work('إعلان حمل التطبيق الآن'),
      _work('المحقق كونان', poster: 'https://img.example/conan.jpg'),
    ]);
    expect(cleaned.map((w) => w.displayTitle), <String>['المحقق كونان']);
    expect(cleaned.single.posterUrl, 'https://img.example/conan.jpg');
  });

  test('repeated source-logo poster is stripped for real cover lookup', () {
    const logo = 'https://carateen.tv/logo.png';
    final cleaned = cleanCinemaWorks(<CinemaWork>[
      _work('عمل أول', poster: logo),
      _work('عمل ثاني', poster: logo),
      _work('عمل ثالث', poster: logo),
    ]);
    expect(cleaned, hasLength(3));
    expect(cleaned.every((w) => w.posterUrl == null), isTrue);
  });

  test('seasons and episodes merge into the original work', () {
    final cleaned = cleanCinemaWorks(<CinemaWork>[
      _work('ون بيس الموسم الأول الحلقة 1'),
      _work('ون بيس الموسم الثاني الحلقة ٥'),
      _work('One Piece S03E07', provider: 'anime4up'),
      _work('One Piece Season 3 Episode 8', provider: 'anime4up'),
    ]);
    expect(cleaned, hasLength(2));
    expect(
      cleaned.map((w) => w.displayTitle),
      containsAll(<String>['ون بيس', 'One Piece']),
    );
  });

  test('settings has no studio and pairing is golden', () {
    final settings = File(
      'lib/presentation/phone/screens/phone_settings_screen.dart',
    ).readAsStringSync();
    expect(settings, isNot(contains('استوديو')));
    expect(
      File(
        'lib/presentation/phone/screens/studio_hub_screen.dart',
      ).existsSync(),
      isFalse,
    );
    final pairing = File(
      'lib/presentation/phone/screens/phone_pairing_screen.dart',
    ).readAsStringSync();
    expect(pairing, contains('GoldenBackground'));
    expect(pairing, contains('GoldenHeader'));
    expect(pairing, contains('Golden.card'));
    // Pairing behaviour preserved.
    expect(pairing, contains('MobileScanner'));
    expect(pairing, contains('discoverTvs'));
    expect(pairing, contains('_connect(ip, 41820, code)'));
  });
}
