import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/services/api/MAL/scrapper/html_parsers.dart';
import 'package:mywatchlist/services/api/MAL/scrapper/http_connect.dart';
import 'package:mywatchlist/utils/url_formatter.dart';

/// MyAnimeList pages the official API does not serve, read from their HTML.
class MalScraper {
  /// The news list at [animenewslink] (the latest news by default).
  Future<Map<String, dynamic>?> getAnimeNews(
      {String animenewslink = Constants.malnewsUrl}) {
    return HttpConnect.htmlPage(
      animenewslink,
      HtmlParsers.parseAnimeNewsOrFeatured,
    );
  }

  /// The featured articles list at [animefeaturedlink] (the latest by
  /// default).
  Future<Map<String, dynamic>?> getAnimeFeatured(
      {String animefeaturedlink = Constants.malfeaturedUrl}) {
    return HttpConnect.htmlPage(
      animefeaturedlink,
      HtmlParsers.parseAnimeNewsOrFeatured,
    );
  }

  /// One featured article (or a news item when [category] is `news`) by
  /// [id]; a featured article's URL also carries its [title].
  Future<Map<String, dynamic>?> getFeaturedArticle(int id, String? title,
      {String category = "featured"}) {
    String url = 'https://myanimelist.net/${Uri.encodeComponent(category)}/$id';
    if (category == 'featured' && title != null) {
      url = '$url/${title.formatForUrl()}';
    }
    return HttpConnect.htmlPage(
      url,
      (doc) => HtmlParsers.parseFeaturedArticle(doc, id, category: category),
    );
  }
}
