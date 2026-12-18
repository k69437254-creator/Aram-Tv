import 'package:flutter_test/flutter_test.dart';
import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';
import 'package:aram_tv/services/cinema/cinema_models.dart';
import 'package:aram_tv/services/cinema/cinema_source_registry.dart';

void main() {
  group('Cinema source registry', () {
    test('registers all 39 catalog entries with unique stable identifiers', () {
      expect(CinemaSourceRegistry.all, hasLength(39));
      expect(CinemaSourceRegistry.all.map((entry) => entry.id).toSet(), hasLength(39));
      expect(
        CinemaSourceRegistry.all.map((entry) => entry.id),
        containsAll(<String>['akwam', 'dima-toon', 'egywatch', 'animerift']),
      );
    });

    test('never reports a source supported without a real connector', () {
      for (final source in CinemaSourceRegistry.all) {
        expect(
          source.isSupported,
          source.connector != null && source.status == CinemaSourceStatus.supported,
          reason: 'Capability mismatch for ' + source.id,
        );
        if (source.status == CinemaSourceStatus.supported) {
          expect(source.connector, isNotNull, reason: source.id);
        } else {
          expect(source.connector, isNull, reason: source.id);
        }
      }
    });

    test('only connectors registered by Dart are supported', () {
      expect(
        CinemaSourceRegistry.supported.map((source) => source.id).toSet(),
        equals(<String>{'akwam', 'dima-toon'}),
      );
      expect(CinemaCatalogConnectors.all, hasLength(2));
    });

    test('API-bound sources are explicitly incomplete', () {
      final source = CinemaSourceRegistry.byId('egywatch');
      expect(source, isNotNull);
      expect(source!.isSupported, isFalse);
      expect(source.status, CinemaSourceStatus.incomplete);
      expect(source.technicalNote, contains('API'));
    });

    test('category registry retains unsupported status', () {
      final movieSources = CinemaSourceRegistry.forCategory(CinemaCategory.movie);
      expect(movieSources, isNotEmpty);
      expect(movieSources.any((source) => source.id == 'akwam' && source.isSupported), isTrue);
      expect(movieSources.any((source) => source.id == 'youtube' && !source.isSupported), isTrue);
    });
  });
}
