import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/golden_design.dart';
import '../../core/utils/image_cache_sizing.dart';
import '../../services/live/flash_autoplay_policy.dart';
import '../../services/live/live_source_player.dart';
import '../../services/live/syria_live_service.dart';
import '../widgets/web_stream_resolver_screen.dart';

class SyriaLiveScreen extends ConsumerStatefulWidget {
  const SyriaLiveScreen({super.key, required this.isTv});

  final bool isTv;

  @override
  ConsumerState<SyriaLiveScreen> createState() => _SyriaLiveScreenState();
}

class _SyriaLiveScreenState extends ConsumerState<SyriaLiveScreen> {
  final SyriaLiveService _service = SyriaLiveService();
  final FlashAutoplayPolicy _autoplay = FlashAutoplayPolicy();
  String _day = 'today';
  List<SyriaLiveMatch> _matches = const <SyriaLiveMatch>[];
  bool _loading = false;
  String? _error;

  /// المباراة التي يجري تشغيلها الآن بضغطة واحدة (مؤشر صغير على
  /// بطاقتها فقط، دون لوحة تفاصيل أو اختيار سيرفر).
  String? _busyMatchId;
  String? _failedMatchId;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _loadMatches();
  }

  Future<void> _loadMatches() async {
    final generation = ++_loadGeneration;
    setState(() {
      _loading = true;
      _error = null;
      _failedMatchId = null;
    });
    try {
      final matches = await _service.fetchMatches(day: _day);
      // رد قديم ليوم سابق لا يطغى على اختيار أحدث.
      if (!mounted || generation != _loadGeneration) return;
      setState(() => _matches = matches);
    } catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted && generation == _loadGeneration) {
        setState(() => _loading = false);
      }
    }
  }

  /// ضغطة واحدة على المباراة تشغّل البث داخل آرام مباشرة: تُجلب
  /// السيرفرات وتُجرَّب بالترتيب تلقائياً، وإن فشل الاستخراج
  /// المباشر يُفتح محلل الويب الداخلي تلقائياً دون زر إضافي.
  Future<void> _autoPlay(SyriaLiveMatch match) async {
    if (_busyMatchId != null) return;
    setState(() {
      _busyMatchId = match.id;
      _failedMatchId = null;
    });
    try {
      final outcome = await _autoplay.run(
        matchId: match.id,
        fetchStreams: () => _service.fetchStreams(match).timeout(
              const Duration(seconds: 45),
              onTimeout: () => throw const SyriaLiveException(
                'انتهت مهلة تحليل صفحات البث بعد 45 ثانية.',
              ),
            ),
        play: (stream) => _playStream(match, stream),
        resolveViaWeb: () => _resolveViaWeb(match),
      );
      if (!mounted) return;
      if (outcome == FlashAutoplayOutcome.failed) {
        setState(() => _failedMatchId = match.id);
      }
    } finally {
      if (mounted) setState(() => _busyMatchId = null);
    }
  }

  /// محلل الويب الداخلي: يفتح تلقائياً عند فشل المباشر، ويمرّر
  /// الرابط المستخرج إلى مشغّل آرام دون أن تظهر صفحة المصدر.
  Future<bool> _resolveViaWeb(SyriaLiveMatch match) async {
    final resolved = await Navigator.of(context).push<WebResolvedMedia>(
      MaterialPageRoute<WebResolvedMedia>(
        builder: (_) => WebStreamResolverScreen(
          title: '${match.title} • Flash',
          initialUrl: match.url,
        ),
      ),
    );
    if (resolved == null || !mounted) return false;
    await _playStream(
      match,
      SyriaLiveStream(
        name: resolved.name,
        url: resolved.url,
        headers: resolved.headers,
        forceHls: resolved.name == 'قائمة بث HLS',
      ),
    );
    return true;
  }

  Future<void> _playStream(SyriaLiveMatch match, SyriaLiveStream stream) {
    return playLiveSourceStream(
      context: context,
      ref: ref,
      isTv: widget.isTv,
      sourceKey: 'syria_live',
      sourceName: 'Flash',
      channelName: '${match.title} • ${stream.name}',
      streamUrl: stream.url,
      logoUrl: match.posterUrl,
      headers: stream.headers,
      forceHls: stream.forceHls,
    );
  }

  @override
  Widget build(BuildContext context) {
    final horizontal = widget.isTv ? 28.0 : 16.0;
    return Scaffold(
      backgroundColor: Golden.bg,
      body: GoldenBackground(
        // مضمّنة تحت ترويسة رياضة التي تستهلك حافة الأعلى أصلاً؛
        // SafeArea ثانية كانت تترك فراغاً كبيراً فوق ترويسة Flash.
        child: SafeArea(
          top: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(horizontal, 6, horizontal, 10),
                child: GoldenHeader(
                  title: 'Flash',
                  subtitle: 'اضغط المباراة ويشتغل البث مباشرة داخل آرام',
                  icon: Icons.sports_soccer_rounded,
                  actions: [
                    GoldenIconButton(
                      icon: Icons.refresh_rounded,
                      tooltip: 'تحديث المباريات',
                      onTap: _loading ? null : _loadMatches,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: horizontal),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _dayPill('yesterday', 'الأمس'),
                    const SizedBox(width: 8),
                    _dayPill('today', 'اليوم'),
                    const SizedBox(width: 8),
                    _dayPill('tomorrow', 'الغد'),
                  ],
                ),
              ),
              Padding(
                padding:
                    EdgeInsets.fromLTRB(horizontal + 4, 10, horizontal + 4, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'مباريات ${_dayLabel(_day)}',
                        textAlign: TextAlign.end,
                        style: const TextStyle(
                          color: Golden.gold,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${_matches.length} مباراة',
                      style: const TextStyle(
                        color: Golden.text,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(
                      Icons.sports_soccer_rounded,
                      color: Golden.gold,
                      size: 16,
                    ),
                  ],
                ),
              ),
              if (_loading)
                const Expanded(
                  child: Center(
                    child: CircularProgressIndicator(color: Golden.gold),
                  ),
                )
              else if (_error != null)
                Expanded(child: _messageState(_error!, retry: _loadMatches))
              else if (_matches.isEmpty)
                Expanded(
                  child: _messageState(
                    'لا توجد مباريات في هذه القائمة حالياً.',
                    retry: _loadMatches,
                  ),
                )
              else
                Expanded(
                  child: ListView.separated(
                    cacheExtent: 720,
                    padding: EdgeInsets.fromLTRB(
                      widget.isTv ? 28 : 13,
                      2,
                      widget.isTv ? 28 : 13,
                      28,
                    ),
                    itemCount: _matches.length,
                    separatorBuilder: (_, __) => SizedBox(
                      height: widget.isTv ? 14 : 10,
                    ),
                    itemBuilder: (context, index) => RepaintBoundary(
                      child: _matchCard(_matches[index]),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _dayLabel(String day) => switch (day) {
        'yesterday' => 'الأمس',
        'tomorrow' => 'الغد',
        _ => 'اليوم',
      };

  Widget _dayPill(String value, String label) {
    return GoldenPill(
      label: label,
      selected: _day == value,
      onTap: () {
        if (_loading || _day == value) return;
        setState(() => _day = value);
        _loadMatches();
      },
    );
  }

  Widget _matchCard(SyriaLiveMatch match) {
    final busy = _busyMatchId == match.id;
    final failed = _failedMatchId == match.id;
    final (statusLabel, statusColor) = switch (match.status) {
      'live' => ('مباشرة', const Color(0xFF7DE8B0)),
      'finished' => ('انتهت', Golden.muted),
      _ => ('قادمة', Golden.gold),
    };
    return Container(
      decoration: Golden.card(radius: 23, borderOpacity: busy ? 0.95 : 0.65),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(19),
            border: Border.all(color: Colors.white.withOpacity(0.10)),
          ),
          child: Column(
            children: [
              Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: _busyMatchId == null ? () => _autoPlay(match) : null,
                  child: Padding(
                    padding: EdgeInsets.all(widget.isTv ? 17 : 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            _teamLogo(match.posterUrl),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                match.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textDirection: TextDirection.rtl,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Golden.text,
                                  fontSize: widget.isTv ? 20 : 16,
                                  height: 1.25,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            _teamLogo(null),
                            const SizedBox(width: 9),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: statusColor.withOpacity(0.13),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: statusColor.withOpacity(0.72),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (match.status == 'live') ...[
                                    Container(
                                      width: 7,
                                      height: 7,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: statusColor,
                                        boxShadow: [
                                          BoxShadow(
                                            color: statusColor,
                                            blurRadius: 6,
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                  ],
                                  Text(
                                    statusLabel,
                                    style: TextStyle(
                                      color: statusColor,
                                      fontSize: widget.isTv ? 12 : 10,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: widget.isTv ? 17 : 12),
                        Row(
                          children: [
                            const Spacer(),
                            if (match.timeText.isNotEmpty) ...[
                              const Icon(
                                Icons.schedule_rounded,
                                size: 15,
                                color: Golden.muted,
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  match.timeText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Golden.text,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 11),
                            ],
                            _goldPlayButton(busy: busy),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (failed)
                const Padding(
                  padding: EdgeInsets.fromLTRB(14, 0, 14, 12),
                  child: Text(
                    'تعذّر تشغيل هذه المباراة حالياً؛ اضغط البطاقة '
                    'للمحاولة من جديد.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFFFFA7A7), fontSize: 12),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _goldPlayButton({required bool busy}) {
    final size = widget.isTv ? 47.0 : 40.0;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const RadialGradient(
          colors: [Color(0xFFFFE5A0), Golden.gold, Golden.goldDeep],
        ),
        border: Border.all(color: Golden.goldLight, width: 1.3),
        boxShadow: [
          BoxShadow(color: Golden.gold.withOpacity(0.42), blurRadius: 15),
        ],
      ),
      child: busy
          ? const Padding(
              padding: EdgeInsets.all(11),
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF2A1C05)),
              ),
            )
          : Icon(
              Icons.play_arrow_rounded,
              color: const Color(0xFF2A1C05),
              size: widget.isTv ? 30 : 26,
            ),
    );
  }

  Widget _teamLogo(String? imageUrl) {
    final size = widget.isTv ? 46.0 : 38.0;
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const RadialGradient(
          colors: [Color(0xFF4A3512), Golden.panel],
        ),
        border: Border.all(color: Golden.gold.withOpacity(0.68), width: 1.1),
        boxShadow: [
          BoxShadow(color: Golden.gold.withOpacity(0.12), blurRadius: 9),
        ],
      ),
      child: ClipOval(
        child: imageUrl == null || imageUrl.isEmpty
            ? const Icon(
                Icons.shield_rounded,
                color: Golden.gold,
                size: 23,
              )
            : Image.network(
                imageUrl,
                cacheWidth: imageCacheWidthFor(context, size),
                fit: BoxFit.contain,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, __, ___) => const Icon(
                  Icons.shield_rounded,
                  color: Golden.gold,
                  size: 23,
                ),
              ),
      ),
    );
  }

  Widget _messageState(String message, {required VoidCallback retry}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.sports_soccer_rounded,
              size: 42,
              color: Golden.gold.withOpacity(0.7),
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Golden.subtitle(13),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: retry,
              icon: const Icon(Icons.refresh_rounded, color: Golden.gold),
              label: const Text(
                'إعادة المحاولة',
                style: TextStyle(color: Golden.gold),
              ),
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: Golden.goldDeep.withOpacity(0.6)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
