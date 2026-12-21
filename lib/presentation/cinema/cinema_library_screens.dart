import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/theme/golden_design.dart';
import '../../core/utils/image_cache_sizing.dart';
import '../../services/cinema/cinema_library_service.dart';
import '../../services/cinema/cinema_models.dart';
import '../../services/cinema/cinema_source_registry.dart';
import 'cinema_player_screen.dart';
import 'cinema_source_browser_screen.dart';

Widget _goldenScaffold({
  required String title,
  required String subtitle,
  required IconData icon,
  required Widget body,
  List<Widget> actions = const <Widget>[],
}) {
  return Scaffold(
    backgroundColor: Golden.bg,
    body: GoldenBackground(
      child: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Builder(
                builder: (context) => GoldenHeader(
                  title: title,
                  subtitle: subtitle,
                  icon: icon,
                  actions: <Widget>[
                    ...actions,
                    GoldenIconButton(
                      icon: Icons.arrow_forward_rounded,
                      tooltip: 'رجوع',
                      onTap: () => Navigator.of(context).maybePop(),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(child: body),
          ],
        ),
      ),
    ),
  );
}

class CinemaFavoritesScreen extends StatefulWidget {
  const CinemaFavoritesScreen({super.key});
  @override
  State<CinemaFavoritesScreen> createState() => _CinemaFavoritesScreenState();
}

class _CinemaFavoritesScreenState extends State<CinemaFavoritesScreen> {
  List<Map<String, dynamic>> _items = const [];
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    await CinemaLibraryService.initialize();
    if (!mounted) return;
    setState(() {
      _items = CinemaLibraryService.getBookmarks();
      _ready = true;
    });
  }

  Future<void> _open(Map<String, dynamic> item) async {
    final provider = cinemaProviderById(item['providerId']?.toString());
    final url = (item['url'] ?? '').toString();
    if (provider == null || url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر تحديد المصدر لهذا العنصر المحفوظ.')),
      );
      return;
    }
    final registration = CinemaSourceRegistry.byId(provider.id);
    if (registration == null || !registration.isSupported) {
      final reason = registration?.technicalNote ??
          registration?.status.labelAr ??
          'لا يوجد تسجيل موصل لهذا المصدر';
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: Golden.panel,
          title: const Text(
            'المصدر غير مدعوم داخل محرك السينما',
            style: TextStyle(color: Golden.text),
          ),
          content: Text(
            '${provider.name}\n$reason',
            style: const TextStyle(color: Golden.muted),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('حسنًا', style: TextStyle(color: Golden.gold)),
            ),
          ],
        ),
      );
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => CinemaSourceBrowserScreen(
          provider: provider,
          category: CinemaCategoryLabel.parse(item['category']) ??
              CinemaCategory.movie,
          initialUrl: url,
        ),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) => _goldenScaffold(
        title: 'مفضلة السينما',
        subtitle: 'أعمالك المحفوظة للعودة إليها سريعاً',
        icon: Icons.favorite_rounded,
        body: !_ready
            ? const Center(child: CircularProgressIndicator(color: Golden.gold))
            : _items.isEmpty
                ? const _EmptyLibrary(
                    icon: Icons.favorite_border_rounded,
                    title: 'مفضلتك فارغة',
                    subtitle:
                        'افتح عملًا من أحد المصادر ثم اضغط زر المفضلة لحفظه هنا.',
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 28),
                    itemCount: _items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 11),
                    itemBuilder: (context, index) {
                      final item = _items[index];
                      final provider = cinemaProviderById(
                        item['providerId']?.toString(),
                      );
                      final poster = (item['posterUrl'] ?? '').toString();
                      final url = (item['url'] ?? '').toString();
                      return InkWell(
                        borderRadius: BorderRadius.circular(19),
                        onTap: () => _open(item),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: Golden.card(radius: 19),
                          child: Row(
                            children: <Widget>[
                              Container(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(13),
                                  border: Border.all(
                                    color: Golden.goldDeep.withOpacity(0.65),
                                  ),
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: poster.startsWith('http')
                                      ? Image.network(
                                          poster,
                                          width: 62,
                                          height: 86,
                                          cacheWidth:
                                              imageCacheWidthFor(context, 62),
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) =>
                                              const _LibraryPoster(),
                                        )
                                      : const _LibraryPoster(),
                                ),
                              ),
                              const SizedBox(width: 13),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      cleanCinemaDisplayTitle(
                                        (item['title'] ??
                                                provider?.name ??
                                                'عمل محفوظ')
                                            .toString(),
                                      ),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Golden.text,
                                        fontWeight: FontWeight.w900,
                                        fontSize: 15,
                                        height: 1.3,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 7,
                                      runSpacing: 6,
                                      children: <Widget>[
                                        _SmallGoldenChip(
                                          icon: Icons.category_rounded,
                                          text:
                                              _categoryLabel(item['category']),
                                        ),
                                        _SmallGoldenChip(
                                          icon: Icons.source_rounded,
                                          text: provider?.name ?? 'مصدر',
                                        ),
                                      ],
                                    ),
                                    if ((item['description'] ?? '')
                                        .toString()
                                        .trim()
                                        .isNotEmpty) ...<Widget>[
                                      const SizedBox(height: 7),
                                      Text(
                                        item['description'].toString(),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Golden.muted,
                                          fontSize: 11,
                                          height: 1.4,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              GoldenIconButton(
                                icon: Icons.delete_outline_rounded,
                                tooltip: 'إزالة من المفضلة',
                                size: 42,
                                onTap: () async {
                                  await CinemaLibraryService.removeBookmark(
                                      url);
                                  if (mounted) await _load();
                                },
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
      );
}

class CinemaDownloadsScreen extends StatefulWidget {
  const CinemaDownloadsScreen({super.key});
  @override
  State<CinemaDownloadsScreen> createState() => _CinemaDownloadsScreenState();
}

class _CinemaDownloadsScreenState extends State<CinemaDownloadsScreen> {
  List<Map<String, dynamic>> _items = const [];
  bool _ready = false;
  Timer? _timer;
  final Map<String, CinemaDownloadSpeedTracker> _trackers =
      <String, CinemaDownloadSpeedTracker>{};
  final Map<String, double> _speeds = <String, double>{};
  String? _lastItemsSignature;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    await CinemaLibraryService.initialize();
    await CinemaLibraryService.refreshDownloads();
    if (!mounted) return;
    _applyItems();
  }

  void _applyItems() {
    final items = CinemaLibraryService.getDownloads();
    // The 1s poll usually sees identical records; rebuilding the whole
    // downloads list every second is waste, so skip unchanged snapshots.
    final signature = items
        .map((item) =>
            '${item['id']}|${item['status']}|${item['sizeBytes']}|'
            '${item['totalBytes']}|${item['progressFraction']}')
        .join(';');
    final hasActive = items.any(
      (item) => parseCinemaDownloadStatus(item['status']).isActive,
    );
    if (_ready && signature == _lastItemsSignature) {
      _syncPollingTimer(hasActive);
      return;
    }
    _lastItemsSignature = signature;
    for (final item in items) {
      final id = item['id'].toString();
      if (parseCinemaDownloadStatus(item['status']).isActive) {
        _speeds[id] = (_trackers[id] ??= CinemaDownloadSpeedTracker()).add(
          (item['sizeBytes'] as num?)?.toInt() ?? 0,
        );
      }
    }
    setState(() {
      _items = items;
      _ready = true;
    });
    _syncPollingTimer(hasActive);
  }

  void _syncPollingTimer(bool hasActive) {
    if (!hasActive) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    // Keep one periodic timer instead of cancelling/recreating it on
    // every tick. Ticks do no IO or rebuilds while this screen is covered
    // by another route or the app is backgrounded.
    _timer ??= Timer.periodic(const Duration(seconds: 1), (_) async {
      if (!mounted ||
          WidgetsBinding.instance.lifecycleState !=
              AppLifecycleState.resumed ||
          !(ModalRoute.of(context)?.isCurrent ?? true)) {
        return;
      }
      await CinemaLibraryService.refreshDownloads();
      if (mounted) _applyItems();
    });
  }

  @override
  Widget build(BuildContext context) => _goldenScaffold(
        title: 'مكتبة التحميلات',
        subtitle: 'تنزيلاتك تعمل في الخلفية وتُحفظ هنا للمشاهدة دون إنترنت',
        icon: Icons.download_rounded,
        actions: <Widget>[
          GoldenIconButton(
            icon: Icons.refresh_rounded,
            tooltip: 'تحديث',
            onTap: _load,
          ),
        ],
        body: !_ready
            ? const Center(child: CircularProgressIndicator(color: Golden.gold))
            : _items.isEmpty
                ? const _EmptyLibrary(
                    icon: Icons.download_for_offline_outlined,
                    title: 'لا توجد تنزيلات بعد',
                    subtitle:
                        'نزّل فيلماً أو حلقة من صفحة التفاصيل وستظهر هنا مع حالتها، وسيستمر التنزيل في الخلفية حتى لو غادرت التطبيق.',
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 28),
                    itemCount: _items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 11),
                    itemBuilder: (context, index) {
                      final item = _items[index];
                      final id = item['id'].toString();
                      final status = parseCinemaDownloadStatus(item['status']);
                      final path = (item['path'] ?? '').toString();
                      final file = File(path);
                      final exists =
                          status == CinemaDownloadStatus.successful &&
                              path.isNotEmpty &&
                              file.existsSync();
                      final received =
                          (item['sizeBytes'] as num?)?.toInt() ?? 0;
                      final total = (item['totalBytes'] as num?)?.toInt() ?? 0;
                      final fraction = total > 0
                          ? (received / total).clamp(0.0, 1.0).toDouble()
                          : ((item['progressFraction'] as num?)?.toDouble() ??
                                  0)
                              .clamp(0.0, 1.0)
                              .toDouble();
                      final speed = formatCinemaSpeed(_speeds[id] ?? 0);
                      final poster = (item['posterUrl'] ?? '').toString();
                      return Container(
                        padding: const EdgeInsets.all(13),
                        decoration: Golden.card(radius: 19),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Container(
                                  width: 56,
                                  height: 72,
                                  clipBehavior: Clip.antiAlias,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: Golden.goldDeep.withOpacity(0.6),
                                    ),
                                    gradient: Golden.panelGradient,
                                  ),
                                  child: poster.startsWith('http')
                                      ? Image.network(
                                          poster,
                                          cacheWidth:
                                              imageCacheWidthFor(context, 56),
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) =>
                                              const Icon(
                                            Icons.video_file_rounded,
                                            color: Golden.gold,
                                            size: 28,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.video_file_rounded,
                                          color: Golden.gold,
                                          size: 28,
                                        ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        cleanCinemaDisplayTitle(
                                          (item['title'] ??
                                                  item['filename'] ??
                                                  'فيديو')
                                              .toString(),
                                        ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Golden.text,
                                          fontWeight: FontWeight.w900,
                                          fontSize: 14,
                                          height: 1.3,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      _SmallGoldenChip(
                                        icon: status ==
                                                CinemaDownloadStatus.successful
                                            ? Icons.check_circle_rounded
                                            : status ==
                                                    CinemaDownloadStatus.failed
                                                ? Icons.error_rounded
                                                : Icons.downloading_rounded,
                                        text: status.labelAr,
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        status ==
                                                CinemaDownloadStatus.successful
                                            ? exists
                                                ? '${formatCinemaBytes(received)} • محفوظ على الجهاز'
                                                : 'الملف غير موجود على الجهاز'
                                            : total > 0
                                                ? '${formatCinemaBytes(received)} من ${formatCinemaBytes(total)}${speed.isEmpty ? '' : ' • $speed'}'
                                                : 'تم تنزيل ${formatCinemaBytes(received)}${speed.isEmpty ? '' : ' • $speed'}',
                                        style: const TextStyle(
                                          color: Golden.muted,
                                          fontSize: 11,
                                        ),
                                      ),
                                      if (status ==
                                              CinemaDownloadStatus.failed &&
                                          (item['error'] ?? '')
                                              .toString()
                                              .isNotEmpty) ...<Widget>[
                                        const SizedBox(height: 5),
                                        Text(
                                          item['error'].toString(),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Color(0xFFF0A0A8),
                                            fontSize: 11,
                                            height: 1.35,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                if (status.isActive)
                                  Text(
                                    '${(fraction * 100).round()}%',
                                    style: const TextStyle(
                                      color: Golden.gold,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 16,
                                    ),
                                  ),
                              ],
                            ),
                            if (status.isActive) ...<Widget>[
                              const SizedBox(height: 12),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: LinearProgressIndicator(
                                  value: fraction == 0 ? null : fraction,
                                  minHeight: 7,
                                  backgroundColor:
                                      Colors.white.withOpacity(0.12),
                                  valueColor:
                                      const AlwaysStoppedAnimation<Color>(
                                    Golden.gold,
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 12),
                            Row(
                              children: <Widget>[
                                if (exists)
                                  Expanded(
                                    child: FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                        backgroundColor: Golden.gold,
                                        foregroundColor:
                                            const Color(0xFF2A1C05),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(14),
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 12,
                                        ),
                                      ),
                                      onPressed: () =>
                                          Navigator.of(context).push<void>(
                                        MaterialPageRoute<void>(
                                          builder: (_) => CinemaPlayerScreen(
                                            title:
                                                (item['title'] ?? 'فيديو محفوظ')
                                                    .toString(),
                                            file: file,
                                          ),
                                        ),
                                      ),
                                      icon:
                                          const Icon(Icons.play_arrow_rounded),
                                      label: const Text(
                                        'تشغيل',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w900),
                                      ),
                                    ),
                                  ),
                                if (exists) const SizedBox(width: 10),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: const Color(0xFFF16D78),
                                      side: BorderSide(
                                        color: const Color(
                                          0xFFF16D78,
                                        ).withOpacity(0.65),
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 12),
                                    ),
                                    onPressed: () async {
                                      if (status.isActive) {
                                        await CinemaLibraryService
                                            .cancelDownload(id);
                                      } else {
                                        await CinemaLibraryService
                                            .removeDownload(id);
                                      }
                                      if (mounted) await _load();
                                    },
                                    icon: Icon(
                                      status.isActive
                                          ? Icons.cancel_rounded
                                          : Icons.delete_outline_rounded,
                                      size: 19,
                                    ),
                                    label: Text(
                                      status.isActive ? 'إلغاء التنزيل' : 'حذف',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
      );
}

class CinemaSettingsScreen extends StatefulWidget {
  const CinemaSettingsScreen({super.key});
  @override
  State<CinemaSettingsScreen> createState() => _CinemaSettingsScreenState();
}

class _CinemaSettingsScreenState extends State<CinemaSettingsScreen> {
  bool _rememberHistory = true;
  bool _showNotices = true;
  bool _preferNativePlayer = true;
  bool _confirmDownloads = true;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    await CinemaLibraryService.initialize();
    if (!mounted) return;
    setState(() {
      _rememberHistory =
          CinemaLibraryService.setting('rememberHistory', defaultValue: true) ==
              true;
      _showNotices = CinemaLibraryService.setting(
            'showSourceNotices',
            defaultValue: true,
          ) ==
          true;
      _preferNativePlayer = CinemaLibraryService.setting(
            'preferNativePlayer',
            defaultValue: true,
          ) ==
          true;
      _confirmDownloads = CinemaLibraryService.setting(
            'confirmDownloads',
            defaultValue: true,
          ) ==
          true;
      _ready = true;
    });
  }

  Future<void> _save(String key, bool value) async =>
      CinemaLibraryService.setSetting(key, value);

  @override
  Widget build(BuildContext context) => _goldenScaffold(
        title: 'تخصيص تجربة السينما',
        subtitle: 'اضبط المكتبة والمشغّل والتنزيل على ذوقك',
        icon: Icons.tune_rounded,
        body: !_ready
            ? const Center(child: CircularProgressIndicator(color: Golden.gold))
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 28),
                children: <Widget>[
                  const GoldenSectionTitle('التجربة والمكتبة'),
                  const SizedBox(height: 13),
                  _settingTile(
                    icon: Icons.history_rounded,
                    title: 'حفظ سجل المشاهدة',
                    subtitle: 'لإظهار آخر الصفحات التي فتحتها داخل السينما.',
                    value: _rememberHistory,
                    onChanged: (v) async {
                      setState(() => _rememberHistory = v);
                      await _save('rememberHistory', v);
                    },
                  ),
                  _settingTile(
                    icon: Icons.info_outline_rounded,
                    title: 'إظهار ملاحظات المصادر',
                    subtitle:
                        'مثل قيود الشبكة أو المصدر الذي يتطلب موصلًا خاصًا.',
                    value: _showNotices,
                    onChanged: (v) async {
                      setState(() => _showNotices = v);
                      await _save('showSourceNotices', v);
                    },
                  ),
                  _settingTile(
                    icon: Icons.play_circle_outline_rounded,
                    title: 'تفضيل مشغل أرام عند توفر رابط مباشر',
                    subtitle:
                        'تظهر خيارات المشغل عند اكتشاف رابط فيديو قابل للتشغيل.',
                    value: _preferNativePlayer,
                    onChanged: (v) async {
                      setState(() => _preferNativePlayer = v);
                      await _save('preferNativePlayer', v);
                    },
                  ),
                  _settingTile(
                    icon: Icons.download_rounded,
                    title: 'تأكيد بدء التنزيل',
                    subtitle: 'تجنب تنزيل ملف كبير دون تأكيد المستخدم.',
                    value: _confirmDownloads,
                    onChanged: (v) async {
                      setState(() => _confirmDownloads = v);
                      await _save('confirmDownloads', v);
                    },
                  ),
                ],
              ),
      );

  Widget _settingTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) =>
      Container(
        margin: const EdgeInsets.only(bottom: 11),
        padding: const EdgeInsets.all(14),
        decoration: Golden.card(radius: 19),
        child: Row(
          children: <Widget>[
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const RadialGradient(
                  colors: <Color>[Color(0xFF4A3512), Color(0xFF171006)],
                ),
                border: Border.all(color: Golden.gold.withOpacity(0.75)),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                      color: Golden.gold.withOpacity(0.2), blurRadius: 14),
                ],
              ),
              child: Icon(icon, color: const Color(0xFFFFD98A), size: 24),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: const TextStyle(
                      color: Golden.text,
                      fontWeight: FontWeight.w900,
                      fontSize: 14,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: Golden.muted,
                      fontSize: 11,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Switch.adaptive(
              value: value,
              onChanged: onChanged,
              activeColor: const Color(0xFF2A1C05),
              activeTrackColor: Golden.gold,
              inactiveThumbColor: Golden.muted,
              inactiveTrackColor: Golden.panelLight,
            ),
          ],
        ),
      );
}

class _SmallGoldenChip extends StatelessWidget {
  const _SmallGoldenChip({required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: Golden.goldDeep.withOpacity(0.14),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Golden.goldDeep.withOpacity(0.45)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 13, color: Golden.gold),
            const SizedBox(width: 5),
            Text(
              text,
              style: const TextStyle(
                color: Golden.text,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      );
}

class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary({
    required this.icon,
    required this.title,
    required this.subtitle,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(26),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 34),
            decoration: Golden.card(radius: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 78,
                  height: 78,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const RadialGradient(
                      colors: <Color>[Color(0xFF4A3512), Color(0xFF171006)],
                    ),
                    border: Border.all(color: Golden.gold.withOpacity(0.8)),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                          color: Golden.gold.withOpacity(0.28), blurRadius: 22),
                    ],
                  ),
                  child: Icon(icon, size: 38, color: const Color(0xFFFFD98A)),
                ),
                const SizedBox(height: 16),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: Golden.title(18),
                ),
                const SizedBox(height: 8),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Golden.muted,
                    height: 1.55,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

class _LibraryPoster extends StatelessWidget {
  const _LibraryPoster();
  @override
  Widget build(BuildContext context) => Container(
        width: 62,
        height: 86,
        decoration: const BoxDecoration(gradient: Golden.panelGradient),
        alignment: Alignment.center,
        child: const Icon(Icons.movie_outlined, color: Golden.gold),
      );
}

String _categoryLabel(Object? raw) =>
    CinemaCategoryLabel.parse(raw)?.labelAr ?? 'غير مصنف';
