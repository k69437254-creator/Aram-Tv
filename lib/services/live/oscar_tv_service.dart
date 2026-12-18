import 'package:flutter/services.dart';

class OscarTvException implements Exception {
  const OscarTvException(this.message);
  final String message;

  @override
  String toString() => message;
}

class OscarTvChannel {
  const OscarTvChannel({
    required this.id,
    required this.name,
    this.logoUrl,
    this.frequency = '',
  });

  final String id;
  final String name;
  final String? logoUrl;
  final String frequency;
}

class OscarTvStream {
  const OscarTvStream({
    required this.url,
    required this.name,
    this.headers = const <String, String>{},
  });

  final String url;
  final String name;
  final Map<String, String> headers;
}

/// Flutter API for the native Oscar TV bridge. The Android side implements
/// the upstream provider's live-catalog, device-session and stream-resolution
/// requests; playback itself remains in Aram TV's shared player.
class OscarTvService {
  static const MethodChannel _channel = MethodChannel('aramtv/oscar');
  static const int _pageSize = 30;
  static const int _maxPages = 20;

  Future<List<OscarTvChannel>> fetchChannels() async {
    final all = <OscarTvChannel>[];
    final seen = <String>{};
    try {
      for (var page = 1; page <= _maxPages; page++) {
        final response = await _channel.invokeMapMethod<String, dynamic>(
          'fetchChannels',
          <String, Object>{'page': page, 'limit': _pageSize},
        );
        if (response == null) {
          throw const OscarTvException('لم يُرجع مصدر أوسكار قائمة القنوات.');
        }
        final rawChannels = response['channels'];
        if (rawChannels is List) {
          for (final raw in rawChannels) {
            if (raw is! Map) continue;
            final id = _string(raw['id']);
            final name = _string(raw['name']);
            if (id.isEmpty || name.isEmpty || !seen.add(id)) continue;
            all.add(
              OscarTvChannel(
                id: id,
                name: name,
                logoUrl: _optionalUrl(raw['logoUrl']),
                frequency: _string(raw['frequency']),
              ),
            );
          }
        }
        if (response['hasMore'] != true ||
            rawChannels is! List ||
            rawChannels.isEmpty) {
          break;
        }
      }
      return List<OscarTvChannel>.unmodifiable(all);
    } on OscarTvException {
      rethrow;
    } on PlatformException catch (error) {
      throw OscarTvException(
        error.message?.trim().isNotEmpty == true
            ? error.message!.trim()
            : 'تعذّر الاتصال بمصدر قنوات أوسكار.',
      );
    } catch (_) {
      throw const OscarTvException(
        'تعذّر تحميل قنوات أوسكار. تحقق من الإنترنت ثم أعد المحاولة.',
      );
    }
  }

  Future<List<OscarTvStream>> fetchStreams(String channelId) async {
    final safeId = channelId.trim();
    if (safeId.isEmpty) {
      throw const OscarTvException('معرّف قناة أوسكار غير صالح.');
    }
    try {
      final response = await _channel.invokeMapMethod<String, dynamic>(
        'resolveChannel',
        <String, Object>{'channelId': safeId},
      );
      final rawStreams = response?['streams'];
      if (rawStreams is! List) return const <OscarTvStream>[];
      final streams = <OscarTvStream>[];
      final seen = <String>{};
      for (final raw in rawStreams) {
        if (raw is! Map) continue;
        final url = _string(raw['url']);
        final uri = Uri.tryParse(url);
        if (uri == null ||
            !uri.hasAuthority ||
            !(uri.isScheme('http') || uri.isScheme('https')) ||
            !seen.add(uri.toString())) {
          continue;
        }
        final headers = <String, String>{};
        final rawHeaders = raw['headers'];
        if (rawHeaders is Map) {
          for (final entry in rawHeaders.entries) {
            final key = _string(entry.key);
            final value = _string(entry.value);
            if (key.isEmpty ||
                value.isEmpty ||
                key.contains('\n') ||
                key.contains('\r') ||
                value.contains('\n') ||
                value.contains('\r')) {
              continue;
            }
            headers[key] = value;
          }
        }
        streams.add(
          OscarTvStream(
            url: uri.toString(),
            name: _string(raw['name']).isEmpty
                ? 'السيرفر ${streams.length + 1}'
                : _string(raw['name']),
            headers: Map<String, String>.unmodifiable(headers),
          ),
        );
      }
      return List<OscarTvStream>.unmodifiable(streams);
    } on OscarTvException {
      rethrow;
    } on PlatformException catch (error) {
      throw OscarTvException(
        error.message?.trim().isNotEmpty == true
            ? error.message!.trim()
            : 'تعذّر استخراج سيرفرات القناة. جرّب تحديث القائمة.',
      );
    } catch (_) {
      throw const OscarTvException(
        'تعذّر استخراج سيرفرات القناة. حاول مرة أخرى.',
      );
    }
  }

  Future<void> refreshSource() async {
    try {
      await _channel.invokeMethod<void>('refreshSource');
    } on PlatformException catch (error) {
      throw OscarTvException(
        error.message?.trim().isNotEmpty == true
            ? error.message!.trim()
            : 'تعذّر تحديث مصدر أوسكار.',
      );
    }
  }

  static String _string(dynamic value) => value?.toString().trim() ?? '';

  static String? _optionalUrl(dynamic value) {
    final raw = _string(value);
    if (raw.isEmpty) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        !(uri.isScheme('https') || uri.isScheme('http')) ||
        !uri.hasAuthority) {
      return null;
    }
    return uri.toString();
  }
}
