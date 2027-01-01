import 'package:flutter/material.dart';
import 'package:mywatchlist/screens/Simkl/person/simkl_person_routes.dart' show openSimklPerson;
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_feeds.dart';
import 'package:mywatchlist/widgets/Simkl/person/simkl_person_widgets.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';

/// A TMDB person as a card of a row (home sections, people lists): the portrait, the name and
/// what the person is known for. A tap opens the Simkl person page.
class SimklTmdbPersonCard extends StatelessWidget {
  final SimklTmdbListItem person;
  final double width;
  final double imageHeight;
  final VoidCallback? onTap;

  const SimklTmdbPersonCard({
    super.key,
    required this.person,
    this.width = 110,
    this.imageHeight = 156,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final radius = BorderRadius.circular(8);
    final url = person.pictureUrl;
    return SizedBox(
      width: width,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap ?? () => openSimklPerson(context, person.id, name: person.title),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: radius,
              child: SizedBox(
                width: width,
                height: imageHeight,
                child: url == null
                    ? SimklPersonPlaceholder(radius: radius)
                    : AppImage(
                        url: url,
                        width: width,
                        height: imageHeight,
                        fit: BoxFit.cover,
                        alignment: Alignment.topCenter,
                        placeholderColor: scheme.surfaceContainerHighest,
                        semanticLabel: person.title,
                        errorWidget: (_) => SimklPersonPlaceholder(radius: radius),
                      ),
              ),
            ),
            const SizedBox(height: 6),
            Text(person.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
            if (person.knownForLine.isNotEmpty)
              Text(
                person.knownForLine,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, fontSize: 11),
              ),
          ],
        ),
      ),
    );
  }
}

/// A TMDB person as a list row (people search results): portrait, name, department and
/// known-for titles. A tap opens the Simkl person page.
class SimklTmdbPersonTile extends StatelessWidget {
  final SimklTmdbListItem person;
  final VoidCallback? onTap;

  const SimklTmdbPersonTile({super.key, required this.person, this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final open = onTap ?? () => openSimklPerson(context, person.id, name: person.title);
    return InkWell(
      onTap: open,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            SimklCastPicture(url: person.pictureUrl, semanticLabel: person.title),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(person.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                  if (person.knownForDepartment != null)
                    Text(
                      person.knownForDepartment!,
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.primary),
                    ),
                  if (person.knownForLine.isNotEmpty)
                    Text(
                      person.knownForLine,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
