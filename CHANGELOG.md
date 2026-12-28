# Changelog

All notable changes to Cadmus are documented here.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

## [2.0.1] — 2026-12-28

- Added literary forms, document versioning and backup migration. Older pieces keep their text and formatting.
- Added collection ordering and support for exporting a complete work as PDF, EPUB, Markdown or plain text.
- Shared one in-memory library across Home, Shelf and Search. Removed repeated database reads for collection counts and search.
- Reduced work during typing, undo, reading progress updates and clock animation. Kept the editor and reader layouts.
- Consolidated reply controls, avatars, reading time, unlock and Cloudflare calls. Removed unreachable screens and dormant client code.
- Fixed Windows migration tests and preview capture for routes opened from Settings.

- Added a scroll-driven wave to Read, cover parallax, tab transitions and a pen-nib C that draws itself at launch.
- Added editor publishing with confirmation and visible back and edit actions for readers. Public Story sharing copies the URL separately for Instagram’s Link sticker.
- Distinguished missing web client configuration from Google’s Android registration error.

- Restored the profile arch and made the name, bio and counts visible in both themes.
- Protected the featured byline from clipping and removed the false empty message on Read. Topics now use one selector.
- Made publishing a two-step choice and added a scrollable sign-in sheet. Reduced menu type and added display, reading and export controls to Settings.
- Added swipeable share previews. Images are shared directly from the device, with public links separate from the artwork.

## [2.0.0] — 2026-12-13

### Redesign: write anything, private first

**Added**
- A piece no longer needs a collection. **+** opens the editor straight away;
  collections are optional groups opened from the Shelf (`CollectionScreen`).
- First line as title: with no title, the first line stands in for it in
  lists, search, exports and publishing.
- Quiet word count and "Saved" label in the editor bar; "Add to collection"
  and "Add cover image" in the editor's overflow menu.
- New animated splash: a letter is drawn, becomes a C, then the wordmark
  settles in. Tap to skip; reduced motion shortens it.
- New app icon (a calligraphic C with a ball terminal) for every platform,
  with an Android monochrome layer. `tool/generate_icons.py` regenerates all
  sizes.
- New landing page (`docs/index.html`) and web manifest.
- `lib/config/labels.dart`: one place for the app's own words.
- `design_system.md`: the rules every screen is checked against.
- The community appears on request ("Read and share" in the menu, or Settings
  → Read tab) instead of being on by default.

**Changed (design direction, round 2)**
- Pure black and white only. Light mode is mostly white, dark mode mostly
  black; the accent is the ink colour. `AppColors.aqua`/`teal` were replaced
  by `AppColors.accent`/`ink`/`paper`. Destructive actions no longer use red.
- New bottom bar (`LiquidNavBar`): a scoop in the top edge with a circle that
  glides between tabs. The **New** slot opens the editor with a liquid reveal.
- The menu is a full-screen page in the opposite colour that grows out of the
  menu button (`LiquidRoute`). The round buttons on Home are solid ink circles.
- `lib/theme/motion.dart`: critically damped springs, `Pressable`, squircle
  `Surface`, soft shadows, liquid blob route.
- App icon, web manifest and landing page are black and white.

**Changed**
- Local DB schema 9 → 10: `entries.storyId` is nullable (version history is
  preserved by the migration). Deleting a collection keeps its pieces.
- Vocabulary: entry → piece, story → collection, Library → Shelf,
  Sanctuary → Read, Reflections → Replies.
- Editor toolbar shows bold, italic and image, with a "more" button for the
  rest. Cover images have a single 16:9 crop. New pieces default to
  left-aligned text.
- The menu panel is opaque. Switch off-state no longer has an outline. Muted
  text colours raised to meet AA contrast.
- Home shows the date and every piece, most recently edited first.
- Notifications are now for community activity, and permission is asked
  after the first publish rather than at launch.
- Markdown: `***bold italic***` is supported and the `***text**` typo no
  longer leaves stray asterisks.
- Privacy policy, README, vision, product and IA documents rewritten to match.

**Removed**
- Tasks (model, DAO, UI, archive sheet, cloud endpoints, `todos` table).
- The atmosphere system: 21 manual themes, weather and time painters, comfort
  tint with its text-sentiment detection, word-milestone messages.
- Location permission and the `geolocator` package; no weather lookups.
- Minimalist Mode, the tutorial overlay, onboarding slides and the mode-choice
  screen, per-collection theme lock, "Proof of Work" time tracking and its
  display, banner-ratio picker, confetti, neumorphic widgets, and several
  unused screens and widgets. (A later merge resurrected some of these
  files unreachable from `main.dart`; they are deleted again so
  `flutter analyze` is clean.)

### Changed (Read panel, featured, saved — round 3)

- **Read panel redesigned** (`lib/screens/community/read_panel.dart`): the
  big header is gone. The hero is the featured piece — a full-width ink
  block with an S-curve bottom edge. Below it, a spring segmented control
  (For you · Recent · Saved), a Publish pill, a fade-edged category chip
  row, and squircle feed cards. `community_panel.dart` now holds only the
  publish and auth sheets. `InkButton` gained a paper ring and the
  sun/moon glyph flips to paper while the hero is under the top bar.
- **Featured is decided by the server** (`GET /featured/ranked`): eligible
  pieces (≥150 words, last 14 days, not hidden, not reported by 3+) ranked
  by `(appreciations*2 + comments*3 + uniqueViews*0.25) / (ageHours+6)^1.3`,
  one per author, with a newest-piece fallback so the hero is never empty.
  Rules documented in `product.md`. Editorial pins now require the
  `ADMIN_USER_IDS` env var (previously any signed-in user could pin).
  The app keeps the same ranking as an offline fallback.
- **Saved works offline and survives restarts**: bookmarking now stores a
  snapshot of the piece, refreshed from the feed/server when available.
  The Saved segment leads with **Continue reading** (3%–97% read, most
  recent first, thin progress bar); reading progress is recorded from the
  entry viewer.
- **Avatars always open the author's profile** (`UserAvatar` gained a
  default profile tap for non-self avatars) in bicolor ink/paper. The
  profile sheet is restyled with squircle cards.
- `tool/agent/` offline analyzer now runs on Windows (Windows Dart SDK,
  proper file URIs, fixed path-separator bug in `check.py`).

### Changed (profile, share, moderation, fluid system — round 4)

- **Featured is now scheduled:** a Worker cron (every 6 hours) recomputes
  the score ranking and stores the pick (`featured_current`); every pick
  is recorded (`featured_history`) so authors rotate. An editorial pin
  (`ADMIN_USER_IDS` only) still overrides. Setup guide in
  `CLOUDFLARE_SETUP.md`.
- **Profile (You) redesigned** to match Read: ink S-curve header (avatar,
  name, bio, three stats), Publications/Saved/Replies segmented control,
  and one overflow holding every edit action including sign out.
- **Share sheet consolidated** into `lib/widgets/share/` (one
  implementation for all readers), restyled bicolor; the Magazine card
  now carries excerpt, author, date, read time and the short link in its
  footer (all formats print the link). Swipe the preview to cycle
  formats; **Share image** and **Copy link** actions (the shared text
  always includes the piece link). New `app_links` dependency.
- **Piece links:** `https://<worker>/p/<id>` serves an Open-Graph landing
  page with an app intent; Android App Links are wired (manifest host +
  `ANDROID_CERT_SHA256` — see the setup guide). Tapping a link opens the
  piece in the app.
- **Moderation:** report (piece/reply/comment/user, one per reporter) and
  block (local + synced). Three distinct open reports hide a piece from
  feed and featured automatically. Blocked authors vanish from feed,
  hero, comments and replies; unblock in Settings → Blocked people.
  Runbook: `docs/MODERATION.md`.
- **Fluid system applied** to Shelf, Collection, Settings, Fonts, Search,
  Backup and auth sheets (`Surface`, `Pressable`, squircle sheets); page
  pushes now glide on a critically damped spring theme-wide.
- **Zero hues left in `lib/`**: cover palettes, avatar fallbacks,
  highlight swatches and gradients are neutral black/white steps.
- **Reading fonts** are a curated shortlist (Crimson Pro, EB Garamond,
  Lora, Spectral, DM Sans in `AppTypography.curatedReadingFonts`); the
  reader gained an **Aa sheet** with live preview (font + size). The
  publish sheet now suggests a category from the piece's own words and
  explains what "Publish anonymously" shows readers. Design tokens live
  in `lib/theme/tokens.dart`.
- The last analyzer warning (`UNAWAITED_RETURN_IN_TRY_BLOCK`) is fixed —
  `flutter analyze` / offline analyzer report 0 real issues. Root junk
  files (`analyze_check.txt`, `gitstatus.txt`) deleted.

### Added
- `lib/config/env.dart` — central configuration layer. `--dart-define` values
  take precedence over the optional `.env` asset, so release builds carry no
  credentials file.
- `lib/services/backend_service.dart` and `lib/services/backend.dart` — a
  backend adapter contract plus a single seam, so the cloud provider can be
  swapped without touching any screen.
- `backend/pocketbase/` — PocketBase collection definitions (11 collections with
  fields and API rules) and hosting notes, plus a full migration guide at
  `MIGRATION_SUPABASE_TO_POCKETBASE.md`.
- `LICENSE` (MIT), matching the badge already in the README.
- Real test suite: `test/models_test.dart`, 21 tests covering model
  serialisation, markdown previews and the mercy-rule archiving thresholds.
  Replaces the default Flutter counter template.
- CI now runs a `verify` job (`flutter analyze` + `flutter test`) before
  building, and pull requests no longer produce APKs.

### Changed
- Release builds receive `SUPABASE_URL`, `SUPABASE_ANON_KEY` and
  `GOOGLE_WEB_CLIENT_ID` through `--dart-define`; CI no longer writes a `.env`
  file to the runner.
- `.env` is no longer bundled as a Flutter asset. Local development uses
  `flutter run --dart-define-from-file=.env`.
- `authorLabel` on `PublishedEntry` and `CommunityComment` now trims
  whitespace, so a whitespace-only display name can no longer render as a blank
  byline.

### Removed
- **Time Capsules**, removed in full: the `TimeCapsule` model, `CapsuleDao`, the
  local `time_capsules` table, the `upsertCapsule` cloud write, the "capsule
  ready" notification and the "on this day" resurfacing helper. Local DB schema
  goes 7 → 8 and drops the orphaned table on upgrade; older backups restore
  normally and simply skip it. `DATABASE_SCHEMA.md` and the help docs no longer
  mention it.

---

## [1.1.0] — 2026-12-10

### Changed
- **Renamed PenHaven → Cadmus** across the app (Dart package `cadmus`,
  Android application id `com.cadmus.app`, iOS/macOS/Windows/web names)
  and the GitHub repository. Installing 1.1.0 over 1.0.x is a fresh
  install (new app id) — export a backup first if you need your data.
- **Backend migrated Supabase → Cloudflare.** Auth, sync mirror, Sanctuary
  and media now run on a Cloudflare Worker with D1 + R2 (`cloudflare/`),
  behind the same `BackendService` contract. Email/password accounts
  (PBKDF2-SHA256) and Google sign-in (ID token verified by the Worker) are
  supported; other social providers return a graceful unavailable message.
  The app remains fully offline-first and works with no backend configured.
  See `CLOUDFLARE_SETUP.md`.
- **Docs rewritten to match the code.** README, the download page
  (`docs/index.html`), Privacy Policy, database schema doc, onboarding,
  nav-tutorial and Settings → About texts now describe implemented
  behaviour only. Legacy philosophy documents (vision/product/etc.) are
  kept for history and flagged as outdated in the README.

### Fixed
- Share-card links no longer build through the retired Supabase Edge
  Function; the hosted R2 image URL is shared directly.
- Nav tutorial claimed double-tap opens the editor in the reader; only
  long-press does. Text corrected.
- "Backend not configured" Sanctuary screen pointed at Supabase settings;
  now names `CLOUDFLARE_API_URL`.

### Removed
- Supabase backend (`supabase_flutter`,
  `lib/services/supabase_service.dart`, `supabase/functions/`), the
  unimplemented PocketBase placeholder (`backend/`, its migration doc),
  and the Deno config for edge functions.
- Dead code: `PremiumService` stub (never called; no paywall exists) and
  `Todo.shouldAutoArchive` (superseded by `TodoDao.archiveExpired()`, the
  live mercy auto-archive path). Test count 25 → 23.

---

## [1.0.1] — 2026-12-10

### Fixed
- **Compile error**: removed the dead `_NavBtn` widget in
  `reflection_viewer.dart`, which referenced an undefined `ImageFilter` and
  was never used — the app's only analyzer error.
- **Analyzer hygiene**: 616 issues → 0. Deprecated `Color.withOpacity`
  migrated to `withValues(alpha:)` (467 sites), `Color.value` → `toARGB32()`,
  Supabase `anonKey` → `publishableKey`; `dart fix` applied const,
  super-parameter and `@override` cleanups. All 9 warnings (unused
  locals/imports/elements) resolved.
- **Async context safety**: 17 `use_build_context_synchronously` sites now
  guard with the correct context's `mounted` check or capture `Navigator`
  before popping. This includes the write-back sheet, which pushed the
  editor using an already-popped sheet's context (and whose post-editor
  refresh could never run).
- **`return` in `finally`** (lock screen biometric unlock) restructured.
- **Model robustness**: `Story`, `Entry` and `Todo` `fromMap` no longer throw
  on sparse or corrupt stored rows (missing fields, boolean flags, invalid
  dates, corrupt images JSON) — backups and legacy rows load with sane
  defaults instead of crashing.
- **`Entry.isSameDayAs`** ignored the year (day+month only); it now compares
  the full calendar day. Added `isSameMonthDayAs` for anniversary checks.
- 14 silent `catch (_) {}` blocks now log via `debugPrint`; `AuthService`
  switched from `print` to `debugPrint`.
- **Version drift**: `android/app/build.gradle.kts` hardcoded
  `versionCode 1` / `versionName "1.0.0"`; it now reads
  `flutter.versionCode`/`flutter.versionName` from `pubspec.yaml` (1.0.1+2).

### Removed
- Tracked `node_modules/` (164 files). `sharp` is a dev-only icon tool;
  `node_modules/` is now gitignored and regenerated by `npm install`.

### Added
- Regression tests for anniversary semantics and sparse/corrupt model
  parsing. Suite grows 21 → 25 tests, all passing.

---

## [1.0.0] — 2026-07-27

### Fixed
- **Share sheet**: the Sanctuary share sheet's "Share card" button now
  correctly hands off to the OS share sheet before dismissing itself —
  previously the sheet closed before the share dialog could appear, so no
  app picker ever showed up.
- **Security**: PINs and recovery codes are now stored as salted SHA-256
  hashes instead of a reversible encoding.
- **App Lock**: changing your PIN no longer silently disables biometric
  unlock if you had it enabled.
- Milestone celebration banner now displays for the intended 3.5 seconds
  (was truncated to 3s by an integer-division typo).

### Changed
- Replaced `image_picker` with `wechat_assets_picker` for gallery image
  selection across the whole app (header images, inline images, story
  covers, profile photo, banner). The picker is now themed to match the
  app's accent color for a more integrated feel.
- Recovery code generation now uses a cryptographically secure random
  source instead of a timestamp-derived value.

### Added
- GitHub Actions workflow now publishes signed release APKs to GitHub
  Releases automatically on version tags.
- README, Privacy Policy, and Contributing guide for public release.
- Simple static download website (`docs/index.html`), deployable for free
  via GitHub Pages.

---

## [0.x] — Pre-release

Initial development of the core writing experience, atmosphere system,
Sanctuary community features, and app lock.
