/// Represents the authentication response from the Anilist API.
/// This class encapsulates the data received after a successful authentication.
class AnilistAuthResponse {
  final String? tokenType;
  /// Seconds until [accessToken] expires.
  final int? expiresIn;
  final String? accessToken;
  final String? refreshToken;
  /// When this response was created.
  final DateTime? createdTime;

  /// Constructs an AnilistAuthResponse instance.
  ///
  /// All parameters are optional to allow for partial or empty responses.
  AnilistAuthResponse(
      {this.accessToken,
      this.expiresIn,
      this.refreshToken,
      this.tokenType,
      this.createdTime});

  /// Creates an AnilistAuthResponse instance from a JSON map.
  ///
  /// If the JSON is null, an empty AnilistAuthResponse is returned.
  /// The 'created_time' is parsed from the JSON if present, otherwise set to the current time.
  factory AnilistAuthResponse.fromJson(Map<String, dynamic>? json) {
    return json != null
        ? AnilistAuthResponse(
            accessToken: json["access_token"],
            expiresIn: json["expires_in"],
            tokenType: json["token_type"],
            createdTime: json["created_time"] != null
                ? (DateTime.tryParse(json["created_time"]))
                : DateTime.now(),
            refreshToken: json["refresh_token"])
        : AnilistAuthResponse();
  }

  /// Converts the AnilistAuthResponse instance to a JSON map.
  ///
  /// This method is useful for storing the authentication response or sending it in requests.
  Map<String, dynamic> toJson() {
    return {
      "access_token": accessToken,
      "expires_in": expiresIn,
      "token_type": tokenType,
      "refresh_token": refreshToken,
      "created_time": createdTime?.toString()
    };
  }
}
