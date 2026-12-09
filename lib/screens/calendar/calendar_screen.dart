import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/widgets/loading/skeletons.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/calendar/add_to_calendar_sheet.dart';
import 'package:mywatchlist/widgets/calendar/airing_schedule_view.dart';
import 'package:mywatchlist/widgets/calendar/calendar_cubit.dart';
import 'package:mywatchlist/widgets/calendar/calendar_logic.dart';
import 'package:mywatchlist/widgets/calendar/calendar_models.dart';

/// Weekly airing schedule (Niro-inspired timeline layout): seven days starting
/// today grouped by day, with My List ↔ All toggle and bottom-right status
/// filter FAB (`All`, `Watching`, `Plan To Watch`, `On Hold`, `Dropped`).
class CalendarScreen extends StatelessWidget {
  /// A ready-made cubit (tests); by default one is created and loaded.
  final CalendarCubit? cubit;

  const CalendarScreen({super.key, this.cubit});

  static bool _listKnown(AccountState state) =>
      state is AccountLoaded && state.selectedAccountType == AccountType.myanimelist;

  @override
  Widget build(BuildContext context) {
    final existing = cubit;
    return BlocProvider<CalendarCubit>(
      create: (context) =>
          existing ??
          (CalendarCubit(
            timezone: Preferences.content.timezone,
            listKnown: _listKnown(context.read<AccountBloc>().state),
            initialFilter: CalendarFilter.watchingOrPlanned,
          )..load()),
      child: MultiBlocListener(
        listeners: [
          BlocListener<AccountBloc, AccountState>(
            listener: (context, state) =>
                context.read<CalendarCubit>().setListKnown(_listKnown(state)),
          ),
          BlocListener<PreferencesBloc, AppPreferences>(
            listenWhen: (a, b) => a.content.timezone != b.content.timezone,
            listener: (context, state) =>
                context.read<CalendarCubit>().setTimezone(state.content.timezone),
          ),
        ],
        child: const _CalendarView(),
      ),
    );
  }
}

class _CalendarView extends StatefulWidget {
  const _CalendarView();

  @override
  State<_CalendarView> createState() => _CalendarViewState();
}

class _CalendarViewState extends State<_CalendarView> {
  final ValueNotifier<int> _seconds =
      ValueNotifier(DateTime.now().millisecondsSinceEpoch ~/ 1000);
  final ValueNotifier<int> _minute =
      ValueNotifier(DateTime.now().millisecondsSinceEpoch ~/ 60000);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final now = DateTime.now().millisecondsSinceEpoch;
      _seconds.value = now ~/ 1000;
      if (now ~/ 60000 != _minute.value) {
        _minute.value = now ~/ 60000;
        context.read<CalendarCubit>().tick();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _seconds.dispose();
    _minute.dispose();
    super.dispose();
  }

  CalendarCubit get _cubit => context.read<CalendarCubit>();

  void _setTimezone(TimezonePref pref) {
    _cubit.setTimezone(pref);
    context
        .read<PreferencesBloc>()
        .add(ContentPreferencesChanged((p) => p.copyWith(timezone: pref)));
  }

  void _announceNext(CalendarState state) {
    final now = DateTime.now();
    CalendarEntry? next;
    for (final day in state.days) {
      for (final e in day.entries) {
        if (e.airingAt.isAfter(now)) {
          next = e;
          break;
        }
      }
      if (next != null) break;
    }
    if (next == null) return;
    final shown = DateFormat('EEE HH:mm', Localizations.localeOf(context).toString())
        .format(inTimezone(next.airingAt, state.timezone));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(
          S.current.Cal_Next_Show(next.title, '$shown ${timezoneLabel(state.timezone)}'),
        ),
      ));
  }

  bool _isMyListFilter(String? filter) =>
      filter != null && filter != CalendarFilter.all;

  String _activeStatusFrom(String? filter) => switch (filter) {
        CalendarFilter.watching => ScheduleStatusFilter.watching,
        CalendarFilter.planToWatch => ScheduleStatusFilter.planToWatch,
        CalendarFilter.onHold => ScheduleStatusFilter.onHold,
        CalendarFilter.dropped => ScheduleStatusFilter.dropped,
        _ => ScheduleStatusFilter.all,
      };

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<CalendarCubit, CalendarState>(
      builder: (context, state) {
        if (state.status == CalendarStatus.loading) {
          return Scaffold(
            appBar: AppBar(title: Text(S.current.Cal_Title)),
            body: const _LoadingSkeleton(),
          );
        }
        if (state.status == CalendarStatus.failure) {
          return Scaffold(
            appBar: AppBar(title: Text(S.current.Cal_Title)),
            body: _Message(
              icon: Icons.cloud_off_outlined,
              title: S.current.Cal_Error_Title,
              description: S.current.Cal_Error_Desc,
              actionLabel: S.current.Cal_Retry,
              onAction: () => _cubit.load(refresh: true),
            ),
          );
        }

        final now = DateTime.now();
        final days = <AiringScheduleDay>[
          for (var i = 0; i < state.days.length; i++)
            AiringScheduleDay(
              date: state.days[i].date,
              isToday: i == 0,
              items: [
                for (final entry in state.days[i].entries)
                  AiringScheduleItem(
                    keyId: '${entry.malId}-${entry.episode}-${entry.airingAt.millisecondsSinceEpoch}',
                    title: entry.title,
                    imageUrl: entry.imageUrl,
                    episode: entry.episode,
                    numEpisodes: entry.numEpisodes,
                    airingAt: entry.airingAt,
                    statusKey: entry.listStatus,
                    onTap: () => AppRoutes.openContent(context, id: entry.malId),
                    onAddToCalendar: entry.airingAt.isAfter(now)
                        ? () => showAddToCalendarSheet(
                              context,
                              entry: entry,
                              timezone: state.timezone,
                            )
                        : null,
                  ),
              ],
            ),
        ];

        return ValueListenableBuilder<int>(
          valueListenable: _minute,
          builder: (context, _, __) => AiringScheduleView(
            title: S.current.Cal_Title,
            days: days,
            timezone: state.timezone,
            clock: _seconds,
            listKnown: state.listKnown,
            onlyMyList: _isMyListFilter(state.filter),
            activeStatus: _activeStatusFrom(state.filter),
            hasAnyUnfilteredItems: state.entries.isNotEmpty,
            onToggleMyList: (onlyList) => _cubit.setFilter(
              onlyList ? CalendarFilter.inList : CalendarFilter.all,
            ),
            onSelectStatus: (status) => _cubit.setFilter(switch (status) {
              ScheduleStatusFilter.watching => CalendarFilter.watching,
              ScheduleStatusFilter.planToWatch => CalendarFilter.planToWatch,
              ScheduleStatusFilter.onHold => CalendarFilter.onHold,
              ScheduleStatusFilter.dropped => CalendarFilter.dropped,
              _ => CalendarFilter.all,
            }),
            onTimezoneChanged: _setTimezone,
            onRefresh: () => _cubit.load(refresh: true),
            onAnnounceNext: () => _announceNext(state),
          ),
        );
      },
    );
  }
}

class _Message extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? description;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _Message({
    required this.icon,
    required this.title,
    this.description,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        const SizedBox(height: 64),
        Icon(icon, size: 56, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Text(title, textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
        ),
        if (description != null) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(
              description!,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ],
        if (actionLabel != null && onAction != null) ...[
          const SizedBox(height: 20),
          Center(child: FilledButton.tonal(onPressed: onAction, child: Text(actionLabel!))),
        ],
      ],
    );
  }
}

/// Shimmering calendar placeholder rows while the schedule loads.
class _LoadingSkeleton extends StatelessWidget {
  const _LoadingSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(top: 16),
      child: SkeletonCalendar(days: 2, rowsPerDay: 3),
    );
  }
}
