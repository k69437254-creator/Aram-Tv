import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/constants.dart';
import 'screens/phone_home_screen.dart';
import 'screens/phone_pairing_screen.dart';
import 'screens/phone_settings_screen.dart';
import 'screens/studio_hub_screen.dart';

class PhoneShell extends StatefulWidget {
  const PhoneShell({super.key});

  @override
  State<PhoneShell> createState() => _PhoneShellState();
}

class _PhoneShellState extends State<PhoneShell> {
  int _index = 0;

  static const _screens = [
    PhoneHomeScreen(),
    StudioHubScreen(),
    PhonePairingScreen(),
    PhoneSettingsScreen(),
  ];

  static const _items = [
    (icon: Icons.live_tv_rounded, labelKey: 'home'),
    (icon: Icons.satellite_alt_rounded, labelKey: 'studio'),
    (icon: Icons.cast_connected_rounded, labelKey: 'pairing'),
    (icon: Icons.settings_rounded, labelKey: 'settings'),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      body: IndexedStack(index: _index, children: _screens),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: GlassPanel(
            borderRadius: 24,
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: List.generate(_items.length, (i) {
                final item = _items[i];
                final active = i == _index;
                return InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => setState(() => _index = i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          item.icon,
                          color: active ? AppColors.accentPrimary : AppColors.textMuted,
                          size: 24,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          Strings.of(item.labelKey),
                          style: TextStyle(
                            fontSize: 10,
                            color: active ? AppColors.accentPrimary : AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}
