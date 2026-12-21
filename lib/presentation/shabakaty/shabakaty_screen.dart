import 'package:flutter/material.dart';

import '../../services/cinema/cinema_catalog_connectors.dart';
import '../../services/cinema/cinema_catalog_loader.dart';
import '../../services/cinema/cinema_models.dart';
import '../cinema/cinema_screen.dart';

/// Shabakaty is rendered with Aram's native poster grid and native player.
/// The source connector supplies catalogue metadata and direct media URLs;
/// the site page itself is never shown in this section.
class ShabakatyScreen extends StatelessWidget {
  const ShabakatyScreen({super.key, required this.isTv, this.isActive = true});

  final bool isTv;
  final bool isActive;

  /// Retained as source identity; this URL is not loaded into a visible WebView.
  static const String homeUrl = 'https://cinemana.shabakaty.com/home';

  static final ValueNotifier<bool> phoneBottomBarVisible =
      ValueNotifier<bool>(true);
  static final ValueNotifier<bool> tvRailVisible = ValueNotifier<bool>(true);

  static const List<CinemaCategory> _categories = <CinemaCategory>[
    CinemaCategory.movie,
    CinemaCategory.series,
    CinemaCategory.anime,
  ];

  static List<CinemaCatalogConnector> _connectorsForCategory(
    CinemaCategory category,
  ) => CinemaCatalogConnectors.all
      .where((connector) =>
          connector.id == 'cinemana' && connector.supports(category))
      .toList(growable: false);

  static final CinemaCatalogLoader _catalogLoader = CinemaCatalogLoader(
    connectorsFor: _connectorsForCategory,
  );

  @override
  Widget build(BuildContext context) => CinemaCatalogScreen(
        isTv: isTv,
        isActive: isActive,
        catalogLoader: _catalogLoader,
        allowedCategories: _categories,
        sectionTitle: 'شبكتي',
        sectionSubtitle: 'أفلام • مسلسلات • أنمي',
        providerIds: const <String>['cinemana'],
        autoRefreshInterval: const Duration(minutes: 5),
        phoneBottomBarVisibility: phoneBottomBarVisible,
      );
}
