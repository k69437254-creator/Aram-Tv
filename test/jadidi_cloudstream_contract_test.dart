import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';
import 'package:aram_tv/services/cinema/cinema_models.dart';
import 'package:aram_tv/services/cinema/cinema_source_registry.dart';
import 'package:aram_tv/services/cinema/cloudstream_cinema_bridge.dart';

String _read(String path) => File(path).readAsStringSync();

void main() {
  test('Jadidi is a separate phone and TV shell section', () {
    final phone = _read('lib/presentation/phone/phone_shell.dart');
    final tv = _read('lib/presentation/tv/tv_shell.dart');
    expect(phone, contains("labelKey: 'new_section'"));
    expect(phone, contains("tab(5, () => CinemaScreen("));
    expect(tv, contains("label: 'جديدي'"));
    expect(tv, contains('tab(7, () => CinemaScreen('));
    expect(cinemaExperimentalProviderIds, hasLength(13));
    expect(cinemaStandardProviderIds, isNot(containsAll(cinemaExperimentalProviderIds)));
    final assistant = _read('lib/services/assistant/assistant_cinema_finder.dart');
    expect(assistant, contains('providerIds: cinemaStandardProviderIds.toSet()'));
  });

  test('all Jadidi providers use native CloudStream connectors', () {
    final experimental = CinemaSourceRegistry.all
        .where((entry) => isExperimentalCinemaProvider(entry.id))
        .toList();
    expect(experimental, hasLength(13));
    expect(CloudStreamCinemaCatalogConnector.all, hasLength(13));
    for (final source in experimental) {
      expect(source.connector, isA<CloudStreamCinemaCatalogConnector>(), reason: source.id);
      expect(source.isSupported, isTrue, reason: source.id);
    }
    expect(CinemaCatalogConnectors.all, hasLength(52));
  });

  test('CloudStream has browse/search/details/resolve but no internal WebView for Jadidi', () {
    final dartBridge = _read('lib/services/cinema/cloudstream_cinema_bridge.dart');
    final nativeBridge = _read('android/app/src/main/kotlin/com/aramtv/app/cloudstream/CloudStreamCinemaBridge.kt');
    final details = _read('lib/presentation/cinema/cinema_details_screen.dart');
    final runtime = _read('android/app/src/main/kotlin/com/aramtv/app/cloudstream/CloudStreamCinemaRuntime.kt');
    expect(dartBridge, contains("_channel.invokeMapMethod<String, dynamic>(method, arguments)"));
    expect(nativeBridge, contains('"browse", "search"'));
    expect(nativeBridge, contains('runtime.browse(activity, providerId, category, page)'));
    expect(nativeBridge, contains('runtime.search(activity, providerId, category, query, page)'));
    expect(runtime, contains('declaredRequests.ifEmpty'));
    expect(runtime, contains('MainPageRequest(it.name, it.data, it.horizontalImages)'));
    expect(details, contains('isExperimentalCinemaProvider(details.work.providerId)'));
    expect(details, contains('isExperimentalCinemaProvider(widget.work.providerId)'));
    expect(details, contains('isExperimentalCinemaProvider(details.work.providerId)) return recovered'));
    expect(_read('lib/services/cinema/cinema_catalog_connectors.dart'), contains('isAllowedCinemaWorkUrl'));
    expect(isAllowedCinemaWorkUrl('meowtv://movie/123', 'meowtv'), isTrue);
    expect(isAllowedCinemaWorkUrl('javascript:alert(1)', 'meowtv'), isFalse);
    expect(isAllowedCinemaWorkUrl('meowtv://movie/123', 'cinemabox'), isFalse);
    expect(nativeBridge, contains('isAllowedPluginPageUrl'));
  });

  test('experimental .cs3 catalog is pinned and SHA-256 protected', () {
    final runtime = _read('android/app/src/main/kotlin/com/aramtv/app/cloudstream/CloudStreamCinemaRuntime.kt');
    expect(runtime, contains('5688491841ebc2799ec4fdea0a9ac19efa0ff21c'));
    expect(runtime, contains('EXPERIMENTAL_PLUGIN_CATALOG'));
    expect(runtime, contains('SHA-256'));
    expect(runtime, contains(r'mo7AmMeD64/cs-ar/$CS_AR_COMMIT/repo/'));
  });
}
