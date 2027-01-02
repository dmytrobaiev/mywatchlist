import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/user/accounts/account_status.dart';

/// In-memory mirror of the active account for code that has no `BuildContext`.
///
/// `AccountBloc` is the single owner of the selection (and the only writer of the saved
/// value): it calls [mirror] on every change. Every tracker's `clear()` calls [clear], which
/// only drops the mirror when the active tracker really lost its session.
class AccountManager with ChangeNotifier {
  static final AccountManager _instance = AccountManager._internal();

  factory AccountManager() {
    return _instance;
  }

  AccountManager._internal();

  static AccountManager get instance => _instance;

  AccountType _selectedAccountType = AccountType.none;

  AccountType get selectedAccountType => _selectedAccountType;

  /// Called by `AccountBloc` when the active account changes.
  void mirror(AccountType type) {
    if (_selectedAccountType == type) return;
    _selectedAccountType = type;
    notifyListeners();
  }

  /// A tracker signed out: the mirror resets only when the active tracker is no longer
  /// connected nor waiting to sign in again (another tracker's sign out keeps it).
  void clear() {
    final selected = _selectedAccountType;
    if (selected != AccountType.none &&
        trackerStatus(selected) == TrackerStatus.disconnected) {
      _selectedAccountType = AccountType.none;
    }
    notifyListeners();
  }
}
