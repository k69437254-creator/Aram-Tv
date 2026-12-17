import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'live_hd_screen.dart';
import 'majed_sport_screen.dart';

/// Both match sources live behind the existing Aram TV channels entry.
/// Website names are intentionally not exposed in the source picker UI.
class SportsSourcePickerScreen extends StatelessWidget {
  const SportsSourcePickerScreen({super.key, this.isTv = false});

  final bool isTv;

  void _openSource(BuildContext context, {required bool second}) {
    if (second) {
      Navigator.of(context).push<void>(
        PageRouteBuilder<void>(
          opaque: true,
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
          pageBuilder: (_, __, ___) => LiveHdScreen(isTv: isTv),
        ),
      );
      return;
    }

    // Keep source one's existing navigation and playback behavior unchanged.
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => MajedSportScreen(isTv: isTv),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundDeep,
      appBar: isTv ? null : AppBar(title: const Text('قنوات آرام')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: SingleChildScrollView(
              padding: EdgeInsets.all(isTv ? 28 : 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (isTv) ...[
                    const Text(
                      'قنوات آرام',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Text(
                    'اختر مصدر المباريات',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: isTv ? 21 : 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 7),
                  const Text(
                    'يمكنك العودة إلى هنا لتغيير المصدر في أي وقت.',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12,
                    ),
                  ),
                  SizedBox(height: isTv ? 26 : 18),
                  _SourceCard(
                    title: 'المصدر الأول',
                    subtitle: 'قائمة المباريات والبث المباشر',
                    icon: Icons.sports_soccer_rounded,
                    isTv: isTv,
                    autofocus: true,
                    onTap: () => _openSource(context, second: false),
                  ),
                  const SizedBox(height: 14),
                  _SourceCard(
                    title: 'المصدر الثاني',
                    subtitle: 'قائمة المباريات والبث داخل التطبيق',
                    icon: Icons.live_tv_rounded,
                    isTv: isTv,
                    onTap: () => _openSource(context, second: true),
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

class _SourceCard extends StatelessWidget {
  const _SourceCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.isTv,
    required this.onTap,
    this.autofocus = false,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final bool isTv;
  final bool autofocus;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: AppColors.backgroundElevated,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: AppColors.goldHairline.withOpacity(0.30)),
      ),
      child: InkWell(
        autofocus: autofocus,
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: isTv ? 24 : 17,
            vertical: isTv ? 25 : 20,
          ),
          child: Row(
            children: [
              Container(
                width: isTv ? 58 : 48,
                height: isTv ? 58 : 48,
                decoration: BoxDecoration(
                  color: AppColors.accentPrimary.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(15),
                ),
                alignment: Alignment.center,
                child: Icon(
                  icon,
                  color: AppColors.accentPrimary,
                  size: isTv ? 30 : 25,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: isTv ? 20 : 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: isTv ? 14 : 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(
                Icons.arrow_back_ios_new_rounded,
                color: AppColors.accentGold,
                size: 18,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
