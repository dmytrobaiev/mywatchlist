import 'package:flutter/widgets.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:mywatchlist/data/repositories/app_storage_repository.dart';
import 'package:mywatchlist/data/services/user/accounts/active_tracker_session.dart';
import 'package:mywatchlist/data/services/user/language/language_bloc.dart';
import 'package:mywatchlist/data/services/user/preferences/preferences.dart';
import 'package:mywatchlist/data/services/user/user_manager.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:shared_preferences/shared_preferences.dart';

/// Isolated dependency container built specifically for WorkManager background
/// isolates (`runMalHubWorker`, `runAnilistWorker`, `runAiringWorker`,
/// `runWidgetsWorker`) so background tasks never depend on foreground UI trees
/// or ad-hoc global setup.
class BackgroundContainer {
  BackgroundContainer._({
    required this.prefs,
    required this.storage,
    required this.preferencesStore,
    required this.users,
    required this.activeTracker,
  });

  final SharedPreferences prefs;
  final AppStorageRepository storage;
  final PreferencesStore preferencesStore;
  final UserManager users;
  final ActiveTrackerSession activeTracker;

  /// Opens a fresh background container inside a WorkManager isolate.
  ///
  /// Reloads [SharedPreferences] so switches toggled by the foreground process
  /// are always visible, optionally loads `.env` and applies the saved locale.
  static Future<BackgroundContainer> open({
    Future<SharedPreferences> Function()? storageFactory,
    UserManager? users,
    ActiveTrackerSession? activeTracker,
    bool loadEnv = false,
    bool applyLanguage = true,
  }) async {
    WidgetsFlutterBinding.ensureInitialized();
    final prefs = await (storageFactory ?? SharedPreferences.getInstance)();
    await prefs.reload();
    if (loadEnv) {
      await dotenv.load(fileName: 'assets/.env');
    }
    if (applyLanguage) {
      final language = LanguageBloc(prefs: prefs);
      await language.applyCurrent();
      await language.close();
    }
    return BackgroundContainer._(
      prefs: prefs,
      storage: AppStorageRepository(prefs),
      preferencesStore: PreferencesStore(prefs),
      users: users ?? UserManager.instance,
      activeTracker: activeTracker ?? ActiveTrackerSession.current,
    );
  }

  /// Hydrates the active tracker into [activeTracker] for headless API clients.
  void bindActiveTracker(AccountType tracker) {
    activeTracker.setActive(tracker);
  }

  /// Releases resources owned by this background container.
  Future<void> dispose() async {
    // SharedPreferences & UserManager are process-scoped; nothing to tear down
    // today, kept async for future SQLite/HTTP client cleanup in isolates.
  }
}
