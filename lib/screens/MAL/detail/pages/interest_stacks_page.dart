import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_json.dart'
    show formatJikanDisplayDate, jikanInt, jikanStr;
import 'package:mywatchlist/services/api/MAL/scrapper/anime_detailed_html.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_api.dart';
import 'package:mywatchlist/services/api/Tenrai/tenrai_response.dart';
import 'package:mywatchlist/services/api/mwl_api.dart';
import 'package:mywatchlist/widgets/MAL/content/intereststackwidget.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';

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
    if (_loading) return _buildSkeleton(context);
    return InterestStackContentList(
      horizPadding: 0,
      interestStacks: _stacks ?? widget.initialStacks,
      type: DisplayType.list_vert,
    );
  }

  Widget _buildSkeleton(BuildContext context) {
    final bone = AppColors.of(context).shimmerBase;
    Widget bar(double width, double height) => Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: bone,
            borderRadius: BorderRadius.circular(4),
          ),
        );
    return ShimmerColor(
      ListView.builder(
        itemCount: 4,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 10),
        itemBuilder: (_, __) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 130,
                height: 198,
                decoration: BoxDecoration(
                  color: bone,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 10),
                    bar(double.infinity, 16),
                    const SizedBox(height: 6),
                    bar(150, 16),
                    const SizedBox(height: 12),
                    bar(100, 13),
                    const SizedBox(height: 10),
                    bar(80, 12),
                    const SizedBox(height: 6),
                    bar(90, 12),
                    const SizedBox(height: 12),
                    bar(double.infinity, 12),
                    const SizedBox(height: 5),
                    bar(180, 12),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
