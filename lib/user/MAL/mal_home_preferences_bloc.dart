import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/MAL/mal_home_page_preferences.dart';
import 'package:mywatchlist/user/user_manager.dart';

// Events
abstract class HomePreferencesEvent {}

class LoadHomePreferencesEvent extends HomePreferencesEvent {
  final AccountType? tracker;

  LoadHomePreferencesEvent({this.tracker});
}

class SwitchHomeTrackerEvent extends HomePreferencesEvent {
  final AccountType tracker;

  SwitchHomeTrackerEvent(this.tracker);
}

class UpdateHomePreferencesEvent extends HomePreferencesEvent {
  final MalHomePreferences preferences;
  final AccountType? tracker;

  UpdateHomePreferencesEvent(this.preferences, {this.tracker});
}

class ResetHomePreferencesEvent extends HomePreferencesEvent {
  final AccountType? tracker;

  ResetHomePreferencesEvent({this.tracker});
}

// State
class HomePreferencesState {
  final MalHomePreferences preferences;
  final AccountType tracker;
  final bool isLoading;
  final String? error;

  HomePreferencesState({
    required this.preferences,
    this.tracker = AccountType.myanimelist,
    this.isLoading = false,
    this.error,
  });

  HomePreferencesState copyWith({
    MalHomePreferences? preferences,
    AccountType? tracker,
    bool? isLoading,
    String? error,
  }) {
    return HomePreferencesState(
      preferences: preferences ?? this.preferences,
      tracker: tracker ?? this.tracker,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

/// Manages home page layout preferences scoped to the active tracker.
///
/// Follows [UserManager.currentTracker] so switching accounts loads that
/// tracker's `home_preferences_v2:<tracker>` layout and every edit/reset writes
/// only to the active tracker's key.
class HomePreferencesBloc extends Bloc<HomePreferencesEvent, HomePreferencesState> {
  final UserManager _userManager;
  final Future<MalHomePreferences> Function(AccountType tracker) _loader;
  AccountType _activeTracker;
  AccountType _lastObservedUserTracker;
  int _epoch = 0;

  HomePreferencesBloc({
    UserManager? userManager,
    Future<MalHomePreferences> Function(AccountType tracker)? loader,
  })  : _userManager = userManager ?? UserManager.instance,
        _loader = loader ?? ((tracker) => MalHomePreferences.load(tracker: tracker)),
        _lastObservedUserTracker = (userManager ?? UserManager.instance).currentTracker,
        _activeTracker = MalHomePreferences.resolveTracker(
          (userManager ?? UserManager.instance).currentTracker,
        ),
        super(HomePreferencesState(
          preferences: MalHomePreferences.defaultsFor(
            MalHomePreferences.resolveTracker(
              (userManager ?? UserManager.instance).currentTracker,
            ),
          ),
          tracker: MalHomePreferences.resolveTracker(
            (userManager ?? UserManager.instance).currentTracker,
          ),
        )) {
    on<LoadHomePreferencesEvent>(_onLoadPreferences);
    on<SwitchHomeTrackerEvent>(_onSwitchTracker);
    on<UpdateHomePreferencesEvent>(_onUpdatePreferences);
    on<ResetHomePreferencesEvent>(_onResetPreferences);
    _userManager.addListener(_onUserManagerChanged);
  }

  void _onUserManagerChanged() {
    final observed = _userManager.currentTracker;
    if (observed == _lastObservedUserTracker || isClosed) return;
    _lastObservedUserTracker = observed;
    final next = MalHomePreferences.resolveTracker(observed);
    if (next == _activeTracker) return;
    add(SwitchHomeTrackerEvent(next));
  }

  @override
  Future<void> close() {
    _userManager.removeListener(_onUserManagerChanged);
    return super.close();
  }

  Future<void> _loadForTracker(
    AccountType target,
    Emitter<HomePreferencesState> emit,
  ) async {
    final epoch = ++_epoch;
    emit(state.copyWith(tracker: target, isLoading: true));

    try {
      final preferences = await _loader(target);
      if (epoch != _epoch || isClosed) return;
      emit(state.copyWith(
        preferences: preferences,
        tracker: target,
        isLoading: false,
      ));
    } catch (e) {
      debugPrint('HomePreferencesBloc load error (${target.name}): $e');
      if (epoch != _epoch || isClosed) return;
      emit(state.copyWith(
        tracker: target,
        isLoading: false,
        error: _safeError(() => S.current.Hlp_Err_Load, 'Failed to load home layout'),
      ));
    }
  }

  Future<void> _onLoadPreferences(
    LoadHomePreferencesEvent event,
    Emitter<HomePreferencesState> emit,
  ) async {
    final target = event.tracker != null
        ? MalHomePreferences.resolveTracker(event.tracker)
        : _activeTracker;
    _activeTracker = target;
    await _loadForTracker(target, emit);
  }

  Future<void> _onSwitchTracker(
    SwitchHomeTrackerEvent event,
    Emitter<HomePreferencesState> emit,
  ) async {
    final target = MalHomePreferences.resolveTracker(event.tracker);
    _activeTracker = target;
    await _loadForTracker(target, emit);
  }

  Future<void> _onUpdatePreferences(
    UpdateHomePreferencesEvent event,
    Emitter<HomePreferencesState> emit,
  ) async {
    final target = event.tracker != null
        ? MalHomePreferences.resolveTracker(event.tracker)
        : _activeTracker;
    final isCurrent = target == _activeTracker;
    final epoch = isCurrent ? ++_epoch : _epoch;
    if (isCurrent) {
      emit(state.copyWith(tracker: target, isLoading: true));
    }

    try {
      await event.preferences.save(tracker: target);
      if (!isCurrent || target != _activeTracker || epoch != _epoch || isClosed) return;
      emit(state.copyWith(
        preferences: event.preferences,
        tracker: target,
        isLoading: false,
      ));
    } catch (e) {
      debugPrint('HomePreferencesBloc save error (${target.name}): $e');
      if (!isCurrent || target != _activeTracker || epoch != _epoch || isClosed) return;
      emit(state.copyWith(
        tracker: target,
        isLoading: false,
        error: _safeError(() => S.current.Hlp_Err_Save, 'Failed to save home layout'),
      ));
    }
  }

  Future<void> _onResetPreferences(
    ResetHomePreferencesEvent event,
    Emitter<HomePreferencesState> emit,
  ) async {
    final target = event.tracker != null
        ? MalHomePreferences.resolveTracker(event.tracker)
        : _activeTracker;
    final isCurrent = target == _activeTracker;
    final epoch = isCurrent ? ++_epoch : _epoch;
    if (isCurrent) {
      emit(state.copyWith(tracker: target, isLoading: true));
    }

    try {
      final preferences = await MalHomePreferences.resetToDefault(tracker: target);
      if (!isCurrent || target != _activeTracker || epoch != _epoch || isClosed) return;
      emit(state.copyWith(
        preferences: preferences,
        tracker: target,
        isLoading: false,
      ));
    } catch (e) {
      debugPrint('HomePreferencesBloc reset error (${target.name}): $e');
      if (!isCurrent || target != _activeTracker || epoch != _epoch || isClosed) return;
      emit(state.copyWith(
        tracker: target,
        isLoading: false,
        error: _safeError(() => S.current.Hlp_Err_Reset, 'Failed to reset home layout'),
      ));
    }
  }

  static String _safeError(String Function() localized, String fallback) {
    try {
      return localized();
    } catch (_) {
      return fallback;
    }
  }
}