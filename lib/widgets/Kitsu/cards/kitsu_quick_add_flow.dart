import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType, showToast;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart' show KitsuMediaKind;
import 'package:mywatchlist/services/api/Kitsu/kitsu_library.dart' show KitsuLibrary;
import 'package:mywatchlist/user/Kitsu/kitsu_list_statuses.dart';
import 'package:mywatchlist/user/Kitsu/kitsu_quick_add.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/user_manager.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_entry_sheet.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_my_library.dart';
import 'package:mywatchlist/widgets/common/tracker_add_status.dart';

/// What a title card knows of its Kitsu title: enough to show it, add it and open the Kitsu edit
/// sheet on it.
@immutable
class KitsuCardTitle {
  /// Kitsu id of the anime or manga.
  final int id;

  /// `anime` or `manga`.
  final String category;
  final String title;
  final String? posterUrl;

  /// Kitsu's subtype (`TV`, `movie`, `manga`, `novel`…), when known.
  final String? subtype;

  /// Episodes (anime) or chapters (manga), 0 when unknown.
  final int total;

  const KitsuCardTitle({
    required this.id,
    required this.category,
    required this.title,
    this.posterUrl,
    this.subtype,
    this.total = 0,
  });

  bool get isAnime => category != 'manga';

  KitsuMediaKind get kind => isAnime ? KitsuMediaKind.anime : KitsuMediaKind.manga;

  /// `category:id`, the key of the title's corner.
  String get key => '$category:$id';
}

/// Opens the Kitsu edit sheet on [title] ([entry] = the user's entry, null = not in the library).
typedef KitsuCardEditor = Future<KitsuEntryResult?> Function(
    BuildContext context, KitsuCardTitle title, KitsuMyEntry? entry);

/// What the title cards use to read and write the Kitsu library. The app's singletons by
/// default; tests put a [KitsuCardScope] above the cards.
class KitsuCardEnvironment {
  KitsuCardEnvironment({
    bool Function()? signedIn,
    KitsuMyLibrary? library,
    ListStatusCache? cache,
    Future<KitsuQuickAddAction> Function()? quickAdd,
    this.editor,
  })  : _signedIn = signedIn,
        _library = library,
        _cache = cache,
        _quickAdd = quickAdd;

  final bool Function()? _signedIn;
  final KitsuMyLibrary? _library;
  final ListStatusCache? _cache;
  final Future<KitsuQuickAddAction> Function()? _quickAdd;

  /// Replaces the Kitsu edit sheet (tests).
  final KitsuCardEditor? editor;

  bool get signedIn => _signedIn?.call() ?? UserManager.instance.isAuthenticated(AccountType.kitsu);
  KitsuMyLibrary get library => _library ?? KitsuMyLibrary.instance;
  ListStatusCache get cache => _cache ?? ListStatusCache.instance;

  /// What "+" does on a title off the library ([KitsuQuickAdd] by default).
  Future<KitsuQuickAddAction> quickAddAction() => (_quickAdd ?? KitsuQuickAdd.load)();

  static final KitsuCardEnvironment fallback = KitsuCardEnvironment();
}

/// Puts a [KitsuCardEnvironment] above title cards (tests, or a page with its own services).
class KitsuCardScope extends InheritedWidget {
  const KitsuCardScope({super.key, required this.environment, required super.child});

  final KitsuCardEnvironment environment;

  static KitsuCardEnvironment of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<KitsuCardScope>()?.environment ?? KitsuCardEnvironment.fallback;

  @override
  bool updateShouldNotify(KitsuCardScope oldWidget) => !identical(environment, oldWidget.environment);
}

/// The titles with an add or an edit on the way (`category:id`): one at a time per title.
final ValueNotifier<Set<String>> kitsuCardBusy = ValueNotifier(const {});

bool _start(String key) {
  if (kitsuCardBusy.value.contains(key)) return false;
  kitsuCardBusy.value = {...kitsuCardBusy.value, key};
  return true;
}

void _end(String key) {
  if (!kitsuCardBusy.value.contains(key)) return;
  kitsuCardBusy.value = {...kitsuCardBusy.value}..remove(key);
}

/// Keeps what was saved for [t] in the status every card shows.
void _remember(KitsuCardEnvironment env, KitsuCardTitle t, KitsuMyEntry entry) => KitsuListStatuses.put(
      t.id,
      category: t.category,
      status: entry.status,
      score: entry.isRated ? KitsuLibrary.scoreOfTwenty(entry.rating!) : 0,
      progress: entry.progress,
      repeating: entry.reconsuming,
      cache: env.cache,
    );

void _say(ScaffoldMessengerState? messenger, String message) {
  if (messenger != null && messenger.mounted) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  } else {
    showToast(message).ignore();
  }
}

Future<KitsuEntryResult?> _openSheet(BuildContext context, KitsuCardTitle t, KitsuMyEntry? entry) =>
    showKitsuEntrySheet(
      context,
      kind: t.kind,
      mediaId: '${t.id}',
      title: t.title,
      total: t.total,
      initial: entry,
      // The entry was just read: the sheet asks nothing more.
      load: false,
    );

/// The corner of a Kitsu title card. A title in the library opens the Kitsu edit sheet; a title
/// off it is added at once with the status picked for added titles, or opens the sheet, as
/// [KitsuQuickAdd] says. Nothing is written blindly: the user's entry of the title is read first
/// (one small request), a title already in the library is only shown with its status. A failed
/// add says so and changes nothing. One action at a time per title.
Future<void> kitsuAddOrEdit(BuildContext context, KitsuCardTitle t, {KitsuCardEnvironment? environment}) async {
  final env = environment ?? KitsuCardScope.of(context);
  if (!env.signedIn) return;
  final key = t.key;
  if (!_start(key)) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final cache = env.cache;
  final previous = cache.entryOf(t.id, category: t.category, tracker: AccountType.kitsu);
  try {
    final action = previous == null ? await env.quickAddAction() : KitsuQuickAddAction.openSheet;
    final addNow = previous == null && action == KitsuQuickAddAction.addToList;
    final addStatus = TrackerAddStatus.of(AccountType.kitsu, anime: t.isAnime);
    if (addNow) {
      // At once on the card; rolled back below when Kitsu says otherwise.
      HapticFeedback.lightImpact();
      KitsuListStatuses.put(t.id, category: t.category, status: addStatus, cache: cache);
    }
    final current = await env.library.entryOf(t.kind, '${t.id}');
    if (addNow) {
      if (current != null) {
        // Already in the library (added elsewhere): show it, write nothing.
        _remember(env, t, current);
        return;
      }
      _remember(env, t, await env.library.add(t.kind, '${t.id}', addStatus));
      return;
    }
    if (current != null) {
      _remember(env, t, current);
    } else if (previous != null) {
      // The card knew a status Kitsu no longer has.
      KitsuListStatuses.remove(t.id, t.category, cache: cache);
    }
    if (!context.mounted) return;
    _end(key);
    final result = await (env.editor ?? _openSheet)(context, t, current);
    switch (result) {
      case null:
        return;
      case KitsuEntrySaved(entry: final saved):
        _remember(env, t, saved);
      case KitsuEntryRemoved():
        KitsuListStatuses.remove(t.id, t.category, cache: cache);
    }
  } catch (e) {
    if (previous != null) {
      cache.put(t.id, previous, category: t.category, tracker: AccountType.kitsu);
    } else if (cache.entryOf(t.id, category: t.category, tracker: AccountType.kitsu) != null) {
      KitsuListStatuses.remove(t.id, t.category, cache: cache);
    }
    _say(messenger, S.current.Kr_Save_Failed);
  } finally {
    _end(key);
  }
}
