import 'dart:async';

import 'package:web_socket_channel/web_socket_channel.dart';

import 'pairing_models.dart';

/// يعمل هذا العميل على الهاتف: يتصل بخادم [TvPairingServer] عبر الشبكة
/// المحلية (لا حاجة لإنترنت)، سواء عبر مسح رمز QR المعروض على التلفاز أو
/// بإدخال عنوان IP وكود الاقتران يدوياً.
class PhonePairingClient {
  WebSocketChannel? _channel;
  final _stateController = StreamController<PairingConnectionState>.broadcast();
  final _syncController = StreamController<Map<String, dynamic>>.broadcast();

  Stream<PairingConnectionState> get connectionState => _stateController.stream;
  Stream<Map<String, dynamic>> get syncUpdates => _syncController.stream;

  Future<void> connect({
    required String ip,
    required int port,
    required String code,
  }) async {
    _stateController.add(PairingConnectionState.connecting);
    try {
      final channel = WebSocketChannel.connect(Uri.parse('ws://$ip:$port'));
      _channel = channel;

      channel.sink.add(
        RemoteCommand(
          type: RemoteCommandType.ping,
          payload: {'code': code},
        ).encode(),
      );

      channel.stream.listen(
        (raw) {
          if (raw is! String) return;
          final cmd = RemoteCommand.decode(raw);
          if (cmd.type == RemoteCommandType.ping) {
            final status = cmd.payload['status'];
            if (status == 'accepted') {
              _stateController.add(PairingConnectionState.connected);
            } else if (status == 'rejected') {
              _stateController.add(PairingConnectionState.rejected);
              disconnect();
            }
          } else if (cmd.type == RemoteCommandType.syncLibrary) {
            _syncController.add(cmd.payload);
          }
        },
        onError: (_) {
          _stateController.add(PairingConnectionState.error);
        },
        onDone: () {
          _stateController.add(PairingConnectionState.idle);
        },
      );
    } catch (_) {
      _stateController.add(PairingConnectionState.error);
    }
  }

  /// إرسال قناة لتُفتح فوراً على شاشة التلفاز بضغطة واحدة.
  void sendOpenChannel(String channelId, {Map<String, dynamic>? channel}) {
    _channel?.sink.add(
      RemoteCommand(
        type: RemoteCommandType.openChannel,
        payload: {
          'channelId': channelId,
          if (channel != null) 'channel': channel,
        },
      ).encode(),
    );
  }

  /// Sends the phone's channel library to the paired TV. The TV imports by
  /// upsert only, so existing TV channels are never cleared.
  void sendLibrarySync(Map<String, dynamic> library) {
    _channel?.sink.add(
      RemoteCommand(
        type: RemoteCommandType.syncLibrary,
        payload: {'library': library},
      ).encode(),
    );
  }

  void sendPlayPause() => _send(RemoteCommandType.playPause);
  void sendVolumeUp() => _send(RemoteCommandType.volumeUp);
  void sendVolumeDown() => _send(RemoteCommandType.volumeDown);
  void sendMute() => _send(RemoteCommandType.mute);

  void sendAspectChange(String aspect) => _channel?.sink.add(
    RemoteCommand(
      type: RemoteCommandType.changeAspect,
      payload: {'aspect': aspect},
    ).encode(),
  );

  void _send(RemoteCommandType type) {
    _channel?.sink.add(RemoteCommand(type: type).encode());
  }

  void disconnect() {
    _channel?.sink.close();
    _channel = null;
  }

  void dispose() {
    disconnect();
    _stateController.close();
    _syncController.close();
  }
}
