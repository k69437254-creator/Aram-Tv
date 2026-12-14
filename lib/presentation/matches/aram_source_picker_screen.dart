import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'majed_sport_player_screen.dart';
import 'majed_sport_screen.dart';

/// ARAM_TWO_SOURCE_PICKER_V1
/// The primary and backup sources both run through Aram's existing player
/// surface. Majed Sport remains unchanged as the complete backup implementation.
class AramSourcePickerScreen extends StatelessWidget {
  const AramSourcePickerScreen({super.key, this.isTv = false});

  final bool isTv;

  static final Uri _sirTvUri = Uri.parse('https://tvsiiir.co/');

  Future<void> _openSirTv(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MajedSportPlayerScreen(
          playerUri: _sirTvUri,
          referrerUri: _sirTvUri,
          matchTitle: 'Sir TV',
          isTv: isTv,
          isSirTvSource: true,
        ),
      ),
    );
  }

  Future<void> _openMajedSport(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MajedSportScreen(isTv: isTv),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundDeep,
      appBar: isTv
          ? null
          : AppBar(
              title: const Text('قنوات آرام'),
              backgroundColor: AppColors.backgroundDeep,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
            ),
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF111A2A), AppColors.backgroundDeep, Color(0xFF080B12)],
          ),
        ),
        child: SafeArea(
          top: isTv,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 900;
              final horizontal = isTv ? 34.0 : 18.0;
              final cardWidth = wide
                  ? (constraints.maxWidth - horizontal * 2 - 18) / 2
                  : constraints.maxWidth - horizontal * 2;

              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(horizontal, isTv ? 28 : 18, horizontal, 28),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1120),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildHeading(isTv),
                        SizedBox(height: isTv ? 30 : 22),
                        Wrap(
                          spacing: 18,
                          runSpacing: 18,
                          alignment: wide ? WrapAlignment.center : WrapAlignment.start,
                          children: [
                            SizedBox(
                              width: cardWidth,
                              child: _SourceCard(
                                number: '01',
                                title: 'Sir TV',
                                subtitle: 'سير تيفي',
                                description: 'المصدر الأول لمباريات قنوات آرام. افتح موقع tvsiiir.co وتابع قائمة المباريات وروابط المشاهدة المتاحة داخله.',
                                address: 'tvsiiir.co',
                                badge: 'المصدر الأساسي',
                                icon: Icons.public_rounded,
                                primary: true,
                                isTv: isTv,
                                actionLabel: 'الدخول إلى المصدر الأول',
                                onTap: () => _openSirTv(context),
                              ),
                            ),
                            SizedBox(
                              width: cardWidth,
                              child: _SourceCard(
                                number: '02',
                                title: 'Majed Sport',
                                subtitle: 'ماجد سبورت',
                                description: 'المصدر الاحتياطي مع نظام المباريات الحالي: الأمس واليوم والغد، التحديث الدوري، واختيار المباراة والسيرفر.',
                                address: 'majedsport.lat',
                                badge: 'المصدر الاحتياطي',
                                icon: Icons.sports_soccer_rounded,
                                primary: false,
                                isTv: isTv,
                                actionLabel: 'الدخول إلى المصدر الاحتياطي',
                                onTap: () => _openMajedSport(context),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: isTv ? 26 : 20),
                        _buildSharedSettingsNote(isTv),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildHeading(bool tv) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: tv ? 54 : 46,
              height: tv ? 54 : 46,
              decoration: BoxDecoration(
                color: AppColors.accentPrimary.withOpacity(0.12),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.goldHairline.withOpacity(0.42)),
              ),
              child: const Icon(Icons.live_tv_rounded, color: AppColors.accentGold),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'قنوات آرام',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: tv ? 29 : 23,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'اختر مصدر المباريات الذي تريد استخدامه',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: tv ? 16 : 13,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Container(
          height: 1,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [Colors.transparent, AppColors.goldHairline.withOpacity(0.55), Colors.transparent],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSharedSettingsNote(bool tv) {
    return Container(
      padding: EdgeInsets.all(tv ? 18 : 14),
      decoration: BoxDecoration(
        color: AppColors.backgroundPanel.withOpacity(0.82),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withOpacity(0.07)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.tune_rounded, color: AppColors.accentGold, size: 21),
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              'كلا المصدرين يعملان داخل بيئة تشغيل Aram TV المشتركة، مع إعدادات المشغّل والحماية والاتجاه وهوية آرام نفسها. يمكنك الرجوع إلى هذه الصفحة والتبديل بين المصدرين في أي وقت.',
              style: TextStyle(
                color: AppColors.textSecondary,
                height: 1.55,
                fontSize: tv ? 14 : 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SourceCard extends StatelessWidget {
  const _SourceCard({
    required this.number,
    required this.title,
    required this.subtitle,
    required this.description,
    required this.address,
    required this.badge,
    required this.icon,
    required this.primary,
    required this.isTv,
    required this.actionLabel,
    required this.onTap,
  });

  final String number;
  final String title;
  final String subtitle;
  final String description;
  final String address;
  final String badge;
  final IconData icon;
  final bool primary;
  final bool isTv;
  final String actionLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = primary ? AppColors.accentGold : AppColors.accentMint;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                primary ? const Color(0xFF20283A) : const Color(0xFF14252A),
                AppColors.backgroundPanel,
                const Color(0xFF0B111B),
              ],
            ),
            border: Border.all(
              color: accent.withOpacity(primary ? 0.52 : 0.32),
              width: primary ? 1.35 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: accent.withOpacity(primary ? 0.09 : 0.045),
                blurRadius: 26,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Padding(
            padding: EdgeInsets.all(isTv ? 25 : 19),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: isTv ? 58 : 52,
                      height: isTv ? 58 : 52,
                      decoration: BoxDecoration(
                        color: accent.withOpacity(0.13),
                        borderRadius: BorderRadius.circular(17),
                        border: Border.all(color: accent.withOpacity(0.28)),
                      ),
                      child: Icon(icon, color: accent, size: isTv ? 30 : 27),
                    ),
                    const Spacer(),
                    Text(
                      number,
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.18),
                        fontSize: isTv ? 36 : 30,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 19),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 9,
                  runSpacing: 7,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: isTv ? 25 : 21,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: isTv ? 15 : 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 11),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: accent.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: accent.withOpacity(0.25)),
                  ),
                  child: Text(
                    badge,
                    style: TextStyle(
                      color: accent,
                      fontSize: isTv ? 12 : 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 13),
                Text(
                  description,
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    height: 1.55,
                    fontSize: isTv ? 14 : 12,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(Icons.language_rounded, color: AppColors.textMuted, size: 15),
                    const SizedBox(width: 6),
                    Text(
                      address,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: onTap,
                    icon: const Icon(Icons.arrow_back_rounded, size: 18),
                    label: Text(actionLabel),
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: AppColors.backgroundDeep,
                      padding: EdgeInsets.symmetric(vertical: isTv ? 16 : 13),
                      textStyle: TextStyle(
                        fontSize: isTv ? 14 : 12,
                        fontWeight: FontWeight.w800,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                      ),
                    ),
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
