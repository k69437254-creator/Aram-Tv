import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/golden_design.dart';
import '../../services/assistant/assistant_cards.dart';

/// بطاقة رابط فخمة جداً مدمجة برسالة المساعد: تواصل المطوّر على
/// تيليغرام أو تحميل التطبيق. الرابط لا يظهر نصياً أبداً؛ الزر
/// الذهبي وحده يفتحه فعلياً، وخطوات التحميل داخل البطاقة نفسها.
class AssistantLinkCard extends StatelessWidget {
  const AssistantLinkCard({
    super.key,
    required this.card,
    required this.onOpen,
  });

  final AssistantLinkCardData card;
  final VoidCallback onOpen;

  bool get _isDeveloper => card.kind == AssistantLinkCardKind.developer;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: ValueKey<String>('assistant-link-card-${card.kind.name}'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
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
          Row(
            children: <Widget>[
              Container(
                width: 52,
                height: 52,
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
                  _isDeveloper ? Icons.send_rounded : Icons.download_rounded,
                  color: const Color(0xFF241A05),
                  size: 27,
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      card.title,
                      style: GoogleFonts.cairo(
                        color: Golden.goldLight,
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      card.subtitle,
                      style: GoogleFonts.cairo(
                        color: Golden.text.withOpacity(0.88),
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.verified_rounded,
                color: Golden.gold,
                size: 22,
              ),
            ],
          ),
          if (card.steps.isNotEmpty) ...<Widget>[
            const SizedBox(height: 13),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.28),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Golden.goldDeep.withOpacity(0.5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  for (var i = 0; i < card.steps.length; i++) ...<Widget>[
                    if (i > 0) const SizedBox(height: 9),
                    Text(
                      card.steps[i],
                      style: GoogleFonts.cairo(
                        color: Golden.text,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        height: 1.65,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onOpen,
              icon: Icon(
                _isDeveloper
                    ? Icons.send_rounded
                    : Icons.cloud_download_rounded,
                size: 21,
              ),
              label: Text(
                card.buttonLabel,
                style: GoogleFonts.cairo(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
              style: FilledButton.styleFrom(
                backgroundColor: Golden.gold,
                foregroundColor: const Color(0xFF241A05),
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                elevation: 6,
                shadowColor: Golden.gold.withOpacity(0.6),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
