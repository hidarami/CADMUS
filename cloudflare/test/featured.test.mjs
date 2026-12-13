// Unit tests for the featured ranking in src/index.js.
// Run: npm test   (or: node --test test/)
// The ranking is pure — sample rows in, deterministic ranking out — so these
// need no Worker runtime, network, or database.

import { test } from "node:test";
import assert from "node:assert/strict";
import {
  featuredWordCount,
  featuredEligible,
  featuredScore,
  rankFeatured,
  selectScheduledHero,
} from "../src/index.js";

const NOW = Date.parse("2026-12-13T12:00:00.000Z");

const piece = ({
  id,
  userId,
  daysAgo = 0,
  claps = 0,
  comments = 0,
  views = 0,
  words = 200,
  hidden = 0,
}) => ({
  id,
  user_id: userId,
  title: `Piece ${id}`,
  content: Array(words).fill("word").join(" "),
  clap_count: claps,
  comment_count: comments,
  views,
  is_hidden: hidden,
  created_at: new Date(NOW - daysAgo * 24 * 36e5).toISOString(),
});

test("word count handles blanks", () => {
  assert.equal(featuredWordCount(""), 0);
  assert.equal(featuredWordCount("  one  two\nthree "), 3);
});

test("the most appreciated recent piece wins", () => {
  const quiet = piece({ id: "a", userId: "u1", daysAgo: 2 });
  const loved = piece({ id: "b", userId: "u2", daysAgo: 2, claps: 10 });
  const { heroRow, reason } = rankFeatured([quiet, loved], NOW);
  assert.equal(heroRow.id, "b");
  assert.equal(reason, "Featured · most appreciated lately");
});

test("recency lets newer work compete", () => {
  const older = piece({ id: "old", userId: "u1", daysAgo: 10, claps: 5 });
  const newer = piece({ id: "new", userId: "u2", daysAgo: 1, claps: 5 });
  assert.ok(featuredScore(newer, NOW) > featuredScore(older, NOW));
  assert.equal(rankFeatured([older, newer], NOW).heroRow.id, "new");
});

test("unique views contribute to the score", () => {
  const seen = piece({ id: "v", userId: "u1", daysAgo: 2, views: 400 });
  const clapped = piece({ id: "c", userId: "u2", daysAgo: 2, claps: 10 });
  // 400 views * 0.25 = 100 engagement vs 10 claps * 2 = 20.
  assert.ok(featuredScore(seen, NOW, 400) > featuredScore(clapped, NOW, 0));
  assert.equal(rankFeatured([seen, clapped], NOW).heroRow.id, "v");
});

test("short, old and hidden pieces are not eligible", () => {
  const short = piece({ id: "s", userId: "u1", words: 40, claps: 99 });
  const old = piece({ id: "o", userId: "u2", daysAgo: 20, claps: 99 });
  const hidden = piece({ id: "h", userId: "u3", claps: 99, hidden: 1 });
  assert.equal(featuredEligible(short, NOW), false);
  assert.equal(featuredEligible(old, NOW), false);
  assert.equal(featuredEligible(hidden, NOW), false);
  assert.deepEqual(rankFeatured([short, old, hidden], NOW).items, []);
});

test("one piece per author in the ranked list", () => {
  const a1 = piece({ id: "a1", userId: "u1", claps: 9 });
  const a2 = piece({ id: "a2", userId: "u1", claps: 8 });
  const b1 = piece({ id: "b1", userId: "u2", claps: 1 });
  const { items } = rankFeatured([a1, a2, b1], NOW);
  assert.deepEqual(items.map((s) => s.row.id), ["a1", "b1"]);
});

test("an author featured in the last 3 days is skipped for the hero", () => {
  const recent = piece({ id: "r", userId: "u1", claps: 50 });
  const other = piece({ id: "b", userId: "u2", claps: 5 });
  const { heroRow } = rankFeatured([recent, other], NOW, {
    recentHeroAuthorIds: new Set(["u1"]),
  });
  assert.equal(heroRow.id, "b");
});

test("pieces reported by 3+ users are excluded entirely", () => {
  const reported = piece({ id: "bad", userId: "u1", claps: 99 });
  const fine = piece({ id: "ok", userId: "u2", claps: 1 });
  const { heroRow, items } = rankFeatured([reported, fine], NOW, {
    reportedIds: new Set(["bad"]),
  });
  assert.equal(heroRow.id, "ok");
  assert.deepEqual(items.map((s) => s.row.id), ["ok"]);
});

test("an editorial pin overrides the hero", () => {
  const pinned = piece({ id: "pin", userId: "u1", daysAgo: 30, words: 10 });
  const loved = piece({ id: "b", userId: "u2", claps: 10 });
  const { pinnedRow, heroRow, reason } = rankFeatured([loved], NOW, {
    pinnedRow: pinned,
  });
  assert.equal(pinnedRow.id, "pin");
  assert.equal(heroRow.id, "pin");
  assert.equal(reason, "Featured · editor's pick");
});

test("with no engagement the newest eligible piece is featured", () => {
  const older = piece({ id: "older", userId: "u1", daysAgo: 3 });
  const newest = piece({ id: "newest", userId: "u2", daysAgo: 1 });
  const { heroRow, reason } = rankFeatured([older, newest], NOW);
  assert.equal(heroRow.id, "newest");
  assert.equal(reason, "Featured · newly shared");
});

test("the hero is never empty while anything is published", () => {
  const ancient = piece({ id: "z", userId: "u1", daysAgo: 60, words: 5 });
  assert.equal(rankFeatured([ancient], NOW).heroRow.id, "z");
  assert.equal(rankFeatured([], NOW).heroRow, null);
});

test("ranking is deterministic regardless of input order", () => {
  const a = piece({ id: "a", userId: "u1", daysAgo: 2, claps: 3 });
  const b = piece({ id: "b", userId: "u2", daysAgo: 2, claps: 3 });
  const first = rankFeatured([a, b], NOW).items.map((s) => s.row.id);
  const second = rankFeatured([b, a], NOW).items.map((s) => s.row.id);
  assert.deepEqual(second, first);
});

test("scheduled pick rotates authors using hero history", () => {
  // u1 hero'd yesterday (history) — even with the top score, the scheduled
  // pick must rotate to u2. This is what the 6-hour cron stores.
  const top = piece({ id: "r", userId: "u1", claps: 50 });
  const other = piece({ id: "b", userId: "u2", claps: 5 });
  const { heroRow, reason } = selectScheduledHero([top, other], NOW, {
    recentHeroAuthorIds: new Set(["u1"]),
  });
  assert.equal(heroRow.id, "b");
  assert.equal(reason, "Featured · most appreciated lately");
});

test("scheduled pick falls back to newest when nothing is eligible", () => {
  const ancient = piece({ id: "z", userId: "u1", daysAgo: 60, words: 5 });
  const { heroRow } = selectScheduledHero([ancient], NOW);
  assert.equal(heroRow.id, "z");
  assert.equal(selectScheduledHero([], NOW).heroRow, null);
});

test("score matches the documented formula", () => {
  // claps 10 at 48h old, no views: 20 / (48+6)^1.3
  const row = piece({ id: "x", userId: "u1", daysAgo: 2, claps: 10 });
  const expected = 20 / Math.pow(54, 1.3);
  assert.ok(Math.abs(featuredScore(row, NOW) - expected) < 1e-9);
});
