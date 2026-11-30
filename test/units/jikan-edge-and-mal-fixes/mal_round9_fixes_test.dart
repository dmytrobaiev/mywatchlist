import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/MAL/detail/detail_data.dart';
import 'package:mywatchlist/screens/MAL/detail/sections/media_section.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_anime_videos.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/widgets/MAL/content/videowidget.dart';
import 'package:mywatchlist/widgets/MAL/home/animecardbar.dart';
import 'package:mywatchlist/widgets/MAL/home/animegridcard.dart';

void main() {
  setUpAll(() => S.load(const Locale('en')));

  group('Round 9 — Embedded video player math & layout', () {
    test('effectiveSeekWidthSeconds adapts to duration clamped to 90 s - 180 s', () {
      expect(VideoPlayerOverlayMath.effectiveSeekWidthSeconds(0), 90.0);
      expect(VideoPlayerOverlayMath.effectiveSeekWidthSeconds(45), 90.0);
      expect(VideoPlayerOverlayMath.effectiveSeekWidthSeconds(90), 90.0);
      expect(VideoPlayerOverlayMath.effectiveSeekWidthSeconds(120), 120.0);
      expect(VideoPlayerOverlayMath.effectiveSeekWidthSeconds(180), 180.0);
      expect(VideoPlayerOverlayMath.effectiveSeekWidthSeconds(600), 180.0);
    });

    test('computeDragDelta uses adaptive duration range', () {
      expect(
        VideoPlayerOverlayMath.computeDragDelta(dx: 200, width: 400, durationSeconds: 60),
        45.0,
      );
      expect(
        VideoPlayerOverlayMath.computeDragDelta(dx: 200, width: 400, durationSeconds: 120),
        60.0,
      );
      expect(
        VideoPlayerOverlayMath.computeDragDelta(dx: 200, width: 400, durationSeconds: 300),
        90.0,
      );
    });

    test('shouldCommitSeekDelta ignores [00:00] (rounded 0 s) and commits non-zero deltas', () {
      expect(VideoPlayerOverlayMath.shouldCommitSeekDelta(0.0), isFalse);
      expect(VideoPlayerOverlayMath.shouldCommitSeekDelta(0.4), isFalse);
      expect(VideoPlayerOverlayMath.shouldCommitSeekDelta(-0.49), isFalse);
      expect(VideoPlayerOverlayMath.shouldCommitSeekDelta(0.6), isTrue);
      expect(VideoPlayerOverlayMath.shouldCommitSeekDelta(-1.0), isTrue);
      expect(VideoPlayerOverlayMath.shouldCommitSeekDelta(12.3), isTrue);
    });

    test('quantizePlaybackSecond floors playback cleanly to whole seconds', () {
      expect(VideoPlayerOverlayMath.quantizePlaybackSecond(0.0), 0.0);
      expect(VideoPlayerOverlayMath.quantizePlaybackSecond(1.85), 1.0);
      expect(VideoPlayerOverlayMath.quantizePlaybackSecond(12.0), 12.0);
      expect(VideoPlayerOverlayMath.quantizePlaybackSecond(-0.5), 0.0);
    });

    test('computeDoubleTapTarget hits exact end when < 10 s remains', () {
      expect(
        VideoPlayerOverlayMath.computeDoubleTapTarget(
          currentSeconds: 49.0,
          durationSeconds: 56.0,
          isRight: true,
        ),
        56.0,
      );
      expect(
        VideoPlayerOverlayMath.computeDoubleTapTarget(
          currentSeconds: 4.0,
          durationSeconds: 56.0,
          isRight: false,
        ),
        0.0,
      );
    });

    testWidgets('FixedWidthTimestamp keeps static width across changing digits',
        (tester) async {
      const style = TextStyle(fontSize: 12);
      final template = VideoPlayerOverlayMath.timestampTemplateFor(120);
      expect(template, '88:88');

      Future<double> measure(String text) async {
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Center(
              child: FixedWidthTimestamp(
                key: const ValueKey('ts'),
                text: text,
                template: template,
                style: style,
              ),
            ),
          ),
        ));
        return tester.getSize(find.byKey(const ValueKey('ts'))).width;
      }

      final w1 = await measure('00:00');
      final w2 = await measure('00:11');
      final w3 = await measure('09:59');
      final w4 = await measure('10:00');
      final w5 = await measure('58:48');
      expect(w1, w2);
      expect(w2, w3);
      expect(w3, w4);
      expect(w4, w5);
    });
  });

  group('Round 9 — Details Media video/trailer thumbnails', () {
    test('VideoTile.fromTrailer extracts YouTube ID and hqdefault fallback from watch/embed/short URLs',
        () {
      final fromWatch = VideoTile.fromTrailer(
        'PV 1',
        Trailer(url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ'),
      );
      expect(fromWatch.imageUrl, 'https://img.youtube.com/vi/dQw4w9WgXcQ/hqdefault.jpg');
      expect(fromWatch.fallbackThumbnailUrl, isNull);

      final fromSd = VideoTile.fromTrailer(
        'PV 2',
        Trailer(
          youtubeId: 'dQw4w9WgXcQ',
          images: TrailerImages(
            largeImageUrl: 'https://img.youtube.com/vi/dQw4w9WgXcQ/sddefault.jpg',
          ),
        ),
      );
      expect(fromSd.imageUrl, 'https://img.youtube.com/vi/dQw4w9WgXcQ/sddefault.jpg');
      expect(
        fromSd.fallbackThumbnailUrl,
        'https://img.youtube.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
      );
    });

    test('mediaVideos resolves YouTube thumbnail from MAL HTML watch URL trailer', () {
      final data = DetailData(
        id: 52991,
        category: 'anime',
        html: {
          'trailer': {
            'title': 'PV Vol.5',
            'url': 'https://youtu.be/dQw4w9WgXcQ',
          },
        },
      );
      final videos = mediaVideos(data);
      expect(videos?.promo, hasLength(1));
      final tile = VideoTile.fromTrailer(
        videos!.promo!.first.title,
        videos.promo!.first.trailer,
      );
      expect(tile.imageUrl, 'https://img.youtube.com/vi/dQw4w9WgXcQ/hqdefault.jpg');
    });

    test('PromoVideo & MusicVideo parse snake_case thumbnail and video_url fields', () {
      final promo = PromoVideo.fromJson({
        'title': 'Teaser',
        'video_url': 'https://www.youtube.com/embed/dQw4w9WgXcQ?enablejsapi=1',
        'thumbnail_url': 'https://cdn.example/thumb.jpg',
      });
      expect(promo.trailer?.youtubeId, 'dQw4w9WgXcQ');
      expect(promo.trailer?.images?.largeImageUrl, 'https://cdn.example/thumb.jpg');

      final mv = MusicVideo.fromJson({
        'title': 'OP',
        'video_url': 'https://www.youtube.com/watch?feature=shared&v=dQw4w9WgXcQ',
      });
      expect(mv.video?.youtubeId, 'dQw4w9WgXcQ');
    });
  });

  group('Round 9 — Comfortable grid card bar hides member count', () {
    testWidgets('AnimeCardBar renders score without member count even when showMemberCount is true',
        (tester) async {
      final node = Anime(
        id: 1,
        title: 'Clannad: After Story',
        imageUrl: '',
        score: 8.93,
        members: 1330000,
      );
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AnimeCardBar(
            node: node,
            smallWidth: 120,
            showMemberCount: true,
            nsv: NodeStatusValue.fromString('plan_to_watch'),
          ),
        ),
      ));
      expect(find.text('8.93'), findsOneWidget);
      expect(find.byIcon(Icons.people_alt_outlined), findsNothing);
      expect(find.textContaining('1.33M'), findsNothing);
    });
  });
}
