# Moderation runbook

How reporting and blocking work, and the SQL an editor uses to review
reports and restore (or remove) content.

## How it works

- **Report** (in-app): from a piece's ••• menu, a profile sheet, or a
  comment/reply. Requires sign-in. One report per reporter per target
  (`UNIQUE(reporter_id, target_type, target_id)` in `reports`), so nobody
  can brigade a piece with repeat reports.
- **Auto-hide:** a piece (`target_type='entry'`) with **3+ distinct open
  reporters** is excluded from the feed (`GET /published`) and from the
  featured ranking, automatically — no editor action needed. Visibility
  is derived live from `status='open'` rows, so changing a report's
  status restores the piece everywhere at once. This is separate from
  the author's own `is_hidden` switch.
- **Block** (in-app): from a profile sheet or a piece's ••• menu. The
  blocked author's pieces, comments and replies disappear **on your
  device** (stored locally, synced to `blocks` when signed in). Unblock
  any time in Settings → Blocked people. Blocking never hides content
  for anyone else.
- The reported person is never shown who reported them or the report text.

## Daily review

```powershell
# Open reports, newest first (entry = piece id, user = person id)
npx wrangler d1 execute cadmus-db --remote --command "
  SELECT target_type, target_id, reason, details, reporter_id, created_at
  FROM reports WHERE status = 'open' ORDER BY created_at DESC LIMIT 50;"

# How many distinct reporters[-progression] on one piece (3+ = auto-hidden)
npx wrangler d1 execute cadmus-db --remote --command "
  SELECT target_id, COUNT(DISTINCT reporter_id) AS reporters
  FROM reports WHERE target_type = 'entry' AND status = 'open'
  GROUP BY target_id ORDER BY reporters DESC;"
```

## Act on a report

```powershell
# Dismiss (piece comes back everywhere; reports stay for the record)
npx wrangler d1 execute cadmus-db --remote --command "
  UPDATE reports SET status = 'dismissed'
  WHERE target_type = 'entry' AND target_id = '<piece-id>';"

# Actioned (you removed/hid the content yourself, e.g. it breaks policy
# but had fewer than 3 reports — optionally also hide it:)
npx wrangler d1 execute cadmus-db --remote --command "
  UPDATE reports SET status = 'actioned'
  WHERE target_type = 'entry' AND target_id = '<piece-id>';
  UPDATE published_entries SET is_hidden = 1 WHERE id = '<piece-id>';"

# Restore a piece hidden by its author flag + these reports
npx wrangler d1 execute cadmus-db --remote --command "
  UPDATE reports SET status = 'dismissed'
  WHERE target_type = 'entry' AND target_id = '<piece-id>';
  UPDATE published_entries SET is_hidden = 0 WHERE id = '<piece-id>';"
```

For a reported **user**, dismissing their reports has no automated
effect (their pieces are judged individually); use the entry queries
above per piece, or set `is_hidden = 1` on all their pieces:

```powershell
npx wrangler d1 execute cadmus-db --remote --command "
  UPDATE published_entries SET is_hidden = 1 WHERE user_id = '<user-id>';"
```

## Schema

`reports` and `blocks` are created by `cloudflare/schema.sql`
(re-runnable, `IF NOT EXISTS`). Apply after deploying the Worker:

```powershell
npx wrangler d1 execute cadmus-db --remote --file=schema.sql
```
