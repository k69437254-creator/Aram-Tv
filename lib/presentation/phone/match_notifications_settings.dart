import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/theme/golden_design.dart';
import '../../services/news/football_news_service.dart';
import '../../services/sports/match_notifications_service.dart';

/// إعدادات إشعارات المباريات والأخبار داخل الإعدادات.
///
/// المباريات: مفعّلة افتراضياً لأندية محددة، والمستخدم يضيف أندية
/// أخرى أو يحذف منها؛ لا إشعار لمباراة لا طرف فيها من أنديته.
/// الأخبار: مفعّلة افتراضياً عن برشلونة وريال مدريد فقط، ويضيف
/// المستخدم أندية أخرى بالطريقة نفسها. الاختيارات محفوظة محلياً
/// وتُطبَّق فوراً على الإشعارات التالية.

Future<void> _requestNotificationPermission() async {
  try {
    await Permission.notification.request();
  } catch (_) {}
}

Widget _clubChip({
  required String label,
  required bool selected,
  required bool enabled,
  required ValueChanged<bool> onChanged,
}) {
  return ChoiceChip(
    avatar: Icon(
      selected ? Icons.check_rounded : Icons.add_rounded,
      size: 15,
      color: selected ? Golden.goldLight : Golden.muted,
    ),
    label: Text(label),
    selected: selected,
    onSelected: enabled ? onChanged : null,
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

/// قسم اختيار الأندية: المختارة أولاً ثم بقية الأندية للإضافة،
/// بلا أي عبارات زائدة.
class _ClubSelector extends StatelessWidget {
  const _ClubSelector({
    required this.selectedKeys,
    required this.enabled,
    required this.emptyHint,
    required this.onToggle,
  });

  final Set<String> selectedKeys;
  final bool enabled;
  final String emptyHint;
  final void Function(NotificationClub club, bool selected) onToggle;

  @override
  Widget build(BuildContext context) {
    final selected = selectedNotificationClubs(selectedKeys);
    final unselected = unselectedNotificationClubs(selectedKeys);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text('أنديتك', style: Golden.title(13)),
            ),
            Text(
              selected.isEmpty
                  ? 'لا أندية مختارة'
                  : '${selected.length} نادياً',
              style: Golden.subtitle(11.5),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (selected.isEmpty)
          Text(emptyHint, style: Golden.subtitle(11.5))
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final club in selected)
                _clubChip(
                  label: club.arabicName,
                  selected: true,
                  enabled: enabled,
                  onChanged: (value) => onToggle(club, value),
                ),
            ],
          ),
        const SizedBox(height: 14),
        Text('إضافة نادٍ آخر', style: Golden.title(13)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (final club in unselected)
              _clubChip(
                label: club.arabicName,
                selected: false,
                enabled: enabled,
                onChanged: (value) => onToggle(club, value),
              ),
          ],
        ),
      ],
    );
  }
}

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
    if (value) await _requestNotificationPermission();
    await _save(_prefs.copyWith(enabled: value));
  }

  void _toggleClub(NotificationClub club, bool selected) {
    final teams = <String>{..._prefs.teamKeys};
    final leagues = <String>{..._prefs.leagueKeys};
    if (selected) {
      teams.add(club.key);
      // بطولة النادي الأساسي تُفعَّل معه حتى يصله إشعاره فعلاً.
      leagues.add(club.leagueKey);
    } else {
      teams.remove(club.key);
    }
    unawaited(_save(_prefs.copyWith(teamKeys: teams, leagueKeys: leagues)));
  }

  Widget _leagueChip(MatchLeague league) {
    final selected = _prefs.leagueKeys.contains(league.key);
    return ChoiceChip(
      label: Text(league.arabicName),
      selected: selected,
      onSelected: _prefs.enabled
          ? (value) {
              final leagues = <String>{..._prefs.leagueKeys};
              if (value) {
                leagues.add(league.key);
              } else if (leagues.length > 1) {
                leagues.remove(league.key);
              }
              unawaited(_save(_prefs.copyWith(leagueKeys: leagues)));
            }
          : null,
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
        children: <Widget>[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(
              Icons.sports_soccer_rounded,
              color: Golden.gold,
            ),
            title: Text('إشعارات المباريات', style: Golden.title(15)),
            subtitle: Text(
              'بداية المباراة والهدف ونهاية الشوط الأول والمباراة '
              'لأنديتك فقط',
              style: Golden.subtitle(11.5),
            ),
            value: _prefs.enabled,
            activeColor: Golden.gold,
            onChanged: (value) => unawaited(_toggleEnabled(value)),
          ),
          const SizedBox(height: 6),
          _ClubSelector(
            selectedKeys: _prefs.teamKeys,
            enabled: _prefs.enabled,
            emptyHint: 'أضف نادياً لتصلك إشعارات مبارياته.',
            onToggle: _toggleClub,
          ),
          const SizedBox(height: 16),
          Text('البطولات', style: Golden.title(13)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final league in matchNotificationLeagues)
                _leagueChip(league),
            ],
          ),
        ],
      ),
    );
  }
}

/// إعدادات إشعارات الأخبار: مفعّلة افتراضياً عن برشلونة وريال
/// مدريد، والمستخدم يضيف أندية أخرى أو يحذف منها.
class NewsNotificationsSettingsCard extends StatefulWidget {
  const NewsNotificationsSettingsCard({super.key});

  @override
  State<NewsNotificationsSettingsCard> createState() =>
      _NewsNotificationsSettingsCardState();
}

class _NewsNotificationsSettingsCardState
    extends State<NewsNotificationsSettingsCard> {
  FootballNewsPrefs _prefs = FootballNewsService.instance.prefs;

  Future<void> _save(FootballNewsPrefs prefs) async {
    setState(() => _prefs = prefs);
    await FootballNewsService.instance.savePrefs(prefs);
  }

  Future<void> _toggleEnabled(bool value) async {
    if (value) await _requestNotificationPermission();
    await _save(_prefs.copyWith(notificationsEnabled: value));
  }

  void _toggleClub(NotificationClub club, bool selected) {
    final clubs = <String>{..._prefs.clubKeys};
    if (selected) {
      clubs.add(club.key);
    } else {
      clubs.remove(club.key);
    }
    unawaited(_save(_prefs.copyWith(scope: 'clubs', clubKeys: clubs)));
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      decoration: Golden.card(radius: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(
              Icons.newspaper_rounded,
              color: Golden.gold,
            ),
            title: Text('إشعارات الأخبار', style: Golden.title(15)),
            subtitle: Text(
              'أخبار أنديتك فور صدورها، بلا إغراق',
              style: Golden.subtitle(11.5),
            ),
            value: _prefs.notificationsEnabled,
            activeColor: Golden.gold,
            onChanged: (value) => unawaited(_toggleEnabled(value)),
          ),
          const SizedBox(height: 6),
          _ClubSelector(
            selectedKeys: _prefs.clubKeys,
            enabled: _prefs.notificationsEnabled,
            emptyHint: 'أضف نادياً لتصلك إشعارات أخباره.',
            onToggle: _toggleClub,
          ),
        ],
      ),
    );
  }
}
