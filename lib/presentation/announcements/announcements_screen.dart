import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/golden_design.dart';
import '../../services/firebase_runtime.dart';

class AnnouncementsScreen extends StatefulWidget {
  const AnnouncementsScreen({super.key, this.isActive = true});

  /// False while another shell tab is showing: the expiry-refresh timer
  /// is stopped so a hidden announcements tab does no periodic rebuilds.
  final bool isActive;

  @override
  State<AnnouncementsScreen> createState() => _AnnouncementsScreenState();
}

class _AnnouncementsScreenState extends State<AnnouncementsScreen> {
  Timer? _expiryRefreshTimer;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) _startExpiryTimer();
  }

  void _startExpiryTimer() {
    _expiryRefreshTimer?.cancel();
    _expiryRefreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && widget.isActive) setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant AnnouncementsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive == widget.isActive) return;
    if (widget.isActive) {
      // Refresh once on return (expiry may have passed while hidden),
      // then resume the periodic check.
      setState(() {});
      _startExpiryTimer();
    } else {
      _expiryRefreshTimer?.cancel();
      _expiryRefreshTimer = null;
    }
  }

  @override
  void dispose() {
    _expiryRefreshTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Golden.bg,
      body: GoldenBackground(
        child: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 110),
            children: [
              const GoldenHeader(
                icon: Icons.campaign_rounded,
                title: 'الإعلانات والتنبيهات',
                subtitle: 'آخر أخبار آرام وتنبيهات القنوات الناقلة',
              ),
              const SizedBox(height: 18),
              _matchAlertsCard(),
              const SizedBox(height: 18),
              const GoldenSectionTitle('الإعلانات السابقة'),
              const SizedBox(height: 12),
              StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: FirebaseRuntime.isAvailable
                    ? FirebaseFirestore.instance
                        .collection('announcements')
                        .where('isPublished', isEqualTo: true)
                        .snapshots()
                    : null,
                builder: (context, snapshot) {
                  if (!FirebaseRuntime.isAvailable) {
                    return const _InfoPanel(
                      icon: Icons.cloud_off_rounded,
                      message:
                          'خدمة الإعلانات غير متاحة على هذا الجهاز. يمكنك متابعة استخدام القنوات المحفوظة محليًا.',
                    );
                  }
                  if (snapshot.hasError) {
                    return const _InfoPanel(
                      icon: Icons.wifi_off_rounded,
                      message:
                          'تعذر تحميل الإعلانات. تحقق من الاتصال وحاول مرة أخرى.',
                    );
                  }
                  if (snapshot.connectionState == ConnectionState.waiting &&
                      !snapshot.hasData) {
                    return const Padding(
                      padding: EdgeInsets.all(28),
                      child: Center(
                          child: CircularProgressIndicator(color: Golden.gold)),
                    );
                  }
                  final documents = snapshot.data?.docs.toList() ?? [];
                  documents.removeWhere((doc) {
                    final data = doc.data();
                    final platform =
                        data['targetPlatform']?.toString().toLowerCase();

                    final wrongPlatform = platform != null &&
                        platform.isNotEmpty &&
                        platform != 'all' &&
                        platform != 'any' &&
                        platform != 'android';

                    if (wrongPlatform) return true;

                    final value = data['expiresAt'];
                    DateTime? expiry;

                    if (value is Timestamp) {
                      expiry = value.toDate();
                    } else if (value is DateTime) {
                      expiry = value;
                    } else if (value is String) {
                      expiry = DateTime.tryParse(value);
                    }

                    return expiry != null && !expiry.isAfter(DateTime.now());
                  });
                  documents.sort(
                    (a, b) => _dateFor(b.data()).compareTo(_dateFor(a.data())),
                  );
                  if (documents.isEmpty) {
                    return const _InfoPanel(
                      icon: Icons.campaign_outlined,
                      message: 'لا توجد إعلانات منشورة حاليًا.',
                    );
                  }
                  return Column(
                    children: [
                      for (final doc in documents)
                        _AnnouncementCard(data: doc.data()),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _matchAlertsCard() {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: Golden.card(radius: 20),
      child: Row(
        children: [
          Container(
            width: 50,
            height: 50,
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
                BoxShadow(color: Golden.gold.withOpacity(0.24), blurRadius: 16),
              ],
            ),
            child: const Icon(
              Icons.sports_soccer_rounded,
              color: Color(0xFFFFD98A),
              size: 26,
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'تنبيهات القنوات الناقلة للمباريات',
                  style: Golden.title(14.5),
                ),
                const SizedBox(height: 4),
                Text(
                  'مفعّلة تلقائيًا. يجب السماح بإشعارات التطبيق من إعدادات أندرويد لاستلام التنبيهات.',
                  style: Golden.subtitle(11.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          const Icon(
            Icons.check_circle_rounded,
            color: Golden.gold,
            size: 26,
          ),
        ],
      ),
    );
  }
}

class _AnnouncementCard extends StatelessWidget {
  const _AnnouncementCard({required this.data});

  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final title = data['title']?.toString().trim();
    final body = data['body']?.toString().trim();
    final kind = data['type']?.toString() ?? 'general';
    final urlText = data['actionUrl']?.toString();
    final uri = urlText == null ? null : Uri.tryParse(urlText);
    final date = _dateFor(data);
    final formattedDate = date.year <= 1970
        ? 'التاريخ غير محدد'
        : DateFormat('yyyy/MM/dd  HH:mm').format(date.toLocal());

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: Golden.card(radius: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const RadialGradient(
                    colors: <Color>[Color(0xFF4A3512), Color(0xFF171006)],
                  ),
                  border: Border.all(color: Golden.gold.withOpacity(0.7)),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Golden.gold.withOpacity(0.22),
                      blurRadius: 14,
                    ),
                  ],
                ),
                child: Icon(
                  _iconFor(kind),
                  color: const Color(0xFFFFD98A),
                  size: 19,
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: Golden.gold.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Golden.goldDeep.withOpacity(0.5),
                  ),
                ),
                child: Text(
                  _labelFor(kind),
                  style: const TextStyle(
                    color: Golden.goldLight,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const Spacer(),
              Text(
                formattedDate,
                style: const TextStyle(color: Golden.faint, fontSize: 11),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            title == null || title.isEmpty ? 'إعلان' : title,
            style: Golden.title(16.5),
          ),
          if (body != null && body.isNotEmpty) ...[
            const SizedBox(height: 7),
            Text(body, style: Golden.subtitle(12.5)),
          ],
          if (uri != null &&
              (uri.scheme == 'https' || uri.scheme == 'http') &&
              uri.host.isNotEmpty) ...[
            const SizedBox(height: 13),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () =>
                    launchUrl(uri, mode: LaunchMode.externalApplication),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    gradient: Golden.goldGradient,
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: Golden.gold.withOpacity(0.32),
                        blurRadius: 16,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        Icons.open_in_new_rounded,
                        size: 16,
                        color: Color(0xFF2A1C05),
                      ),
                      SizedBox(width: 7),
                      Text(
                        'فتح الرابط',
                        style: TextStyle(
                          color: Color(0xFF2A1C05),
                          fontWeight: FontWeight.w900,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static IconData _iconFor(String type) {
    switch (type.toLowerCase()) {
      case 'update':
      case 'app_update':
        return Icons.system_update_alt_rounded;
      case 'feature':
      case 'new_feature':
        return Icons.auto_awesome_rounded;
      case 'maintenance':
      case 'alert':
        return Icons.warning_amber_rounded;
      case 'match':
      case 'sports':
        return Icons.sports_soccer_rounded;
      default:
        return Icons.campaign_rounded;
    }
  }

  static String _labelFor(String type) {
    switch (type.toLowerCase()) {
      case 'update':
      case 'app_update':
        return 'تحديث التطبيق';
      case 'feature':
      case 'new_feature':
        return 'ميزة جديدة';
      case 'maintenance':
        return 'صيانة';
      case 'alert':
        return 'تنبيه';
      case 'match':
      case 'sports':
        return 'المباريات والقنوات';
      case 'ad':
        return 'إعلان';
      default:
        return 'عام';
    }
  }
}

class _InfoPanel extends StatelessWidget {
  const _InfoPanel({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: Golden.card(radius: 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const RadialGradient(
                colors: <Color>[Color(0xFF4A3512), Color(0xFF171006)],
              ),
              border: Border.all(color: Golden.gold.withOpacity(0.7)),
            ),
            child: Icon(icon, color: const Color(0xFFFFD98A), size: 21),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(message, style: Golden.subtitle(12.5))),
        ],
      ),
    );
  }
}

DateTime _dateFor(Map<String, dynamic> data) {
  final published = data['publishedAt'];
  final created = data['createdAt'];
  final value = published ?? created;
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String)
    return DateTime.tryParse(value) ?? DateTime.fromMillisecondsSinceEpoch(0);
  return DateTime.fromMillisecondsSinceEpoch(0);
}
