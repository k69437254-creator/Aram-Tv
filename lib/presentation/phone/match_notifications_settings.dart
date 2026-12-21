import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/theme/golden_design.dart';
import '../../services/assistant/assistant_intent.dart';
import '../../services/sports/match_notifications_service.dart';

/// إعدادات إشعارات المباريات الفورية داخل الإعدادات: تفعيل/تعطيل،
/// اختيار الدوريات المتابعة، وفرق مفضلة اختيارية (بلا اختيار =
/// كل مباريات الدوريات المختارة). الإشعارات تصل كهاتف نظام من
/// Aram TV: بداية، هدف بالمسجل والدقيقة، نهاية الشوط الأول والمباراة.
class MatchNotificationsSettingsCard extends StatefulWidget {
  const MatchNotificationsSettingsCard({super.key});

  @override
  State<MatchNotificationsSettingsCard> createState() =>
      _MatchNotificationsSettingsCardState();
}

class _MatchNotificationsSettingsCardState
    extends State<MatchNotificationsSettingsCard> {
  MatchNotificationPrefs _prefs = MatchNotificationsService.instance.prefs;

  Future<void> _save(MatchNotificationPrefs prefs) async {
    setState(() => _prefs = prefs);
    await MatchNotificationsService.instance.savePrefs(prefs);
  }

  Future<void> _toggleEnabled(bool value) async {
    if (value) {
      // إذن إشعارات النظام شرط وصولها؛ نطلبه عند التفعيل.
      try {
        await Permission.notification.request();
      } catch (_) {}
    }
    await _save(_prefs.copyWith(enabled: value));
  }

  Widget _chip(String label, bool selected, ValueChanged<bool> onChanged) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: _prefs.enabled ? onChanged : null,
      selectedColor: const Color(0xFF4A3512),
      backgroundColor: Colors.white.withOpacity(0.04),
      disabledColor: Colors.white.withOpacity(0.02),
      side: BorderSide(
        color: selected ? Golden.gold : Golden.goldDeep.withOpacity(0.4),
      ),
      labelStyle: TextStyle(
        color: selected ? Golden.goldLight : Golden.muted,
        fontWeight: FontWeight.w800,
        fontSize: 12,
      ),
      showCheckmark: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      decoration: Golden.card(radius: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(
              Icons.notifications_active_rounded,
              color: Golden.gold,
            ),
            title: Text('إشعارات المباريات الفورية', style: Golden.title(15)),
            subtitle: Text(
              'بداية المباراة والهدف بالمسجل والدقيقة ونهاية الشوط '
              'الأول والمباراة، كإشعارات هاتف من Aram TV',
              style: Golden.subtitle(11.5),
            ),
            value: _prefs.enabled,
            activeColor: Golden.gold,
            onChanged: (value) => unawaited(_toggleEnabled(value)),
          ),
          const SizedBox(height: 6),
          Text('الدوريات المتابعة', style: Golden.title(13)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final league in matchNotificationLeagues)
                _chip(
                  league.arabicName,
                  _prefs.leagueKeys.contains(league.key),
                  (selected) {
                    final leagues = <String>{..._prefs.leagueKeys};
                    if (selected) {
                      leagues.add(league.key);
                    } else if (leagues.length > 1) {
                      leagues.remove(league.key);
                    }
                    unawaited(_save(_prefs.copyWith(leagueKeys: leagues)));
                  },
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text('فرق مفضلة (اختياري)', style: Golden.title(13)),
          const SizedBox(height: 4),
          Text(
            _prefs.teamKeys.isEmpty
                ? 'بدون اختيار: كل مباريات الدوريات المتابعة'
                : 'الإشعارات لمباريات فرقك المختارة فقط',
            style: Golden.subtitle(11.5),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final team in AssistantIntentClassifier.teams)
                _chip(
                  team.arabicName,
                  _prefs.teamKeys.contains(team.key),
                  (selected) {
                    final teams = <String>{..._prefs.teamKeys};
                    if (selected) {
                      teams.add(team.key);
                    } else {
                      teams.remove(team.key);
                    }
                    unawaited(_save(_prefs.copyWith(teamKeys: teams)));
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}
