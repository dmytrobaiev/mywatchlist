/// The preferences contract: every DailyAL preference, typed and persisted.
///
/// - State: `PreferencesBloc` (provided in `main.dart`), state = [AppPreferences].
/// - Change: `context.read<PreferencesBloc>().add(GeneralPreferencesChanged((p) => p.copyWith(nsfw: true)))`.
/// - Read in a widget: `context.select((PreferencesBloc b) => b.state.content.hideScore)`.
/// - Read elsewhere: `Preferences.current`, `Preferences.general.nsfw`, `Preferences.content.timezone`.
library;

export 'package:mywatchlist/data/services/user/preferences/app_preferences.dart';
export 'package:mywatchlist/data/services/user/preferences/content_preferences.dart';
export 'package:mywatchlist/data/services/user/preferences/general_preferences.dart';
export 'package:mywatchlist/data/services/user/preferences/list_preferences.dart';
export 'package:mywatchlist/data/services/user/preferences/notification_preferences.dart';
export 'package:mywatchlist/data/services/user/preferences/preferences_bloc.dart';
export 'package:mywatchlist/data/services/user/preferences/preferences_event.dart';
export 'package:mywatchlist/data/services/user/preferences/preferences_store.dart';
