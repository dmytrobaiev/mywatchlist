import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_feed.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:mywatchlist/widgets/Kitsu/feed/kitsu_comment_tile.dart';
import 'package:mywatchlist/widgets/Kitsu/feed/kitsu_feed_parts.dart';
import 'package:mywatchlist/widgets/Kitsu/feed/kitsu_social_ui.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_open.dart';

/// What changed on a post page, for the feed it was opened from.
typedef KitsuPostChange = ({String? likeId, int likes, int comments, bool deleted});

/// Opens post [postId]; what the user changes there (like, comments, delete) shows in
/// [controller]'s list when they come back.
Future<void> openKitsuPost(BuildContext context, String postId, {KitsuFeed? feed, KitsuFeedController? controller}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => KitsuPostPage(
        postId: postId,
        feed: feed,
        onChanged: controller == null
            ? null
            : (change) {
                if (change.deleted) {
                  controller.remove(postId);
                } else {
                  controller.setLike(postId, change.likeId, change.likes);
                  controller.setComments(postId, change.comments);
                }
              },
      ),
    ));

/// A Kitsu post in MyAnimeList's forum thread look (the AniList app's thread page): author, the
/// title it is about, the text, the counts and the like, then the comments oldest first, page by
/// page, each with its replies on a guide line (the first five come with the page, the others on
/// a tap). Signed in: like the post and the comments, comment, reply, delete one's own.
class KitsuPostPage extends StatefulWidget {
  final String postId;

  /// Source of the data; defaults to the shared Kitsu client.
  final KitsuFeed? feed;
  final void Function(KitsuPostChange change)? onChanged;
  const KitsuPostPage({super.key, required this.postId, this.feed, this.onChanged});

  @override
  State<KitsuPostPage> createState() => _KitsuPostPageState();
}

class _KitsuPostPageState extends State<KitsuPostPage> {
  late final KitsuFeed _feed = widget.feed ?? KitsuFeed();
  KitsuFeedService get _service => _feed.service;

  KitsuPost? _post;
  final List<KitsuComment> _comments = [];

  /// Replies read past the first five, by comment id, and whether more follow.
  final Map<String, List<KitsuComment>> _more = {};
  final Map<String, bool> _moreHasNext = {};
  final Set<String> _moreLoading = {};
  final Set<String> _folded = {};

  /// Like id by comment id, and the like counts changed here.
  final Map<String, String> _likes = {};
  final Map<String, int> _likeCounts = {};
  String? _postLike;
  int _postLikes = 0;
  int _commentCount = 0;
  String? _viewerId;

  KitsuPageArgs? _next;
  bool _loading = false;
  bool _loaded = false;
  bool _failed = false;
  bool _moreFailed = false;
  bool _gone = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _service.viewerId().then((id) {
      if (mounted && id != _viewerId) setState(() => _viewerId = id);
    });
    _load(const KitsuPageArgs());
  }

  void _notify({bool deleted = false}) =>
      widget.onChanged?.call((likeId: _postLike, likes: _postLikes, comments: _commentCount, deleted: deleted));

  Future<void> _load(KitsuPageArgs page, {bool force = false}) async {
    final first = page.after == null;
    if (_loading && !first) return;
    final generation = first ? ++_generation : _generation;
    setState(() {
      _loading = true;
      _failed = false;
      _moreFailed = false;
    });
    try {
      final thread = await _feed.thread(widget.postId, page, force);
      if (!mounted || generation != _generation) return;
      if (thread == null) {
        _gone = true;
      } else {
        if (first) {
          _post = thread.post;
          _postLikes = thread.post.likes;
          _commentCount = thread.post.comments;
          _comments.clear();
          _more.clear();
          _moreHasNext.clear();
        }
        final known = _comments.map((c) => c.id).toSet();
        final added = thread.comments.nodes.where((c) => known.add(c.id)).toList();
        _comments.addAll(added);
        _next = thread.comments.nextPage();
        _readLikes(first ? thread.post : null, added, force: force);
      }
      _loaded = true;
    } catch (_) {
      if (!mounted || generation != _generation) return;
      if (first) {
        _failed = true;
      } else {
        _moreFailed = true;
      }
    }
    if (mounted && generation == _generation) setState(() => _loading = false);
  }

  /// The signed-in user's likes of [post] and of [comments] (and their first replies).
  Future<void> _readLikes(KitsuPost? post, List<KitsuComment> comments, {bool force = false}) async {
    if (!_service.signedIn) return;
    final ids = [
      for (final c in comments) ...[c.id, for (final r in c.replies) r.id],
    ];
    try {
      final results = await Future.wait([
        if (post != null) _service.postLikes([post.id], force: force),
        for (var i = 0; i < ids.length; i += 20)
          _service.commentLikes(ids.sublist(i, i + 20 > ids.length ? ids.length : i + 20), force: force),
      ]);
      if (!mounted) return;
      setState(() {
        var rest = results;
        if (post != null) {
          _postLike = results.first[post.id];
          rest = results.skip(1).toList();
        }
        for (final r in rest) {
          _likes.addAll(r);
        }
      });
    } catch (_) {
      // The hearts stay empty; a tap still likes.
    }
  }

  Future<void> _loadReplies(KitsuComment c) async {
    if (!_moreLoading.add(c.id)) return;
    setState(() {});
    final shown = c.replies.length + (_more[c.id]?.length ?? 0);
    try {
      final page = await _service.replies(c.id, offset: shown);
      if (!mounted) return;
      final known = {for (final r in c.replies) r.id, for (final r in _more[c.id] ?? const <KitsuComment>[]) r.id};
      final added = page.replies.where((r) => known.add(r.id)).toList();
      setState(() {
        (_more[c.id] ??= []).addAll(added);
        _moreHasNext[c.id] = page.hasMore && added.isNotEmpty;
      });
      _readLikes(null, added);
    } catch (e) {
      if (mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(kitsuErrorText(e))));
    } finally {
      _moreLoading.remove(c.id);
      if (mounted) setState(() {});
    }
  }

  List<KitsuComment> _repliesOf(KitsuComment c) => [...c.replies, ...?_more[c.id]];

  int _hiddenReplies(KitsuComment c) {
    final shown = _repliesOf(c).length;
    if (_moreHasNext[c.id] == false) return 0;
    return c.repliesCount > shown ? c.repliesCount - shown : 0;
  }

  /// Visible rows: comment, its replies unless folded, then its "more replies" row.
  List<Object> get _rows {
    final rows = <Object>[];
    for (final c in _comments) {
      rows.add((c, 0));
      if (_folded.contains(c.id)) continue;
      for (final r in _repliesOf(c)) {
        rows.add((r, 1));
      }
      if (_hiddenReplies(c) > 0) rows.add(c);
    }
    return rows;
  }

  Future<void> _comment({KitsuComment? parent}) async {
    final s = S.of(context);
    await showKitsuComposer(
      context,
      service: _service,
      title: parent == null ? s.Kso_Send_Comment : s.Kso_Reply_To(parent.author.name),
      sendLabel: parent == null ? s.Kso_Send_Comment : s.Als_Reply,
      hint: s.Kso_Write_Comment,
      submit: (draft) async {
        final saved = await _service.createComment(postId: widget.postId, content: draft.text, parentId: parent?.id);
        if (!mounted) return;
        setState(() {
          if (parent == null) {
            _comments.add(saved);
          } else {
            _folded.remove(parent.id);
            (_more[parent.id] ??= []).add(saved);
          }
          _commentCount++;
        });
        _notify();
      },
    );
  }

  Future<void> _deleteComment(KitsuComment c, {KitsuComment? parent}) async {
    if (!await confirmKitsuDelete(context, S.of(context).Kso_Delete_Comment) || !mounted) return;
    final done = await runKitsuWrite(context, _service, () async {
      await _service.deleteComment(c.id, postId: widget.postId, parentId: parent?.id);
      return true;
    });
    if (done != true || !mounted) return;
    setState(() {
      if (parent == null) {
        _comments.removeWhere((x) => x.id == c.id);
      } else {
        final i = _comments.indexWhere((x) => x.id == parent.id);
        if (i >= 0) {
          final p = _comments[i];
          _comments[i] = KitsuComment(
            id: p.id,
            content: p.content,
            contentHtml: p.contentHtml,
            createdAt: p.createdAt,
            author: p.author,
            likes: p.likes,
            repliesCount: p.repliesCount > 0 ? p.repliesCount - 1 : 0,
            replies: [for (final r in p.replies) if (r.id != c.id) r],
          );
        }
        _more[parent.id]?.removeWhere((x) => x.id == c.id);
      }
      _commentCount = _commentCount > 0 ? _commentCount - 1 : 0;
    });
    _notify();
  }

  Future<void> _deletePost() async {
    final s = S.of(context);
    if (!await confirmKitsuDelete(context, s.Kso_Delete_Post) || !mounted) return;
    final done = await runKitsuWrite(context, _service, () async {
      await _service.deletePost(widget.postId);
      return true;
    });
    if (done != true || !mounted) return;
    _notify(deleted: true);
    Navigator.of(context).maybePop();
  }

  void _likeComment(KitsuComment c) => toggleKitsuLike(
        context,
        service: _service,
        likeId: _likes[c.id],
        count: _likeCounts[c.id] ?? c.likes,
        like: () => _service.likeComment(c.id),
        unlike: _service.unlikeComment,
        apply: (id, count) => setState(() {
          if (id == null) {
            _likes.remove(c.id);
          } else {
            _likes[c.id] = id;
          }
          _likeCounts[c.id] = count;
        }),
      );

  void _likePost() => toggleKitsuLike(
        context,
        service: _service,
        likeId: _postLike,
        count: _postLikes,
        like: () => _service.likePost(widget.postId),
        unlike: _service.unlikePost,
        apply: (id, count) {
          setState(() {
            _postLike = id;
            _postLikes = count;
          });
          if (id != '') _notify();
        },
      );

  Future<void> _refresh() => _load(const KitsuPageArgs(), force: true);

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final post = _post;
    final url = KitsuFeed.postUrl(widget.postId);
    final Widget body;
    if (_failed) {
      body = KitsuStateMessage(
        icon: Icons.cloud_off_outlined,
        title: s.Kc_Error_Title,
        actionLabel: s.Kc_Retry,
        onAction: () => _load(const KitsuPageArgs()),
      );
    } else if (_gone) {
      body = KitsuStateMessage(icon: Icons.delete_outline, title: s.Kc_Post_Deleted);
    } else if (!_loaded || post == null) {
      body = const KitsuSkeleton(count: 6);
    } else {
      body = _content(context, post);
    }
    final mine = post != null && _viewerId != null && post.author.id == _viewerId;
    return Scaffold(
      appBar: AppBar(
        title: Text(s.Kc_Post_Title),
        actions: [
          PopupMenuButton<int>(
            tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
            onSelected: (v) async {
              switch (v) {
                case 0:
                  await Clipboard.setData(ClipboardData(text: url));
                  if (context.mounted) {
                    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(s.Als_Link_Copied)));
                  }
                case 1:
                  await openLink(context, url, confirm: false);
                case 2:
                  await _deletePost();
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 0, child: Text(s.Als_Copy_Link)),
              PopupMenuItem(value: 1, child: Text(s.Open_In_Browser)),
              if (mine) PopupMenuItem(value: 2, child: Text(s.Delete)),
            ],
          ),
        ],
      ),
      bottomNavigationBar: post == null || _gone ? null : KitsuReplyBar(onTap: () => _comment()),
      body: body,
    );
  }

  Widget _content(BuildContext context, KitsuPost post) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final rows = _rows;
    final media = post.media;
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.extentAfter < 800 && _next != null && !_loading) _load(_next!);
        return false;
      },
      child: RefreshIndicator(
        onRefresh: _refresh,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (media != null) ...[
                      Wrap(children: [
                        KitsuTag(
                          label: media.titles.display,
                          icon: media.kind == KitsuMediaKind.manga ? Icons.menu_book_outlined : Icons.tv,
                          onTap: () => openKitsuTitle(
                            context,
                            kind: media.kind,
                            id: media.id,
                            slug: media.slug,
                            title: media.titles.display,
                            posterUrl: media.poster?.url,
                          ),
                        ),
                      ]),
                      const SizedBox(height: 12),
                    ],
                    KitsuByline(
                      name: post.author.name,
                      avatarUrl: post.author.avatar?.url,
                      userId: post.author.id,
                      slug: post.author.slug,
                      at: post.createdAt,
                      nsfw: post.isNsfw,
                      avatarSize: 42,
                    ),
                    const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: KitsuGuardedBody(
                        text: post.content,
                        html: post.contentHtml,
                        isSpoiler: post.isSpoiler,
                        isNsfw: post.isNsfw,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        KitsuStatChip(icon: Icons.mode_comment_outlined, label: s.Kc_Comment_Count(_commentCount)),
                        const Spacer(),
                        KitsuLikeButton(isLiked: _postLike != null, count: _postLikes, onToggle: _likePost),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 12)),
            if (rows.isEmpty && _next == null)
              SliverToBoxAdapter(
                child: KitsuStateMessage(icon: Icons.forum_outlined, title: s.Als_No_Comments, scrollable: false),
              )
            else
              SliverList.builder(
                itemCount: rows.length,
                itemBuilder: (context, i) {
                  final row = rows[i];
                  if (row is KitsuComment) {
                    final loading = _moreLoading.contains(row.id);
                    return Padding(
                      padding: const EdgeInsetsDirectional.only(start: 60),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton.icon(
                          style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                          onPressed: loading ? null : () => _loadReplies(row),
                          icon: loading
                              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.subdirectory_arrow_right_rounded, size: 18),
                          label: Text(s.Kc_More_Replies(_hiddenReplies(row))),
                        ),
                      ),
                    );
                  }
                  final (comment, depth) = row as (KitsuComment, int);
                  final parent = depth == 0 ? null : _parentOf(comment);
                  return KitsuCommentTile(
                    key: ValueKey(comment.id),
                    comment: comment,
                    depth: depth,
                    isLiked: _likes[comment.id] != null,
                    likes: _likeCounts[comment.id] ?? comment.likes,
                    replyCount: depth == 0 ? (comment.repliesCount > _repliesOf(comment).length ? comment.repliesCount : _repliesOf(comment).length) : 0,
                    folded: _folded.contains(comment.id),
                    mine: _viewerId != null && comment.author.id == _viewerId,
                    onToggleFold: () => setState(() {
                      if (!_folded.remove(comment.id)) _folded.add(comment.id);
                    }),
                    onLike: () => _likeComment(comment),
                    // Kitsu threads are two levels deep: a reply to a reply joins its comment.
                    onReply: () => _comment(parent: parent ?? comment),
                    onDelete: () => _deleteComment(comment, parent: parent),
                  );
                },
              ),
            SliverToBoxAdapter(
              child: KitsuListFooter(
                loading: _loading && _comments.isNotEmpty,
                failed: _moreFailed,
                onRetry: () {
                  if (_next != null) _load(_next!);
                },
              ),
            ),
            SliverToBoxAdapter(child: SizedBox(height: theme.textTheme.bodyMedium?.fontSize ?? 14)),
          ],
        ),
      ),
    );
  }

  KitsuComment? _parentOf(KitsuComment reply) {
    for (final c in _comments) {
      if (c.replies.any((r) => r.id == reply.id) || (_more[c.id]?.any((r) => r.id == reply.id) ?? false)) return c;
    }
    return null;
  }
}
