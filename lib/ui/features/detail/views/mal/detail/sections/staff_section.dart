import 'package:mywatchlist/domain/models/constants.dart' show TabType, gotoPage;
import 'package:mywatchlist/ui/features/detail/views/mal/characters_staff_screen.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_data.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_sections.dart';
import 'package:mywatchlist/ui/features/home/widgets/mal/animecharacterwidget.dart';

/// Anime staff; arrow opens the staff tab of the full cast screen.
DetailSection? staffSection(DetailData data) {
  if (data.isManga || data.staff.isEmpty) return null;
  return DetailSection(
    TabType.Staff,
    StaffCrewSection(
      staffList: data.staff,
      horizPadding: detailHorizPadding,
    ),
    onViewAll: (context) => gotoPage(
      context: context,
      newPage: CharactersStaffScreen(
        id: data.id,
        category: data.category,
        initialTab: 1,
      ),
    ),
  );
}
