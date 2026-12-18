import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Oscar TV is exposed as a separate live-broadcast destination', () {
    final hub = File('lib/presentation/broadcast/live_broadcast_screen.dart')
        .readAsStringSync();
    expect(hub, contains("import 'oscar_tv_screen.dart';"));
    expect(hub, contains('_BroadcastDestination.oscarTv'));
    expect(hub, contains("title: 'قنوات أوسكار'"));
    expect(hub, contains('OscarTvScreen(isTv: widget.isTv)'));
  });

  test('Oscar TV uses a native provider bridge and Aram shared player', () {
    final service = File('lib/services/live/oscar_tv_service.dart')
        .readAsStringSync();
    final screen = File('lib/presentation/broadcast/oscar_tv_screen.dart')
        .readAsStringSync();
    final activity = File(
      'android/app/src/main/kotlin/com/aramtv/app/MainActivity.kt',
    ).readAsStringSync();
    final bridge = File(
      'android/app/src/main/kotlin/com/aramtv/app/OscarLiveBridge.kt',
    ).readAsStringSync();

    expect(service, contains("MethodChannel('aramtv/oscar')"));
    expect(service, contains("'fetchChannels'"));
    expect(service, contains("'resolveChannel'"));
    expect(screen, contains('playLiveSourceStream('));
    expect(screen, contains("sourceKey: 'oscar_tv'"));
    expect(activity, contains('OscarLiveBridge(applicationContext)'));
    expect(activity, contains('aramtv/oscar'));
    expect(bridge, contains('/api/channels/'));
    expect(bridge, contains('/api/channels/show.php'));
    expect(bridge, contains('/api/v3/resolve.php'));
    expect(bridge, contains('AES/GCM/NoPadding'));
    expect(bridge, contains('SHA256withECDSA'));
  });
}
