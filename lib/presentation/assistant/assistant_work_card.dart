import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/golden_design.dart';
import '../../services/assistant/assistant_cards.dart';

/// بطاقة عرض/ترشيح عمل فخمة داخل محادثة المساعد: بوستر المكتبة
/// الحقيقي، الاسم، التقييم وسنة الصدور، نبذة قصيرة دون حرق، وزر
/// فتح ذهبي بارز ببريق متحرك خفيف. الضغط على البطاقة أو زرها
/// يفتح العمل نفسه.
class AssistantWorkCard extends StatefulWidget {
  const AssistantWorkCard({
    super.key,
    required this.card,
    required this.onOpen,
    this.index = 0,
  });

  final AssistantWorkCardData card;
  final VoidCallback onOpen;

  /// ترتيب البطاقة بين المرشحين، لدخول متدرج خفيف.
  final int index;

  @override
  State<AssistantWorkCard> createState() => _AssistantWorkCardState();
}

class _AssistantWorkCardState extends State<AssistantWorkCard>
    with TickerProviderStateMixin {
  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
  );
  late final AnimationController _shine = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _enter.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // بريق الزر يتوقف مع تقليل الحركة في الجهاز.
    if (MediaQuery.of(context).disableAnimations) {
      _shine.stop();
    } else if (!_shine.isAnimating) {
      _shine.repeat();
    }
  }

  @override
  void dispose() {
    _enter.dispose();
    _shine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final delay = (widget.index.clamp(0, 4)) * 0.12;
    final enter = CurvedAnimation(
      parent: _enter,
      curve: Interval(delay, 1, curve: Curves.easeOutCubic),
    );
    return AnimatedBuilder(
      animation: enter,
      builder: (context, child) => Opacity(
        opacity: enter.value,
        child: Transform.translate(
          offset: Offset(0, 18 * (1 - enter.value)),
          child: Transform.scale(
            scale: 0.965 + 0.035 * enter.value,
            child: child,
          ),
        ),
      ),
      child: Semantics(
        button: true,
        label: '${card.badge}: ${card.title}، ${card.ratingLabel}، '
            '${card.releaseLabel}. ${card.openLabel}',
        child: AnimatedScale(
          scale: _pressed ? 0.985 : 1,
          duration: const Duration(milliseconds: 130),
          curve: Curves.easeOut,
          child: Container(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: <Color>[
                  Color(0xFF3A2A0B),
                  Color(0xFF171006),
                  Color(0xFF0B0805),
                ],
              ),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: Golden.gold.withOpacity(card.isAlternative ? 0.5 : 0.8),
                width: 1.25,
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Golden.gold.withOpacity(0.26),
                  blurRadius: 26,
                  offset: const Offset(0, 10),
                ),
                const BoxShadow(
                  color: Colors.black54,
                  blurRadius: 14,
                  offset: Offset(0, 6),
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: widget.onOpen,
                onHighlightChanged: (value) => setState(() => _pressed = value),
                borderRadius: BorderRadius.circular(24),
                splashColor: Golden.gold.withOpacity(0.14),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          _poster(card),
                          const SizedBox(width: 13),
                          Expanded(child: _details(card)),
                        ],
                      ),
                      const SizedBox(height: 13),
                      _openButton(card),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _poster(AssistantWorkCardData card) {
    final poster = card.posterUrl;
    final fallback = DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: <Color>[
            Color(0xFF6B4E16),
            Color(0xFF241B0E),
            Color(0xFF0B0805),
          ],
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          const Icon(Icons.movie_rounded, color: Golden.goldLight, size: 34),
          const SizedBox(height: 7),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              card.title,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.cairo(
                color: Golden.goldLight,
                fontSize: 11,
                fontWeight: FontWeight.w900,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
    return Container(
      width: 94,
      height: 141,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Golden.gold.withOpacity(0.65), width: 1.1),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withOpacity(0.55),
            blurRadius: 16,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: poster == null
            ? fallback
            : Image.network(
                poster,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => fallback,
                loadingBuilder: (_, child, progress) =>
                    progress == null ? child : fallback,
              ),
      ),
    );
  }

  Widget _details(AssistantWorkCardData card) {
    final work = card.work;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            gradient: Golden.goldGradient,
            borderRadius: BorderRadius.circular(999),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Golden.gold.withOpacity(0.35),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                card.isAlternative
                    ? Icons.swap_horiz_rounded
                    : Icons.auto_awesome_rounded,
                size: 14,
                color: const Color(0xFF241806),
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  card.badge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.cairo(
                    color: const Color(0xFF241806),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                    height: 1.2,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          card.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.cairo(
            color: Golden.goldLight,
            fontSize: 19,
            fontWeight: FontWeight.w900,
            height: 1.3,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: <Widget>[
            _chip(Icons.local_movies_rounded, card.categoryLabel),
            _chip(
              Icons.star_rounded,
              card.rating == null
                  ? 'التقييم غير متوفر'
                  : card.rating!.toStringAsFixed(1),
            ),
            _chip(
              Icons.calendar_month_rounded,
              work.year == null ? 'سنة الصدور غير متوفرة' : '${work.year}',
            ),
            if (card.season != null)
              _chip(Icons.layers_rounded, 'الموسم ${card.season}'),
            if (card.episode != null)
              _chip(
                  Icons.play_circle_outline_rounded, 'الحلقة ${card.episode}'),
          ],
        ),
        if (work.genres.isNotEmpty) ...<Widget>[
          const SizedBox(height: 7),
          Text(
            work.genres.take(3).join(' • '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Golden.subtitle(12),
          ),
        ],
        const SizedBox(height: 9),
        Text(
          card.synopsis.isEmpty
              ? 'النبذة مو متوفرة ببيانات المكتبة هسه، فما راح أخترع '
                  'وحدة. افتح العمل وراح تلكى تفاصيله بصفحة العمل.'
              : card.synopsis,
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.cairo(
            color: Golden.text,
            fontSize: 13,
            fontWeight: FontWeight.w600,
            height: 1.6,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: <Widget>[
            const Icon(Icons.verified_rounded, color: Golden.gold, size: 15),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                '${card.synopsisSourceLabel} • رابط التشغيل متحقق منه',
                maxLines: 2,
                style: const TextStyle(
                  color: Golden.faint,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _chip(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: Golden.gold.withOpacity(0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Golden.gold.withOpacity(0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 14, color: Golden.gold),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              color: Golden.goldLight,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  /// زر فتح فخم: تدرج ذهبي، أيقونة تشغيل داخل دائرة داكنة، بريق
  /// يمر بهدوء، وظل ذهبي — لا زر باهت بين المرشحين.
  Widget _openButton(AssistantWorkCardData card) {
    return Container(
      decoration: BoxDecoration(
        gradient: Golden.goldGradient,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: const Color(0xFFFFE3A1), width: 1),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Golden.gold.withOpacity(0.45),
            blurRadius: 20,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(17),
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _shine,
                builder: (context, _) {
                  final t = _shine.value;
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment(-1.6 + 3.2 * t, -0.4),
                        end: Alignment(-0.6 + 3.2 * t, 0.4),
                        colors: <Color>[
                          Colors.transparent,
                          Colors.white.withOpacity(0.34),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Container(
                    width: 34,
                    height: 34,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color(0xFF241806),
                    ),
                    child: const Icon(
                      Icons.play_arrow_rounded,
                      color: Golden.goldLight,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      card.openLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.cairo(
                        color: const Color(0xFF241806),
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        height: 1.25,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(
                    Icons.arrow_back_rounded,
                    color: Color(0xFF241806),
                    size: 20,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
