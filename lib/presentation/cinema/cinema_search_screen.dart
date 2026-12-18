import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../services/cinema/cinema_models.dart';
import 'cinema_source_browser_screen.dart';

class CinemaSearchScreen extends StatefulWidget {
  const CinemaSearchScreen({super.key, required this.initialCategory});
  final CinemaCategory initialCategory;
  @override
  State<CinemaSearchScreen> createState() => _CinemaSearchScreenState();
}

class _CinemaSearchScreenState extends State<CinemaSearchScreen> {
  late CinemaCategory _category = widget.initialCategory;
  final TextEditingController _query = TextEditingController();
  bool _submitted = false;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final providers = cinemaProviders
        .where((p) => p.categories.contains(_category))
        .toList();
    return Scaffold(
      backgroundColor: AppColors.backgroundDeep,
      appBar: AppBar(title: const Text('البحث في السينما')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: TextField(
              controller: _query,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => setState(() => _submitted = true),
              decoration: InputDecoration(
                hintText: 'اكتب اسم الفيلم أو المسلسل أو الأنمي',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: IconButton(
                  onPressed: () {
                    _query.clear();
                    setState(() => _submitted = false);
                  },
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
            ),
          ),
          SizedBox(
            height: 49,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              children: [
                for (final category in CinemaCategory.values) ...[
                  ChoiceChip(
                    label: Text(category.labelAr),
                    selected: _category == category,
                    onSelected: (_) => setState(() {
                      _category = category;
                      _submitted = _query.text.trim().isNotEmpty;
                    }),
                  ),
                  const SizedBox(width: 7),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            child: Align(
              alignment: Alignment.centerRight,
              child: Text(
                _submitted
                    ? 'افتح نتائج البحث في أحد المصادر'
                    : 'اختر مصدرًا للبحث عن عملك داخله',
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 12,
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 18),
              itemCount: providers.length,
              separatorBuilder: (_, __) => const SizedBox(height: 7),
              itemBuilder: (context, index) {
                final provider = providers[index];
                return Container(
                  decoration: BoxDecoration(
                    color: AppColors.backgroundPanel,
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(
                      color: AppColors.goldHairline.withOpacity(0.2),
                    ),
                  ),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: AppColors.accentGold.withOpacity(0.13),
                      child: Icon(
                        provider.apiOnly
                            ? Icons.build_circle_outlined
                            : Icons.language_rounded,
                        color: provider.apiOnly
                            ? AppColors.warning
                            : AppColors.accentGold,
                      ),
                    ),
                    title: Text(
                      provider.name,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      provider.apiOnly
                          ? 'يتطلب موصلًا خاصًا'
                          : provider.notice.isNotEmpty
                          ? provider.notice
                          : provider.homeUrl ?? 'مصدر إلكتروني',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 11,
                      ),
                    ),
                    trailing: Icon(
                      provider.apiOnly
                          ? Icons.info_outline_rounded
                          : Icons.arrow_forward_ios_rounded,
                      size: 16,
                      color: provider.apiOnly
                          ? AppColors.warning
                          : AppColors.accentPrimary,
                    ),
                    onTap: () {
                      if (provider.apiOnly) {
                        showDialog<void>(
                          context: context,
                          builder: (context) => AlertDialog(
                            title: Text(provider.name),
                            content: Text(provider.notice),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(context),
                                child: const Text('حسنًا'),
                              ),
                            ],
                          ),
                        );
                        return;
                      }
                      final term = _query.text.trim();
                      final url = _submitted && term.isNotEmpty
                          ? provider.searchUrl(term, _category)
                          : provider.startUrl(_category);
                      if (url == null) return;
                      Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => CinemaSourceBrowserScreen(
                            provider: provider,
                            category: _category,
                            initialUrl: url,
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
