import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_data.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_sections.dart';

/// Retired section: cross-media adaptations (manga on anime pages, anime on
/// manga pages) are now surfaced directly inside the Tenrai-backed Related
/// section. Kept as a null builder so `DetailSections.registry` stays total
/// over `TabType.values`.
DetailSection? adaptationsSection(DetailData data) => null;
