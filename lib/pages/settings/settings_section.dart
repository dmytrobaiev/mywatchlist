import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/jikan_source.dart';

/// One page of the settings hub. `AppRoutes.openSettingsPage` opens any of them, so a
/// feature unit can link to a settings page without importing it.
enum SettingsSection {
  accounts,
  theme,
  language,
  homePage,
  sidebar,
  notifications,
  userPreferences,
  listPreferences,
  animeManga,
  dub,
  downloads,
  backup,
  storage,
  dataSources,
  about,
}

/// Label, description and icon of each settings page (one source for the hub, the stubs
/// and any link to them).
extension SettingsSectionInfo on SettingsSection {
  String get title {
    switch (this) {
      case SettingsSection.accounts:
        return S.current.Settings_Accounts;
      case SettingsSection.theme:
        return S.current.Theme_Settings;
      case SettingsSection.language:
        return S.current.Language_settings;
      case SettingsSection.homePage:
        return S.current.Home_Page_Setting;
      case SettingsSection.sidebar:
        return S.current.Sidebar_Section_Profile;
      case SettingsSection.notifications:
        return S.current.Notification_Settings;
      case SettingsSection.userPreferences:
        return S.current.User_Preferences;
      case SettingsSection.listPreferences:
        return S.current.List_preferences;
      case SettingsSection.animeManga:
        return S.current.Anime_Manga_settings;
      case SettingsSection.dub:
        return S.current.Dub_Settings;
      case SettingsSection.downloads:
        return S.current.Settings_Downloads;
      case SettingsSection.backup:
        return S.current.Backup_And_Restore;
      case SettingsSection.storage:
        return S.current.Settings_Storage;
      case SettingsSection.dataSources:
        return S.current.Dss_Title;
      case SettingsSection.about:
        return S.current.About;
    }
  }

  String get description {
    switch (this) {
      case SettingsSection.accounts:
        return S.current.Settings_Accounts_Desc;
      case SettingsSection.theme:
        return S.current.Theme_setting_desc_v2;
      case SettingsSection.language:
        return S.current.Language_settings_desc_v2;
      case SettingsSection.homePage:
        return S.current.HomePageSettings_desc;
      case SettingsSection.sidebar:
        return S.current.Sidebar_Settings_Desc;
      case SettingsSection.notifications:
        return S.current.Settings_Notifications_Desc;
      case SettingsSection.userPreferences:
        return S.current.User_Preferences_desc;
      case SettingsSection.listPreferences:
        return S.current.List_preferences_desc;
      case SettingsSection.animeManga:
        return S.current.Anime_Manga_settings_desc;
      case SettingsSection.dub:
        return S.current.Dub_Settings_Desc;
      case SettingsSection.downloads:
        return S.current.Settings_Downloads_Desc;
      case SettingsSection.backup:
        return S.current.Backup_And_Restore_desc;
      case SettingsSection.storage:
        return S.current.Settings_Storage_Desc;
      case SettingsSection.dataSources:
        return dataSourceStatus(JikanSource.instance);
      case SettingsSection.about:
        return S.current.About_desc;
    }
  }

  IconData get icon {
    switch (this) {
      case SettingsSection.accounts:
        return Icons.manage_accounts_outlined;
      case SettingsSection.theme:
        return Icons.palette_outlined;
      case SettingsSection.language:
        return Icons.translate;
      case SettingsSection.homePage:
        return Icons.dashboard_customize_outlined;
      case SettingsSection.sidebar:
        return Icons.view_sidebar_outlined;
      case SettingsSection.notifications:
        return Icons.notifications_outlined;
      case SettingsSection.userPreferences:
        return Icons.tune;
      case SettingsSection.listPreferences:
        return Icons.view_list_outlined;
      case SettingsSection.animeManga:
        return Icons.movie_filter_outlined;
      case SettingsSection.dub:
        return Icons.record_voice_over_outlined;
      case SettingsSection.downloads:
        return Icons.download_outlined;
      case SettingsSection.backup:
        return Icons.settings_backup_restore;
      case SettingsSection.storage:
        return Icons.storage_outlined;
      case SettingsSection.dataSources:
        return Icons.dns_outlined;
      case SettingsSection.about:
        return Icons.info_outline;
    }
  }
}

/// Mute status text for [source]: "Tenrai muted until next app opening" for
/// session mutes, "Tenrai muted until ..." with time for 1-hour / 1-day mutes,
/// or null when Tenrai is not muted.
String? jikanMutedText(JikanSource source) {
  if (source.tenraiMutedForSession) {
    return S.current.Dss_Muted_Next_Open;
  }
  final until = source.tenraiMutedUntil;
  if (until == null) return null;
  final locale = Intl.getCurrentLocale();
  final now = source.currentTime;
  final sameDay =
      until.year == now.year && until.month == now.month && until.day == now.day;
  final formatted = sameDay
      ? DateFormat.jm(locale).format(until)
      : DateFormat.MMMd(locale).add_jm().format(until);
  return S.current.Dss_Muted_Until(formatted);
}

/// The data source line of the hub: "Jikan · Tenrai muted until 30 Nov 2026", or the active
/// source alone.
String dataSourceStatus(JikanSource source) {
  final muted = jikanMutedText(source);
  return muted == null ? source.active.label : '${source.active.label} · $muted';
}
