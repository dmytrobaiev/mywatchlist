import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The sections of the Kitsu title page, in their default order: the MAL page's order where
/// both have the section, Kitsu's own ones (Reactions, Posts, Quotes) in place of MAL's
/// reviews and forums; no Pictures, News, Clubs or Recommendations (Kitsu has none).
enum KitsuSectionType {
  synopsis,
  media,
  related,
  episodes,
  chapters,
  volumes,
  characters,
  staff,
  reactions,
  stats,
  scoreStats,
  posts,
  quotes,
  moreInfo,
}

/// One section of the saved order and whether it is shown.
@immutable
class KitsuSectionPref {
  final KitsuSectionType type;
  final bool visible;

  const KitsuSectionPref(this.type, {this.visible = true});

  KitsuSectionPref copyWith({bool? visible}) => KitsuSectionPref(type, visible: visible ?? this.visible);

  Map<String, Object> toJson() => {'type': type.name, 'visible': visible};

  @override
  bool operator ==(Object other) => other is KitsuSectionPref && other.type == type && other.visible == visible;

  @override
  int get hashCode => Object.hash(type, visible);
}

/// The order and the hidden sections of the Kitsu title page, in Kitsu's own preference
/// (`kitsu_detail_sections`), never another tracker's. The open page listens to [sections].
class KitsuSectionPrefs {
  KitsuSectionPrefs._();

  static final KitsuSectionPrefs instance = KitsuSectionPrefs._();

  static const String prefKey = 'kitsu_detail_sections';

  static final List<KitsuSectionPref> defaults =
      List.unmodifiable([for (final t in KitsuSectionType.values) KitsuSectionPref(t)]);

  /// The saved list (the defaults until [load] has read it).
  final ValueNotifier<List<KitsuSectionPref>> sections = ValueNotifier(defaults);

  bool _loaded = false;

  List<KitsuSectionType> get visibleOrder => visibleOf(sections.value);

  static List<KitsuSectionType> visibleOf(List<KitsuSectionPref> prefs) =>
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
  Future<void> save(List<KitsuSectionPref> prefs) async {
    sections.value = List.unmodifiable(prefs);
    try {
      await (await SharedPreferences.getInstance()).setString(prefKey, encode(prefs));
    } catch (_) {}
  }

  Future<void> reset() => save(defaults);

  static String encode(List<KitsuSectionPref> prefs) => jsonEncode([for (final p in prefs) p.toJson()]);

  /// The saved list: unknown names are dropped, sections added since are put back where the
  /// default order has them.
  static List<KitsuSectionPref> decode(String raw) {
    final out = <KitsuSectionPref>[];
    final decoded = jsonDecode(raw);
    if (decoded is List) {
      for (final e in decoded) {
        if (e is! Map) continue;
        final type = KitsuSectionType.values.asNameMap()[e['type']];
        if (type == null || out.any((p) => p.type == type)) continue;
        out.add(KitsuSectionPref(type, visible: e['visible'] != false));
      }
    }
    for (final t in KitsuSectionType.values) {
      if (out.any((p) => p.type == t)) continue;
      final before = KitsuSectionType.values.indexOf(t);
      var at = out.length;
      for (var i = 0; i < out.length; i++) {
        if (KitsuSectionType.values.indexOf(out[i].type) > before) {
          at = i;
          break;
        }
      }
      out.insert(at, KitsuSectionPref(t));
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
