# Release Checklist

Run through this before publishing a new version of Cadmus.

CI (`.github/workflows/build-apk.yml`) enforces the first two items on every
push and pull request via a `verify` job. Run them locally too — they are the
cheapest possible bug filter.

## Code
- [ ] `flutter analyze` — no errors (skim the warnings too)
- [ ] `flutter test` — all tests pass
- [ ] Bump `version:` in `pubspec.yaml` (format `x.y.z+buildNumber`)
- [ ] Update `CHANGELOG.md` with the new version's notes

## Functionality smoke test
- [ ] Create a story, write an entry, add a header + inline image (verify
      the new gallery picker works end-to-end)
- [ ] Export an entry as PDF and TXT
- [ ] Set a PIN, lock the app, unlock with PIN, unlock with biometrics
- [ ] Change the PIN — confirm biometric unlock preference is preserved
- [ ] Forgot-PIN recovery flow works with the recovery code shown at setup
- [ ] Publish an entry to Sanctuary (anonymous + named), confirm it appears
      in the feed
- [ ] From a published entry, tap **Share** → **Share card** → confirm the
      native OS share sheet appears with app options (Messages, WhatsApp,
      Instagram, etc.)
- [ ] Toggle Sanctuary off/on in Settings, confirm published entries
      hide/reappear
- [ ] Confirm mercy-rule archiving on an old to-do
- [ ] Upgrade test: install over a previous build and confirm the app opens
      (DB migration runs; the removed `time_capsules` table is dropped)
- [ ] Backup & Export produces a JSON file, and restoring it succeeds

## Store readiness (Android)
- [ ] Signed release keystore configured via GitHub secrets
- [ ] App icon: run `python3 tool/generate_icons.py` (writes every platform
      size), or `dart run flutter_launcher_icons` for the Android/iOS sets
- [x] **User-generated content:** report (piece, reply, comment, user) and
      block (author) are built — see `docs/MODERATION.md` for the runbook.
      Test on a device before release: report requires sign-in; a piece
      reported open by 3 distinct people leaves the feed automatically.
- [ ] Privacy Policy URL ready for Play Console (host `PRIVACY.md`, e.g. via
      the GitHub Pages site)
- [ ] Screenshots captured for store listing (also referenced from `README.md`)
- [ ] Data Safety form completed in Play Console (no ads, no data sales;
      Cloudflare disclosed; no location or weather lookups)
- [ ] `LICENSE` present at the repo root

## Release
- [ ] Tag the release: `git tag vX.Y.Z && git push origin vX.Y.Z`
- [ ] Confirm GitHub Actions built and attached the APK to the new Release
- [ ] Update the download website (`docs/index.html`) version label if shown
- [ ] Announce 🎉

## Backend (apply before release)

- [ ] Re-apply the schema so the live D1 has the moderation and scheduled
      featured tables: `npx wrangler d1 execute cadmus-db --remote --file=schema.sql`
      (idempotent — `CREATE TABLE IF NOT EXISTS`)
- [ ] Deploy the Worker (`npx wrangler deploy`) — activates the 6-hour
      featured cron and `/p/<id>` landing pages
- [ ] Make yourself admin: `npx wrangler secret put ADMIN_USER_IDS`
      (your user id from `SELECT id, email FROM users`; see
      `CLOUDFLARE_SETUP.md`)
- [ ] Share links: set `ANDROID_CERT_SHA256`, replace the manifest host
      placeholder with your Worker domain, rebuild (`flutter pub get`
      first — `app_links` was added)

## Backend cutover (only when migrating providers)

See `MIGRATION_SUPABASE_TO_POCKETBASE.md`. Do not tag a release mid-cutover — run
the full cutover test matrix against the new backend first, and keep
`BACKEND=supabase` as the documented rollback.
