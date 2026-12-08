import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'pairing_models.dart';

/// يعمل هذا الخادم على جهاز التلفاز فقط: يفتح منفذ WebSocket محلياً على
/// شبكة المنزل (لا يمر عبر الإنترنت ولا أي خادم سحابي خارجي)، ويولّد كود
/// اقتران من 6 أرقام صالحاً لمدة محدودة، ويقبل اتصال هاتف واحد أو أكثر بعد
/// التحقق من الكود.
class TvPairingServer {
  TvPairingServer({required this.tvDisplayName});

  final String tvDisplayName;

  HttpServer? _server;
  String? _activeCode;
  Timer? _codeExpiryTimer;

  final _connectedPhones = <WebSocketChannel>{};
  final _commandsController = StreamController<RemoteCommand>.broadcast();

  /// أوامر واردة من أي هاتف مقترن (يُستهلك هذا الـ Stream من شاشة مشغّل
  /// التلفاز لتطبيق الأمر فوراً: تغيير قناة، صوت، إلخ).
  Stream<RemoteCommand> get incomingCommands => _commandsController.stream;

  int get connectedCount => _connectedPhones.length;

  Future<({String ip, int port, String code})> start({int port = 41820}) async {
    final ip = await _localIpAddress();
    _activeCode = _generateCode();
    _scheduleCodeExpiry(const Duration(minutes: 5));

    final handler = webSocketHandler((WebSocketChannel channel, _) {
      bool authenticated = false;

      channel.stream.listen((raw) {
        if (raw is! String) return;
        if (!authenticated) {
          final map = RemoteCommand.decode(raw);
          final suppliedCode = map.payload['code'] as String?;
          if (suppliedCode == _activeCode) {
            authenticated = true;
            _connectedPhones.add(channel);
            channel.sink.add(RemoteCommand(
              type: RemoteCommandType.ping,
              payload: {'status': 'accepted'},
            ).encode());
          } else {
            channel.sink.add(RemoteCommand(
              type: RemoteCommandType.ping,
              payload: {'status': 'rejected'},
            ).encode());
            channel.sink.close();
          }
          return;
        }
        _commandsController.add(RemoteCommand.decode(raw));
      }, onDone: () {
        _connectedPhones.remove(channel);
      });
    });

    _server = await shelf_io.serve(handler, InternetAddress.anyIPv4, port);
    return (ip: ip, port: port, code: _activeCode!);
  }

  /// يُرسل حالة المزامنة (قائمة القنوات الحالية، القناة النشطة...) إلى كل
  /// الهواتف المتصلة — يُستدعى عند أي تغيير في المكتبة أو عند تغيير القناة.
  void broadcastToPhones(Map<String, dynamic> payload) {
    final message = RemoteCommand(
      type: RemoteCommandType.syncLibrary,
      payload: payload,
    ).encode();
    for (final c in _connectedPhones) {
      c.sink.add(message);
    }
  }

  Future<void> stop() async {
    _codeExpiryTimer?.cancel();
    for (final c in _connectedPhones) {
      await c.sink.close();
    }
    _connectedPhones.clear();
    await _server?.close(force: true);
    await _commandsController.close();
  }

  void _scheduleCodeExpiry(Duration ttl) {
    _codeExpiryTimer?.cancel();
    _codeExpiryTimer = Timer(ttl, () {
      _activeCode = _generateCode();
      _scheduleCodeExpiry(ttl);
    });
  }

  String get activeCode => _activeCode ?? '------';

  String _generateCode() {
    final rand = Random.secure();
    return List.generate(6, (_) => rand.nextInt(10)).join();
  }

  Future<String> _localIpAddress() async {
    for (final interface in await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
    )) {
      for (final addr in interface.addresses) {
        if (!addr.isLoopback) return addr.address;
      }
    }
    return '127.0.0.1';
  }
}
