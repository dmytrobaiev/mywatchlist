import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;

/// One shortcut of a long press on the app icon: its [payload] is routed like a notification
/// tap (`AppRoutes.openFromNotification`).
@immutable
class AppShortcut {
  final String id;
  final String label;
  final String payload;

  const AppShortcut(this.id, this.label, this.payload);

  Map<String, String> toMap() => {'id': id, 'label': label, 'payload': payload};

  @override
  bool operator ==(Object other) =>
      other is AppShortcut && other.id == id && other.label == label && other.payload == payload;

  @override
  int get hashCode => Object.hash(id, label, payload);
}

/// Payloads of the shortcuts, read by `NotificationRoute.parse`.
abstract final class ShortcutPayload {
  static const myList = 'mylist';
  static const calendar = 'calendar';
  static const search = 'search';
  static const messages = 'messages';
}

/// The shortcuts of [tracker]'s app (#421): its list, calendar and search; MyAnimeList adds its
/// messages. Each opens the active tracker's own page.
List<AppShortcut> shortcutsFor(AccountType tracker) {
  if (tracker == AccountType.none) return const [];
  final s = S.current;
  return [
    AppShortcut('mylist', s.Shc_My_List, ShortcutPayload.myList),
    AppShortcut('calendar', s.Calendar, ShortcutPayload.calendar),
    AppShortcut('search', s.Search, ShortcutPayload.search),
    if (tracker == AccountType.myanimelist) AppShortcut('messages', s.Shc_Messages, ShortcutPayload.messages),
  ];
}

/// Sends the shortcuts to Android when they change (tracker or language).
class AppShortcuts {
  AppShortcuts._();
  static final AppShortcuts instance = AppShortcuts._();

  static const _channel = MethodChannel('com.teen.mywatchlist/home_widgets');

  List<AppShortcut>? _sent;

  /// Sets [tracker]'s shortcuts; nothing when they are the ones already sent.
  Future<void> sync(AccountType tracker) async {
    if (kIsWeb || !Platform.isAndroid) return;
    final items = shortcutsFor(tracker);
    if (listEquals(items, _sent)) return;
    _sent = items;
    try {
      await _channel.invokeMethod<void>('setShortcuts', [for (final i in items) i.toMap()]);
    } catch (e) {
      _sent = null;
      debugPrint('App shortcuts not set: $e');
    }
  }
}
