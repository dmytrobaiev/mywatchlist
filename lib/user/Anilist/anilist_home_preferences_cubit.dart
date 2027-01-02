import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/user/Anilist/anilist_home_preferences.dart';

/// What the AniList home shows: the layout, and whether the saved one has been read yet.
@immutable
class AnilistHomeState {
  final AnilistHomePreferences preferences;
  final bool loaded;

  const AnilistHomeState(this.preferences, {this.loaded = false});

  @override
  bool operator ==(Object other) =>
      other is AnilistHomeState && other.loaded == loaded && other.preferences == preferences;

  @override
  int get hashCode => Object.hash(preferences, loaded);
}

/// The AniList home layout, shared by the home tab and the AniList home settings. Each change is
/// saved at once ([AnilistHomePreferences.storageKey]).
class AnilistHomePreferencesCubit extends Cubit<AnilistHomeState> {
  AnilistHomePreferencesCubit() : super(AnilistHomeState(AnilistHomePreferences()));

  static AnilistHomePreferencesCubit instance = AnilistHomePreferencesCubit();

  /// Tests: a fresh cubit that reads the saved layout again.
  @visibleForTesting
  static void resetInstance() => instance = AnilistHomePreferencesCubit();

  Future<void>? _loading;

  /// A change was made: a saved layout read after it must not replace it.
  bool _changed = false;

  /// Reads the saved layout once.
  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    final saved = await AnilistHomePreferences.load();
    if (!isClosed && !_changed) emit(AnilistHomeState(saved, loaded: true));
  }

  /// Shows [preferences] and saves them.
  Future<void> update(AnilistHomePreferences preferences) async {
    _changed = true;
    _loading ??= Future<void>.value();
    emit(AnilistHomeState(preferences, loaded: true));
    try {
      await preferences.save();
    } catch (e) {
      debugPrint('AniList home preferences: $e');
    }
  }

  /// Back to the default layout.
  Future<void> reset() => update(AnilistHomePreferences());
}
