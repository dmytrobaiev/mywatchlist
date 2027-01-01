import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/constants/constants.dart' show HomePageTileSize;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_feeds_service.dart';
import 'package:mywatchlist/user/Anilist/anilist_home_preferences.dart';
import 'package:mywatchlist/user/Anilist/anilist_home_preferences_cubit.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/common/app_popup_menu.dart';
import 'package:mywatchlist/widgets/common/custombutton.dart';

/// Opens the AniList home settings (sections, their order and settings, card size).
Future<void> openAnilistHomeSettings(BuildContext context) =>
    AppRoutes.push<void>(context, const AnilistHomeSettingsPage());

/// The AniList home settings, built like MyAnimeList's home settings: the size of the cards,
/// then the sections (add, edit, switch on or off, drag to reorder). Each section has a kind, a
/// media type (anime or manga, where AniList has both), a format for the charts, a custom title
/// and a number of items. Every change is saved at once.
class AnilistHomeSettingsPage extends StatefulWidget {
  const AnilistHomeSettingsPage({super.key, this.preferences, this.service});

  /// Test hooks; default to [AnilistHomePreferencesCubit.instance] and
  /// [AnilistFeedsService.instance].
  final AnilistHomePreferencesCubit? preferences;
  final AnilistFeedsService? service;

  @override
  State<AnilistHomeSettingsPage> createState() => _AnilistHomeSettingsPageState();
}

class _AnilistHomeSettingsPageState extends State<AnilistHomeSettingsPage> {
  AnilistHomePreferencesCubit get _cubit => widget.preferences ?? AnilistHomePreferencesCubit.instance;

  AnilistHomePreferences get _prefs => _cubit.state.preferences;

  @override
  void initState() {
    super.initState();
    _cubit.ensureLoaded();
  }

  void _save(AnilistHomePreferences preferences) => _cubit.update(preferences);

  void _setSections(List<AnilistHomeSection> sections) => _save(_prefs.copyWith(sections: sections));

  void _toggle(int index) {
    final list = [..._prefs.sections];
    list[index] = list[index].copyWith(enabled: !list[index].enabled);
    _setSections(list);
  }

  void _reset() {
    showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(S.current.Hw_Set_Reset_Title),
        content: Text(S.current.Hw_Set_Reset_Body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(S.current.Hw_Set_Cancel)),
          TextButton(
            onPressed: () {
              Navigator.pop(dialog);
              _cubit.reset();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(S.current.Hw_Set_Reset_Done), behavior: SnackBarBehavior.floating),
              );
            },
            child: Text(S.current.Hw_Set_Reset_Action, style: TextStyle(color: Theme.of(dialog).colorScheme.error)),
          ),
        ],
      ),
    );
  }

  Future<void> _clearCache() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(S.current.Hw_Set_Clear_Title),
        content: Text(S.current.Hw_Set_Clear_Body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(S.current.Hw_Set_Cancel)),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(S.current.Hw_Set_Clear_Action, style: TextStyle(color: Theme.of(dialog).colorScheme.error)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    (widget.service ?? AnilistFeedsService.instance).clear();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(S.current.Hw_Set_Cleared), behavior: SnackBarBehavior.floating),
    );
  }

  void _edit({AnilistHomeSection? section, int? index}) {
    showCupertinoDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => AnimatedPadding(
        padding: MediaQuery.of(dialogContext).viewInsets,
        duration: const Duration(milliseconds: 100),
        curve: Curves.decelerate,
        child: AnilistSectionEditDialog(
          section: section,
          canDelete: section != null && _prefs.sections.length > 3,
          onSave: (result) {
            final list = [..._prefs.sections];
            if (index != null) {
              list[index] = result;
            } else {
              list.insert(0, result);
            }
            _setSections(list);
          },
          onDelete: index == null ? null : () => _setSections([..._prefs.sections]..removeAt(index)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return BlocBuilder<AnilistHomePreferencesCubit, AnilistHomeState>(
      bloc: _cubit,
      builder: (context, state) {
        final prefs = state.preferences;
        return Scaffold(
          appBar: AppBar(
            centerTitle: true,
            title: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(S.current.Hw_Set_Title),
                Text(S.current.Ahx_Settings_Section, style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ],
            ),
            elevation: 0,
            actions: [
              IconButton(
                icon: const Icon(Icons.delete_sweep_outlined),
                tooltip: S.current.Hw_Set_Clear_Cache,
                onPressed: _clearCache,
              ),
              IconButton(icon: const Icon(Icons.restore), tooltip: S.current.Hw_Set_Reset, onPressed: _reset),
            ],
          ),
          body: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: ListTile(
                  title: Text(
                    S.current.Prefs_Card_Size,
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Slider(
                    value: prefs.tileSize.index.toDouble(),
                    max: HomePageTileSize.values.length.toDouble() - 1,
                    divisions: HomePageTileSize.values.length - 1,
                    label: prefs.tileSize.name.toUpperCase(),
                    onChanged: (value) {
                      HapticFeedback.lightImpact();
                      _save(prefs.copyWith(tileSize: HomePageTileSize.values[value.toInt()]));
                    },
                  ),
                ),
              ),
              const SliverToBoxAdapter(child: Divider(height: 32)),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Text(
                    S.current.Hw_Set_Sections,
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              if (prefs.sections.length < 40)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: BorderButton(
                      onPressed: () => _edit(),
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
                            style: TextStyle(color: theme.colorScheme.primary, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              SliverReorderableList(
                itemCount: prefs.sections.length,
                onReorder: (from, to) => _save(_prefs.reorder(from, to)),
                itemBuilder: (context, index) => _tile(theme, prefs.sections[index], index),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 32)),
            ],
          ),
        );
      },
    );
  }

  Widget _tile(ThemeData theme, AnilistHomeSection section, int index) {
    return Card(
      key: ValueKey('anilist-home-section-$index-${section.type.name}-${section.category}-${section.filter.name}'),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Icon(section.type.icon, color: theme.colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(child: Text(section.displayTitle(), style: theme.textTheme.titleMedium)),
            IconButton(
              icon: Icon(Icons.edit, size: 20, color: theme.colorScheme.onSurface.withValues(alpha: 0.6)),
              onPressed: () => _edit(section: section, index: index),
              tooltip: S.current.Hw_Set_Edit_Section,
            ),
            Switch(
              value: section.enabled,
              onChanged: (_) => _toggle(index),
              activeThumbColor: theme.colorScheme.primary,
            ),
            ReorderableDragStartListener(
              index: index,
              child: Icon(Icons.drag_handle, color: theme.colorScheme.onSurface.withValues(alpha: 0.5)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Adds or edits one AniList home section: its kind, its media type (anime or manga, when the
/// kind has both), its format (the charts), a custom title and the number of items.
class AnilistSectionEditDialog extends StatefulWidget {
  final AnilistHomeSection? section;
  final bool canDelete;
  final ValueChanged<AnilistHomeSection> onSave;
  final VoidCallback? onDelete;

  const AnilistSectionEditDialog({
    super.key,
    this.section,
    required this.canDelete,
    required this.onSave,
    this.onDelete,
  });

  @override
  State<AnilistSectionEditDialog> createState() => _AnilistSectionEditDialogState();
}

class _AnilistSectionEditDialogState extends State<AnilistSectionEditDialog> {
  late AnilistHomeSectionType _type;
  late String _category;
  late AnilistHomeFilter _filter;
  late int _itemCount;
  late final TextEditingController _title;

  bool get _isEditing => widget.section != null;

  @override
  void initState() {
    super.initState();
    _load(widget.section);
    _title = TextEditingController(text: widget.section?.customTitle ?? '');
  }

  void _load(AnilistHomeSection? section) {
    _type = section?.type ?? AnilistHomeSectionType.trending;
    _category = section?.category ?? _type.categories.first;
    _filter = section?.filter ?? AnilistHomeFilter.all;
    _itemCount = (section?.itemCount ?? 15).clamp(kAnilistHomeMinItems, kAnilistHomeMaxItems);
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  /// Keeps the media type and the format valid for the kind of section.
  void _fix() {
    if (!_type.categories.contains(_category)) _category = _type.categories.first;
    if (!_type.filtered || !AnilistHomeFilter.of(_category).contains(_filter)) _filter = AnilistHomeFilter.all;
  }

  AnilistHomeSection _draft({String? customTitle}) => AnilistHomeSection(
        type: _type,
        category: _category,
        filter: _filter,
        enabled: widget.section?.enabled ?? true,
        itemCount: _itemCount,
        customTitle: customTitle,
      );

  void _save() {
    final title = _title.text.trim();
    widget.onSave(_draft(customTitle: title.isEmpty ? null : title));
    Navigator.pop(context);
  }

  void _resetFields() {
    final section = widget.section;
    if (section == null) return;
    setState(() {
      _load(section);
      _title.text = section.customTitle ?? '';
    });
  }

  Widget _field(ThemeData theme, String label, Widget child) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [Text(label, style: theme.textTheme.bodySmall), const SizedBox(height: 6), child],
        ),
      );

  /// A field that opens a menu, drawn like a dropdown.
  Widget _menuField<T>(
    ThemeData theme, {
    required Key key,
    required IconData icon,
    required String label,
    required List<AppMenuEntry<T>> Function(BuildContext) itemBuilder,
    required ValueChanged<T> onSelected,
  }) {
    final scheme = theme.colorScheme;
    return Material(
      key: key,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.55)),
      ),
      clipBehavior: Clip.antiAlias,
      child: AppPopupMenu<T>(
        matchAnchorWidth: true,
        onSelected: onSelected,
        itemBuilder: itemBuilder,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(icon, size: 20, color: scheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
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

  Widget _typePicker(ThemeData theme) {
    const types = AnilistHomeSectionType.values;
    return _menuField<int>(
      theme,
      key: const ValueKey('anilist-home-type'),
      icon: _type.icon,
      label: _type.label,
      onSelected: (i) => setState(() {
        _type = types[i];
        _fix();
      }),
      itemBuilder: (_) => [
        for (var i = 0; i < types.length; i++)
          AppMenuItem<int>(value: i, icon: types[i].icon, label: types[i].label, selected: types[i] == _type),
      ],
    );
  }

  Widget _filterPicker(ThemeData theme) {
    final filters = AnilistHomeFilter.of(_category);
    return _menuField<int>(
      theme,
      key: const ValueKey('anilist-home-filter'),
      icon: Icons.filter_list_rounded,
      label: _filter.label,
      onSelected: (i) => setState(() => _filter = filters[i]),
      itemBuilder: (_) => [
        for (var i = 0; i < filters.length; i++)
          AppMenuItem<int>(value: i, label: filters[i].label, selected: filters[i] == _filter),
      ],
    );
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
                Text(_isEditing ? s.Hw_Set_Edit_Section : s.Hw_Set_Add_Section, style: theme.textTheme.titleLarge),
                const SizedBox(height: 20),
                _field(theme, s.Hw_Set_Section_Type, _typePicker(theme)),
                if (_type.categories.length > 1)
                  _field(
                    theme,
                    s.Alh_Media_Type,
                    SegmentedButton<String>(
                      key: const ValueKey('anilist-home-category'),
                      showSelectedIcon: false,
                      segments: [
                        for (final c in _type.categories) ButtonSegment(value: c, label: Text(anilistCategoryLabel(c))),
                      ],
                      selected: {_category},
                      onSelectionChanged: (v) => setState(() {
                        _category = v.first;
                        _fix();
                      }),
                    ),
                  ),
                if (_type.filtered) _field(theme, s.Alh_Format, _filterPicker(theme)),
                _field(
                  theme,
                  s.Hw_Set_Custom_Title,
                  TextFormField(
                    controller: _title,
                    decoration: InputDecoration(
                      hintText: _draft().defaultTitle(),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Text('${s.Hw_Set_Items}: ', style: theme.textTheme.bodySmall),
                    Text('$_itemCount',
                        style: TextStyle(color: theme.colorScheme.primary, fontWeight: FontWeight.bold)),
                  ],
                ),
                Slider(
                  value: _itemCount.toDouble(),
                  min: kAnilistHomeMinItems.toDouble(),
                  max: kAnilistHomeMaxItems.toDouble(),
                  divisions: (kAnilistHomeMaxItems - kAnilistHomeMinItems) ~/ 5,
                  label: '$_itemCount',
                  onChanged: (value) => setState(() => _itemCount = value.toInt()),
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    if (_isEditing && widget.canDelete)
                      TextButton.icon(
                        onPressed: () {
                          widget.onDelete?.call();
                          Navigator.pop(context);
                        },
                        icon: Icon(Icons.delete_outline, color: theme.colorScheme.error, size: 20),
                        label: Text(s.Hw_Set_Delete, style: TextStyle(color: theme.colorScheme.error)),
                      ),
                    const Spacer(),
                    if (_isEditing) TextButton(onPressed: _resetFields, child: Text(s.Hw_Set_Reset_Section)),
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
