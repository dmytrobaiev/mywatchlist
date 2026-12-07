import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_json.dart'
    show formatJikanDisplayDate, jikanInt, jikanStr;
import 'package:mywatchlist/services/api/MAL/scrapper/anime_detailed_html.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_api.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_response.dart';
import 'package:mywatchlist/services/api/mwl_api.dart';
import 'package:mywatchlist/widgets/MAL/content/intereststackwidget.dart';
import 'package:mywatchlist/widgets/loading/skeletons.dart';

/// Converts Tenrai's `/anime/{id}/stacks` or `/manga/{id}/stacks` list response
/// into [InterestStack] items (metadata fallback when `MwlApi` HTML is unavailable).
@visibleForTesting
List<InterestStack> interestStacksFromTenrai(TenraiResponse response) {
  return [
    for (final m in response.items)
      InterestStack(
        url: jikanStr(m['url']) ??
            (jikanInt(m['mal_id']) != null ? '/stacks/${jikanInt(m['mal_id'])}' : null),
        title: jikanStr(m['title']),
        imageUrls: const [],
        username: jikanStr(m['author_username']),
        entries: jikanInt(m['entry_count']),
        reStacks: jikanInt(m['restack_count']),
        description: jikanStr(m['description']),
        updatedAt: jikanStr(m['created_at']) != null
            ? formatJikanDisplayDate(jikanStr(m['created_at']))
            : null,
      ),
  ];
}

/// Fetches and displays all interest stacks for an anime/manga.
///
/// Primary source is `MwlApi` (MAL HTML) so cover fans arrive in a single
/// request without N+1 calls; falls back to Tenrai `/anime/{id}/stacks` or
/// `/manga/{id}/stacks` if `MwlApi` fails or returns empty.
class InterestStacksAllBody extends StatefulWidget {
  final String category;
  final int categoryId;
  final List<InterestStack> initialStacks;

  const InterestStacksAllBody({
    super.key,
    required this.category,
    required this.categoryId,
    required this.initialStacks,
  });

  @override
  State<InterestStacksAllBody> createState() => InterestStacksAllBodyState();
}

class InterestStacksAllBodyState extends State<InterestStacksAllBody> {
  List<InterestStack>? _stacks;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    try {
      final result = await MwlApi.i.getInterestStacksForContent(
        category: widget.category,
        categoryId: widget.categoryId,
      );
      if (result.isNotEmpty) {
        if (mounted) {
          setState(() {
            _stacks = result;
            _loading = false;
          });
        }
        return;
      }
    } catch (_) {}

    if (widget.initialStacks.isNotEmpty) {
      if (mounted) {
        setState(() {
          _stacks = widget.initialStacks;
          _loading = false;
        });
      }
      return;
    }

    try {
      final res = widget.category == 'manga'
          ? await TenraiApi().getMangaStacks(widget.categoryId)
          : await TenraiApi().getAnimeStacks(widget.categoryId);
      final fallback = interestStacksFromTenrai(res);
      if (mounted) {
        setState(() {
          _stacks = fallback;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _stacks = widget.initialStacks;
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const SkeletonStackList();
    return InterestStackContentList(
      horizPadding: 0,
      interestStacks: _stacks ?? widget.initialStacks,
      type: DisplayType.list_vert,
    );
  }
}
