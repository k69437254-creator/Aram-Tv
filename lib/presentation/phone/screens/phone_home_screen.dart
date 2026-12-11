import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/constants.dart';
import '../../../data/models/models.dart';
import '../../../state/pairing_providers.dart';
import '../../../state/providers.dart';
import '../../widgets/common_widgets.dart';
import '../player/phone_player_screen.dart';
import '../../matches/match_guide_screen.dart';
import 'iptv_import_screen.dart';

class PhoneHomeScreen extends ConsumerStatefulWidget {
  const PhoneHomeScreen({super.key});

  @override
  ConsumerState<PhoneHomeScreen> createState() => _PhoneHomeScreenState();
}

class _PhoneHomeScreenState extends ConsumerState<PhoneHomeScreen> {
  bool _internetOnly = false;
  bool _favoritesOnly = false;


  Future<void> _openIptvImport() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const IptvImportScreen()));
    if (!mounted) return;
    ref.read(selectedSatelliteFilterProvider.notifier).state = null;
    setState(() {
      _internetOnly = false;
      _favoritesOnly = false;
    });
  }

  Future<void> _openMatchGuide() async {
    FocusManager.instance.primaryFocus?.unfocus();
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const MatchGuideScreen(),
      ),
    );
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
  }

  Future<void> _openChannelSearch(List<Channel> channels) async {
    final selected = await showSearch<Channel?>(
      context: context,
      useRootNavigator: true,
      delegate: _ChannelSearchDelegate(channels: channels),
    );
    FocusManager.instance.primaryFocus?.unfocus();
    if (!mounted || selected == null) return;

    await _openChannelPlayer(selected.id);
  }

  Future<void> _openChannelPlayer(String channelId) async {
    // Clear lingering focus from the search field or another hidden tab.
    FocusManager.instance.primaryFocus?.unfocus();
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PhonePlayerScreen(initialChannelId: channelId),
      ),
    );
    if (!mounted) return;

    // Route pop can restore focus to an underlying TextField; dismiss it again.
    FocusManager.instance.primaryFocus?.unfocus();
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
    final storedChannels = ref.watch(allChannelsProvider);
    final allChannels = storedChannels
        .where((channel) => channel.transponderId != 'tp_aram_servers')
        .toList();
    final availableChannels = ref
        .watch(filteredChannelsProvider)
        .where((channel) => channel.transponderId != 'tp_aram_servers')
        .toList();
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
    final favoriteChannels = allChannels
        .where((channel) => channel.isFavorite)
        .toList();

    final List<Channel> channels;
    if (_favoritesOnly) {
      channels = favoriteChannels;
    } else if (_internetOnly) {
      channels = internetChannels;
    } else {
      channels = availableChannels;
    }

    final isPaired =
        ref.watch(pairingConnectionStateProvider).name == 'connected';

    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 13, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          AppConstants.appNameAr,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.25,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 1),
                        const Text(
                          'مكتبة المشاهدة الذكية',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w500,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'البحث عن القنوات',
                    onPressed: () => unawaited(_openChannelSearch(allChannels)),
                    icon: const Icon(
                      Icons.search_rounded,
                      color: AppColors.accentPrimary,
                    ),
                  ),
                  IconButton(
                    tooltip: 'دليل المباريات والقنوات',
                    onPressed: () => unawaited(_openMatchGuide()),
                    icon: const Icon(
                      Icons.sports_soccer_rounded,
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
                      _favoritesOnly ? 'قنوات المفضلة' : 'القنوات المتاحة',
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
                      _favoritesOnly
                          ? 'لم تضف أي قناة إلى المفضلة بعد.'
                          : (_internetOnly
                                ? 'لا توجد قنوات إنترنت ضمن هذا الفلتر. افتح صفحة الاستيراد لتحديث القائمة.'
                                : 'لا توجد قنوات ضمن الفلتر الحالي.'),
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
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF172433), Color(0xFF0D1420)],
                      ),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: AppColors.goldHairline.withOpacity(0.28),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.20),
                          blurRadius: 17,
                          offset: const Offset(0, 7),
                        ),
                      ],
                    ),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 3,
                      ),
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(13),
                        child: SizedBox(
                          width: 54,
                          height: 54,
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
                              ? AppColors.accentGold
                              : AppColors.textMuted,
                          size: 23,
                        ),
                      ),
                      onTap: () => _openChannelPlayer(channel.id),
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


/// شاشة بحث مستقلة؛ تتجنب إدراج TextField مع autofocus داخل Sliver متغير.
class _ChannelSearchDelegate extends SearchDelegate<Channel?> {
  _ChannelSearchDelegate({required this.channels});

  final List<Channel> channels;

  @override
  String get searchFieldLabel => 'ابحث عن قناة رياضية…';

  @override
  List<Widget> buildActions(BuildContext context) {
    if (query.isEmpty) return const <Widget>[];
    return [
      IconButton(
        tooltip: 'مسح البحث',
        onPressed: () => query = '',
        icon: const Icon(Icons.clear_rounded),
      ),
    ];
  }

  @override
  Widget buildLeading(BuildContext context) {
    return IconButton(
      tooltip: 'رجوع',
      icon: const Icon(Icons.arrow_back_rounded),
      onPressed: () => close(context, null),
    );
  }

  @override
  Widget buildSuggestions(BuildContext context) => _buildMatches(context);

  @override
  Widget buildResults(BuildContext context) => _buildMatches(context);

  Widget _buildMatches(BuildContext context) {
    final term = query.trim().toLowerCase();
    if (term.isEmpty) {
      return const Center(
        child: Text(
          'اكتب اسم القناة للبحث',
          style: TextStyle(color: AppColors.textSecondary),
        ),
      );
    }

    final matches = channels
        .where((channel) => channel.name.toLowerCase().contains(term))
        .toList();
    if (matches.isEmpty) {
      return const Center(
        child: Text(
          'لم نعثر على قناة تطابق البحث.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
      );
    }

    return ListView.separated(
      itemCount: matches.length,
      separatorBuilder: (_, __) =>
          const Divider(height: 1, color: Colors.white12),
      itemBuilder: (context, index) {
        final channel = matches[index];
        final isInternet = channel.transponderId == 'tp_iptv_internet';
        return ListTile(
          leading: const Icon(
            Icons.live_tv_rounded,
            color: AppColors.accentPrimary,
          ),
          title: Text(
            channel.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppColors.textPrimary),
          ),
          subtitle: Text(
            isInternet
                ? 'بث عبر الإنترنت · ${channel.category.labelAr}'
                : channel.category.labelAr,
            style: const TextStyle(color: AppColors.textSecondary),
          ),
          onTap: () => close(context, channel),
        );
      },
    );
  }
}
