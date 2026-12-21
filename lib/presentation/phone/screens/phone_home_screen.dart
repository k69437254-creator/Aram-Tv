import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/golden_design.dart';
import '../../../core/utils/constants.dart';
import '../../../core/utils/image_cache_sizing.dart';
import '../../../data/models/models.dart';
import '../../../state/pairing_providers.dart';
import '../../../state/providers.dart';
import '../player/phone_player_screen.dart';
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

  Future<void> _openChannelSearch(List<Channel> channels) async {
    final selected = await showSearch<Channel?>(
      context: context,
      useRootNavigator: true,
      delegate: _ChannelSearchDelegate(
        channels: channels,
        onFavoriteToggle: _toggleFavorite,
      ),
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

  Future<bool?> _toggleFavorite(Channel channel) async {
    final stored = ref.read(channelRepoProvider).getById(channel.id);
    if (stored == null) return null;

    final wasFavorite = stored.isFavorite;
    try {
      stored.isFavorite = !wasFavorite;
      await stored.save();
      if (!mounted) return null;
      ref.read(dataRevisionProvider.notifier).state++;
      return stored.isFavorite;
    } catch (_) {
      stored.isFavorite = wasFavorite;
      if (!mounted) return null;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر تحديث المفضلة. حاول مرة أخرى.')),
      );
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final storedChannels = ref
        .watch(allChannelsProvider)
        .where((channel) => channel.transponderId != 'tp_yacine_vip')
        .toList();
    final allChannels = storedChannels
        .where(
          (channel) =>
              channel.transponderId != 'tp_aram_servers' &&
              channel.transponderId != 'tp_bein_sports' &&
              channel.transponderId != 'tp_vip_oscar' &&
              channel.transponderId != 'tp_vip_yacine',
        )
        .toList();
    final availableChannels = allChannels;
    final internetCount = allChannels
        .where((channel) => channel.transponderId == 'tp_iptv_internet')
        .length;
    final internetChannels = allChannels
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
    final favoriteChannels =
        allChannels.where((channel) => channel.isFavorite).toList();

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

    return GoldenBackground(
      child: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 13, 16, 8),
                child: Row(
                  children: [
                    Container(
                      width: 58,
                      height: 58,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const RadialGradient(
                          colors: <Color>[
                            Color(0xFF4A3512),
                            Color(0xFF171006),
                          ],
                        ),
                        border: Border.all(
                          color: Golden.gold.withOpacity(0.8),
                          width: 1.3,
                        ),
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: Golden.gold.withOpacity(0.28),
                            blurRadius: 18,
                          ),
                        ],
                      ),
                      child: ClipOval(
                        child: Image.asset(
                          'assets/images/aram_tv_logo.jpg',
                          width: 58,
                          height: 58,
                          fit: BoxFit.cover,
                          semanticLabel: 'ARAM TV',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          GoldenText(
                            AppConstants.appNameAr,
                            maxLines: 1,
                            style: Golden.title(21),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            'مكتبة المشاهدة الذكية',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Golden.subtitle(10),
                          ),
                        ],
                      ),
                    ),
                    GoldenIconButton(
                      icon: Icons.search_rounded,
                      tooltip: 'البحث عن القنوات',
                      size: 40,
                      onTap: () => unawaited(_openChannelSearch(allChannels)),
                    ),
                    const SizedBox(width: 9),
                    GoldenIconButton(
                      icon: Icons.cloud_download_rounded,
                      tooltip: 'تحديث مكتبة القنوات',
                      size: 40,
                      onTap: _openIptvImport,
                    ),
                    const SizedBox(width: 9),
                    _CastButton(connected: isPaired),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 58,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  children: [
                    GoldenPill(
                      label: 'كل القنوات (${allChannels.length})',
                      icon: Icons.live_tv_rounded,
                      selected: !_internetOnly && !_favoritesOnly,
                      onTap: () {
                        setState(() {
                          _internetOnly = false;
                          _favoritesOnly = false;
                        });
                      },
                    ),
                    const SizedBox(width: 8),
                    GoldenPill(
                      label: 'المفضلة (${favoriteChannels.length})',
                      icon: Icons.favorite_rounded,
                      selected: _favoritesOnly,
                      onTap: () {
                        setState(() {
                          _internetOnly = false;
                          _favoritesOnly = true;
                        });
                      },
                    ),
                    const SizedBox(width: 8),
                    GoldenPill(
                      label: 'قنوات إضافية ($internetCount)',
                      icon: Icons.playlist_add_rounded,
                      selected: _internetOnly && !_favoritesOnly,
                      onTap: () {
                        setState(() {
                          _internetOnly = !_internetOnly;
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
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                child: GoldenSectionTitle(
                  _favoritesOnly ? 'قنوات المفضلة' : 'القنوات المتاحة',
                  trailing: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      gradient: Golden.panelGradient,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: Golden.goldDeep.withOpacity(0.55),
                      ),
                    ),
                    child: Text(
                      '${channels.length} قناة',
                      style: const TextStyle(
                        color: Golden.gold,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (channels.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                  child: Column(
                    children: [
                      Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const RadialGradient(
                            colors: <Color>[
                              Color(0xFF4A3512),
                              Color(0xFF171006),
                            ],
                          ),
                          border: Border.all(
                            color: Golden.gold.withOpacity(0.8),
                            width: 1.3,
                          ),
                          boxShadow: <BoxShadow>[
                            BoxShadow(
                              color: Golden.gold.withOpacity(0.28),
                              blurRadius: 18,
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.live_tv_rounded,
                          color: Golden.goldLight,
                          size: 34,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        _favoritesOnly
                            ? 'لم تضف أي قناة إلى المفضلة بعد.'
                            : (_internetOnly
                                ? 'لا توجد قنوات إضافية ضمن هذا الفلتر. حدّث مكتبة القنوات للمحاولة مجدداً.'
                                : 'لا توجد قنوات ضمن الفلتر الحالي.'),
                        textAlign: TextAlign.center,
                        style: Golden.subtitle(13),
                      ),
                      const SizedBox(height: 14),
                      OutlinedButton.icon(
                        onPressed: _openIptvImport,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Golden.gold,
                          side: BorderSide(
                            color: Golden.goldDeep.withOpacity(0.7),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        icon: const Icon(Icons.cloud_download_rounded),
                        label: const Text('تحديث مكتبة القنوات'),
                      ),
                    ],
                  ),
                ),
              )
            else
              SliverList(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final channel = channels[index];
                  final logoUrl = channel.logoUrl?.trim();
                  final fallbackLogo = Container(
                    color: Golden.panel,
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.live_tv_rounded,
                      color: Golden.gold,
                      size: 25,
                    ),
                  );

                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    child: Container(
                      decoration: Golden.card(radius: 20),
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 3,
                        ),
                        leading: Container(
                          width: 54,
                          height: 54,
                          decoration: BoxDecoration(
                            color: Golden.panel,
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(
                              color: Golden.goldDeep.withOpacity(0.55),
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: (logoUrl == null || logoUrl.isEmpty)
                                ? fallbackLogo
                                : Image.network(
                                    logoUrl,
                                    cacheWidth: imageCacheWidthFor(context, 54),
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
                            color: Golden.text,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        subtitle: Text(
                          channel.category.labelAr,
                          style: Golden.subtitle(12),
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
                            color:
                                channel.isFavorite ? Golden.gold : Golden.faint,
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
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        gradient: connected ? Golden.goldGradient : Golden.panelGradient,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: connected
              ? const Color(0xFFFFE3A1)
              : Golden.goldDeep.withOpacity(0.5),
        ),
        boxShadow: connected
            ? <BoxShadow>[
                BoxShadow(
                  color: Golden.gold.withOpacity(0.35),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ]
            : const <BoxShadow>[],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.cast_connected_rounded,
            size: 16,
            color: connected ? const Color(0xFF2A1C05) : Golden.muted,
          ),
          const SizedBox(width: 6),
          Text(
            connected ? 'متصل بالتلفاز' : 'غير مرتبط',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: connected ? const Color(0xFF2A1C05) : Golden.muted,
            ),
          ),
        ],
      ),
    );
  }
}

/// شاشة بحث مستقلة؛ تتجنب إدراج TextField مع autofocus داخل Sliver متغير.
class _ChannelSearchDelegate extends SearchDelegate<Channel?> {
  _ChannelSearchDelegate({
    required this.channels,
    required this.onFavoriteToggle,
  });

  final List<Channel> channels;
  final Future<bool?> Function(Channel channel) onFavoriteToggle;
  final Map<String, bool> _favoriteOverrides = {};

  @override
  String get searchFieldLabel => 'ابحث عن قناة رياضية…';

  @override
  ThemeData appBarTheme(BuildContext context) {
    final theme = Theme.of(context);
    return theme.copyWith(
      scaffoldBackgroundColor: Golden.bg,
      appBarTheme: const AppBarTheme(
        backgroundColor: Golden.panel,
        foregroundColor: Golden.goldLight,
        elevation: 0,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        hintStyle: TextStyle(color: Golden.faint),
        border: InputBorder.none,
      ),
      textTheme: theme.textTheme.apply(
        bodyColor: Golden.text,
        displayColor: Golden.text,
      ),
    );
  }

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
          style: TextStyle(color: Golden.muted),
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
          style: TextStyle(color: Golden.muted),
        ),
      );
    }

    return ListView.separated(
      itemCount: matches.length,
      separatorBuilder: (_, __) =>
          Divider(height: 1, color: Golden.goldDeep.withOpacity(0.25)),
      itemBuilder: (context, index) {
        final channel = matches[index];
        final isFavorite = _favoriteOverrides[channel.id] ?? channel.isFavorite;
        return ListTile(
          leading: const Icon(
            Icons.live_tv_rounded,
            color: Golden.gold,
          ),
          title: Text(
            channel.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                color: Golden.text, fontWeight: FontWeight.w700),
          ),
          subtitle: Text(
            channel.category.labelAr,
            style: const TextStyle(color: Golden.muted, fontSize: 12),
          ),
          trailing: IconButton(
            tooltip: isFavorite ? 'إزالة من المفضلة' : 'إضافة إلى المفضلة',
            onPressed: () async {
              final updated = await onFavoriteToggle(channel);
              if (updated == null) return;
              _favoriteOverrides[channel.id] = updated;
              showResults(context);
            },
            icon: Icon(
              isFavorite
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              color: isFavorite ? Golden.gold : Golden.faint,
              size: 20,
            ),
          ),
          onTap: () => close(context, channel),
        );
      },
    );
  }
}
