import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/user/Simkl/simkl_home_preferences.dart';

/// What the Simkl home shows: the layout, and whether the saved one has been read yet.
@immutable
class SimklHomeState {
  final SimklHomePreferences preferences;
  final bool loaded;

  const SimklHomeState(this.preferences, {this.loaded = false});

  @override
  bool operator ==(Object other) =>
      other is SimklHomeState && other.loaded == loaded && other.preferences == preferences;

  @override
  int get hashCode => Object.hash(preferences, loaded);
}

/// The Simkl home layout, shared by the home tab and the Simkl home settings. Each change is
/// saved at once ([SimklHomePreferences.storageKey]).
class SimklHomePreferencesCubit extends Cubit<SimklHomeState> {
  SimklHomePreferencesCubit() : super(SimklHomeState(SimklHomePreferences()));

  static SimklHomePreferencesCubit instance = SimklHomePreferencesCubit();

  /// Tests: a fresh cubit that reads the saved layout again.
  @visibleForTesting
  static void resetInstance() => instance = SimklHomePreferencesCubit();

  Future<void>? _loading;

  /// A change was made: a saved layout read after it must not replace it.
  bool _changed = false;

  /// Reads the saved layout once.
  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    final saved = await SimklHomePreferences.load();
    if (!isClosed && !_changed) emit(SimklHomeState(saved, loaded: true));
  }

  /// Shows [preferences] and saves them.
  Future<void> update(SimklHomePreferences preferences) async {
    _changed = true;
    _loading ??= Future<void>.value();
    emit(SimklHomeState(preferences, loaded: true));
    try {
      await preferences.save();
    } catch (e) {
      debugPrint('Simkl home preferences: $e');
    }
  }

  /// Back to the default layout.
  Future<void> reset() => update(SimklHomePreferences());
}
