# HANDOFF: read this first

You are taking over the Cadmus Flutter app mid-redesign. This file is the single
source of truth for **where the project is, what the owner wants, what is left,
and how not to break things.** Read it fully before changing code.

Order of authority when documents disagree:
1. What the owner says in the current conversation.
2. **This file.**
3. `design_system.md` (design rules), then `product.md`, `vision.md`,
   `information_architecture.md`, `DATABASE_SCHEMA.md`, `PRIVACY.md`.
4. `CHANGELOG.md` (what changed and why).
The older text in the repo history (themes, atmosphere, tasks, Sanctuary,
Minimalist Mode, blue accent) is **obsolete**.

---

## 1. The product in one paragraph

Cadmus is a place to **write anything** (poem, diary day, essay, chapter,
something you can't name) without setting anything up. Tap **+**, you are
typing. It is **private first**: everything lives on the device, with PIN and
biometric lock, backups and export. An **optional community** (the **Read**
tab) lets people publish pieces, appreciate them and write back. The direction
is "Wattpad-like but for every kind of writing, and gentler". The owner is a
solo developer on Android. The name is from Cadmus of Greek myth who brought
the alphabet to Greece.

**The one-second test for every change:** tap **+** and be typing within a
second, with nothing to decide first.

## 2. The owner and how to work with them

- They want **finished, complete work, not one fix at a time**. Do not hand
  over partial patches. **Only produce a zip when they say "send the zip".**
- They want honesty. If something is unverified or left undone, say so plainly.
  Never claim something works unless it was checked.
- They are not a designer by trade but have strong taste: **minimal, quiet,
  artistic, not "AI-looking"** (no glow, no tinted gradients, no translucent
  layered cards, no emoji icons, no generic Material look).
- They dislike clutter: **one hero per screen**, nothing fighting for attention.
- They are broke: no real-money features; coins are **deferred**.
- They test on a real Android phone. Anything visual is unseen until they run it.
- On 2026-12-13 the owner explicitly included the editor and readers. Preserve the
  instant writing path, private drafts and explicit publishing confirmation.

## 3. Current state of the repo

- Version `2.0.1+5` includes the refactor based on checkpoint `2be0891`.
  All 101 Dart files under `lib/` are
  reachable from `main.dart`. Home, Shelf and Search share `PieceLibrary`.
  Editor history shares unchanged blocks and copies mutable formatting ranges
  at the controller boundary. Keep those copies when changing history.
- Local verification for 2.0.1 passed Flutter analysis, 57 Flutter tests,
  17 Worker tests and an Android debug build. All 28 preview images matched
  the pre-refactor baseline byte for byte.
- Run the Flutter checks in section 4 and `node --test` inside `cloudflare/`.
  To compare the 28 light and dark screen previews, use
  `flutter test --no-pub --dart-define=CADMUS_PREVIEW=true test/community_ui_test.dart`.
  These previews use bundled test fonts. Device performance, native sign-in,
  biometrics, image pickers, sharing and live community actions still require
  an Android device and configured services.

- The owner merged the redesign (`f0dcf90`), then released **2.0.0**
  (2026-12-13) containing that redesign's completion: the dead-code cuts
  (files the merge had resurrected: atmosphere, tasks, onboarding,
  tutorial, neumorphic widgets, old story screens, themes), Items A–I
  and most of J below, scheduled featured ranking, moderation, share
  links, and Windows fixes to `tool/agent/` so the offline analyzer runs
  on the owner's machine (Windows Dart SDK + file URIs). The Worker is
  deployed at `cadmus-api.mikecairoo.workers.dev` with schema applied,
  cron active, and `ADMIN_USER_IDS` set to the owner's account — see
  `CLOUDFLARE_SETUP.md`. Do not rewrite history.
- **Device check, 2026-12-13.** The installed 2.0.0 release showed a clipped
  byline, an incorrect empty message and invisible profile details. The updated
  layouts have Flutter tests with sample data. Check the next Android build on
  hardware before release. Earlier verification follows.
  - The real Dart analyzer (offline stand-in, see section 4) reports **no real
    errors** in `lib/`. Only third-party packages that could not be fetched
    offline produce noise, which the script filters.
  - `tool/agent/check.py` passes (syntax, imports, member references).
  - Logic run in the Dart VM / SQLite: the v10 database migration, title and
    preview logic, markdown patterns.
  - **Not verified:** all visuals, animation feel, the liquid reveal, the nav
    notch on a real screen, performance, `flutter test`, third-party package
    call signatures (sqflite, intl, ...), Android build.
- `flutter pub get --offline` refreshed the dependency lock and plugin registrations on 2026-12-13.
- `.dart_tool/` may exist from the analyzer setup: **delete it before
  committing or zipping** (it is generated).
- Root files `analyze_check.txt` and `gitstatus.txt` are old junk from before;
  safe to delete (ask the owner).

## 4. How to verify your work (MANDATORY after every batch)

If you have a real Flutter install, use it: `flutter pub get && flutter analyze
&& flutter test`. CI (`.github/workflows`) runs the same.

On Windows after `flutter pub get`, run `pwsh -File tool/agent/verify.ps1`
with `FLUTTER_SDK` set or Flutter on PATH. It runs analysis and tests in
sequence with a 10-minute limit per command (override with `-TimeoutSeconds`).
The analyzer can be quiet for over a minute. Check CPU time on the child
`dartvm.exe` before assuming an idle `dart.exe` means a hang.

If you do **not** have Flutter (sandbox), use the tools in `tool/agent/`:

```bash
# one-time (about 5 minutes, needs github.com + conda.anaconda.org)
python3 tool/agent/setup_offline_analyzer.py

# after every batch of edits
python3 tool/agent/analyze.py          # real analyzer; must print REAL issues: 1 (the known harmless warning)
python3 tool/agent/check.py            # fast static checks; every line must say 0 problems
python3 tool/agent/check.py 'OldName'  # also proves a deleted symbol is gone
```

`analyze.py` type-checks all Flutter and dart:ui usage for real (it found the
`RoundedSuperellipseBorder` API exists in 3.41.9, for example). It cannot see
third-party packages that are not stubbed; those errors are filtered. If you
add a call to a new third-party API, **read its source or docs**: the checker
will not catch a wrong signature.

### Mistakes made in this project (do not repeat)

1. **A regex deletion removed most of a file** (`story_panel.dart`), and nothing
   noticed until a private-type check was added. Never delete code with a
   regex/slice unless you re-read the result. Prefer small exact edits.
2. **A "fix" that corrupted text**: a markdown normaliser matched a closing
   `***` as an opener. It was only caught by running the regex in the Dart VM
   on realistic samples. **Test regex and SQL on real samples.**
3. **A getter was deleted while still used** (`shouldFade`). After deleting a
   member, grep for it and run both tools.
4. **`AppColors.ink/paper/accent` are getters, not constants.** They cannot be
   used in `const` expressions or `const` default parameters. The analyzer
   reports it as `CONST_WITH_NON_CONSTANT_ARGUMENT` etc. Remove `const`.
5. **`flutter pub` removals need `pubspec.yaml` asset entries removed too**
   (an `assets/atmosphere/` entry was left behind once: build would have failed).
6. SQLite: dropping/rebuilding `entries` with foreign keys ON cascades and wipes
   `entry_versions`. The v10 migration copies versions aside first. Keep that
   pattern for any future table rebuild.
7. A `GlobalKey` created in a `StatelessWidget.build` is recreated every
   rebuild. Hold keys in `State`.

## 5. Decisions that are final (do not reopen without asking)

**Product**
- Pieces need no collection (`entries.storyId` is nullable, DB v10). Collections
  are optional groups; deleting one keeps its pieces.
- Title is optional: the first line stands in (`Entry.displayTitle`,
  `displayPreview`). Empty pieces are discarded, not sent to the Bin.
- Vocabulary (`lib/config/labels.dart`): piece, Collection, Shelf, **Read**
  (the community tab, no brand name), Replies, You, **New**. Never "Story",
  "Entry" (in UI), "Sanctuary", "Library" (for own writing), "Reflection".
- Community is **off until asked** (Menu → Read and share, or Settings → Read
  tab). Private by default.
- **Tasks, themes, atmosphere, comfort/sentiment tint, milestones, Minimalist
  Mode, tutorial, onboarding, per-collection lock, location permission,
  confetti, neumorphic widgets, time tracking: all removed.** Keep DB columns
  for compatibility (`moodColor` stays: Reflections use it as an internal flag).
- Weather glyph stays, driven by the clock only (no location).
- Notifications: kept for community activity; permission is asked after the
  first publish. Server push is not built.
- Coins: deferred until there is an active community and a clear purpose.
- No streaks, goals, timers, nags. Nothing reads the user's words for mood.

**Visual (owner's latest direction)**
- **Pure black and pure white only.** Light mode: mostly white, black ink.
  Dark mode: mostly black, white ink. The dominant colour swaps; nothing else
  changes. The accent *is* the ink. Greys are the two colours at reduced
  strength (needed for hierarchy and contrast). No red for destructive actions.
  `AppColors.ink / paper / accent` follow the mode via `AppColors.dark`
  (set by `AppState`).
- **Fluid, organic feel** (surface tension, viscous, metaball-like), but
  restrained: **do not round everything.** Use continuous-corner squircles
  (`Squircle`, `Surface`) where it feels relaxed, and keep straight
  edge-to-edge lines for balance. Soft, diffused shadows only (`SoftShadow`).
- **Motion = critically damped springs, zero bounce** (`lib/theme/motion.dart`:
  `Motion`, `SpringCurve`, `springTo`). Controls **yield on touch**
  (`Pressable`) and **morph** between states. Things should feel connected, not
  floating.
- **Big, visible animation only for important navigation**, not every touch
  and not scroll. Done: the **liquid reveal** (`LiquidRoute`) for the menu and
  for starting a new piece. Reference videos from the owner:
  1. A small black circle button; tapping it grows a black blob (organic edge)
     to a full-screen menu; closing collapses back into the button.
  2. A bottom bar with a smooth scoop cut into its top edge and a circle that
     glides above the active tab (Profile, Saved, Add, Search, More), icon in
     the circle, label below.
  Both are implemented (`LiquidRoute`, `LiquidNavBar`).
- A reference mock (a "learn up" app) uses **S-curve swoosh shapes** and black
  header blocks; this is the character wanted for the community hero.

## 6. What is DONE

Writing flow and data
- Optional collections, DB v10 migration (tested in SQLite), `+` opens the
  editor via a liquid reveal, Home = date + every piece (`WritePanel`), Shelf
  lists collections, `CollectionScreen`, add-to-collection in the editor menu,
  cover image optional (16:9), collapsible toolbar, left-aligned default,
  quiet "word count · Saved", markdown `***bold italic***` fixed.
- The full list of changes is in `CHANGELOG.md` under "Unreleased".

Look and motion
- Bicolor palette (`lib/theme/app_colors.dart`), motion toolkit
  (`lib/theme/motion.dart`), liquid nav bar (`lib/widgets/liquid_nav_bar.dart`,
  wrapped by `main_bottom_nav.dart`), full-screen liquid menu
  (`lib/screens/menu/menu_panel.dart`), solid ink buttons at the top of Home
  (`lib/widgets/ink_button.dart`), animated splash, new icon (black C with a
  split pen nib, `python3 tool/generate_icons.py`), black/white landing page
  (`docs/index.html`), flat switches, labels file, docs rewritten.

Hygiene
- Offline analyzer tooling (`tool/agent/`), tests for title/preview/loose-piece
  logic and labels (`test/models_test.dart`).

### Did the redesign brief get finished? (honest audit)
No. Roughly: the structural work is done and Items A–I plus most of J are
now implemented. Done: one-second writing path, optional collections,
first-line titles, every planned cut, labels, solid menu, splash, icon,
landing page, docs, bicolor palette, motion toolkit, nav bar, liquid menu,
**A** Read panel redesign, **B** featured ranking — now a **scheduled**
system (cron every 6h stores the pick in `featured_current`/`featured_history`;
admin pin via `ADMIN_USER_IDS` overrides; JS tests pass), **C** Saved
snapshots + Continue reading, **D** guaranteed avatar→profile tap + bicolor
profile sheet, **E** profile screen redesign (centered portrait over the restored arch, underlined
Publications/Saved/Replies, one overflow for edits), **F** consolidated
share sheet with richer Magazine card, piece links (`/p/<id>` landing page,
App Links, `app_links` — needs `flutter pub get`), **G** moderation
(report/block end-to-end, auto-hide at 3 distinct reporters, runbook in
`docs/MODERATION.md`), **H** fluid system on Shelf/Collection/Settings/
Fonts/Search/Backup/Auth + spring page transitions theme-wide, **I** zero
hues left in `lib/` (only white/black-with-alpha scrims), **J** design
tokens file, Aa reading sheet with live preview, reading-font shortlist
(4 serif + DM Sans; older keys still render), category auto-suggest at
publish, anonymous-publish explainer. **Not done / gated:** J's "text
decides the form" reader layouts and replies-as-pieces (owner decisions
pending, §10), server push FCM (needs Firebase
config), everything in K (nothing has been seen on a device), and the
release chores in L. The owner asked this question directly; keep this
section honest as you progress.

## 7. What is LEFT (ordered; each item has acceptance criteria)

Verify with section 4 after each item. The following sections include historical acceptance criteria.

### A. Read panel redesign (community home) [owner request, high priority]
Files: `lib/screens/community/community_panel.dart` (2,241 lines; contains the
feed, featured card, tabs, `_PublishSheet`, `AuthSheet`). Recommended: create
`lib/screens/community/read_panel.dart` for the new UI and keep the publish and
auth sheets (make `_PublishSheet` public).
- **Remove the big header** (weather icon, huge "Sanctuary"/"Read" title,
  greeting, Publish button). The owner called it "the least creative part and a
  bad use of space, it pushes everything to half the screen".
- **New hero = the Featured piece**, a full-width **ink-coloured block with an
  S-curve bottom edge** (see the owner's "learn up" reference: black curved
  header on white). Inside: small label (why it is featured), big serif title,
  two-line excerpt, author row (avatar + name), a "Read" action. Hero should be
  about 40-45% of the screen at most, so **more room below for the non-featured
  feed**.
- The persistent top bar (sun/moon glyph left, search + menu `InkButton`s right,
  `home_persistent_ui.dart`) sits over the hero. Ink-coloured buttons vanish on
  an ink hero: give `InkButton` a paper ring, and make the glyph switch to the
  paper colour while the hero is under the bar (the panel reports scroll state
  to `HomeScreen`, which passes an `inverted` flag to `HomePersistentUI`).
- Below the hero: a **segmented control** (For you · Recent · Saved) with a
  sliding underline, one topic menu and feed cards with title, two-line excerpt,
  author avatar + name, read time, appreciations, bookmark.
- Publish is in the editor when Read is enabled. The first-publication invitation remains on an empty Read tab. Keep the single featured piece visible without an empty message.
- Remove all per-category colours and gradients (`_categoryColor`,
  `_entryGradient`, `_avatarColor` in this file): bicolor only.
- Acceptance: no hard-coded hue anywhere in the panel; hero never shows an
  empty state (see B); pull to refresh works; one hero per screen.

### B. Featured rules and function [owner: "fix the feature rules and function to really establish what gets featured"]
Today featuring is a client-side score over whatever page of the feed happens to
be loaded (`_featuredScore` in `community_panel.dart`); `loadFeatured()` in
`CommunityState` is an empty stub; the server has a manual pin table
`featured_entries` whose `POST featured` route lets **any signed-in user** pin
anything (a security hole: restrict to admin ids from an env var).
Implement server-side ranking and document the rules in `product.md`:
- **Eligible:** published, not hidden (`is_hidden = 0`), not reported by 3+
  distinct users (open reports), at least ~150 words, published in the last 14
  days. Anonymous pieces are eligible (shown as Anonymous).
- **Score:** `(appreciations*2 + comments*3 + unique_views*0.25) / (age_hours+6)^1.3`
  (decays smoothly; newer work can compete). Unique views come from the
  existing views table.
- **One per author** in the featured list; an author featured in the last 3
  days is skipped for the hero.
- **Fallback:** if nothing has engagement, feature the newest eligible piece, so
  the hero is never empty.
- **Editorial pin** (admin only) overrides the hero for its duration.
- New route `GET featured/ranked` returning `{pinned, hero, items:[...], reason}`;
  client `CommunityState.loadFeatured()` calls it, with the current client
  ranking as an offline fallback. The hero label shows the reason, e.g.
  "Featured · most appreciated this week".
- Acceptance: deterministic for all viewers, cached briefly, tested with sample
  rows (write a small JS test for the ranking function).

### C. Saved / reading list ("continue reading") [owner request]
Problem the owner described: readers following an **ongoing novel** have no
quick way back; bookmarks exist but are only IDs, and the Saved list is built
from whichever feed pages happen to be loaded, so saved pieces can vanish.
- Persist a **snapshot** per saved piece (id, title, author, author id, excerpt,
  category, saved time) in SharedPreferences (or the local DB) so Saved works
  offline and beyond the loaded feed; refresh from the server when online.
- **Saved** tab in the Read panel: a "Continue reading" row (pieces with
  progress between 3% and 97%, with a thin progress bar, most recent first),
  then Saved. Store reading progress (0..1) and last-read time per piece, updated
  from `community_entry_viewer.dart` with a throttled scroll listener (a tiny
  hook only; do not redesign that screen).
- Optional but valuable: "More from this author" in the profile sheet so a
  reader can jump to the next chapter of an ongoing work.
- Acceptance: a piece saved today is still in Saved after restart with no
  network; progress bar matches where the reader stopped.

### D. Profile sheet from any avatar [owner request]
Avatar taps already open `PublicProfileModal.show(...)` in the feed, featured
card, viewer author row, comments, reply viewer and library. Make this
**guaranteed**: give `UserAvatar` (`lib/widgets/user_avatar.dart`) an
`onTapProfile` behaviour (default on for non-self avatars) so no screen can
forget it, and restyle the sheet (`public_profile_modal.dart`, 444 lines) in
bicolor with `Surface` squircles: large avatar, name, bio, counts, their
pieces (tap to open), **Report** and **Block** actions (see G). `UserAvatar`'s
fallback palette (8 hues) must become ink/paper (bicolor).

### E. Profile screen redesign [owner request]
`lib/screens/community/profile_screen.dart` (977 lines). Same visual system as
the Read panel, with a symmetric arch beneath the portrait and the name, bio and counts on paper,
then Publications / Saved / Replies as the segmented control; no coloured
chips. Keep edit actions (name, bio, photo, sign out) behind one overflow.

### F. Share sheets and links [owner request]
The share sheet and its cards (Editorial, Magazine, Quote Story, Paper) are
**duplicated** in `community_entry_viewer.dart` (~line 1337 onward) and
`entry_read_screen.dart`. Consolidate into `lib/widgets/share/` first.
- Restyle bicolor with `Surface` squircles and the spring `Pressable`.
- **Magazine card is "lacking: just the picture and the title"**: add the
  author, date, a short excerpt or pull quote, category and read time. Show
  the cards in a swipeable pager with a live preview, then "Share image" and
  "Copy link".
- **Embedded link**: public URL per piece, `https://<worker-domain>/p/<id>`.
  - Worker: `GET /p/:id` returns an HTML landing page with Open Graph tags
    (title, excerpt) and a button/automatic redirect: opens the app if
    installed (Android `intent://` URL), otherwise goes to the download page
    (`docs/index.html` or the GitHub releases page).
  - Android App Links: `<intent-filter android:autoVerify="true">` for the
    worker domain in `AndroidManifest.xml`; serve
    `/.well-known/assetlinks.json` from the worker (needs the release signing
    SHA-256 fingerprint in an env var; ask the owner).
  - App: handle the incoming link (add the `app_links` package) and open
    `CommunityEntryViewer` for that id.
  - Only published pieces carry a public link in the share text and Copy link. Keep links off artwork.
  - **Honest limitation to tell the owner:** Instagram Stories cannot make an
    uploaded image clickable by itself. The app can copy the link and say "add
    it as a link sticker". The landing page is
    what the sticker opens. Do not promise more.
- Acceptance: sharing a published piece yields an image + a working link; the
  landing page renders; the link opens the right piece in the app.

### G. Moderation: report + block [owner request; Google Play requires it]
Nothing exists today (the only `is_hidden` is the author's own visibility).
- Worker + `cloudflare/schema.sql`:
  `reports(id, reporter_id, target_type 'entry'|'reply'|'comment'|'user',
  target_id, reason, details, status 'open', created_at)`, unique per
  (reporter, target) so one person cannot brigade; `blocks(blocker_id,
  blocked_id, created_at, PRIMARY KEY(blocker_id, blocked_id))`.
  Routes: `POST reports`, `GET/POST blocks`, `DELETE blocks/:id` (auth).
  **Auto-hide rule:** an entry with 3+ distinct open reporters is excluded from
  feed/featured queries (a `NOT IN` subquery; do not reuse `is_hidden`, which is
  the author's switch). Provide the SQL to review and restore.
- Client: **Report** on pieces, replies, comments and profiles (reason list +
  optional details, a confirmation); **Block** on profiles and author rows.
  Blocked authors disappear from feed, featured, comments and replies (filter
  locally from a stored set, synced to the server). A "Blocked" list in
  Settings with unblock.
- Docs: update `PRIVACY.md`, `CLOUDFLARE_SETUP.md`, `RELEASE_CHECKLIST.md`
  (remove the "not built yet" line when done), add a moderation runbook.

### H. Apply the fluid system to the screens outside the editor/reader
Use `Surface`, `Pressable`, `SpringCurve`, `SoftShadow`, squircle sheets and
dialogs on: Shelf (`library_panel.dart`, `story_card.dart`), `CollectionScreen`,
Settings/Appearance/Fonts, Search, Backup sheet, auth sheet, bottom sheets and
dialogs, lock screens (keep them dark). Page transitions: use a spring-curve
route (`SpringCurve`) instead of `MaterialPageRoute`'s default for pushes
(not for the liquid cases). Keep straight edge-to-edge lines where they give
balance.

### I. Remaining bicolor cleanup (hard-coded colours)
Count of `Color(0x...)`/`Color.fromARGB` outside `app_colors.dart`:
`community_panel` 61, `community_entry_viewer` 31, `profile_screen` 12,
`editor_canvas` 10, `story_cover` 8, `wysiwyg_toolbar` 6, `reflection_viewer` 6,
`library_panel` 4, `user_avatar` 3, `action_pill` 3, `public_profile_modal` 3,
`entry_header_image` 2, `rich_editor_controller` 2, `write_back_sheet` 1,
`reflection_editor_screen` 1. Also `Colors.<hue>` in
`community_entry_viewer` (3), `community_panel` (2), `reflection_editor_screen`
(2), `export_service` (2, PDF; check). White/black with alpha for scrims,
glass and hairlines are fine; any hue (category colours, pink "Love" tags,
yellow highlights, gradients) must go. Editor and reader controls follow ink and paper.

### J. Brief items never finished (from `docs`: the original redesign brief)
- **"The text decides the form."** Not implemented: poems should read with
  preserved line breaks and spacing, essays with a wide measure and drop cap,
  diary entries date-led, derived from the text at render time, with a manual
  override that is never required. (Reader layouts only; the owner said the
  reader is good, so ask before restyling it. Implement as a rendering mode.)
- **"Aa" reading sheet** with live preview (font, size) instead of a long font
  list; **limit reading fonts to 3-4** (there are ~35 now).
- **Scroll motion**: distinctive but cheap (collapsing large titles, light
  parallax, fade-in). Never on every touch; no live blur on scrolling lists.
- **Auto-suggest form from the text** and make categories topic + form.
- **Replies as ordinary pieces** with an "in reply to" link (the existing
  Write Back / Reflections stay for now; the owner likes the idea, wants it
  simpler, and left it undecided).
- Smaller polish: status-bar tint consistent across screens; 44 px touch
  targets everywhere (check the collection card menu); Settings is a long
  scroll, group it; "Publish anonymously" does not say what readers will see;
  floating Appreciate pill covers text in the viewer (add bottom padding or
  tuck it away on scroll); design tokens as code (radius 4/12/16/24/full,
  spacing in steps of 4, ~5 type sizes) in `lib/theme/tokens.dart`.
- Server push for notifications (FCM) and a delivery path to
  `NotificationService.showCommunity`.

### K. Needs a real device before it is called done
Splash timing and look; nav bar notch and stretch; liquid reveal for the menu
and for New (does the wobble look right, any jank, does the editor settle
correctly, does the back gesture play the reverse); Home layout; collapsible
toolbar; contrast in dark mode; the new icon on the launcher (adaptive +
monochrome); landing page in a browser; performance at 60 fps on a mid-range
Android (`RepaintBoundary` around animated parts; no `BackdropFilter` over
scrolling lists).

### L. Release chores
`flutter pub get` (lock), `flutter analyze`, `flutter test`; on the live D1 DB
run `DROP TABLE IF EXISTS todos;` once and apply new schema (reports, blocks);
Play Data Safety form (no location, Cloudflare disclosed); moderation done; set
`ANDROID_CERT_SHA256` for App Links; remove `.dart_tool/`.

## 8. Rules of the road (do not break)

1. Preserve immediate writing, autosave and the separate confirmation before publishing.
2. **Never delete user data.** Keep DB columns and migrations; old backups must
   restore (unknown tables like `todos` are ignored on restore).
3. **Words come from `lib/config/labels.dart`.** Add a label there, not a
   string literal, for anything that names a concept.
4. **One hero per screen; two visible controls at most** besides content and the
   primary action.
5. **No new hues.** If you need emphasis, use weight, size, space, ink strength.
6. **Springs: critical damping only.** No `Curves.elasticOut`, no bounce, no
   overshoot.
7. **No `BackdropFilter` on scrolling content**; glass only for small controls
   floating over content (editor pills).
8. **Do not add packages casually** (each needs `pub get`; this environment
   cannot fetch pub.dev). If needed (`app_links`), add to `pubspec.yaml` and say
   so.
9. **Do not use `const` with `AppColors.ink/paper/accent`.**
10. **Check after every batch** (section 4). Re-read any file you cut a block out
    of.
11. Keep `CHANGELOG.md`, `design_system.md` and this file current.
12. Report honestly: what is done, what is unverified, what is open.

## 9. File map (what matters)

```
lib/
  main.dart                     app bootstrap, providers
  config/labels.dart            the app's own words
  theme/app_colors.dart         black/white palette (ink/paper/accent getters)
  theme/motion.dart             springs, Pressable, Surface, Squircle, SoftShadow, LiquidRoute
  theme/app_theme.dart, app_typography.dart
  providers/                    app_state (pieces, collections, settings),
                                community_state (feed, bookmarks, profile),
                                editor_state (word count, autosave), palette_state (clock glyph)
  data/                         sqflite DAOs, database_helper (v10), backup_service
  models/                       entry (displayTitle/displayPreview), story (= collection), published_entry, ...
  services/                     cloudflare_service (all HTTP), notification_service, export_service, ...
  screens/
    splash_screen.dart          animated pen-nib C and wordmark
    home_screen.dart            shell: panels + LiquidNavBar + top buttons
    home/write_panel.dart       Home tab
    library/                    Shelf (library_panel), collection_screen, story_card
    community/                  Read tab (community_panel), viewer, profile, reflections, write-back
    editor/, entry_read/        private writing, publishing review and reading
    menu/menu_panel.dart        full-screen liquid menu
    settings/, search/, lock/
  widgets/                      liquid_nav_bar, main_bottom_nav, ink_button,
                                user_avatar, staggered_entry, sun_moon_indicator, shared_widgets
cloudflare/                     Worker (src/index.js) + schema.sql + setup docs
tool/agent/                     analyzer + checker for sandboxes without Flutter
tool/generate_icons.py          regenerates every icon size (needs Pillow)
docs/index.html                 landing page (GitHub Pages)
```

Collections are the `Story` model/`stories` table; pieces are the `Entry`
model/`entries` table. Do not rename them in code (DB/backup compatibility);
the UI words come from `Labels`.

## 10. Questions the owner has not answered yet

- Final names for the Shelf tab (currently "Shelf") and whether Replies should
  become ordinary pieces now or later.
- ~~Which 3-4 reading fonts to keep.~~ Provisionally chosen by the agent:
  Crimson Pro, EB Garamond, Lora, Spectral + DM Sans (`AppTypography.curatedReadingFonts`).
  Change that one list if you want different faces.
- ~~Whether to keep "Publish anonymously" and how to word what readers see.~~
  Kept, with an explainer under the toggle ("Readers will see this as
  Anonymous…"). Reword in the publish sheet if you prefer.
- The installed release certificate was registered on Cloudflare. Android verified
  the domain on the test phone. Check store signing separately and confirm the
  public download URL. Instagram requires a Link sticker for Story images.
  Steps in `CLOUDFLARE_SETUP.md` ("Share links" and "Featured ranking").
- ~~Whether the root junk files can go.~~ Deleted 2026-12-13 at owner request.
