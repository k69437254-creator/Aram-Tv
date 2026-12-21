import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme/golden_design.dart';
import '../../services/news/football_news_service.dart';
import 'football_news_screen.dart' show NewsSourceLogo;

/// قارئ خبر داخلي: الخبر يُقرأ داخل التطبيق مترجماً للعربية،
/// دون فتح أي متصفح خارجي.
class NewsReaderScreen extends StatefulWidget {
  const NewsReaderScreen({super.key, required this.item});

  final FootballNewsItem item;

  @override
  State<NewsReaderScreen> createState() => _NewsReaderScreenState();
}

class _NewsReaderScreenState extends State<NewsReaderScreen> {
  late FootballNewsItem _item;
  bool _translating = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _item = widget.item;
    _load();
  }

  Future<void> _load() async {
    try {
      final translated =
          await FootballNewsService.instance.translateBody(_item);
      if (!mounted) return;
      setState(() {
        _item = translated;
        _translating = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _translating = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final body =
        _item.displayBody.isNotEmpty ? _item.displayBody : _item.displaySummary;
    return Scaffold(
      backgroundColor: Golden.bg,
      body: GoldenBackground(
        child: SafeArea(
          child: CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: <Widget>[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
                  child: Row(
                    children: <Widget>[
                      IconButton(
                        tooltip: 'رجوع',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.arrow_back_rounded,
                            color: Golden.goldLight),
                      ),
                      NewsSourceLogo(source: _item.source, size: 40),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              _item.source,
                              style: GoogleFonts.cairo(
                                color: Golden.goldLight,
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            Text(
                              _relativeTime(_item.publishedAt),
                              style: Golden.subtitle(11.5),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'مشاركة',
                        onPressed: () => Share.share(
                          '${_item.displayTitle}\n${_item.source}',
                        ),
                        icon: const Icon(Icons.share_rounded,
                            color: Golden.muted, size: 20),
                      ),
                    ],
                  ),
                ),
              ),
              if (_item.imageUrl != null && _item.imageUrl!.startsWith('http'))
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: AspectRatio(
                        aspectRatio: 16 / 9,
                        child: Image.network(
                          _item.imageUrl!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) =>
                              Container(color: Golden.panelLight),
                          loadingBuilder: (context, child, progress) =>
                              progress == null
                                  ? child
                                  : Container(color: Golden.panelLight),
                        ),
                      ),
                    ),
                  ),
                ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                  child: Text(
                    _item.displayTitle,
                    style: GoogleFonts.cairo(
                      color: Golden.text,
                      fontSize: 21,
                      fontWeight: FontWeight.w900,
                      height: 1.6,
                    ),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 40),
                  child: _translating && body.isEmpty
                      ? Row(
                          children: <Widget>[
                            const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                color: Golden.gold,
                                strokeWidth: 2.4,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Text(
                              'جارٍ ترجمة الخبر…',
                              style: GoogleFonts.cairo(
                                color: Golden.muted,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            if (body.isNotEmpty)
                              Text(
                                body,
                                style: GoogleFonts.cairo(
                                  color: Golden.text.withOpacity(0.92),
                                  fontSize: 15.5,
                                  height: 1.95,
                                ),
                              ),
                            if (_failed) ...<Widget>[
                              const SizedBox(height: 18),
                              Text(
                                'تعذّرت ترجمة نص الخبر الآن.',
                                style: GoogleFonts.cairo(
                                  color: Golden.muted,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 10),
                              OutlinedButton.icon(
                                onPressed: () {
                                  setState(() {
                                    _translating = true;
                                    _failed = false;
                                  });
                                  _load();
                                },
                                icon: const Icon(Icons.refresh_rounded),
                                label: const Text('إعادة الترجمة'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Golden.gold,
                                  side: const BorderSide(color: Golden.gold),
                                ),
                              ),
                            ],
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _relativeTime(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return 'الآن';
    if (diff.inMinutes < 60) return 'قبل ${diff.inMinutes} دقيقة';
    if (diff.inHours < 24) return 'قبل ${diff.inHours} ساعة';
    return 'قبل ${diff.inDays} يوم';
  }
}
