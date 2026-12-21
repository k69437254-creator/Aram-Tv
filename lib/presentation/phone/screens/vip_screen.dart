import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/golden_design.dart';
import '../../../core/utils/image_cache_sizing.dart';
import '../../../data/models/models.dart';
import '../../../services/vip/vip_stream_headers.dart';
import '../../../services/vip/yacine_tv_service.dart';
import '../../../state/providers.dart';
import '../player/phone_player_screen.dart';
import '../../tv/player/tv_player_screen.dart';

enum _VipPage { categories, channels, servers }

/// A dedicated Yacine VIP browser. Stream playback starts only after the user
/// explicitly selects one of the returned servers.
class VipScreen extends ConsumerStatefulWidget {
  const VipScreen({super.key, this.isTv = false, this.onExit});
  final bool isTv;
  final VoidCallback? onExit;

  @override
  ConsumerState<VipScreen> createState() => _VipScreenState();
}

class _VipScreenState extends ConsumerState<VipScreen> {
  final YacineTvService _service = YacineTvService();
  _VipPage _page = _VipPage.categories;
  List<YacineCategory> _categories = const [];
  List<YacineChannel> _channels = const [];
  List<YacineStream> _streams = const [];
  YacineCategory? _selectedCategory;
  YacineChannel? _selectedChannel;
  bool _loading = false;
  bool _launchingStream = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_loadCategories());
  }

  Future<void> _loadCategories() async {
    setState(() {
      _page = _VipPage.categories;
      _loading = true;
      _error = null;
    });
    try {
      final result = await _service.fetchCategories();
      if (!mounted) return;
      setState(() => _categories = result);
      if (result.isEmpty) {
        setState(() => _error = 'لم يُرجع مصدر VIP أي أقسام.');
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = _messageFrom(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openCategory(YacineCategory category) async {
    setState(() {
      _selectedCategory = category;
      _channels = const [];
      _streams = const [];
      _page = _VipPage.channels;
      _loading = true;
      _error = null;
    });
    try {
      final result = await _service.fetchChannels(category.id);
      if (!mounted) return;
      setState(() {
        _channels = result;
        if (result.isEmpty) _error = 'لا توجد قنوات متاحة في هذا القسم حالياً.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = _messageFrom(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openChannel(YacineChannel channel) async {
    setState(() {
      _selectedChannel = channel;
      _streams = const [];
      _page = _VipPage.servers;
      _loading = true;
      _error = null;
    });
    try {
      final result = await _service.fetchStreams(channel.id);
      if (!mounted) return;
      setState(() {
        _streams = result;
        if (result.isEmpty) {
          _error = 'لم يُرجع مزوّد الخدمة روابط تشغيل لهذه القناة.';
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = _messageFrom(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _retryCurrentPage() async {
    switch (_page) {
      case _VipPage.categories:
        await _loadCategories();
        break;
      case _VipPage.channels:
        final category = _selectedCategory;
        if (category != null) await _openCategory(category);
        break;
      case _VipPage.servers:
        final channel = _selectedChannel;
        if (channel != null) await _openChannel(channel);
        break;
    }
  }

  void _goBackInsideVip() {
    if (_page == _VipPage.categories) {
      final onExit = widget.onExit;
      if (onExit != null) {
        onExit();
      } else {
        Navigator.of(context).maybePop();
      }
      return;
    }
    setState(() {
      _error = null;
      _loading = false;
      _page =
          _page == _VipPage.servers ? _VipPage.channels : _VipPage.categories;
    });
  }

  Future<void> _refreshApiSource() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // Discover the current Yacine endpoint automatically; the user does not
      // need to obtain or paste a separate API/M3U address.
      await _service.refreshApiEndpoint();
    } catch (_) {
      // The normal catalog request below reports the usable error state.
    }
    if (!mounted) return;
    await _loadCategories();
  }

  Future<void> _playSelectedServer(YacineStream stream) async {
    final selectedChannel = _selectedChannel;
    if (selectedChannel == null || _launchingStream) return;

    final streamUri = Uri.tryParse(stream.url);
    if (streamUri == null ||
        !(streamUri.isScheme('http') || streamUri.isScheme('https'))) {
      setState(() => _error = 'رابط السيرفر غير صالح. اختر سيرفراً آخر.');
      return;
    }

    setState(() {
      _launchingStream = true;
      _error = null;
    });
    try {
      final satellite = await ref.read(satelliteRepoProvider).upsert(
            id: 'sat_yacine_vip',
            name: 'VIP2',
            orbitalPosition: 0,
            isEnabled: true,
          );
      final transponder = await ref.read(transponderRepoProvider).upsert(
            id: 'tp_yacine_vip',
            satelliteId: satellite.id,
            frequencyMhz: 0,
            polarization: Polarization.horizontal,
            symbolRateKs: 0,
            fec: 'Auto',
            standard: BroadcastStandard.dvbS2,
            label: 'VIP2',
          );

      final channelId = YacineTvService.stableChannelId(
        '${selectedChannel.id}|${stream.url}',
      );
      await ref.read(channelRepoProvider).upsert(
            id: channelId,
            name: selectedChannel.name,
            transponderId: transponder.id,
            category: ChannelCategory.sports,
            streamUrl: stream.url,
            logoUrl: selectedChannel.logoUrl,
            userAgent: _headerValue(stream.headers, 'user-agent'),
          );
      await VipStreamHeaders.saveForChannel(channelId, stream.headers);
      ref.read(dataRevisionProvider.notifier).state++;

      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => widget.isTv
              ? TvPlayerScreen(initialChannelId: channelId)
              : PhonePlayerScreen(initialChannelId: channelId),
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'تعذّر فتح السيرفر المحدد. جرّب سيرفراً آخر.');
      }
    } finally {
      if (mounted) setState(() => _launchingStream = false);
    }
  }

  String? _headerValue(Map<String, String> headers, String wanted) {
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == wanted) return entry.value;
    }
    return null;
  }

  /// Display-only guard so a literal "null" from the source is never shown.
  String _displayName(String? value, String fallback) {
    final text = value?.trim() ?? '';
    if (text.isEmpty || text.toLowerCase() == 'null') return fallback;
    return text;
  }

  String _messageFrom(Object error) {
    if (error is YacineTvException) return error.message;
    return 'تعذّر تحميل بيانات القنوات حالياً. تحقق من الاتصال ثم أعد المحاولة.';
  }

  @override
  Widget build(BuildContext context) {
    final title = switch (_page) {
      _VipPage.categories => 'VIP2',
      _VipPage.channels => _displayName(_selectedCategory?.name, 'قنوات VIP'),
      _VipPage.servers =>
        _displayName(_selectedChannel?.name, 'سيرفرات التشغيل'),
    };
    final subtitle = switch (_page) {
      _VipPage.categories => 'تصفّح الأقسام والقنوات المتاحة',
      _VipPage.channels => 'اختر قناة لعرض سيرفرات التشغيل',
      _VipPage.servers => 'اختر سيرفراً لبدء البث',
    };
    final headerIcon = switch (_page) {
      _VipPage.categories => Icons.workspace_premium_rounded,
      _VipPage.channels => Icons.live_tv_rounded,
      _VipPage.servers => Icons.play_circle_fill_rounded,
    };

    // No visible back button: the phone/system back still steps back inside
    // VIP (servers -> channels -> categories) and only leaves the screen
    // from the categories page, exactly as before.
    return PopScope(
      canPop: _page == _VipPage.categories && widget.onExit == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goBackInsideVip();
      },
      child: Scaffold(
        backgroundColor: Golden.bg,
        body: GoldenBackground(
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    widget.isTv ? 36 : 16,
                    16,
                    widget.isTv ? 36 : 16,
                    10,
                  ),
                  child: GoldenHeader(
                    title: title,
                    subtitle: subtitle,
                    icon: headerIcon,
                    actions: [
                      GoldenIconButton(
                        icon: Icons.sync_rounded,
                        tooltip: 'تحديث مصدر القنوات',
                        onTap: _loading ? null : _refreshApiSource,
                      ),
                      GoldenIconButton(
                        icon: Icons.refresh_rounded,
                        tooltip: 'تحديث',
                        onTap: _loading ? null : _retryCurrentPage,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _loading
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const CircularProgressIndicator(
                                color: Golden.gold,
                              ),
                              const SizedBox(height: 14),
                              Text(
                                'جارٍ جلب القنوات…',
                                style: Golden.subtitle(13),
                              ),
                            ],
                          ),
                        )
                      : _error != null
                          ? _buildError()
                          : _buildContent(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: Golden.card(radius: 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const RadialGradient(
                      colors: <Color>[Color(0xFF4A3512), Golden.panel],
                    ),
                    border: Border.all(
                      color: Golden.gold.withOpacity(0.8),
                      width: 1.3,
                    ),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: Golden.gold.withOpacity(0.25),
                        blurRadius: 18,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.cloud_off_rounded,
                    color: Golden.goldLight,
                    size: 36,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: Golden.subtitle(14),
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: _retryCurrentPage,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('إعادة المحاولة'),
                  style: FilledButton.styleFrom(
                    backgroundColor: Golden.gold,
                    foregroundColor: const Color(0xFF2A1C05),
                    textStyle: const TextStyle(fontWeight: FontWeight.w800),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _refreshApiSource,
                  icon: const Icon(Icons.sync_rounded),
                  label: const Text('تحديث مصدر القنوات'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Golden.goldLight,
                    side: BorderSide(
                      color: Golden.goldDeep.withOpacity(0.7),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildContent() {
    switch (_page) {
      case _VipPage.categories:
        return _buildTileList(
          itemCount: _categories.length,
          emptyMessage: 'لا توجد أقسام في مصدر VIP.',
          itemBuilder: (index) {
            final item = _categories[index];
            return _buildTile(
              title: _displayName(item.name, 'قسم VIP'),
              subtitle: 'تصفّح القنوات المتاحة',
              logoUrl: item.logoUrl,
              icon: Icons.folder_special_rounded,
              autofocus: widget.isTv && index == 0,
              onTap: () => _openCategory(item),
            );
          },
        );
      case _VipPage.channels:
        return _buildTileList(
          itemCount: _channels.length,
          emptyMessage: 'لا توجد قنوات في هذا القسم.',
          itemBuilder: (index) {
            final item = _channels[index];
            return _buildTile(
              title: _displayName(item.name, 'قناة مباشرة'),
              subtitle: 'اضغط لعرض سيرفرات التشغيل',
              logoUrl: item.logoUrl,
              icon: Icons.live_tv_rounded,
              onTap: () => _openChannel(item),
            );
          },
        );
      case _VipPage.servers:
        return _buildTileList(
          itemCount: _streams.length,
          emptyMessage: 'لا توجد سيرفرات متاحة لهذه القناة.',
          itemBuilder: (index) {
            final item = _streams[index];
            return _buildTile(
              title: _displayName(item.name, 'سيرفر تشغيل'),
              subtitle: _launchingStream
                  ? 'جارٍ فتح المشغّل…'
                  : 'اختر هذا السيرفر لبدء البث',
              icon: Icons.play_circle_fill_rounded,
              onTap: _launchingStream ? null : () => _playSelectedServer(item),
              trailing: _launchingStream
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Golden.gold,
                      ),
                    )
                  : const Icon(
                      Icons.chevron_right_rounded,
                      color: Golden.gold,
                    ),
            );
          },
        );
    }
  }

  Widget _buildTileList({
    required int itemCount,
    required String emptyMessage,
    required Widget Function(int index) itemBuilder,
  }) {
    if (itemCount == 0) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
            decoration: Golden.card(radius: 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.live_tv_rounded,
                  color: Golden.gold,
                  size: 36,
                ),
                const SizedBox(height: 10),
                Text(
                  emptyMessage,
                  textAlign: TextAlign.center,
                  style: Golden.subtitle(13.5),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return ListView.separated(
      padding: EdgeInsets.symmetric(
        horizontal: widget.isTv ? 36 : 14,
        vertical: widget.isTv ? 22 : 12,
      ),
      itemCount: itemCount,
      separatorBuilder: (_, __) => SizedBox(height: widget.isTv ? 14 : 8),
      itemBuilder: (_, index) => itemBuilder(index),
    );
  }

  Widget _buildTile({
    required String title,
    required String subtitle,
    String? logoUrl,
    required IconData icon,
    required VoidCallback? onTap,
    Widget? trailing,
    bool autofocus = false,
  }) {
    final logo = logoUrl?.trim();
    final hasLogo =
        logo != null && logo.isNotEmpty && logo.toLowerCase() != 'null';
    final fallback = Container(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          colors: <Color>[Color(0xFF4A3512), Golden.panel],
        ),
      ),
      alignment: Alignment.center,
      child: Icon(icon, color: Golden.gold, size: widget.isTv ? 32 : 26),
    );
    return Container(
      decoration: Golden.card(radius: widget.isTv ? 22 : 18),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(widget.isTv ? 22 : 18),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          autofocus: autofocus,
          contentPadding: EdgeInsets.symmetric(
            horizontal: widget.isTv ? 20 : 12,
            vertical: widget.isTv ? 10 : 4,
          ),
          leading: Container(
            width: widget.isTv ? 64 : 50,
            height: widget.isTv ? 64 : 50,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: Golden.panel,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Golden.goldDeep.withOpacity(0.55)),
            ),
            child: !hasLogo
                ? fallback
                : Image.network(
                    logo,
                    cacheWidth: imageCacheWidthFor(
                      context,
                      widget.isTv ? 64 : 50,
                    ),
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => fallback,
                  ),
          ),
          title: Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Golden.title(widget.isTv ? 19 : 15),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Golden.subtitle(12),
            ),
          ),
          trailing: trailing ??
              const Icon(Icons.chevron_right_rounded, color: Golden.gold),
          onTap: onTap,
        ),
      ),
    );
  }
}
