import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_theme.dart';
import '../../services/firebase_runtime.dart';

class AnnouncementsScreen extends StatefulWidget {
  const AnnouncementsScreen({super.key});

  @override
  State<AnnouncementsScreen> createState() => _AnnouncementsScreenState();
}

class _AnnouncementsScreenState extends State<AnnouncementsScreen> {
  bool? _matchAlertsEnabled;
  bool _savingMatchPreference = false;
  Timer? _expiryRefreshTimer;

  @override
  void initState() {
    super.initState();

    _expiryRefreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });

    FirebaseRuntime.matchAlertsEnabled().then((enabled) {
      if (mounted) setState(() => _matchAlertsEnabled = enabled);
    });
  }

  @override
  void dispose() {
    _expiryRefreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _setMatchAlerts(bool enabled) async {
    setState(() {
      _savingMatchPreference = true;
      _matchAlertsEnabled = enabled;
    });
    try {
      await FirebaseRuntime.setMatchAlertsEnabled(enabled);
      if (mounted && !FirebaseRuntime.isAvailable) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('سيُفعّل الاشتراك عند توفر خدمات Google والإنترنت.'),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _matchAlertsEnabled = !enabled);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تعذر تغيير الاشتراك الآن. حاول مرة أخرى لاحقًا.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _savingMatchPreference = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الإعلانات والتنبيهات')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            _matchAlertsCard(),
            const SizedBox(height: 14),
            const Text(
              'الإعلانات السابقة',
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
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
                    message: 'خدمة الإعلانات غير متاحة على هذا الجهاز. يمكنك متابعة استخدام القنوات المحفوظة محليًا.',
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
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final documents = snapshot.data?.docs.toList() ?? [];
                documents.removeWhere((doc) {
                  final data = doc.data();
                  final platform = data['targetPlatform']
                      ?.toString()
                      .toLowerCase();

                  final wrongPlatform =
                      platform != null &&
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
    );
  }

  Widget _matchAlertsCard() {
    return Card(
      color: AppColors.backgroundPanel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: AppColors.goldHairline.withOpacity(0.25)),
      ),
      child: SwitchListTile.adaptive(
        value: _matchAlertsEnabled ?? false,
        onChanged: _savingMatchPreference ? null : _setMatchAlerts,
        title: const Text('تنبيهات القنوات الناقلة للمباريات'),
        subtitle: const Text(
          'استقبال التنبيهات عند اشتراك الجهاز في خدمات الإشعارات.',
        ),
        secondary: const Icon(
          Icons.sports_soccer_rounded,
          color: AppColors.accentPrimary,
        ),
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

    return Card(
      color: AppColors.backgroundPanel,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: AppColors.goldHairline.withOpacity(0.25)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(_iconFor(kind), color: AppColors.accentPrimary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _labelFor(kind),
                    style: const TextStyle(
                      color: AppColors.accentGold,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  formattedDate,
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              title == null || title.isEmpty ? 'إعلان' : title,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (body != null && body.isNotEmpty) ...[
              const SizedBox(height: 7),
              Text(
                body,
                style: const TextStyle(color: AppColors.textMuted, height: 1.5),
              ),
            ],
            if (uri != null &&
                (uri.scheme == 'https' || uri.scheme == 'http') &&
                uri.host.isNotEmpty) ...[
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () =>
                      launchUrl(uri, mode: LaunchMode.externalApplication),
                  icon: const Icon(Icons.open_in_new_rounded, size: 17),
                  label: const Text('فتح الرابط'),
                ),
              ),
            ],
          ],
        ),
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
    return Card(
      color: AppColors.backgroundPanel,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: AppColors.accentPrimary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(color: AppColors.textMuted, height: 1.5),
              ),
            ),
          ],
        ),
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
