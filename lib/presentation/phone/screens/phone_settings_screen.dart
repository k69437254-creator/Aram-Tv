import 'package:flutter/material.dart';

import '../../../core/theme/golden_design.dart';
import '../../../core/utils/constants.dart';
import '../match_notifications_settings.dart';
import 'developer_screen.dart';
import 'phone_pairing_screen.dart';

class PhoneSettingsScreen extends StatelessWidget {
  const PhoneSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return GoldenBackground(
      child: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 110),
          children: [
            const GoldenHeader(
              icon: Icons.settings_rounded,
              title: 'الإعدادات',
              subtitle: 'الإشعارات والربط بالتلفاز والدعم في مكان واحد',
            ),
            const SizedBox(height: 18),
            // ترتيب الإعدادات: الإشعارات أولاً، ثم الربط بالتلفاز،
            // ثم المطوّر وحول التطبيق والرقابة والمنفذ.
            const NewsNotificationsSettingsTile(),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: Golden.card(radius: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _pairingAction(context),
                  _divider(),
                  const DeveloperSettingsTile(),
                  _divider(),
                  _row(
                    Icons.info_outline_rounded,
                    'حول ${AppConstants.appNameAr}',
                    AppConstants.appNameEn,
                  ),
                  _divider(),
                  _row(
                    Icons.lock_outline_rounded,
                    'الرقابة الأبوية',
                    'حماية محتوى القنوات برقم سري',
                  ),
                  _divider(),
                  _row(
                    Icons.wifi_tethering_rounded,
                    'منفذ الربط المحلي',
                    AppConstants.pairingServicePort,
                    trailing: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Golden.gold.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: Golden.goldDeep.withOpacity(0.45),
                        ),
                      ),
                      child: Text(
                        AppConstants.pairingServicePort,
                        style: const TextStyle(
                          color: Golden.goldLight,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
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

  Widget _divider() => Divider(
        height: 1,
        color: Golden.goldDeep.withOpacity(0.22),
      );

  Widget _glowIcon(IconData icon, {double size = 46}) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const RadialGradient(
          colors: <Color>[Color(0xFF4A3512), Color(0xFF171006)],
        ),
        border: Border.all(color: Golden.gold.withOpacity(0.75), width: 1.2),
        boxShadow: <BoxShadow>[
          BoxShadow(color: Golden.gold.withOpacity(0.24), blurRadius: 16),
        ],
      ),
      child: Icon(icon, color: const Color(0xFFFFD98A), size: size * 0.5),
    );
  }

  Widget _pairingAction(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          Navigator.of(context).push<void>(
            MaterialPageRoute<void>(builder: (_) => const PhonePairingScreen()),
          );
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
          child: Row(
            children: [
              _glowIcon(Icons.cast_connected_rounded, size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'الربط بالتلفاز',
                      style: Golden.title(14),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'اقتران الهاتف بالتلفاز ومزامنة مكتبة القنوات',
                      style: Golden.subtitle(11.5),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_left_rounded,
                color: Golden.gold,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(
    IconData icon,
    String title,
    String subtitle, {
    Widget? trailing,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
      child: Row(
        children: [
          _glowIcon(icon, size: 42),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Golden.title(14)),
                const SizedBox(height: 3),
                Text(subtitle, style: Golden.subtitle(11.5)),
              ],
            ),
          ),
          if (trailing != null) trailing,
        ],
      ),
    );
  }
}
