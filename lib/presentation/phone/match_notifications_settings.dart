import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/theme/golden_design.dart';
import '../../services/news/football_news_service.dart';
import '../../services/sports/match_notifications_service.dart';

/// إشعارات الأخبار والمباريات في الإعدادات.
///
/// في صفحة الإعدادات قسم صغير واحد أنيق اسمه «إشعارات الأخبار»
/// يعرض ملخص الاختيار الحالي فقط، ويفتح صفحة مضغوطة فيها بحث
/// واختيار مرتب: تبويب للأندية (كل نادٍ بمفتاحي مباريات/أخبار،
/// مختارة أولاً ثم بقية الأندية مجمعة حسب دورياتها) وتبويب
/// للبطولات. الافتراضي ريال مدريد وبرشلونة للمباريات والأخبار
/// معاً، والمستخدم يضيف أو يحذف، وكل اختيار يُحفظ فوراً ويُطبَّق
/// على الإشعارات التالية. لا قوائم ضخمة في صفحة الإعدادات نفسها.

typedef MatchPrefsSaver = Future<void> Function(MatchNotificationPrefs prefs);
typedef NewsPrefsSaver = Future<void> Function(FootballNewsPrefs prefs);

Future<void> _requestNotificationPermission() async {
  try {
    await Permission.notification.request();
  } catch (_) {}
}

String _clubsSummary(Set<String> keys, {required bool enabled}) {
  if (!enabled) return 'متوقفة';
  final names =
      selectedNotificationClubs(keys).map((club) => club.arabicName).toList();
  if (names.isEmpty) return 'لا أندية مختارة';
  if (names.length <= 2) return names.join('، ');
  return '${names.length} أندية';
}

/// القسم الصغير في الإعدادات: ملخص مضغوط وسهم لفتح الصفحة.
class NewsNotificationsSettingsTile extends StatefulWidget {
  const NewsNotificationsSettingsTile({
    super.key,
    this.initialMatchPrefs,
    this.initialNewsPrefs,
    this.onSaveMatchPrefs,
    this.onSaveNewsPrefs,
    this.onRequestPermission,
  });

  /// حقن اختياري للاختبار؛ في التطبيق تُقرأ التفضيلات من الخدمتين.
  final MatchNotificationPrefs? initialMatchPrefs;
  final FootballNewsPrefs? initialNewsPrefs;
  final MatchPrefsSaver? onSaveMatchPrefs;
  final NewsPrefsSaver? onSaveNewsPrefs;
  final Future<void> Function()? onRequestPermission;

  @override
  State<NewsNotificationsSettingsTile> createState() =>
      _NewsNotificationsSettingsTileState();
}

class _NewsNotificationsSettingsTileState
    extends State<NewsNotificationsSettingsTile> {
  late MatchNotificationPrefs _match =
      widget.initialMatchPrefs ?? MatchNotificationsService.instance.prefs;
  late FootballNewsPrefs _news =
      widget.initialNewsPrefs ?? FootballNewsService.instance.prefs;

  Future<void> _saveMatch(MatchNotificationPrefs prefs) async {
    if (mounted) setState(() => _match = prefs);
    final saver = widget.onSaveMatchPrefs;
    if (saver != null) {
      await saver(prefs);
    } else {
      await MatchNotificationsService.instance.savePrefs(prefs);
    }
  }

  Future<void> _saveNews(FootballNewsPrefs prefs) async {
    if (mounted) setState(() => _news = prefs);
    final saver = widget.onSaveNewsPrefs;
    if (saver != null) {
      await saver(prefs);
    } else {
      await FootballNewsService.instance.savePrefs(prefs);
    }
  }

  Future<void> _open() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => NotificationsSettingsScreen(
          initialMatchPrefs: _match,
          initialNewsPrefs: _news,
          onSaveMatchPrefs: _saveMatch,
          onSaveNewsPrefs: _saveNews,
          onRequestPermission: widget.onRequestPermission,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Widget _summaryPill(IconData icon, String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: Golden.gold.withOpacity(0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Golden.goldDeep.withOpacity(0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 13, color: Golden.gold),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              '$label: $value',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Golden.goldLight,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // شاشة الإعدادات تبقى حية في الغلاف؛ عند عودة تبويبها للظهور
    // يُحدَّث الملخص من الخدمتين حتى يعكس أي تغيير من جرس الأخبار.
    if (TickerMode.of(context)) {
      if (widget.initialMatchPrefs == null) {
        _match = MatchNotificationsService.instance.prefs;
      }
      if (widget.initialNewsPrefs == null) {
        _news = FootballNewsService.instance.prefs;
      }
    }
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const ValueKey<String>('news-notifications-settings-tile'),
        borderRadius: BorderRadius.circular(20),
        onTap: () => unawaited(_open()),
        child: Ink(
          decoration: Golden.card(radius: 20),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Row(
              children: <Widget>[
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const RadialGradient(
                      colors: <Color>[Color(0xFF4A3512), Color(0xFF171006)],
                    ),
                    border: Border.all(
                      color: Golden.gold.withOpacity(0.75),
                      width: 1.2,
                    ),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: Golden.gold.withOpacity(0.24),
                        blurRadius: 16,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.notifications_active_rounded,
                    color: Color(0xFFFFD98A),
                    size: 23,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('إشعارات الأخبار', style: Golden.title(15)),
                      const SizedBox(height: 3),
                      Text(
                        'أخبار ومباريات أنديتك، بلا إغراق',
                        style: Golden.subtitle(11.5),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: <Widget>[
                          _summaryPill(
                            Icons.sports_soccer_rounded,
                            'المباريات',
                            _clubsSummary(
                              _match.teamKeys,
                              enabled: _match.enabled,
                            ),
                          ),
                          _summaryPill(
                            Icons.newspaper_rounded,
                            'الأخبار',
                            _clubsSummary(
                              _news.clubKeys,
                              enabled: _news.notificationsEnabled,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                const Icon(Icons.chevron_left_rounded, color: Golden.gold),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// صفحة إشعارات الأخبار والمباريات المضغوطة: بحث، مفتاحا تفعيل،
/// وتبويبا الأندية والبطولات.
class NotificationsSettingsScreen extends StatefulWidget {
  const NotificationsSettingsScreen({
    super.key,
    this.initialMatchPrefs,
    this.initialNewsPrefs,
    this.onSaveMatchPrefs,
    this.onSaveNewsPrefs,
    this.onRequestPermission,
  });

  final MatchNotificationPrefs? initialMatchPrefs;
  final FootballNewsPrefs? initialNewsPrefs;
  final MatchPrefsSaver? onSaveMatchPrefs;
  final NewsPrefsSaver? onSaveNewsPrefs;
  final Future<void> Function()? onRequestPermission;

  @override
  State<NotificationsSettingsScreen> createState() =>
      _NotificationsSettingsScreenState();
}

class _NotificationsSettingsScreenState
    extends State<NotificationsSettingsScreen> {
  late MatchNotificationPrefs _match =
      widget.initialMatchPrefs ?? MatchNotificationsService.instance.prefs;
  late FootballNewsPrefs _news =
      widget.initialNewsPrefs ?? FootballNewsService.instance.prefs;
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  /// 0 = الأندية، 1 = البطولات.
  int _tab = 0;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _saveMatch(MatchNotificationPrefs prefs) async {
    final previous = _match;
    setState(() => _match = prefs);
    try {
      final saver = widget.onSaveMatchPrefs;
      if (saver != null) {
        await saver(prefs);
      } else {
        await MatchNotificationsService.instance.savePrefs(prefs);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _match = previous);
        _showSaveError();
      }
    }
  }

  Future<void> _saveNews(FootballNewsPrefs prefs) async {
    final previous = _news;
    setState(() => _news = prefs);
    try {
      final saver = widget.onSaveNewsPrefs;
      if (saver != null) {
        await saver(prefs);
      } else {
        await FootballNewsService.instance.savePrefs(prefs);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _news = previous);
        _showSaveError();
      }
    }
  }

  void _showSaveError() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تعذّر حفظ الاختيار، حاول مرة أخرى')),
    );
  }

  Future<void> _requestPermission() async {
    final requester = widget.onRequestPermission;
    if (requester != null) {
      await requester();
    } else {
      await _requestNotificationPermission();
    }
  }

  Future<void> _toggleMatchEnabled(bool value) async {
    if (value) await _requestPermission();
    await _saveMatch(_match.copyWith(enabled: value));
  }

  Future<void> _toggleNewsEnabled(bool value) async {
    if (value) await _requestPermission();
    await _saveNews(_news.copyWith(notificationsEnabled: value));
  }

  void _toggleMatchClub(NotificationClub club, bool selected) {
    final teams = <String>{..._match.teamKeys};
    final leagues = <String>{..._match.leagueKeys};
    if (selected) {
      teams.add(club.key);
      // بطولة النادي الأساسي تُفعَّل معه حتى يصله إشعاره فعلاً.
      leagues.add(club.leagueKey);
    } else {
      teams.remove(club.key);
    }
    unawaited(
        _saveMatch(_match.copyWith(teamKeys: teams, leagueKeys: leagues)));
  }

  void _toggleNewsClub(NotificationClub club, bool selected) {
    final clubs = <String>{..._news.clubKeys};
    if (selected) {
      clubs.add(club.key);
    } else {
      clubs.remove(club.key);
    }
    unawaited(_saveNews(_news.copyWith(scope: 'clubs', clubKeys: clubs)));
  }

  void _toggleLeague(MatchLeague league, bool selected) {
    final leagues = <String>{..._match.leagueKeys};
    if (selected) {
      leagues.add(league.key);
    } else {
      // إلغاء كل البطولات اختيار صريح محفوظ كما هو.
      leagues.remove(league.key);
    }
    unawaited(_saveMatch(_match.copyWith(leagueKeys: leagues)));
  }

  String _leagueName(String leagueKey) {
    for (final league in matchNotificationLeagues) {
      if (league.key == leagueKey) return league.arabicName;
    }
    return '';
  }

  bool _clubMatches(NotificationClub club) => notificationClubMatchesSearch(
        club,
        _query,
        leagueName: _leagueName(club.leagueKey),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Golden.bg,
      body: GoldenBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: <Widget>[
              _header(context),
              const SizedBox(height: 14),
              _togglesCard(),
              const SizedBox(height: 12),
              _searchField(),
              const SizedBox(height: 12),
              _tabs(),
              const SizedBox(height: 14),
              if (_tab == 0) ..._clubsTab() else ..._leaguesTab(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Row(
      children: <Widget>[
        Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () => Navigator.of(context).pop(),
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Golden.gold.withOpacity(0.10),
                border: Border.all(color: Golden.goldDeep.withOpacity(0.55)),
              ),
              child: const Icon(
                Icons.chevron_right_rounded,
                color: Golden.goldLight,
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('إشعارات الأخبار', style: Golden.title(19)),
              const SizedBox(height: 2),
              Text(
                'اختر أنديتك وبطولاتك للمباريات والأخبار',
                style: Golden.subtitle(11.5),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _toggleRow({
    required Key key,
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return SwitchListTile(
      key: key,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14),
      secondary: Icon(icon, color: Golden.gold, size: 21),
      title: Text(title, style: Golden.title(14)),
      subtitle: Text(subtitle, style: Golden.subtitle(11)),
      value: value,
      activeColor: Golden.gold,
      onChanged: onChanged,
    );
  }

  Widget _togglesCard() {
    return Container(
      decoration: Golden.card(radius: 20),
      child: Column(
        children: <Widget>[
          _toggleRow(
            key: const ValueKey<String>('match-notifications-switch'),
            icon: Icons.sports_soccer_rounded,
            title: 'إشعارات المباريات',
            subtitle: 'بداية المباراة والهدف ونهاية الشوط والمباراة',
            value: _match.enabled,
            onChanged: (value) => unawaited(_toggleMatchEnabled(value)),
          ),
          Divider(
            height: 1,
            indent: 14,
            endIndent: 14,
            color: Golden.goldDeep.withOpacity(0.22),
          ),
          _toggleRow(
            key: const ValueKey<String>('news-notifications-switch'),
            icon: Icons.newspaper_rounded,
            title: 'إشعارات الأخبار',
            subtitle: 'أخبار أنديتك فور صدورها، بلا إغراق',
            value: _news.notificationsEnabled,
            onChanged: (value) => unawaited(_toggleNewsEnabled(value)),
          ),
        ],
      ),
    );
  }

  Widget _searchField() {
    return TextField(
      key: const ValueKey<String>('notifications-search-field'),
      controller: _searchController,
      onChanged: (value) => setState(() => _query = value),
      style: const TextStyle(color: Golden.text, fontSize: 13.5),
      decoration: InputDecoration(
        hintText: _tab == 0 ? 'ابحث عن نادٍ…' : 'ابحث عن بطولة…',
        hintStyle: Golden.subtitle(12.5),
        prefixIcon: const Icon(Icons.search_rounded, color: Golden.gold),
        suffixIcon: _query.isEmpty
            ? null
            : IconButton(
                icon: const Icon(Icons.close_rounded, color: Golden.muted),
                onPressed: () {
                  _searchController.clear();
                  setState(() => _query = '');
                },
              ),
        filled: true,
        fillColor: Colors.white.withOpacity(0.04),
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: Golden.goldDeep.withOpacity(0.45)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Golden.gold),
        ),
      ),
    );
  }

  Widget _tabs() {
    Widget tab(int index, IconData icon, String label) {
      final active = _tab == index;
      return Expanded(
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: ValueKey<String>('notifications-tab-$index'),
            borderRadius: BorderRadius.circular(999),
            onTap: () => setState(() => _tab = index),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 9),
              decoration: BoxDecoration(
                color: active
                    ? const Color(0xFF4A3512)
                    : Colors.white.withOpacity(0.03),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color:
                      active ? Golden.gold : Golden.goldDeep.withOpacity(0.4),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(
                    icon,
                    size: 16,
                    color: active ? Golden.goldLight : Golden.muted,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      color: active ? Golden.goldLight : Golden.muted,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      children: <Widget>[
        tab(0, Icons.shield_rounded, 'الأندية'),
        const SizedBox(width: 8),
        tab(1, Icons.emoji_events_rounded, 'البطولات'),
      ],
    );
  }

  /// زر صغير لكل غرض داخل سطر النادي: مباريات أو أخبار.
  Widget _purposePill({
    required Key key,
    required IconData icon,
    required String label,
    required bool selected,
    required bool enabled,
    required ValueChanged<bool> onChanged,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(999),
        onTap: enabled ? () => onChanged(!selected) : null,
        child: Opacity(
          opacity: enabled ? 1 : 0.38,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            decoration: BoxDecoration(
              color: selected
                  ? const Color(0xFF4A3512)
                  : Colors.white.withOpacity(0.03),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color:
                    selected ? Golden.gold : Golden.goldDeep.withOpacity(0.4),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  selected ? Icons.check_rounded : icon,
                  size: 13,
                  color: selected ? Golden.goldLight : Golden.muted,
                ),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: TextStyle(
                    color: selected ? Golden.goldLight : Golden.muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _clubRow(NotificationClub club) {
    final inMatch = _match.teamKeys.contains(club.key);
    final inNews = _news.clubKeys.contains(club.key);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  club.arabicName,
                  style: Golden.title(13.5),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 1),
                Text(
                  _leagueName(club.leagueKey),
                  style: Golden.subtitle(10.5),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _purposePill(
            key: ValueKey<String>('match-club-${club.key}'),
            icon: Icons.sports_soccer_rounded,
            label: 'مباريات',
            selected: inMatch,
            enabled: _match.enabled,
            onChanged: (value) => _toggleMatchClub(club, value),
          ),
          const SizedBox(width: 6),
          _purposePill(
            key: ValueKey<String>('news-club-${club.key}'),
            icon: Icons.newspaper_rounded,
            label: 'أخبار',
            selected: inNews,
            enabled: _news.notificationsEnabled,
            onChanged: (value) => _toggleNewsClub(club, value),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String title, String trailing) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: <Widget>[
          Expanded(child: Text(title, style: Golden.title(13.5))),
          Text(trailing, style: Golden.subtitle(11)),
        ],
      ),
    );
  }

  Widget _clubsCard(List<NotificationClub> clubs) {
    return Container(
      decoration: Golden.card(radius: 18),
      child: Column(
        children: <Widget>[
          for (var i = 0; i < clubs.length; i++) ...<Widget>[
            if (i > 0)
              Divider(
                height: 1,
                indent: 14,
                endIndent: 14,
                color: Golden.goldDeep.withOpacity(0.16),
              ),
            _clubRow(clubs[i]),
          ],
        ],
      ),
    );
  }

  List<Widget> _clubsTab() {
    final searching = _query.trim().isNotEmpty;
    if (searching) {
      final results = notificationClubs.where(_clubMatches).toList();
      return <Widget>[
        _sectionTitle('نتائج البحث', '${results.length} نادياً'),
        if (results.isEmpty)
          _emptyHint('لا نادٍ يطابق بحثك، جرّب اسماً آخر.')
        else
          _clubsCard(results),
      ];
    }

    final selectedKeys = <String>{..._match.teamKeys, ..._news.clubKeys};
    final selected = selectedNotificationClubs(selectedKeys);
    final widgets = <Widget>[
      _sectionTitle(
        'أنديتك',
        selected.isEmpty ? 'لا أندية مختارة' : '${selected.length} نادياً',
      ),
      if (selected.isEmpty)
        _emptyHint('فعّل «مباريات» أو «أخبار» لأي نادٍ بالأسفل لإضافته.')
      else
        _clubsCard(selected),
      const SizedBox(height: 18),
      _sectionTitle('كل الأندية حسب الدوري', 'ابحث أو افتح دورياً'),
    ];

    // بقية الأندية مجمعة حسب دورياتها ومطوية، فلا قائمة ضخمة مفتوحة.
    for (final league in matchNotificationLeagues) {
      final clubs = notificationClubs
          .where((club) =>
              club.leagueKey == league.key && !selectedKeys.contains(club.key))
          .toList();
      if (clubs.isEmpty) continue;
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Container(
            decoration: Golden.card(radius: 18),
            child: Theme(
              data: Theme.of(context).copyWith(
                dividerColor: Colors.transparent,
              ),
              child: ExpansionTile(
                key: ValueKey<String>('clubs-league-${league.key}'),
                tilePadding: const EdgeInsets.symmetric(horizontal: 14),
                childrenPadding: const EdgeInsets.only(bottom: 6),
                iconColor: Golden.gold,
                collapsedIconColor: Golden.muted,
                title: Text(league.arabicName, style: Golden.title(13.5)),
                subtitle: Text(
                  '${clubs.length} نادياً للإضافة',
                  style: Golden.subtitle(10.5),
                ),
                children: <Widget>[
                  for (var i = 0; i < clubs.length; i++) ...<Widget>[
                    if (i > 0)
                      Divider(
                        height: 1,
                        indent: 14,
                        endIndent: 14,
                        color: Golden.goldDeep.withOpacity(0.16),
                      ),
                    _clubRow(clubs[i]),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }
    return widgets;
  }

  List<Widget> _leaguesTab() {
    final leagues = matchNotificationLeagues
        .where((league) =>
            notificationLeagueMatchesSearch(league.arabicName, _query))
        .toList();
    return <Widget>[
      _sectionTitle(
        'بطولات إشعارات المباريات',
        '${_match.leagueKeys.length} مختارة',
      ),
      if (leagues.isEmpty)
        _emptyHint('لا بطولة تطابق بحثك، جرّب اسماً آخر.')
      else
        Container(
          decoration: Golden.card(radius: 18),
          child: Column(
            children: <Widget>[
              for (var i = 0; i < leagues.length; i++) ...<Widget>[
                if (i > 0)
                  Divider(
                    height: 1,
                    indent: 14,
                    endIndent: 14,
                    color: Golden.goldDeep.withOpacity(0.16),
                  ),
                _leagueRow(leagues[i]),
              ],
            ],
          ),
        ),
      const SizedBox(height: 10),
      Text(
        'إضافة نادٍ تفعّل بطولته معه تلقائياً، وتستطيع إلغاء أي '
        'بطولة من هنا متى شئت.',
        style: Golden.subtitle(11),
      ),
    ];
  }

  Widget _leagueRow(MatchLeague league) {
    final selected = _match.leagueKeys.contains(league.key);
    final clubCount = notificationClubs
        .where((club) =>
            club.leagueKey == league.key && _match.teamKeys.contains(club.key))
        .length;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.emoji_events_rounded,
            size: 18,
            color: selected ? Golden.gold : Golden.muted,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(league.arabicName, style: Golden.title(13.5)),
                if (clubCount > 0) ...<Widget>[
                  const SizedBox(height: 1),
                  Text(
                    clubCount == 1
                        ? 'نادي واحد من أنديتك فيها'
                        : '$clubCount من أنديتك فيها',
                    style: Golden.subtitle(10.5),
                  ),
                ],
              ],
            ),
          ),
          _purposePill(
            key: ValueKey<String>('match-league-${league.key}'),
            icon: Icons.add_rounded,
            label: selected ? 'مفعّلة' : 'تفعيل',
            selected: selected,
            enabled: _match.enabled,
            onChanged: (value) => _toggleLeague(league, value),
          ),
        ],
      ),
    );
  }

  Widget _emptyHint(String text) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      decoration: Golden.card(radius: 18),
      child: Text(text, style: Golden.subtitle(12)),
    );
  }
}
