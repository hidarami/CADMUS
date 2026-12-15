// Cadmus API — Cloudflare Worker (D1 + R2).
//
// Implements the contract in lib/services/backend_service.dart:
//   * email/password auth (PBKDF2-SHA256 hashes in D1, HS256 JWT bearer tokens)
//   * Google sign-in (ID token verified against Google's JWKS)
//   * local-content mirror (stories / entries)
//   * Sanctuary (published entries, claps, comments, views, featured)
//   * write-backs / reflections + replies
//   * media uploads to R2 (avatars, share cards), served from /media/*
//
// Everything fails soft on the client: the app is offline-first and treats
// any non-2xx here as "offline", so endpoints return JSON errors rather than
// throwing HTML.

const CORS = {
  "access-control-allow-origin": "*",
  "access-control-allow-methods": "GET,POST,PUT,PATCH,DELETE,OPTIONS",
  "access-control-allow-headers": "content-type,authorization",
};

function json(obj, status = 200) {
  return new Response(JSON.stringify(obj), {
    status,
    headers: { "content-type": "application/json", ...CORS },
  });
}
const err = (msg, status = 400) => json({ error: msg }, status);
const nowIso = () => new Date().toISOString();
const newId = () => crypto.randomUUID();
const toBool = (v) => v === 1 || v === true;
const toInt = (v) => (v === true || v === 1 ? 1 : 0);

// ── Crypto helpers ────────────────────────────────────────────────────────────

const enc = new TextEncoder();
const dec = new TextDecoder();
const toHex = (buf) => [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, "0")).join("");
const fromHex = (hex) => Uint8Array.from(hex.match(/.{1,2}/g).map((h) => parseInt(h, 16)));
const b64url = (buf) =>
  btoa(String.fromCharCode(...new Uint8Array(buf)))
    .replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
const fromB64url = (s) => {
  const b64 = s.replaceAll("-", "+").replaceAll("_", "/").padEnd(Math.ceil(s.length / 4) * 4, "=");
  return Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
};

async function hashPassword(password) {
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const key = await crypto.subtle.importKey("raw", enc.encode(password), "PBKDF2", false, ["deriveBits"]);
  const bits = await crypto.subtle.deriveBits(
    { name: "PBKDF2", salt, iterations: 100000, hash: "SHA-256" }, key, 256);
  return `${toHex(salt)}:${toHex(bits)}`;
}

async function verifyPassword(password, stored) {
  if (!stored || !stored.includes(":")) return false;
  const [saltHex, hashHex] = stored.split(":");
  const key = await crypto.subtle.importKey("raw", enc.encode(password), "PBKDF2", false, ["deriveBits"]);
  const bits = await crypto.subtle.deriveBits(
    { name: "PBKDF2", salt: fromHex(saltHex), iterations: 100000, hash: "SHA-256" }, key, 256);
  return toHex(bits) === hashHex;
}

async function hmacKey(secret) {
  return crypto.subtle.importKey("raw", enc.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign", "verify"]);
}

async function signJwt(payload, secret) {
  const header = b64url(enc.encode(JSON.stringify({ alg: "HS256", typ: "JWT" })));
  const body = b64url(enc.encode(JSON.stringify(payload)));
  const sig = await crypto.subtle.sign("HMAC", await hmacKey(secret), enc.encode(`${header}.${body}`));
  return `${header}.${body}.${b64url(sig)}`;
}

async function verifyJwt(token, secret) {
  try {
    const [h, p, s] = token.split(".");
    if (!h || !p || !s) return null;
    const ok = await crypto.subtle.verify("HMAC", await hmacKey(secret), fromB64url(s), enc.encode(`${h}.${p}`));
    if (!ok) return null;
    const payload = JSON.parse(dec.decode(fromB64url(p)));
    if (payload.exp && payload.exp < Math.floor(Date.now() / 1000)) return null;
    return payload;
  } catch {
    return null;
  }
}

function issueToken(user, env) {
  const now = Math.floor(Date.now() / 1000);
  return signJwt({ sub: user.id, email: user.email, iat: now, exp: now + 30 * 24 * 3600 }, env.JWT_SECRET);
}

async function requireAuth(req, env) {
  const header = req.headers.get("authorization") || "";
  const token = header.startsWith("Bearer ") ? header.slice(7) : "";
  if (!token) return null;
  const payload = await verifyJwt(token, env.JWT_SECRET);
  if (!payload) return null;
  return { id: payload.sub, email: payload.email };
}

// Google ID-token verification against Google's public JWKS (RS256).
let googleCertsCache = null;
async function verifyGoogleIdToken(idToken) {
  const parts = (idToken || "").split(".");
  if (parts.length !== 3) return null;
  const [h, p, s] = parts;
  let header, payload;
  try {
    header = JSON.parse(dec.decode(fromB64url(h)));
    payload = JSON.parse(dec.decode(fromB64url(p)));
  } catch { return null; }
  if (!googleCertsCache || googleCertsCache.expires < Date.now()) {
    const res = await fetch("https://www.googleapis.com/oauth2/v3/certs");
    const body = await res.json();
    const cc = res.headers.get("cache-control") || "";
    const maxAge = (cc.match(/max-age=(\d+)/) || [])[1];
    googleCertsCache = { keys: body.keys || [], expires: Date.now() + (maxAge ? +maxAge * 1000 : 3600000) };
  }
  const jwk = googleCertsCache.keys.find((k) => k.kid === header.kid);
  if (!jwk) return null;
  const key = await crypto.subtle.importKey(
    "jwk", jwk, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["verify"]);
  const ok = await crypto.subtle.verify(
    "RSASSA-PKCS1-v1_5", key, fromB64url(s), enc.encode(`${h}.${p}`));
  if (!ok) return null;
  if (payload.iss !== "https://accounts.google.com" && payload.iss !== "accounts.google.com") return null;
  if (payload.exp && payload.exp < Math.floor(Date.now() / 1000)) return null;
  return payload;
}

// ── Row shaping (D1 INTEGER 0/1 -> JSON booleans where the client casts) ──────

const pubRow = (r) => r && { ...r, is_anonymous: toBool(r.is_anonymous), is_hidden: toBool(r.is_hidden) };
const wbRow = (r) => r && {
  ...r,
  is_private: toBool(r.is_private),
  is_anonymous: toBool(r.is_anonymous),
  is_hidden: toBool(r.is_hidden),
};
const commentRow = (r) => r && { ...r, is_anonymous: toBool(r.is_anonymous) };

// Brief in-isolate cache for GET featured/ranked (see the handler below).
let featuredCache = null;

// ── Featured ranking ──────────────────────────────────────────────────────────
// What gets featured is decided here, the same for every viewer. The rules
// are written down in product.md ("What gets featured"). These functions are
// pure (rows in, ranking out) so they can be unit-tested with sample rows —
// see cloudflare/test/featured.test.mjs.

const FEATURED_MIN_WORDS = 150;
const FEATURED_MAX_AGE_MS = 14 * 24 * 36e5;

export function featuredWordCount(content) {
  const t = (content || "").trim();
  if (!t) return 0;
  return t.split(/\s+/).filter(Boolean).length;
}

export function featuredEligible(row, nowMs) {
  if (!row || toBool(row.is_hidden)) return false;
  const created = Date.parse(row.created_at || "");
  if (Number.isNaN(created)) return false;
  const ageMs = nowMs - created;
  if (ageMs < 0 || ageMs > FEATURED_MAX_AGE_MS) return false;
  return featuredWordCount(row.content) >= FEATURED_MIN_WORDS;
}

// (appreciations*2 + comments*3 + uniqueViews*0.25) / (ageHours+6)^1.3
// The decay is smooth: newer work can compete with older, much-appreciated
// work, and nothing stays on top forever.
export function featuredScore(row, nowMs, views = 0) {
  const created = Date.parse(row.created_at || "");
  const ageHours = Number.isNaN(created) ? 0 : Math.max(0, (nowMs - created) / 36e5);
  const engagement = (row.clap_count || 0) * 2 + (row.comment_count || 0) * 3 + (views || 0) * 0.25;
  return engagement / Math.pow(ageHours + 6, 1.3);
}

const viewsOf = (row) => row.views ?? row._views ?? 0;

// opts: { pinnedRow, reportedIds:Set, recentHeroAuthorIds:Set }
// Returns { pinnedRow, heroRow, items:[{row, score}], reason }.
// Deterministic: score desc, then newest, then id — same input, same output
// for every viewer.
export function rankFeatured(rows, nowMs, opts = {}) {
  const reportedIds = opts.reportedIds || new Set();
  const recentHeroAuthors = opts.recentHeroAuthorIds || new Set();
  const pinnedRow = opts.pinnedRow || null;

  const pool = (rows || []).filter(
    (r) => r && !toBool(r.is_hidden) && !reportedIds.has(r.id));
  const eligible = pool.filter((r) => featuredEligible(r, nowMs));

  const scored = eligible
    .map((row) => ({ row, score: featuredScore(row, nowMs, viewsOf(row)) }))
    .sort((a, b) =>
      b.score - a.score ||
      Date.parse(b.row.created_at) - Date.parse(a.row.created_at) ||
      String(a.row.id).localeCompare(String(b.row.id)));

  // One piece per author in the featured list.
  const seenAuthors = new Set();
  const items = [];
  for (const s of scored) {
    if (!seenAuthors.has(s.row.user_id)) {
      seenAuthors.add(s.row.user_id);
      items.push(s);
    }
  }

  const engaged = (r) =>
    (r.clap_count || 0) > 0 || (r.comment_count || 0) > 0 || viewsOf(r) > 0;
  let heroRow = null;
  let reason = null;
  if (pinnedRow) {
    heroRow = pinnedRow;
    reason = "Featured · editor's pick";
  } else if (items.length) {
    // Prefer an engaged piece by an author who was not hero recently;
    // then any item by a not-recent author; then the top item regardless.
    let pick =
      items.find((s) => engaged(s.row) && !recentHeroAuthors.has(s.row.user_id)) ||
      items.find((s) => !recentHeroAuthors.has(s.row.user_id)) ||
      items[0];
    heroRow = pick.row;
    reason = engaged(heroRow) ? "Featured · most appreciated lately" : "Featured · newly shared";
  } else if (pool.length) {
    // Nothing eligible: feature the newest piece overall so the hero is
    // never empty while anything is published.
    heroRow = pool.reduce((best, r) =>
      !best ||
      Date.parse(r.created_at) > Date.parse(best.created_at) ||
      (Date.parse(r.created_at) === Date.parse(best.created_at) && String(r.id) < String(best.id))
        ? r : best, null);
    reason = "Featured · newly shared";
  }
  return { pinnedRow, heroRow, items, reason };
}

// The scheduled pick: same ranking, no pin. The cron job (see refreshFeatured
// below) runs this every 6 hours and stores the winner, so the hero is a
// considered, stable choice rather than whatever the scores say this minute.
// opts: { reportedIds:Set, recentHeroAuthorIds:Set }
export function selectScheduledHero(rows, nowMs, opts = {}) {
  const ranked = rankFeatured(rows, nowMs, {
    pinnedRow: null,
    reportedIds: opts.reportedIds,
    recentHeroAuthorIds: opts.recentHeroAuthorIds,
  });
  return { heroRow: ranked.heroRow, reason: ranked.reason, items: ranked.items };
}

// ── Featured persistence (featured_current + featured_history) ────────────────
// featured_current holds the latest scheduled pick (singleton row id=1).
// featured_history records every scheduled hero, which is how "an author
// featured in the last 3 days is skipped" becomes real. Both tables are
// created by schema.sql; every helper here fails soft (returns null/empty)
// until they have been applied to the live database, and an active editorial
// pin always overrides the scheduled pick in responses.

const FEATURED_CURRENT_MAX_AGE_MS = 12 * 36e5;

async function loadReportedIds(db) {
  try {
    const { results } = await db.prepare(
      "SELECT target_id FROM reports WHERE target_type = 'entry' AND status = 'open' GROUP BY target_id HAVING COUNT(DISTINCT reporter_id) >= 3").all();
    return new Set(results.map((r) => r.target_id));
  } catch { return new Set(); }
}

async function loadRecentHeroAuthorIds(db, nowMs) {
  const since = new Date(nowMs - 3 * 24 * 36e5).toISOString();
  const ids = new Set();
  try {
    const { results } = await db.prepare(
      "SELECT user_id FROM featured_history WHERE featured_at > ?").bind(since).all();
    for (const r of results) ids.add(r.user_id);
  } catch { /* history table not migrated yet */ }
  try {
    const { results } = await db.prepare(
      `SELECT p.user_id FROM featured_entries f
       JOIN published_entries p ON p.id = f.entry_id
       WHERE f.created_at > ?`).bind(since).all();
    for (const r of results) ids.add(r.user_id);
  } catch { /* pins table always exists; stay soft anyway */ }
  return ids;
}

async function loadFeaturedPool(db) {
  const { results } = await db.prepare(
    `SELECT p.*, (SELECT COUNT(*) FROM community_views v WHERE v.entry_id = p.id) AS views
     FROM published_entries p WHERE p.is_hidden = 0
     ORDER BY p.created_at DESC LIMIT 200`).all();
  return results;
}

// Recompute and store the scheduled pick. Called by the cron trigger every
// 6 hours; safe to call any time. Returns the hero row (or null).
async function refreshFeatured(db, nowMs = Date.now()) {
  const rows = await loadFeaturedPool(db);
  const reportedIds = await loadReportedIds(db);
  const recentHeroAuthorIds = await loadRecentHeroAuthorIds(db, nowMs);
  const { heroRow, reason } = selectScheduledHero(rows, nowMs, { reportedIds, recentHeroAuthorIds });
  const at = new Date(nowMs).toISOString();
  if (heroRow) {
    await db.prepare(
      `INSERT INTO featured_current (id, entry_id, reason, computed_at) VALUES (1, ?, ?, ?)
       ON CONFLICT(id) DO UPDATE SET entry_id = excluded.entry_id, reason = excluded.reason, computed_at = excluded.computed_at`)
      .bind(heroRow.id, reason, at).run();
    await db.prepare(
      "INSERT INTO featured_history (entry_id, user_id, featured_at) VALUES (?, ?, ?)")
      .bind(heroRow.id, heroRow.user_id, at).run();
  } else {
    await db.prepare("DELETE FROM featured_current WHERE id = 1").run();
  }
  featuredCache = null;
  return heroRow;
}

// The stored scheduled pick, if it is fresh and still available in the pool.
async function loadScheduledHero(db, rows, reportedIds, nowMs) {
  try {
    const cur = await db.prepare(
      "SELECT entry_id, reason, computed_at FROM featured_current WHERE id = 1").first();
    if (!cur) return null;
    if (nowMs - Date.parse(cur.computed_at) > FEATURED_CURRENT_MAX_AGE_MS) return null;
    if (reportedIds.has(cur.entry_id)) return null;
    const row = rows.find((r) => r.id === cur.entry_id) || null;
    return row ? { row, reason: cur.reason } : null;
  } catch { return null; }
}

// Only user ids listed in the ADMIN_USER_IDS env var (comma-separated) may
// pin a piece. With no env var set, nobody can — pinning is editor-only.
function isAdmin(uid, env) {
  if (!uid) return false;
  const ids = (env.ADMIN_USER_IDS || "").split(",").map((s) => s.trim()).filter(Boolean);
  return ids.includes(uid);
}

// Generic upsert from a whitelist of columns. `skipOnConflict` columns keep
// their stored values on update (counters, created_at).
async function upsert(db, table, cols, row, skipOnConflict = []) {
  const updates = cols
    .filter((c) => c !== "id" && !skipOnConflict.includes(c))
    .map((c) => `${c}=excluded.${c}`)
    .join(", ");
  const sql = `INSERT INTO ${table} (${cols.join(",")}) VALUES (${cols.map(() => "?").join(",")})
    ON CONFLICT(id) DO UPDATE SET ${updates}${table === "published_entries"
      ? " WHERE published_entries.user_id = excluded.user_id" : ""}`;
  return db.prepare(sql).bind(...cols.map((c) => row[c] ?? null)).run();
}
const pick = (obj, cols) => Object.fromEntries(cols.map((c) => [c, obj?.[c] ?? null]));

// Columns per table, in insert order. Mirror tables use the Dart toMap() keys.
const STORY_COLS = ["id", "user_id", "title", "description", "createdAt", "updatedAt", "isLocked", "isDeleted", "themeLock", "coverImage"];
const ENTRY_COLS = ["id", "user_id", "storyId", "title", "content", "createdAt", "updatedAt", "timeSpentSeconds", "moodColor", "headerImage", "headerImageRatio", "images", "isDeleted", "blocks_json", "textAlignment"];
const PUBLISHED_COLS = ["id", "user_id", "title", "content", "blocks_json", "is_anonymous", "display_name", "clap_count", "comment_count", "created_at", "updated_at", "header_image", "header_image_ratio", "category", "profile_image_url", "is_hidden"];
const LITERARY_FORMS = new Set(["freeform", "poetry", "shortStory", "novel", "article", "essay", "journal", "diary", "letter", "script"]);
const WRITEBACK_COLS = ["id", "origin_entry_id", "inspiration_id", "user_id", "origin_author_id", "title", "content", "blocks_json", "is_private", "is_anonymous", "display_name", "header_image", "header_image_ratio", "category", "clap_count", "reply_count", "created_at", "origin_title", "origin_author", "origin_excerpt", "origin_header_image", "inspiration_author", "inspiration_title", "profile_image_url", "is_hidden"];

function publishedFromWriteback(wb, userId) {
  return {
    id: wb.id, user_id: userId, title: wb.title ?? "", content: wb.content ?? "",
    blocks_json: wb.blocks_json ?? null,
    is_anonymous: wb.is_anonymous ?? 0,
    display_name: wb.display_name ?? null,
    clap_count: 0, comment_count: 0,
    created_at: wb.created_at ?? nowIso(), updated_at: nowIso(),
    header_image: wb.header_image ?? null,
    header_image_ratio: wb.header_image_ratio ?? null,
    category: wb.category ?? null,
    profile_image_url: wb.profile_image_url ?? null,
    is_hidden: wb.is_hidden ?? 0,
  };
}

// ── Request handler ───────────────────────────────────────────────────────────

export default {
  async fetch(req, env) {
    const url = new URL(req.url);
    const path = url.pathname;
    const seg = path.split("/").filter(Boolean);
    const method = req.method;
    const db = env.DB;

    if (method === "OPTIONS") return new Response(null, { headers: CORS });

    try {
      // ── Health ──
      if (path === "/health" && method === "GET") return json({ ok: true, service: "cadmus-api" });

      // ── Android App Links verification ──
      if (path === "/.well-known/assetlinks.json" && method === "GET") {
        const fp = (env.ANDROID_CERT_SHA256 || "").trim();
        const body = fp ? [{
          relation: ["delegate_permission/common.handle_all_urls"],
          target: {
            namespace: "android_app",
            package_name: "com.cadmus.app",
            sha256_cert_fingerprints: [fp],
          },
        }] : [];
        return new Response(JSON.stringify(body), {
          headers: { "content-type": "application/json", ...CORS },
        });
      }

      // ── Public piece landing page (/p/:id) ──
      // Shared links land here: Open Graph tags for unfurls, an intent://
      // button that opens the app when installed, and a download fallback.
      if (seg[0] === "p" && seg.length === 2 && method === "GET") {
        const esc = (s) => String(s ?? "")
          .replaceAll("&", "&amp;").replaceAll("<", "&lt;")
          .replaceAll(">", "&gt;").replaceAll('"', "&quot;");
        const row = await db.prepare(
          "SELECT * FROM published_entries WHERE id = ? AND is_hidden = 0")
          .bind(decodeURIComponent(seg[1])).first();
        const page = (inner, status = 200) => new Response(
          `<!doctype html><html lang="en"><head><meta charset="utf-8">
<title>Cadmus</title><meta name="viewport" content="width=device-width, initial-scale=1">${inner}</head>
<body style="margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;background:#000;color:#fff;font-family:Georgia,serif">
<div style="max-width:520px;padding:32px;text-align:center">${inner}</div></body></html>`,
          { status, headers: { "content-type": "text/html; charset=utf-8", ...CORS } });
        if (!row) {
          return page(`<h1 style="font-size:28px">This piece is not here.</h1>
<p>It may have been removed, or the link is wrong.</p>`, 404);
        }
        const title = (row.title || "").trim() ||
          (row.content || "").split("\n").find((l) => l.trim()) || "Untitled";
        const excerpt = (row.content || "")
          .replaceAll(RegExp("#+\\s", "g"), "").replaceAll(RegExp("[*_`]", "g"), "")
          .trim().slice(0, 200);
        const author = toBool(row.is_anonymous) ? "Anonymous" : (row.display_name || "A Writer");
        const image = (row.header_image || "").startsWith("http") ? row.header_image : "";
        const download = env.WEB_URL || `https://${url.host}/`;
        const intent = `intent://${url.host}/p/${encodeURIComponent(row.id)}#Intent;scheme=https;package=com.cadmus.app;S.browser_fallback_url=${encodeURIComponent(download)};end`;
        const og = `
<meta property="og:title" content="${esc(title)}">
<meta property="og:description" content="${esc(excerpt)}">
<meta property="og:type" content="article">
<meta property="og:site_name" content="Cadmus">
${image ? `<meta property="og:image" content="${esc(image)}">` : ""}`;
        return page(`${og}
<h1 style="font-size:30px;line-height:1.2;margin:0 0 8px">${esc(title)}</h1>
<p style="opacity:.65;margin:0 0 16px">by ${esc(author)}</p>
<p style="line-height:1.6;opacity:.85">${esc(excerpt)}…</p>
<p style="margin-top:28px"><a href="${esc(intent)}" style="display:inline-block;background:#fff;color:#000;text-decoration:none;font-family:sans-serif;font-size:15px;font-weight:600;padding:13px 26px;border-radius:999px">Read in Cadmus</a></p>
<p style="margin-top:14px;font-size:13px;opacity:.6">No app yet? <a style="color:#fff" href="${esc(download)}">Get Cadmus</a></p>`);
      }

      // ── Media (public reads from R2) ──
      if (seg[0] === "media" && method === "GET") {
        const key = decodeURIComponent(seg.slice(1).join("/"));
        const obj = await env.BUCKET.get(key);
        if (!obj) return err("Not found", 404);
        return new Response(obj.body, {
          headers: {
            "content-type": obj.httpMetadata?.contentType || "application/octet-stream",
            "cache-control": "public, max-age=86400",
            ...CORS,
          },
        });
      }

      // ── Auth ──
      if (path === "/auth/signup" && method === "POST") {
        const { email, password } = await req.json().catch(() => ({}));
        if (!email || !password || password.length < 6) return err("Email and a password of at least 6 characters are required.");
        const existing = await db.prepare("SELECT id FROM users WHERE email = ?").bind(email.toLowerCase()).first();
        if (existing) return err("An account with this email already exists.", 409);
        const user = { id: newId(), email: email.toLowerCase() };
        await db.prepare("INSERT INTO users (id, email, password_hash, created_at) VALUES (?, ?, ?, ?)")
          .bind(user.id, user.email, await hashPassword(password), nowIso()).run();
        return json({ token: await issueToken(user, env), user });
      }

      if (path === "/auth/signin" && method === "POST") {
        const { email, password } = await req.json().catch(() => ({}));
        const user = await db.prepare("SELECT * FROM users WHERE email = ?").bind((email || "").toLowerCase()).first();
        if (!user || !(await verifyPassword(password || "", user.password_hash))) {
          return err("Invalid email or password.", 401);
        }
        return json({ token: await issueToken(user, env), user: { id: user.id, email: user.email } });
      }

      if (path === "/auth/google" && method === "POST") {
        if (!env.GOOGLE_WEB_CLIENT_ID) return err("Google sign-in is not configured on the server.", 503);
        const { idToken } = await req.json().catch(() => ({}));
        const payload = await verifyGoogleIdToken(idToken);
        if (!payload) return err("Could not verify the Google ID token.", 401);
        if (payload.aud !== env.GOOGLE_WEB_CLIENT_ID) return err("Google ID token audience mismatch.", 401);
        let user = await db.prepare("SELECT * FROM users WHERE google_sub = ?").bind(payload.sub).first()
          || await db.prepare("SELECT * FROM users WHERE email = ?").bind(payload.email.toLowerCase()).first();
        if (!user) {
          user = { id: newId(), email: payload.email.toLowerCase(), google_sub: payload.sub, display_name: payload.name || null };
          await db.prepare("INSERT INTO users (id, email, google_sub, display_name, created_at) VALUES (?, ?, ?, ?, ?)")
            .bind(user.id, user.email, user.google_sub, user.display_name, nowIso()).run();
        } else if (!user.google_sub) {
          await db.prepare("UPDATE users SET google_sub = ? WHERE id = ?").bind(payload.sub, user.id).run();
        }
        return json({ token: await issueToken(user, env), user: { id: user.id, email: user.email } });
      }

      // ── Authenticated routes below ──
      const auth = await requireAuth(req, env);
      const routes = [
        // Local-content mirror
        ["PUT", "stories", "auth"], ["DELETE", "stories/:id", "auth"], ["GET", "stories", "auth"],
        ["PUT", "entries", "auth"], ["GET", "entries", "auth"],
        // Sanctuary
        ["POST", "published", "auth"], ["GET", "published", "public"], ["GET", "published/mine", "auth"],
        ["GET", "published/user/:id", "public"], ["GET", "published/:id", "public"],
        ["DELETE", "published/:id", "auth"], ["POST", "published/visibility", "auth"],
        ["POST", "published/:id/clap", "auth"], ["DELETE", "published/:id/clap", "auth"],
        ["GET", "claps/mine", "auth"],
        ["GET", "published/:id/comments", "public"], ["POST", "published/:id/comments", "auth"],
        ["DELETE", "comments/:id", "auth"],
        ["POST", "published/:id/view", "auth"], ["GET", "views/total", "public"],
        ["GET", "featured", "public"], ["GET", "featured/ranked", "public"], ["POST", "featured", "auth"],
        // Moderation
        ["POST", "reports", "auth"], ["GET", "blocks", "auth"],
        ["POST", "blocks", "auth"], ["DELETE", "blocks/:id", "auth"],
        // Write-backs / reflections
        ["POST", "writebacks", "auth"], ["PATCH", "writebacks/:id", "auth"], ["DELETE", "writebacks/:id", "auth"],
        ["POST", "writebacks/:id/publish", "auth"],
        ["GET", "writebacks", "public"], ["GET", "writebacks/mine", "auth"],
        ["GET", "writebacks/received", "auth"], ["GET", "writebacks/:id", "public"],
        ["POST", "reflections/:id/clap", "auth"], ["DELETE", "reflections/:id/clap", "auth"],
        ["GET", "reflection-claps/mine", "auth"],
        ["GET", "reflections/:id/replies", "public"], ["POST", "reflections/:id/replies", "auth"],
        // Media + profile
        ["POST", "media/avatar", "auth"], ["POST", "media/share-card", "auth"],
        ["POST", "profile/backfill", "auth"],
      ];
      const match = (pattern) => {
        const ps = pattern.split("/");
        if (ps.length !== seg.length) return null;
        const params = {};
        for (let i = 0; i < ps.length; i++) {
          if (ps[i].startsWith(":")) params[ps[i].slice(1)] = decodeURIComponent(seg[i]);
          else if (ps[i] !== seg[i]) return null;
        }
        return params;
      };
      let route = null, params = null;
      for (const [m, pattern, access] of routes) {
        if (m !== method) continue;
        const p = match(pattern);
        if (p) { route = pattern; params = p; break; }
      }
      if (!route) return err("Not found", 404);
      const needsAuth = routes.find((r) => r[0] === method && r[1] === route)[2] === "auth";
      if (needsAuth && !auth) return err("Not authenticated", 401);
      const uid = auth?.id;
      const key = `${method} ${route}`;

      // ── Mirror: stories ──
      if (key === "PUT stories") {
        const body = await req.json();
        await upsert(db, "stories", STORY_COLS, { ...pick(body, STORY_COLS), user_id: uid });
        return json({ ok: true });
      }
      if (key === "DELETE stories/:id") {
        await db.prepare("UPDATE stories SET isDeleted = 1 WHERE id = ? AND user_id = ?").bind(params.id, uid).run();
        return json({ ok: true });
      }
      if (key === "GET stories") {
        const { results } = await db.prepare("SELECT * FROM stories WHERE user_id = ? AND isDeleted = 0 ORDER BY updatedAt DESC").bind(uid).all();
        return json(results);
      }

      // ── Mirror: entries ──
      if (key === "PUT entries") {
        const body = await req.json();
        if (body.blocksJson !== undefined && body.blocks_json === undefined) body.blocks_json = body.blocksJson;
        // A loose piece has no collection. The mirror column is NOT NULL, so an
        // empty string stands for "no collection" here (the app maps it back).
        const entryRow = { ...pick(body, ENTRY_COLS), user_id: uid };
        entryRow.storyId = entryRow.storyId || "";
        await upsert(db, "entries", ENTRY_COLS, entryRow);
        return json({ ok: true });
      }
      if (key === "GET entries") {
        const storyId = url.searchParams.get("storyId") || "";
        const { results } = await db.prepare("SELECT * FROM entries WHERE user_id = ? AND storyId = ? AND isDeleted = 0 ORDER BY createdAt DESC").bind(uid, storyId).all();
        return json(results);
      }

      // ── Sanctuary: published entries ──
      if (key === "POST published") {
        const body = await req.json();
        const columns = LITERARY_FORMS.has(body.literary_form)
          ? [...PUBLISHED_COLS, "literary_form", "entry_date"]
          : PUBLISHED_COLS;
        const row = {
          ...pick(body, columns),
          user_id: uid,
          is_anonymous: toInt(body.is_anonymous),
          clap_count: body.clap_count ?? 0,
          comment_count: body.comment_count ?? 0,
          created_at: body.created_at || nowIso(),
          updated_at: nowIso(),
          is_hidden: toInt(body.is_hidden),
        };
        const saved = await upsert(db, "published_entries", columns, row, ["clap_count", "comment_count", "created_at", "is_hidden"]);
        if (saved.meta.changes === 0) return err("Could not publish this piece.", 409);
        return json({ ok: true });
      }
      if (key === "GET published") {
        const page = Math.max(0, parseInt(url.searchParams.get("page") || "0", 10));
        const limit = Math.min(100, Math.max(1, parseInt(url.searchParams.get("limit") || "20", 10)));
        // Auto-hide: entries with 3+ distinct open reporters drop out of the
        // feed (the author's own is_hidden switch is separate). Falls back
        // to the plain query until the reports table is migrated.
        const autoHide = `AND id NOT IN (
          SELECT target_id FROM reports
          WHERE target_type = 'entry' AND status = 'open'
          GROUP BY target_id HAVING COUNT(DISTINCT reporter_id) >= 3)`;
        let results;
        try {
          ({ results } = await db.prepare(
            `SELECT * FROM published_entries WHERE is_hidden = 0 ${autoHide} ORDER BY created_at DESC LIMIT ? OFFSET ?`)
            .bind(limit, page * limit).all());
        } catch {
          ({ results } = await db.prepare(
            "SELECT * FROM published_entries WHERE is_hidden = 0 ORDER BY created_at DESC LIMIT ? OFFSET ?")
            .bind(limit, page * limit).all());
        }
        return json(results.map(pubRow));
      }
      if (key === "GET published/mine") {
        const { results } = await db.prepare("SELECT * FROM published_entries WHERE user_id = ? ORDER BY created_at DESC").bind(uid).all();
        return json(results.map(pubRow));
      }
      if (key === "GET published/user/:id") {
        const limit = Math.min(100, Math.max(1, parseInt(url.searchParams.get("limit") || "12", 10)));
        const { results } = await db.prepare("SELECT * FROM published_entries WHERE user_id = ? AND is_anonymous = 0 ORDER BY created_at DESC LIMIT ?")
          .bind(params.id, limit).all();
        return json(results.map(pubRow));
      }
      if (key === "GET published/:id") {
        const row = await db.prepare("SELECT * FROM published_entries WHERE id = ?").bind(params.id).first();
        if (!row) return err("Not found", 404);
        return json(pubRow(row));
      }
      if (key === "DELETE published/:id") {
        await db.prepare("DELETE FROM published_entries WHERE id = ? AND user_id = ?").bind(params.id, uid).run();
        return json({ ok: true });
      }
      if (key === "POST published/visibility") {
        const { visible } = await req.json().catch(() => ({}));
        const hidden = visible ? 0 : 1;
        await db.prepare("UPDATE published_entries SET is_hidden = ? WHERE user_id = ?").bind(hidden, uid).run();
        await db.prepare("UPDATE write_backs SET is_hidden = ? WHERE user_id = ?").bind(hidden, uid).run();
        return json({ ok: true });
      }

      // ── Claps ──
      if (key === "POST published/:id/clap") {
        const r = await db.prepare("INSERT OR IGNORE INTO community_claps (entry_id, user_id, created_at) VALUES (?, ?, ?)")
          .bind(params.id, uid, nowIso()).run();
        if (r.meta.changes > 0) {
          await db.prepare("UPDATE published_entries SET clap_count = clap_count + 1 WHERE id = ?").bind(params.id).run();
        }
        return json({ ok: true });
      }
      if (key === "DELETE published/:id/clap") {
        const r = await db.prepare("DELETE FROM community_claps WHERE entry_id = ? AND user_id = ?").bind(params.id, uid).run();
        if (r.meta.changes > 0) {
          await db.prepare("UPDATE published_entries SET clap_count = MAX(clap_count - 1, 0) WHERE id = ?").bind(params.id).run();
        }
        return json({ ok: true });
      }
      if (key === "GET claps/mine") {
        const ids = (url.searchParams.get("ids") || "").split(",").filter(Boolean);
        if (!ids.length) return json({ ids: [] });
        const marks = ids.map(() => "?").join(",");
        const { results } = await db.prepare(`SELECT entry_id FROM community_claps WHERE user_id = ? AND entry_id IN (${marks})`)
          .bind(uid, ...ids).all();
        return json({ ids: results.map((r) => r.entry_id) });
      }
      if (key === "POST reflections/:id/clap") {
        const r = await db.prepare("INSERT OR IGNORE INTO reflection_claps (reflection_id, user_id, created_at) VALUES (?, ?, ?)")
          .bind(params.id, uid, nowIso()).run();
        if (r.meta.changes > 0) {
          await db.prepare("UPDATE write_backs SET clap_count = clap_count + 1 WHERE id = ?").bind(params.id).run();
        }
        return json({ ok: true });
      }
      if (key === "DELETE reflections/:id/clap") {
        const r = await db.prepare("DELETE FROM reflection_claps WHERE reflection_id = ? AND user_id = ?").bind(params.id, uid).run();
        if (r.meta.changes > 0) {
          await db.prepare("UPDATE write_backs SET clap_count = MAX(clap_count - 1, 0) WHERE id = ?").bind(params.id).run();
        }
        return json({ ok: true });
      }
      if (key === "GET reflection-claps/mine") {
        const ids = (url.searchParams.get("ids") || "").split(",").filter(Boolean);
        if (!ids.length) return json({ ids: [] });
        const marks = ids.map(() => "?").join(",");
        const { results } = await db.prepare(`SELECT reflection_id FROM reflection_claps WHERE user_id = ? AND reflection_id IN (${marks})`)
          .bind(uid, ...ids).all();
        return json({ ids: results.map((r) => r.reflection_id) });
      }

      // ── Comments ──
      if (key === "GET published/:id/comments") {
        const { results } = await db.prepare("SELECT * FROM community_comments WHERE entry_id = ? ORDER BY created_at ASC").bind(params.id).all();
        return json(results.map(commentRow));
      }
      if (key === "POST published/:id/comments") {
        const body = await req.json().catch(() => ({}));
        const row = {
          id: newId(), entry_id: params.id, user_id: uid,
          display_name: body.is_anonymous ? null : (body.display_name ?? null),
          body: body.body ?? "", is_anonymous: toInt(body.is_anonymous),
          created_at: nowIso(),
          profile_image_url: body.is_anonymous ? null : (body.profile_image_url ?? null),
        };
        await db.prepare(`INSERT INTO community_comments (${Object.keys(row).join(",")}) VALUES (${Object.keys(row).map(() => "?").join(",")})`)
          .bind(...Object.values(row)).run();
        await db.prepare("UPDATE published_entries SET comment_count = comment_count + 1 WHERE id = ?").bind(params.id).run();
        return json({ ok: true });
      }
      if (key === "DELETE comments/:id") {
        await db.prepare("DELETE FROM community_comments WHERE id = ? AND user_id = ?").bind(params.id, uid).run();
        return json({ ok: true });
      }

      // ── Views + featured ──
      if (key === "POST published/:id/view") {
        await db.prepare("INSERT OR IGNORE INTO community_views (entry_id, user_id, viewed_at) VALUES (?, ?, ?)")
          .bind(params.id, uid, nowIso()).run();
        return json({ ok: true });
      }
      if (key === "GET views/total") {
        const userId = url.searchParams.get("userId") || "";
        const row = await db.prepare(
          "SELECT COUNT(*) AS total FROM community_views v JOIN published_entries p ON p.id = v.entry_id WHERE p.user_id = ?")
          .bind(userId).first();
        return json({ total: row?.total ?? 0 });
      }
      if (key === "GET featured") {
        const row = await db.prepare("SELECT * FROM featured_entries WHERE featured_until > ? ORDER BY created_at DESC LIMIT 1")
          .bind(nowIso()).first();
        return json(row || null);
      }
      if (key === "GET featured/ranked") {
        // Brief in-isolate cache: ranking is deterministic, and recomputing
        // it on every request would just re-read the same rows.
        if (featuredCache && Date.now() - featuredCache.at < 60000) {
          return json(featuredCache.body);
        }
        const nowMs = Date.now();
        // Candidates: the 200 newest visible pieces, with unique-view counts.
        const { results: rows } = await db.prepare(
          `SELECT p.*, (SELECT COUNT(*) FROM community_views v WHERE v.entry_id = p.id) AS views
           FROM published_entries p WHERE p.is_hidden = 0
           ORDER BY p.created_at DESC LIMIT 200`).all();

        // Pieces reported by 3+ distinct users are out. The reports table
        // arrives with moderation; until it exists, nothing is excluded.
        let reportedIds = new Set();
        try {
          const { results } = await db.prepare(
            "SELECT target_id FROM reports WHERE target_type = 'entry' AND status = 'open' GROUP BY target_id HAVING COUNT(DISTINCT reporter_id) >= 3").all();
          reportedIds = new Set(results.map((r) => r.target_id));
        } catch { /* no reports table yet */ }

        // Authors of pieces featured (scheduled or pinned) in the last
        // 3 days are skipped for a fresh hero pick, so the same voice
        // does not sit on top for days.
        const recentHeroAuthorIds = await loadRecentHeroAuthorIds(db, nowMs);

        // An active editorial pin overrides the hero for its duration.
        const pin = await db.prepare(
          "SELECT entry_id FROM featured_entries WHERE featured_until > ? ORDER BY created_at DESC LIMIT 1")
          .bind(nowIso()).first();
        let pinnedRow = null;
        if (pin) {
          pinnedRow = rows.find((r) => r.id === pin.entry_id) || null;
          if (!pinnedRow) {
            const r = await db.prepare(
              `SELECT p.*, (SELECT COUNT(*) FROM community_views v WHERE v.entry_id = p.id) AS views
               FROM published_entries p WHERE p.id = ? AND p.is_hidden = 0`).bind(pin.entry_id).first();
            if (r && !reportedIds.has(r.id)) pinnedRow = r;
          }
        }

        const ranked = rankFeatured(rows, nowMs, { pinnedRow, reportedIds, recentHeroAuthorIds });
        // Unless an editor has pinned a piece, the scheduled pick (refreshed
        // by cron every 6 hours) is the hero. The live ranking above is the
        // fallback when no fresh scheduled pick exists yet.
        if (!pinnedRow) {
          const scheduled = await loadScheduledHero(db, rows, reportedIds, nowMs);
          if (scheduled) {
            ranked.heroRow = scheduled.row;
            ranked.reason = scheduled.reason;
          }
        }
        const shape = (r) => r ? { ...pubRow(r), views: r.views ?? 0 } : null;
        const body = {
          pinned: shape(ranked.pinnedRow),
          hero: shape(ranked.heroRow),
          items: ranked.items.map((s) => ({ ...shape(s.row), score: s.score })),
          reason: ranked.reason,
        };
        featuredCache = { at: nowMs, body };
        return json(body);
      }
      if (key === "POST featured") {
        // Pinning is an editorial action: only ADMIN_USER_IDS may do it.
        if (!isAdmin(uid, env)) return err("Only editors can pin a featured piece.", 403);
        const body = await req.json().catch(() => ({}));
        const until = new Date(Date.now() + (body.durationSeconds ?? 86400) * 1000).toISOString();
        await db.prepare("INSERT INTO featured_entries (entry_id, featured_until, created_at) VALUES (?, ?, ?)")
          .bind(body.entryId, until, nowIso()).run();
        featuredCache = null;
        return json({ ok: true });
      }

      // ── Moderation: reports + blocks ──
      // Runbook (review/restore SQL): docs/MODERATION.md.
      if (key === "POST reports") {
        const body = await req.json().catch(() => ({}));
        const targetType = String(body.target_type || "");
        const targetId = String(body.target_id || "");
        const reason = String(body.reason || "").trim();
        if (!["entry", "reply", "comment", "user"].includes(targetType) || !targetId || !reason) {
          return err("target_type, target_id and reason are required.");
        }
        if (reason.length > 200) return err("Reason is too long.");
        const details = body.details ? String(body.details).slice(0, 1000) : null;
        try {
          await db.prepare(
            `INSERT INTO reports (id, reporter_id, target_type, target_id, reason, details, status, created_at)
             VALUES (?, ?, ?, ?, ?, ?, 'open', ?)
             ON CONFLICT(reporter_id, target_type, target_id) DO NOTHING`)
            .bind(newId(), uid, targetType, targetId, reason, details, nowIso()).run();
        } catch (e) {
          return err("Reports are not available yet.", 503);
        }
        featuredCache = null;
        return json({ ok: true });
      }
      if (key === "GET blocks") {
        try {
          const { results } = await db.prepare(
            "SELECT blocked_id, created_at FROM blocks WHERE blocker_id = ? ORDER BY created_at DESC")
            .bind(uid).all();
          return json(results);
        } catch { return json([]); }
      }
      if (key === "POST blocks") {
        const body = await req.json().catch(() => ({}));
        const blockedId = String(body.blocked_id || "");
        if (!blockedId || blockedId === uid) return err("blocked_id is required and must not be yourself.");
        await db.prepare(
          "INSERT OR IGNORE INTO blocks (blocker_id, blocked_id, created_at) VALUES (?, ?, ?)")
          .bind(uid, blockedId, nowIso()).run();
        return json({ ok: true });
      }
      if (key === "DELETE blocks/:id") {
        await db.prepare(
          "DELETE FROM blocks WHERE blocker_id = ? AND blocked_id = ?")
          .bind(uid, params.id).run();
        return json({ ok: true });
      }

      // ── Write-backs / reflections ──
      if (key === "POST writebacks") {
        const body = await req.json();
        const row = {
          ...pick(body, WRITEBACK_COLS),
          user_id: uid,
          is_private: body.is_private === undefined ? 1 : toInt(body.is_private),
          is_anonymous: toInt(body.is_anonymous),
          is_hidden: toInt(body.is_hidden),
          clap_count: body.clap_count ?? 0,
          reply_count: body.reply_count ?? 0,
          created_at: body.created_at || nowIso(),
        };
        await upsert(db, "write_backs", WRITEBACK_COLS, row, ["clap_count", "reply_count", "created_at"]);
        if (!toBool(row.is_private)) {
          await upsert(db, "published_entries", PUBLISHED_COLS, publishedFromWriteback(row, uid), ["clap_count", "comment_count", "created_at", "is_hidden"]);
        }
        return json({ ok: true });
      }
      if (key === "PATCH writebacks/:id") {
        const body = await req.json().catch(() => ({}));
        const allowed = WRITEBACK_COLS.filter((c) => c !== "id" && c !== "user_id" && c in body);
        if (allowed.length) {
          const sets = allowed.map((c) => `${c} = ?`).join(", ");
          await db.prepare(`UPDATE write_backs SET ${sets} WHERE id = ? AND user_id = ?`)
            .bind(...allowed.map((c) => (["is_private", "is_anonymous", "is_hidden"].includes(c) ? toInt(body[c]) : body[c])), params.id, uid).run();
        }
        return json({ ok: true });
      }
      if (key === "DELETE writebacks/:id") {
        await db.batch([
          db.prepare(`DELETE FROM published_entries WHERE id = ? AND user_id = ?
            AND EXISTS (SELECT 1 FROM write_backs WHERE id = ? AND user_id = ?)`)
            .bind(params.id, uid, params.id, uid),
          db.prepare("DELETE FROM write_backs WHERE id = ? AND user_id = ?").bind(params.id, uid),
        ]);
        return json({ ok: true });
      }
      if (key === "POST writebacks/:id/publish") {
        await db.prepare("UPDATE write_backs SET is_private = 0 WHERE id = ? AND user_id = ?").bind(params.id, uid).run();
        const wb = await db.prepare("SELECT * FROM write_backs WHERE id = ? AND user_id = ?").bind(params.id, uid).first();
        if (wb) {
          await upsert(db, "published_entries", PUBLISHED_COLS, publishedFromWriteback(wb, uid), ["clap_count", "comment_count", "created_at", "is_hidden"]);
        }
        return json({ ok: true });
      }
      if (key === "GET writebacks") {
        const originId = url.searchParams.get("originEntryId") || "";
        const { results } = await db.prepare("SELECT * FROM write_backs WHERE origin_entry_id = ? AND is_private = 0 AND is_hidden = 0 ORDER BY created_at DESC")
          .bind(originId).all();
        return json(results.map(wbRow));
      }
      if (key === "GET writebacks/mine") {
        const { results } = await db.prepare("SELECT * FROM write_backs WHERE user_id = ? ORDER BY created_at DESC").bind(uid).all();
        return json(results.map(wbRow));
      }
      if (key === "GET writebacks/received") {
        const entries = await db.prepare("SELECT id FROM published_entries WHERE user_id = ?").bind(uid).all();
        const mine = await db.prepare("SELECT id FROM write_backs WHERE user_id = ?").bind(uid).all();
        const entryIds = entries.results.map((r) => r.id);
        const wbIds = mine.results.map((r) => r.id);
        const out = [], seen = new Set();
        const collect = async (sql, bindVals, reason) => {
          const { results } = await db.prepare(sql).bind(...bindVals).all();
          for (const r of results) {
            if (!seen.has(r.id)) { seen.add(r.id); out.push({ ...wbRow(r), _received_reason: reason }); }
          }
        };
        if (entryIds.length) {
          await collect(`SELECT * FROM write_backs WHERE origin_entry_id IN (${entryIds.map(() => "?").join(",")}) ORDER BY created_at DESC`, entryIds, "entry");
        }
        if (wbIds.length) {
          await collect(`SELECT * FROM write_backs WHERE inspiration_id IN (${wbIds.map(() => "?").join(",")}) ORDER BY created_at DESC`, wbIds, "reflection");
        }
        out.sort((a, b) => (a.created_at < b.created_at ? 1 : -1));
        return json(out);
      }
      if (key === "GET writebacks/:id") {
        const row = await db.prepare("SELECT * FROM write_backs WHERE id = ?").bind(params.id).first();
        if (!row) return err("Not found", 404);
        if (toBool(row.is_private) && row.user_id !== uid) return err("Not found", 404);
        return json(wbRow(row));
      }

      // ── Reflection replies ──
      if (key === "GET reflections/:id/replies") {
        const { results } = await db.prepare("SELECT * FROM reflection_replies WHERE reflection_id = ? ORDER BY created_at ASC").bind(params.id).all();
        return json(results.map(commentRow));
      }
      if (key === "POST reflections/:id/replies") {
        const body = await req.json().catch(() => ({}));
        const row = {
          id: newId(), reflection_id: params.id, user_id: uid,
          body: body.body ?? "", is_anonymous: toInt(body.is_anonymous),
          display_name: body.is_anonymous ? null : (body.display_name ?? null),
          created_at: nowIso(),
          profile_image_url: body.is_anonymous ? null : (body.profile_image_url ?? null),
        };
        await db.prepare(`INSERT INTO reflection_replies (${Object.keys(row).join(",")}) VALUES (${Object.keys(row).map(() => "?").join(",")})`)
          .bind(...Object.values(row)).run();
        await db.prepare("UPDATE write_backs SET reply_count = reply_count + 1 WHERE id = ?").bind(params.id).run();
        return json({ ok: true });
      }

      // ── Media uploads + profile backfill ──
      if (key === "POST media/avatar") {
        const bytes = await req.arrayBuffer();
        const key = `avatars/${uid}.png`;
        await env.BUCKET.put(key, bytes, { httpMetadata: { contentType: "image/png" } });
        return json({ url: `${url.origin}/media/${key}` });
      }
      if (key === "POST media/share-card") {
        const entryId = url.searchParams.get("entryId") || "share";
        const bytes = await req.arrayBuffer();
        const key = `share-cards/${entryId}_${Date.now()}.png`;
        await env.BUCKET.put(key, bytes, { httpMetadata: { contentType: "image/png" } });
        return json({ url: `${url.origin}/media/${key}` });
      }
      if (key === "POST profile/backfill") {
        const { url: avatarUrl } = await req.json().catch(() => ({}));
        if (avatarUrl) {
          for (const table of ["published_entries", "write_backs", "community_comments", "reflection_replies"]) {
            await db.prepare(`UPDATE ${table} SET profile_image_url = ? WHERE user_id = ? AND is_anonymous = 0`)
              .bind(avatarUrl, uid).run();
          }
        }
        return json({ ok: true });
      }

      return err("Not found", 404);
    } catch (e) {
      return err(`Server error: ${e.message}`, 500);
    }
  },

  // Cron: recompute the scheduled featured pick every 6 hours (see
  // [triggers] in wrangler.toml). Fails soft — if the featured tables are
  // not migrated yet, GET /featured/ranked still ranks live on demand.
  async scheduled(event, env, ctx) {
    ctx.waitUntil(
      refreshFeatured(env.DB).catch((e) => {
        console.error("featured refresh failed:", e && e.message);
      }));
  },
};
