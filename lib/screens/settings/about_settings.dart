import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:line_icons/line_icons.dart';
import 'package:mywatchlist/constants/constants.dart' show Constants;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/settings/settings_section.dart';
import 'package:mywatchlist/screens/explore/explore_images.dart';
import 'package:mywatchlist/screens/settings/prefs/pref_widgets.dart';
import 'package:mywatchlist/services/updater/release_service.dart';
import 'package:mywatchlist/services/updater/update_controller.dart';
import 'package:mywatchlist/services/updater/update_dialog.dart';
import 'package:mywatchlist/services/usage/usage_ping.dart';
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

export 'package:mywatchlist/services/updater/release_service.dart'
    show ReleaseInfo, ReleaseService, ReleaseAsset, isNewerVersion;

const String _repoUrl = updaterRepoUrl;
const String _malTermsUrl = 'https://myanimelist.net/static/apiagreement.html';
const String _websiteUrl = 'https://mywatchlist.goddivor.dev';
const String _discordUrl = 'https://discord.gg/5fzwYWYdS5';

/// Data sources of the MyWatchList metadata service, credited only on the licences page.
bool _creditsRegistered = false;
void _registerCredits() {
  if (_creditsRegistered) return;
  _creditsRegistered = true;
  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(['TMDB'],
        'Episode pictures, titles and summaries provided by TMDB.\nhttps://www.themoviedb.org\n\nThis product uses the TMDB API but is not endorsed or certified by TMDB.');
    yield const LicenseEntryWithLineBreaks(['TheTVDB'],
        'Logos and artwork provided by TheTVDB.\nhttps://thetvdb.com\n\nPlease consider adding missing information or subscribing.');
    yield const LicenseEntryWithLineBreaks(['Cinemeta'],
        'Movie and series metadata provided by Cinemeta (Stremio).\nhttps://www.stremio.com');
    yield const LicenseEntryWithLineBreaks(['AnimeThemes'],
        'Openings and endings (songs, artists, audio and videos) provided by AnimeThemes.\nhttps://animethemes.moe\n\nThe AnimeThemes API is released under the MIT License.');
  });
}

/// Settings > About: version, changelog, update check, feedback entries, project links and
/// licences.
class AboutSettingsPage extends StatefulWidget {
  /// Replaceable in tests.
  final ReleaseService? releases;

  /// Download and install side of the update dialog; replaceable in tests (they never download).
  final UpdateEnvironment? updateEnvironment;

  const AboutSettingsPage({super.key, this.releases, this.updateEnvironment});

  @override
  State<AboutSettingsPage> createState() => _AboutSettingsPageState();
}

class _AboutSettingsPageState extends State<AboutSettingsPage> {
  PackageInfo? _info;
  /// Null until read from the preferences.
  bool? _usageCount;
  /// Opened here only when the caller injects no service; closed in [dispose].
  late final http.Client? _ownClient = widget.releases == null ? http.Client() : null;
  late final ReleaseService _releases =
      widget.releases ?? ReleaseService(client: _ownClient);

  @override
  void dispose() {
    _ownClient?.close();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    unawaited(_loadUsageCount());
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) setState(() => _info = info);
    } catch (e) {
      if (kDebugMode) debugPrint('Package info failed: $e');
    }
  }

  Future<void> _loadUsageCount() async {
    try {
      final enabled = UsagePing.isEnabled(await SharedPreferences.getInstance());
      if (mounted) setState(() => _usageCount = enabled);
    } catch (e) {
      debugPrint('Usage count setting: $e');
    }
  }

  Future<void> _setUsageCount(bool enabled) async {
    setState(() => _usageCount = enabled);
    await UsagePing.setEnabled(await SharedPreferences.getInstance(), enabled);
  }

  String get _version => _info?.version ?? '';

  String get _platform => kIsWeb ? 'web' : '${Platform.operatingSystem} ${Platform.operatingSystemVersion}';

  void _open(String url) => launchWebView(url, context: context);

  void _issue({required String label, required String title}) {
    final uri = Uri.parse('$_repoUrl/issues/new').replace(queryParameters: {
      'labels': label,
      'title': title,
      'body': S.current.Abt_Issue_Body(_version, _platform),
    });
    _open(uri.toString());
  }

  Future<void> _showChangelog() {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ChangelogSheet(version: _version, releases: _releases, onOpen: _open),
    );
  }

  Future<void> _checkUpdates() {
    return showDialog<void>(
      context: context,
      builder: (_) => UpdateDialog(
        current: _version,
        releases: _releases,
        environment: widget.updateEnvironment,
        onOpen: _open,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    return SettingsScaffold(
      title: SettingsSection.about.title,
      children: [
        _Hero(
          version: info == null ? null : S.current.Abt_Version_Value(info.version, info.buildNumber),
        ),
        // One plain list, then the links as logo buttons.
        SettingsActionTile(
          icon: Icons.new_releases_outlined,
          title: S.current.ChangeLog,
          subtitle: S.current.Abt_Changelog_Desc,
          onTap: info == null ? null : _showChangelog,
        ),
        // F-Droid builds and updates the app itself: no self-updater there.
        if (!Constants.isFdroidBuild)
          SettingsActionTile(
            icon: Icons.system_update_alt_rounded,
            title: S.current.Check_for_updates,
            subtitle: S.current.Abt_Check_Updates_Desc,
            onTap: info == null ? null : _checkUpdates,
          ),
        SettingsActionTile(
          icon: Icons.insights_outlined,
          title: S.current.Abt_Usage_Count,
          subtitle: S.current.Abt_Usage_Count_Desc,
          trailing: Switch(
            value: _usageCount ?? false,
            onChanged: _usageCount == null ? null : _setUsageCount,
          ),
          onTap: _usageCount == null ? null : () => _setUsageCount(!_usageCount!),
        ),
        SettingsActionTile(
          icon: Icons.bug_report_outlined,
          title: S.current.Abt_Report_Bug,
          subtitle: S.current.Abt_Report_Bug_Desc,
          onTap: () => _issue(label: 'bug', title: S.current.Abt_Report_Bug),
        ),
        SettingsActionTile(
          icon: Icons.lightbulb_outline_rounded,
          title: S.current.Abt_Suggest_Feature,
          subtitle: S.current.Abt_Suggest_Feature_Desc,
          onTap: () => _issue(label: 'enhancement', title: S.current.Abt_Suggest_Feature),
        ),
        SettingsActionTile(
          icon: Icons.forum_outlined,
          title: S.current.Abt_Browse_Issues,
          subtitle: S.current.Abt_Browse_Issues_Desc,
          onTap: () => _open('$_repoUrl/issues'),
        ),
        SettingsActionTile(
          icon: Icons.inventory_2_outlined,
          title: S.current.Abt_Releases,
          subtitle: S.current.Abt_Releases_Desc,
          onTap: () => _open('$_repoUrl/releases'),
        ),
        SettingsActionTile(
          icon: Icons.description_outlined,
          title: S.current.Licenses,
          subtitle: S.current.Abt_Licenses_Desc,
          onTap: () {
            // The Explore pictures' licence is listed even when Explore was never
            // opened; registering twice is a no-op.
            ExploreImages.registerLicense();
            _registerCredits();
            showLicensePage(
              context: context,
              applicationName: 'MyWatchList',
              applicationVersion: info == null ? null : '${info.version}+${info.buildNumber}',
            );
          },
        ),
        SettingsActionTile(
          icon: Icons.gavel_rounded,
          title: S.current.Abt_Mal_Terms,
          subtitle: S.current.Abt_Mal_Terms_Desc,
          onTap: () => _open(_malTermsUrl),
        ),
        SettingsActionTile(
          icon: Icons.star_outline_rounded,
          title: S.current.Star_Prompt_Settings_Tile,
          onTap: () => launchWebView(_repoUrl, context: context, external: true),
        ),
        const SizedBox(height: 24),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _LinkButton(
              icon: LineIcons.github,
              tooltip: S.current.Abt_Source_Code,
              onPressed: () => _open(_repoUrl),
            ),
            _LinkButton(
              icon: LineIcons.discord,
              tooltip: S.current.Abt_Discord,
              // The Discord app opens the invite when it is installed.
              onPressed: () => launchWebView(_discordUrl, context: context, external: true),
            ),
            _LinkButton(
              icon: LineIcons.globe,
              tooltip: S.current.Abt_Website,
              onPressed: () => launchWebView(_websiteUrl, context: context, external: true),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(32, 24, 32, 0),
          child: Text(
            S.current.Abt_Unofficial,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ),
      ],
    );
  }
}

/// A raised round button with a logo, for the social links.
class _LinkButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  const _LinkButton({required this.icon, required this.tooltip, required this.onPressed});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(8),
        child: Tooltip(
          message: tooltip,
          child: ElevatedButton(
            onPressed: onPressed,
            style: ElevatedButton.styleFrom(
              shape: const CircleBorder(),
              padding: const EdgeInsets.all(14),
            ),
            child: Icon(icon, size: 26),
          ),
        ),
      );
}

class _Hero extends StatelessWidget {
  final String? version;

  const _Hero({required this.version});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Image.asset(
              'assets/images/mwl-black-bg.png',
              width: 88,
              height: 88,
              cacheWidth: 264,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
              errorBuilder: (_, __, ___) => Container(
                width: 88,
                height: 88,
                color: colors.primaryContainer,
                child: Icon(Icons.movie_outlined, size: 40, color: colors.onPrimaryContainer),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'MyWatchList',
            style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            version ?? S.current.Loading,
            style: theme.textTheme.labelLarge?.copyWith(color: colors.primary),
          ),
          const SizedBox(height: 8),
          Text(
            S.current.Abt_Tagline,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// Release notes of this version, loaded from GitHub with retry and an "open" fallback.
class _ChangelogSheet extends StatefulWidget {
  final String version;
  final ReleaseService releases;
  final void Function(String url) onOpen;

  const _ChangelogSheet({required this.version, required this.releases, required this.onOpen});

  @override
  State<_ChangelogSheet> createState() => _ChangelogSheetState();
}

class _ChangelogSheetState extends State<_ChangelogSheet> {
  late Future<ReleaseInfo?> _future = widget.releases.forVersion(widget.version);

  void _retry() => setState(() => _future = widget.releases.forVersion(widget.version));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      minChildSize: 0.4,
      builder: (context, controller) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(S.current.Abt_Changelog_Title, style: theme.textTheme.titleLarge),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 2, 24, 12),
            child: Text(
              S.current.Abt_Changelog_For(widget.version),
              style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: FutureBuilder<ReleaseInfo?>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snap.hasError) {
                  return _Message(
                    text: S.current.Abt_Load_Failed,
                    actionLabel: S.current.Abt_Try_Again,
                    onAction: _retry,
                  );
                }
                final release = snap.data;
                if (release == null) {
                  return _Message(
                    text: S.current.Abt_Release_Not_Found,
                    actionLabel: S.current.Abt_Open_On_GitHub,
                    onAction: () => widget.onOpen('$_repoUrl/releases'),
                  );
                }
                final lines = (release.body ?? '').trim().split(RegExp(r'\r?\n'));
                if (lines.length == 1 && lines.first.isEmpty) {
                  return _Message(
                    text: S.current.Abt_Changelog_Empty,
                    actionLabel: S.current.Abt_Open_On_GitHub,
                    onAction: () => widget.onOpen(release.url),
                  );
                }
                return ListView.builder(
                  controller: controller,
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  itemCount: lines.length + 1,
                  itemBuilder: (context, i) => i == lines.length
                      ? Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton(
                            onPressed: () => widget.onOpen(release.url),
                            child: Text(S.current.Abt_Open_On_GitHub),
                          ),
                        )
                      : _NoteLine(lines[i]),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// One line of release notes: `#` headings, `-`/`*` bullets, plain text; bold and code
/// markers are dropped.
class _NoteLine extends StatelessWidget {
  final String line;

  const _NoteLine(this.line);

  static String _clean(String s) => s.replaceAll('**', '').replaceAll('`', '');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = line.trim();
    if (text.isEmpty) return const SizedBox(height: 8);
    final heading = RegExp(r'^#{1,6}\s+(.*)$').firstMatch(text);
    if (heading != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 4),
        child: Text(
          _clean(heading.group(1)!),
          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
      );
    }
    final bullet = RegExp(r'^[-*]\s+(.*)$').firstMatch(text);
    if (bullet != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 10, start: 4),
              child: Text('•', style: theme.textTheme.bodyMedium),
            ),
            Expanded(child: Text(_clean(bullet.group(1)!), style: theme.textTheme.bodyMedium)),
          ],
        ),
      );
    }
    return Text(_clean(text), style: theme.textTheme.bodyMedium);
  }
}

class _Message extends StatelessWidget {
  final String text;
  final String actionLabel;
  final VoidCallback onAction;

  const _Message({required this.text, required this.actionLabel, required this.onAction});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton.tonal(onPressed: onAction, child: Text(actionLabel)),
          ],
        ),
      ),
    );
  }
}
