import 'dart:convert';

/// أنواع الأوامر التي يرسلها الهاتف (كريموت كنترول) إلى جلسة التلفاز.
enum RemoteCommandType {
  openChannel,
  playPause,
  volumeUp,
  volumeDown,
  mute,
  changeAspect,
  selectAudioTrack,
  toggleSubtitles,
  syncLibrary,
  ping,
}

class RemoteCommand {
  RemoteCommand({required this.type, this.payload = const {}});

  final RemoteCommandType type;
  final Map<String, dynamic> payload;

  Map<String, dynamic> toJson() => {
        'type': type.name,
        'payload': payload,
      };

  String encode() => jsonEncode(toJson());

  static RemoteCommand decode(String raw) {
    final map = jsonDecode(raw) as Map<String, dynamic>;
    final type = RemoteCommandType.values.firstWhere(
      (e) => e.name == map['type'],
      orElse: () => RemoteCommandType.ping,
    );
    return RemoteCommand(
      type: type,
      payload: Map<String, dynamic>.from(map['payload'] as Map? ?? {}),
    );
  }
}

/// حمولة رمز QR المعروضة على شاشة التلفاز لإقران الهاتف تلقائياً.
class PairingQrPayload {
  PairingQrPayload({
    required this.ip,
    required this.port,
    required this.code,
    required this.tvName,
  });

  final String ip;
  final int port;
  final String code;
  final String tvName;

  String encode() => jsonEncode({
        'v': 1,
        'ip': ip,
        'port': port,
        'code': code,
        'name': tvName,
      });

  static PairingQrPayload? tryDecode(String raw) {
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return PairingQrPayload(
        ip: map['ip'] as String,
        port: map['port'] as int,
        code: map['code'] as String,
        tvName: map['name'] as String? ?? 'تلفاز Aram Tv',
      );
    } catch (_) {
      return null;
    }
  }
}

enum PairingConnectionState { idle, connecting, connected, rejected, error }
