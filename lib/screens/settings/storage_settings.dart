import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/screens/settings/diagnostics_screen.dart';
import 'package:mywatchlist/cache/bookmarks.dart';
import 'package:mywatchlist/cache/cachemanager.dart';
import 'package:mywatchlist/data/cache/query_cache.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/utils/app_restart.dart';
import 'package:mywatchlist/screens/settings/prefs/pref_widgets.dart';
import 'package:mywatchlist/services/notifications/notification_service.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/user/private_notes/private_notes_store.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

/// Page scaffold of About, Backup and Storage: large collapsing title and a lazy list.
class SettingsScaffold extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const SettingsScaffold({super.key, required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SettingsSliverHeader(title: title),
          SliverList.list(children: children),
          SliverToBoxAdapter(
            child: SizedBox(height: 32 + MediaQuery.paddingOf(context).bottom),
          ),
        ],
      ),
    );
  }
}

/// One row of a [PrefGroup]: icon, title, optional subtitle and trailing widget.
/// A null [onTap] shows the row disabled. [danger] tints the icon with the danger role.
class SettingsActionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool danger;

  const SettingsActionTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.danger = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final role = AppColors.of(context).danger;
    return ListTile(
      contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 12, 4),
      enabled: onTap != null,
      leading: danger ? Icon(icon, color: role.color) : PrefIcon(icon),
      title: Text(title, style: danger ? TextStyle(color: role.color) : null),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: trailing ??
          (onTap == null
              ? null
              : Icon(Icons.chevron_right_rounded, color: colors.onSurfaceVariant)),
      onTap: onTap,
    );
  }
}

/// "12,3 Mo" for a byte count (1024 steps, one decimal from KB up), with the number
/// format and the unit names of the app language ("12.3 MB" in English).
String formatBytes(int bytes) {
  final units = _byteUnits();
  if (bytes < 1024) return '$bytes ${units[0]}';
  var value = bytes / 1024;
  var i = 1;
  while (value >= 1024 && i < units.length - 1) {
    value /= 1024;
    i++;
  }
  return '${_oneDecimal(value)} ${units[i]}';
}

String _oneDecimal(double value) {
  try {
    return NumberFormat('#,##0.0', Intl.getCurrentLocale()).format(value);
  } catch (_) {
    return value.toStringAsFixed(1);
  }
}

List<String> _byteUnits() {
  try {
    final s = S.current;
    return [s.Sto_Unit_B, s.Sto_Unit_KB, s.Sto_Unit_MB, s.Sto_Unit_GB, s.Sto_Unit_TB];
  } catch (_) {
    return const ['B', 'KB', 'MB', 'GB', 'TB'];
  }
}

/// What the Storage page measures and clears.
class StorageUsage {
  final int images;
  final int temp;
  final int dataBytes;
  final int dataEntries;
  final int bookmarks;
  final int notes;

  const StorageUsage({
    required this.images,
    required this.temp,
    required this.dataBytes,
    required this.dataEntries,
    required this.bookmarks,
    required this.notes,
  });

  int get cachesTotal => images + temp + dataBytes;
}

/// The cache folder of `flutter_cache_manager` inside the temporary directory.
const String _imageCacheFolder = 'libCachedImageData';

int _dirSizeSync(Directory root) {
  var total = 0;
  final stack = <Directory>[root];
  while (stack.isNotEmpty) {
    final current = stack.removeLast();
    final List<FileSystemEntity> entries;
    try {
      entries = current.listSync(followLinks: false);
    } on FileSystemException {
      continue;
    }
    for (final entry in entries) {
      try {
        if (entry is File) {
          total += entry.lengthSync();
        } else if (entry is Directory) {
          stack.add(entry);
        }
      } on FileSystemException {
        // Entry disappeared or became unreadable mid-scan; skip it.
      }
    }
  }
  return total;
}

/// Sizes of the image cache and of the other temporary files; runs in an isolate.
@visibleForTesting
({int images, int other}) scanTempDir(String tempPath) {
  var images = 0, other = 0;
  final dir = Directory(tempPath);
  if (!dir.existsSync()) return (images: 0, other: 0);
  final List<FileSystemEntity> entries;
  try {
    entries = dir.listSync(followLinks: false);
  } on FileSystemException {
    return (images: 0, other: 0);
  }
  for (final entity in entries) {
    final segments = entity.uri.pathSegments.where((s) => s.isNotEmpty);
    final isImages = segments.isNotEmpty && segments.last == _imageCacheFolder;
    var size = 0;
    try {
      if (entity is File) {
        size = entity.lengthSync();
      } else if (entity is Directory) {
        size = _dirSizeSync(entity);
      }
    } on FileSystemException {
      continue;
    }
    if (isImages) {
      images += size;
    } else {
      other += size;
    }
  }
  return (images: images, other: other);
}

/// Deletes the image cache folder; isolate.
void _deleteImages(String tempPath) {
  final dir = Directory('$tempPath/$_imageCacheFolder');
  try {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  } catch (_) {
    // Files in use stay; the next clear takes them.
  }
}

/// Deletes everything in the temporary directory except the image cache; isolate.
void _deleteTemp(String tempPath) {
  final dir = Directory(tempPath);
  if (!dir.existsSync()) return;
  for (final entity in dir.listSync(followLinks: false)) {
    if (entity.uri.pathSegments.where((s) => s.isNotEmpty).last == _imageCacheFolder) continue;
    try {
      entity.deleteSync(recursive: true);
    } catch (_) {
      // A file in use stays; the next clear takes it.
    }
  }
}

/// Measures and clears the caches of the app. Static so tests and other screens reuse it.
abstract final class AppStorage {
  @visibleForTesting
  static Future<Directory> Function() tempDir = getTemporaryDirectory;

  @visibleForTesting
  static Future<void> Function() cancelWorkmanager = _defaultCancelWorkmanager;

  static Future<void> _defaultCancelWorkmanager() async {
    if (!kIsWeb && Platform.isAndroid) {
      await Workmanager().cancelAll();
    }
  }

  static Future<StorageUsage> measure() async {
    var images = 0, other = 0;
    try {
      final temp = await tempDir();
      final scan = await Isolate.run(() => scanTempDir(temp.path));
      images = scan.images;
      other = scan.other;
    } catch (e) {
      debugPrint('Storage scan failed: $e');
    }
    final data = await CacheManager.instance.dataCacheStats();
    final notes = await PrivateNotesStore.instance.export();
    return StorageUsage(
      images: images,
      temp: other,
      dataBytes: data.bytes,
      dataEntries: data.entries,
      bookmarks: Bookmarks.listenable.length,
      notes: (notes['notes'] as Map).length,
    );
  }

  static Future<void> clearImages() async {
    // flutter_cache_manager is not a direct dependency: empty its folder; entries whose
    // file is gone are downloaded again on the next request.
    final temp = await tempDir();
    await Isolate.run(() => _deleteImages(temp.path));
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  }

  static Future<void> clearTemp() async {
    final temp = await tempDir();
    await Isolate.run(() => _deleteTemp(temp.path));
  }

  static Future<void> clearData() async {
    await QueryCache.instance.clearDisk();
    await CacheManager.instance.clearDataCaches();
    await ListStatusCache.instance.clear();
  }

  /// Deletes settings, bookmarks, notes and caches. Accounts (secure storage) stay.
  static Future<void> eraseAll() async {
    await Bookmarks.listenable.clear();
    await PrivateNotesStore.instance.import(
      {'version': PrivateNotesStore.exportVersion, 'notes': const <String, dynamic>{}},
      replace: true,
    );
    await clearImages();
    await clearTemp();
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    try {
      await NotificationService.instance.cancelAll();
    } catch (e) {
      debugPrint('Erase: cancel notifications failed: $e');
    }
    try {
      await cancelWorkmanager();
    } catch (e) {
      debugPrint('Erase: cancel workmanager failed: $e');
    }
  }
}

/// Settings > Storage: what the caches take, a button per cache, and the erase-everything
/// action with a backup shortcut.
class StorageSettingsPage extends StatefulWidget {
  const StorageSettingsPage({super.key});

  @override
  State<StorageSettingsPage> createState() => _StorageSettingsPageState();
}

class _StorageSettingsPageState extends State<StorageSettingsPage> {
  StorageUsage? _usage;
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final usage = await AppStorage.measure();
    if (mounted) setState(() => _usage = usage);
  }

  void _say(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _run(String id, Future<void> Function() action, String label) async {
    if (_busy.isNotEmpty) return;
    setState(() => _busy.add(id));
    try {
      await action();
      if (mounted) _say(id == 'all' ? S.current.Sto_Cleared_All : S.current.Sto_Cleared(label));
    } catch (e) {
      debugPrint('Storage clear $id failed: $e');
      if (mounted) _say(S.current.Sto_Clear_Failed);
    }
    if (mounted) setState(() => _busy.remove(id));
    await _refresh();
  }

  Future<void> _clearAll() => _run('all', () async {
        await AppStorage.clearImages();
        await AppStorage.clearTemp();
        await AppStorage.clearData();
      }, '');

  Future<void> _erase() async {
    final colors = Theme.of(context).colorScheme;
    final choice = await showDialog<_EraseChoice>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(Icons.delete_forever_rounded, color: AppColors.of(dialogContext).danger.color),
        title: Text(S.current.Sto_Erase_Title),
        content: Text(S.current.Sto_Erase_Body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(_EraseChoice.backup),
            child: Text(S.current.Sto_Backup_First),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(S.current.Cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(_EraseChoice.erase),
            child: Text(S.current.Sto_Erase_Confirm),
          ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == _EraseChoice.backup) {
      await AppRoutes.openSettingsPage(context, SettingsSection.backup);
      return;
    }
    setState(() => _busy.add('erase'));
    try {
      await AppStorage.eraseAll();
      if (!mounted) return;
      _say(S.current.Sto_Erased);
      await AppRestart.restart(context);
    } catch (e) {
      debugPrint('Erase failed: $e');
      if (mounted) {
        setState(() => _busy.remove('erase'));
        _say(S.current.Sto_Clear_Failed);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final usage = _usage;
    final idle = _busy.isEmpty;
    final palette = _cacheColors(context);
    return SettingsScaffold(
      title: S.current.Settings_Storage,
      children: [
        _Summary(usage: usage, busy: _busy.contains('all'), onClear: idle ? _clearAll : null),
        PrefGroup(
          title: S.current.Sto_Section_Caches,
          children: [
            _CacheTile(
              color: palette.images,
              icon: Icons.image_outlined,
              title: S.current.Sto_Images,
              subtitle: S.current.Sto_Images_Desc,
              size: usage == null ? null : formatBytes(usage.images),
              busy: _busy.contains('images'),
              onClear: idle && (usage?.images ?? 1) > 0
                  ? () => _run('images', AppStorage.clearImages, S.current.Sto_Images)
                  : null,
            ),
            _CacheTile(
              color: palette.temp,
              icon: Icons.folder_zip_outlined,
              title: S.current.Sto_Temp,
              subtitle: S.current.Sto_Temp_Desc,
              size: usage == null ? null : formatBytes(usage.temp),
              busy: _busy.contains('temp'),
              onClear: idle && (usage?.temp ?? 1) > 0
                  ? () => _run('temp', AppStorage.clearTemp, S.current.Sto_Temp)
                  : null,
            ),
            _CacheTile(
              color: palette.data,
              icon: Icons.dataset_outlined,
              title: S.current.Sto_Data,
              subtitle: usage == null
                  ? S.current.Sto_Data_Desc
                  : '${S.current.Sto_Data_Desc}\n${S.current.Sto_Data_Entries(usage.dataEntries)}',
              size: usage == null ? null : formatBytes(usage.dataBytes),
              busy: _busy.contains('data'),
              onClear: idle && (usage?.dataEntries ?? 1) > 0
                  ? () => _run('data', AppStorage.clearData, S.current.Sto_Data)
                  : null,
            ),
          ],
        ),
        PrefGroup(
          title: S.current.Sto_Section_Data,
          description: S.current.Sto_Section_Data_Desc,
          children: [
            SettingsActionTile(
              icon: Icons.backup_outlined,
              title: S.current.Sto_Backup_First,
              subtitle: usage == null
                  ? S.current.Sto_Backup_First_Desc
                  : '${S.current.Sto_Bookmarks_Count(usage.bookmarks)} · '
                      '${S.current.Sto_Notes_Count(usage.notes)}',
              onTap: () => AppRoutes.openSettingsPage(context, SettingsSection.backup),
            ),
            SettingsActionTile(
              icon: Icons.delete_forever_outlined,
              title: S.current.Sto_Erase,
              subtitle: S.current.Sto_Erase_Desc,
              danger: true,
              trailing: _busy.contains('erase')
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : null,
              onTap: idle ? _erase : null,
            ),
          ],
        ),
        // The database, the request cache (RAM and disk) and the pending edits,
        // formerly Settings > About > Diagnostics.
        const DiagnosticsGroups(),
      ],
    );
  }
}

enum _EraseChoice { backup, erase }

/// The colours of the three caches, shared by the gauge and the rows' dots.
/// Three app roles that stay apart in every theme (the scheme's secondary and tertiary can
/// be near grey).
({Color images, Color temp, Color data}) _cacheColors(BuildContext context) {
  final roles = AppColors.of(context);
  return (
    images: Theme.of(context).colorScheme.primary,
    temp: roles.warning.color,
    data: roles.success.color,
  );
}

/// The top of the page: a half ring split by cache (each segment as long as its share), the
/// total in its middle and "Clear all caches" as a text link under it.
class _Summary extends StatelessWidget {
  final StorageUsage? usage;
  final bool busy;
  final VoidCallback? onClear;

  const _Summary({required this.usage, required this.busy, required this.onClear});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final palette = _cacheColors(context);
    final usage = this.usage;
    final total = usage?.cachesTotal;
    final shares = usage == null || total == 0
        ? const [0.0, 0.0, 0.0]
        : [usage.images / total!, usage.temp / total, usage.dataBytes / total];
    final canClear = total != null && total > 0 && onClear != null && !busy;
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 16, 32, 8),
      child: AspectRatio(
        aspectRatio: 2 / 1.08,
        child: TweenAnimationBuilder<List<double>>(
          tween: _SharesTween(begin: shares, end: shares),
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          builder: (context, value, child) => CustomPaint(
            painter: _GaugePainter(
              shares: value,
              colors: [palette.images, palette.temp, palette.data],
              track: colors.surfaceContainerHighest,
            ),
            child: child,
          ),
          child: Align(
            alignment: const Alignment(0, 0.55),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  S.current.Sto_Summary_Label,
                  style: theme.textTheme.labelLarge?.copyWith(color: colors.onSurfaceVariant),
                ),
                const SizedBox(height: 2),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text(
                    total == null
                        ? S.current.Sto_Calculating
                        : (total == 0 ? S.current.Sto_Summary_Empty : formatBytes(total)),
                    key: ValueKey(total),
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: 40,
                  child: busy
                      ? const Center(
                          child: SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : TextButton(
                          onPressed: canClear ? onClear : null,
                          child: Text(S.current.Sto_Clear_All,
                              style: const TextStyle(fontWeight: FontWeight.w600)),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SharesTween extends Tween<List<double>> {
  _SharesTween({required super.begin, required super.end});

  @override
  List<double> lerp(double t) => [
        for (var i = 0; i < end!.length; i++) begin![i] + (end![i] - begin![i]) * t,
      ];
}

/// A half ring opening downwards: the track, then one rounded segment per share, in order,
/// with a small gap between segments.
class _GaugePainter extends CustomPainter {
  final List<double> shares;
  final List<Color> colors;
  final Color track;

  _GaugePainter({required this.shares, required this.colors, required this.track});

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 14.0;
    final radius = math.min(size.width / 2, size.height) - stroke / 2;
    final center = Offset(size.width / 2, stroke / 2 + radius);
    final rect = Rect.fromCircle(center: center, radius: radius);
    Paint pen(Color c) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, math.pi, math.pi, false, pen(track));
    final shown = [
      for (var i = 0; i < shares.length; i++)
        if (shares[i] > 0.001) i,
    ];
    // The round caps reach past each end: the gap keeps the segments apart.
    final gap = shown.length > 1 ? (stroke + 6) / radius : 0.0;
    final room = math.pi - gap * (shown.length - 1);
    var start = math.pi;
    for (final i in shown) {
      final sweep = room * shares[i];
      final inset = math.min(stroke / 2 / radius, sweep / 2);
      if (sweep > 0) canvas.drawArc(rect, start + inset, math.max(sweep - inset * 2, 0.0001), false, pen(colors[i]));
      start += sweep + gap;
    }
  }

  @override
  bool shouldRepaint(_GaugePainter old) =>
      old.track != track || old.colors != colors || !_same(old.shares, shares);

  static bool _same(List<double> a, List<double> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

class _CacheTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? size;
  final bool busy;
  final VoidCallback? onClear;

  /// Its segment of the gauge.
  final Color color;

  const _CacheTile({
    required this.color,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.size,
    required this.busy,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 12, 4),
      leading: PrefIcon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
      isThreeLine: subtitle.length > 60,
      trailing: busy
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      size ?? '',
                      style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                InkWell(
                  onTap: onClear,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Text(
                      S.current.Sto_Clear,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: onClear == null
                            ? theme.colorScheme.onSurface.withValues(alpha: 0.38)
                            : theme.colorScheme.primary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
