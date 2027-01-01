import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_cached.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart' show KitsuRatingSystem;
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media.dart' show KitsuDocument, kitsuAttrs;
import 'package:mywatchlist/services/api/Kitsu/kitsu_viewer.dart';

/// `TitleLanguagePreferenceEnum`: how Kitsu shows the titles of the account.
enum KitsuTitleLanguage {
  canonical('CANONICAL'),
  romanized('ROMANIZED'),
  localized('LOCALIZED');

  const KitsuTitleLanguage(this.graphql);
  final String graphql;

  static KitsuTitleLanguage? parse(Object? v) =>
      values.where((e) => e.graphql == '$v'.toUpperCase()).firstOrNull;
}

/// `SfwFilterPreferenceEnum`: where the account sees adult content.
enum KitsuSfwFilter {
  sfw('SFW'),
  nsfwSometimes('NSFW_SOMETIMES'),
  nsfwEverywhere('NSFW_EVERYWHERE');

  const KitsuSfwFilter(this.graphql);
  final String graphql;

  static KitsuSfwFilter? parse(Object? v) => values.where((e) => e.graphql == '$v'.toUpperCase()).firstOrNull;
}

extension KitsuRatingSystemGraphql on KitsuRatingSystem {
  /// `RatingSystemEnum` value.
  String get graphql => name.toUpperCase();
}

/// The display settings of the account, as `currentAccount` gives them.
@immutable
class KitsuAccountSettings {
  final KitsuTitleLanguage? titleLanguage;
  final KitsuRatingSystem? ratingSystem;
  final KitsuSfwFilter? sfwFilter;

  const KitsuAccountSettings({this.titleLanguage, this.ratingSystem, this.sfwFilter});

  factory KitsuAccountSettings.of(KitsuViewerData data) => KitsuAccountSettings(
        titleLanguage: KitsuTitleLanguage.parse(data.raw['titleLanguagePreference']),
        ratingSystem: data.ratingSystem,
        sfwFilter: KitsuSfwFilter.parse(data.raw['sfwFilterPreference']),
      );
}

/// What Kitsu can notify (`NotificationSetting.setting_type`).
enum KitsuNotificationType { mentions, replies, likes, follows, posts, reactionVotes, airing }

/// Where Kitsu sends a notification.
enum KitsuNotificationChannel { web, mobile, email }

/// One `notificationSettings` resource: one type and its channels.
@immutable
class KitsuNotificationSetting {
  final String id;
  final KitsuNotificationType type;
  final bool web;
  final bool mobile;
  final bool email;

  const KitsuNotificationSetting({
    required this.id,
    required this.type,
    this.web = false,
    this.mobile = false,
    this.email = false,
  });

  bool enabled(KitsuNotificationChannel channel) => switch (channel) {
        KitsuNotificationChannel.web => web,
        KitsuNotificationChannel.mobile => mobile,
        KitsuNotificationChannel.email => email,
      };

  KitsuNotificationSetting copyWith(KitsuNotificationChannel channel, bool on) => KitsuNotificationSetting(
        id: id,
        type: type,
        web: channel == KitsuNotificationChannel.web ? on : web,
        mobile: channel == KitsuNotificationChannel.mobile ? on : mobile,
        email: channel == KitsuNotificationChannel.email ? on : email,
      );

  static KitsuNotificationType? typeOf(Object? v) => switch ('$v') {
        'mentions' => KitsuNotificationType.mentions,
        'replies' => KitsuNotificationType.replies,
        'likes' => KitsuNotificationType.likes,
        'follows' => KitsuNotificationType.follows,
        'posts' => KitsuNotificationType.posts,
        'reaction_votes' || 'reactionVotes' => KitsuNotificationType.reactionVotes,
        'airing' => KitsuNotificationType.airing,
        _ => null,
      };

  static String attributeOf(KitsuNotificationChannel channel) => switch (channel) {
        KitsuNotificationChannel.web => 'webEnabled',
        KitsuNotificationChannel.mobile => 'mobileEnabled',
        KitsuNotificationChannel.email => 'emailEnabled',
      };

  static KitsuNotificationSetting? fromResource(Map<String, dynamic> r) {
    final a = kitsuAttrs(r);
    final type = typeOf(a['settingType']);
    final id = r['id'];
    if (type == null || id == null) return null;
    return KitsuNotificationSetting(
      id: '$id',
      type: type,
      web: a['webEnabled'] == true,
      mobile: a['mobileEnabled'] == true,
      email: a['emailEnabled'] == true,
    );
  }
}

/// The account settings the Kitsu API lets the app change: the display settings (title
/// language, rating system, adult content) through the GraphQL `account.update` mutation, and
/// the notification settings through JSON:API (`/notification-settings`).
///
/// Reads are shared and cached: the display settings are the [KitsuViewer] read every page
/// already makes, the notification settings one request kept an hour ([kitsuCached]). Each
/// change is one write; the page shows what Kitsu answers.
class KitsuAccountSettingsService {
  KitsuAccountSettingsService({KitsuGraphql? graphql, KitsuHttp? http, KitsuViewer? viewer, KitsuMemoryCache? cache})
      : _graphql = graphql,
        _http = http,
        _viewer = viewer,
        _cache = cache;

  static KitsuAccountSettingsService instance = KitsuAccountSettingsService();

  /// How old the notification settings may be.
  static const Duration maxAge = Duration(hours: 1);

  final KitsuGraphql? _graphql;
  final KitsuHttp? _http;
  final KitsuViewer? _viewer;
  final KitsuMemoryCache? _cache;
  KitsuGraphql get _gql => _graphql ?? KitsuGraphql.instance;
  KitsuHttp get _api => _http ?? KitsuHttp.instance;
  KitsuViewer get _me => _viewer ?? KitsuViewer.instance;
  KitsuMemoryCache get _memory => _cache ?? KitsuMemoryCache.instance;

  static const String updateDocument = 'mutation UpdateAccount(\$input: AccountUpdateInput!) '
      '{ account { update(input: \$input) { errors { __typename } result { ${KitsuViewer.selection} } } } }';

  /// The display settings ([force] reads Kitsu again).
  Future<KitsuAccountSettings> load({bool force = false}) async =>
      KitsuAccountSettings.of(await _me.get(force: force));

  /// Changes the display settings given (the others stay); answers what Kitsu saved.
  Future<KitsuAccountSettings> update({
    KitsuTitleLanguage? titleLanguage,
    KitsuRatingSystem? ratingSystem,
    KitsuSfwFilter? sfwFilter,
  }) async {
    final input = <String, Object?>{
      if (titleLanguage != null) 'preferredTitleLanguage': titleLanguage.graphql,
      if (ratingSystem != null) 'ratingSystem': ratingSystem.graphql,
      if (sfwFilter != null) 'sfwFilterPreference': sfwFilter.graphql,
    };
    if (input.isEmpty) return load();
    final response = await _gql.execute(updateDocument, variables: {'input': input}, auth: true);
    final payload = ((response.data['account'] as Map?)?['update']) as Map?;
    final errors = payload?['errors'];
    if (errors is List && errors.isNotEmpty) {
      final names = [for (final e in errors) if (e is Map) '${e['__typename']}'];
      if (names.contains('NotAuthenticatedError')) throw const KitsuSessionExpired();
      throw KitsuGraphqlError(names);
    }
    final result = payload?['result'];
    if (result is! Map<String, dynamic>) throw const KitsuGraphqlError(['no result']);
    // Every page reads the account from the viewer: it now holds what Kitsu saved.
    _me.put(result);
    return KitsuAccountSettings.of(KitsuViewerData(result));
  }

  static String _notifKey(String userId) => 'notification-settings:$userId';

  /// The notification settings of the account, in [KitsuNotificationType] order.
  Future<List<KitsuNotificationSetting>> notificationSettings({bool force = false}) async {
    final userId = await _me.id();
    return kitsuCached<List<KitsuNotificationSetting>>(
      _notifKey(userId),
      maxAge: maxAge,
      force: force,
      cache: _cache,
      load: () => _api.getJson('/notification-settings', auth: true, query: {
        'filter[userId]': userId,
        'page[limit]': '20',
      }),
      parse: parseNotificationSettings,
    );
  }

  static List<KitsuNotificationSetting> parseNotificationSettings(Object? json) {
    if (json is! Map<String, dynamic>) return const [];
    final list = [
      for (final r in KitsuDocument.from(json).data)
        if (KitsuNotificationSetting.fromResource(r) case final s?) s,
    ]..sort((a, b) => a.type.index.compareTo(b.type.index));
    return list;
  }

  /// Turns [channel] of [setting] on or off; answers the setting Kitsu saved.
  Future<KitsuNotificationSetting> setNotification(
    KitsuNotificationSetting setting,
    KitsuNotificationChannel channel,
    bool on,
  ) async {
    final json = await _api.patchJson('/notification-settings/${setting.id}', {
      'data': {
        'type': 'notificationSettings',
        'id': setting.id,
        'attributes': {KitsuNotificationSetting.attributeOf(channel): on},
      },
    });
    final doc = KitsuDocument.from(json);
    final saved = doc.data.isEmpty ? null : KitsuNotificationSetting.fromResource(doc.data.first);
    final result = saved ?? setting.copyWith(channel, on);
    // The kept list changes with it (memory now, the device copy is read again next time).
    final userId = await _me.id();
    final key = _notifKey(userId);
    final kept = _memory.peek<List<KitsuNotificationSetting>>(key);
    await _memory.forget(key);
    if (kept != null) {
      _memory.put(key, [for (final s in kept) s.id == result.id ? result : s]);
    }
    return result;
  }
}
