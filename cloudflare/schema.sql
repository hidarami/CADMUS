-- Cadmus API — Cloudflare D1 schema.
-- Mirrors the tables the Dart client uses (see lib/models/ and
-- lib/services/cloudflare_service.dart). Apply with:
--   wrangler d1 execute cadmus-db --remote --file=cloudflare/schema.sql
-- Booleans are stored as INTEGER 0/1 and converted to JSON booleans by the
-- Worker. Timestamps are ISO-8601 UTC text.

CREATE TABLE IF NOT EXISTS users (
  id TEXT PRIMARY KEY,
  email TEXT NOT NULL UNIQUE,
  password_hash TEXT,
  google_sub TEXT UNIQUE,
  display_name TEXT,
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS stories (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL,
  title TEXT NOT NULL DEFAULT '',
  description TEXT NOT NULL DEFAULT '',
  createdAt TEXT NOT NULL,
  updatedAt TEXT NOT NULL,
  isLocked INTEGER NOT NULL DEFAULT 0,
  isDeleted INTEGER NOT NULL DEFAULT 0,
  themeLock TEXT,
  coverImage TEXT
);
CREATE INDEX IF NOT EXISTS idx_stories_user ON stories(user_id, isDeleted);

CREATE TABLE IF NOT EXISTS entries (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL,
  storyId TEXT NOT NULL,  -- '' = a loose piece with no collection
  title TEXT NOT NULL DEFAULT '',
  content TEXT NOT NULL DEFAULT '',
  createdAt TEXT NOT NULL,
  updatedAt TEXT NOT NULL,
  timeSpentSeconds INTEGER NOT NULL DEFAULT 0,
  moodColor TEXT NOT NULL DEFAULT 'default',
  headerImage TEXT,
  headerImageRatio TEXT,
  images TEXT NOT NULL DEFAULT '[]',
  isDeleted INTEGER NOT NULL DEFAULT 0,
  blocks_json TEXT,
  textAlignment TEXT NOT NULL DEFAULT 'justify'
);
CREATE INDEX IF NOT EXISTS idx_entries_user_story ON entries(user_id, storyId, isDeleted);

CREATE TABLE IF NOT EXISTS published_entries (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL,
  title TEXT NOT NULL DEFAULT '',
  content TEXT NOT NULL DEFAULT '',
  blocks_json TEXT,
  is_anonymous INTEGER NOT NULL DEFAULT 0,
  display_name TEXT,
  clap_count INTEGER NOT NULL DEFAULT 0,
  comment_count INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  header_image TEXT,
  header_image_ratio TEXT,
  category TEXT,
  literary_form TEXT NOT NULL DEFAULT 'freeform',
  entry_date TEXT,
  profile_image_url TEXT,
  is_hidden INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS idx_published_feed ON published_entries(is_hidden, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_published_user ON published_entries(user_id);

CREATE TABLE IF NOT EXISTS community_claps (
  entry_id TEXT NOT NULL,
  user_id TEXT NOT NULL,
  created_at TEXT NOT NULL,
  PRIMARY KEY (entry_id, user_id)
);

CREATE TABLE IF NOT EXISTS community_comments (
  id TEXT PRIMARY KEY,
  entry_id TEXT NOT NULL,
  user_id TEXT NOT NULL,
  display_name TEXT,
  body TEXT NOT NULL,
  is_anonymous INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  profile_image_url TEXT
);
CREATE INDEX IF NOT EXISTS idx_comments_entry ON community_comments(entry_id, created_at);

CREATE TABLE IF NOT EXISTS write_backs (
  id TEXT PRIMARY KEY,
  origin_entry_id TEXT NOT NULL,
  inspiration_id TEXT,
  user_id TEXT NOT NULL,
  origin_author_id TEXT,
  title TEXT NOT NULL DEFAULT '',
  content TEXT NOT NULL DEFAULT '',
  blocks_json TEXT,
  is_private INTEGER NOT NULL DEFAULT 1,
  is_anonymous INTEGER NOT NULL DEFAULT 0,
  display_name TEXT,
  header_image TEXT,
  header_image_ratio TEXT,
  category TEXT,
  clap_count INTEGER NOT NULL DEFAULT 0,
  reply_count INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  origin_title TEXT,
  origin_author TEXT,
  origin_excerpt TEXT,
  origin_header_image TEXT,
  inspiration_author TEXT,
  inspiration_title TEXT,
  profile_image_url TEXT,
  is_hidden INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS idx_writebacks_origin ON write_backs(origin_entry_id, is_private, is_hidden);
CREATE INDEX IF NOT EXISTS idx_writebacks_user ON write_backs(user_id);
CREATE INDEX IF NOT EXISTS idx_writebacks_inspiration ON write_backs(inspiration_id);

CREATE TABLE IF NOT EXISTS reflection_replies (
  id TEXT PRIMARY KEY,
  reflection_id TEXT NOT NULL,
  user_id TEXT NOT NULL,
  body TEXT NOT NULL,
  is_anonymous INTEGER NOT NULL DEFAULT 0,
  display_name TEXT,
  created_at TEXT NOT NULL,
  profile_image_url TEXT
);
CREATE INDEX IF NOT EXISTS idx_replies_reflection ON reflection_replies(reflection_id, created_at);

CREATE TABLE IF NOT EXISTS reflection_claps (
  reflection_id TEXT NOT NULL,
  user_id TEXT NOT NULL,
  created_at TEXT NOT NULL,
  PRIMARY KEY (reflection_id, user_id)
);

CREATE TABLE IF NOT EXISTS community_views (
  entry_id TEXT NOT NULL,
  user_id TEXT NOT NULL,
  viewed_at TEXT NOT NULL,
  PRIMARY KEY (entry_id, user_id)
);

CREATE TABLE IF NOT EXISTS featured_entries (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  entry_id TEXT NOT NULL,
  featured_until TEXT NOT NULL,
  created_at TEXT NOT NULL
);

-- Scheduled featured pick: the Worker cron (every 6 hours) recomputes the
-- ranking and stores the winner here (singleton row id = 1). An active
-- editorial pin in featured_entries overrides it in responses.
CREATE TABLE IF NOT EXISTS featured_current (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  entry_id TEXT NOT NULL,
  reason TEXT,
  computed_at TEXT NOT NULL
);

-- Every scheduled hero, newest last. Authors featured in the last 3 days
-- are skipped for the next hero so one voice does not sit on top for days.
CREATE TABLE IF NOT EXISTS featured_history (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  entry_id TEXT NOT NULL,
  user_id TEXT NOT NULL,
  featured_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_featured_history_at ON featured_history(featured_at);

-- Moderation. Reports: one per (reporter, target); an entry reported open
-- by 3+ distinct users is auto-excluded from feed/featured queries (derived
-- live from status='open' rows — set status to 'dismissed'/'actioned' in
-- the runbook to restore it). A piece's own is_hidden switch is separate
-- and untouched by this.
CREATE TABLE IF NOT EXISTS reports (
  id TEXT PRIMARY KEY,
  reporter_id TEXT NOT NULL,
  target_type TEXT NOT NULL,
  target_id TEXT NOT NULL,
  reason TEXT NOT NULL,
  details TEXT,
  status TEXT NOT NULL DEFAULT 'open',
  created_at TEXT NOT NULL,
  UNIQUE (reporter_id, target_type, target_id)
);
CREATE INDEX IF NOT EXISTS idx_reports_target ON reports(target_type, target_id, status);
CREATE INDEX IF NOT EXISTS idx_reports_open ON reports(status, created_at);

CREATE TABLE IF NOT EXISTS blocks (
  blocker_id TEXT NOT NULL,
  blocked_id TEXT NOT NULL,
  created_at TEXT NOT NULL,
  PRIMARY KEY (blocker_id, blocked_id)
);

-- Tasks were removed from the app. On an existing deployment, run once:
--   DROP TABLE IF EXISTS todos;
