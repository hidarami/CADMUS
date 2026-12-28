import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
import { test } from "node:test";
import worker from "../src/index.js";

const schema = readFileSync(new URL("../schema.sql", import.meta.url), "utf8");
const migration = readFileSync(new URL("../migrations/0001_literary_form.sql", import.meta.url), "utf8");

function databaseBinding(db) {
  return {
    prepare(sql) {
      const statement = db.prepare(sql);
      let values = [];
      return {
        bind(...args) { values = args; return this; },
        async run() { return { meta: statement.run(...values) }; },
        async first() { return statement.get(...values) ?? null; },
        async all() { return { results: statement.all(...values) }; },
      };
    },
  };
}

test("D1 upgrade preserves earlier publication contents", () => {
  const db = new DatabaseSync(":memory:");
  try {
    db.exec(schema);
    db.exec("ALTER TABLE published_entries DROP COLUMN literary_form");
    db.exec("ALTER TABLE published_entries DROP COLUMN entry_date");
    db.prepare(`
      INSERT INTO published_entries (id, user_id, content, blocks_json, created_at, updated_at)
      VALUES ('one', 'owner', ?, ?, '2026-01-01', '2026-01-01')
    `).run("  line\n  line  ", '[{"id":"v","type":"text","text":"  line"}]');
    const before = db.prepare("SELECT * FROM published_entries").get();
    db.exec(migration);
    const { literary_form, entry_date, ...after } = db.prepare("SELECT * FROM published_entries").get();
    assert.equal(literary_form, "freeform");
    assert.equal(entry_date, null);
    assert.deepEqual(after, { ...before });
  } finally {
    db.close();
  }
});

test("local mirror updates leave the published snapshot intact until explicit sync", async () => {
  const db = new DatabaseSync(":memory:");
  try {
    db.exec(schema);
    const env = { DB: databaseBinding(db), JWT_SECRET: "local-test-only-key" };
    async function request(method, path, body, token) {
      return worker.fetch(new Request(`https://cadmus.example${path}`, {
        method,
        headers: {
          "content-type": "application/json",
          ...(token ? { authorization: `Bearer ${token}` } : {}),
        },
        body: body === undefined ? undefined : JSON.stringify(body),
      }), env);
    }
    const signup = await request("POST", "/auth/signup", {
      email: "fixture@example.com",
      password: "fixture-only-password",
    });
    assert.equal(signup.status, 200);
    const { token } = await signup.json();
    const first = {
      id: "piece", title: "Original", content: "  first\n    second ",
      blocks_json: '[{"id":"v","type":"verse","text":"  first"}]',
      literary_form: "poetry",
      entry_date: "2026-01-02T00:00:00.000",
    };
    const published = await request("POST", "/published", first, token);
    assert.equal(published.status, 200, await published.clone().text());

    const mirrored = await request("PUT", "/entries", {
      id: "piece", storyId: "", title: "Local edit", content: "private draft",
      createdAt: "2026-01-01", updatedAt: "2026-01-02",
      timeSpentSeconds: 0, moodColor: "default", isDeleted: 0,
      images: "[]", textAlignment: "left",
    }, token);
    assert.equal(mirrored.status, 200, await mirrored.clone().text());

    const beforeSync = await (await request("GET", "/published/piece")).json();
    assert.equal(beforeSync.content, first.content);
    assert.equal(beforeSync.literary_form, "poetry");
    assert.equal(beforeSync.entry_date, first.entry_date);
    assert.equal(beforeSync.blocks_json, first.blocks_json);

    const synced = await request("POST", "/published", {
      ...first, content: "revised", literary_form: "essay",
    }, token);
    assert.equal(synced.status, 200);
    const afterSync = await (await request("GET", "/published/piece")).json();
    assert.equal(afterSync.content, "revised");
    assert.equal(afterSync.literary_form, "essay");
    assert.equal(afterSync.created_at, beforeSync.created_at);
  } finally {
    db.close();
  }
});
