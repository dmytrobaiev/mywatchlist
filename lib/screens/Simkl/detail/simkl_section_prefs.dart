import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The sections of the Simkl title page, in their default order. Simkl's own list: the MAL
/// page's order where both have the section, no Clubs, News or User Updates.
enum SimklSectionType {
  synopsis,
  media,
  related,
  seasons,
  episodes,
  reviews,
  recommendations,
  lists,
  cast,
  crew,
  forums,
  pictures,
  stats,
  scoreStats,
  moreInfo,
}

/// One section of the saved order and whether it is shown.
@immutable
class SimklSectionPref {
  final SimklSectionType type;
  final bool visible;

  const SimklSectionPref(this.type, {this.visible = true});

  SimklSectionPref copyWith({bool? visible}) => SimklSectionPref(type, visible: visible ?? this.visible);

  Map<String, Object> toJson() => {'type': type.name, 'visible': visible};

  @override
  bool operator ==(Object other) => other is SimklSectionPref && other.type == type && other.visible == visible;

  @override
  int get hashCode => Object.hash(type, visible);
}

/// The order and the hidden sections of the Simkl title page, kept in Simkl's own preference
/// (`simkl_detail_sections`), not in the MAL page's. The open page listens to [sections].
class SimklSectionPrefs {
  SimklSectionPrefs._();

  static final SimklSectionPrefs instance = SimklSectionPrefs._();

  static const String prefKey = 'simkl_detail_sections';

  static final List<SimklSectionPref> defaults =
      List.unmodifiable([for (final t in SimklSectionType.values) SimklSectionPref(t)]);

  /// The saved list (the defaults until [load] has read it).
  final ValueNotifier<List<SimklSectionPref>> sections = ValueNotifier(defaults);

  bool _loaded = false;

  /// The visible sections in order.
  List<SimklSectionType> get visibleOrder => visibleOf(sections.value);

  static List<SimklSectionType> visibleOf(List<SimklSectionPref> prefs) =>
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
  Future<void> save(List<SimklSectionPref> prefs) async {
    sections.value = List.unmodifiable(prefs);
    try {
      await (await SharedPreferences.getInstance()).setString(prefKey, encode(prefs));
    } catch (_) {}
  }

  Future<void> reset() => save(defaults);

  static String encode(List<SimklSectionPref> prefs) => jsonEncode([for (final p in prefs) p.toJson()]);

  /// The saved list: unknown names are dropped, sections added since are put back where the
  /// default order has them.
  static List<SimklSectionPref> decode(String raw) {
    final out = <SimklSectionPref>[];
    final decoded = jsonDecode(raw);
    if (decoded is List) {
      for (final e in decoded) {
        if (e is! Map) continue;
        final type = SimklSectionType.values.asNameMap()[e['type']];
        if (type == null || out.any((p) => p.type == type)) continue;
        out.add(SimklSectionPref(type, visible: e['visible'] != false));
      }
    }
    for (final t in SimklSectionType.values) {
      if (out.any((p) => p.type == t)) continue;
      final before = SimklSectionType.values.indexOf(t);
      var at = out.length;
      for (var i = 0; i < out.length; i++) {
        if (SimklSectionType.values.indexOf(out[i].type) > before) {
          at = i;
          break;
        }
      }
      out.insert(at, SimklSectionPref(t));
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
