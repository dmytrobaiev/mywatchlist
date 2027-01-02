import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/MAL/mal_clubs_api.dart';
import 'package:mywatchlist/services/api/MAL/models/club/club_data.dart';
import 'package:mywatchlist/widgets/forum/club_tiles.dart';
import 'package:mywatchlist/widgets/forum/forum_common.dart';
import 'package:mywatchlist/widgets/forum/forum_paged_list.dart';

/// A "view all" page of a club: every member, forum topic or comment, page by page.
class ClubViewAllScreen<T> extends StatelessWidget {
  final int clubId;

  /// MyAnimeList's name of the list: `members`, `forum` or `comments`.
  final String type;
  final String title;
  final int pageSize;
  final String emptyTitle;
  final String? emptyBody;
  final IconData emptyIcon;
  final Widget skeleton;
  final Widget Function(BuildContext context, T item) itemBuilder;

  const ClubViewAllScreen._({
    required this.clubId,
    required this.type,
    required this.title,
    required this.pageSize,
    required this.emptyTitle,
    this.emptyBody,
    required this.emptyIcon,
    this.skeleton = const ForumSkeleton(),
    required this.itemBuilder,
  });

  /// Every member, 36 per page. A tap opens the member's quick profile.
  static ClubViewAllScreen<ClubMember> members({
    required int clubId,
    String? clubTitle,
    Map<String, String> staffPositions = const {},
  }) =>
      ClubViewAllScreen<ClubMember>._(
        clubId: clubId,
        type: 'members',
        title: clubTitle == null ? S.current.Fc_Tab_Members : S.current.Fc_Members_Title(clubTitle),
        pageSize: 36,
        emptyTitle: S.current.Fc_Members_Empty,
        emptyIcon: Icons.groups_outlined,
        skeleton: const ForumSkeleton(count: 8, rowHeight: 64, round: true),
        // A member without a name is skipped here, not in the page, so the page keeps
        // MyAnimeList's size and the next offset stays right.
        itemBuilder: (context, member) => (member.username?.isEmpty ?? true)
            ? const SizedBox.shrink()
            : ClubMemberTile(member: member, position: staffPositions[member.username]),
      );

  /// Every forum topic, 50 per page.
  static ClubViewAllScreen<ClubForumTopic> topics({required int clubId, String? clubTitle}) =>
      ClubViewAllScreen<ClubForumTopic>._(
        clubId: clubId,
        type: 'forum',
        title: clubTitle == null ? S.current.Fc_Tab_Forums : S.current.Fc_Forums_Title(clubTitle),
        pageSize: 50,
        emptyTitle: S.current.Fc_Topics_Empty_Title,
        emptyBody: S.current.Fc_Topics_Empty_Body,
        emptyIcon: Icons.forum_outlined,
        itemBuilder: (context, topic) => ClubTopicTile(topic: topic),
      );

  /// Every comment, newest first, 20 per page.
  static ClubViewAllScreen<ClubComment> comments({
    required int clubId,
    String? clubTitle,
    Map<String, String> staffPositions = const {},
  }) =>
      ClubViewAllScreen<ClubComment>._(
        clubId: clubId,
        type: 'comments',
        title: clubTitle == null ? S.current.Fc_Tab_Comments : S.current.Fc_Comments_Title(clubTitle),
        pageSize: 20,
        emptyTitle: S.current.Fc_Comments_Empty,
        emptyIcon: Icons.chat_bubble_outline,
        skeleton: const ForumSkeleton(count: 5, rowHeight: 96, round: true),
        itemBuilder: (context, comment) =>
            ClubCommentTile(comment: comment, position: staffPositions[comment.by?.username]),
      );

  Future<List<T>> _fetch(int offset) async =>
      (await MalClubsApi().getClubViewAll(clubId, type, offset)).whereType<T>().toList();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: ForumPagedList<T>(
        fetch: _fetch,
        pageSize: pageSize,
        emptyTitle: emptyTitle,
        emptyBody: emptyBody,
        emptyIcon: emptyIcon,
        skeleton: skeleton,
        itemBuilder: itemBuilder,
      ),
    );
  }
}
