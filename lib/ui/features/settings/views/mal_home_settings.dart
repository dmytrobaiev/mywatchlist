import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_popup_menu.dart';
import 'package:mywatchlist/ui/core/utils/app_routes.dart';
import 'package:mywatchlist/ui/features/detail/widgets/simkl/simkl_home_plan.dart' show simklHomePlan;
import 'package:mywatchlist/ui/features/detail/widgets/kitsu/kitsu_rows.dart' show kitsuSectionSupported;
import 'package:mywatchlist/ui/features/library/widgets/anilist/anilist_home_sections.dart' show anilistShowsSection;
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/data/cache/cachemanager.dart';
import 'package:mywatchlist/domain/models/constants.dart' hide myAnimeStatusMap;
import 'package:mywatchlist/domain/models/enums.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/explore/views/seasonal/season_utils.dart';
import 'package:mywatchlist/ui/features/settings/views/home_widgets_settings.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_api.dart';
import 'package:mywatchlist/data/services/home_widgets/home_widgets.dart';
import 'package:mywatchlist/data/services/user/MAL/mal_home_preferences_bloc.dart';
import 'package:mywatchlist/ui/features/home/widgets/home_sections.dart' show HomeSectionCache;
import 'package:mywatchlist/data/services/user/MAL/mal_home_page_preferences.dart';
import 'package:mywatchlist/ui/core/widgets/common/custombutton.dart';

class HomeSettingsPage extends StatefulWidget {
  const HomeSettingsPage({Key? key}) : super(key: key);

  @override
  State<HomeSettingsPage> createState() => _HomeSettingsPageState();
}

class _HomeSettingsPageState extends State<HomeSettingsPage> {
  final ScrollController _scrollController = ScrollController();
  late MalHomePreferences _preferences;

  @override
  void initState() {
    super.initState();
    _initPreferences();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _initPreferences() {
    final currentPreferences =
        context.read<HomePreferencesBloc>().state.preferences;

    _preferences = MalHomePreferences(
      sections: [for (final section in currentPreferences.sections) section.copy()],
      tileSize: currentPreferences.tileSize,
    );
  }

  void _autoSave() {
    context
        .read<HomePreferencesBloc>()
        .add(UpdateHomePreferencesEvent(_preferences));
  }

  void _resetPreferences() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(S.current.Hw_Set_Reset_Title),
        content: Text(S.current.Hw_Set_Reset_Body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(S.current.Hw_Set_Cancel),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              // Use the BLoC to reset preferences
              context
                  .read<HomePreferencesBloc>()
                  .add(ResetHomePreferencesEvent());

              // Close the settings page after reset
              Navigator.of(context).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(S.current.Hw_Set_Reset_Done),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            },
            child: Text(
              S.current.Hw_Set_Reset_Action,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _reorderSections(int oldIndex, int newIndex) {
    if (oldIndex < newIndex) {
      newIndex -= 1;
    }

    setState(() {
      final section = _preferences.sections.removeAt(oldIndex);
      _preferences.sections.insert(newIndex, section);
    });
    _autoSave();
  }

  void _toggleSectionEnabled(int index) {
    setState(() {
      _preferences.sections[index].enabled =
          !_preferences.sections[index].enabled;
    });
    _autoSave();
  }


  void _showSectionEditDialog({HomeSectionPreference? section, int? index}) {
    showCupertinoDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => AnimatedPadding(
        padding: MediaQuery.of(dialogContext).viewInsets,
        duration: const Duration(milliseconds: 100),
        curve: Curves.decelerate,
        child: _SectionEditDialog(
          section: section,
          canDelete: section != null && _preferences.sections.length > 3,
          onSave: (result) {
            setState(() {
              if (index != null) {
                _preferences.sections[index] = result;
              } else {
                _preferences.sections.insert(0, result);
              }
            });
            _autoSave();
          },
          onDelete: index != null
              ? () {
                  setState(() {
                    _preferences.sections.removeAt(index);
                  });
                  _autoSave();
                }
              : null,
        ),
      ),
    );
  }

  Future<void> _clearCache() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(S.current.Hw_Set_Clear_Title),
        content: Text(S.current.Hw_Set_Clear_Body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(S.current.Hw_Set_Cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              S.current.Hw_Set_Clear_Action,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await CacheManager.instance.clearHomepageCache();
      HomeSectionCache.clear();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(S.current.Hw_Set_Cleared),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return BlocConsumer<HomePreferencesBloc, HomePreferencesState>(
        listener: (context, state) {
      // If there was an error, show a message
      if (state.error != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(state.error!),
            backgroundColor: theme.colorScheme.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }, builder: (context, state) {
      return Scaffold(
        appBar: AppBar(
          centerTitle: true,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(S.current.Hw_Set_Title),
              // Each tracker keeps its own home layout (#348): say whose this is.
              if (context.read<HomePreferencesBloc>().tracker case final tracker?)
                Text(AppRoutes.trackerLabel(tracker),
                    style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ],
          ),
          elevation: 0,
          actions: [
            // Clear cache button
            IconButton(
              icon: const Icon(Icons.delete_sweep_outlined),
              tooltip: S.current.Hw_Set_Clear_Cache,
              onPressed: _clearCache,
            ),
            // Reset button
            IconButton(
              icon: const Icon(Icons.restore),
              tooltip: S.current.Hw_Set_Reset,
              onPressed: _resetPreferences,
            ),
          ],
        ),
        body: CustomScrollView(
          controller: _scrollController,
          slivers: [
            if (HomeWidgets.instance.platform.isSupported) ...[
              const SliverToBoxAdapter(child: HomeWidgetsSettingsGroup()),
              const SliverToBoxAdapter(child: Divider(height: 24)),
            ],
            SliverToBoxAdapter(child: _buildTileSizeSection(theme)),
            const SliverToBoxAdapter(child: Divider(height: 32)),
            SliverToBoxAdapter(child: _buildSectionsHeader(theme)),
            if (_preferences.sections.length < 40)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: BorderButton(
                    onPressed: () => _showSectionEditDialog(),
                    borderColor: theme.colorScheme.primary.withValues(alpha: 0.5),
                    borderRadius: 12,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.add, size: 20, color: theme.colorScheme.primary),
                        const SizedBox(width: 8),
                        Text(
                          S.current.Hw_Set_Add,
                          style: TextStyle(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            SliverReorderableList(
              itemCount: _preferences.sections.length,
              onReorder: _reorderSections,
              itemBuilder: (context, index) {
                final section = _preferences.sections[index];
                return _buildSectionTile(
                  theme,
                  section,
                  index,
                  key: ObjectKey(section),
                );
              },
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
          ],
        ),
      );
    });
  }

  Widget _buildTileSizeSection(ThemeData theme) {
    return ListTile(
      title: Text(
        S.current.Hw_Set_Tile_Size,
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.bold,
        ),
      ),
      subtitle: Slider(
        value: _preferences.tileSize.index.toDouble(),
        max: HomePageTileSize.values.length.toDouble() - 1,
        divisions: HomePageTileSize.values.length - 1,
        label: _preferences.tileSize.name.toUpperCase(),
        onChanged: (value) {
          HapticFeedback.lightImpact();
          setState(() {
            _preferences.tileSize =
                HomePageTileSize.values.elementAt(value.toInt());
          });
          _autoSave();
        },
      ),
    );
  }

  Widget _buildSectionsHeader(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            S.current.Hw_Set_Sections,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTile(
    ThemeData theme,
    HomeSectionPreference section,
    int index, {
    required Key key,
  }) {
    return Card(
      key: key,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Icon(
              section.getIcon(),
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                section.getDisplayTitle(),
                style: theme.textTheme.titleMedium,
              ),
            ),
            IconButton(
              icon: Icon(Icons.edit, size: 20,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.6)),
              onPressed: () => _showSectionEditDialog(
                  section: section, index: index),
              tooltip: S.current.Hw_Set_Edit_Section,
            ),
            Switch(
              value: section.enabled,
              onChanged: (value) => _toggleSectionEnabled(index),
              activeThumbColor: theme.colorScheme.primary,
            ),
            ReorderableDragStartListener(
              index: index,
              child: Icon(
                Icons.drag_handle,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionEditDialog extends StatefulWidget {
  final HomeSectionPreference? section;
  final bool canDelete;
  final void Function(HomeSectionPreference) onSave;
  final VoidCallback? onDelete;

  const _SectionEditDialog({
    this.section,
    required this.canDelete,
    required this.onSave,
    this.onDelete,
  });

  @override
  State<_SectionEditDialog> createState() => _SectionEditDialogState();
}

class _SectionEditDialogState extends State<_SectionEditDialog> {
  late SectionType _type;
  late TextEditingController _titleController;
  late int _itemCount;
  late int _cacheDurationHours;
  late String _userCategory;
  String? _userStatus;
  int? _boardId;
  int? _subboardId;
  SeasonType? _season;
  int? _year;
  bool get _isEditing => widget.section != null;

  @override
  void initState() {
    super.initState();
    final section = widget.section;
    _type = section?.type ?? SectionType.seasonNow;
    _titleController = TextEditingController(text: section?.customTitle ?? '');
    _itemCount = (section?.itemCount ?? 15).clamp(kHomeRowMinItems, kHomeRowMaxItems);
    _cacheDurationHours = section?.cacheDurationHours ?? 2;
    _userCategory = section?.userCategory ?? 'anime';
    _userStatus = section?.userStatus;
    _boardId = section?.boardId;
    _subboardId = section?.subboardId;
    _season = section?.season;
    _year = section?.year;
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  /// The section as the dialog currently describes it.
  HomeSectionPreference _draft({String? customTitle}) => HomeSectionPreference(
        type: _type,
        enabled: widget.section?.enabled ?? true,
        itemCount: _itemCount,
        customTitle: customTitle,
        cacheDurationHours: _cacheDurationHours,
        userCategory: _userCategory,
        userStatus: _type == SectionType.userList ? _userStatus : null,
        boardId: _type == SectionType.forum ? _boardId : null,
        subboardId: _type == SectionType.forum ? _subboardId : null,
        season: _type == SectionType.seasonNow ? _season : null,
        year: _type == SectionType.seasonNow && _season != null ? _year : null,
      );

  void _save() {
    final title = _titleController.text.trim();
    widget.onSave(_draft(customTitle: title.isEmpty ? null : title));
    Navigator.pop(context);
  }

  void _reset() {
    final section = widget.section;
    if (section == null) return;
    setState(() {
      _type = section.type;
      _titleController.text = section.customTitle ?? '';
      _itemCount = section.itemCount;
      _cacheDurationHours = section.cacheDurationHours;
      _userCategory = section.userCategory;
      _userStatus = section.userStatus;
      _boardId = section.boardId;
      _subboardId = section.subboardId;
      _season = section.season;
      _year = section.year;
    });
  }

  Widget _field(ThemeData theme, String label, Widget child) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.bodySmall),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }

  Widget _dropdown<T>({
    required ThemeData theme,
    required T value,
    required List<({T value, String label, IconData? icon})> options,
    required ValueChanged<T> onChanged,
  }) {
    final scheme = theme.colorScheme;
    final current = options.cast<({T value, String label, IconData? icon})?>().firstWhere(
          (o) => o!.value == value,
          orElse: () => options.isEmpty ? null : options.first,
        );
    return Material(
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.55)),
      ),
      clipBehavior: Clip.antiAlias,
      child: AppPopupMenu<int>(
        matchAnchorWidth: true,
        onSelected: (index) => onChanged(options[index].value),
        itemBuilder: (_) => [
          for (var i = 0; i < options.length; i++)
            AppMenuItem<int>(
              value: i,
              icon: options[i].icon,
              label: options[i].label,
              selected: options[i].value == value,
            ),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              if (current?.icon != null) ...[
                Icon(current!.icon, size: 20, color: scheme.primary),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(
                  current?.label ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurface),
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.keyboard_arrow_down_rounded, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }

  /// The fields that only exist for some kinds of section.
  List<Widget> _typeFields(ThemeData theme) {
    final s = S.current;
    switch (_type) {
      case SectionType.seasonNow:
        final lastYear = lastSeasonYear();
        final selectedYear = (_year ?? MalApi.getCurrentSeasonYear()).clamp(1970, lastYear);
        return [
          _field(
            theme,
            s.Hw_Set_Season,
            _dropdown<SeasonType?>(
              theme: theme,
              value: _season,
              options: [
                (value: null, label: s.Hw_Set_Season_Auto, icon: null),
                for (final season in SeasonType.values)
                  (value: season, label: seasonLabel(season), icon: null),
              ],
              onChanged: (value) => setState(() {
                _season = value;
                _year = value == null ? null : (_year ?? MalApi.getCurrentSeasonYear());
              }),
            ),
          ),
          if (_season != null)
            _field(
              theme,
              s.Hw_Set_Year,
              _dropdown<int>(
                theme: theme,
                value: selectedYear,
                options: [
                  for (var year = lastYear; year >= 1970; year--)
                    (value: year, label: '$year', icon: null),
                ],
                onChanged: (value) => setState(() => _year = value),
              ),
            ),
        ];
      case SectionType.userList:
        final statuses = _userCategory == 'manga' ? myMangaStatusMap : myAnimeStatusMap;
        return [
          _field(
            theme,
            s.Hw_Set_List_Category,
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: 'anime', label: Text(s.Hw_Genres_Anime)),
                ButtonSegment(value: 'manga', label: Text(s.Hw_Genres_Manga)),
              ],
              selected: {_userCategory},
              onSelectionChanged: (selection) => setState(() {
                _userCategory = selection.first;
                _userStatus = null;
              }),
            ),
          ),
          _field(
            theme,
            s.Hw_Set_List_Status,
            _dropdown<String?>(
              theme: theme,
              value: statuses.containsKey(_userStatus) ? _userStatus : null,
              options: [
                (value: null, label: s.Hw_Set_Any, icon: null),
                for (final entry in statuses.entries)
                  (value: entry.key, label: entry.value, icon: null),
              ],
              onChanged: (value) => setState(() => _userStatus = value),
            ),
          ),
        ];
      case SectionType.forum:
        return [
          _field(
            theme,
            s.Hw_Set_Forum_Board,
            _dropdown<int?>(
              theme: theme,
              value: ForumConstants.boards.containsKey(_boardId) ? _boardId : null,
              options: [
                (value: null, label: s.Hw_Set_Any, icon: null),
                for (final entry in ForumConstants.boards.entries)
                  (value: entry.key, label: entry.value, icon: null),
              ],
              onChanged: (value) => setState(() => _boardId = value),
            ),
          ),
          _field(
            theme,
            s.Hw_Set_Forum_Sub,
            _dropdown<int?>(
              theme: theme,
              value: ForumConstants.subBoards.containsKey(_subboardId) ? _subboardId : null,
              options: [
                (value: null, label: s.Hw_Set_Any, icon: null),
                for (final entry in ForumConstants.subBoards.entries)
                  (value: entry.key, label: entry.value, icon: null),
              ],
              onChanged: (value) => setState(() => _subboardId = value),
            ),
          ),
        ];
      default:
        return const [];
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = S.current;

    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: MediaQuery.of(context).size.width * 0.9,
          constraints: const BoxConstraints(maxWidth: 400),
          decoration: BoxDecoration(
            color: theme.dialogTheme.backgroundColor ?? theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isEditing ? s.Hw_Set_Edit_Section : s.Hw_Set_Add_Section,
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 20),
                _field(
                  theme,
                  s.Hw_Set_Section_Type,
                  _dropdown<SectionType>(
                    theme: theme,
                    value: _type,
                    options: [
                      for (final type in kSectionPickerOrder)
                        if (type == _type || homeSectionAvailable(context.read<HomePreferencesBloc>().tracker, type))
                          (
                            value: type,
                            label: HomeSectionPreference(type: type).getDefaultTitle(),
                            icon: HomeSectionPreference(type: type).getIcon(),
                          ),
                    ],
                    onChanged: (value) => setState(() => _type = value),
                  ),
                ),
                ..._typeFields(theme),
                _field(
                  theme,
                  s.Hw_Set_Custom_Title,
                  TextFormField(
                    controller: _titleController,
                    decoration: InputDecoration(
                      hintText: _draft().getDefaultTitle(),
                      isDense: true,
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ),
                if (_type != SectionType.airingCalendar) ...[
                  Row(
                    children: [
                      Text('${s.Hw_Set_Items}: ', style: theme.textTheme.bodySmall),
                      Text('$_itemCount',
                          style: TextStyle(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.bold,
                          )),
                    ],
                  ),
                  Slider(
                    value: _itemCount.toDouble(),
                    min: kHomeRowMinItems.toDouble(),
                    max: kHomeRowMaxItems.toDouble(),
                    divisions: (kHomeRowMaxItems - kHomeRowMinItems) ~/ 5,
                    label: '$_itemCount',
                    onChanged: (value) => setState(() => _itemCount = value.toInt()),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(Icons.cached, size: 16, color: theme.colorScheme.onSurfaceVariant),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(s.Hw_Set_Cache, style: theme.textTheme.bodySmall),
                      ),
                      Material(
                        color: theme.colorScheme.surfaceContainerLow,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(
                            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.55),
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: AppPopupMenu<int>(
                          tooltip: s.Hw_Set_Cache,
                          onSelected: (value) => setState(() => _cacheDurationHours = value),
                          itemBuilder: (_) => [
                            for (final hours in const [1, 2, 4, 8, 12, 24])
                              AppMenuItem(
                                value: hours,
                                label: s.Hw_Set_Hours(hours),
                                selected: hours == _cacheDurationHours,
                              ),
                          ],
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  s.Hw_Set_Hours(_cacheDurationHours),
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: theme.colorScheme.onSurface,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 20,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 24),
                Row(
                  children: [
                    // Delete is offered when editing and at least 3 sections remain.
                    if (_isEditing && widget.canDelete)
                      TextButton.icon(
                        onPressed: () {
                          widget.onDelete?.call();
                          Navigator.pop(context);
                        },
                        icon: Icon(Icons.delete_outline,
                            color: theme.colorScheme.error, size: 20),
                        label: Text(s.Hw_Set_Delete,
                            style: TextStyle(color: theme.colorScheme.error)),
                      ),
                    const Spacer(),
                    if (_isEditing)
                      TextButton(onPressed: _reset, child: Text(s.Hw_Set_Reset_Section)),
                    const SizedBox(width: 8),
                    FilledButton(onPressed: _save, child: Text(s.Hw_Set_Save)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Whether [tracker]'s home can draw a section of [type] (#348): the settings only offer those.
/// MyAnimeList (and an unknown tracker) draws them all.
bool homeSectionAvailable(AccountType? tracker, SectionType type) {
  final section = HomeSectionPreference(type: type);
  return switch (tracker) {
    AccountType.anilist => anilistShowsSection(section),
    AccountType.kitsu => kitsuSectionSupported(section),
    AccountType.simkl => type == SectionType.userList ||
        simklHomePlan([HomeSectionPreference(type: SectionType.userList), section]).length > 1,
    _ => true,
  };
}
