import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/golden_design.dart';
import '../../services/news/football_news_service.dart';
import 'news_reader_screen.dart';

/// قسم الأخبار: منشورات كرة قدم الدوريات الكبرى بتركيز ريال مدريد وبرشلونة،
/// تتحدث كل دقيقة، بمصدر واضح وإشعارات قابلة للتخصيص.
class FootballNewsScreen extends StatefulWidget {
  const FootballNewsScreen({super.key});

  @override
  State<FootballNewsScreen> createState() => _FootballNewsScreenState();
}

class _FootballNewsScreenState extends State<FootballNewsScreen> {
  final _service = FootballNewsService.instance;
  StreamSubscription<List<FootballNewsItem>>? _subscription;
  List<FootballNewsItem> _items = const <FootballNewsItem>[];
  bool _loading = true;
  String _filter = 'all'; // all | real | barca

  @override
  void initState() {
    super.initState();
    _items = _service.items;
    _loading = _items.isEmpty;
    _subscription = _service.stream.listen((items) {
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    });
    _service.start();
    unawaited(_service.refresh().then((items) {
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    }));
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  List<FootballNewsItem> get _visible => switch (_filter) {
        'real' => _items.where((e) => e.isRealMadrid).toList(),
        'barca' => _items.where((e) => e.isBarcelona).toList(),
        _ => _items,
      };

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    return Scaffold(
      backgroundColor: Golden.bg,
      body: GoldenBackground(
        child: RefreshIndicator(
          color: Golden.gold,
          backgroundColor: Golden.panel,
          onRefresh: () async {
            final items = await _service.refresh();
            if (mounted) setState(() => _items = items);
          },
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            slivers: <Widget>[
              SliverToBoxAdapter(child: _header()),
              if (_loading && visible.isEmpty)
                const SliverFillRemaining(
                  child: Center(
                    child: CircularProgressIndicator(color: Golden.gold),
                  ),
                )
              else if (visible.isEmpty)
                SliverFillRemaining(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Text(
                        'لا أخبار مطابقة الآن.\nاسحب للتحديث.',
                        textAlign: TextAlign.center,
                        style: Golden.subtitle(14),
                      ),
                    ),
                  ),
                )
              else
                SliverList.builder(
                  itemCount: visible.length,
                  itemBuilder: (context, index) => _NewsPost(
                    item: visible[index],
                    index: index,
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 110)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'أخبار كرة القدم',
                  style: GoogleFonts.cairo(
                    color: Golden.text,
                    fontSize: 21,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'إشعارات الأخبار',
                onPressed: _openNotificationSettings,
                icon: Icon(
                  _service.prefs.notificationsEnabled
                      ? Icons.notifications_active_rounded
                      : Icons.notifications_none_rounded,
                  color: Golden.gold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              _filterChip('all', 'الكل'),
              const SizedBox(width: 8),
              _filterChip('real', 'ريال مدريد'),
              const SizedBox(width: 8),
              _filterChip('barca', 'برشلونة'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _filterChip(String value, String label) {
    final active = _filter == value;
    return ChoiceChip(
      label: Text(label),
      selected: active,
      onSelected: (_) => setState(() => _filter = value),
      selectedColor: const Color(0xFF4A3512),
      backgroundColor: Colors.white.withOpacity(0.04),
      side: BorderSide(
        color: active ? Golden.gold : Golden.goldDeep.withOpacity(0.4),
      ),
      labelStyle: TextStyle(
        color: active ? Golden.goldLight : Golden.muted,
        fontWeight: FontWeight.w800,
        fontSize: 12.5,
      ),
      showCheckmark: false,
    );
  }

  Future<void> _openNotificationSettings() async {
    var prefs = _service.prefs;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Golden.panel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  'إشعارات الأخبار',
                  style: GoogleFonts.cairo(
                    color: Golden.text,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'تفعيل إشعارات الأخبار',
                    style: TextStyle(
                        color: Golden.text, fontWeight: FontWeight.w700),
                  ),
                  value: prefs.notificationsEnabled,
                  activeColor: Golden.gold,
                  onChanged: (value) async {
                    prefs = prefs.copyWith(notificationsEnabled: value);
                    await _service.savePrefs(prefs);
                    setSheetState(() {});
                    if (mounted) setState(() {});
                  },
                ),
                const SizedBox(height: 6),
                Text('نوع الأخبار', style: Golden.subtitle(13)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (final option in const <(String, String)>[
                      ('all', 'كل الأخبار'),
                      ('real', 'ريال مدريد فقط'),
                      ('barca', 'برشلونة فقط'),
                      ('major', 'الدوريات الكبرى'),
                    ])
                      ChoiceChip(
                        label: Text(option.$2),
                        selected: prefs.scope == option.$1,
                        onSelected: (_) async {
                          prefs = prefs.copyWith(scope: option.$1);
                          await _service.savePrefs(prefs);
                          setSheetState(() {});
                        },
                        selectedColor: const Color(0xFF4A3512),
                        backgroundColor: Colors.white.withOpacity(0.04),
                        side: BorderSide(
                          color: prefs.scope == option.$1
                              ? Golden.gold
                              : Golden.goldDeep.withOpacity(0.4),
                        ),
                        labelStyle: TextStyle(
                          color: prefs.scope == option.$1
                              ? Golden.goldLight
                              : Golden.muted,
                          fontWeight: FontWeight.w800,
                        ),
                        showCheckmark: false,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NewsPost extends StatelessWidget {
  const _NewsPost({required this.item, required this.index});

  final FootballNewsItem item;
  final int index;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: 380 + (index % 6) * 60),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, 22 * (1 - value)),
          child: child,
        ),
      ),
      child: Container(
        margin: const EdgeInsets.fromLTRB(14, 8, 14, 6),
        decoration: Golden.card(radius: 22),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Row(
                children: <Widget>[
                  NewsSourceLogo(source: item.source),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          item.source,
                          style: GoogleFonts.cairo(
                            color: Golden.goldLight,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          _relativeTime(item.publishedAt),
                          style: Golden.subtitle(11),
                        ),
                      ],
                    ),
                  ),
                  if (item.isRealMadrid || item.isBarcelona)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Golden.gold.withOpacity(0.14),
                        borderRadius: BorderRadius.circular(999),
                        border:
                            Border.all(color: Golden.gold.withOpacity(0.55)),
                      ),
                      child: Text(
                        item.isRealMadrid && item.isBarcelona
                            ? 'الكلاسيكو'
                            : item.isRealMadrid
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
            ),
            NewsImage(item: item),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 13, 16, 6),
              child: Text(
                item.displayTitle,
                style: GoogleFonts.cairo(
                  color: Golden.text,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  height: 1.55,
                ),
              ),
            ),
            if (item.displaySummary.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  item.displaySummary,
                  maxLines: 7,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.cairo(
                    color: Golden.muted,
                    fontSize: 13.5,
                    height: 1.65,
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 2, 10, 10),
              child: Row(
                children: <Widget>[
                  TextButton.icon(
                    // قراءة الخبر داخل التطبيق مترجماً، لا متصفح خارجي.
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => NewsReaderScreen(item: item),
                      ),
                    ),
                    icon: const Icon(Icons.menu_book_rounded, size: 17),
                    label: const Text('قراءة الخبر'),
                    style: TextButton.styleFrom(foregroundColor: Golden.gold),
                  ),
                  const Spacer(),
                  NewsLikeButton(item: item),
                ],
              ),
            ),
          ],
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

/// شعار الصحيفة الحقيقي بجانب اسمها (أيقونة موقعها الرسمي).
class NewsSourceLogo extends StatelessWidget {
  const NewsSourceLogo({super.key, required this.source, this.size = 42});

  final String source;
  final double size;

  static const _domains = <String, String>{
    'ماركا': 'marca.com',
    'موندو ديبورتيفو': 'mundodeportivo.com',
    'سبورت': 'sport.es',
    'سكاي سبورتس': 'skysports.com',
    'الغارديان': 'theguardian.com',
    'بي بي سي سبورت': 'bbc.com',
    'ESPN': 'espn.com',
  };

  @override
  Widget build(BuildContext context) {
    final domain = _domains[source];
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        border: Border.all(color: Golden.gold.withOpacity(0.8)),
      ),
      clipBehavior: Clip.antiAlias,
      child: domain == null
          ? const Icon(Icons.newspaper_rounded,
              color: Golden.goldDeep, size: 21)
          : Image.network(
              'https://www.google.com/s2/favicons?domain=$domain&sz=128',
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const Icon(
                Icons.newspaper_rounded,
                color: Golden.goldDeep,
                size: 21,
              ),
            ),
    );
  }
}

/// صورة الخبر مع تجربة كل المرشحات؛ إن فشلت كلها تنطوي المساحة
/// بدل ترك مربع بني فارغ.
class NewsImage extends StatefulWidget {
  const NewsImage({super.key, required this.item, this.radius = 0});

  final FootballNewsItem item;
  final double radius;

  @override
  State<NewsImage> createState() => _NewsImageState();
}

class _NewsImageState extends State<NewsImage> {
  int _candidate = 0;

  List<String> get _urls => <String>{
        ...widget.item.imageUrls,
        if (widget.item.imageUrl != null) widget.item.imageUrl!,
      }.where((u) => u.startsWith('http')).toList();

  @override
  Widget build(BuildContext context) {
    final urls = _urls;
    if (urls.isEmpty || _candidate >= urls.length) {
      return const SizedBox.shrink();
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Image.network(
          urls[_candidate],
          fit: BoxFit.cover,
          headers: const <String, String>{
            'User-Agent':
                'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/120 Mobile Safari/537.36',
            'Accept': 'image/avif,image/webp,image/*,*/*;q=0.8',
          },
          errorBuilder: (_, __, ___) {
            // جرّب المرشح التالي بعد الإطار الحالي.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) setState(() => _candidate++);
            });
            return Container(color: Golden.panelLight);
          },
          loadingBuilder: (context, child, progress) => progress == null
              ? child
              : Container(
                  color: Golden.panelLight,
                  child: const Center(
                    child: CircularProgressIndicator(
                        color: Golden.gold, strokeWidth: 2.2),
                  ),
                ),
        ),
      ),
    );
  }
}

/// زر قلب للإعجاب بالخبر، حالته محفوظة محلياً.
class NewsLikeButton extends StatefulWidget {
  const NewsLikeButton({super.key, required this.item});

  final FootballNewsItem item;

  @override
  State<NewsLikeButton> createState() => _NewsLikeButtonState();
}

class _NewsLikeButtonState extends State<NewsLikeButton> {
  late bool _liked = FootballNewsService.instance.isLiked(widget.item);

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: _liked ? 'إلغاء الإعجاب' : 'أعجبني',
      onPressed: () async {
        final now = await FootballNewsService.instance.toggleLike(widget.item);
        if (mounted) setState(() => _liked = now);
      },
      icon: AnimatedScale(
        scale: _liked ? 1.18 : 1.0,
        duration: const Duration(milliseconds: 180),
        child: Icon(
          _liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          color: _liked ? const Color(0xFFF16D78) : Golden.muted,
          size: 22,
        ),
      ),
    );
  }
}
