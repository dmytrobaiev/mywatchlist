import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/services/home_widgets/home_widgets.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_image.dart';

/// "Add to home screen" of an anime page (#501): asks the widget's style, drawn with the
/// anime's own cover, then asks Android to add it. The last style picked comes first next time.
Future<void> addAnimeToHomeScreen(
  BuildContext context, {
  required int malId,
  required String title,
  String? coverUrl,
  HomeWidgets? widgets,
}) async {
  final service = widgets ?? HomeWidgets.instance;
  final current = (await service.loadSettings()).animeStyle;
  if (!context.mounted) return;
  final style = await showModalBottomSheet<AnimeWidgetStyle>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => AnimeWidgetSheet(title: title, coverUrl: coverUrl, selected: current),
  );
  if (style == null || !context.mounted) return;
  await service.pinAnime(context, malId: malId, title: title, coverUrl: coverUrl, style: style);
}

/// The three styles of an anime widget, side by side, on a dark home-screen-like strip.
class AnimeWidgetSheet extends StatelessWidget {
  const AnimeWidgetSheet({super.key, required this.title, this.coverUrl, required this.selected});

  final String title;
  final String? coverUrl;
  final AnimeWidgetStyle selected;

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(s.Hsw_Anime_Style, style: theme.textTheme.titleMedium),
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final style in AnimeWidgetStyle.values) ...[
                  if (style != AnimeWidgetStyle.values.first) const SizedBox(width: 10),
                  Expanded(
                    child: _StyleChoice(
                      style: style,
                      title: title,
                      coverUrl: coverUrl,
                      selected: style == selected,
                      onTap: () => Navigator.of(context).pop(style),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Icon(Icons.circle, size: 10, color: Colors.red.shade600),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    s.Hsw_Badge_Note,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StyleChoice extends StatelessWidget {
  const _StyleChoice({
    required this.style,
    required this.title,
    required this.coverUrl,
    required this.selected,
    required this.onTap,
  });

  final AnimeWidgetStyle style;
  final String title;
  final String? coverUrl;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (name, desc) = switch (style) {
      AnimeWidgetStyle.card => (s.Hsw_Style_Card, s.Hsw_Style_Card_Desc),
      AnimeWidgetStyle.cover => (s.Hsw_Style_Cover, s.Hsw_Style_Cover_Desc),
      AnimeWidgetStyle.round => (s.Hsw_Style_Round, s.Hsw_Style_Round_Desc),
    };
    Widget picture(double width, double height, BorderRadius radius) => AppImage(
          url: coverUrl,
          width: width,
          height: height,
          borderRadius: radius,
          placeholderColor: Colors.white12,
          errorWidget: (_) => Container(
            width: width,
            height: height,
            decoration: BoxDecoration(color: Colors.white12, borderRadius: radius),
            child: const Icon(Icons.image_outlined, color: Colors.white54),
          ),
        );
    final label = Text(
      title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: const TextStyle(color: Colors.white, fontSize: 10.5, height: 1.2),
    );
    final preview = switch (style) {
      AnimeWidgetStyle.card => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            picture(56, 80, BorderRadius.circular(8)),
            const SizedBox(height: 4),
            label,
          ],
        ),
      AnimeWidgetStyle.cover => picture(70, 100, BorderRadius.circular(9)),
      AnimeWidgetStyle.round => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            picture(52, 52, BorderRadius.circular(26)),
            const SizedBox(height: 4),
            label,
          ],
        ),
    };
    return Semantics(
      button: true,
      selected: selected,
      label: name,
      child: Material(
        color: selected ? colors.secondaryContainer : colors.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: selected ? colors.primary : Colors.transparent, width: 2),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              children: [
                // A strip of home screen behind the preview.
                Container(
                  height: 128,
                  width: double.infinity,
                  padding: const EdgeInsets.all(6),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF2B3A55), Color(0xFF1B1F2A)],
                    ),
                  ),
                  child: preview,
                ),
                const SizedBox(height: 8),
                Text(name, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(
                  desc,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant, fontSize: 11),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
