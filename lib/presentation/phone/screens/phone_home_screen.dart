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
  final FocusNode _searchFocusNode = FocusNode();
  bool _searchVisible = false;
  String _query = '';
  bool _internetOnly = false;
  bool _favoritesOnly = false;

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  Future<void> _openIptvImport() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const IptvImportScreen()));
    if (!mounted) return;
    ref.read(selectedSatelliteFilterProvider.notifier).state = null;
    _searchController.clear();
    setState(() {
      _query = '';
      _internetOnly = false;
      _favoritesOnly = false;
    });
  }

  Future<void> _toggleFavorite(Channel channel) async {
    final stored = ref.read(channelRepoProvider).getById(channel.id);
    if (stored == null) return;

    final wasFavorite = stored.isFavorite;
    try {
      stored.isFavorite = !wasFavorite;
      await stored.save();
      if (!mounted) return;
      ref.read(dataRevisionProvider.notifier).state++;
    } catch (_) {
      stored.isFavorite = wasFavorite;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر تحديث المفضلة. حاول مرة أخرى.')),
      );
    }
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
    final internetChannels =
        allChannels
            .where((channel) => channel.transponderId == 'tp_iptv_internet')
            .toList()
          ..sort((a, b) {
            final aBuiltIn = a.id.startsWith('ch_');
            final bBuiltIn = b.id.startsWith('ch_');
            if (aBuiltIn != bBuiltIn) return aBuiltIn ? -1 : 1;
            return aBuiltIn
                ? a.sortOrder.compareTo(b.sortOrder)
                : b.sortOrder.compareTo(a.sortOrder);
          });
    final query = _query.trim().toLowerCase();
    final favoriteChannels = allChannels
        .where((channel) => channel.isFavorite)
        .toList();

    final List<Channel> baseChannels;
    if (_favoritesOnly) {
      baseChannels = favoriteChannels;
    } else if (_internetOnly) {
      baseChannels = internetChannels;
    } else if (query.isNotEmpty) {
      baseChannels = allChannels;
    } else {
      baseChannels = availableChannels;
    }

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
                    tooltip: _searchVisible
                        ? 'إغلاق البحث'
                        : 'البحث عن القنوات',
                    onPressed: () {
                      if (_searchVisible) {
                        _searchFocusNode.unfocus();
                        _searchController.clear();
                        setState(() {
                          _searchVisible = false;
                          _query = '';
                          _internetOnly = false;
                          _favoritesOnly = false;
                        });
                      } else {
                        setState(() => _searchVisible = true);
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted && _searchVisible) {
                            _searchFocusNode.requestFocus();
                          }
                        });
                      }
                    },
                    icon: Icon(
                      _searchVisible
                          ? Icons.close_rounded
                          : Icons.search_rounded,
                      color: AppColors.accentPrimary,
                    ),
                  ),
                  IconButton(
                    tooltip: 'استيراد قنوات الإنترنت',
                    onPressed: _openIptvImport,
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
          if (_searchVisible)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: TextField(
                  controller: _searchController,
                  focusNode: _searchFocusNode,
                  onChanged: (value) {
                    if (value.trim().isNotEmpty) {
                      ref.read(selectedSatelliteFilterProvider.notifier).state =
                          null;
                    }
                    setState(() {
                      _query = value;
                      _internetOnly = false;
                      _favoritesOnly = false;
                    });
                  },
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
                      borderSide: const BorderSide(
                        color: AppColors.accentPrimary,
                      ),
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
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                children: [
                  SatelliteTile(
                    satellite: Satellite(
                      id: '_all',
                      name: 'الكل',
                      orbitalPosition: 0,
                    ),
                    selected: selectedSat == null,
                    onTap: () {
                      ref.read(selectedSatelliteFilterProvider.notifier).state =
                          null;
                      setState(() {
                        _internetOnly = false;
                        _favoritesOnly = false;
                      });
                    },
                  ),
                  for (final s in satellites)
                    SatelliteTile(
                      satellite: s,
                      selected: selectedSat == s.id,
                      onTap: () {
                        ref
                                .read(selectedSatelliteFilterProvider.notifier)
                                .state =
                            s.id;
                        setState(() {
                          _internetOnly = false;
                          _favoritesOnly = false;
                        });
                      },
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
                    label: Text('كل القنوات (${allChannels.length})'),
                    selected:
                        selectedSat == null &&
                        !_internetOnly &&
                        !_favoritesOnly,
                    onSelected: (selected) {
                      if (selected) {
                        ref
                                .read(selectedSatelliteFilterProvider.notifier)
                                .state =
                            null;
                        setState(() {
                          _internetOnly = false;
                          _favoritesOnly = false;
                        });
                      }
                    },
                  ),
                  ChoiceChip(
                    label: Text('قنوات الإنترنت ($internetCount)'),
                    selected: _internetOnly && !_favoritesOnly,
                    onSelected: (selected) {
                      if (selected) {
                        ref
                                .read(selectedSatelliteFilterProvider.notifier)
                                .state =
                            null;
                        setState(() {
                          _internetOnly = true;
                          _favoritesOnly = false;
                        });
                      }
                    },
                  ),
                  ChoiceChip(
                    label: Text('المفضلة (${favoriteChannels.length})'),
                    selected: _favoritesOnly,
                    onSelected: (selected) {
                      setState(() {
                        _favoritesOnly = selected;
                        if (selected) _internetOnly = false;
                      });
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
                  Expanded(
                    child: Text(
                      _favoritesOnly
                          ? 'قنوات المفضلة'
                          : (query.isNotEmpty
                                ? 'نتائج البحث'
                                : 'القنوات المتاحة'),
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
                          ? 'لم نعثر على قناة تطابق البحث.'
                          : (_favoritesOnly
                                ? 'لم تضف أي قناة إلى المفضلة بعد.'
                                : (_internetOnly
                                      ? 'لا توجد قنوات إنترنت ضمن هذا الفلتر. افتح صفحة الاستيراد لتحديث القائمة.'
                                      : 'لا توجد قنوات ضمن الفلتر الحالي.')),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _openIptvImport,
                      icon: const Icon(Icons.cloud_download_rounded),
                      label: const Text('جلب / تحديث قنوات الإنترنت'),
                    ),
                  ],
                ),
              ),
            )
          else
            SliverList(
              delegate: SliverChildBuilderDelegate((context, index) {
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
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppColors.backgroundElevated.withOpacity(0.52),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 3,
                      ),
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
                      trailing: IconButton(
                        tooltip: channel.isFavorite
                            ? 'إزالة من المفضلة'
                            : 'إضافة إلى المفضلة',
                        onPressed: () => _toggleFavorite(channel),
                        icon: Icon(
                          channel.isFavorite
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          color: channel.isFavorite
                              ? Colors.redAccent
                              : AppColors.textMuted,
                          size: 24,
                        ),
                      ),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              PhonePlayerScreen(initialChannelId: channel.id),
                        ),
                      ),
                    ),
                  ),
                );
              }, childCount: channels.length),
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
