import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The sections of the AniList title page, in their default order: the MAL page's order where
/// both have the section, AniList's own ones (Tags, Following) added; no Pictures, News or
/// Clubs (AniList has none).
enum AnilistSectionType {
  synopsis,
  media,
  related,
  episodes,
  characters,
  staff,
  reviews,
  recommendations,
  stats,
  scoreStats,
  forums,
  following,
  tags,
  moreInfo,
}

/// One section of the saved order and whether it is shown.
@immutable
class AnilistSectionPref {
  final AnilistSectionType type;
  final bool visible;

  const AnilistSectionPref(this.type, {this.visible = true});

  AnilistSectionPref copyWith({bool? visible}) => AnilistSectionPref(type, visible: visible ?? this.visible);

  Map<String, Object> toJson() => {'type': type.name, 'visible': visible};

  @override
  bool operator ==(Object other) => other is AnilistSectionPref && other.type == type && other.visible == visible;

  @override
  int get hashCode => Object.hash(type, visible);
}

/// The order and the hidden sections of the AniList title page, in AniList's own preference
/// (`anilist_detail_sections`), never the MAL or Simkl page's. The open page listens to
/// [sections].
class AnilistSectionPrefs {
  AnilistSectionPrefs._();

  static final AnilistSectionPrefs instance = AnilistSectionPrefs._();

  static const String prefKey = 'anilist_detail_sections';

  static final List<AnilistSectionPref> defaults =
      List.unmodifiable([for (final t in AnilistSectionType.values) AnilistSectionPref(t)]);

  /// The saved list (the defaults until [load] has read it).
  final ValueNotifier<List<AnilistSectionPref>> sections = ValueNotifier(defaults);

  bool _loaded = false;

  List<AnilistSectionType> get visibleOrder => visibleOf(sections.value);

  static List<AnilistSectionType> visibleOf(List<AnilistSectionPref> prefs) =>
      [for (final p in prefs) if (p.visible) p.type];

  /// Reads the saved order once per run.
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = (await SharedPreferences.getInstance()).getString(prefKey);
      if (raw != null) sections.value = decode(raw);
    } catch (_) {
      // Unreadable: the defaults stay.
    }
  }

  /// Saves [prefs] and applies them at once.
  Future<void> save(List<AnilistSectionPref> prefs) async {
    sections.value = List.unmodifiable(prefs);
    try {
      await (await SharedPreferences.getInstance()).setString(prefKey, encode(prefs));
    } catch (_) {}
  }

  Future<void> reset() => save(defaults);

  static String encode(List<AnilistSectionPref> prefs) => jsonEncode([for (final p in prefs) p.toJson()]);

  /// The saved list: unknown names are dropped, sections added since are put back where the
  /// default order has them.
  static List<AnilistSectionPref> decode(String raw) {
    final out = <AnilistSectionPref>[];
    final decoded = jsonDecode(raw);
    if (decoded is List) {
      for (final e in decoded) {
        if (e is! Map) continue;
        final type = AnilistSectionType.values.asNameMap()[e['type']];
        if (type == null || out.any((p) => p.type == type)) continue;
        out.add(AnilistSectionPref(type, visible: e['visible'] != false));
      }
    }
    for (final t in AnilistSectionType.values) {
      if (out.any((p) => p.type == t)) continue;
      final before = AnilistSectionType.values.indexOf(t);
      var at = out.length;
      for (var i = 0; i < out.length; i++) {
        if (AnilistSectionType.values.indexOf(out[i].type) > before) {
          at = i;
          break;
        }
      }
      out.insert(at, AnilistSectionPref(t));
    }
    return List.unmodifiable(out);
  }

  /// Back to the defaults without touching the disk (tests).
  @visibleForTesting
  void debugReset() {
    _loaded = false;
    sections.value = defaults;
  }
}
