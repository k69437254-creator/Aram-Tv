/// True only for the seven explicitly configured Aram endpoints.
/// Their server responds with an HLS playlist although the URL ends in index.html.
bool isAramHlsServerUrl(String rawUrl) {
  final uri = Uri.tryParse(rawUrl.trim());
  if (uri == null || uri.scheme.toLowerCase() != 'https') return false;

  final key = '${uri.host.toLowerCase()}${uri.path}';
  const endpoints = <String>{
    'sup14.superdatacenter.cfd/pages/icuivkubhdar/index.html',
    'aid6.aidatanet.cfd/pages/kuqrbcxhqvzz/index.html',
    'lum16.lumaflare.shop/pages/zwkiosltonnb/index.html',
    'cen14.centerspeednet.cfd/pages/aipzwxtcwbch/index.html',
    'rap7.rapidbackend.shop/pages/diiqytuezser/index.html',
    'kiv20.kivokoru.shop/pages/xzqktcpkuwkw/index.html',
    'cen14.centerspeednet.cfd/pages/bymzutxclpkj/index.html',
  };
  return endpoints.contains(key);
}
