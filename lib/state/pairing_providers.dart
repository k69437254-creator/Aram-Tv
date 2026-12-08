import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/pairing/phone_pairing_client.dart';
import '../services/pairing/pairing_models.dart';
import '../services/pairing/tv_pairing_server.dart';

/// جانب التلفاز: خادم الاقتران الحي طوال عمل تطبيق التلفاز.
final tvPairingServerProvider = Provider<TvPairingServer>((ref) {
  final server = TvPairingServer(tvDisplayName: 'تلفاز Aram Tv');
  ref.onDispose(server.stop);
  return server;
});

final tvConnectedPhonesCountProvider = StateProvider<int>((ref) => 0);

/// جانب الهاتف: عميل الاتصال بالتلفاز.
final phonePairingClientProvider = Provider<PhonePairingClient>((ref) {
  final client = PhonePairingClient();
  ref.onDispose(client.dispose);
  return client;
});

final pairingConnectionStateProvider =
    StateProvider<PairingConnectionState>((ref) => PairingConnectionState.idle);

/// آخر تلفاز مقترن بنجاح (لإعادة الاتصال السريع دون إعادة المسح).
class LastPairedTv {
  const LastPairedTv({required this.ip, required this.port, required this.name});
  final String ip;
  final int port;
  final String name;
}

final lastPairedTvProvider = StateProvider<LastPairedTv?>((ref) => null);
