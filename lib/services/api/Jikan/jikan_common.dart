import 'package:mywatchlist/services/api/Jikan/jikan_json.dart';

/// Paging of a Jikan list answer.
class Pagination {
  final int? lastVisiblePage;
  final bool? hasNextPage;

  Pagination({
    this.lastVisiblePage,
    this.hasNextPage,
  });

  factory Pagination.fromJson(Map<String, dynamic>? json) {
    if (json == null) return Pagination(hasNextPage: false);
    return Pagination(
      lastVisiblePage: jikanLastVisiblePage(json),
      hasNextPage: jikanHasNextPage(json),
    );
  }
}

/// A MyAnimeList user as Jikan describes one (reviews, list updates).
class User {
  final String? username;
  final String? url;
  final Images? images;

  User({
    this.username,
    this.url,
    this.images,
  });

  factory User.fromJson(Map<String, dynamic> json) {
    final imgUrl = jikanStr(json['imageUrl'] ?? json['image_url']);
    return User(
      username: json['username'] as String?,
      url: json['url'] as String?,
      images: (json['images'] != null || imgUrl != null)
          ? Images.fromAny(json['images'], fallbackImageUrl: imgUrl)
          : null,
    );
  }

  /// The author of a review or list update: a nested `user` object, or the
  /// flat `username` / `image_url` fields of the other sources. Null without
  /// either.
  static User? fromEntry(Map<String, dynamic> json) {
    final nested = jikanMap(json['user']);
    if (nested != null) return User.fromJson(nested);
    final username = jikanStr(json['username']);
    if (username == null) return null;
    final avatar = jikanStr(json['imageUrl'] ?? json['image_url']);
    return User(
      username: username,
      url: 'https://myanimelist.net/profile/${Uri.encodeComponent(username)}',
      images: avatar != null ? Images(jpg: ImageFormat(imageUrl: avatar)) : null,
    );
  }
}

/// The pictures of a Jikan user.
class Images {
  final ImageFormat? jpg;
  final ImageFormat? webp;

  Images({this.jpg, this.webp});

  factory Images.fromJson(Map<String, dynamic> json) => Images.fromAny(json);

  factory Images.fromAny(Object? raw, {String? fallbackImageUrl}) {
    final map = jikanMap(raw);
    if (map != null && (map['jpg'] != null || map['webp'] != null)) {
      return Images(
        jpg: jikanMap(map['jpg']) != null
            ? ImageFormat.fromJson(jikanMap(map['jpg'])!)
            : null,
        webp: jikanMap(map['webp']) != null
            ? ImageFormat.fromJson(jikanMap(map['webp'])!)
            : null,
      );
    }
    final sizes = jikanImageSizes(raw, fallbackImageUrl: fallbackImageUrl);
    final url = sizes.medium ?? sizes.large ?? sizes.small;
    return Images(jpg: url != null ? ImageFormat(imageUrl: url) : null);
  }
}

class ImageFormat {
  final String? imageUrl;

  ImageFormat({this.imageUrl});

  factory ImageFormat.fromJson(Map<String, dynamic> json) {
    return ImageFormat(
      imageUrl: jikanStr(json['image_url'] ?? json['imageUrl'] ?? json['medium']),
    );
  }
}
