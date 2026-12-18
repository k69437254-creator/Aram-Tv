import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../services/cinema/cinema_library_service.dart';
import '../../services/cinema/cinema_models.dart';
import '../../services/cinema/cinema_source_registry.dart';
import 'cinema_player_screen.dart';
import 'cinema_source_browser_screen.dart';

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
      final reason = registration?.technicalNote ?? registration?.status.labelAr ??
          'لا يوجد تسجيل موصل لهذا المصدر';
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('المصدر غير مدعوم داخل محرك السينما'),
          content: Text('${provider.name}\n$reason'),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('حسنًا')),
          ],
        ),
      );
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => CinemaSourceBrowserScreen(
          provider: provider,
          category:
              CinemaCategoryLabel.parse(item['category']) ??
              CinemaCategory.movie,
          initialUrl: url,
        ),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.backgroundDeep,
    appBar: AppBar(title: const Text('مفضلة السينما')),
    body: !_ready
        ? const Center(
            child: CircularProgressIndicator(color: AppColors.accentPrimary),
          )
        : _items.isEmpty
        ? const _EmptyLibrary(
            icon: Icons.favorite_border_rounded,
            title: 'مفضلتك فارغة',
            subtitle: 'افتح عملًا من أحد المصادر ثم اضغط زر المفضلة لحفظه هنا.',
          )
        : ListView.separated(
            padding: const EdgeInsets.all(14),
            itemCount: _items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 9),
            itemBuilder: (context, index) {
              final item = _items[index];
              final provider = cinemaProviderById(
                item['providerId']?.toString(),
              );
              final poster = (item['posterUrl'] ?? '').toString();
              final url = (item['url'] ?? '').toString();
              return Container(
                decoration: BoxDecoration(
                  color: AppColors.backgroundPanel,
                  borderRadius: BorderRadius.circular(17),
                  border: Border.all(
                    color: AppColors.goldHairline.withOpacity(0.22),
                  ),
                ),
                child: ListTile(
                  onTap: () => _open(item),
                  contentPadding: const EdgeInsets.all(10),
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: poster.startsWith('http')
                        ? Image.network(
                            poster,
                            width: 62,
                            height: 84,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                const _LibraryPoster(),
                          )
                        : const _LibraryPoster(),
                  ),
                  title: Text(
                    (item['title'] ?? provider?.name ?? 'عمل محفوظ').toString(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(
                      '${provider?.name ?? 'مصدر'} • ${_categoryLabel(item['category'])}\n${(item['description'] ?? '').toString()}',
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 11,
                        height: 1.3,
                      ),
                    ),
                  ),
                  trailing: IconButton(
                    tooltip: 'إزالة من المفضلة',
                    onPressed: () async {
                      await CinemaLibraryService.removeBookmark(url);
                      if (mounted) await _load();
                    },
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      color: AppColors.danger,
                    ),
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

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    await CinemaLibraryService.initialize();
    if (!mounted) return;
    setState(() {
      _items = CinemaLibraryService.getDownloads();
      _ready = true;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.backgroundDeep,
    appBar: AppBar(
      title: const Text('مكتبة التحميلات'),
      actions: [
        IconButton(
          tooltip: 'تحديث',
          onPressed: _load,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    body: !_ready
        ? const Center(
            child: CircularProgressIndicator(color: AppColors.accentPrimary),
          )
        : _items.isEmpty
        ? const _EmptyLibrary(
            icon: Icons.download_for_offline_outlined,
            title: 'لا توجد تنزيلات بعد',
            subtitle: 'تظهر هنا ملفات الفيديو المباشرة التي يتيح المصدر تنزيلها. ملفات HLS/DASH ليست تنزيلات مباشرة.',
          )
        : ListView.separated(
            padding: const EdgeInsets.all(14),
            itemCount: _items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final item = _items[index];
              final path = (item['path'] ?? '').toString();
              final file = File(path);
              final exists = file.existsSync();
              return Container(
                decoration: BoxDecoration(
                  color: AppColors.backgroundPanel,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: AppColors.goldHairline.withOpacity(0.2),
                  ),
                ),
                child: ListTile(
                  leading: Container(
                    width: 47,
                    height: 58,
                    decoration: BoxDecoration(
                      color: AppColors.backgroundElevated,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.video_file_rounded,
                      color: AppColors.accentGold,
                    ),
                  ),
                  title: Text(
                    (item['title'] ?? item['filename'] ?? 'فيديو').toString(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    exists
                        ? '${_humanSize((item['sizeBytes'] as num?)?.toInt() ?? 0)} • محفوظ على الجهاز'
                        : 'الملف غير موجود على الجهاز',
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11,
                    ),
                  ),
                  onTap: !exists
                      ? null
                      : () => Navigator.of(context).push<void>(
                          MaterialPageRoute<void>(
                            builder: (_) => CinemaPlayerScreen(
                              title: (item['title'] ?? 'فيديو محفوظ')
                                  .toString(),
                              file: file,
                            ),
                          ),
                        ),
                  trailing: IconButton(
                    tooltip: 'حذف التنزيل',
                    onPressed: () async {
                      await CinemaLibraryService.removeDownload(
                        (item['id'] ?? '').toString(),
                      );
                      if (mounted) await _load();
                    },
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      color: AppColors.danger,
                    ),
                  ),
                ),
              );
            },
          ),
  );

  String _humanSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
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
      _showNotices =
          CinemaLibraryService.setting(
            'showSourceNotices',
            defaultValue: true,
          ) ==
          true;
      _preferNativePlayer =
          CinemaLibraryService.setting(
            'preferNativePlayer',
            defaultValue: true,
          ) ==
          true;
      _confirmDownloads =
          CinemaLibraryService.setting(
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
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.backgroundDeep,
    appBar: AppBar(title: const Text('تخصيص تجربة السينما')),
    body: !_ready
        ? const Center(
            child: CircularProgressIndicator(color: AppColors.accentPrimary),
          )
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'التجربة والمكتبة',
                style: TextStyle(
                  color: AppColors.accentGold,
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                ),
              ),
              const SizedBox(height: 10),
              _settingTile(
                'حفظ سجل المشاهدة',
                'لإظهار آخر الصفحات التي فتحتها داخل السينما.',
                _rememberHistory,
                (v) async {
                  setState(() => _rememberHistory = v);
                  await _save('rememberHistory', v);
                },
              ),
              _settingTile(
                'إظهار ملاحظات المصادر',
                'مثل قيود الشبكة أو المصدر الذي يتطلب موصلًا خاصًا.',
                _showNotices,
                (v) async {
                  setState(() => _showNotices = v);
                  await _save('showSourceNotices', v);
                },
              ),
              _settingTile(
                'تفضيل مشغل أرام عند توفر رابط مباشر',
                'تظهر خيارات المشغل عند اكتشاف رابط فيديو قابل للتشغيل.',
                _preferNativePlayer,
                (v) async {
                  setState(() => _preferNativePlayer = v);
                  await _save('preferNativePlayer', v);
                },
              ),
              _settingTile(
                'تأكيد بدء التنزيل',
                'تجنب تنزيل ملف كبير دون تأكيد المستخدم.',
                _confirmDownloads,
                (v) async {
                  setState(() => _confirmDownloads = v);
                  await _save('confirmDownloads', v);
                },
              ),
              const SizedBox(height: 20),
              const Text(
                'تنبيه التوافق',
                style: TextStyle(
                  color: AppColors.accentGold,
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.backgroundPanel,
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(
                    color: AppColors.goldHairline.withOpacity(0.2),
                  ),
                ),
                child: const Text(
                  'تُفتح المواقع من الإنترنت عند الطلب ولا تُضمّن مكتبات الأفلام داخل APK. التشغيل داخل مشغل أرام يعتمد على أن يكشف الموقع رابط وسائط مباشرًا وتسمح ترويساته بالتشغيل. التنزيل دون اتصال مخصص للملفات المباشرة التي يتيحها المصدر؛ قوائم HLS/DASH المحمية لا تُحوّل إلى ملفات تنزيل تلقائيًا.',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    height: 1.45,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
  );

  Widget _settingTile(
    String title,
    String subtitle,
    bool value,
    ValueChanged<bool> onChanged,
  ) => Container(
    margin: const EdgeInsets.only(bottom: 9),
    decoration: BoxDecoration(
      color: AppColors.backgroundPanel,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppColors.goldHairline.withOpacity(0.18)),
    ),
    child: SwitchListTile.adaptive(
      value: value,
      onChanged: onChanged,
      activeColor: AppColors.accentPrimary,
      title: Text(
        title,
        style: const TextStyle(
          color: AppColors.textPrimary,
          fontWeight: FontWeight.w700,
          fontSize: 13,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(
          color: AppColors.textMuted,
          fontSize: 11,
          height: 1.3,
        ),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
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
      padding: const EdgeInsets.all(30),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 49, color: AppColors.accentGold),
          const SizedBox(height: 12),
          Text(
            title,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.textMuted, height: 1.45),
          ),
        ],
      ),
    ),
  );
}

class _LibraryPoster extends StatelessWidget {
  const _LibraryPoster();
  @override
  Widget build(BuildContext context) => Container(
    width: 62,
    height: 84,
    color: AppColors.backgroundElevated,
    alignment: Alignment.center,
    child: const Icon(Icons.movie_outlined, color: AppColors.accentGold),
  );
}

String _categoryLabel(Object? raw) =>
    CinemaCategoryLabel.parse(raw)?.labelAr ?? 'غير مصنف';
