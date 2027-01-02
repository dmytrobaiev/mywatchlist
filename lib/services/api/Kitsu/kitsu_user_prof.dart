/// The signed-in Kitsu user's name and avatar, read after the sign-in.
class KitsuUserProf {
  final String name;
  final String avatar;

  const KitsuUserProf({required this.name, required this.avatar});

  factory KitsuUserProf.fromJson(Map<String, dynamic> json) {
    final avatar = json['avatar'];
    return KitsuUserProf(
      name: json['name'] ?? '',
      avatar: (avatar is Map ? avatar['original'] : null) ?? '',
    );
  }
}
