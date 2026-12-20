import { test } from "node:test";
import assert from "node:assert/strict";
import { DatabaseSync } from "node:sqlite";
import worker, { buildPrompt, PRODUCTS, STYLES, ROOM_TYPES } from "../src/index.js";

// Minimal D1 adapter over node:sqlite so tests run the real SQL.
function makeDB() {
  const db = new DatabaseSync(":memory:");
  return {
    prepare(sql) {
      let args = [];
      const stmt = {
        bind(...a) { args = a; return stmt; },
        async run() {
          const info = db.prepare(sql).run(...args);
          return { meta: { changes: Number(info.changes) } };
        },
        async first() {
          return db.prepare(sql).get(...args) ?? null;
        },
        async all() {
          return { results: db.prepare(sql).all(...args) };
        },
      };
      return stmt;
    },
  };
}

const PNG_1PX = Buffer.from(
  "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=",
  "base64"
);
// Pad past the 100-byte minimums while keeping the PNG magic bytes.
const FAKE_IMAGE = Buffer.concat([PNG_1PX, Buffer.alloc(200)]);
const DEVICE = "123E4567-E89B-12D3-A456-426614174000";

function makeEnv(aiImpl) {
  return {
    DB: makeDB(),
    AI: { run: aiImpl || (async () => new Response(FAKE_IMAGE).body) },
    GOOGLE_CLIENT_IDS: "",
  };
}

async function call(env, method, path, body, headers = {}) {
  const req = new Request("https://ai-room-makeover-api.test" + path, {
    method,
    headers: { "content-type": "application/json", ...headers },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const res = await worker.fetch(req, env, { waitUntil() {} });
  return { status: res.status, body: await res.json() };
}

const generateBody = (key) => ({
  device: DEVICE,
  idempotencyKey: key,
  image_base64: FAKE_IMAGE.toString("base64"),
  roomType: "Living room",
  style: "Japandi",
  width: 1024,
  height: 768,
});

test("catalogue sizes match spec", () => {
  assert.equal(ROOM_TYPES.length, 13);
  assert.equal(STYLES.length, 19);
  assert.equal(PRODUCTS["com.abdulrahman.airoommakeover.credits.20"].credits, 20);
  assert.equal(PRODUCTS["com.abdulrahman.airoommakeover.credits.100"].credits, 100);
  assert.equal(PRODUCTS["com.abdulrahman.airoommakeover.premium.monthly"].credits, 50);
});

test("prompt preserves structure and carries preferences", () => {
  const p = buildPrompt({
    roomType: "Kitchen", style: "Luxury", palette: "Cream and oak",
    lighting: "Warm evening", furniture: "Natural wood",
    decorLevel: "Balanced", mood: "Elegant", intensity: "Transform",
    userText: "brass handles",
  });
  assert.match(p, /Preserve the room's structure/);
  assert.match(p, /Luxury/);
  assert.match(p, /brass handles/);
});

test("guest gets exactly one free credit", async () => {
  const env = makeEnv();
  const a = await call(env, "GET", "/credits", undefined, { "x-device-id": DEVICE });
  assert.equal(a.body.available, 1);
  const b = await call(env, "GET", "/credits", undefined, { "x-device-id": DEVICE });
  assert.equal(b.body.available, 1);
});

test("successful generation deducts once; replay is idempotent", async () => {
  const env = makeEnv();
  const first = await call(env, "POST", "/generate", generateBody("gen-key-0001"));
  assert.equal(first.status, 200);
  assert.ok(first.body.image_base64.length > 100);
  assert.equal(first.body.available, 0);
  const replay = await call(env, "POST", "/generate", generateBody("gen-key-0001"));
  assert.equal(replay.status, 409);
  assert.equal(replay.body.error, "already_completed");
  const credits = await call(env, "GET", "/credits", undefined, { "x-device-id": DEVICE });
  assert.equal(credits.body.balance, 0);
  const history = await call(env, "GET", "/history", undefined, { "x-device-id": DEVICE });
  assert.equal(history.body.generations.length, 1);
  assert.equal(history.body.generations[0].status, "completed");
});

test("failed generation does not deduct", async () => {
  const env = makeEnv(async () => { throw new Error("model exploded"); });
  const res = await call(env, "POST", "/generate", generateBody("gen-key-0002"));
  assert.equal(res.status, 502);
  const credits = await call(env, "GET", "/credits", undefined, { "x-device-id": DEVICE });
  assert.equal(credits.body.available, 1);
  // Same key may retry after failure.
  env.AI.run = async () => new Response(FAKE_IMAGE).body;
  const retry = await call(env, "POST", "/generate", generateBody("gen-key-0002"));
  assert.equal(retry.status, 200);
  assert.equal(retry.body.available, 0);
});

test("insufficient credits returns 402 without calling AI", async () => {
  let calls = 0;
  const env = makeEnv(async () => { calls++; return new Response(FAKE_IMAGE).body; });
  await call(env, "POST", "/generate", generateBody("gen-key-0003"));
  const res = await call(env, "POST", "/generate", generateBody("gen-key-0004"));
  assert.equal(res.status, 402);
  assert.equal(calls, 1);
});

test("purchase grants are idempotent by transaction id", async () => {
  const env = makeEnv();
  const body = {
    device: DEVICE,
    productId: "com.abdulrahman.airoommakeover.credits.20",
    transactionId: "2000000123456789",
  };
  const a = await call(env, "POST", "/credits/purchase", body);
  assert.equal(a.body.granted, 20);
  assert.equal(a.body.available, 21);
  const b = await call(env, "POST", "/credits/purchase", body);
  assert.equal(b.body.granted, 0);
  assert.equal(b.body.duplicate, true);
  assert.equal(b.body.available, 21);
});

test("premium purchase grants 50 and marks premium", async () => {
  const env = makeEnv();
  const res = await call(env, "POST", "/credits/purchase", {
    device: DEVICE,
    productId: "com.abdulrahman.airoommakeover.premium.yearly",
    transactionId: "2000000987654321",
  });
  assert.equal(res.body.granted, 50);
  assert.equal(res.body.premium, true);
});

test("rewarded credit is capped per day", async () => {
  const env = makeEnv();
  env.REWARDED_PER_DAY = "2";
  for (let i = 0; i < 2; i++) {
    const r = await call(env, "POST", "/credits/rewarded", { device: DEVICE });
    assert.equal(r.body.granted, 1);
  }
  const third = await call(env, "POST", "/credits/rewarded", { device: DEVICE });
  assert.equal(third.status, 429);
});

test("email account flow and guest credit merge", async () => {
  const env = makeEnv();
  // Guest buys credits, then registers: balance moves, free not doubled.
  await call(env, "POST", "/credits/purchase", {
    device: DEVICE,
    productId: "com.abdulrahman.airoommakeover.credits.20",
    transactionId: "2000000555555555",
  });
  const reg = await call(env, "POST", "/auth/email/register", {
    email: "a@example.com", password: "password123", device: DEVICE,
    displayName: "A",
  });
  assert.equal(reg.status, 200);
  assert.ok(reg.body.token);
  const credits = await call(env, "GET", "/credits", undefined, {
    authorization: "Bearer " + reg.body.token,
  });
  // 1 free (account) + 20 purchased transferred = 21, not 22.
  assert.equal(credits.body.available, 21);
  const login = await call(env, "POST", "/auth/email/login", {
    email: "a@example.com", password: "password123", device: DEVICE,
  });
  assert.equal(login.status, 200);
  const bad = await call(env, "POST", "/auth/email/login", {
    email: "a@example.com", password: "wrongpassword", device: DEVICE,
  });
  assert.equal(bad.status, 401);
});

test("shop: no feed means honest unavailable, never invented items", async () => {
  const env = makeEnv();
  const r = await call(env, "GET", "/shop?country=SA&roomType=Living%20room&style=Majlis");
  assert.equal(r.status, 200);
  assert.equal(r.body.available, false);
  assert.deepEqual(r.body.items, []);
  assert.equal(r.body.total, null);
  assert.match(r.body.disclosure, /commission/);
});

test("shop: feed items are validated, filtered and totalled", async () => {
  const env = makeEnv();
  env.SHOP_FEEDS_JSON = JSON.stringify({
    SA: { currency: "SAR", items: [
      { id: "1", title: "Low majlis sofa", price: 1499, store: "Noon",
        imageURL: "https://example.com/a.jpg", linkURL: "https://example.com/a",
        category: "Sofa", roomTypes: ["Living room"], styles: ["Majlis"] },
      { id: "2", title: "Brass lantern", price: 199.5, store: "Noon",
        imageURL: "https://example.com/b.jpg", linkURL: "https://example.com/b" },
      { id: "3", title: "Bedroom only", price: 10, store: "Noon",
        imageURL: "https://example.com/c.jpg", linkURL: "https://example.com/c",
        roomTypes: ["Bedroom"] },
      { id: "4", title: "Fake price", price: 0, store: "Noon",
        imageURL: "https://example.com/d.jpg", linkURL: "https://example.com/d" },
      { id: "5", title: "Bad link", price: 10, store: "Noon",
        imageURL: "https://example.com/e.jpg", linkURL: "http://example.com/e" },
    ] },
  });
  const r = await call(env, "GET", "/shop?country=sa&roomType=Living%20room&style=Majlis");
  assert.equal(r.body.available, true);
  assert.equal(r.body.currency, "SAR");
  assert.deepEqual(r.body.items.map((i) => i.id), ["1", "2"]);
  assert.equal(r.body.total, 1698.5);
  const other = await call(env, "GET", "/shop?country=FR");
  assert.equal(other.body.available, false);
});

test("prompt: staging, exterior and majlis guidance", () => {
  const base = { roomType: "Living room", style: "Modern", palette: "Warm neutrals",
    lighting: "Bright daylight", furniture: "Natural wood",
    decorLevel: "Balanced", mood: "Calm", intensity: "Redesign", userText: "" };
  assert.match(buildPrompt({ ...base, mode: "staging" }), /Virtually stage this empty/);
  assert.match(buildPrompt({ ...base, roomType: "Garden", mode: "redesign" }),
    /plot boundaries/);
  assert.match(buildPrompt({ ...base, style: "Majlis", mode: "redesign" }),
    /perimeter seating/);
  assert.ok(ROOM_TYPES.includes("House exterior") && ROOM_TYPES.includes("Garden"));
  assert.ok(STYLES.includes("Majlis") && STYLES.includes("Arabic"));
});
