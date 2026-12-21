import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/golden_design.dart';
import '../../core/utils/image_cache_sizing.dart';
import '../../services/assistant/assistant_cards.dart';

/// بطاقة مقارنة احترافية فخمة مدمجة برسالة المساعد: خانة لكل
/// لاعب/نادٍ وبينهما VS ذهبية، وجدول مقسم صفوفاً (قيمة الطرف
/// الأول يميناً، اسم المؤشر بالوسط، قيمة الطرف الثاني يساراً)،
/// وتمييز هادئ للمتفوق في كل صف، وخلاصة التحليل أسفل الجدول
/// داخل البطاقة نفسها.
class AssistantComparisonCard extends StatelessWidget {
  const AssistantComparisonCard({super.key, required this.card});

  final AssistantComparisonCardData card;

  bool get _isPlayer => card.kind == AssistantComparisonKind.player;

  @override
  Widget build(BuildContext context) {
    final subtitle = card.subtitle?.trim() ?? '';
    final footnote = card.footnote?.trim() ?? '';
    // الاتجاه عربي دائماً: الطرف الأول يميناً مهما كان سياق العرض.
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        key: ValueKey<String>('assistant-comparison-card-${card.kind.name}'),
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 15, 14, 14),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: <Color>[
              Color(0xFF3A2A0B),
              Color(0xFF1C1408),
              Color(0xFF2A1E0A),
            ],
          ),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Golden.gold.withOpacity(0.75), width: 1.2),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Golden.gold.withOpacity(0.28),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _header(subtitle),
            const SizedBox(height: 13),
            _goldRule(),
            const SizedBox(height: 13),
            _versus(context),
            if (card.rows.isNotEmpty) ...<Widget>[
              const SizedBox(height: 13),
              _table(),
            ],
            const SizedBox(height: 13),
            _conclusion(),
            if (footnote.isNotEmpty) ...<Widget>[
              const SizedBox(height: 9),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Icon(
                      Icons.info_outline_rounded,
                      color: Golden.faint,
                      size: 14,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      footnote,
                      style: GoogleFonts.cairo(
                        color: Golden.faint,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        height: 1.55,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _header(String subtitle) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            gradient: Golden.goldGradient,
            shape: BoxShape.circle,
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Golden.gold.withOpacity(0.55),
                blurRadius: 16,
              ),
            ],
          ),
          child: Icon(
            _isPlayer ? Icons.sports_soccer_rounded : Icons.shield_rounded,
            color: const Color(0xFF241A05),
            size: 25,
          ),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                card.title,
                style: GoogleFonts.cairo(
                  color: Golden.goldLight,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  height: 1.3,
                ),
              ),
              if (subtitle.isNotEmpty) ...<Widget>[
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: GoogleFonts.cairo(
                    color: Golden.text.withOpacity(0.85),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    height: 1.45,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          decoration: BoxDecoration(
            gradient: Golden.goldGradient,
            borderRadius: BorderRadius.circular(999),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Golden.gold.withOpacity(0.45),
                blurRadius: 12,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Text(
            'مقارنة',
            style: GoogleFonts.cairo(
              color: const Color(0xFF241A05),
              fontSize: 12,
              fontWeight: FontWeight.w900,
              height: 1.2,
            ),
          ),
        ),
      ],
    );
  }

  Widget _goldRule() {
    return Container(
      height: 1,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: <Color>[
            Golden.gold.withOpacity(0),
            Golden.gold.withOpacity(0.75),
            Golden.gold.withOpacity(0),
          ],
        ),
      ),
    );
  }

  Widget _versus(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Expanded(
          child: _side(
            context,
            name: card.firstName,
            subtitle: card.firstSubtitle,
            imageUrl: card.firstImageUrl,
            sideKey: 'first',
          ),
        ),
        const SizedBox(width: 8),
        Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: Golden.goldGradient,
            shape: BoxShape.circle,
            border: Border.all(
              color: Golden.goldLight.withOpacity(0.9),
              width: 1.2,
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Golden.gold.withOpacity(0.6),
                blurRadius: 18,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Text(
            'VS',
            textDirection: TextDirection.ltr,
            style: GoogleFonts.cairo(
              color: const Color(0xFF241A05),
              fontSize: 15,
              fontWeight: FontWeight.w900,
              height: 1,
              letterSpacing: 0.5,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _side(
            context,
            name: card.secondName,
            subtitle: card.secondSubtitle,
            imageUrl: card.secondImageUrl,
            sideKey: 'second',
          ),
        ),
      ],
    );
  }

  Widget _side(
    BuildContext context, {
    required String name,
    required String sideKey,
    String? subtitle,
    String? imageUrl,
  }) {
    final sideContext = subtitle?.trim() ?? '';
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 11, 8, 10),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.3),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Golden.goldDeep.withOpacity(0.55)),
      ),
      child: Column(
        children: <Widget>[
          _sideImage(context, name: name, imageUrl: imageUrl, sideKey: sideKey),
          const SizedBox(height: 7),
          Text(
            name,
            textAlign: TextAlign.center,
            style: GoogleFonts.cairo(
              color: Golden.goldLight,
              fontSize: 15.5,
              fontWeight: FontWeight.w900,
              height: 1.35,
            ),
          ),
          if (sideContext.isNotEmpty) ...<Widget>[
            const SizedBox(height: 2),
            Text(
              sideContext,
              textAlign: TextAlign.center,
              style: GoogleFonts.cairo(
                color: Golden.muted,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                height: 1.45,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// صورة مصغرة ثابتة الحجم: وجه اللاعب بقصّ دائري، وشعار النادي
  /// كاملاً داخل قرص ذهبي. التحميل/الخطأ/غياب الرابط يعرض البديل
  /// نفسه بالحجم نفسه فلا يقفز التخطيط، والفكّ بذاكرة مصغرة.
  Widget _sideImage(
    BuildContext context, {
    required String name,
    required String sideKey,
    String? imageUrl,
  }) {
    const size = 62.0;
    final url = imageUrl?.trim() ?? '';
    Widget fallback() {
      return Container(
        key: ValueKey<String>('comparison-image-fallback-$sideKey'),
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: <Color>[
              Golden.gold.withOpacity(0.32),
              Colors.black.withOpacity(0.35),
            ],
          ),
          shape: BoxShape.circle,
        ),
        child: Icon(
          _isPlayer ? Icons.person_rounded : Icons.shield_rounded,
          color: Golden.gold,
          size: 30,
        ),
      );
    }

    return Semantics(
      image: true,
      label: _isPlayer ? 'صورة $name' : 'شعار $name',
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(0.28),
          shape: BoxShape.circle,
          border: Border.all(
            color: Golden.gold.withOpacity(0.85),
            width: 1.4,
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Golden.gold.withOpacity(0.38),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: ClipOval(
          child: url.isEmpty
              ? fallback()
              : Image.network(
                  url,
                  key: ValueKey<String>('comparison-image-$sideKey'),
                  width: size,
                  height: size,
                  cacheWidth: imageCacheWidthFor(context, size),
                  cacheHeight: imageCacheWidthFor(context, size),
                  fit: _isPlayer ? BoxFit.cover : BoxFit.contain,
                  filterQuality: FilterQuality.medium,
                  loadingBuilder: (context, child, progress) =>
                      progress == null ? child : fallback(),
                  errorBuilder: (_, __, ___) => fallback(),
                ),
        ),
      ),
    );
  }

  Widget _table() {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.28),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Golden.goldDeep.withOpacity(0.5)),
      ),
      child: Column(
        children: <Widget>[
          for (var i = 0; i < card.rows.length; i++) ...<Widget>[
            if (i > 0)
              Divider(
                height: 1,
                thickness: 0.7,
                indent: 10,
                endIndent: 10,
                color: Golden.goldDeep.withOpacity(0.28),
              ),
            _row(card.rows[i], i),
          ],
        ],
      ),
    );
  }

  Widget _row(AssistantComparisonRow row, int index) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            flex: 3,
            child: _value(
              row.firstValue,
              winner: row.winner == AssistantComparisonWinner.first,
              dotKey: 'comparison-winner-first-$index',
            ),
          ),
          _columnRule(),
          Expanded(
            flex: 4,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
              child: Center(
                child: Text(
                  row.label,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.cairo(
                    color: Golden.muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    height: 1.45,
                  ),
                ),
              ),
            ),
          ),
          _columnRule(),
          Expanded(
            flex: 3,
            child: _value(
              row.secondValue,
              winner: row.winner == AssistantComparisonWinner.second,
              dotKey: 'comparison-winner-second-$index',
            ),
          ),
        ],
      ),
    );
  }

  Widget _columnRule() {
    return Container(
      width: 1,
      margin: const EdgeInsets.symmetric(vertical: 8),
      color: Golden.goldDeep.withOpacity(0.25),
    );
  }

  Widget _value(String value, {required bool winner, required String dotKey}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 7),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        decoration: BoxDecoration(
          color: winner ? Golden.gold.withOpacity(0.16) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: winner ? Golden.gold.withOpacity(0.55) : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            if (winner) ...<Widget>[
              Container(
                key: ValueKey<String>(dotKey),
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: Golden.gold,
                  shape: BoxShape.circle,
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Golden.gold.withOpacity(0.8),
                      blurRadius: 6,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 5),
            ],
            Flexible(
              child: Text(
                value,
                textAlign: TextAlign.center,
                style: GoogleFonts.cairo(
                  color: winner ? Golden.goldLight : Golden.text,
                  fontSize: 13,
                  fontWeight: winner ? FontWeight.w900 : FontWeight.w700,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _conclusion() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: <Color>[
            Golden.gold.withOpacity(0.18),
            Colors.black.withOpacity(0.25),
          ],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Golden.gold.withOpacity(0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(
              Icons.auto_awesome_rounded,
              color: Golden.gold,
              size: 19,
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'خلاصة التحليل',
                  style: GoogleFonts.cairo(
                    color: Golden.gold,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w900,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  card.conclusion,
                  style: GoogleFonts.cairo(
                    color: Golden.text,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    height: 1.65,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
