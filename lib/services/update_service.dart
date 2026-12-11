import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

/// Checks the latest public GitHub Release, verifies its APK checksum, and
/// asks Android's PackageInstaller to apply the update. Android remains in
/// control and may require the user to confirm installation.
class UpdateBootstrap extends StatefulWidget {
  const UpdateBootstrap({super.key, required this.child});

  final Widget child;

  @override
  State<UpdateBootstrap> createState() => _UpdateBootstrapState();
}

class _UpdateBootstrapState extends State<UpdateBootstrap>
    with WidgetsBindingObserver {
  final AppUpdateService _service = AppUpdateService();
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkForUpdate());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_checkForUpdate());
    }
  }

  Future<void> _checkForUpdate() async {
    if (!mounted || _checking) return;
    _checking = true;
    try {
      await _service.checkAndInstall(context);
    } catch (error, stackTrace) {
      debugPrint('ARAM_TV_UPDATE_ERROR: $error');
      debugPrintStack(stackTrace: stackTrace);
    } finally {
      _checking = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class AppUpdateService {
  static const MethodChannel _platform = MethodChannel('aramtv/updater');
  static const String _releaseApi =
      'https://api.github.com/repos/k69437254-creator/Aram-Tv/releases/latest';
  static const String _apkAssetName = 'aram-tv-release.apk';
  static const String _checksumAssetName = 'aram-tv-release.apk.sha256';
  static const Duration _requestTimeout = Duration(seconds: 20);
  static const Duration _downloadTimeout = Duration(minutes: 5);
  static const int _maxApkBytes = 300 * 1024 * 1024;

  // Avoid repeatedly opening the same settings screen or reinstalling the same
  // release during one app session. A new process checks again if installation
  // was cancelled or failed.
  bool _installPermissionPrompted = false;
  int? _attemptedBuildCode;

  Future<void> checkAndInstall(BuildContext context) async {
    if (!Platform.isAndroid) return;

    final release = await _fetchLatestRelease();
    if (release == null || !context.mounted) return;

    final tag = release['tag_name'];
    if (tag is! String) return;
    final latestBuild = _buildCodeFromTag(tag);
    if (latestBuild == null) {
      debugPrint('ARAM_TV_UPDATE: ignoring release with invalid tag: $tag');
      return;
    }

    final packageInfo = await PackageInfo.fromPlatform();
    final installedBuild = int.tryParse(packageInfo.buildNumber) ?? 0;
    if (latestBuild <= installedBuild || latestBuild == _attemptedBuildCode) {
      return;
    }

    final canInstall =
        await _platform.invokeMethod<bool>('canInstallApks') ?? false;
    if (!context.mounted) return;

    if (!canInstall) {
      if (_installPermissionPrompted) return;
      _installPermissionPrompted = true;
      final openSettings = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('تفعيل التحديث التلقائي'),
          content: const Text(
            'المطور قام بتحديث التطبيق، لاستخدام أحدث اصدار يرجى السماح بأذونات التثبيت لغرض تثبيت التحديث',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('لاحقاً'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('فتح الإعدادات'),
            ),
          ],
        ),
      );
      if (openSettings == true && context.mounted) {
        await _platform.invokeMethod<bool>('openInstallSettings');
      }
      return;
    }

    final apkUrl = _assetUrl(release, _apkAssetName);
    final checksumUrl = _assetUrl(release, _checksumAssetName);
    if (apkUrl == null || checksumUrl == null) {
      debugPrint('ARAM_TV_UPDATE: release is missing APK or SHA-256 asset.');
      return;
    }

    final releaseName = release['name'] is String
        ? release['name'] as String
        : tag;
    _attemptedBuildCode = latestBuild;

    try {
      _showUpdateNotice(
        context,
        title: 'بدأ تحديث Aram TV',
        message: 'يجري تنزيل التحديث في الخلفية. راقب شريط الإشعارات لمعرفة نسبة التقدم.',
        isError: false,
      );
      await _notifyPlatform('startDownloadNotification', <String, Object?>{
        'releaseName': releaseName,
      });

      final apk = await _downloadAndVerify(apkUrl, checksumUrl, latestBuild);
      await _notifyPlatform('finishDownloadNotification', <String, Object?>{
        'state': 'ready',
      });
      if (!context.mounted) return;

      final installResult = await _platform.invokeMethod<String>(
      final installResult = await _platform.invokeMethod<String>(
        'installApk',
        <String, Object>{'path': apk.path},
      );
      debugPrint('ARAM_TV_UPDATE: installer result: $installResult');

      if (installResult == 'permission_required' && context.mounted) {
        _attemptedBuildCode = null;
        _installPermissionPrompted = false;
        await _platform.invokeMethod<bool>('openInstallSettings');
      }
    } catch (error, stackTrace) {
      debugPrint('ARAM_TV_UPDATE_ERROR: $error');
      debugPrintStack(stackTrace: stackTrace);
      await _notifyPlatform('finishDownloadNotification', <String, Object?>{
        'state': 'failed',
      });
      if (context.mounted) {
        _showUpdateNotice(
          context,
          title: 'تعذّر إكمال التحديث',
          message: 'تحقق من اتصال الإنترنت، وسيحاول التطبيق اكتشاف التحديث مجدداً لاحقاً.',
          isError: true,
        );
      }
    }
  }

  Future<void> _notifyPlatform(
    String method, [
    Map<String, Object?>? arguments,
  ]) async {
    try {
      await _platform.invokeMethod<void>(method, arguments);
    } catch (error) {
      // Notification permission/service failures must not cancel the verified updater.
      debugPrint('ARAM_TV_UPDATE_NOTIFICATION_ERROR ($method): $error');
    }
  }

  void _showUpdateNotice(
    BuildContext context, {
    required String title,
    required String message,
    required bool isError,
  }) {
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 6),
        margin: const EdgeInsets.fromLTRB(14, 0, 14, 16),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        backgroundColor: const Color(0xFF111722),
        elevation: 12,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: (isError ? Colors.redAccent : const Color(0xFF2FD3C7))
                .withOpacity(0.45),
          ),
        ),
        content: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: (isError ? Colors.redAccent : const Color(0xFF2FD3C7))
                    .withOpacity(0.13),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(
                isError ? Icons.error_outline_rounded : Icons.downloading_rounded,
                color: isError ? Colors.redAccent : const Color(0xFF2FD3C7),
                size: 23,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    message,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                      height: 1.5,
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

  Future<Map<String, dynamic>?> _fetchLatestRelease() async {
    final client = HttpClient()..connectionTimeout = _requestTimeout;
    try {
      final request = await client.getUrl(Uri.parse(_releaseApi)).timeout(
            _requestTimeout,
          );
      request.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      request.headers.set(HttpHeaders.userAgentHeader, 'AramTV-Updater');
      final response = await request.close().timeout(_requestTimeout);
      if (response.statusCode != HttpStatus.ok) {
        debugPrint('ARAM_TV_UPDATE: GitHub API HTTP ${response.statusCode}');
        return null;
      }
      final body = await utf8.decoder.bind(response).join().timeout(
            _requestTimeout,
          );
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } finally {
      client.close(force: true);
    }
  }

  int? _buildCodeFromTag(String tag) {
    final separator = tag.lastIndexOf('+');
    if (separator < 0 || separator == tag.length - 1) return null;
    final buildText = tag.substring(separator + 1);
    if (!RegExp(r'^\d+$').hasMatch(buildText)) return null;
    return int.tryParse(buildText);
  }

  String? _assetUrl(Map<String, dynamic> release, String assetName) {
    final assets = release['assets'];
    if (assets is! List) return null;
    for (final item in assets) {
      if (item is! Map<String, dynamic>) continue;
      if (item['name'] != assetName) continue;
      final value = item['browser_download_url'];
      if (value is! String) return null;
      final uri = Uri.tryParse(value);
      if (uri == null || uri.scheme != 'https' || uri.host != 'github.com') {
        debugPrint('ARAM_TV_UPDATE: rejected non-GitHub HTTPS asset URL.');
        return null;
      }
      return value;
    }
    return null;
  }

  Future<File> _downloadAndVerify(
    String apkUrl,
    String checksumUrl,
    int buildCode,
  ) async {
    final dir = await getTemporaryDirectory();
    final apk = File('${dir.path}/aram-tv-update-$buildCode.apk');
    if (await apk.exists()) await apk.delete();

    await _downloadToFile(apkUrl, apk);
    await _notifyPlatform('updateDownloadNotification', <String, Object?>{
      'percent': 100,
      'receivedBytes': 0,
      'totalBytes': 0,
      'message': 'اكتمل التنزيل، يجري التحقق من سلامة الملف…',
    });
    final checksumText = await _downloadText(checksumUrl);
    final match = RegExp(r'\b[a-fA-F0-9]{64}\b').firstMatch(checksumText);
    if (match == null) {
      await apk.delete().catchError((_) => apk);
      throw const FormatException('Missing SHA-256 checksum for update APK.');
    }

    final actualDigest = await sha256.bind(apk.openRead()).first;
    if (actualDigest.toString().toLowerCase() != match.group(0)!.toLowerCase()) {
      await apk.delete().catchError((_) => apk);
      throw const FormatException('Update APK SHA-256 checksum mismatch.');
    }

    return apk;
  }

  Future<void> _downloadToFile(String url, File destination) async {
    final client = HttpClient()..connectionTimeout = _requestTimeout;
    try {
      final request = await client.getUrl(Uri.parse(url)).timeout(_requestTimeout);
      request.headers.set(HttpHeaders.userAgentHeader, 'AramTV-Updater');
      final response = await request.close().timeout(_requestTimeout);
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('APK download HTTP ${response.statusCode}', uri: Uri.parse(url));
      }
      if (response.contentLength > _maxApkBytes) {
        throw const FormatException('Update APK exceeds the allowed size.');
      }

      var received = 0;
      var lastNotificationTick = -2;
      final totalBytes = response.contentLength;
      final sink = destination.openWrite();
      try {
        await for (final chunk in response.timeout(_downloadTimeout)) {
          received += chunk.length;
          if (received > _maxApkBytes) {
            throw const FormatException('Update APK exceeds the allowed size.');
          }
          sink.add(chunk);

          if (totalBytes > 0) {
            final percent = ((received * 100) ~/ totalBytes).clamp(0, 100).toInt();
            if (percent != lastNotificationTick) {
              lastNotificationTick = percent;
              await _notifyPlatform('updateDownloadNotification', <String, Object?>{
                'percent': percent,
                'receivedBytes': received,
                'totalBytes': totalBytes,
              });
            }
          } else {
            final megabyteTick = received ~/ (1024 * 1024);
            if (megabyteTick != lastNotificationTick) {
              lastNotificationTick = megabyteTick;
              await _notifyPlatform('updateDownloadNotification', <String, Object?>{
                'percent': -1,
                'receivedBytes': received,
                'totalBytes': 0,
              });
            }
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (received == 0) throw const FormatException('Downloaded APK is empty.');
    } catch (_) {
      if (await destination.exists()) {
        await destination.delete().catchError((_) => destination);
      }
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  Future<String> _downloadText(String url) async {
    final client = HttpClient()..connectionTimeout = _requestTimeout;
    try {
      final request = await client.getUrl(Uri.parse(url)).timeout(_requestTimeout);
      request.headers.set(HttpHeaders.userAgentHeader, 'AramTV-Updater');
      final response = await request.close().timeout(_requestTimeout);
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('Checksum download HTTP ${response.statusCode}', uri: Uri.parse(url));
      }
      return await utf8.decoder.bind(response).join().timeout(_requestTimeout);
    } finally {
      client.close(force: true);
    }
  }
}
