import 'package:flutter/foundation.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;

/// Single-source-of-truth holder for the active Main Tracker selection,
/// replacing the retired duplicate `AccountManager` and
/// `AccountManagerSingleton` classes.
///
/// Owned by `AccountBloc` in the foreground (and provided via
/// `RepositoryProvider<ActiveTrackerSession>` in `main.dart`) and hydrated via
/// `BackgroundContainer` in WorkManager background isolates.
class ActiveTrackerSession extends ChangeNotifier {
  ActiveTrackerSession({AccountType initial = AccountType.none})
      : _active = initial;

  /// Shared bridge for headless API clients (`MalApi`) and background isolates
  /// that have no `BuildContext`. Foreground UI reads `AccountBloc` or injects
  /// [ActiveTrackerSession] from `RepositoryProvider`.
  static final ActiveTrackerSession current = ActiveTrackerSession();

  AccountType _active;

  AccountType get active => _active;

  void setActive(AccountType next) {
    if (_active == next) return;
    _active = next;
    notifyListeners();
  }

  /// Resets [active] to [AccountType.none] if [tracker] was the active tracker
  /// and just signed out.
  void clearIf(AccountType tracker) {
    if (_active != tracker) return;
    _active = AccountType.none;
    notifyListeners();
  }
}
