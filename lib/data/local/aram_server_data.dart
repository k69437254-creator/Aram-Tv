import '../models/models.dart';

/// مصادر قائمة "قنوات آرام" المستقلة عن قائمة قنوات الإنترنت العامة.
class AramServerData {
  AramServerData._();

  static const String transponderId = 'tp_aram_servers';

  static List<Channel> get channels => <Channel>[
        Channel(
          id: 'aram_server_1',
          name: 'سيرفر 1',
          transponderId: transponderId,
          category: ChannelCategory.sports,
          streamUrl: 'https://sup14.superdatacenter.cfd/pages/icuivkubhdar/index.html',
          sortOrder: 700,
        ),
        Channel(
          id: 'aram_server_2',
          name: 'سيرفر 2',
          transponderId: transponderId,
          category: ChannelCategory.sports,
          streamUrl: 'https://aid6.aidatanet.cfd/pages/kuqrbcxhqvzz/index.html',
          sortOrder: 701,
        ),
        Channel(
          id: 'aram_server_3',
          name: 'سيرفر 3',
          transponderId: transponderId,
          category: ChannelCategory.sports,
          streamUrl: 'https://lum16.lumaflare.shop/pages/zwkiosltonnb/index.html',
          sortOrder: 702,
        ),
        Channel(
          id: 'aram_server_4',
          name: 'سيرفر 4',
          transponderId: transponderId,
          category: ChannelCategory.sports,
          streamUrl: 'https://cen14.centerspeednet.cfd/pages/aipzwxtcwbch/index.html',
          sortOrder: 703,
        ),
        Channel(
          id: 'aram_server_5',
          name: 'سيرفر 5',
          transponderId: transponderId,
          category: ChannelCategory.sports,
          streamUrl: 'https://rap7.rapidbackend.shop/pages/diiqytuezser/index.html',
          sortOrder: 704,
        ),
        Channel(
          id: 'aram_server_6',
          name: 'سيرفر 6',
          transponderId: transponderId,
          category: ChannelCategory.sports,
          streamUrl: 'https://kiv20.kivokoru.shop/pages/xzqktcpkuwkw/index.html',
          sortOrder: 705,
        ),
        Channel(
          id: 'aram_server_7',
          name: 'سيرفر 7',
          transponderId: transponderId,
          category: ChannelCategory.sports,
          streamUrl: 'https://cen14.centerspeednet.cfd/pages/bymzutxclpkj/index.html',
          sortOrder: 706,
        ),
      ];
}
