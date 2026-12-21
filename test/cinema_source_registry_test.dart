import 'package:flutter_test/flutter_test.dart';
import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';
import 'package:aram_tv/services/cinema/cinema_models.dart';
import 'package:aram_tv/services/cinema/cinema_source_registry.dart';

void main() {
  group('Cinema source registry', () {
    test('registers all 52 catalog entries with unique stable identifiers', () {
      expect(CinemaSourceRegistry.all, hasLength(52));
      expect(
        CinemaSourceRegistry.all.map((entry) => entry.id).toSet(),
        hasLength(52),
      );
      expect(
        CinemaSourceRegistry.all.map((entry) => entry.id),
        containsAll(<String>['akwam', 'dima-toon', 'egywatch', 'animerift']),
      );
    });

    test('never reports a source supported without a real connector', () {
      for (final source in CinemaSourceRegistry.all) {
        expect(
          source.isSupported,
          source.connector != null &&
              source.status == CinemaSourceStatus.supported,
          reason: 'Capability mismatch for ' + source.id,
        );
        // All 52 providers must have exactly one registered connector.
        // `incomplete` means upstream auth/region/anti-bot limitations remain,
        // not that the source name was left without an implementation.
        expect(source.connector, isNotNull, reason: source.id);
        if (source.status == CinemaSourceStatus.incomplete) {
          expect(source.isSupported, isFalse, reason: source.id);
        }
      }
    });

    test('every catalogue provider has exactly one Dart connector', () {
      expect(CinemaCatalogConnectors.all, hasLength(52));
      expect(
        CinemaCatalogConnectors.all.map((entry) => entry.id).toSet(),
        hasLength(52),
      );
      expect(
        CinemaCatalogConnectors.all.map((entry) => entry.id).toSet(),
        equals(cinemaProviders.map((provider) => provider.id).toSet()),
      );
      expect(CinemaSourceRegistry.supported, isNotEmpty);
    });

    test('API-bound sources are explicitly incomplete', () {
      final source = CinemaSourceRegistry.byId('egywatch');
      expect(source, isNotNull);
      expect(source!.isSupported, isFalse);
      expect(source.status, CinemaSourceStatus.incomplete);
      expect(source.technicalNote, contains('API'));
    });

    test('category registry retains unsupported status', () {
      final movieSources = CinemaSourceRegistry.forCategory(
        CinemaCategory.movie,
      );
      expect(movieSources, isNotEmpty);
      expect(
        movieSources.any(
          (source) => source.id == 'akwam' && source.isSupported,
        ),
        isTrue,
      );
      expect(
        movieSources.any(
          (source) => source.id == 'youtube' && !source.isSupported,
        ),
        isTrue,
      );
    });
  });
}
