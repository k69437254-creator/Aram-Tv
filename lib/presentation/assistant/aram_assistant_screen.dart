import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/golden_design.dart';
import '../../data/models/models.dart';
import '../../services/assistant/aram_assistant_service.dart';
import '../bein_sports_screen.dart';
import '../cinema/cinema_details_screen.dart';
import '../news/news_reader_screen.dart';
import '../phone/player/phone_player_screen.dart';
import 'assistant_comparison_card.dart';
import 'assistant_link_card.dart';
import 'assistant_typing.dart';
import 'assistant_work_card.dart';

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
    this.channelCard,
    this.imageCard,
    this.workCards = const <AssistantWorkCardData>[],
    this.newsCard,
    this.linkCard,
    this.comparisonCard,
  });

  final bool fromUser;
  final String text;
  final List<AssistantAction> actions;
  final String? imagePrompt;
  final AssistantChannelCardData? channelCard;
  final AssistantImageCardData? imageCard;
  final List<AssistantWorkCardData> workCards;
  final AssistantNewsCardData? newsCard;
  final AssistantLinkCardData? linkCard;
  final AssistantComparisonCardData? comparisonCard;
}

class _AramAssistantScreenState extends State<AramAssistantScreen>
    with WidgetsBindingObserver {
  final _service = AramAssistantService();
  final _input = TextEditingController();
  final _scroll = ScrollController();

  /// صوت كتابة خفيف أثناء تجهيز الرد فقط، يحترم صامت الجهاز.
  final _typingSound = AssistantTypingSound();
  final List<_Message> _messages = <_Message>[
    const _Message(
      fromUser: false,
      text: 'هلا بيك بـAram TV. أنا Aram، مساعدك داخل التطبيق.\n'
          'أعرف كل أقسام التطبيق وقنواته وسينماه وأخباره وجدول مبارياته '
          'وإعداداته وربطه بالتلفاز. أدوّر على القناة وأتحقق من بثها قبل '
          'ما أفتحها، وألكى مباراة فريقك القادمة وقناتها الناقلة، وأجاوب '
          'عن النتيجة والإحصائيات بمصدرها، وأوصلك لفيلم أو حلقة بعد ما '
          'أتحقق من رابطها، وأرشح لك عملاً من المكتبة رابطه شغال، '
          'وأصمم لك بطاقة صورة عن أي شي بالتطبيق، وأتحادث معك همين.\n'
          'اكتب بصياغتك أنت، مثل: «وين ألكى مباراة فريقي القادمة؟» أو '
          '«رشح لي فلم أكشن» أو «شنو نتيجة آخر مباراة؟»',
    ),
  ];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // لا صوت كتابة والتطبيق في الخلفية؛ ويعود إن رجع والرد جارٍ.
    if (state == AppLifecycleState.resumed) {
      if (_busy) unawaited(_typingSound.start());
    } else {
      unawaited(_typingSound.stop());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_typingSound.dispose());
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
    unawaited(_typingSound.start());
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
          channelCard: reply.channelCard,
          imageCard: reply.imageCard,
          workCards: reply.workCards,
          newsCard: reply.newsCard,
          linkCard: reply.linkCard,
          comparisonCard: reply.comparisonCard,
        ));
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _messages.add(const _Message(
          fromUser: false,
          text: 'صار خلل مؤقت هسه. جرّب سؤالك مرة ثانية.',
        ));
      });
    } finally {
      unawaited(_typingSound.stop());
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

  /// بطاقتا القناة والعمل تحملان زر الفتح الفخم؛ لا نكرر الزر
  /// نفسه أسفلهما، وتبقى أزرار الأقسام/الأوامر الأخرى ظاهرة.
  List<AssistantAction> _visibleActions(_Message message) {
    final channelId = message.channelCard?.channel.id;
    final workUrls = message.workCards.map((card) => card.work.url).toSet();
    final newsKey = message.newsCard?.item.uniqueKey;
    final linkUrl = message.linkCard?.url;
    return message.actions
        .where((a) =>
            (channelId == null || a.channel?.id != channelId) &&
            (a.cinemaWork == null || !workUrls.contains(a.cinemaWork!.url)) &&
            (newsKey == null || a.newsItem?.uniqueKey != newsKey) &&
            (linkUrl == null || a.url != linkUrl))
        .toList(growable: false);
  }

  void _openWorkCard(AssistantWorkCardData card) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CinemaDetailsScreen(
          work: card.work,
          initialSeason: card.season,
          initialEpisode: card.episode,
        ),
      ),
    );
  }

  void _runAction(AssistantAction action) {
    final newsItem = action.newsItem;
    if (newsItem != null) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => NewsReaderScreen(item: newsItem),
        ),
      );
      return;
    }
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
                                'متصل',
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
                      // تأثير كتابة سينمائي بدل دائرة التحميل.
                      return const CinematicTypingIndicator();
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
            if (message.comparisonCard != null) ...<Widget>[
              const SizedBox(height: 12),
              AssistantComparisonCard(card: message.comparisonCard!),
            ],
            if (message.channelCard != null) ...<Widget>[
              const SizedBox(height: 12),
              _ChannelCard(
                card: message.channelCard!,
                onPlay: () => _openChannel(message.channelCard!.channel),
              ),
            ],
            if (message.imageCard != null) ...<Widget>[
              const SizedBox(height: 12),
              _AssistantImageCard(card: message.imageCard!),
            ],
            if (message.newsCard != null) ...<Widget>[
              const SizedBox(height: 12),
              _AssistantNewsCard(
                card: message.newsCard!,
                onRead: () => _runAction(AssistantAction(
                  label: 'قراءة الخبر داخل التطبيق',
                  newsItem: message.newsCard!.item,
                )),
              ),
            ],
            for (var i = 0; i < message.workCards.length; i++) ...<Widget>[
              const SizedBox(height: 12),
              AssistantWorkCard(
                card: message.workCards[i],
                index: i,
                onOpen: () => _openWorkCard(message.workCards[i]),
              ),
            ],
            if (message.linkCard != null) ...<Widget>[
              const SizedBox(height: 12),
              AssistantLinkCard(
                card: message.linkCard!,
                onOpen: () => _runAction(AssistantAction(
                  label: message.linkCard!.buttonLabel,
                  url: message.linkCard!.url,
                )),
              ),
            ],
            if (_visibleActions(message).isNotEmpty) ...<Widget>[
              const SizedBox(height: 11),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final action in _visibleActions(message))
                    if (action.url != null && action.url!.contains('t.me/'))
                      _DeveloperContactButton(
                        label: action.label,
                        onPressed: () => _runAction(action),
                      )
                    else
                      _LuxuryActionButton(
                        action: action,
                        onPressed: () => _runAction(action),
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
                hintText: 'احچي ويا Aram أو اسأله عن قناة أو مباراة أو فيلم…',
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

/// زر أمر/قسم فخم موحّد مع بطاقات الأعمال: تدرج داكن بإطار ذهبي،
/// أيقونة حسب نوع الأمر داخل دائرة ذهبية، وظل خفيف وضغط مرئي.
class _LuxuryActionButton extends StatelessWidget {
  const _LuxuryActionButton({required this.action, required this.onPressed});

  final AssistantAction action;
  final VoidCallback onPressed;

  IconData get _icon {
    if (action.cinemaWork != null) return Icons.movie_rounded;
    if (action.channel != null) return Icons.live_tv_rounded;
    if (action.url != null) return Icons.open_in_new_rounded;
    return switch (action.destination) {
      AssistantDestination.sportsLive => Icons.live_tv_rounded,
      AssistantDestination.matchSchedule => Icons.calendar_month_rounded,
      AssistantDestination.footballNews => Icons.newspaper_rounded,
      AssistantDestination.cinema => Icons.local_movies_rounded,
      AssistantDestination.announcements => Icons.campaign_rounded,
      AssistantDestination.settings => Icons.settings_rounded,
      null => Icons.arrow_back_rounded,
    };
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: <Color>[Color(0xFF4A3512), Color(0xFF171006)],
        ),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Golden.gold.withOpacity(0.75), width: 1.1),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Golden.gold.withOpacity(0.28),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(999),
          splashColor: Golden.gold.withOpacity(0.18),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 9, 10, 9),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 30,
                  height: 30,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: Golden.goldGradient,
                  ),
                  child: Icon(_icon, size: 17, color: const Color(0xFF241806)),
                ),
                const SizedBox(width: 9),
                Flexible(
                  child: Text(
                    action.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.cairo(
                      color: Golden.goldLight,
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                      height: 1.25,
                    ),
                  ),
                ),
                const SizedBox(width: 7),
                const Icon(
                  Icons.arrow_back_rounded,
                  size: 17,
                  color: Golden.gold,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// بطاقة فتح قناة فخمة: ذهبي داكن، شعار القناة الحقيقي إن وجد، اسم
/// واضح، حالة بث متحقق منها بنقطة نابضة، وزر تشغيل بارز، وحركة دخول
/// خفيفة (انزلاق + تلاشٍ + تكبير طفيف).
class _ChannelCard extends StatefulWidget {
  const _ChannelCard({required this.card, required this.onPlay});

  final AssistantChannelCardData card;
  final VoidCallback onPlay;

  @override
  State<_ChannelCard> createState() => _ChannelCardState();
}

class _ChannelCardState extends State<_ChannelCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final channel = widget.card.channel;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 14 * (1 - t)),
          child: Transform.scale(scale: 0.97 + 0.03 * t, child: child),
        ),
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: <Color>[
              Color(0xFF3A2A0B),
              Color(0xFF171006),
              Color(0xFF0B0805),
            ],
          ),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Golden.gold.withOpacity(0.75), width: 1.2),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Golden.gold.withOpacity(0.28),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 58,
                  height: 58,
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const RadialGradient(
                      colors: <Color>[Color(0xFF6B4E16), Color(0xFF171006)],
                    ),
                    border: Border.all(color: Golden.gold, width: 1.3),
                  ),
                  child: _channelLogo(channel),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        channel.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.cairo(
                          color: Golden.goldLight,
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                          height: 1.25,
                        ),
                      ),
                      if (widget.card.subtitle != null)
                        Text(
                          widget.card.subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Golden.subtitle(12),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                AnimatedBuilder(
                  animation: _pulse,
                  builder: (context, _) => Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFF35D07F),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: const Color(0xFF35D07F)
                              .withOpacity(0.35 + 0.45 * _pulse.value),
                          blurRadius: 6 + 8 * _pulse.value,
                          spreadRadius: 1 + 2 * _pulse.value,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    widget.card.statusLabel,
                    style: const TextStyle(
                      color: Color(0xFF8FE6B8),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const Icon(Icons.verified_rounded,
                    color: Golden.gold, size: 18),
              ],
            ),
            const SizedBox(height: 13),
            FilledButton.icon(
              onPressed: widget.onPlay,
              icon: const Icon(Icons.play_arrow_rounded, size: 24),
              label: Text(
                'تشغيل ${channel.name}',
                style: GoogleFonts.cairo(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
              style: FilledButton.styleFrom(
                backgroundColor: Golden.gold,
                foregroundColor: const Color(0xFF241806),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                elevation: 6,
                shadowColor: Golden.gold.withOpacity(0.5),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _channelLogo(Channel channel) {
    final logo = channel.logoUrl;
    const fallback = Icon(
      Icons.live_tv_rounded,
      color: Golden.goldLight,
      size: 30,
    );
    if (logo == null || !logo.startsWith('http')) return fallback;
    return ClipOval(
      child: Image.network(
        logo,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => fallback,
        loadingBuilder: (_, child, progress) =>
            progress == null ? child : fallback,
      ),
    );
  }
}

/// بطاقة صورة مكان داخل المحادثة: مولّدة بـ Gemini إن نجح التوليد،
/// أو مصممة محلياً من بيانات المكان الحقيقية، بتسمية صادقة على
/// البطاقة نفسها. الضغط يكبّرها، وزر المشاركة يحفظها/يشاركها PNG.
class _AssistantImageCard extends StatefulWidget {
  const _AssistantImageCard({required this.card});

  final AssistantImageCardData card;

  @override
  State<_AssistantImageCard> createState() => _AssistantImageCardState();
}

class _AssistantImageCardState extends State<_AssistantImageCard> {
  final GlobalKey _boundaryKey = GlobalKey();
  bool _sharing = false;

  IconData get _kindIcon => switch (widget.card.kind) {
        AssistantImageKind.channel => Icons.live_tv_rounded,
        AssistantImageKind.cinema => Icons.movie_rounded,
        AssistantImageKind.match => Icons.sports_soccer_rounded,
        AssistantImageKind.section => Icons.grid_view_rounded,
        AssistantImageKind.generic => Icons.auto_awesome_rounded,
      };

  Widget _artwork({required bool large}) {
    final card = widget.card;
    if (card.isGenerated) {
      return Image.memory(
        card.generatedBytes!,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _designedArtwork(large: large),
      );
    }
    return _designedArtwork(large: large);
  }

  Widget _designedArtwork({required bool large}) {
    final card = widget.card;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: <Color>[
                Color(0xFF6B4E16),
                Color(0xFF241B0E),
                Color(0xFF0B0805),
              ],
            ),
          ),
        ),
        Positioned(
          right: -34,
          top: -44,
          child: Container(
            width: 160,
            height: 160,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Golden.gold.withOpacity(0.20),
            ),
          ),
        ),
        Positioned(
          left: -24,
          bottom: -56,
          child: Container(
            width: 140,
            height: 140,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: Golden.gold.withOpacity(0.35),
                width: 1.4,
              ),
            ),
          ),
        ),
        Center(
          child: Padding(
            padding: EdgeInsets.all(large ? 28 : 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (card.logoUrl != null && card.logoUrl!.startsWith('http'))
                  SizedBox(
                    height: large ? 74 : 54,
                    child: Image.network(
                      card.logoUrl!,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => Icon(
                        _kindIcon,
                        color: Golden.goldLight,
                        size: large ? 58 : 44,
                      ),
                    ),
                  )
                else
                  Icon(
                    _kindIcon,
                    color: Golden.goldLight,
                    size: large ? 58 : 44,
                  ),
                const SizedBox(height: 12),
                Text(
                  card.title,
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.cairo(
                    color: Golden.text,
                    fontSize: large ? 24 : 18,
                    fontWeight: FontWeight.w900,
                    height: 1.45,
                  ),
                ),
                if (card.subtitle != null) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    card.subtitle!,
                    textAlign: TextAlign.center,
                    style: Golden.subtitle(large ? 15 : 13),
                  ),
                ],
                for (final line in card.detailLines) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    line,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Golden.muted,
                      fontSize: large ? 14.5 : 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                const Text(
                  'Aram TV',
                  style: TextStyle(
                    color: Golden.gold,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 2.4,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _openLarge() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: AspectRatio(
                aspectRatio: 4 / 5,
                child: InteractiveViewer(
                  minScale: 1,
                  maxScale: 4,
                  child: _artwork(large: true),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              widget.card.honestLabel,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Golden.muted, fontSize: 12),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                FilledButton.icon(
                  onPressed: _sharing ? null : _share,
                  icon: const Icon(Icons.ios_share_rounded, size: 18),
                  label: const Text('مشاركة / حفظ'),
                  style: FilledButton.styleFrom(
                    backgroundColor: Golden.gold,
                    foregroundColor: const Color(0xFF241806),
                  ),
                ),
                const SizedBox(width: 10),
                OutlinedButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Golden.goldLight,
                    side: BorderSide(color: Golden.gold.withOpacity(0.6)),
                  ),
                  child: const Text('إغلاق'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// التقاط البطاقة PNG ومشاركتها؛ من ورقة المشاركة يستطيع المستخدم
  /// حفظها في صوره. فشل الالتقاط يُعلن بصدق دون ادعاء حفظ.
  Future<void> _share() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      final boundary = _boundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) throw StateError('no boundary');
      final image = await boundary.toImage(pixelRatio: 3);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) throw StateError('no png');
      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}/aram_tv_card_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await file.writeAsBytes(byteData.buffer.asUint8List(), flush: true);
      await Share.shareXFiles(
        <XFile>[XFile(file.path, mimeType: 'image/png')],
        text: widget.card.title,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('ما گدرت أجهز الصورة للمشاركة هسه.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        GestureDetector(
          onTap: _openLarge,
          child: RepaintBoundary(
            key: _boundaryKey,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: AspectRatio(
                aspectRatio: 16 / 10,
                child: _artwork(large: false),
              ),
            ),
          ),
        ),
        const SizedBox(height: 7),
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                widget.card.honestLabel,
                style: const TextStyle(color: Golden.faint, fontSize: 11),
              ),
            ),
            IconButton(
              onPressed: _openLarge,
              icon: const Icon(Icons.zoom_in_rounded, size: 20),
              color: Golden.goldLight,
              tooltip: 'تكبير',
              visualDensity: VisualDensity.compact,
            ),
            IconButton(
              onPressed: _sharing ? null : _share,
              icon: const Icon(Icons.ios_share_rounded, size: 20),
              color: Golden.goldLight,
              tooltip: 'مشاركة / حفظ',
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
      ],
    );
  }
}

/// بطاقة خبر داخل المحادثة على طراز تيليغرام: صورة الخبر الحقيقية
/// أعلى، ثم صحيفته ووقته وعنوانه ونصه، وزر بارز يقرأ الخبر كاملاً
/// بقارئ التطبيق الداخلي. المقاربة للوصف تُسمّى على البطاقة نفسها.
class _AssistantNewsCard extends StatelessWidget {
  const _AssistantNewsCard({required this.card, required this.onRead});

  final AssistantNewsCardData card;
  final VoidCallback onRead;

  String get _whenLabel {
    final published = card.item.publishedAt;
    final diff = DateTime.now().difference(published);
    if (diff.inMinutes < 2) return 'قبل لحظات';
    if (diff.inMinutes < 60) return 'قبل ${diff.inMinutes} دقيقة';
    if (diff.inHours < 24) return 'قبل ${diff.inHours} ساعة';
    final local = published.toLocal();
    return '${local.day}/${local.month} '
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
  }

  Widget _image() {
    final candidates = card.item.imageCandidates;
    const fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: <Color>[
            Color(0xFF6B4E16),
            Color(0xFF241B0E),
            Color(0xFF0B0805),
          ],
        ),
      ),
      child: Center(
        child: Icon(Icons.newspaper_rounded, color: Golden.goldLight, size: 46),
      ),
    );
    if (candidates.isEmpty) return fallback;
    return Image.network(
      candidates.first,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => fallback,
      loadingBuilder: (_, child, progress) =>
          progress == null ? child : fallback,
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = card.item;
    final summary = item.displaySummary.trim();
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 14 * (1 - t)),
          child: child,
        ),
      ),
      child: Container(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: <Color>[
              Color(0xFF2A1E0C),
              Color(0xFF171006),
              Color(0xFF0B0805),
            ],
          ),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Golden.gold.withOpacity(0.7), width: 1.2),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Golden.gold.withOpacity(0.24),
              blurRadius: 22,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(22)),
              child: AspectRatio(aspectRatio: 16 / 9, child: _image()),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(15, 12, 15, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Icon(Icons.newspaper_rounded,
                          color: Golden.gold, size: 16),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          item.source,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Golden.goldLight,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      Text(_whenLabel, style: Golden.subtitle(11.5)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    item.displayTitle,
                    style: GoogleFonts.cairo(
                      color: Golden.text,
                      fontSize: 16.5,
                      fontWeight: FontWeight.w900,
                      height: 1.5,
                    ),
                  ),
                  if (summary.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 7),
                    Text(
                      summary,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Golden.muted,
                        fontSize: 13.5,
                        height: 1.65,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  if (card.matchNote != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Row(
                      children: <Widget>[
                        const Icon(Icons.info_outline_rounded,
                            color: Golden.gold, size: 15),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            card.matchNote!,
                            style: const TextStyle(
                              color: Golden.goldLight,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 13),
                  FilledButton.icon(
                    onPressed: onRead,
                    icon: const Icon(Icons.menu_book_rounded, size: 20),
                    label: Text(
                      'قراءة الخبر داخل التطبيق',
                      style: GoogleFonts.cairo(
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: Golden.gold,
                      foregroundColor: const Color(0xFF241806),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      elevation: 6,
                      shadowColor: Golden.gold.withOpacity(0.5),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// زر تواصل المطوّر: فخم بتدرّج ذهبي وأيقونة تيليغرام وظل، يفتح
/// حساب Aram Aoyal فعلياً. الرابط لا يظهر نصياً في المحادثة أبداً.
class _DeveloperContactButton extends StatelessWidget {
  const _DeveloperContactButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: <Color>[
            Color(0xFFF3D27A),
            Color(0xFFC9972B),
            Color(0xFF8A6414),
          ],
        ),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Golden.goldLight.withOpacity(0.85)),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Golden.gold.withOpacity(0.5),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(999),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(0xFF241806),
                  ),
                  child: const Icon(
                    Icons.telegram,
                    color: Color(0xFFF3D27A),
                    size: 18,
                  ),
                ),
                const SizedBox(width: 9),
                Text(
                  label,
                  style: GoogleFonts.cairo(
                    color: const Color(0xFF241806),
                    fontSize: 14.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(width: 7),
                const Icon(
                  Icons.open_in_new_rounded,
                  color: Color(0xFF241806),
                  size: 16,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
