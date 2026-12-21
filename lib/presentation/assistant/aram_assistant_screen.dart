import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/golden_design.dart';
import '../../data/models/models.dart';
import '../../services/assistant/aram_assistant_service.dart';
import '../bein_sports_screen.dart';
import '../cinema/cinema_details_screen.dart';
import '../phone/player/phone_player_screen.dart';

/// قسم المساعد: محادثة مع Aram مربوطة بالتطبيق كله.
class AramAssistantScreen extends StatefulWidget {
  const AramAssistantScreen({
    super.key,
    required this.isTv,
    this.onNavigate,
  });

  final bool isTv;
  final void Function(AssistantDestination destination)? onNavigate;

  @override
  State<AramAssistantScreen> createState() => _AramAssistantScreenState();
}

class _Message {
  const _Message({
    required this.fromUser,
    required this.text,
    this.actions = const <AssistantAction>[],
    this.imagePrompt,
  });

  final bool fromUser;
  final String text;
  final List<AssistantAction> actions;
  final String? imagePrompt;
}

class _AramAssistantScreenState extends State<AramAssistantScreen> {
  final _service = AramAssistantService();
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final List<_Message> _messages = <_Message>[
    const _Message(
      fromUser: false,
      text: 'أهلاً بك 👋 أنا Aram، مساعدك داخل التطبيق.\n'
          'أعرف كل أقسام التطبيق وقنواته: اكتب اسم قناة أو فريق أو فيلم، '
          'وسأدلّك على مكانه أو أفتحه لك بزر مباشر. جرّب: «أين أجد beIN SPORTS 1؟» '
          'أو «أي قناة تنقل مباراة ريال مدريد الليلة؟»',
      actions: <AssistantAction>[
        AssistantAction(
            label: 'أين أجد beIN SPORTS 1؟',
            destination: AssistantDestination.sportsLive),
        AssistantAction(
            label: 'السينما', destination: AssistantDestination.cinema),
        AssistantAction(
            label: 'الأخبار', destination: AssistantDestination.footballNews),
      ],
    ),
  ];
  bool _busy = false;

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _input.text).trim();
    if (text.isEmpty || _busy) return;
    _input.clear();
    setState(() {
      _messages.add(_Message(fromUser: true, text: text));
      _busy = true;
    });
    _scrollToEnd();
    try {
      final reply = await _service.ask(text);
      if (!mounted) return;
      setState(() {
        _messages.add(_Message(
          fromUser: false,
          text: reply.text,
          actions: reply.actions,
          imagePrompt: reply.imagePrompt,
        ));
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _messages.add(const _Message(
          fromUser: false,
          text: 'حدث خلل مؤقت. جرّب سؤالك مرة أخرى.',
        ));
      });
    } finally {
      if (mounted) setState(() => _busy = false);
      _scrollToEnd();
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _runAction(AssistantAction action) {
    final work = action.cinemaWork;
    if (work != null) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => CinemaDetailsScreen(
            work: work,
            initialSeason: action.cinemaSeason,
            initialEpisode: action.cinemaEpisode,
          ),
        ),
      );
      return;
    }
    final channel = action.channel;
    if (channel != null) {
      _openChannel(channel);
      return;
    }
    if (action.url != null && action.url!.startsWith('http')) {
      unawaited(launchUrl(Uri.parse(action.url!),
          mode: LaunchMode.externalApplication));
      return;
    }
    final destination = action.destination;
    if (destination != null) {
      if (action.label.contains('beIN SPORTS 1')) {
        unawaited(_send('أين أجد beIN SPORTS 1؟'));
        return;
      }
      widget.onNavigate?.call(destination);
    }
  }

  void _openChannel(Channel channel) {
    if (widget.isTv) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => BeinSportsScreen(isTv: widget.isTv),
        ),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PhonePlayerScreen(initialChannelId: channel.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Golden.bg,
      body: GoldenBackground(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const RadialGradient(
                          colors: <Color>[Color(0xFF6B4E16), Color(0xFF171006)],
                        ),
                        border: Border.all(color: Golden.gold, width: 1.4),
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: Golden.gold.withOpacity(0.35),
                            blurRadius: 18,
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.smart_toy_rounded,
                        color: Golden.goldLight,
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Aram',
                            style: GoogleFonts.cairo(
                              color: Golden.text,
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Row(
                            children: <Widget>[
                              Container(
                                width: 8,
                                height: 8,
                                decoration: const BoxDecoration(
                                  color: Color(0xFF35D07F),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                _busy ? 'جاري الكتابة…' : 'متصل',
                                style: Golden.subtitle(12),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 16),
                  itemCount: _messages.length + (_busy ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index >= _messages.length) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          children: <Widget>[
                            SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                                color: Golden.gold,
                              ),
                            ),
                            SizedBox(width: 10),
                            Text('جاري الكتابة…',
                                style: TextStyle(color: Golden.muted)),
                          ],
                        ),
                      );
                    }
                    return _bubble(_messages[index]);
                  },
                ),
              ),
              _composer(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bubble(_Message message) {
    final alignment =
        message.fromUser ? Alignment.centerLeft : Alignment.centerRight;
    return Align(
      alignment: alignment,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.84,
        ),
        margin: const EdgeInsets.symmetric(vertical: 5),
        padding: const EdgeInsets.fromLTRB(15, 12, 15, 12),
        decoration: BoxDecoration(
          gradient: message.fromUser
              ? const LinearGradient(
                  colors: <Color>[Color(0xFF6B4E16), Color(0xFF3A2A0B)],
                )
              : Golden.panelGradient,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(20),
            topRight: const Radius.circular(20),
            bottomLeft: Radius.circular(message.fromUser ? 6 : 20),
            bottomRight: Radius.circular(message.fromUser ? 20 : 6),
          ),
          border: Border.all(
            color: Golden.goldDeep.withOpacity(message.fromUser ? 0.8 : 0.45),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              message.text,
              style: GoogleFonts.cairo(
                color: Golden.text,
                fontSize: 14.5,
                height: 1.65,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (message.imagePrompt != null) ...<Widget>[
              const SizedBox(height: 12),
              _AssistantImageCard(prompt: message.imagePrompt!),
            ],
            if (message.actions.isNotEmpty) ...<Widget>[
              const SizedBox(height: 11),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final action in message.actions)
                    FilledButton.tonalIcon(
                      onPressed: () => _runAction(action),
                      icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                      label: Text(action.label),
                      style: FilledButton.styleFrom(
                        backgroundColor: Golden.gold.withOpacity(0.16),
                        foregroundColor: Golden.goldLight,
                        side: BorderSide(color: Golden.gold.withOpacity(0.6)),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 13, vertical: 9),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _composer() {
    return Padding(
      // سطر الكتابة ملتصق بأسفل الشاشة فوق شريط التنقل مباشرة.
      padding: EdgeInsets.fromLTRB(
        14,
        6,
        14,
        MediaQuery.of(context).viewInsets.bottom + 10,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: TextField(
              controller: _input,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _send(),
              style: const TextStyle(color: Golden.text),
              decoration: InputDecoration(
                hintText: 'اسأل Aram عن قناة أو مباراة أو قسم…',
                hintStyle: const TextStyle(color: Golden.faint),
                filled: true,
                fillColor: Golden.panel.withOpacity(0.92),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 17, vertical: 14),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(999),
                  borderSide:
                      BorderSide(color: Golden.goldDeep.withOpacity(0.55)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(999),
                  borderSide:
                      BorderSide(color: Golden.goldDeep.withOpacity(0.55)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(999),
                  borderSide: const BorderSide(color: Golden.gold),
                ),
              ),
            ),
          ),
          const SizedBox(width: 9),
          IconButton.filled(
            onPressed: _busy ? null : () => _send(),
            icon: const Icon(Icons.send_rounded),
            style: IconButton.styleFrom(
              backgroundColor: Golden.gold,
              foregroundColor: const Color(0xFF241806),
              padding: const EdgeInsets.all(14),
            ),
          ),
        ],
      ),
    );
  }
}

/// بطاقة صورة مرسومة داخل المحادثة من وصف المستخدم.
class _AssistantImageCard extends StatelessWidget {
  const _AssistantImageCard({required this.prompt});

  final String prompt;

  @override
  Widget build(BuildContext context) {
    final seed = prompt.hashCode.abs();
    final hues = <List<Color>>[
      const <Color>[Color(0xFF6B4E16), Color(0xFF120B03)],
      const <Color>[Color(0xFF123B2A), Color(0xFF050D09)],
      const <Color>[Color(0xFF2A1D5E), Color(0xFF0B0718)],
      const <Color>[Color(0xFF5E1D1D), Color(0xFF140505)],
    ];
    final colors = hues[seed % hues.length];
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: AspectRatio(
        aspectRatio: 16 / 10,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                  colors: colors,
                ),
              ),
            ),
            Positioned(
              right: -30,
              top: -40,
              child: Container(
                width: 150,
                height: 150,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Golden.gold.withOpacity(0.20),
                ),
              ),
            ),
            Positioned(
              left: -20,
              bottom: -50,
              child: Container(
                width: 130,
                height: 130,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withOpacity(0.08),
                ),
              ),
            ),
            Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Icon(
                      Icons.sports_soccer_rounded,
                      color: Golden.goldLight,
                      size: 46,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      prompt,
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.cairo(
                        color: Golden.text,
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Aram TV',
                      style: TextStyle(
                        color: Golden.gold,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
