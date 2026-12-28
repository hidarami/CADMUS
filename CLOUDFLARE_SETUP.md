# Cloudflare setup — Cadmus backend

Cadmus's optional cloud features (accounts, Sanctuary, sync mirror, media)
run on a single Cloudflare **Worker** backed by **D1** (data) and **R2**
(avatars + share cards). The Dart client is
`lib/services/cloudflare_service.dart`; the Worker is `cloudflare/src/index.js`.
Everything is documented from the code as of 1.1.0 — the previous
Supabase/PocketBase backends are retired.

## Prerequisites

- A Cloudflare account (free tier is enough)
- Node.js, for Wrangler: `npx wrangler …` works without a local install

## 1. Log in

```powershell
npx wrangler login
```

Approve the OAuth prompt in your browser.

## 2. Create D1 + R2

```powershell
cd cloudflare
npx wrangler d1 create cadmus-db
npx wrangler r2 bucket create cadmus-media
```

Wrangler prints a `database_id` for the new D1 database — paste it into
`cloudflare/wrangler.toml` (replace `PLACEHOLDER_D1_ID`).

## 3. Apply the schema

```powershell
npx wrangler d1 execute cadmus-db --remote --file=schema.sql
```

This creates all tables in `schema.sql` (users, stories/entries/todos
mirror, published entries, claps, comments, write-backs, replies, views,
featured).

For an existing D1 database created before literary forms were added, apply
`cloudflare/migrations/0001_literary_form.sql` once before deploying the
updated Worker. The full schema already includes both fields for new databases.

## 4. Secrets

```powershell
# JWT signing secret (generate a fresh random value; rotating it logs everyone out)
python -c "import secrets; print(secrets.token_hex(32))" | npx wrangler secret put JWT_SECRET

# Optional: enables Google sign-in verification on the Worker.
# Must be the same web client id the app is built with.
npx wrangler secret put GOOGLE_WEB_CLIENT_ID
```

Passwords are hashed server-side with PBKDF2-SHA256 (100k iterations);
sessions are HS256 JWTs valid for 30 days.

## 5. Deploy

```powershell
npx wrangler deploy
```

Wrangler prints a URL like `https://cadmus-api.<your-subdomain>.workers.dev`.
Smoke-test it:

```powershell
curl https://cadmus-api.<your-subdomain>.workers.dev/health
# {"ok":true,"service":"cadmus-api"}
```

## 6. Point the app at it

```bash
flutter run --dart-define=CLOUDFLARE_API_URL=https://cadmus-api.<you>.workers.dev
# optional, for Google sign-in:
#   --dart-define=GOOGLE_WEB_CLIENT_ID=<your-web-client-id>
```

For CI release builds, add a repository secret `CLOUDFLARE_API_URL`
(and `GOOGLE_WEB_CLIENT_ID` if used); `.github/workflows/build-apk.yml`
already forwards both as `--dart-define`.

Local development: `npx wrangler dev` serves the Worker on
`http://localhost:8787`. From the Android emulator use
`http://10.0.2.2:8787`; from a real device, deploy (or use a tunnel).

## Featured ranking + becoming an admin (editor)

The Read hero is picked automatically: a cron trigger runs the ranking
every 6 hours and stores the winner (`featured_current`); the hero rotates
away from authors featured in the last 3 days (`featured_history`).
`GET /featured/ranked` serves the scheduled pick, or ranks live if none is
fresh yet — so featuring works even before the cron's first run. An
editorial pin overrides the scheduled pick for its duration. The full
rules are in `product.md` ("What gets featured").

### 1. Apply the new schema (once)

```powershell
npx wrangler d1 execute cadmus-db --remote --file=schema.sql
```

`schema.sql` is idempotent (`CREATE TABLE IF NOT EXISTS`), so re-running
it only adds what's missing (`featured_current`, `featured_history`, and
the moderation tables). You can verify with:

```powershell
npx wrangler d1 execute cadmus-db --remote --command "SELECT name FROM sqlite_master WHERE type='table' ORDER BY name;"
```

### 2. Find your user id

Admin rights are granted to **user ids**, not emails. Create your account
in the app first (sign up), then:

```powershell
npx wrangler d1 execute cadmus-db --remote --command "SELECT id, email FROM users;"
```

Copy the `id` next to your email.

### 3. Make yourself admin

```powershell
npx wrangler secret put ADMIN_USER_IDS
# paste your user id when prompted (comma-separated for several editors)
```

Unset = nobody can pin. Changing it takes effect on the next request —
no redeploy needed for the secret itself.

### 4. Deploy (activates the 6-hour cron)

```powershell
npx wrangler deploy
curl https://cadmus-api.<your-subdomain>.workers.dev/featured/ranked
```

The response contains `hero`, `items`, and `reason`. The cron trigger is
declared in `wrangler.toml` (`[triggers] crons = ["0 */6 * * *"]`, UTC).
Cron triggers are included on the Free plan (5 per account, 10 ms CPU per
run — this job is a few D1 queries and a sort, well within that). After
deploying, the first pick is stored within 6 hours; until then
`/featured/ranked` ranks live.

### 5. Pin a piece yourself (optional, overrides the hero)

You need your app's auth token. Sign in via the app with a debug build
against the *deployed* Worker, then take the token from the device
(`cadmus_token` in SharedPreferences — easiest with a rooted device or
`adb backup` alternatives; on a personal debug device you can also add a
temporary debug print in `CloudflareService._storeSession`). Then:

```powershell
curl -X POST https://cadmus-api.<your-subdomain>.workers.dev/featured `
  -H "Authorization: Bearer <your-token>" `
  -H "Content-Type: application/json" `
  -d '{"entryId": "<piece-id>", "durationSeconds": 86400}'
```

Non-admins get `403 Only editors can pin a featured piece.` The pin wins
over the scheduled pick until `featured_until` passes; there is no pin
UI in the app yet, by design (editorial action, API only).

## Share links (`/p/<id>` + Android App Links)

Every published piece has a public URL: `https://<worker-domain>/p/<id>`.
The Worker serves an Open-Graph landing page there (title, excerpt,
author, "Read in Cadmus" button using an Android `intent://` URL, with a
download fallback). With App Links verified, the URL opens the app
directly instead of the browser.

Setup:

1. **Replace the manifest host.** In
   `android/app/src/main/AndroidManifest.xml`, replace
   `cadmus-api.YOUR-SUBDOMAIN.workers.dev` in the App Links intent-filter
   with your real Worker domain.
2. **Set the release fingerprint** so Android can verify the link:
   `npx wrangler secret put ANDROID_CERT_SHA256` — paste the SHA-256
   fingerprint of your release signing key (Play Console → Test and
   release → App integrity → App signing key certificate, or
   `keytool -list -v -keystore <release.keystore> -alias <alias>`).
   The Worker serves it at `/.well-known/assetlinks.json`.
3. **Optional:** `WEB_URL` env var — where "Get Cadmus" points on the
   landing page (your `docs/` site or a store listing). Defaults to the
   Worker origin.
4. Rebuild the app (`flutter pub get` first — F added `app_links`) and
   reinstall. Verification can take a few minutes after the Worker is
   live; check with
   `curl https://<domain>/.well-known/assetlinks.json`.

Honest limitation: Instagram Stories cannot make an uploaded image
clickable. The share sheet's **Copy link** button copies the piece URL
(with a hint to paste it as a link sticker), and every share card prints
the short link in its footer.

## Google sign-in (optional)

1. In Google Auth Platform, create an **OAuth 2.0 Web application** client.
   Use its ID as `GOOGLE_WEB_CLIENT_ID` in the app build and the Worker.
2. In the same Google Cloud project, create an **Android OAuth client**
   for package `com.cadmus.app` and the SHA-1 of the certificate that
   signed the installed build. For a downloaded APK, run
   `apksigner verify --print-certs <path-to-apk>` and use the signer's
   SHA-1. For a Google Play install, use the Play app signing certificate.
   For local debug builds, use the debug certificate. Register each distinct
   signing certificate that users need.
3. In **Audience**, add the account under **Test users** if the app is
   External and in Testing. If the app is Internal, use an account in the
   configured Workspace organization.

Android error **12500** means Google Play services failed during native
sign-in, before Cadmus could send an ID token to the Worker. Check the Android
package and SHA-1, Web client ID, and Audience settings above. If you change the
Web client ID, update both the build configuration and the Worker and rebuild
the app. Once native sign-in succeeds, the Worker verifies the Google ID token
against Google's JWKS and checks its audience against `GOOGLE_WEB_CLIENT_ID`.

Apple/Facebook/GitHub/Discord/Twitter buttons in the auth sheet return a
graceful "not available yet" message — only email/password and Google are
implemented on the Worker.

## API summary

All paths are relative to the Worker base URL. Reads marked public need no
token; everything else needs `Authorization: Bearer <JWT>`.

| Area | Endpoints |
| --- | --- |
| Health | `GET /health` |
| Auth | `POST /auth/signup`, `POST /auth/signin`, `POST /auth/google` |
| Mirror | `PUT/GET /stories`, `DELETE /stories/:id`, `PUT/GET /entries`, `PUT /todos`, `PATCH /todos/:id/archive` |
| Sanctuary | `POST /published`, `GET /published`, `GET /published/mine`, `GET /published/user/:id`, `GET/DELETE /published/:id`, `POST /published/visibility` |
| Claps | `POST/DELETE /published/:id/clap`, `GET /claps/mine`, `POST/DELETE /reflections/:id/clap`, `GET /reflection-claps/mine` |
| Comments | `GET/POST /published/:id/comments`, `DELETE /comments/:id` |
| Views/featured | `POST /published/:id/view`, `GET /views/total`, `GET/POST /featured` |
| Reflections | `POST /writebacks`, `PATCH/DELETE /writebacks/:id`, `POST /writebacks/:id/publish`, `GET /writebacks`, `GET /writebacks/mine`, `GET /writebacks/received`, `GET /writebacks/:id`, `GET/POST /reflections/:id/replies` |
| Media | `POST /media/avatar`, `POST /media/share-card`, `GET /media/*` (R2), `POST /profile/backfill` |

Local writing stays available when the API is unreachable or unconfigured.
See [the Flutter client](lib/services/cloudflare_service.dart) for request handling.
