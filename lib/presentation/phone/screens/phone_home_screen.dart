import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/constants.dart';
import '../../../data/models/models.dart';
import '../../../state/pairing_providers.dart';
import '../../../state/providers.dart';
import '../../widgets/common_widgets.dart';
import '../player/phone_player_screen.dart';
import 'iptv_import_screen.dart';

class PhoneHomeScreen extends ConsumerStatefulWidget {
  const PhoneHomeScreen({super.key});

  @override
  ConsumerState<PhoneHomeScreen> createState() => _PhoneHomeScreenState();
}

class _PhoneHomeScreenState extends ConsumerState<PhoneHomeScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  bool _internetOnly = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final satellites = ref.watch(enabledSatellitesProvider);
    final selectedSat = ref.watch(selectedSatelliteFilterProvider);
    final availableChannels = ref.watch(filteredChannelsProvider);
    final allChannels = ref.watch(allChannelsProvider);
    final internetCount = allChannels
        .where((channel) => channel.transponderId == 'tp_iptv_internet')
        .length;
    final baseChannels = _internetOnly
        ? availableChannels
            .where((channel) => channel.transponderId == 'tp_iptv_internet')
            .toList()
        : availableChannels;
    final query = _query.trim().toLowerCase();
    final channels = query.isEmpty
        ? baseChannels
        : baseChannels
            .where((channel) => channel.name.toLowerCase().contains(query))
            .toList();
    final isPaired =
        ref.watch(pairingConnectionStateProvider).name == 'connected';

    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      AppConstants.appNameAr,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'استيراد قنوات الإنترنت',
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const IptvImportScreen(),
                      ),
                    ),
                    icon: const Icon(
                      Icons.cloud_download_rounded,
                      color: AppColors.accentPrimary,
                    ),
                  ),
                  _CastButton(connected: isPaired),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: TextField(
                controller: _searchController,
                onChanged: (value) => setState(() => _query = value),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'ابحث عن قناة رياضية…',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'مسح البحث',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                        ),
                  filled: true,
                  fillColor: AppColors.backgroundElevated.withOpacity(0.8),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: Colors.white12),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: Colors.white12),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: AppColors.accentPrimary),
                  ),
                ),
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
                    satellite: Satellite(
                      id: '_all',
                      name: 'الكل',
                      orbitalPosition: 0,
                    ),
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
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    label: Text('كل القنوات (${availableChannels.length})'),
                    selected: !_internetOnly,
                    onSelected: (selected) {
                      if (selected) setState(() => _internetOnly = false);
                    },
                  ),
                  ChoiceChip(
                    label: Text('قنوات الإنترنت ($internetCount)'),
                    selected: _internetOnly,
                    onSelected: (selected) {
                      if (selected) {
                        ref.read(selectedSatelliteFilterProvider.notifier).state = null;
                        setState(() => _internetOnly = true);
                      } else {
                        setState(() => _internetOnly = false);
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'القنوات المتاحة',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  Text(
                    '${channels.length} قناة',
                    style: const TextStyle(
                      color: AppColors.accentPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (channels.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                child: Column(
                  children: [
                    const Icon(
                      Icons.live_tv_rounded,
                      color: AppColors.textMuted,
                      size: 42,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      query.isNotEmpty
                          ? 'لم نعثر على قناة بهذا الاسم.'
                          : (_internetOnly
                              ? 'لا توجد قنوات إنترنت ضمن هذا الفلتر. افتح صفحة الاستيراد لتحديث القائمة.'
                              : 'لا توجد قنوات ضمن الفلتر الحالي.'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const IptvImportScreen(),
                        ),
                      ),
                      icon: const Icon(Icons.cloud_download_rounded),
                      label: const Text('جلب / تحديث قنوات الإنترنت'),
                    ),
                  ],
                ),
              ),
            )
          else
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final channel = channels[index];
                  final isInternet = channel.transponderId == 'tp_iptv_internet';
                  final logoUrl = channel.logoUrl?.trim();
                  final fallbackLogo = Container(
                    color: AppColors.backgroundPanel,
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.live_tv_rounded,
                      color: AppColors.accentPrimary,
                      size: 25,
                    ),
                  );

                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    child: Container(
                      decoration: BoxDecoration(
                        color: AppColors.backgroundElevated.withOpacity(0.52),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                        leading: ClipRRect(
                          borderRadius: BorderRadius.circular(9),
                          child: SizedBox(
                            width: 48,
                            height: 48,
                            child: (logoUrl == null || logoUrl.isEmpty)
                                ? fallbackLogo
                                : Image.network(
                                    logoUrl,
                                    fit: BoxFit.contain,
                                    errorBuilder: (_, __, ___) => fallbackLogo,
                                  ),
                          ),
                        ),
                        title: Text(
                          channel.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Text(
                          isInternet
                              ? 'بث عبر الإنترنت · ${channel.category.labelAr}'
                              : channel.category.labelAr,
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                        trailing: const Icon(
                          Icons.play_circle_outline_rounded,
                          color: AppColors.accentPrimary,
                          size: 28,
                        ),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => PhonePlayerScreen(initialChannelId: channel.id),
                          ),
                        ),
                      ),
                    ),
                  );
                },
                childCount: channels.length,
              ),
            ),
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
          Icon(
            Icons.cast_connected_rounded,
            size: 16,
            color: connected ? AppColors.accentPrimary : AppColors.textMuted,
          ),
          const SizedBox(width: 6),
          Text(
            connected ? 'متصل بالتلفاز' : 'غير مرتبط',
            style: TextStyle(
              fontSize: 11,
              color: connected ? AppColors.accentPrimary : AppColors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}
