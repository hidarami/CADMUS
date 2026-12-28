# Observability & release visibility

How to answer "how many people are using this, and is it broken?".

Cadmus ships with **zero telemetry today**. This document is the checklist for
adding the minimum needed before a public launch, plus how to get user counts
from the backend.

## What exists now

* GitHub Releases publishes a signed APK on every `v*` tag, with auto-generated
  notes (`.github/workflows/build-apk.yml`).
* `docs/index.html` is a static download page that links to the latest release.
* In-app version is hard-coded in `lib/screens/settings/about_section.dart`
  (`v1.0`).

## What is missing

| Question | Missing piece |
|---|---|
| How many installs / active users? | No analytics |
| Is the app crashing for anyone? | No crash reporting |
| Are users on an old version? | No in-app update check |
| What shipped in this version? | Version not read from the build |

## 1. User counts

The Cloudflare D1 console can count registered accounts with
`SELECT COUNT(*) FROM users`. This count excludes people who write offline
without an account. It cannot measure installs or active devices.

## 2. Analytics + crash reporting

Pick one provider and add it in `lib/main.dart` right after
`WidgetsFlutterBinding.ensureInitialized()`:

* **PostHog** (`posthog_flutter`) — product analytics, generous free tier.
* **Sentry** (`sentry_flutter`) — crash reporting, free tier is enough for a
  small app. Pair with PostHog if you want both.

Suggested event set — deliberately small, and **never** including writing
content:

| Event | Why |
|---|---|
| `app_open` | DAU / retention |
| `entry_created` | Core-loop health (no title or body) |
| `entry_published` | Sanctuary participation |
| `signin_completed` / `signin_failed` | Auth health |
| `export_used` | Data-portability reassurance |

Guard it behind an opt-out switch in Settings, and only send after the user has
seen the onboarding screen.

## 3. Privacy policy update

If you add either provider, `PRIVACY.md` must be updated in the same commit:

* add the provider under **Third-party services**, with what is sent,
* state plainly that entry content, titles and drafts are never transmitted,
* keep the existing "we don't sell your data / no ads / no model training"
  section accurate.

Play Console's Data Safety form has to match this document exactly — an
undeclared analytics SDK is a common rejection.

## 4. In-app update check

Add `package_info_plus` to read the real build version, then compare against:

```
GET https://api.github.com/repos/hidarami/CADMUS/releases/latest
```

Show a non-blocking banner (the existing "What's New" pattern) when
`tag_name` is newer than the installed version. Do not force-update — the app is
offline-first and a stale version is still fully usable.

Also replace the hard-coded `v1.0` in
`lib/screens/settings/about_section.dart` with the value from
`PackageInfo`, so About, the release page and the APK never disagree.

## 5. What to watch after launch

* Crash-free session rate (Sentry).
* `entry_created` per active user — if this drops, the editor regressed.
* `signin_failed` rate — usually a Google OAuth SHA-1 / client-id mismatch, see
  the `DEVELOPER_ERROR` handling in `lib/services/supabase_service.dart`.
* Sanctuary off-toggle rate — if most users turn it off, the community defaults
  are wrong.
