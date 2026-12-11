import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_theme.dart';

class DeveloperScreen extends StatelessWidget {
  const DeveloperScreen({super.key});

  static const String _developerTelegram = 'https://t.me/ro_gy';
  static const String _updatesTelegram = 'https://t.me/dev_aram';

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        settings: const RouteSettings(name: '/developer'),
        transitionDuration: const Duration(milliseconds: 420),
        reverseTransitionDuration: const Duration(milliseconds: 280),
        pageBuilder: (_, __, ___) => const DeveloperScreen(),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.035),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  Future<void> _openLink(BuildContext context, String url) async {
    try {
      final opened = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
      if (!opened && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذّر فتح تيليغرام. حاول مرة أخرى.')),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذّر فتح تيليغرام. تحقق من الاتصال.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundDeep,
      appBar: AppBar(
        title: const Text('واجهة المطور'),
        centerTitle: true,
        backgroundColor: AppColors.backgroundDeep.withOpacity(0.92),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      body: Stack(
        children: [
          const PositionedDirectional(
            top: -70,
            end: -55,
            child: _AmbientOrb(color: AppColors.accentPrimary, size: 220),
          ),
          const PositionedDirectional(
            top: 300,
            start: -100,
            child: _AmbientOrb(color: AppColors.accentMint, size: 210),
          ),
          SafeArea(
            top: false,
            bottom: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 32),
                  children: [
                    _heroCard(),
                    const SizedBox(height: 26),
                    const Text(
                      'تواصل مباشر',
                      style: TextStyle(
                        color: AppColors.accentMint,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 7),
                    const Text(
                      'نحن قريبون منك',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 23,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'لديك اقتراح أو استفسار؟ يسعدنا أن نسمع منك.',
                      style: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 13,
                        height: 1.6,
                      ),
                    ),
                    const SizedBox(height: 14),
                    _DeveloperActionCard(
                      icon: Icons.person_pin_circle_rounded,
                      iconColor: AppColors.accentGold,
                      eyebrow: 'مطور التطبيق',
                      title: 'Aram Aoyal',
                      description:
                          'للتواصل المباشر مع المطور وإرسال المقترحات والاستفسارات حول التطبيق.',
                      actionLabel: 'مراسلة المطور',
                      onTap: () {
                        Feedback.forTap(context);
                        _openLink(context, _developerTelegram);
                      },
                    ),
                    const SizedBox(height: 13),
                    _DeveloperActionCard(
                      icon: Icons.campaign_rounded,
                      iconColor: AppColors.accentMint,
                      eyebrow: 'ابقَ على اطلاع',
                      title: 'قناة التحديثات',
                      description:
                          'يرجى الاشتراك لمتابعة آخر التحديثات وتفاصيل الإصدارات والإضافات الجديدة، ومعرفة معالجة المشكلات والقنوات الناقلة للمباريات وغيرها.',
                      actionLabel: 'الاشتراك في القناة',
                      onTap: () {
                        Feedback.forTap(context);
                        _openLink(context, _updatesTelegram);
                      },
                    ),
                    const SizedBox(height: 22),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 17,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.backgroundPanel.withOpacity(0.66),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: AppColors.goldHairline.withOpacity(0.18),
                        ),
                      ),
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.favorite_rounded,
                            color: AppColors.accentPrimary,
                            size: 17,
                          ),
                          SizedBox(width: 9),
                          Flexible(
                            child: Text(
                              'شكراً لكونك جزءاً من مجتمع Aram TV',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _heroCard() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(30),
      child: Container(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
            colors: [
              Color(0xFF1B2938),
              Color(0xFF111B29),
              Color(0xFF0C121D),
            ],
          ),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(
            color: AppColors.accentPrimary.withOpacity(0.38),
          ),
          boxShadow: [
            BoxShadow(
              color: AppColors.accentPrimary.withOpacity(0.07),
              blurRadius: 30,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Stack(
          children: [
            PositionedDirectional(
              top: -64,
              end: -44,
              child: Container(
                width: 185,
                height: 185,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: AppColors.accentPrimary.withOpacity(0.09),
                    width: 26,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 25, 22, 25),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.accentPrimary.withOpacity(0.11),
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(
                        color: AppColors.accentPrimary.withOpacity(0.28),
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.verified_rounded,
                          color: AppColors.accentGold,
                          size: 16,
                        ),
                        SizedBox(width: 7),
                        Text(
                          'المطور الرسمي',
                          style: TextStyle(
                            color: AppColors.accentGold,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      Container(
                        width: 74,
                        height: 74,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              AppColors.accentGold,
                              AppColors.accentPrimary,
                              Color(0xFF9C793F),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(23),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.accentPrimary.withOpacity(0.2),
                              blurRadius: 20,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.satellite_alt_rounded,
                          size: 41,
                          color: AppColors.backgroundDeep,
                        ),
                      ),
                      const SizedBox(width: 16),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Aram TV',
                              style: TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 29,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'تجربة مشاهدة تتطور باستمرار',
                              style: TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 13,
                                height: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  Container(
                    height: 1,
                    color: AppColors.accentPrimary.withOpacity(0.18),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'نعمل على جعل مشاهدة قنواتك ومتابعة المباريات أسهل وأكثر متعة، ونتطور مع ملاحظاتكم واقتراحاتكم.',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 14,
                      height: 1.8,
                    ),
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

class DeveloperSettingsTile extends StatelessWidget {
  const DeveloperSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          Feedback.forTap(context);
          DeveloperScreen.open(context);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.accentPrimary.withOpacity(0.10),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: AppColors.accentPrimary.withOpacity(0.22),
                  ),
                ),
                child: const Icon(
                  Icons.support_agent_rounded,
                  color: AppColors.accentPrimary,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'واجهة المطور',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      'التواصل والدعم ومتابعة التحديثات',
                      style: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_left_rounded,
                color: AppColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AmbientOrb extends StatelessWidget {
  const _AmbientOrb({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color.withOpacity(0.045),
        ),
      ),
    );
  }
}

class _DeveloperActionCard extends StatefulWidget {
  const _DeveloperActionCard({
    required this.icon,
    required this.iconColor,
    required this.eyebrow,
    required this.title,
    required this.description,
    required this.actionLabel,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String eyebrow;
  final String title;
  final String description;
  final String actionLabel;
  final VoidCallback onTap;

  @override
  State<_DeveloperActionCard> createState() => _DeveloperActionCardState();
}

class _DeveloperActionCardState extends State<_DeveloperActionCard> {
  bool _highlighted = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: _highlighted ? 0.992 : 1,
      duration: const Duration(milliseconds: 130),
      curve: Curves.easeOutCubic,
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            color: AppColors.backgroundPanel.withOpacity(0.84),
            borderRadius: BorderRadius.circular(23),
            border: Border.all(
              color: widget.iconColor.withOpacity(_highlighted ? 0.60 : 0.24),
              width: _highlighted ? 1.35 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: widget.iconColor.withOpacity(_highlighted ? 0.09 : 0.025),
                blurRadius: _highlighted ? 24 : 12,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(23),
            onHighlightChanged: (value) {
              if (mounted) setState(() => _highlighted = value);
            },
            onTap: widget.onTap,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: widget.iconColor.withOpacity(0.11),
                          borderRadius: BorderRadius.circular(17),
                          border: Border.all(
                            color: widget.iconColor.withOpacity(0.23),
                          ),
                        ),
                        child: Icon(
                          widget.icon,
                          size: 27,
                          color: widget.iconColor,
                        ),
                      ),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.eyebrow,
                              style: TextStyle(
                                color: widget.iconColor,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              widget.title,
                              style: const TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.north_east_rounded,
                        size: 18,
                        color: widget.iconColor.withOpacity(0.85),
                      ),
                    ],
                  ),
                  const SizedBox(height: 15),
                  Text(
                    widget.description,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                      height: 1.8,
                    ),
                  ),
                  const SizedBox(height: 17),
                  Container(height: 1, color: Colors.white.withOpacity(0.07)),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Text(
                        widget.actionLabel,
                        style: TextStyle(
                          color: widget.iconColor,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        Icons.arrow_back_rounded,
                        color: widget.iconColor,
                        size: 17,
                      ),
                      const Spacer(),
                      Icon(
                        Icons.touch_app_rounded,
                        color: AppColors.textMuted.withOpacity(0.8),
                        size: 18,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
