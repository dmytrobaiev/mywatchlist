import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';

/// The Related section of the Simkl title page, as the MAL page's: the "Related" title with,
/// right next to it, the "Watch order" link ("12 entries" once the franchise was walked), then
/// the card row ([row], whose last card opens every related title).
class SimklRelatedSummary extends StatefulWidget {
  final Widget row;

  /// Opens the watch order; completes when it is closed (the entry count is read again). Null:
  /// no link.
  final Future<void> Function()? onOpenWatchOrder;

  /// How many titles the watch order holds, when the franchise is in memory (no request).
  final int? Function()? entriesCount;
  final double horizPadding;

  const SimklRelatedSummary({
    super.key,
    required this.row,
    this.onOpenWatchOrder,
    this.entriesCount,
    this.horizPadding = 15,
  });

  @override
  State<SimklRelatedSummary> createState() => _SimklRelatedSummaryState();
}

class _SimklRelatedSummaryState extends State<SimklRelatedSummary> {
  Future<void> _openWatchOrder() async {
    await widget.onOpenWatchOrder?.call();
    if (mounted) setState(() {}); // the franchise may be known now: "N entries"
  }

  @override
  Widget build(BuildContext context) {
    final open = widget.onOpenWatchOrder;
    String? label;
    if (open != null) {
      final count = widget.entriesCount?.call();
      label = count != null && count > 0 ? S.current.Rel_Entries_Count(count) : S.current.Rel_Watch_Order;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SimklRelatedHeader(
          horizPadding: widget.horizPadding,
          trailingLabel: label,
          onTap: open == null ? null : _openWatchOrder,
        ),
        const SizedBox(height: 10),
        widget.row,
      ],
    );
  }
}

/// "Related" and, next to it, a plain text link with a chevron (the MAL Related title's).
class SimklRelatedHeader extends StatelessWidget {
  final double horizPadding;
  final String? trailingLabel;
  final VoidCallback? onTap;

  const SimklRelatedHeader({super.key, this.horizPadding = 15, this.trailingLabel, this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final sidePad = horizPadding + 10;
    final headerText = Semantics(
      header: true,
      child: Text(
        S.current.Dh_Tab_Related,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 22),
      ),
    );
    final label = trailingLabel;
    if (label == null || label.isEmpty || onTap == null) {
      return Padding(
        padding: EdgeInsetsDirectional.only(start: sidePad, top: 8, end: sidePad),
        child: headerText,
      );
    }
    return Padding(
      padding: EdgeInsetsDirectional.only(start: sidePad, top: 2, end: sidePad),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(child: headerText),
          const SizedBox(width: 8),
          // A long label (a translation, a large font) shares the row instead of overflowing it.
          Flexible(
            child: MergeSemantics(
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: onTap,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: cs.onSurfaceVariant,
                              fontWeight: FontWeight.w500,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        ExcludeSemantics(
                          child: Icon(Icons.chevron_right_rounded, size: 20, color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
