import 'package:flutter/foundation.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/domain/identity/work_identity.dart';

/// Individual mutable fields of a tracker list entry.
enum EntryField {
  status,
  score,
  progress,
  volumes,
  rewatches,
  isRewatching,
  priority,
  rewatchValue,
  startDate,
  finishDate,
  notes,
  tags,
  isPrivate,
  customLists,
}

/// Level of support a tracker offers for a field.
enum FieldSupportKind {
  /// Stored natively with full fidelity.
  native,

  /// Supported, but normalized/converted before sending (e.g. score rounding).
  transformed,

  /// Not supported by this tracker; dropped during planned writes.
  unsupported,
}

/// Score granularity supported by a tracker on the normalized 0–10 scale.
enum ScorePrecision {
  /// Whole integers 0..10 (MyAnimeList, Simkl).
  whole10(1.0),

  /// Half-point steps 0..10 (Kitsu ratingTwenty / 2).
  half10(0.5),

  /// Tenths 0.0..10.0 (AniList POINT_10_DECIMAL / scoreRaw 0..100).
  decimal10(0.1);

  const ScorePrecision(this.step);
  final double step;
}

/// Capability descriptor for one [EntryField] on a tracker.
@immutable
class FieldCapability {
  final FieldSupportKind kind;

  /// Human-readable fallback explanation (used in planners, logs, and default UI
  /// when a specialized localized string is not mapped).
  final String? reason;

  const FieldCapability.native()
      : kind = FieldSupportKind.native,
        reason = null;

  const FieldCapability.transformed(this.reason)
      : kind = FieldSupportKind.transformed;

  const FieldCapability.unsupported(this.reason)
      : kind = FieldSupportKind.unsupported;

  bool get isSupported => kind != FieldSupportKind.unsupported;
  bool get isNative => kind == FieldSupportKind.native;
  bool get isTransformed => kind == FieldSupportKind.transformed;
}

/// Single declarative capability contract per tracker, replacing scattered
/// `if (tracker == ...)` checks across editors, sync dialogs, outbox writers,
/// and browse/ranking filter sheets.
@immutable
class TrackerCapabilities {
  final AccountType tracker;
  final Set<MediaKind> supportedKinds;
  final ScorePrecision scorePrecision;
  final FieldCapability status;
  final FieldCapability score;
  final FieldCapability progress;
  final FieldCapability volumes;
  final FieldCapability rewatches;
  final FieldCapability isRewatching;
  final FieldCapability priority;
  final FieldCapability rewatchValue;
  final FieldCapability startDate;
  final FieldCapability finishDate;
  final FieldCapability notes;
  final FieldCapability tags;
  final FieldCapability isPrivate;
  final FieldCapability customLists;

  /// Whether partial dates (`yyyy-MM` or `yyyy`) round-trip without loss.
  final bool supportsPartialDates;

  /// Browse / ranking filter support.
  final bool supportsCountryFilter;
  final bool supportsSeasonFilter;
  final bool supportsTagFilter;

  const TrackerCapabilities({
    required this.tracker,
    required this.supportedKinds,
    required this.scorePrecision,
    required this.status,
    required this.score,
    required this.progress,
    required this.volumes,
    required this.rewatches,
    required this.isRewatching,
    required this.priority,
    required this.rewatchValue,
    required this.startDate,
    required this.finishDate,
    required this.notes,
    required this.tags,
    required this.isPrivate,
    required this.customLists,
    required this.supportsPartialDates,
    required this.supportsCountryFilter,
    required this.supportsSeasonFilter,
    required this.supportsTagFilter,
  });

  /// Step of the score slider on the normalized 0–10 scale.
  double get scoreStep => scorePrecision.step;

  bool supportsKind(MediaKind kind) => supportedKinds.contains(kind);

  FieldCapability capabilityOf(EntryField field) => switch (field) {
        EntryField.status => status,
        EntryField.score => score,
        EntryField.progress => progress,
        EntryField.volumes => volumes,
        EntryField.rewatches => rewatches,
        EntryField.isRewatching => isRewatching,
        EntryField.priority => priority,
        EntryField.rewatchValue => rewatchValue,
        EntryField.startDate => startDate,
        EntryField.finishDate => finishDate,
        EntryField.notes => notes,
        EntryField.tags => tags,
        EntryField.isPrivate => isPrivate,
        EntryField.customLists => customLists,
      };

  /// Snaps a 0–10 score to this tracker's supported precision.
  double snapScore(double value) {
    if (value <= 0) return 0;
    final clamped = value.clamp(0.0, 10.0);
    return switch (scorePrecision) {
      ScorePrecision.whole10 => clamped.round().clamp(1, 10).toDouble(),
      ScorePrecision.half10 => ((clamped * 2).round().clamp(1, 20)) / 2.0,
      ScorePrecision.decimal10 =>
        double.parse(clamped.toStringAsFixed(1)),
    };
  }

  /// Declarative capabilities for MyAnimeList.
  static const TrackerCapabilities myanimelist = TrackerCapabilities(
    tracker: AccountType.myanimelist,
    supportedKinds: {MediaKind.anime, MediaKind.manga},
    scorePrecision: ScorePrecision.whole10,
    status: FieldCapability.native(),
    score: FieldCapability.transformed('Scores round to whole points (1–10) on MyAnimeList'),
    progress: FieldCapability.native(),
    volumes: FieldCapability.native(),
    rewatches: FieldCapability.native(),
    isRewatching: FieldCapability.native(),
    priority: FieldCapability.native(),
    rewatchValue: FieldCapability.native(),
    startDate: FieldCapability.native(),
    finishDate: FieldCapability.native(),
    notes: FieldCapability.native(),
    tags: FieldCapability.native(),
    isPrivate: FieldCapability.unsupported('MyAnimeList does not support private list entries'),
    customLists: FieldCapability.unsupported('MyAnimeList does not support custom lists'),
    supportsPartialDates: true,
    supportsCountryFilter: false,
    supportsSeasonFilter: true,
    supportsTagFilter: false,
  );

  /// Declarative capabilities for AniList.
  static const TrackerCapabilities anilist = TrackerCapabilities(
    tracker: AccountType.anilist,
    supportedKinds: {MediaKind.anime, MediaKind.manga},
    scorePrecision: ScorePrecision.decimal10,
    status: FieldCapability.native(),
    score: FieldCapability.native(),
    progress: FieldCapability.native(),
    volumes: FieldCapability.native(),
    rewatches: FieldCapability.native(),
    isRewatching: FieldCapability.transformed('Rewatching maps to REPEATING status on AniList'),
    priority: FieldCapability.unsupported('AniList does not support MAL priority levels'),
    rewatchValue: FieldCapability.unsupported('AniList does not support rewatch value ratings'),
    startDate: FieldCapability.native(),
    finishDate: FieldCapability.native(),
    notes: FieldCapability.native(),
    tags: FieldCapability.unsupported('AniList does not have personal entry tags'),
    isPrivate: FieldCapability.native(),
    customLists: FieldCapability.native(),
    supportsPartialDates: true,
    supportsCountryFilter: true,
    supportsSeasonFilter: true,
    supportsTagFilter: true,
  );

  /// Declarative capabilities for Kitsu.
  static const TrackerCapabilities kitsu = TrackerCapabilities(
    tracker: AccountType.kitsu,
    supportedKinds: {MediaKind.anime, MediaKind.manga},
    scorePrecision: ScorePrecision.half10,
    status: FieldCapability.native(),
    score: FieldCapability.transformed('Scores snap to half points (0.5–10) on Kitsu'),
    progress: FieldCapability.native(),
    volumes: FieldCapability.unsupported('Kitsu tracks chapters only, not manga volumes'),
    rewatches: FieldCapability.transformed('Rewatching is tracked via reconsuming count on Kitsu'),
    isRewatching: FieldCapability.transformed('Rewatching maps to reconsuming flag on Kitsu'),
    priority: FieldCapability.unsupported('Kitsu does not support MAL priority levels'),
    rewatchValue: FieldCapability.unsupported('Kitsu does not support rewatch value ratings'),
    startDate: FieldCapability.native(),
    finishDate: FieldCapability.native(),
    notes: FieldCapability.native(),
    tags: FieldCapability.unsupported('Kitsu does not have personal entry tags'),
    isPrivate: FieldCapability.native(),
    customLists: FieldCapability.unsupported('Kitsu does not support custom lists'),
    supportsPartialDates: false,
    supportsCountryFilter: false,
    supportsSeasonFilter: false,
    supportsTagFilter: false,
  );

  /// Declarative capabilities for Simkl.
  static const TrackerCapabilities simkl = TrackerCapabilities(
    tracker: AccountType.simkl,
    supportedKinds: {MediaKind.anime, MediaKind.show, MediaKind.movie},
    scorePrecision: ScorePrecision.whole10,
    status: FieldCapability.native(),
    score: FieldCapability.transformed('Scores round to whole points (1–10) on Simkl'),
    progress: FieldCapability.unsupported('Simkl sync supports status and score only'),
    volumes: FieldCapability.unsupported('Simkl does not track manga'),
    rewatches: FieldCapability.unsupported('Simkl does not expose rewatch count writes'),
    isRewatching: FieldCapability.unsupported('Simkl does not expose rewatching flag writes'),
    priority: FieldCapability.unsupported('Simkl does not support priority levels'),
    rewatchValue: FieldCapability.unsupported('Simkl does not support rewatch value ratings'),
    startDate: FieldCapability.unsupported('Simkl does not support start dates'),
    finishDate: FieldCapability.unsupported('Simkl does not support finish dates'),
    notes: FieldCapability.unsupported('Simkl does not support entry notes'),
    tags: FieldCapability.unsupported('Simkl does not support personal tags'),
    isPrivate: FieldCapability.unsupported('Simkl does not support per-entry privacy'),
    customLists: FieldCapability.unsupported('Simkl does not support custom lists'),
    supportsPartialDates: false,
    supportsCountryFilter: true,
    supportsSeasonFilter: false,
    supportsTagFilter: false,
  );

  /// Fallback empty capability table when no tracker is active.
  static const TrackerCapabilities none = TrackerCapabilities(
    tracker: AccountType.none,
    supportedKinds: {},
    scorePrecision: ScorePrecision.whole10,
    status: FieldCapability.unsupported('No tracker connected'),
    score: FieldCapability.unsupported('No tracker connected'),
    progress: FieldCapability.unsupported('No tracker connected'),
    volumes: FieldCapability.unsupported('No tracker connected'),
    rewatches: FieldCapability.unsupported('No tracker connected'),
    isRewatching: FieldCapability.unsupported('No tracker connected'),
    priority: FieldCapability.unsupported('No tracker connected'),
    rewatchValue: FieldCapability.unsupported('No tracker connected'),
    startDate: FieldCapability.unsupported('No tracker connected'),
    finishDate: FieldCapability.unsupported('No tracker connected'),
    notes: FieldCapability.unsupported('No tracker connected'),
    tags: FieldCapability.unsupported('No tracker connected'),
    isPrivate: FieldCapability.unsupported('No tracker connected'),
    customLists: FieldCapability.unsupported('No tracker connected'),
    supportsPartialDates: false,
    supportsCountryFilter: false,
    supportsSeasonFilter: false,
    supportsTagFilter: false,
  );

  /// Returns the capability matrix for [tracker].
  static TrackerCapabilities of(AccountType tracker) => switch (tracker) {
        AccountType.myanimelist => myanimelist,
        AccountType.anilist => anilist,
        AccountType.kitsu => kitsu,
        AccountType.simkl => simkl,
        AccountType.none => none,
      };
}
