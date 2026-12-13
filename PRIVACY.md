# Privacy Policy — Cadmus

_Last updated: 2026-12-11 (Cadmus 1.2.0)_

Cadmus is local-first. Your writing lives on your device, and nothing is
sent anywhere unless a feature you use requires it. This document describes
what the code actually does.

## What stays on your device

Stored locally in an SQLite database (plus app preferences):

- Your pieces (including block content and images), collections, your
  reading font, and settings.
- Your app-lock PIN and recovery code — only as salted SHA-256 hashes.
- The editor's version history of your pieces.
- A backup you export yourself (JSON/PDF/TXT/share-card) goes wherever
  you save or share it.

Local data is never uploaded unless you sign in and use a cloud feature
(below). The app works fully offline.

## What leaves the device, and when

### Location and weather

None. Cadmus does not ask for location permission and does not look up
weather. The small sun and moon symbol on the home screen comes from your
phone's clock.

### Notifications

Cadmus asks for permission to show notifications only after you publish
for the first time, so it can tell you about appreciations and replies to
your published pieces. Declining has no effect on writing.

### Cloud account and community (only if configured and you sign in)

Community features talk to a Cadmus Worker API on Cloudflare
(Workers + D1 + R2) — an instance deployed by you or your provider.
Nothing is sent to it unless the build was configured with
`CLOUDFLARE_API_URL` **and** you sign in.

When you sign in, the following is sent to and stored by that Worker:

- **Account:** your email address and a PBKDF2-SHA256 password hash
  (email/password), or your Google subject ID + email (Google sign-in;
  the ID token itself is verified and not stored). Sessions use a
  30-day JWT, stored on the device in app preferences.
- **Optional sync mirror:** collections and pieces created while signed in
  may be mirrored to your account so you can restore them on another
  device.
- **What you publish:** pieces and replies you choose to publish
  (named or anonymous), comments, replies, claps ("appreciations") and
  view records tied to your account id, plus your display name, avatar
  image and share-card images (stored in R2).
- Turning the Read tab off in Settings hides your published pieces and
  replies (`is_hidden`) without deleting them; deleting a published
  piece removes it from the service.
- **Moderation:** reports you file (target, reason, optional details,
  tied to your account id — one per target) and people you block (your
  account id + theirs) are stored by the Worker. A piece reported by
  three distinct people is hidden from the feed; blocked authors never
  appear in your feed, featured hero, comments or replies. Reports are
  not shown to the reported person.

Cloudflare is the infrastructure processor for the Worker deployment.
Google is involved only if you use Google sign-in.

## What Cadmus does not do

- No ads, no advertising identifiers.
- No analytics or crash-reporting SDKs. The app contains no third-party
  trackers; `debugPrint` logging goes nowhere.
- No selling or sharing your data with data brokers.
- No account is required to write, read, lock, export or back up.

## Your controls

- Use the app entirely offline, or sign out at any time (sign-out clears
  the local session token; server-side rows remain until hidden/deleted
  as above).
- Export a full backup at any time (Menu → Backup & Export) and delete
  the app to erase local data.
- Questions or deletion requests: open an issue on the
  [GitHub repository](https://github.com/hidarami/CADMUS/issues).
