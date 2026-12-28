import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/golden_design.dart';

/// Displays the exact Android ID returned by the same native method used by
/// OfflineLicenseService, so the owner can copy the licensed device ID.
class DeviceIdSettingsTile extends StatefulWidget {
  const DeviceIdSettingsTile({super.key, this.isTv = false});

  final bool isTv;

  @override
  State<DeviceIdSettingsTile> createState() => _DeviceIdSettingsTileState();
}

class _DeviceIdSettingsTileState extends State<DeviceIdSettingsTile> {
  static const MethodChannel _platform = MethodChannel('aramtv/platform');
  bool _loading = false;

  Future<void> _showDeviceId() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final rawId = await _platform.invokeMethod<String>('getDeviceId');
      final deviceId = rawId?.trim().toLowerCase() ?? '';
      if (!RegExp(r'^[0-9a-f]{8,64}$').hasMatch(deviceId)) {
        throw StateError('معرّف الجهاز غير متاح أو بصيغة غير صحيحة.');
      }
      if (!mounted) return;

      // The native lookup is complete. Stop the loading indicator before
      // opening the modal so the settings tile is not left animating behind it.
      setState(() => _loading = false);

      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: widget.isTv
              ? const Color(0xFF151A23)
              : const Color(0xFF17130B),
          title: const Text(
            'معرّف هذا الجهاز',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
          ),
          content: SelectableText(
            deviceId,
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
            style: const TextStyle(
              color: Color(0xFFFFD98A),
              fontSize: 19,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.4,
            ),
          ),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: deviceId));
                if (!dialogContext.mounted) return;
                Navigator.of(dialogContext).pop();
                ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                  const SnackBar(content: Text('تم نسخ معرّف الجهاز.')),
                );
              },
              icon: const Icon(Icons.copy_rounded),
              label: const Text('نسخ المعرّف'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('تعذّر قراءة معرّف الجهاز: $error')),
      );
    } finally {
      if (mounted && _loading) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isTv) {
      return ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        leading: const Icon(
          Icons.fingerprint_rounded,
          color: AppColors.accentPrimary,
          size: 27,
        ),
        title: const Text(
          'معرّف الجهاز',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w800,
          ),
        ),
        subtitle: const Text(
          'عرض ونسخ المعرّف المرتبط بتفعيل هذا الجهاز',
          style: TextStyle(color: AppColors.textMuted, height: 1.5),
        ),
        trailing: _loading
            ? const SizedBox(
                width: 19,
                height: 19,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(
                Icons.chevron_left_rounded,
                color: AppColors.textMuted,
              ),
        onTap: _loading ? null : _showDeviceId,
      );
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: _loading ? null : _showDeviceId,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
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
                  Icons.fingerprint_rounded,
                  color: Color(0xFFFFD98A),
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('معرّف الجهاز', style: Golden.title(14)),
                    const SizedBox(height: 3),
                    Text(
                      'عرض ونسخ المعرّف المرتبط بتفعيل هذا الجهاز',
                      style: Golden.subtitle(11.5),
                    ),
                  ],
                ),
              ),
              if (_loading)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                const Icon(Icons.chevron_left_rounded, color: Golden.gold),
            ],
          ),
        ),
      ),
    );
  }
}
