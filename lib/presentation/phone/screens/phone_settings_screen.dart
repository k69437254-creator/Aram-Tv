import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/constants.dart';
import 'developer_screen.dart';
import 'phone_pairing_screen.dart';

class PhoneSettingsScreen extends StatelessWidget {
  const PhoneSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
        children: [
          const Text(
            'الإعدادات',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 16),
          GlassPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _row(
                  Icons.info_outline,
                  'حول ${AppConstants.appNameAr}',
                  AppConstants.appNameEn,
                ),
                const Divider(color: Colors.white12),
                const DeveloperSettingsTile(),
                const Divider(color: Colors.white12),
                _row(
                  Icons.lock_outline,
                  'الرقابة الأبوية',
                  'تُدار لكل قناة من استوديو القنوات',
                ),
                const Divider(color: Colors.white12),
                _pairingAction(context),
                const Divider(color: Colors.white12),
                _row(
                  Icons.wifi_tethering,
                  'منفذ الربط المحلي',
                  AppConstants.pairingServicePort,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _pairingAction(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          Navigator.of(context).push<void>(
            MaterialPageRoute<void>(builder: (_) => const PhonePairingScreen()),
          );
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          child: Row(
            children: [
              const Icon(
                Icons.cast_connected_rounded,
                color: AppColors.accentPrimary,
                size: 20,
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'الربط بالتلفاز',
                      style: TextStyle(color: AppColors.textPrimary),
                    ),
                    Text(
                      'اقتران الهاتف بالتلفاز ومزامنة مكتبة القنوات',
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

  Widget _row(IconData icon, String title, String subtitle) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(icon, color: AppColors.accentPrimary, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(color: AppColors.textPrimary),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 12,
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
