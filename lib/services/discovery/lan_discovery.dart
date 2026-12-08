import 'dart:async';
import 'package:multicast_dns/multicast_dns.dart';
import '../../core/utils/constants.dart';

class DiscoveredTv {
  DiscoveredTv({required this.name, required this.ip, required this.port});
  final String name;
  final String ip;
  final int port;
}

/// بديل "بدون أي إدخال يدوي": يبث التلفاز نفسه عبر mDNS على الشبكة
/// المحلية، ويبحث الهاتف عنه تلقائياً ليعرضه في قائمة "الاكتشاف التلقائي".
class LanDiscoveryService {
  final MDnsClient _client = MDnsClient();

  Future<List<DiscoveredTv>> discoverTvs({
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final results = <DiscoveredTv>[];
    await _client.start();
    try {
      await for (final ptr in _client
          .lookup<PtrResourceRecord>(
            ResourceRecordQuery.serverPointer(AppConstants.mdnsServiceType),
          )
          .timeout(timeout, onTimeout: (sink) => sink.close())) {
        await for (final srv in _client
            .lookup<SrvResourceRecord>(
              ResourceRecordQuery.service(ptr.domainName),
            )
            .timeout(const Duration(seconds: 2), onTimeout: (sink) => sink.close())) {
          await for (final ip in _client
              .lookup<IPAddressResourceRecord>(
                ResourceRecordQuery.addressIPv4(srv.target),
              )
              .timeout(const Duration(seconds: 2), onTimeout: (sink) => sink.close())) {
            results.add(DiscoveredTv(
              name: ptr.domainName,
              ip: ip.address.address,
              port: srv.port,
            ));
          }
        }
      }
    } finally {
      _client.stop();
    }
    return results;
  }
}
