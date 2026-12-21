import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/theme/golden_design.dart';

/// مؤشر كتابة صغير أنيق: كبسولة ذهبية داكنة مضغوطة فيها ثلاث
/// شرطات فيلم تتراقص ونص قصير بلمعة، بلا بطاقة كبيرة وبلا دائرة.
/// صوت الكتابة يبقى كما هو في [AssistantTypingSound].
class CinematicTypingIndicator extends StatefulWidget {
  const CinematicTypingIndicator({super.key});

  @override
  State<CinematicTypingIndicator> createState() =>
      _CinematicTypingIndicatorState();
}

class _CinematicTypingIndicatorState extends State<CinematicTypingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      _controller.stop();
      _controller.value = 0.4;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        key: const ValueKey<String>('compact-typing-indicator'),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          gradient: Golden.panelGradient,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(999),
            topRight: Radius.circular(999),
            bottomLeft: Radius.circular(999),
            bottomRight: Radius.circular(8),
          ),
          border: Border.all(color: Golden.gold.withOpacity(0.5)),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Golden.gold.withOpacity(0.16),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = _controller.value;
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                // ثلاث شرطات ذهبية صغيرة تتراقص كموجة فيلم.
                SizedBox(
                  key: const ValueKey<String>('cinematic-typing-wave'),
                  width: 22,
                  height: 16,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      for (var i = 0; i < 3; i++)
                        Container(
                          width: 3.5,
                          height: 5 +
                              10 *
                                  (0.5 +
                                      0.5 *
                                          math.sin(
                                              (t * math.pi * 4) + i * 1.2)),
                          decoration: BoxDecoration(
                            gradient: Golden.goldGradient,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 9),
                ShaderMask(
                  shaderCallback: (bounds) => LinearGradient(
                    begin: Alignment(-1.4 + 2.8 * t, 0),
                    end: Alignment(-0.2 + 2.8 * t, 0),
                    colors: const <Color>[
                      Golden.goldLight,
                      Color(0xFFFFFFFF),
                      Golden.gold,
                    ],
                  ).createShader(bounds),
                  child: Text(
                    'دا يكتب${'.' * (1 + (t * 3).floor() % 3)}',
                    style: GoogleFonts.cairo(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      height: 1.3,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// توليد صوت كتابة خفيف محلياً (لا أصل صوتي محمي): نقرات مفاتيح
/// ناعمة بإيقاع كتابة بشري متقطع، في ملف WAV قصير يُعاد أثناء
/// الكتابة فقط. حتمي البذرة، ذروته معتدلة حتى لا يزعج.
Uint8List buildAssistantTypingWav() {
  const sampleRate = 22050;
  const durationSeconds = 2.8;
  final sampleCount = (sampleRate * durationSeconds).round();
  final samples = Float64List(sampleCount);

  var seed = 0x2A6D365A;
  double nextRandom() {
    seed = (seed * 1103515245 + 12345) & 0x7fffffff;
    return seed / 0x7fffffff;
  }

  // نقرات بإيقاع غير منتظم مع وقفات تفكير قصيرة، مثل كتابة واتساب.
  var atSeconds = 0.05;
  var tapIndex = 0;
  while (atSeconds < durationSeconds - 0.25) {
    final start = (atSeconds * sampleRate).round();
    final strength = 0.55 + 0.45 * nextRandom();
    final thockHz = 170 + 110 * nextRandom();
    const tapSeconds = 0.045;
    final tapSamples = (tapSeconds * sampleRate).round();
    var noiseState = 0.0;
    for (var i = 0; i < tapSamples && start + i < sampleCount; i++) {
      final x = i / sampleRate;
      final envelope = math.exp(-x * 95);
      // ضجيج مُنعّم (نقرة مفتاح) + طقة منخفضة خفيفة.
      final white = nextRandom() * 2 - 1;
      noiseState += 0.32 * (white - noiseState);
      final click = noiseState * 1.9;
      final thock = math.sin(2 * math.pi * thockHz * x) * 0.55;
      samples[start + i] += (click + thock) * envelope * strength * 0.34;
    }
    tapIndex++;
    // بعد كل بضع نقرات وقفة أطول، وبينها فواصل كتابة طبيعية.
    atSeconds += tapIndex % 7 == 0
        ? 0.34 + 0.22 * nextRandom()
        : 0.085 + 0.13 * nextRandom();
  }

  final bytes = BytesBuilder();
  void writeString(String value) => bytes.add(value.codeUnits);
  void writeUint32(int value) {
    final data = ByteData(4)..setUint32(0, value, Endian.little);
    bytes.add(data.buffer.asUint8List());
  }

  void writeUint16(int value) {
    final data = ByteData(2)..setUint16(0, value, Endian.little);
    bytes.add(data.buffer.asUint8List());
  }

  final dataBytes = sampleCount * 2;
  writeString('RIFF');
  writeUint32(36 + dataBytes);
  writeString('WAVE');
  writeString('fmt ');
  writeUint32(16);
  writeUint16(1); // PCM
  writeUint16(1); // mono
  writeUint32(sampleRate);
  writeUint32(sampleRate * 2);
  writeUint16(2);
  writeUint16(16);
  writeString('data');
  writeUint32(dataBytes);
  final pcm = ByteData(dataBytes);
  for (var i = 0; i < sampleCount; i++) {
    final clamped = samples[i].clamp(-0.85, 0.85);
    pcm.setInt16(i * 2, (clamped * 32767).round(), Endian.little);
  }
  bytes.add(pcm.buffer.asUint8List());
  return bytes.toBytes();
}

/// مشغّل صوت الكتابة: يبدأ مع بدء الرد ويتوقف فور وصوله، على قناة
/// sonification في أندرويد حتى يحترم كتم/صامت الجهاز، ودون سرقة
/// تركيز الصوت من غيره ودون إثقال (ملف مولّد واحد يعاد).
class AssistantTypingSound {
  AudioPlayer? _player;
  Future<void>? _starting;
  Timer? _safetyStop;
  bool _disposed = false;
  bool _wanted = false;

  /// حد أمان: لا صوت كتابة لا نهائي إن علق الرد.
  static const Duration maxPlay = Duration(seconds: 45);

  Future<void> start() {
    if (_disposed) return Future<void>.value();
    _wanted = true;
    _safetyStop?.cancel();
    _safetyStop = Timer(maxPlay, () => unawaited(stop()));
    return _starting ??= _start().whenComplete(() => _starting = null);
  }

  Future<void> _start() async {
    try {
      var player = _player;
      if (player == null) {
        player = AudioPlayer(
          handleInterruptions: false,
          handleAudioSessionActivation: false,
          androidApplyAudioAttributes: false,
        );
        _player = player;
        // قناة أصوات النظام المساعدة: تُكتم مع صامت الجهاز ولا
        // تنافس صوت الوسائط/التعليق.
        await player.setAndroidAudioAttributes(
          const AndroidAudioAttributes(
            contentType: AndroidAudioContentType.sonification,
            usage: AndroidAudioUsage.assistanceSonification,
          ),
        );
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/aram_assistant_typing.wav');
        if (!await file.exists() || await file.length() == 0) {
          await file.writeAsBytes(buildAssistantTypingWav(), flush: true);
        }
        await player.setFilePath(file.path);
        await player.setLoopMode(LoopMode.one);
        await player.setVolume(0.85);
      }
      if (_disposed || !_wanted) return;
      await player.seek(Duration.zero);
      await player.play();
    } catch (_) {
      // غياب الصوت لا يعطّل المحادثة أبداً (تلفاز/جهاز بلا مخرج).
    }
  }

  Future<void> stop() async {
    _wanted = false;
    _safetyStop?.cancel();
    _safetyStop = null;
    try {
      await _player?.pause();
    } catch (_) {
      // تجاهل: الإيقاف البصري حاصل أصلاً.
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    _wanted = false;
    _safetyStop?.cancel();
    try {
      await _player?.dispose();
    } catch (_) {
      // تجاهل عند الإغلاق.
    }
    _player = null;
  }
}
