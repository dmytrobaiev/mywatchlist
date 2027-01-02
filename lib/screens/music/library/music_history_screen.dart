import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/music/library/music_library_common.dart';
import 'package:mywatchlist/services/music/music_models.dart';

/// What the user played: the last songs first, or the most played.
class MusicHistoryScreen extends StatefulWidget {
  const MusicHistoryScreen({super.key});

  @override
  State<MusicHistoryScreen> createState() => _MusicHistoryScreenState();
}

class _MusicHistoryScreenState extends State<MusicHistoryScreen> with MusicLibraryReloader {
  List<MusicTrack>? _recent;
  List<MusicTrack>? _most;
  bool _mostPlayed = false;

  @override
  Future<void> reload() => latest(
        () async => (recent: await library.history(), most: await library.mostPlayed()),
        (v) {
          _recent = v.recent;
          _most = v.most;
        },
      );

  Future<void> _clear() async {
    final s = S.current;
    final ok = await confirmMusicAction(context, title: s.Ml_Clear_History_Ask, action: s.Ml_Clear);
    if (ok) await library.clearHistory();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final tracks = _mostPlayed ? _most : _recent;
    final empty = _recent?.isEmpty ?? true;
    return Scaffold(
      appBar: AppBar(
        title: Text(s.History),
        actions: [
          IconButton(
            tooltip: s.Ml_Clear_History,
            onPressed: empty ? null : () => unawaited(_clear()),
            icon: const Icon(Icons.delete_sweep_outlined),
          ),
        ],
      ),
      body: tracks == null
          ? const Center(child: CircularProgressIndicator())
          : empty
              ? MusicLibraryEmpty(icon: Icons.history_rounded, text: s.Ml_No_History)
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<bool>(
                          showSelectedIcon: false,
                          segments: [
                            ButtonSegment(
                                value: false, icon: const Icon(Icons.schedule_rounded), label: Text(s.Ml_Recent)),
                            ButtonSegment(
                                value: true,
                                icon: const Icon(Icons.trending_up_rounded),
                                label: Text(s.Ml_Most_Played)),
                          ],
                          selected: {_mostPlayed},
                          onSelectionChanged: (v) => setState(() => _mostPlayed = v.first),
                        ),
                      ),
                    ),
                    Expanded(child: MusicLibraryTrackList(key: ValueKey(_mostPlayed), tracks: tracks)),
                  ],
                ),
    );
  }
}
