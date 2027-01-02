import 'package:flutter/material.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_write.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media_detail.dart';
import 'package:mywatchlist/widgets/Anilist/list/anilist_entry_editor.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// The shared list row of [t], as `showAnilistEntryEditor` reads it.
ListEntryView anilistEditView(AnilistEditTarget t) {
  final base = ListEntryView(
    id: t.id,
    malId: t.malId,
    category: t.category,
    title: t.title,
    imageUrl: t.coverUrl,
    mediaType: anilistMediaType(t.format),
    total: t.total,
    totalVolumes: t.category == 'manga' ? t.totalVolumes : 0,
  );
  final e = t.entry;
  return e == null ? base : anilistApplyDetail(base, e);
}

/// Opens the AniList editor (`showAnilistEntryEditor`, every field of `SaveMediaListEntry`)
/// on [t]; whatever it saves or deletes, the kept AniList list of the category is dropped
/// so My List reads it again, and a kept title page of [t] takes the new entry (its next open
/// shows it without a request). [editor] replaces the sheet (tests), [details] the title page
/// cache.
Future<AnilistEditResult?> editAnilistTitleEntry(
  BuildContext context,
  AnilistEditTarget t, {
  AnilistListWrite? write,
  AnilistListService? lists,
  Future<AnilistEditResult?> Function(BuildContext context, AnilistEditTarget target)? editor,
  AnilistMediaDetailService? details,
}) async {
  final result = editor != null
      ? await editor(context, t)
      : await showAnilistEntryEditor(
          context,
          entry: anilistEditView(t),
          detail: t.entry,
          options: t.options,
          write: write,
        );
  if (result == null) return null;
  (lists ?? AnilistListService.instance).invalidate(t.category);
  final pages = details ?? AnilistMediaDetailService.instance;
  if (pages.peek(t.id) case final kept?) {
    pages.keep(switch (result) {
      AnilistEditSaved(detail: final saved) => kept.copyWith(entry: saved),
      AnilistEditRemoved() => kept.copyWith(clearEntry: true),
    });
  }
  return result;
}
