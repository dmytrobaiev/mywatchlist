import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/user/preferences/app_preferences.dart';
import 'package:mywatchlist/user/preferences/content_preferences.dart';
import 'package:mywatchlist/user/preferences/general_preferences.dart';
import 'package:mywatchlist/user/preferences/list_preferences.dart';
import 'package:mywatchlist/user/preferences/notification_preferences.dart';
import 'package:mywatchlist/user/preferences/preferences_event.dart';
import 'package:mywatchlist/user/preferences/preferences_store.dart';
import 'package:mywatchlist/user/user_manager.dart';

/// App-wide DailyAL preferences, scoped per active tracker.
///
/// The state is the whole [AppPreferences]; it starts from the active tracker's saved values
/// synchronously so the first frame already uses them. Follows [UserManager.currentTracker]
/// so switching accounts immediately swaps tracker-scoped fields to the newly active tracker
/// while keeping app-scoped fields shared across all trackers.
class PreferencesBloc extends Bloc<PreferencesEvent, AppPreferences> {
  final PreferencesStore store;
  final UserManager _userManager;
  AccountType _activeTracker;
  AccountType _pendingTracker;
  AccountType _lastObservedUserTracker;
  int _trackerEpoch = 0;

  /// The tracker whose preferences [state] currently reflects ([AccountType.none] when no
  /// tracker is active).
  AccountType get activeTracker => _activeTracker;

  PreferencesBloc({
    required this.store,
    UserManager? userManager,
    AccountType? initialTracker,
  })  : _userManager = userManager ?? UserManager.instance,
        _lastObservedUserTracker = (userManager ?? UserManager.instance).currentTracker,
        _activeTracker =
            initialTracker ?? (userManager ?? UserManager.instance).currentTracker,
        _pendingTracker =
            initialTracker ?? (userManager ?? UserManager.instance).currentTracker,
        super(store.readFor(
          initialTracker ?? (userManager ?? UserManager.instance).currentTracker,
        )) {
    Preferences._bloc = this;
    on<PreferencesEvent>(
      _onEvent,
      // Process mutations and tracker switches sequentially so an in-flight write for
      // tracker A never interleaves with or overwrites a switch to tracker B.
      transformer: (events, mapper) => events.asyncExpand(mapper),
    );
    _userManager.addListener(_onUserManagerChanged);
  }

  void _onUserManagerChanged() {
    final observed = _userManager.currentTracker;
    if (observed == _lastObservedUserTracker || isClosed) return;
    _lastObservedUserTracker = observed;
    if (observed == _activeTracker && observed == _pendingTracker) return;
    _pendingTracker = observed;
    _trackerEpoch++;
    add(SwitchPreferencesTracker(observed));
  }

  Future<void> _onEvent(PreferencesEvent event, Emitter<AppPreferences> emit) {
    return switch (event) {
      GeneralPreferencesChanged(:final update) =>
        _apply(emit, state.copyWith(general: update(state.general))),
      ContentPreferencesChanged(:final update) =>
        _apply(emit, state.copyWith(content: update(state.content))),
      ListPreferencesChanged(:final update) =>
        _apply(emit, state.copyWith(list: update(state.list))),
      NotificationPreferencesChanged(:final update) =>
        _apply(emit, state.copyWith(notifications: update(state.notifications))),
      PreferencesReset() => _onReset(event, emit),
      PreferencesReloaded() => _onReload(emit),
      SwitchPreferencesTracker(:final tracker) => _onSwitchTracker(tracker, emit),
    };
  }

  Future<void> _apply(Emitter<AppPreferences> emit, AppPreferences next) async {
    if (next == state || isClosed) return;
    final targetTracker = _activeTracker;
    final epoch = _trackerEpoch;
    final previous = state;
    await store.writeFor(targetTracker, next, previous: previous);
    // Drop stale emits if the bloc closed or switched trackers while writing.
    if (isClosed ||
        targetTracker != _activeTracker ||
        targetTracker != _pendingTracker ||
        epoch != _trackerEpoch) {
      return;
    }
    emit(next);
  }

  Future<void> _onSwitchTracker(AccountType tracker, Emitter<AppPreferences> emit) async {
    if (isClosed) return;
    _trackerEpoch++;
    _activeTracker = tracker;
    _pendingTracker = tracker;
    emit(store.readFor(tracker));
  }

  Future<void> _onReload(Emitter<AppPreferences> emit) async {
    if (isClosed) return;
    emit(store.readFor(_activeTracker));
  }

  Future<void> _onReset(PreferencesReset event, Emitter<AppPreferences> emit) {
    const defaults = AppPreferences();
    bool all(PreferencesGroup group) => event.groups.isEmpty || event.groups.contains(group);
    return _apply(
      emit,
      AppPreferences(
        general: all(PreferencesGroup.general) ? defaults.general : state.general,
        content: all(PreferencesGroup.content) ? defaults.content : state.content,
        list: all(PreferencesGroup.list) ? defaults.list : state.list,
        notifications:
            all(PreferencesGroup.notifications) ? defaults.notifications : state.notifications,
      ),
    );
  }

  @override
  Future<void> close() {
    _userManager.removeListener(_onUserManagerChanged);
    if (identical(Preferences._bloc, this)) Preferences._bloc = null;
    return super.close();
  }
}

/// Read access for code without a `BuildContext` (services, API clients, notification
/// scheduling): `Preferences.current.general.nsfw`, `Preferences.content.timezone`…
///
/// Widgets read the bloc instead (`context.select((PreferencesBloc b) => b.state.general.nsfw)`)
/// so they rebuild on change. Before the bloc exists (tests, a background isolate) the
/// defaults are returned; a background isolate reads `PreferencesStore(...).readFor(tracker)`
/// instead.
abstract final class Preferences {
  static PreferencesBloc? _bloc;

  /// The running bloc, to send an event from non-widget code; null before `main` created it.
  static PreferencesBloc? get bloc => _bloc;

  static AppPreferences get current => _bloc?.state ?? const AppPreferences();
  static GeneralPreferences get general => current.general;
  static ContentPreferences get content => current.content;
  static ListPreferences get list => current.list;
  static NotificationPreferences get notifications => current.notifications;

  /// Forgets the registered bloc (tests).
  @visibleForTesting
  static void reset() => _bloc = null;
}
