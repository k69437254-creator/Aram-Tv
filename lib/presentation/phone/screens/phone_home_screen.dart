import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/constants.dart';
import '../../../data/models/models.dart';
import '../../../state/pairing_providers.dart';
import '../../../state/providers.dart';
import '../../widgets/common_widgets.dart';
import '../player/phone_player_screen.dart';

class PhoneHomeScreen extends ConsumerWidget {
  const PhoneHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final satellites = ref.watch(enabledSatellitesProvider);
    final selectedSat = ref.watch(selectedSatelliteFilterProvider);
    final channels = ref.watch(filteredChannelsProvider);
    final favorites = ref.watch(favoriteChannelsProvider);
    final isPaired =
        ref.watch(pairingConnectionStateProvider).name == 'connected';

    final byCategory = <ChannelCategory, List<Channel>>{};
    for (final c in channels) {
      byCategory.putIfAbsent(c.category, () => []).add(c);
    }

    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(
                children: [
                  Text(AppConstants.appNameAr,
                      style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary)),
                  const Spacer(),
                  _CastButton(connected: isPaired),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 52,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                children: [
                  SatelliteTile(
                    satellite: Satellite(id: '_all', name: 'الكل', orbitalPosition: 0),
                    selected: selectedSat == null,
                    onTap: () => ref
                        .read(selectedSatelliteFilterProvider.notifier)
                        .state = null,
                  ),
                  for (final s in satellites)
                    SatelliteTile(
                      satellite: s,
                      selected: selectedSat == s.id,
                      onTap: () => ref
                          .read(selectedSatelliteFilterProvider.notifier)
                          .state = s.id,
                    ),
                ],
              ),
            ),
          ),
          if (favorites.isNotEmpty)
            _CategoryRow(title: 'المفضلة', channels: favorites),
          for (final entry in byCategory.entries)
            _CategoryRow(title: entry.key.labelAr, channels: entry.value),
          const SliverToBoxAdapter(child: SizedBox(height: 110)),
        ],
      ),
    );
  }
}

class _CastButton extends StatelessWidget {
  const _CastButton({required this.connected});
  final bool connected;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: connected
            ? AppColors.accentPrimary.withOpacity(0.18)
            : Colors.white10,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Icon(Icons.cast_connected_rounded,
              size: 16,
              color: connected ? AppColors.accentPrimary : AppColors.textMuted),
          const SizedBox(width: 6),
          Text(
            connected ? 'متصل بالتلفاز' : 'غير مرتبط',
            style: TextStyle(
                fontSize: 11,
                color: connected ? AppColors.accentPrimary : AppColors.textMuted),
          ),
        ],
      ),
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({required this.title, required this.channels});
  final String title;
  final List<Channel> channels;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(title,
                  style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary)),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 150,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: channels.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, i) {
                  final c = channels[i];
                  return ChannelCard(
                    channel: c,
                    onTap: () {
                      Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => PhonePlayerScreen(initialChannelId: c.id),
                      ));
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
