import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/widgets/Simkl/calendar/simkl_calendar.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_catalogue.dart';

/// The Simkl calendar, opened from the app bar's calendar button: the episodes of the coming
/// days for TV shows and anime, the releases for movies, with the TV shows / Anime / Movies
/// switch (it opens on the catalogue in use on the home and Explore tabs).
class SimklCalendarScreen extends StatefulWidget {
  const SimklCalendarScreen({super.key});

  @override
  State<SimklCalendarScreen> createState() => _SimklCalendarScreenState();
}

class _SimklCalendarScreenState extends State<SimklCalendarScreen> {
  late SimklKind _kind = SimklCatalogue.instance.value;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(S.of(context).Skr_Calendar)),
      body: Column(
        children: [
          SimklKindSwitch(value: _kind, onChanged: (k) => setState(() => _kind = k)),
          Expanded(child: SimklCalendarPage(key: ValueKey(_kind), kind: _kind, showAppBar: false)),
        ],
      ),
    );
  }
}
