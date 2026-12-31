/// SQLite schema v1 statements for MyWatchList's local Data Layer.
///
/// Every entry is a single SQL statement because Android's SQLiteDatabase.execSQL
/// executes only one statement per call.
const List<String> schemaV1Statements = <String>[
  // 1. Canonical Cross-Tracker Identity Graph
  '''
CREATE TABLE works (
  work_id INTEGER PRIMARY KEY AUTOINCREMENT,
  kind TEXT NOT NULL CHECK (kind IN ('anime', 'manga', 'show', 'movie')),
  created_at INTEGER NOT NULL
)
''',
  '''
CREATE TABLE work_links (
  site TEXT NOT NULL,
  kind TEXT NOT NULL,
  site_id TEXT NOT NULL,
  work_id INTEGER NOT NULL REFERENCES works(work_id) ON DELETE CASCADE,
  how TEXT NOT NULL,
  unlinked INTEGER NOT NULL DEFAULT 0,
  checked_at INTEGER NOT NULL,
  PRIMARY KEY (site, kind, site_id)
)
''',
  'CREATE INDEX idx_work_links_work ON work_links (work_id)',
  '''
CREATE TABLE link_misses (
  site TEXT NOT NULL,
  kind TEXT NOT NULL,
  work_id INTEGER NOT NULL REFERENCES works(work_id) ON DELETE CASCADE,
  checked_at INTEGER NOT NULL,
  retry_after INTEGER NOT NULL,
  PRIMARY KEY (site, kind, work_id)
)
''',

  // 2. List Status Cache
  '''
CREATE TABLE list_status_cache (
  tracker TEXT NOT NULL,
  category TEXT NOT NULL,
  site_id INTEGER NOT NULL,
  owner TEXT,
  status TEXT NOT NULL,
  score INTEGER NOT NULL DEFAULT 0,
  progress INTEGER NOT NULL DEFAULT 0,
  repeating INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (tracker, category, site_id)
)
''',
  'CREATE INDEX idx_list_status_bucket ON list_status_cache (tracker, category)',

  // 3. Coalesced Offline Write Outbox
  '''
CREATE TABLE pending_writes (
  provider TEXT NOT NULL,
  work_id INTEGER NOT NULL REFERENCES works(work_id) ON DELETE CASCADE,
  external_id TEXT,
  kind TEXT NOT NULL,
  changes_json TEXT NOT NULL,
  is_add INTEGER NOT NULL DEFAULT 0,
  is_delete INTEGER NOT NULL DEFAULT 0,
  state TEXT NOT NULL DEFAULT 'pending',
  attempts INTEGER NOT NULL DEFAULT 0,
  last_error TEXT,
  next_retry_at INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (provider, work_id)
)
''',
  'CREATE INDEX idx_pending_writes_drain ON pending_writes (provider, state, next_retry_at)',

  // 4. Unified SWR Disk Query Cache
  '''
CREATE TABLE query_cache (
  cache_key TEXT PRIMARY KEY NOT NULL,
  tracker TEXT,
  tags TEXT NOT NULL,
  payload TEXT NOT NULL,
  byte_size INTEGER NOT NULL,
  fetched_at INTEGER NOT NULL,
  stale_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL,
  last_accessed_at INTEGER NOT NULL
)
''',
  'CREATE INDEX idx_query_cache_tracker ON query_cache (tracker)',
  'CREATE INDEX idx_query_cache_lru ON query_cache (last_accessed_at)',

  // 5. User-Data Tables
  '''
CREATE TABLE bookmarks (
  tracker TEXT NOT NULL,
  kind TEXT NOT NULL,
  item_id TEXT NOT NULL,
  title TEXT NOT NULL,
  image_url TEXT,
  subtitle TEXT,
  mal_id INTEGER,
  added_at INTEGER NOT NULL,
  PRIMARY KEY (tracker, kind, item_id)
)
''',
  'CREATE INDEX idx_bookmarks_added ON bookmarks (added_at DESC)',
  '''
CREATE TABLE private_notes (
  tracker TEXT NOT NULL,
  category TEXT NOT NULL,
  item_id INTEGER NOT NULL,
  note TEXT NOT NULL,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (tracker, category, item_id)
)
''',
  '''
CREATE TABLE mal_web_sections (
  username TEXT NOT NULL,
  section TEXT NOT NULL,
  payload TEXT NOT NULL,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (username, section)
)
''',
  '''
CREATE TABLE drafts (
  scope TEXT NOT NULL,
  target_key TEXT NOT NULL,
  payload_json TEXT NOT NULL,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (scope, target_key)
)
''',
  '''
CREATE TABLE sync_mirror_rules (
  source_tracker TEXT NOT NULL,
  target_tracker TEXT NOT NULL,
  enabled INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (source_tracker, target_tracker)
)
''',
];

/// Every table owned by [AppDatabase], in display order for diagnostics.
const List<String> schemaV1Tables = <String>[
  'works',
  'work_links',
  'link_misses',
  'list_status_cache',
  'pending_writes',
  'query_cache',
  'bookmarks',
  'private_notes',
  'mal_web_sections',
  'drafts',
  'sync_mirror_rules',
];
