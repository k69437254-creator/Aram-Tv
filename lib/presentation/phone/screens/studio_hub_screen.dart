import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/models.dart';
import '../../../state/providers.dart';

class StudioHubScreen extends StatelessWidget {
  const StudioHubScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(
                children: [
                  Text(
                    'الاستوديو',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            const TabBar(
              isScrollable: true,
              indicatorColor: AppColors.accentPrimary,
              labelColor: AppColors.accentPrimary,
              unselectedLabelColor: AppColors.textMuted,
              tabs: [
                Tab(text: 'الأقمار الصناعية'),
                Tab(text: 'الترددات'),
                Tab(text: 'القنوات'),
                Tab(text: 'استيراد وتصدير'),
              ],
            ),
            const Expanded(
              child: TabBarView(
                children: [
                  _SatellitesTab(),
                  _TranspondersTab(),
                  _ChannelsTab(),
                  _ImportExportTab(),
                ],
              ),
            ),
            const SizedBox(height: 90),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// الأقمار الصناعية
// ---------------------------------------------------------------------------

class _SatellitesTab extends ConsumerWidget {
  const _SatellitesTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final satellites = ref.watch(satellitesProvider);
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.small(
        backgroundColor: AppColors.accentPrimary,
        onPressed: () => _showSatelliteDialog(context, ref),
        child: const Icon(Icons.add, color: Colors.black),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
        itemCount: satellites.length,
        itemBuilder: (context, i) {
          final s = satellites[i];
          return Card(
            color: AppColors.backgroundElevated,
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              title: Text(
                s.displayName,
                style: const TextStyle(color: AppColors.textPrimary),
              ),
              subtitle: Text(
                s.orbitalLabel,
                style: AppTypography.tabularNumbers(
                  size: 12,
                  color: AppColors.textMuted,
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Switch(
                    value: s.isEnabled,
                    activeColor: AppColors.accentPrimary,
                    onChanged: (_) async {
                      await ref.read(satelliteRepoProvider).toggleEnabled(s.id);
                      ref.read(dataRevisionProvider.notifier).state++;
                    },
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.edit,
                      size: 18,
                      color: AppColors.textMuted,
                    ),
                    onPressed: () =>
                        _showSatelliteDialog(context, ref, satellite: s),
                  ),
                  if (!s.isBuiltIn)
                    IconButton(
                      icon: const Icon(
                        Icons.delete_outline,
                        size: 18,
                        color: AppColors.danger,
                      ),
                      onPressed: () async {
                        await ref.read(satelliteRepoProvider).delete(s.id);
                        ref.read(dataRevisionProvider.notifier).state++;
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

  void _showSatelliteDialog(
    BuildContext context,
    WidgetRef ref, {
    Satellite? satellite,
  }) {
    final nameCtrl = TextEditingController(text: satellite?.displayName ?? '');
    final posCtrl = TextEditingController(
      text: satellite?.orbitalPosition.toString() ?? '',
    );
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.backgroundPanel,
        title: Text(
          satellite == null ? 'إضافة قمر صناعي' : 'تعديل القمر الصناعي',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'الاسم'),
            ),
            TextField(
              controller: posCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                signed: true,
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'الموقع المداري (شرق موجب، غرب سالب)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () async {
              final pos = double.tryParse(posCtrl.text) ?? 0;
              if (nameCtrl.text.trim().isEmpty) return;
              await ref
                  .read(satelliteRepoProvider)
                  .upsert(
                    id: satellite?.id,
                    name: nameCtrl.text.trim(),
                    orbitalPosition: pos,
                    isEnabled: satellite?.isEnabled ?? true,
                  );
              ref.read(dataRevisionProvider.notifier).state++;
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// الترددات
// ---------------------------------------------------------------------------

class _TranspondersTab extends ConsumerStatefulWidget {
  const _TranspondersTab();
  @override
  ConsumerState<_TranspondersTab> createState() => _TranspondersTabState();
}

class _TranspondersTabState extends ConsumerState<_TranspondersTab> {
  String? _selectedSatId;

  @override
  Widget build(BuildContext context) {
    final satellites = ref.watch(satellitesProvider);
    if (satellites.isEmpty) {
      return const Center(
        child: Text(
          'أضف قمراً صناعياً أولاً',
          style: TextStyle(color: AppColors.textMuted),
        ),
      );
    }
    _selectedSatId ??= satellites.first.id;
    final transponders = ref.watch(
      transpondersForSatelliteProvider(_selectedSatId!),
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.small(
        backgroundColor: AppColors.accentPrimary,
        onPressed: () => _showTransponderDialog(context, ref, _selectedSatId!),
        child: const Icon(Icons.add, color: Colors.black),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: DropdownButtonFormField<String>(
              value: _selectedSatId,
              dropdownColor: AppColors.backgroundPanel,
              decoration: const InputDecoration(labelText: 'القمر الصناعي'),
              items: [
                for (final s in satellites)
                  DropdownMenuItem(
                    value: s.id,
                    child: Text('${s.displayName} (${s.orbitalLabel})'),
                  ),
              ],
              onChanged: (v) => setState(() => _selectedSatId = v),
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
              itemCount: transponders.length,
              itemBuilder: (context, i) {
                final t = transponders[i];
                return Card(
                  color: AppColors.backgroundElevated,
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    title: Text(
                      t.displayCode,
                      style: AppTypography.tabularNumbers(size: 14),
                    ),
                    subtitle: Text(
                      (t.id == 'tp_iptv_internet' ||
                              t.id.startsWith('tp_sport_'))
                          ? 'إعدادات القنوات'
                          : 'FEC ${t.fec}  •  ${t.standard.name.toUpperCase()}',
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 11,
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(
                            Icons.edit,
                            size: 18,
                            color: AppColors.textMuted,
                          ),
                          onPressed: () => _showTransponderDialog(
                            context,
                            ref,
                            _selectedSatId!,
                            transponder: t,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.delete_outline,
                            size: 18,
                            color: AppColors.danger,
                          ),
                          onPressed: () async {
                            final deleted = await ref
                                .read(transponderRepoProvider)
                                .delete(t.id);
                            if (!context.mounted) return;
                            if (!deleted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'لا يمكن حذف هذا التردد لأنه مرتبط بقنوات. لم تُحذف أي قناة.',
                                  ),
                                ),
                              );
                              return;
                            }
                            ref.read(dataRevisionProvider.notifier).state++;
                          },
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  void _showTransponderDialog(
    BuildContext context,
    WidgetRef ref,
    String satelliteId, {
    Transponder? transponder,
  }) {
    final freqCtrl = TextEditingController(
      text: transponder?.frequencyMhz.toString() ?? '',
    );
    final srCtrl = TextEditingController(
      text: transponder?.symbolRateKs.toString() ?? '27500',
    );
    final fecCtrl = TextEditingController(
      text: transponder?.id == 'tp_iptv_internet'
          ? 'Auto'
          : (transponder?.fec ?? '3/4'),
    );
    // Do not preload labels that may identify internal playlist providers.
    final labelCtrl = TextEditingController();
    var pol = transponder?.polarization ?? Polarization.horizontal;
    var std = transponder?.standard ?? BroadcastStandard.dvbS2;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: AppColors.backgroundPanel,
          title: Text(transponder == null ? 'إضافة تردد' : 'تعديل التردد'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: freqCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'التردد (MHz)'),
                ),
                DropdownButtonFormField<Polarization>(
                  value: pol,
                  dropdownColor: AppColors.backgroundPanel,
                  decoration: const InputDecoration(labelText: 'الاستقطاب'),
                  items: Polarization.values
                      .map(
                        (p) => DropdownMenuItem(
                          value: p,
                          child: Text(p.shortCode),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setLocal(() => pol = v!),
                ),
                TextField(
                  controller: srCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'معدل الترميز (Symbol Rate)',
                  ),
                ),
                TextField(
                  controller: fecCtrl,
                  decoration: const InputDecoration(labelText: 'FEC'),
                ),
                DropdownButtonFormField<BroadcastStandard>(
                  value: std,
                  dropdownColor: AppColors.backgroundPanel,
                  decoration: const InputDecoration(labelText: 'نوع البث'),
                  items: const [
                    DropdownMenuItem(
                      value: BroadcastStandard.dvbS,
                      child: Text('DVB-S'),
                    ),
                    DropdownMenuItem(
                      value: BroadcastStandard.dvbS2,
                      child: Text('DVB-S2'),
                    ),
                    DropdownMenuItem(
                      value: BroadcastStandard.dvbS2x,
                      child: Text('DVB-S2X'),
                    ),
                  ],
                  onChanged: (v) => setLocal(() => std = v!),
                ),
                TextField(
                  controller: labelCtrl,
                  decoration: const InputDecoration(
                    labelText: 'وصف الباقة (اختياري)',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () async {
                final freq = int.tryParse(freqCtrl.text);
                if (freq == null) return;
                await ref
                    .read(transponderRepoProvider)
                    .upsert(
                      id: transponder?.id,
                      satelliteId: satelliteId,
                      frequencyMhz: freq,
                      polarization: pol,
                      symbolRateKs: int.tryParse(srCtrl.text) ?? 27500,
                      fec: fecCtrl.text.trim(),
                      standard: std,
                      label: labelCtrl.text.trim().isEmpty
                          ? transponder?.label
                          : labelCtrl.text.trim(),
                    );
                ref.read(dataRevisionProvider.notifier).state++;
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// القنوات
// ---------------------------------------------------------------------------

class _ChannelsTab extends ConsumerWidget {
  const _ChannelsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final channels = ref.watch(allChannelsProvider);
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.small(
        backgroundColor: AppColors.accentPrimary,
        onPressed: () => _showChannelDialog(context, ref),
        child: const Icon(Icons.add, color: Colors.black),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
        itemCount: channels.length,
        itemBuilder: (context, i) {
          final c = channels[i];
          return Card(
            color: AppColors.backgroundElevated,
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              title: Text(
                c.name,
                style: const TextStyle(color: AppColors.textPrimary),
              ),
              subtitle: Text(
                c.category.labelAr,
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 11,
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: Icon(
                      c.isFavorite ? Icons.favorite : Icons.favorite_border,
                      size: 18,
                      color: AppColors.accentGold,
                    ),
                    onPressed: () async {
                      await ref.read(channelRepoProvider).toggleFavorite(c.id);
                      ref.read(dataRevisionProvider.notifier).state++;
                    },
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.copy_rounded,
                      size: 18,
                      color: AppColors.textMuted,
                    ),
                    onPressed: () async {
                      await ref.read(channelRepoProvider).duplicate(c.id);
                      ref.read(dataRevisionProvider.notifier).state++;
                    },
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.edit,
                      size: 18,
                      color: AppColors.textMuted,
                    ),
                    onPressed: () =>
                        _showChannelDialog(context, ref, channel: c),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.delete_outline,
                      size: 18,
                      color: AppColors.danger,
                    ),
                    onPressed: () async {
                      await ref.read(channelRepoProvider).delete(c.id);
                      ref.read(dataRevisionProvider.notifier).state++;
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

  void _showChannelDialog(
    BuildContext context,
    WidgetRef ref, {
    Channel? channel,
  }) {
    final nameCtrl = TextEditingController(text: channel?.name ?? '');
    // Existing values are never loaded into visible or selectable widgets.
    final urlCtrl = TextEditingController();
    final logoCtrl = TextEditingController();
    final pinCtrl = TextEditingController(text: channel?.parentalPin ?? '');
    var category = channel?.category ?? ChannelCategory.general;

    final satellites = ref.read(satellitesProvider);
    final allTransponders = [
      for (final s in satellites)
        ...ref.read(transponderRepoProvider).getForSatellite(s.id),
    ];
    if (allTransponders.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أضف تردداً واحداً على الأقل أولاً')),
      );
      return;
    }
    var selectedTpId = channel?.transponderId ?? allTransponders.first.id;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: AppColors.backgroundPanel,
          title: Text(channel == null ? 'إضافة قناة' : 'تعديل القناة'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'اسم القناة'),
                ),
                DropdownButtonFormField<String>(
                  value: selectedTpId,
                  isExpanded: true,
                  dropdownColor: AppColors.backgroundPanel,
                  decoration: const InputDecoration(
                    labelText: 'التردد / الترانسبوندر',
                  ),
                  items: [
                    for (final t in allTransponders)
                      DropdownMenuItem(
                        value: t.id,
                        child: Text(
                          t.displayCode,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setLocal(() => selectedTpId = v!),
                ),
                DropdownButtonFormField<ChannelCategory>(
                  value: category,
                  dropdownColor: AppColors.backgroundPanel,
                  decoration: const InputDecoration(labelText: 'التصنيف'),
                  items: [
                    for (final cat in ChannelCategory.values)
                      DropdownMenuItem(value: cat, child: Text(cat.labelAr)),
                  ],
                  onChanged: (v) => setLocal(() => category = v!),
                ),
                TextField(
                  controller: urlCtrl,
                  obscureText: true,
                  enableSuggestions: false,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: 'تحديث إعداد التشغيل (اختياري)',
                    helperText: channel == null
                        ? 'أدخل الإعداد المطلوب'
                        : 'اتركه فارغاً للاحتفاظ بالإعداد الحالي',
                  ),
                ),
                TextField(
                  controller: logoCtrl,
                  obscureText: true,
                  enableSuggestions: false,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: 'تحديث إعداد الشعار (اختياري)',
                    helperText: 'اتركه فارغاً للاحتفاظ بالإعداد الحالي',
                  ),
                ),
                TextField(
                  controller: pinCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'رمز قفل أبوي (اختياري، 4 أرقام)',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () async {
                final enteredSource = urlCtrl.text.trim();
                final sourceUrl = enteredSource.isEmpty
                    ? channel?.streamUrl
                    : enteredSource;
                if (nameCtrl.text.trim().isEmpty ||
                    sourceUrl == null ||
                    sourceUrl.isEmpty) {
                  return;
                }
                final uri = Uri.tryParse(sourceUrl);
                if (uri == null ||
                    !(uri.isScheme('http') || uri.isScheme('https'))) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(content: Text('تعذّر حفظ إعداد التشغيل.')),
                  );
                  return;
                }
                final enteredLogo = logoCtrl.text.trim();
                final logoUrl = enteredLogo.isEmpty
                    ? channel?.logoUrl
                    : enteredLogo;
                await ref
                    .read(channelRepoProvider)
                    .upsert(
                      id: channel?.id,
                      name: nameCtrl.text.trim(),
                      transponderId: selectedTpId,
                      category: category,
                      streamUrl: sourceUrl,
                      logoUrl: logoUrl,
                      parentalPin: pinCtrl.text.trim().isEmpty
                          ? null
                          : pinCtrl.text.trim(),
                    );
                ref.read(dataRevisionProvider.notifier).state++;
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// استيراد وتصدير
// ---------------------------------------------------------------------------

class _ImportExportTab extends ConsumerStatefulWidget {
  const _ImportExportTab();
  @override
  ConsumerState<_ImportExportTab> createState() => _ImportExportTabState();
}

class _ImportExportTabState extends ConsumerState<_ImportExportTab> {
  String? _resultMessage;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GlassPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'حماية إعدادات التشغيل',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'تم إيقاف تصدير إعدادات التشغيل ومشاركتها من واجهة التطبيق لحماية بيانات المصادر.',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          GlassPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'استيراد ملف JSON يحتوي على أقمار/ترددات/قنوات',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  icon: const Icon(Icons.file_open_outlined),
                  label: const Text('اختيار ملف واستيراد'),
                  onPressed: () async {
                    final picked = await FilePicker.platform.pickFiles(
                      type: FileType.custom,
                      allowedExtensions: ['json'],
                    );
                    final path = picked?.files.single.path;
                    if (path == null) return;
                    final content = await File(path).readAsString();
                    final result = await ref
                        .read(importExportProvider)
                        .importFromJson(content);
                    ref.read(dataRevisionProvider.notifier).state++;
                    setState(() {
                      _resultMessage =
                          'تم استيراد ${result.importedChannels} قناة'
                          '${result.hasErrors ? '\nتم تجاوز بعض العناصر غير الصالحة.' : ''}';
                    });
                  },
                ),
                if (_resultMessage != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _resultMessage!,
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
