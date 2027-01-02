import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/music/library/music_library_common.dart';
import 'package:mywatchlist/services/music/music_models.dart';

/// The songs the user liked, last liked first.
class MusicLikedScreen extends StatefulWidget {
  const MusicLikedScreen({super.key});

  @override
  State<MusicLikedScreen> createState() => _MusicLikedScreenState();
}

class _MusicLikedScreenState extends State<MusicLikedScreen> with MusicLibraryReloader {
  List<MusicTrack>? _tracks;

  @override
  Future<void> reload() => latest(library.liked, (v) => _tracks = v);

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final tracks = _tracks;
    return Scaffold(
      appBar: AppBar(title: Text(s.Ml_Liked)),
      body: tracks == null
          ? const Center(child: CircularProgressIndicator())
          : tracks.isEmpty
              ? MusicLibraryEmpty(icon: Icons.favorite_border_rounded, text: s.Ml_No_Liked)
              : MusicLibraryTrackList(tracks: tracks),
    );
  }
}
