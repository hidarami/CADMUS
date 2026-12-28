# Cadmus

**Write anything. Private first.**

[![Flutter](https://img.shields.io/badge/Flutter-3.41.9-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Platform](https://img.shields.io/badge/Platform-Android%20%C2%B7%20iOS%20%C2%B7%20Web%20%C2%B7%20Desktop-lightgrey)](#download)
[![License](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Backend](https://img.shields.io/badge/Backend-Cloudflare%20Workers%20%2B%20D1%20%2B%20R2-F38020?logo=cloudflare&logoColor=white)](CLOUDFLARE_SETUP.md)

[Download](#download) · [Features](#features) · [Getting started](#getting-started) · [Cloud backend](#cloud-backend) · [Privacy](#privacy)

---

## About

Cadmus is a place to write any kind of writing: a poem, a diary day, an
essay, a chapter, something you can't name yet. Open it, tap **+**, and
write. A title is optional, and so is everything else.

Everything lives on your device by default and works fully offline with no
account. An optional community (the **Read** tab) lets you publish pieces
for other writers to read, appreciate and write back to. It runs on a
Cloudflare Worker that you deploy yourself (see
[CLOUDFLARE_SETUP.md](CLOUDFLARE_SETUP.md)); without one, the app is
local-only.

The design rules are in [design_system.md](design_system.md), the product
in [product.md](product.md), and the direction in [vision.md](vision.md).
If you are continuing the redesign, start with [HANDOFF.md](HANDOFF.md).

## Features

### Writing

- **Pieces and collections.** Tap **+** and write. A piece doesn't need a
  collection; group pieces into collections from the Shelf when you want to.
  Soft-delete with restore from the Bin, and full-text search.
- **Editor.** Bold, italic and images up front; a "more" button opens
  headings, quotes, lists, checklists, alignment, links, code, dividers,
  image grids and embeds. Optional cover image per piece.
- **First line as title.** No title? The first line stands in for it.
- **Version history.** Every save stores a version; restore any of them.
- **Reading fonts.** Pick a reading font in Menu → Appearance.
- **Export.** PDF, plain text, designed share cards, and full JSON backup
  and restore (Menu → Backup & Export).

### Look

- Light and dark, one accent, type-led layouts.
- A small sun or moon on Home that follows the clock. No location, no
  weather lookups.

### Privacy and security

- **Offline first.** SQLite on-device is the source of truth. Cloud features
  are off until you sign in.
- **App lock.** PIN (salted SHA-256, never plaintext), biometrics where
  available, a recovery code, and auto-lock after 5 minutes in the
  background.
- **No ads, no trackers, no analytics SDKs, no location.** See
  [PRIVACY.md](PRIVACY.md).

### Community (optional)

Needs internet, a configured Worker backend, and sign-in (email/password or
Google). It stays out of sight until you choose Menu → Read and share.

- Publish pieces **named or anonymous**, browsable by category.
- Appreciate and comment on pieces and replies.
- **Write back** to someone's piece, privately or publicly.
- Profiles with display name, avatar and bio.
- Turning the Read tab off (Settings) hides your published pieces and
  replies without deleting them.
- Notifications for appreciations and replies are requested after your first
  publish. (On-device display exists; server push is not built yet.)

Not built yet: report and block (required before a public release).

### Navigation

Bottom bar: **Write · Shelf · You** (plus **Read** once the community is on),
with a centre **+** for a new piece. Tap a piece to read it, long-press to
edit, and swipe right to go back.

## Tech stack

| Layer | Choice |
| --- | --- |
| Framework | Flutter 3.41.9 / Dart |
| Local storage | SQLite via `sqflite` (source of truth) |
| State | `provider` |
| Cloud backend | Cloudflare Worker + D1 (SQLite) + R2 — see `cloudflare/` |
| Auth | Worker-issued JWT; email/password (PBKDF2) or Google ID token |
| Notifications | `flutter_local_notifications` (community activity) |

Project layout: `lib/config/` (env, labels), `lib/data/` (SQLite DAOs + backup), `lib/models/`, `lib/providers/`,
`lib/screens/` (by feature area), `lib/services/` (backend adapters, lock,
notifications, export), `lib/theme/`, `lib/widgets/`.

## Getting started

Prerequisites: [Flutter SDK](https://docs.flutter.dev/get-started/install)
3.41.9 (the version CI uses).

```bash
git clone https://github.com/hidarami/CADMUS.git
cd CADMUS
flutter pub get
flutter run          # fully offline/local mode — no setup needed
```

### Configuration

Everything cloud-related is optional. To enable the community, deploy the
Worker (5 minutes, see [CLOUDFLARE_SETUP.md](CLOUDFLARE_SETUP.md)) and pass
its URL at build time:

```bash
flutter run --dart-define=CLOUDFLARE_API_URL=https://cadmus-api.<you>.workers.dev
```

Configuration resolution lives in `lib/config/env.dart`: `--dart-define`
wins, then a local `.env` asset (`flutter_dotenv`) if you bundle one. Copy
`.env.example` to `.env` for local development. Release CI injects the same
values as `--dart-define` from repository secrets, so no credentials file
is ever written to the runner or bundled into the APK.

| Variable | Purpose |
| --- | --- |
| `CLOUDFLARE_API_URL` | Base URL of your Cadmus Worker |
| `GOOGLE_WEB_CLIENT_ID` | Enables Google sign-in (app + Worker verification) |

## Testing & analysis

```bash
flutter analyze   # must report no issues
flutter test      # 23 unit tests, no device or network required
```

CI runs both in a `verify` job before building anything. Tests cover model
serialisation, markdown previews, and sparse/corrupt stored-data handling.
Mercy auto-archiving lives in the SQLite DAO (`TodoDao.archiveExpired()`),
so it is exercised against a real database rather than unit tests.

## Building for release

### Android (what CI does)

Pushing a `v*` tag builds a signed release APK with GitHub Actions
(`.github/workflows/build-apk.yml`) and publishes it to GitHub Releases as
`Cadmus-v<version>-android.apk`.
Required repository secrets: the release keystore fields
(`RELEASE_KEYSTORE_BASE64`, `RELEASE_STORE_PASSWORD`, `RELEASE_KEY_PASSWORD`,
`RELEASE_KEY_ALIAS`) plus optional `CLOUDFLARE_API_URL` and
`GOOGLE_WEB_CLIENT_ID`.

Locally:

```bash
flutter build apk --release \
  --dart-define=CLOUDFLARE_API_URL=https://cadmus-api.<you>.workers.dev
```

(Android release signing reads `android/key.properties` if present; without
it the release build is unsigned. The app id is `com.cadmus.app`.)

### iOS

```bash
flutter build ipa --release
```

(Requires an Apple Developer account and Xcode signing configuration.)

## Cloud backend

The community and optional sync run on a single Cloudflare Worker backed by
D1 (data) and R2 (avatars/share cards). Full setup, schema and endpoint
reference: [CLOUDFLARE_SETUP.md](CLOUDFLARE_SETUP.md) and
[`cloudflare/`](cloudflare/). The app accesses the Worker through
[`CloudflareService`](lib/services/cloudflare_service.dart).
Writing and local storage work offline.

## Download

📥 **[Download the latest release](https://github.com/hidarami/CADMUS/releases/latest)**

The download page in `docs/` is deployable for free with GitHub Pages
(Settings → Pages → `main` branch, `/docs` folder):
https://hidarami.github.io/CADMUS/

## Contributing

Contributions are welcome! Please read [CONTRIBUTING.md](CONTRIBUTING.md) first.

## Privacy

Cadmus is local-first: by default nothing leaves your device. Cloud
features only send data when you sign in and use them.
See [PRIVACY.md](PRIVACY.md).

## License

Distributed under the MIT License. See `LICENSE` for details.
