import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/star_prompt/star_prompt.dart';

/// Shows the star prompt and returns the answer; a swipe down or a tap outside is
/// [StarPromptAnswer.later].
Future<StarPromptAnswer> showStarPromptSheet(BuildContext context) async {
  final answer = await showModalBottomSheet<StarPromptAnswer>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => const StarPromptSheet(),
  );
  return answer ?? StarPromptAnswer.later;
}

class StarPromptSheet extends StatelessWidget {
  const StarPromptSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    void close(StarPromptAnswer answer) => Navigator.of(context).pop(answer);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.star_rounded, size: 40, color: colors.primary),
          const SizedBox(height: 12),
          Text(
            S.current.Star_Prompt_Title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(
            S.current.Star_Prompt_Body,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => close(StarPromptAnswer.star),
              icon: const Icon(Icons.star_outline_rounded),
              label: Text(S.current.Star_Prompt_Star),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: TextButton(
              onPressed: () => close(StarPromptAnswer.later),
              child: Text(S.current.Star_Prompt_Later),
            ),
          ),
        ],
      ),
    );
  }
}
