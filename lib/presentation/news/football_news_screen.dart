import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/golden_design.dart';
import '../../core/utils/image_cache_sizing.dart';
import '../../services/news/football_news_service.dart';
import 'news_reader_screen.dart';

/// وقت نسبي عربي قصير لبطاقة الخبر وترويسة القارئ.
String newsRelativeTime(DateTime time, {DateTime? now}) {
  final diff = (now ?? DateTime.now()).difference(time);
  if (diff.isNegative || diff.inMinutes < 1) return 'الآن';
  if (diff.inMinutes < 60) return 'قبل ${diff.inMinutes} دقيقة';
  if (diff.inHours < 24) return 'قبل ${diff.inHours} ساعة';
  if (diff.inDays < 30) return 'قبل ${diff.inDays} يوم';
  return newsAbsoluteTime(time);
}

const List<String> _arabicMonths = <String>[
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

/// تاريخ ووقت النشر بصيغة عربية واضحة دون اعتماد على تهيئة locale.
String newsAbsoluteTime(DateTime time) {
  final local = time.toLocal();
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '${local.day} ${_arabicMonths[local.month - 1]} ${local.year}'
      ' • $hour:$minute';
}

/// قسم الأخبار: منشورات كرة قدم الدوريات الكبرى بتركيز ريال مدريد وبرشلونة،
/// تتحدث كل دقيقة، بمصدر واضح وإشعارات قابلة للتخصيص.
///
/// سلاسة التمرير: كل بطاقة بمفتاح ثابت من هوية الخبر، بلا أنيميشن دخول
/// لكل بطاقة أثناء النزول، وارتفاع الصورة محجوز دائماً فلا تنهار البطاقة
/// ولا يظهر فراغ عند فشل صورة، والتحديث الدوري أثناء قراءة القائمة من
/// أسفلها لا يقفز بالموضع بل ينتظر خلف زر «أخبار جديدة».
class FootballNewsScreen extends StatefulWidget {
  const FootballNewsScreen({super.key});

  @override
  State<FootballNewsScreen> createState() => _FootballNewsScreenState();
}

class _FootballNewsScreenState extends State<FootballNewsScreen> {
  final _service = FootballNewsService.instance;
  final ScrollController _scrollController = ScrollController();
  StreamSubscription<List<FootballNewsItem>>? _subscription;
  List<FootballNewsItem> _items = const <FootballNewsItem>[];

  /// تحديث وصل والمستخدم يقرأ أسفل القائمة؛ يُطبَّق بطلبه أو عند
  /// عودته للأعلى، حتى لا تتغير الارتفاعات فوق موضعه فيقفز التمرير.
  List<FootballNewsItem>? _pendingItems;
  bool _loading = true;
  String _filter = 'all'; // all | real | barca

  @override
  void initState() {
    super.initState();
    _items = _service.items;
    _loading = _items.isEmpty;
    _subscription = _service.stream.listen(_onItems);
    _scrollController.addListener(_applyPendingNearTop);
    // start() يجلب فوراً ثم كل دقيقة؛ لا جلب ثانٍ موازٍ من الشاشة.
    _service.start();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _scrollController
      ..removeListener(_applyPendingNearTop)
      ..dispose();
    super.dispose();
  }

  static String _signature(List<FootballNewsItem> items) =>
      items.map((item) => item.listSignature).join('\n');

  void _onItems(List<FootballNewsItem> items) {
    if (!mounted) return;
    if (_signature(items) == _signature(_items)) {
      if (_loading) setState(() => _loading = false);
      return;
    }
    final scrolledDeep = _scrollController.hasClients &&
        _scrollController.offset > 600 &&
        _items.isNotEmpty;
    setState(() {
      _loading = false;
      if (scrolledDeep) {
        _pendingItems = items;
      } else {
        _items = items;
        _pendingItems = null;
      }
    });
  }

  void _applyPendingNearTop() {
    if (_pendingItems == null || !_scrollController.hasClients) return;
    if (_scrollController.offset > 80) return;
    setState(() {
      _items = _pendingItems!;
      _pendingItems = null;
    });
  }

  Future<void> _showPending() async {
    final pending = _pendingItems;
    if (pending == null) return;
    setState(() {
      _items = pending;
      _pendingItems = null;
    });
    if (_scrollController.hasClients) {
      await _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      );
    }
  }

  List<FootballNewsItem> get _visible => switch (_filter) {
        'real' => _items.where((e) => e.isRealMadrid).toList(growable: false),
        'barca' => _items.where((e) => e.isBarcelona).toList(growable: false),
        _ => _items,
      };

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    return Scaffold(
      backgroundColor: Golden.bg,
      body: GoldenBackground(
        child: Stack(
          children: <Widget>[
            RefreshIndicator(
              color: Golden.gold,
              backgroundColor: Golden.panel,
              onRefresh: () async {
                final items = await _service.refresh();
                if (!mounted) return;
                setState(() {
                  _items = items;
                  _pendingItems = null;
                  _loading = false;
                });
              },
              child: CustomScrollView(
                controller: _scrollController,
                // منطقة بناء مسبقة معتدلة: بطاقات جاهزة قبل وصولها
                // للشاشة دون إبقاء القائمة كلها حية في الذاكرة.
                cacheExtent: 720,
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
                      itemBuilder: (context, index) {
                        final item = visible[index];
                        return _NewsPost(
                          // مفتاح ثابت بهوية الخبر: حالة الصورة والقلب
                          // تتبع الخبر نفسه عند إعادة الترتيب/التحديث،
                          // لا موضعه في القائمة.
                          key: ValueKey<String>(item.uniqueKey),
                          item: item,
                        );
                      },
                    ),
                  const SliverToBoxAdapter(child: SizedBox(height: 110)),
                ],
              ),
            ),
            if (_pendingItems != null)
              Positioned(
                top: 10,
                left: 0,
                right: 0,
                child: Center(
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: _showPending,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 9),
                        decoration: BoxDecoration(
                          gradient: Golden.goldGradient,
                          borderRadius: BorderRadius.circular(999),
                          boxShadow: <BoxShadow>[
                            BoxShadow(
                              color: Golden.gold.withOpacity(0.35),
                              blurRadius: 16,
                              offset: const Offset(0, 5),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            const Icon(Icons.arrow_upward_rounded,
                                size: 16, color: Color(0xFF2A1C05)),
                            const SizedBox(width: 6),
                            Text(
                              'أخبار جديدة',
                              style: GoogleFonts.cairo(
                                color: const Color(0xFF2A1C05),
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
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
      onSelected: (_) => setState(() {
        // تبديل الفلتر لحظة مناسبة لتطبيق التحديث المنتظر.
        if (_pendingItems != null) {
          _items = _pendingItems!;
          _pendingItems = null;
        }
        _filter = value;
      }),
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

  /// إعدادات إشعارات الأخبار من قسم الأخبار نفسه، بنفس اختيار
  /// الأندية في الإعدادات: برشلونة وريال مدريد افتراضياً، وإضافة
  /// أندية أخرى أو حذف منها، وكل اختيار محفوظ فوراً.
  Future<void> _openNotificationSettings() async {
    var prefs = _service.prefs;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Golden.panel,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          Widget clubChip(NotificationClub club, bool selected) {
            return ChoiceChip(
              avatar: Icon(
                selected ? Icons.check_rounded : Icons.add_rounded,
                size: 15,
                color: selected ? Golden.goldLight : Golden.muted,
              ),
              label: Text(club.arabicName),
              selected: selected,
              onSelected: prefs.notificationsEnabled
                  ? (value) async {
                      final clubs = <String>{...prefs.clubKeys};
                      if (value) {
                        clubs.add(club.key);
                      } else {
                        clubs.remove(club.key);
                      }
                      prefs = prefs.copyWith(scope: 'clubs', clubKeys: clubs);
                      await _service.savePrefs(prefs);
                      setSheetState(() {});
                    }
                  : null,
              selectedColor: const Color(0xFF4A3512),
              backgroundColor: Colors.white.withOpacity(0.04),
              disabledColor: Colors.white.withOpacity(0.02),
              side: BorderSide(
                color:
                    selected ? Golden.gold : Golden.goldDeep.withOpacity(0.4),
              ),
              labelStyle: TextStyle(
                color: selected ? Golden.goldLight : Golden.muted,
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
              showCheckmark: false,
            );
          }

          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.82,
              ),
              child: SingleChildScrollView(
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
                      subtitle: Text(
                        'أخبار أنديتك فور صدورها، بلا إغراق',
                        style: Golden.subtitle(11.5),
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
                    Text('أنديتك', style: Golden.title(13)),
                    const SizedBox(height: 8),
                    if (selectedNotificationClubs(prefs.clubKeys).isEmpty)
                      Text(
                        'أضف نادياً لتصلك إشعارات أخباره.',
                        style: Golden.subtitle(11.5),
                      )
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: <Widget>[
                          for (final club
                              in selectedNotificationClubs(prefs.clubKeys))
                            clubChip(club, true),
                        ],
                      ),
                    const SizedBox(height: 14),
                    Text('إضافة نادٍ آخر', style: Golden.title(13)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        for (final club
                            in unselectedNotificationClubs(prefs.clubKeys))
                          clubChip(club, false),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _NewsPost extends StatelessWidget {
  const _NewsPost({super.key, required this.item});

  final FootballNewsItem item;

  void _openReader(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NewsReaderScreen(item: item),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // RepaintBoundary يعزل رسم البطاقة (ظل/صورة) عن بقية القائمة
    // أثناء التمرير؛ ولا أنيميشن دخول يعيد تحريك كل بطاقة عند النزول.
    return RepaintBoundary(
      child: Container(
        margin: const EdgeInsets.fromLTRB(14, 8, 14, 6),
        decoration: Golden.card(radius: 22),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => _openReader(context),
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
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.cairo(
                                color: Golden.goldLight,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            Text(
                              newsRelativeTime(item.publishedAt),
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
                            border: Border.all(
                                color: Golden.gold.withOpacity(0.55)),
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
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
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
                      // سقف أسطر ثابت يمنع بطاقات عملاقة متفاوتة
                      // الارتفاع؛ النص الكامل في القارئ الداخلي.
                      maxLines: 4,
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
                        // قراءة الخبر العربي داخل التطبيق، لا متصفح خارجي.
                        onPressed: () => _openReader(context),
                        icon: const Icon(Icons.menu_book_rounded, size: 17),
                        label: const Text('قراءة الخبر'),
                        style:
                            TextButton.styleFrom(foregroundColor: Golden.gold),
                      ),
                      const Spacer(),
                      NewsLikeButton(item: item),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// شعار الصحيفة الحقيقي بجانب اسمها (أيقونة موقعها الرسمي).
class NewsSourceLogo extends StatelessWidget {
  const NewsSourceLogo({super.key, required this.source, this.size = 42});

  final String source;
  final double size;

  @override
  Widget build(BuildContext context) {
    final domain = FootballNewsService.logoDomainFor(source);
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
          ? Icon(Icons.newspaper_rounded,
              color: Golden.goldDeep, size: size * 0.5)
          : Image.network(
              'https://www.google.com/s2/favicons?domain=$domain&sz=128',
              fit: BoxFit.cover,
              cacheWidth: imageCacheWidthFor(context, size),
              gaplessPlayback: true,
              filterQuality: FilterQuality.medium,
              errorBuilder: (_, __, ___) => Icon(
                Icons.newspaper_rounded,
                color: Golden.goldDeep,
                size: size * 0.5,
              ),
            ),
    );
  }
}

/// صورة الخبر مع تجربة كل المرشحات. مساحة 16:9 محجوزة دائماً:
/// أثناء التحميل وعند فشل كل المرشحات تبقى المساحة نفسها بعنصر
/// نائب هادئ، فلا تنهار البطاقة ولا يقفز التمرير ولا يظهر فراغ.
class NewsImage extends StatefulWidget {
  const NewsImage({super.key, required this.item, this.radius = 0});

  final FootballNewsItem item;
  final double radius;

  @override
  State<NewsImage> createState() => _NewsImageState();
}

class _NewsImageState extends State<NewsImage> {
  int _candidate = 0;

  /// مرشح فشل وجدولنا الانتقال عنه؛ يمنع جدولة setState متكررة
  /// من errorBuilder في كل إعادة بناء.
  int _failedCandidate = -1;

  List<String> get _urls => widget.item.imageCandidates;

  @override
  void didUpdateWidget(covariant NewsImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // خبر مختلف في نفس الموضع: ابدأ من أول مرشحاته، لا تحمل حالة
    // فشل صورة الخبر السابق إليه.
    if (oldWidget.item.uniqueKey != widget.item.uniqueKey) {
      _candidate = 0;
      _failedCandidate = -1;
    }
  }

  Widget _placeholder({bool loading = false}) {
    return Container(
      color: Golden.panelLight,
      alignment: Alignment.center,
      child: loading
          ? const SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(
                  color: Golden.gold, strokeWidth: 2.2),
            )
          : Icon(
              Icons.newspaper_rounded,
              color: Golden.goldDeep.withOpacity(0.65),
              size: 34,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final urls = _urls;
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: urls.isEmpty || _candidate >= urls.length
            ? _placeholder()
            : Image.network(
                urls[_candidate],
                fit: BoxFit.cover,
                cacheWidth: imageCacheWidthFor(
                    context, MediaQuery.sizeOf(context).width - 28),
                gaplessPlayback: true,
                filterQuality: FilterQuality.medium,
                headers: const <String, String>{
                  'User-Agent':
                      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/120 Mobile Safari/537.36',
                  'Accept': 'image/avif,image/webp,image/*,*/*;q=0.8',
                },
                errorBuilder: (_, __, ___) {
                  if (_failedCandidate != _candidate) {
                    _failedCandidate = _candidate;
                    // جرّب المرشح التالي بعد الإطار الحالي، مرة واحدة.
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) setState(() => _candidate++);
                    });
                  }
                  return _placeholder();
                },
                loadingBuilder: (context, child, progress) =>
                    progress == null ? child : _placeholder(loading: true),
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
  void didUpdateWidget(covariant NewsLikeButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.uniqueKey != widget.item.uniqueKey) {
      _liked = FootballNewsService.instance.isLiked(widget.item);
    }
  }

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
