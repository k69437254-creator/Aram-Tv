import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../phone/screens/developer_screen.dart';
import '../../widgets/device_id_settings_tile.dart';

class TvSettingsScreen extends StatelessWidget {
  const TvSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: FocusTraversalGroup(
        policy: ReadingOrderTraversalPolicy(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(36, 28, 36, 32),
          children: [
            const Text(
              'الإعدادات',
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 32,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'معلومات التطبيق والدعم والتواصل',
              style: TextStyle(color: AppColors.textMuted, fontSize: 15),
            ),
            const SizedBox(height: 28),
            GlassPanel(
              padding: const EdgeInsets.all(22),
              borderRadius: 24,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.tune_rounded,
                        color: AppColors.accentPrimary,
                        size: 25,
                      ),
                      SizedBox(width: 12),
                      Text(
                        'معلومات ودعم التطبيق',
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'تعرّف على مطور Aram TV وتواصل معه، أو تابع قناة التحديثات لمعرفة جديد التطبيق.',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 14,
                      height: 1.8,
                    ),
                  ),
                  const Divider(height: 30, color: Colors.white12),
                  const DeveloperSettingsTile(),
                  const Divider(height: 28, color: Colors.white12),
                  const DeviceIdSettingsTile(isTv: true),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
