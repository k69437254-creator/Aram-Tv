import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/golden_design.dart';
import '../state/providers.dart';
import '../data/local/bein_playlist_importer.dart';
import 'phone/player/phone_player_screen.dart';
import 'tv/player/tv_player_screen.dart';

class BeinSportsScreen extends ConsumerWidget {
  const BeinSportsScreen({super.key, required this.isTv});
  final bool isTv;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final channels = ref.watch(allChannelsProvider);
    final sections = <(String, String)>[
      ('القنوات الأصلية', 'tp_bein_sports'),
      for (final p in BeinPlaylistImporter.playlists)
        (p.$2, 'tp_bein_playlist_${p.$3}'),
    ];

    return GoldenBackground(
      child: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            isTv ? 34 : 14,
            isTv ? 28 : 18,
            isTv ? 34 : 14,
            30,
          ),
          children: [
            // مسافة في جهة النهاية حتى لا تتداخل الترويسة مع زر الرجوع
            // العائم الذي تضعه الشاشة الحاضنة فوق هذه الصفحة.
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 56),
              child: GoldenHeader(
                title: 'beIN SPORTS',
                subtitle: 'اختر قائمة لعرض قنواتها وتشغيلها داخل مشغّل آرام',
                icon: Icons.sports_soccer_rounded,
                actions: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      gradient: Golden.panelGradient,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: Golden.goldDeep.withOpacity(0.55),
                      ),
                    ),
                    child: Text(
                      '${sections.length} أقسام',
                      style: const TextStyle(
                        color: Golden.gold,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            for (var i = 0; i < sections.length; i++)
              Builder(
                builder: (context) {
                  final section = sections[i];
                  final count = channels
                      .where((c) => c.transponderId == section.$2)
                      .length;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Container(
                      decoration: Golden.card(radius: 18),
                      child: Material(
                        color: Colors.transparent,
                        child: ListTile(
                          autofocus: isTv && i == 0,
                          focusColor: Golden.gold.withOpacity(0.16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: isTv ? 22 : 14,
                            vertical: isTv ? 12 : 5,
                          ),
                          leading: Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: const RadialGradient(
                                colors: <Color>[
                                  Color(0xFF4A3512),
                                  Color(0xFF171006),
                                ],
                              ),
                              border: Border.all(
                                color: Golden.gold.withOpacity(0.75),
                              ),
                              boxShadow: <BoxShadow>[
                                BoxShadow(
                                  color: Golden.gold.withOpacity(0.22),
                                  blurRadius: 14,
                                ),
                              ],
                            ),
                            child: Icon(
                              i == 0
                                  ? Icons.verified_rounded
                                  : Icons.playlist_play_rounded,
                              color: Golden.gold,
                              size: 24,
                            ),
                          ),
                          title: Text(
                            section.$1,
                            style: const TextStyle(
                              color: Golden.text,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          subtitle: Text(
                            '$count قناة',
                            style: const TextStyle(color: Golden.muted),
                          ),
                          trailing: const Icon(
                            Icons.arrow_forward_ios_rounded,
                            color: Golden.gold,
                            size: 19,
                          ),
                          onTap: () {
                            Navigator.of(context).push(
                              _premiumRoute<void>(
                                (_) => _BeinPlaylistChannelsScreen(
                                  isTv: isTv,
                                  title: section.$1,
                                  transponderId: section.$2,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _BeinPlaylistChannelsScreen extends ConsumerStatefulWidget {
  const _BeinPlaylistChannelsScreen({
    required this.isTv,
    required this.title,
    required this.transponderId,
  });

  final bool isTv;
  final String title;
  final String transponderId;

  @override
  ConsumerState<_BeinPlaylistChannelsScreen> createState() =>
      _BeinPlaylistChannelsScreenState();
}

class _BeinPlaylistChannelsScreenState
    extends ConsumerState<_BeinPlaylistChannelsScreen> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _normalizeChannelSearch(String value) => value
      .toLowerCase()
      .replaceAll('أ', 'ا')
      .replaceAll('إ', 'ا')
      .replaceAll('آ', 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ة', 'ه')
      .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640]'), '')
      .replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF]'), '');

  @override
  Widget build(BuildContext context) {
    final channels = ref
        .watch(allChannelsProvider)
        .where((channel) => channel.transponderId == widget.transponderId)
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final query = _normalizeChannelSearch(_searchController.text);
    final visibleChannels = channels.where((channel) {
      if (query.isEmpty) return true;
      return _normalizeChannelSearch(channel.name).contains(query);
    }).toList(growable: false);

    return Scaffold(
      backgroundColor: Golden.bg,
      body: GoldenBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  widget.isTv ? 24 : 14,
                  widget.isTv ? 22 : 16,
                  widget.isTv ? 24 : 14,
                  4,
                ),
                child: GoldenHeader(
                  title: widget.title,
                  subtitle: '${channels.length} قناة',
                  icon: Icons.live_tv_rounded,

                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  widget.isTv ? 24 : 14,
                  widget.isTv ? 18 : 14,
                  widget.isTv ? 24 : 14,
                  12,
                ),
                child: TextField(
                  controller: _searchController,
                  onChanged: (_) => setState(() {}),
                  textDirection: TextDirection.rtl,
                  textInputAction: TextInputAction.search,
                  style: const TextStyle(
                    color: Golden.text,
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: InputDecoration(
                    hintText: 'ابحث عن قناة beIN SPORTS...',
                    hintStyle: const TextStyle(color: Golden.muted),
                    filled: true,
                    fillColor: Golden.panel.withOpacity(0.85),
                    prefixIcon: const Icon(
                      Icons.search_rounded,
                      color: Golden.gold,
                      size: 24,
                    ),
                    suffixIcon: _searchController.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'مسح البحث',
                            onPressed: () {
                              _searchController.clear();
                              setState(() {});
                            },
                            icon: const Icon(
                              Icons.close_rounded,
                              color: Golden.muted,
                            ),
                          ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(
                        color: Golden.goldDeep.withOpacity(0.55),
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(
                        color: Golden.gold,
                        width: 1.4,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: visibleChannels.isEmpty
                    ? _emptySearchState(query.isNotEmpty)
                    : ListView.builder(
                        padding: EdgeInsets.fromLTRB(
                          widget.isTv ? 24 : 12,
                          2,
                          widget.isTv ? 24 : 12,
                          24,
                        ),
                        itemCount: visibleChannels.length,
                        itemBuilder: (context, index) {
                          final channel = visibleChannels[index];
                          return TweenAnimationBuilder<double>(
                            key: ValueKey(channel.id),
                            tween: Tween<double>(begin: 0, end: 1),
                            duration: Duration(
                              milliseconds:
                                  230 + (index < 6 ? index * 28 : 168),
                            ),
                            curve: Curves.easeOutCubic,
                            builder: (context, value, child) => Opacity(
                              opacity: value,
                              child: Transform.translate(
                                offset: Offset(0, (1 - value) * 12),
                                child: child,
                              ),
                            ),
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              decoration: Golden.card(radius: 17),
                              child: Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(17),
                                  focusColor: Golden.gold.withOpacity(0.16),
                                  onTap: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => widget.isTv
                                            ? TvPlayerScreen(
                                                initialChannelId: channel.id,
                                              )
                                            : PhonePlayerScreen(
                                                initialChannelId: channel.id,
                                              ),
                                      ),
                                    );
                                  },
                                  child: ListTile(
                                    autofocus: widget.isTv && index == 0,
                                    contentPadding: EdgeInsets.symmetric(
                                      horizontal: widget.isTv ? 22 : 14,
                                      vertical: widget.isTv ? 10 : 4,
                                    ),
                                    leading: Container(
                                      width: 44,
                                      height: 44,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        gradient: const RadialGradient(
                                          colors: <Color>[
                                            Color(0xFF4A3512),
                                            Color(0xFF171006),
                                          ],
                                        ),
                                        border: Border.all(
                                          color:
                                              Golden.gold.withOpacity(0.65),
                                        ),
                                      ),
                                      child: const Icon(
                                        Icons.live_tv_rounded,
                                        color: Golden.gold,
                                        size: 23,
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
                                    trailing: Container(
                                      width: 40,
                                      height: 40,
                                      decoration: BoxDecoration(
                                        gradient: Golden.goldGradient,
                                        borderRadius: BorderRadius.circular(13),
                                        border: Border.all(
                                          color: Golden.goldLight
                                              .withOpacity(0.8),
                                        ),
                                        boxShadow: <BoxShadow>[
                                          BoxShadow(
                                            color:
                                                Golden.gold.withOpacity(0.32),
                                            blurRadius: 14,
                                            offset: const Offset(0, 4),
                                          ),
                                        ],
                                      ),
                                      child: const Icon(
                                        Icons.play_arrow_rounded,
                                        color: Color(0xFF2A1C05),
                                        size: 26,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _emptySearchState(bool hasQuery) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 66,
              height: 66,
              decoration: BoxDecoration(
                gradient: Golden.panelGradient,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: Golden.goldDeep.withOpacity(0.55),
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: Golden.gold.withOpacity(0.18),
                    blurRadius: 16,
                  ),
                ],
              ),
              child: Icon(
                hasQuery ? Icons.search_off_rounded : Icons.live_tv_rounded,
                color: Golden.gold,
                size: 29,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              hasQuery
                  ? 'لا توجد نتائج مطابقة لبحثك'
                  : 'لا توجد قنوات في هذه القائمة',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Golden.muted,
                fontSize: 13,
                height: 1.5,
              ),
            ),
            if (hasQuery) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () {
                  _searchController.clear();
                  setState(() {});
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: Golden.gold,
                  side: BorderSide(
                    color: Golden.goldDeep.withOpacity(0.7),
                  ),
                ),
                icon: const Icon(Icons.close_rounded),
                label: const Text('مسح البحث'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Route<T> _premiumRoute<T>(WidgetBuilder builder) {
  return PageRouteBuilder<T>(
    pageBuilder: (context, animation, secondaryAnimation) => builder(context),
    transitionDuration: const Duration(milliseconds: 280),
    reverseTransitionDuration: const Duration(milliseconds: 220),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0.035, 0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}
