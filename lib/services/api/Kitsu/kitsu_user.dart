import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_media.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_user_prof.dart';

/// The signed-in Kitsu user's identity, read once at sign-in (`KitsuAuth`). The rest of the app
/// reads the account through `KitsuViewer`.
///
/// The request goes through [KitsuHttp], so tokens are refreshed and replayed by
/// `UserKitsuV2.sendAuthenticated` and no call builds its own Bearer header.
class KitsuUser {
  KitsuUser({KitsuHttp? http}) : _http = http;

  final KitsuHttp? _http;
  KitsuHttp get _client => _http ?? KitsuHttp.instance;

  /// The signed-in user's profile attributes (name, avatar…); throws when the request fails.
  Future<KitsuUserProf> getUserInfo() async {
    final json = await _client.getJson('/users', query: {'filter[self]': 'true'}, auth: true);
    final data = KitsuDocument.from(json).data;
    if (data.isEmpty) throw const KitsuHttpError(404);
    return KitsuUserProf.fromJson(kitsuAttrs(data.first));
  }
}
