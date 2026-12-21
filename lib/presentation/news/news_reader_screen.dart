import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/golden_design.dart';
import '../../services/news/football_news_service.dart';
import 'football_news_screen.dart'
    show
        NewsImage,
        NewsLikeButton,
        NewsSourceLogo,
        newsAbsoluteTime,
        newsRelativeTime;

/// تقسيم متن الخبر إلى فقرات مريحة للقراءة: فواصل الفقرات الأصلية
/// كما هي، والمتن الطويل بلا فواصل يُجمَّع جُملاً (ثلاثاً في الفقرة)
/// بدل جدار نص واحد مرهق.
List<String> newsReaderParagraphs(String body) {
  final trimmed = body.trim();
  if (trimmed.isEmpty) return const <String>[];
  final byBreaks = trimmed
      .split(RegExp(r'\n{2,}'))
      .map((paragraph) => paragraph.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((paragraph) => paragraph.isNotEmpty)
      .toList(growable: false);
  if (byBreaks.length > 1 || trimmed.length <= 520) return byBreaks;
  final sentences = RegExp(r'[^.!؟?]+[.!؟?]+["»”)]?\s*|[^.!؟?]+$')
      .allMatches(trimmed.replaceAll(RegExp(r'\s+'), ' '))
      .map((match) => match.group(0)!.trim())
      .where((sentence) => sentence.isNotEmpty)
      .toList(growable: false);
  if (sentences.length <= 3) return byBreaks;
  final paragraphs = <String>[];
  for (var i = 0; i < sentences.length; i += 3) {
    paragraphs.add(sentences.skip(i).take(3).join(' '));
  }
  return paragraphs;
}

/// قارئ خبر داخلي احترافي: ترويسة ثابتة بشعار الصحيفة واسمها وقلب
/// الإعجاب، صورة الخبر، عنوان بارز، سطر توقيت، ملخص افتتاحي مميز،
/// وفقرات عربية مريحة بخط واضح وتباعد سخي — داخل التطبيق كما نشره
/// المصدر، دون فتح أي متصفح خارجي ودون إثقال بحركات أو ظلال ثقيلة.
class NewsReaderScreen extends StatefulWidget {
  const NewsReaderScreen({super.key, required this.item});

  final FootballNewsItem item;

  @override
  State<NewsReaderScreen> createState() => _NewsReaderScreenState();
}

class _NewsReaderScreenState extends State<NewsReaderScreen> {
  final ScrollController _scrollController = ScrollController();
  late FootballNewsItem _item;
  bool _loadingBody = true;
  bool _failed = false;
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    _item = widget.item;
    _scrollController.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final extent = position.maxScrollExtent;
    final value =
        extent <= 0 ? 0.0 : (position.pixels / extent).clamp(0.0, 1.0);
    // تحديث شريط التقدم فقط عند تغير مرئي، لا في كل بكسل تمرير.
    if ((value - _progress).abs() >= 0.01) {
      setState(() => _progress = value);
    }
  }

  Future<void> _load() async {
    try {
      final loaded = await FootballNewsService.instance.loadReaderBody(_item);
      if (!mounted) return;
      setState(() {
        _item = loaded;
        _loadingBody = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingBody = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final body = _item.displayBody;
    final summary = _item.displaySummary;
    // الملخص الافتتاحي يظهر فقط إن أضاف شيئاً على المتن، لا مكرراً
    // لأول فقراته.
    final showLead = summary.isNotEmpty &&
        body.isNotEmpty &&
        !body.startsWith(summary) &&
        !summary.startsWith(body.split('\n').first.trim());
    final paragraphs = newsReaderParagraphs(body.isNotEmpty ? body : summary);
    return Scaffold(
      backgroundColor: Golden.bg,
      body: GoldenBackground(
        child: SafeArea(
          child: Column(
            children: <Widget>[
              _topBar(),
              // شريط تقدم قراءة رفيع ذهبي.
              SizedBox(
                height: 2.5,
                child: LinearProgressIndicator(
                  value: _progress,
                  backgroundColor: Golden.goldDeep.withOpacity(0.18),
                  valueColor: const AlwaysStoppedAnimation<Color>(Golden.gold),
                ),
              ),
              Expanded(
                child: CustomScrollView(
                  controller: _scrollController,
                  physics: const BouncingScrollPhysics(),
                  slivers: <Widget>[
                    SliverToBoxAdapter(child: _byline()),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                                color: Golden.goldDeep.withOpacity(0.55)),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: NewsImage(item: _item, radius: 24),
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                        child: Text(
                          _item.displayTitle,
                          style: GoogleFonts.cairo(
                            color: Golden.text,
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                            height: 1.65,
                          ),
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(child: _ornament()),
                    if (showLead)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 2, 20, 18),
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                            decoration: BoxDecoration(
                              gradient: Golden.panelGradient,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                  color: Golden.goldDeep.withOpacity(0.45)),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Container(
                                  width: 3.5,
                                  height: 52,
                                  decoration: BoxDecoration(
                                    gradient: Golden.goldGradient,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    summary,
                                    style: GoogleFonts.cairo(
                                      color: Golden.goldLight,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      height: 1.9,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                        child: _body(paragraphs),
                      ),
                    ),
                    SliverToBoxAdapter(child: _footer()),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// ترويسة ثابتة: رجوع، شعار الصحيفة واسمها، وقلب الإعجاب.
  Widget _topBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 14, 6),
      child: Row(
        children: <Widget>[
          IconButton(
            tooltip: 'رجوع',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back_rounded, color: Golden.goldLight),
          ),
          NewsSourceLogo(source: _item.source, size: 38),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _item.source,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.cairo(
                color: Golden.goldLight,
                fontSize: 16,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          NewsLikeButton(item: _item),
        ],
      ),
    );
  }

  /// سطر التوقيع أسفل الترويسة: الشعار والاسم ووقت النشر النسبي
  /// والمطلق وشارة ريال مدريد/برشلونة عند الحاجة.
  Widget _byline() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: Row(
        children: <Widget>[
          NewsSourceLogo(source: _item.source, size: 46),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  _item.source,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.cairo(
                    color: Golden.text,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${newsRelativeTime(_item.publishedAt)}'
                  ' • ${newsAbsoluteTime(_item.publishedAt)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Golden.subtitle(11.5),
                ),
              ],
            ),
          ),
          if (_item.isRealMadrid || _item.isBarcelona)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Golden.gold.withOpacity(0.14),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: Golden.gold.withOpacity(0.55)),
              ),
              child: Text(
                _item.isRealMadrid && _item.isBarcelona
                    ? 'الكلاسيكو'
                    : _item.isRealMadrid
                        ? 'ريال مدريد'
                        : 'برشلونة',
                style: const TextStyle(
                  color: Golden.goldLight,
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _ornament() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Row(
        children: <Widget>[
          Container(
            width: 44,
            height: 3,
            decoration: BoxDecoration(
              gradient: Golden.goldGradient,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          const SizedBox(width: 8),
          const Icon(Icons.auto_awesome_rounded, color: Golden.gold, size: 15),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              height: 1,
              color: Golden.goldDeep.withOpacity(0.35),
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(List<String> paragraphs) {
    if (_loadingBody && paragraphs.isEmpty) {
      return Row(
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
            'جارٍ تحميل نص الخبر…',
            style: GoogleFonts.cairo(
              color: Golden.muted,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (var i = 0; i < paragraphs.length; i++) ...<Widget>[
          Text(
            paragraphs[i],
            style: GoogleFonts.cairo(
              color: Golden.text.withOpacity(i == 0 ? 0.97 : 0.92),
              fontSize: i == 0 ? 16.5 : 16,
              fontWeight: i == 0 ? FontWeight.w700 : FontWeight.w500,
              height: 2.05,
            ),
          ),
          if (i != paragraphs.length - 1) const SizedBox(height: 16),
        ],
        if (_loadingBody && paragraphs.isNotEmpty) ...<Widget>[
          const SizedBox(height: 18),
          Row(
            children: <Widget>[
              const SizedBox(
                width: 15,
                height: 15,
                child: CircularProgressIndicator(
                    color: Golden.gold, strokeWidth: 2.2),
              ),
              const SizedBox(width: 10),
              Text(
                'جارٍ استكمال نص الخبر…',
                style: GoogleFonts.cairo(
                  color: Golden.muted,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
        if (_failed) ...<Widget>[
          const SizedBox(height: 18),
          Text(
            'تعذّر تحميل نص الخبر الآن.',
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
                _loadingBody = true;
                _failed = false;
              });
              _load();
            },
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('إعادة المحاولة'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Golden.gold,
              side: const BorderSide(color: Golden.gold),
            ),
          ),
        ],
      ],
    );
  }

  /// خاتمة الخبر: نسبة المصدر وقلب إعجاب أخير دون مغادرة التطبيق.
  Widget _footer() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 44),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
        decoration: BoxDecoration(
          gradient: Golden.panelGradient,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Golden.goldDeep.withOpacity(0.4)),
        ),
        child: Row(
          children: <Widget>[
            NewsSourceLogo(source: _item.source, size: 34),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'المصدر: ${_item.source}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.cairo(
                  color: Golden.muted,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            NewsLikeButton(item: _item),
          ],
        ),
      ),
    );
  }
}
