/// Schema version 2: the music pages' own data (playlists, liked songs, listening history).
///
/// A song is stored by its key (`anime_slug/OP1`) with its AnimeThemes JSON (`payload`), so a
/// playlist plays without asking AnimeThemes again.
const List<String> schemaV2Statements = <String>[
  '''
CREATE TABLE music_playlists (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
)
''',
  '''
CREATE TABLE music_playlist_items (
  playlist_id INTEGER NOT NULL REFERENCES music_playlists (id) ON DELETE CASCADE,
  track_key TEXT NOT NULL,
  position INTEGER NOT NULL,
  payload TEXT NOT NULL,
  added_at INTEGER NOT NULL,
  PRIMARY KEY (playlist_id, track_key)
)
''',
  'CREATE INDEX idx_music_playlist_items_order ON music_playlist_items (playlist_id, position)',
  '''
CREATE TABLE music_liked (
  track_key TEXT PRIMARY KEY NOT NULL,
  payload TEXT NOT NULL,
  liked_at INTEGER NOT NULL
)
''',
  '''
CREATE TABLE music_history (
  track_key TEXT PRIMARY KEY NOT NULL,
  payload TEXT NOT NULL,
  played_at INTEGER NOT NULL,
  play_count INTEGER NOT NULL DEFAULT 1
)
''',
  'CREATE INDEX idx_music_history_played ON music_history (played_at)',
];

/// Tables added by version 2 (Storage & Diagnostics counts them too).
const List<String> schemaV2Tables = <String>[
  'music_playlists',
  'music_playlist_items',
  'music_liked',
  'music_history',
];
