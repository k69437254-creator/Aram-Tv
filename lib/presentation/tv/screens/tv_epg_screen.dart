import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/tv_focus.dart';
import '../../../state/providers.dart';
import '../player/tv_player_screen.dart';

class TvEpgScreen extends ConsumerWidget {
  const TvEpgScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final channels = ref.watch(allChannelsProvider);
    final epgRepo = ref.watch(epgRepoProvider);
    final now = DateTime.now();

    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(36, 28, 36, 12),
            child: Text('دليل البرامج',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 36),
              itemCount: channels.length,
              itemBuilder: (context, i) {
                final c = channels[i];
                final current = epgRepo.currentFor(c.id, at: now);
                final upcoming = epgRepo.getForChannel(c.id).where((p) => p.start.isAfter(now)).take(3);

                return Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 180,
                        child: Text(c.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
                      ),
                      if (current != null)
                        Expanded(
                          flex: 3,
                          child: FocusableScale(
                            autofocus: i == 0,
                            onSelect: () => Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => TvPlayerScreen(initialChannelId: c.id),
                            )),
                            child: _ProgramBlock(
                              title: current.title,
                              time: '${DateFormat.Hm().format(current.start)} - ${DateFormat.Hm().format(current.end)}',
                              live: true,
                            ),
                          ),
                        ),
                      for (final p in upcoming)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsetsDirectional.only(start: 10),
                            child: _ProgramBlock(
                              title: p.title,
                              time: DateFormat.Hm().format(p.start),
                              live: false,
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ProgramBlock extends StatelessWidget {
  const _ProgramBlock({required this.title, required this.time, required this.live});
  final String title;
  final String time;
  final bool live;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: live ? AppColors.accentPrimary.withOpacity(0.16) : AppColors.backgroundElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: live ? AppColors.accentPrimary : Colors.white12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppColors.textPrimary, fontSize: 13, fontWeight: FontWeight.w600)),
          Text(time, style: AppTypography.tabularNumbers(size: 11, color: AppColors.textMuted)),
        ],
      ),
    );
  }
}
