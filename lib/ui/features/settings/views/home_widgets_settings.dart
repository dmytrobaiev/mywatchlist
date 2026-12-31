import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/settings/views/prefs/pref_widgets.dart';
import 'package:mywatchlist/data/services/home_widgets/home_widgets.dart';
import 'package:mywatchlist/ui/features/calendar/widgets/calendar_logic.dart';

/// The "Home screen" settings (#501): the calendar widget, set up before it is added (the
/// anime widgets are added from an anime page's menu, which asks their style).
class HomeWidgetsSettingsGroup extends StatelessWidget {
  const HomeWidgetsSettingsGroup({super.key, HomeWidgets? widgets}) : _widgets = widgets;

  final HomeWidgets? _widgets;
  HomeWidgets get widgets => _widgets ?? HomeWidgets.instance;

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    return PrefGroup(
      title: s.Hsw_Section,
      children: [
        ListTile(
          contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 12, 4),
          leading: const PrefIcon(Icons.calendar_month_outlined),
          title: Text(s.Hsw_Calendar_Widget),
          subtitle: Text(s.Hsw_Calendar_Widget_Desc),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => CalendarWidgetSetupPage(widgets: widgets),
          )),
        ),
      ],
    );
  }
}

/// Sets the calendar widget up (display, episodes shown), then adds it to the home screen.
/// The widgets already there follow the same settings.
class CalendarWidgetSetupPage extends StatelessWidget {
  const CalendarWidgetSetupPage({super.key, required this.widgets});

  final HomeWidgets widgets;

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.Hsw_Calendar_Widget)),
      body: ValueListenableBuilder<HomeWidgetSettings>(
        valueListenable: widgets.settings,
        builder: (context, settings, _) {
          void update(HomeWidgetSettings next) => widgets.updateSettings(next);
          return ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              PrefGroup(
                title: s.Hsw_View,
                children: [
                  for (final (view, title, desc, icon) in [
                    (CalendarWidgetView.list, s.Hsw_View_List, s.Hsw_View_List_Desc, Icons.view_list_rounded),
                    (CalendarWidgetView.day, s.Hsw_View_Day, s.Hsw_View_Day_Desc, Icons.view_day_rounded),
                  ])
                    ListTile(
                      contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 12, 4),
                      leading: PrefIcon(icon),
                      title: Text(title),
                      subtitle: Text(desc),
                      trailing: Icon(
                        settings.view == view ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                        color: settings.view == view ? theme.colorScheme.primary : null,
                      ),
                      onTap: () => update(settings.copyWith(view: view)),
                    ),
                ],
              ),
              PrefGroup(
                title: s.Hsw_Shown,
                description: s.Hsw_Shown_All_Desc,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final chip in [
                          (CalendarFilter.all, s.Kit_Status_All),
                          (CalendarFilter.planToWatch, s.Kit_Status_Plan_To_Watch),
                          (CalendarFilter.watching, s.Kit_Status_Watching),
                        ])
                          FilterChip(
                            label: Text(chip.$2),
                            selected: isChipOn(settings.filter, chip.$1),
                            onSelected: (_) => update(settings.copyWith(
                              filter: toggleFilter(settings.filter, chip.$1),
                            )),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 28, 20, 8),
                child: FilledButton.icon(
                  icon: const Icon(Icons.add_to_home_screen_rounded),
                  label: Text(s.Hsw_Add_Anime),
                  onPressed: () => widgets.pinCalendar(context),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  s.Hsw_Applies_Note,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
