import 'package:flutter/material.dart';
import 'package:mywatchlist/domain/models/constants.dart';
import 'package:mywatchlist/data/services/api/MAL/scrapper/anime_detailed_html.dart';
import 'package:mywatchlist/data/services/api/Tenrai/tenrai_api.dart';
import 'package:mywatchlist/data/services/api/Tenrai/tenrai_stack_hydrator.dart';
import 'package:mywatchlist/ui/features/detail/widgets/mal/intereststackwidget.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_colors.dart';
import 'package:mywatchlist/ui/core/widgets/loading/shimmercolor.dart';

export 'package:mywatchlist/data/services/api/Tenrai/tenrai_stack_hydrator.dart'
    show interestStacksFromTenrai;

/// Fetches and displays all interest stacks for an anime/manga directly from
/// Tenrai (`GET /v1/{anime|manga}/{id}/stacks`), with each card lazily
/// hydrating its entry posters from `GET /v1/stacks/{id}`.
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
      final res = widget.category == 'manga'
          ? await TenraiApi().getMangaStacks(widget.categoryId)
          : await TenraiApi().getAnimeStacks(widget.categoryId);
      final stacks = interestStacksFromTenrai(res);
      if (mounted) {
        setState(() {
          _stacks = stacks.isNotEmpty ? stacks : widget.initialStacks;
          _loading = false;
        });
      }
      return;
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
