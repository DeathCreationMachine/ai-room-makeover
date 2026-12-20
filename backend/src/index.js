// AI Room Makeover backend — Cloudflare Worker + D1 + Workers AI.
// Accounts (Apple/Google/email + guest device), credits (1 free,
// deducted only on successful generation, idempotent), generation
// history metadata (photos are NOT stored), purchase credit grants
// (idempotent by App Store transaction id), rewarded-ad credit cap.
// AI: FLUX.2 klein 4B image edit; input must be <512x512.

export const MODEL = "@cf/black-forest-labs/flux-2-klein-4b";
const MAX_GENERATE_BODY_BYTES = 2 * 1024 * 1024;
const DEFAULT_GENERATE_RATE_LIMIT_PER_DAY = 30;
const DEFAULT_AUTH_RATE_LIMIT_PER_DAY = 60;
const GENERATION_COST = 1;

// ---------------------------------------------------------------- helpers --

function json(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "content-type": "application/json",
      "cache-control": "no-store",
      "x-content-type-options": "nosniff",
      "access-control-allow-origin": "*",
    },
  });
}

function error(code, status) {
  return json({ error: code }, status);
}

async function sha256Hex(text) {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(text)
  );
  return [...new Uint8Array(digest)]
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

/**
 * Read a request body with a hard byte cap, streaming so an oversized or
 * chunked (no content-length) body is rejected without buffering it all.
 * Returns a Uint8Array, or null when the body is over the cap.
 */
async function readBytesCapped(request, maxBytes) {
  const declared = Number(request.headers.get("content-length"));
  if (Number.isFinite(declared) && declared > maxBytes) return null;
  if (!request.body || typeof request.body.getReader !== "function") {
    const body = new Uint8Array(await request.arrayBuffer());
    return body.length > maxBytes ? null : body;
  }
  const reader = request.body.getReader();
  const chunks = [];
  let total = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.length;
    if (total > maxBytes) {
      try { await reader.cancel(); } catch { /* already closed */ }
      return null;
    }
    chunks.push(value);
  }
  const body = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    body.set(chunk, offset);
    offset += chunk.length;
  }
  return body;
}

/** Capped JSON body: {body} | {tooLarge:true} | {invalid:true}. */
async function readJsonBody(request, maxBytes) {
  const bytes = await readBytesCapped(request, maxBytes);
  if (bytes === null) return { tooLarge: true };
  try {
    const body = JSON.parse(new TextDecoder().decode(bytes) || "{}");
    if (!body || typeof body !== "object" || Array.isArray(body))
      return { invalid: true };
    return { body };
  } catch {
    return { invalid: true };
  }
}

function bytesToBase64(bytes) {
  let binary = "";
  const chunk = 0x8000;
  for (let i = 0; i < bytes.length; i += chunk) {
    binary += String.fromCharCode(...bytes.subarray(i, i + chunk));
  }
  return btoa(binary);
}

/** Sniff the image type from magic bytes; null if it isn't an image we take. */
export function sniffMime(bytes) {
  if (bytes.length < 12) return null;
  if (bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff)
    return "image/jpeg";
  if (bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47)
    return "image/png";
  if (
    bytes[0] === 0x52 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x46 &&
    bytes[8] === 0x57 && bytes[9] === 0x45 && bytes[10] === 0x42 && bytes[11] === 0x50
  )
    return "image/webp";
  if (bytes[0] === 0x47 && bytes[1] === 0x49 && bytes[2] === 0x46)
    return "image/gif";
  return null;
}

/** Map whatever the model called the body style onto the app's list. */
function cleanString(value, maxLen) {
  if (typeof value !== "string") return "";
  return value.trim().replace(/\s+/g, " ").slice(0, maxLen);
}
// ------------------------------------------------------------- rate limit --

/**
 * ~N identifies/day/IP via a Cache API counter keyed by hashed IP + UTC
 * date. Approximate by design: cache is per-datacenter and increments race,
 * so this is a speed bump against abuse, not a hard quota. The real ceiling
 * is the Workers AI free allocation (see README).
 * Returns true when the request is over the limit.
 */
async function rateLimited(request, env, ctx, options = {}) {
  const limit =
    options.limit ||
    Number(env.RATE_LIMIT_PER_DAY) ||
    DEFAULT_RATE_LIMIT_PER_DAY;
  try {
    const cache = globalThis.caches && globalThis.caches.default;
    if (!cache) return false;
    // Only cf-connecting-ip is trustworthy (Cloudflare sets it and strips
    // spoofed copies); x-forwarded-for is client-controlled, so trusting
    // it would let anyone mint a fresh rate-limit bucket per request.
    const ip = request.headers.get("cf-connecting-ip") || "unknown";
    const day = new Date().toISOString().slice(0, 10); // UTC date
    // /identify keeps its original key shape; other buckets (e.g. /claim)
    // get their own counter so the quotas don't eat each other.
    const bucket = options.bucket ? `${options.bucket}/` : "";
    const key = new Request(
      `https://ai-room-makeover-rate-limit.internal/${bucket}${day}/${await sha256Hex(ip)}`
    );
    const hit = await cache.match(key);
    const count = hit ? Number(await hit.text()) || 0 : 0;
    if (count >= limit) return true;
    const secondsToMidnight = Math.max(
      60,
      Math.floor(
        (Date.parse(day + "T00:00:00Z") + 86_400_000 - Date.now()) / 1000
      )
    );
    const put = cache.put(
      key,
      new Response(String(count + 1), {
        headers: { "cache-control": `max-age=${secondsToMidnight}` },
      })
    );
    if (ctx && ctx.waitUntil) ctx.waitUntil(put);
    else await put;
    return false;
  } catch {
    return false; // never let the counter take identification down
  }
}


// ------------------------------------------------------------------ auth ---
// Optional accounts, mirroring the One Country Left backend contract so the
// iOS AuthManager is shared: displayName carries the display name
// (an `alias` field is accepted too), signing in links the device, and
// responses are {ok:true, token?, user:{...}}.
//
// Providers: Sign in with Apple (identity token verified against Apple
// JWKS, audience = bundle id), Google (ID token verified against Google
// JWKS, audience from GOOGLE_CLIENT_IDS / GOOGLE_CLIENT_ID vars), and
// email+password (PBKDF2-HMAC-SHA256 via WebCrypto, per-user salt, never
// plaintext). Sessions are random bearer tokens; only a SHA-256 hash is
// stored. Garage sync stores one JSON backup blob per user.

const APPLE_ISSUER = "https://appleid.apple.com";
const APPLE_JWKS_URL = "https://appleid.apple.com/auth/keys";
const APPLE_AUDIENCE = "com.abdulrahman.airoommakeover"; // bundle id
const GOOGLE_ISSUERS = ["https://accounts.google.com", "accounts.google.com"];
const GOOGLE_JWKS_URL = "https://www.googleapis.com/oauth2/v3/certs";
const DAY_MS = 86400000;
const SESSION_TTL_MS = 90 * DAY_MS;
const PBKDF2_ITERATIONS = 100000;
const AUTH_MAX_BODY_BYTES = 16384; // identity tokens exceed the claim cap
const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const UUID_RE =
  /^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$/;

const AUTH_TABLES_SQL = [
  `CREATE TABLE IF NOT EXISTS users (
     id TEXT PRIMARY KEY,
     email TEXT,
     display_name TEXT,
     password_hash TEXT,
     password_salt TEXT,
     password_iterations INTEGER,
     apple_sub TEXT,
     google_sub TEXT,
     created_at INTEGER NOT NULL,
     updated_at INTEGER NOT NULL
   )`,
  `CREATE UNIQUE INDEX IF NOT EXISTS idx_users_email
     ON users (email) WHERE email IS NOT NULL`,
  `CREATE UNIQUE INDEX IF NOT EXISTS idx_users_apple_sub
     ON users (apple_sub) WHERE apple_sub IS NOT NULL`,
  `CREATE UNIQUE INDEX IF NOT EXISTS idx_users_google_sub
     ON users (google_sub) WHERE google_sub IS NOT NULL`,
  `CREATE TABLE IF NOT EXISTS sessions (
     token_hash TEXT PRIMARY KEY,
     user_id TEXT NOT NULL,
     device_hash TEXT,
     created_at INTEGER NOT NULL,
     expires_at INTEGER NOT NULL,
     last_seen INTEGER NOT NULL
   )`,
  `CREATE INDEX IF NOT EXISTS idx_sessions_user ON sessions (user_id)`,
  `CREATE TABLE IF NOT EXISTS user_devices (
     device_hash TEXT PRIMARY KEY,
     user_id TEXT NOT NULL,
     linked_at INTEGER NOT NULL
   )`,
  `CREATE INDEX IF NOT EXISTS idx_user_devices_user ON user_devices (user_id)`,
  `CREATE TABLE IF NOT EXISTS garage_backups (
     user_id TEXT PRIMARY KEY,
     garage_json TEXT NOT NULL,
     alias TEXT,
     garage_value REAL NOT NULL DEFAULT 0,
     scan_count INTEGER NOT NULL DEFAULT 0,
     updated_at INTEGER NOT NULL
   )`,
];

const authTablesReadyFor = new WeakSet();
/** Idempotent; also shipped as migrations/0002_accounts_sync.sql. Safe to
 *  run lazily so a deploy that forgets the migration still works. */
async function ensureAuthTables(env) {
  if (authTablesReadyFor.has(env.DB)) return;
  for (const sql of AUTH_TABLES_SQL) {
    await env.DB.prepare(sql).run();
  }
  authTablesReadyFor.add(env.DB);
}

function dbReady(env) {
  return Boolean(env.DB && typeof env.DB.prepare === "function");
}

/** Optional secret salt for device/session hashes. Tokens and device ids
 *  are high-entropy, so hashing is safe without it; setting DEVICE_SALT
 *  (wrangler secret put DEVICE_SALT) adds defence in depth. Changing it
 *  invalidates existing sessions and device links. */
function hashNamespace(env) {
  return String(env.DEVICE_SALT || "ai-room-makeover");
}

async function deviceHash(env, device) {
  return sha256Hex(hashNamespace(env) + ":device:" + device.toLowerCase());
}

async function sessionTokenHash(env, token) {
  return sha256Hex(hashNamespace(env) + ":session:" + token);
}

function base64UrlEncode(bytes) {
  let binary = "";
  for (const b of bytes) binary += String.fromCharCode(b);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function base64UrlDecode(text) {
  const padded = text.replace(/-/g, "+").replace(/_/g, "/")
    .padEnd(Math.ceil(text.length / 4) * 4, "=");
  const binary = atob(padded);
  return Uint8Array.from(binary, (c) => c.charCodeAt(0));
}

function randomToken() {
  return base64UrlEncode(crypto.getRandomValues(new Uint8Array(32)));
}

const jwksCache = new Map(); // url -> {keys, fetchedAt}
async function fetchJwks(url) {
  const cached = jwksCache.get(url);
  if (cached && Date.now() - cached.fetchedAt < 3600000) return cached.keys;
  const res = await fetch(url);
  if (!res.ok) throw new Error("jwks_fetch_failed");
  const body = await res.json();
  const keys = Array.isArray(body.keys) ? body.keys : [];
  jwksCache.set(url, { keys, fetchedAt: Date.now() });
  return keys;
}

/** Verify an RS256 JWT against a JWKS endpoint. Returns claims or null. */
async function verifyJwt(token, { jwksUrl, issuers, audiences, now }) {
  if (typeof token !== "string" || token.length > 8192) return null;
  const parts = token.split(".");
  if (parts.length !== 3) return null;
  let header, claims;
  try {
    header = JSON.parse(new TextDecoder().decode(base64UrlDecode(parts[0])));
    claims = JSON.parse(new TextDecoder().decode(base64UrlDecode(parts[1])));
  } catch {
    return null;
  }
  if (header.alg !== "RS256" || typeof header.kid !== "string") return null;
  if (!issuers.includes(claims.iss)) return null;
  const auds = Array.isArray(claims.aud) ? claims.aud : [claims.aud];
  if (!auds.some((a) => audiences.includes(a))) return null;
  const nowSec = Math.floor(now / 1000);
  if (typeof claims.exp !== "number" || claims.exp <= nowSec) return null;
  if (typeof claims.nbf === "number" && claims.nbf > nowSec + 60) return null;
  if (typeof claims.sub !== "string" || !claims.sub) return null;

  let keys;
  try {
    keys = await fetchJwks(jwksUrl);
  } catch {
    return null;
  }
  let jwk = keys.find((k) => k.kid === header.kid && k.kty === "RSA");
  if (!jwk) {
    jwksCache.delete(jwksUrl); // key rotation: refetch once
    try {
      keys = await fetchJwks(jwksUrl);
    } catch {
      return null;
    }
    jwk = keys.find((k) => k.kid === header.kid && k.kty === "RSA");
  }
  if (!jwk) return null;
  try {
    const key = await crypto.subtle.importKey(
      "jwk",
      { kty: "RSA", n: jwk.n, e: jwk.e, alg: "RS256", ext: true },
      { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
      false,
      ["verify"]
    );
    const valid = await crypto.subtle.verify(
      "RSASSA-PKCS1-v1_5",
      key,
      base64UrlDecode(parts[2]),
      new TextEncoder().encode(parts[0] + "." + parts[1])
    );
    return valid ? claims : null;
  } catch {
    return null;
  }
}

async function hashPassword(password, saltBytes, iterations) {
  const material = await crypto.subtle.importKey(
    "raw", new TextEncoder().encode(password), "PBKDF2", false, ["deriveBits"]
  );
  const bits = await crypto.subtle.deriveBits(
    { name: "PBKDF2", hash: "SHA-256", salt: saltBytes, iterations },
    material,
    256
  );
  return base64UrlEncode(new Uint8Array(bits));
}

function timingSafeEqual(a, b) {
  if (typeof a !== "string" || typeof b !== "string" || a.length !== b.length)
    return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

async function publicUser(env, userId) {
  const user = await env.DB
    .prepare(
      `SELECT id, email, display_name, password_hash, apple_sub, google_sub,
              created_at FROM users WHERE id = ?`
    )
    .bind(userId)
    .first();
  if (!user) return null;
  const providers = [];
  if (user.password_hash) providers.push("email");
  if (user.apple_sub) providers.push("apple");
  if (user.google_sub) providers.push("google");
  const devices = await env.DB
    .prepare("SELECT COUNT(*) AS n FROM user_devices WHERE user_id = ?")
    .bind(userId)
    .first();
  return {
    id: user.id,
    email: user.email,
    displayName: user.display_name,
    providers,
    linkedDevices: devices ? devices.n : 0,
    createdAt: new Date(user.created_at).toISOString(),
  };
}

async function linkDevice(env, userId, device, now) {
  if (typeof device !== "string" || !UUID_RE.test(device)) return false;
  const hash = await deviceHash(env, device);
  await env.DB
    .prepare(
      `INSERT INTO user_devices (device_hash, user_id, linked_at) VALUES (?, ?, ?)
       ON CONFLICT(device_hash) DO UPDATE SET
         user_id = excluded.user_id, linked_at = excluded.linked_at`
    )
    .bind(hash, userId, now)
    .run();
  return true;
}

async function createSession(env, userId, device, now) {
  const token = randomToken();
  const hash =
    typeof device === "string" && UUID_RE.test(device)
      ? await deviceHash(env, device)
      : null;
  await env.DB
    .prepare(
      `INSERT INTO sessions
         (token_hash, user_id, device_hash, created_at, expires_at, last_seen)
       VALUES (?, ?, ?, ?, ?, ?)`
    )
    .bind(await sessionTokenHash(env, token), userId, hash, now,
          now + SESSION_TTL_MS, now)
    .run();
  if (device) await linkDevice(env, userId, device, now);
  return token;
}

async function authSuccess(env, userId, device, now) {
  const token = await createSession(env, userId, device, now);
  await mergeDeviceCredits(env, userId, device, now).catch(() => {});
  return json({
    ok: true,
    token,
    expiresAt: new Date(now + SESSION_TTL_MS).toISOString(),
    user: await publicUser(env, userId),
  });
}

function bearerToken(request) {
  const match = /^Bearer\s+(.+)$/i.exec(
    (request.headers.get("authorization") || "").trim()
  );
  return match ? match[1].trim() : null;
}

/** Resolve Authorization: Bearer <token> to a user id, or null. */
async function sessionUserId(request, env, now) {
  const token = bearerToken(request);
  if (!token || !dbReady(env)) return null;
  await ensureAuthTables(env);
  const tokenHash = await sessionTokenHash(env, token);
  const row = await env.DB
    .prepare("SELECT user_id, expires_at FROM sessions WHERE token_hash = ?")
    .bind(tokenHash)
    .first();
  if (!row) return null;
  if (row.expires_at <= now) {
    await env.DB
      .prepare("DELETE FROM sessions WHERE token_hash = ?")
      .bind(tokenHash)
      .run()
      .catch(() => {});
    return null;
  }
  return row.user_id;
}

/** displayName carries the alias; `alias` is accepted as a synonym. */
function cleanDisplayName(body) {
  const value =
    body && typeof body.displayName === "string" ? body.displayName
    : body && typeof body.alias === "string" ? body.alias
    : null;
  if (value === null) return null;
  const trimmed = value.trim().replace(/\s+/g, " ").slice(0, 80);
  return trimmed || null;
}

async function readAuthBody(request) {
  const { body, invalid, tooLarge } =
    await readJsonBody(request, AUTH_MAX_BODY_BYTES);
  if (tooLarge) return { response: error("payload_too_large", 413) };
  if (invalid) return { response: error("invalid_json", 400) };
  return { body };
}

/** Credential-attempt rate limit: same Cache API counter pattern (and
 *  approximate semantics) as /identify, in its own bucket. */
async function authRateLimited(request, env, ctx) {
  const limit =
    Number(env.AUTH_RATE_LIMIT_PER_DAY) || DEFAULT_AUTH_RATE_LIMIT_PER_DAY;
  return rateLimited(request, env, ctx, { limit, bucket: "auth" });
}
async function findOrCreateProviderUser(env, provider, claims, displayName, now) {
  const subColumn = provider === "apple" ? "apple_sub" : "google_sub";
  const existing = await env.DB
    .prepare(`SELECT id FROM users WHERE ${subColumn} = ?`)
    .bind(claims.sub)
    .first();
  if (existing) {
    if (displayName) {
      await env.DB
        .prepare(
          "UPDATE users SET display_name = COALESCE(display_name, ?), updated_at = ? WHERE id = ?"
        )
        .bind(displayName, now, existing.id)
        .run();
    }
    return existing.id;
  }
  const email =
    typeof claims.email === "string" && EMAIL_RE.test(claims.email.trim())
      ? claims.email.trim().toLowerCase()
      : null;
  const emailVerified =
    claims.email_verified === true || claims.email_verified === "true";
  // Same verified email as an existing account: attach this provider to it
  // instead of creating a duplicate account. An unverified email never
  // links (and is not stored if it would collide with an existing user).
  if (email && emailVerified) {
    const byEmail = await env.DB
      .prepare("SELECT id FROM users WHERE email = ?")
      .bind(email)
      .first();
    if (byEmail) {
      await env.DB
        .prepare(
          `UPDATE users SET ${subColumn} = ?, updated_at = ?
            WHERE id = ? AND ${subColumn} IS NULL`
        )
        .bind(claims.sub, now, byEmail.id)
        .run();
      const linked = await env.DB
        .prepare(`SELECT id FROM users WHERE ${subColumn} = ?`)
        .bind(claims.sub)
        .first();
      if (linked) return linked.id;
      // That account already has a different subject for this provider:
      // fall through and create a separate account without the email.
    }
  }
  let storeEmail = email;
  if (storeEmail && !emailVerified) {
    const clash = await env.DB
      .prepare("SELECT id FROM users WHERE email = ?")
      .bind(storeEmail)
      .first();
    if (clash) storeEmail = null;
  }
  const userId = crypto.randomUUID();
  try {
    await env.DB
      .prepare(
        `INSERT INTO users (id, email, display_name, ${subColumn}, created_at, updated_at)
         VALUES (?, ?, ?, ?, ?, ?)`
      )
      .bind(userId, storeEmail, displayName || null, claims.sub, now, now)
      .run();
  } catch {
    // Lost a race with a concurrent first sign-in: use the winner's row.
    const winner = await env.DB
      .prepare(`SELECT id FROM users WHERE ${subColumn} = ?`)
      .bind(claims.sub)
      .first();
    if (winner) return winner.id;
    throw new Error("provider_user_create_failed");
  }
  return userId;
}

async function handleAuthApple(request, env, ctx, now) {
  if (await authRateLimited(request, env, ctx))
    return error("rate_limited", 429);
  const { body, response } = await readAuthBody(request);
  if (response) return response;
  if (!dbReady(env)) return error("auth_unavailable", 503);
  await ensureAuthTables(env);
  const claims = await verifyJwt(body.identityToken ?? body.identity_token, {
    jwksUrl: env.APPLE_JWKS_URL || APPLE_JWKS_URL,
    issuers: [APPLE_ISSUER],
    audiences: [env.APPLE_AUDIENCE || APPLE_AUDIENCE],
    now,
  });
  if (!claims) return error("invalid_apple_token", 401);
  const userId = await findOrCreateProviderUser(
    env, "apple", claims, cleanDisplayName(body), now
  );
  return authSuccess(env, userId, body.device, now);
}

function googleAudiences(env) {
  return String(env.GOOGLE_CLIENT_IDS || env.GOOGLE_CLIENT_ID || "")
    .split(",").map((s) => s.trim()).filter(Boolean)
    .filter((s) => !s.startsWith("TODO"));
}

async function handleAuthGoogle(request, env, ctx, now) {
  if (await authRateLimited(request, env, ctx))
    return error("rate_limited", 429);
  const { body, response } = await readAuthBody(request);
  if (response) return response;
  const audiences = googleAudiences(env);
  if (audiences.length === 0) return error("google_not_configured", 503);
  if (!dbReady(env)) return error("auth_unavailable", 503);
  await ensureAuthTables(env);
  const claims = await verifyJwt(body.idToken ?? body.id_token, {
    jwksUrl: env.GOOGLE_JWKS_URL || GOOGLE_JWKS_URL,
    issuers: GOOGLE_ISSUERS,
    audiences,
    now,
  });
  if (!claims) return error("invalid_google_token", 401);
  const displayName =
    cleanDisplayName(body) ||
    (typeof claims.name === "string" ? claims.name.trim().slice(0, 80) || null : null);
  const userId = await findOrCreateProviderUser(
    env, "google", claims, displayName, now
  );
  return authSuccess(env, userId, body.device, now);
}

function validCredentials(body) {
  const email =
    typeof body.email === "string" ? body.email.trim().toLowerCase() : "";
  const password = typeof body.password === "string" ? body.password : "";
  if (!EMAIL_RE.test(email) || email.length > 254) return null;
  if (password.length < 8 || password.length > 200) return null;
  return { email, password };
}

async function handleEmailRegister(request, env, ctx, now) {
  if (await authRateLimited(request, env, ctx))
    return error("rate_limited", 429);
  const { body, response } = await readAuthBody(request);
  if (response) return response;
  const creds = validCredentials(body);
  if (!creds) return error("invalid_email_or_password", 400);
  if (!dbReady(env)) return error("auth_unavailable", 503);
  await ensureAuthTables(env);
  const existing = await env.DB
    .prepare("SELECT id FROM users WHERE email = ?")
    .bind(creds.email)
    .first();
  if (existing) return error("email_already_registered", 409);
  const saltBytes = crypto.getRandomValues(new Uint8Array(16));
  const passwordHash =
    await hashPassword(creds.password, saltBytes, PBKDF2_ITERATIONS);
  const userId = crypto.randomUUID();
  try {
    await env.DB
      .prepare(
        `INSERT INTO users
           (id, email, display_name, password_hash, password_salt,
            password_iterations, created_at, updated_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?)`
      )
      .bind(userId, creds.email, cleanDisplayName(body), passwordHash,
            base64UrlEncode(saltBytes), PBKDF2_ITERATIONS, now, now)
      .run();
  } catch {
    return error("email_already_registered", 409); // unique-index race
  }
  return authSuccess(env, userId, body.device, now);
}

async function handleEmailLogin(request, env, ctx, now) {
  if (await authRateLimited(request, env, ctx))
    return error("rate_limited", 429);
  const { body, response } = await readAuthBody(request);
  if (response) return response;
  const creds = validCredentials(body);
  if (!creds) return error("invalid_credentials", 401);
  if (!dbReady(env)) return error("auth_unavailable", 503);
  await ensureAuthTables(env);
  const user = await env.DB
    .prepare(
      `SELECT id, password_hash, password_salt, password_iterations
         FROM users WHERE email = ?`
    )
    .bind(creds.email)
    .first();
  // Always run PBKDF2 so unknown emails cost the same as wrong passwords.
  const saltBytes = user && user.password_salt
    ? base64UrlDecode(user.password_salt)
    : new Uint8Array(16);
  const iterations =
    user && user.password_iterations ? user.password_iterations : PBKDF2_ITERATIONS;
  const candidate = await hashPassword(creds.password, saltBytes, iterations);
  if (!user || !user.password_hash ||
      !timingSafeEqual(candidate, user.password_hash))
    return error("invalid_credentials", 401);
  return authSuccess(env, user.id, body.device, now);
}

async function handleAuthMe(request, env, now) {
  const userId = await sessionUserId(request, env, now);
  if (!userId) return error("unauthorized", 401);
  const user = await publicUser(env, userId);
  if (!user) return error("unauthorized", 401);
  return json({ ok: true, user });
}

async function handleLinkDevice(request, env, now) {
  const userId = await sessionUserId(request, env, now);
  if (!userId) return error("unauthorized", 401);
  const { body, response } = await readAuthBody(request);
  if (response) return response;
  if (!(await linkDevice(env, userId, body.device, now)))
    return error("invalid_device", 400);
  return json({ ok: true, user: await publicUser(env, userId) });
}

async function handleAuthLogout(request, env) {
  const token = bearerToken(request);
  if (token && dbReady(env)) {
    await ensureAuthTables(env);
    await env.DB
      .prepare("DELETE FROM sessions WHERE token_hash = ?")
      .bind(await sessionTokenHash(env, token))
      .run();
  }
  return json({ ok: true });
}

/** Apple requires in-app account deletion. Removes the user, every
 *  session, device links and the garage backup. World First claims are a
 *  global registry keyed by hashed device id and are not rewritten. */
async function handleDeleteAccount(request, env, ctx, now) {
  if (await authRateLimited(request, env, ctx))
    return error("rate_limited", 429);
  const userId = await sessionUserId(request, env, now);
  if (!userId) return error("unauthorized", 401);
  await deleteOwnerData(env, "user:" + userId);
  await env.DB.prepare("DELETE FROM user_devices WHERE user_id = ?")
    .bind(userId).run();
  await env.DB.prepare("DELETE FROM sessions WHERE user_id = ?")
    .bind(userId).run();
  await env.DB.prepare("DELETE FROM users WHERE id = ?").bind(userId).run();
  return json({ ok: true, deleted: true });
}



// ---------------------------------------------------------------- decor --

export const ROOM_TYPES = [
  "Living room", "Bedroom", "Kitchen", "Bathroom", "Dining room",
  "Home office", "Children's bedroom", "Studio apartment", "Hallway",
  "Outdoor space", "House exterior", "Garden", "Balcony & terrace",
];
export const DESIGN_MODES = ["redesign", "staging"];
export const STYLES = [
  "Modern", "Minimalist", "Scandinavian", "Luxury", "Contemporary",
  "Industrial", "Bohemian", "Japandi", "Classic", "Traditional",
  "Mediterranean", "Rustic", "Farmhouse", "Mid-century modern", "Art Deco",
  "Majlis", "Arabic", "Moroccan", "Andalusian",
];
export const PALETTES = ["Warm neutrals", "Cream and oak", "Soft gray", "Earthy tones", "Black and white", "Sage and linen", "Terracotta", "Navy and brass"];
export const LIGHTING = ["Bright daylight", "Warm evening", "Soft and calm", "Dramatic contrast"];
export const FURNITURE = ["Comfortable and practical", "Sleek and low-profile", "Classic shapes", "Curved and soft", "Natural wood"];
export const DECOR_LEVELS = ["Lightly styled", "Balanced", "Richly layered"];
export const MOODS = ["Calm", "Welcoming", "Elegant", "Fresh", "Cozy"];
export const INTENSITIES = ["Refresh", "Redesign", "Transform"];

const DECOR_TABLES_SQL = [
  `CREATE TABLE IF NOT EXISTS credit_accounts (
     owner_key TEXT PRIMARY KEY,
     balance INTEGER NOT NULL DEFAULT 0,
     held INTEGER NOT NULL DEFAULT 0,
     free_granted INTEGER NOT NULL DEFAULT 0,
     premium_until INTEGER,
     merged_into TEXT,
     created_at INTEGER NOT NULL,
     updated_at INTEGER NOT NULL
   )`,
  `CREATE TABLE IF NOT EXISTS credit_ledger (
     id TEXT PRIMARY KEY,
     owner_key TEXT NOT NULL,
     delta INTEGER NOT NULL,
     reason TEXT NOT NULL,
     ref_id TEXT UNIQUE,
     created_at INTEGER NOT NULL
   )`,
  `CREATE INDEX IF NOT EXISTS idx_ledger_owner ON credit_ledger (owner_key)`,
  `CREATE TABLE IF NOT EXISTS generations (
     id TEXT PRIMARY KEY,
     owner_key TEXT NOT NULL,
     room_type TEXT NOT NULL,
     style TEXT NOT NULL,
     prompt TEXT NOT NULL,
     status TEXT NOT NULL,
     credits_charged INTEGER NOT NULL DEFAULT 0,
     error TEXT,
     created_at INTEGER NOT NULL,
     completed_at INTEGER
   )`,
  `CREATE INDEX IF NOT EXISTS idx_generations_owner
     ON generations (owner_key, created_at)`,
  `CREATE TABLE IF NOT EXISTS purchases_processed (
     transaction_id TEXT PRIMARY KEY,
     owner_key TEXT NOT NULL,
     product_id TEXT NOT NULL,
     credits_granted INTEGER NOT NULL DEFAULT 0,
     created_at INTEGER NOT NULL
   )`,
  `CREATE TABLE IF NOT EXISTS rewarded_claims (
     owner_key TEXT NOT NULL,
     day TEXT NOT NULL,
     count INTEGER NOT NULL DEFAULT 0,
     PRIMARY KEY (owner_key, day)
   )`,
];

const decorTablesReadyFor = new WeakSet();
async function ensureDecorTables(env) {
  if (decorTablesReadyFor.has(env.DB)) return;
  await ensureAuthTables(env);
  for (const sql of DECOR_TABLES_SQL) await env.DB.prepare(sql).run();
  decorTablesReadyFor.add(env.DB);
}

async function deleteOwnerData(env, ownerKey) {
  await ensureDecorTables(env);
  for (const table of ["generations", "credit_ledger", "purchases_processed", "rewarded_claims", "credit_accounts"]) {
    await env.DB.prepare(`DELETE FROM ${table} WHERE owner_key = ?`)
      .bind(ownerKey).run();
  }
}

/** Resolve caller to a credit owner: signed-in user, else guest device. */
async function resolveOwner(request, env, now, deviceHint) {
  const userId = await sessionUserId(request, env, now);
  if (userId) return { ownerKey: "user:" + userId, userId };
  const device = deviceHint || request.headers.get("x-device-id") || "";
  if (typeof device === "string" && UUID_RE.test(device.trim())) {
    return { ownerKey: "device:" + (await deviceHash(env, device.trim())), userId: null };
  }
  return null;
}

/** Create the credit account with the one free generation, once. */
async function ensureCreditAccount(env, ownerKey, now) {
  await ensureDecorTables(env);
  const inserted = await env.DB.prepare(
    `INSERT OR IGNORE INTO credit_accounts
       (owner_key, balance, held, free_granted, created_at, updated_at)
     VALUES (?, 1, 0, 1, ?, ?)`
  ).bind(ownerKey, now, now).run();
  if (inserted && inserted.meta && inserted.meta.changes === 1) {
    await env.DB.prepare(
      `INSERT OR IGNORE INTO credit_ledger
         (id, owner_key, delta, reason, ref_id, created_at)
       VALUES (?, ?, 1, 'free_generation', ?, ?)`
    ).bind(crypto.randomUUID(), ownerKey, "free:" + ownerKey, now).run();
  }
  return creditState(env, ownerKey, now);
}

async function creditState(env, ownerKey, now) {
  const row = await env.DB.prepare(
    "SELECT balance, held, premium_until FROM credit_accounts WHERE owner_key = ?"
  ).bind(ownerKey).first();
  if (!row) return { balance: 0, available: 0, premium: false, premiumUntil: null };
  const premiumUntil = row.premium_until || null;
  return {
    balance: row.balance,
    available: Math.max(0, row.balance - row.held),
    premium: Boolean(premiumUntil && premiumUntil > now),
    premiumUntil: premiumUntil ? new Date(premiumUntil).toISOString() : null,
  };
}

/** On sign-in, move a guest device's credits into the account (the free
 *  credit is not doubled when both sides already received one). */
async function mergeDeviceCredits(env, userId, device, now) {
  if (typeof device !== "string" || !UUID_RE.test(device)) return;
  await ensureDecorTables(env);
  const deviceKey = "device:" + (await deviceHash(env, device));
  const userKey = "user:" + userId;
  await ensureCreditAccount(env, userKey, now);
  const guest = await env.DB.prepare(
    "SELECT balance, held, free_granted, merged_into FROM credit_accounts WHERE owner_key = ?"
  ).bind(deviceKey).first();
  if (!guest || guest.merged_into) return;
  const user = await env.DB.prepare(
    "SELECT free_granted FROM credit_accounts WHERE owner_key = ?"
  ).bind(userKey).first();
  let transfer = Math.max(0, guest.balance - guest.held);
  if (guest.free_granted && user && user.free_granted) {
    transfer = Math.max(0, transfer - 1);
  }
  if (transfer > 0) {
    await env.DB.prepare(
      "UPDATE credit_accounts SET balance = balance + ?, updated_at = ? WHERE owner_key = ?"
    ).bind(transfer, now, userKey).run();
    await env.DB.prepare(
      `INSERT OR IGNORE INTO credit_ledger
         (id, owner_key, delta, reason, ref_id, created_at)
       VALUES (?, ?, ?, 'guest_merge', ?, ?)`
    ).bind(crypto.randomUUID(), userKey, transfer, "merge:" + deviceKey, now).run();
  }
  await env.DB.prepare(
    "UPDATE credit_accounts SET balance = 0, merged_into = ?, updated_at = ? WHERE owner_key = ?"
  ).bind(userKey, now, deviceKey).run();
}

async function handleCredits(request, env, now) {
  if (!dbReady(env)) return error("credits_unavailable", 503);
  const owner = await resolveOwner(request, env, now);
  if (!owner) return error("device_required", 400);
  const state = await ensureCreditAccount(env, owner.ownerKey, now);
  return json({ ok: true, costPerGeneration: GENERATION_COST, ...state });
}

const STYLE_GUIDANCE = {
  Majlis: "a traditional Gulf majlis: low perimeter seating along the walls, layered cushions, ornate rug, brass lanterns and warm hospitality styling",
  Arabic: "Arabic interior design: arched niches, carved wood screens (mashrabiya), geometric tilework, brass and warm sand tones",
  Moroccan: "Moroccan design: zellige tile, carved plaster arches, lanterns, deep jewel tones and patterned textiles",
  Andalusian: "Andalusian design: whitewashed walls, horseshoe arches, glazed tiles, carved wood and courtyard greenery",
};
const EXTERIOR_TYPES = new Set(["House exterior", "Garden", "Balcony & terrace", "Outdoor space"]);

export function buildPrompt(p) {
  const styleText = STYLE_GUIDANCE[p.style] || `a ${p.style} design style`;
  const exterior = EXTERIOR_TYPES.has(p.roomType);
  const staging = p.mode === "staging";
  const lead = staging
    ? `Virtually stage this empty ${p.roomType.toLowerCase()} photograph: furnish it completely in ${styleText} so it looks lived-in and ready to list.`
    : `Redesign this ${p.roomType.toLowerCase()} photograph in ${styleText}.`;
  const parts = [
    lead,
    `Color palette: ${p.palette.toLowerCase()}. Lighting: ${p.lighting.toLowerCase()}.`,
    `${exterior ? "Furniture and planting" : "Furniture"}: ${p.furniture.toLowerCase()}. Styling: ${p.decorLevel.toLowerCase()}. Mood: ${p.mood.toLowerCase()}.`,
    `Change level: ${p.intensity.toLowerCase()}.`,
    exterior
      ? "Preserve the structure exactly: same building, walls, openings, plot boundaries, dimensions and camera perspective. Only change finishes, furniture, planting, lighting and decoration."
      : staging
        ? "Preserve the room's structure exactly: same walls, windows, doors, ceiling, floor, dimensions and camera perspective. Add furniture, rugs, lighting and decoration at believable scale; do not move or resize openings."
        : "Preserve the room's structure exactly: same walls, windows, doors, ceiling, floor layout, dimensions and camera perspective. Only replace furniture, materials, colors, lighting fixtures and decoration.",
    `Photorealistic ${exterior ? "exterior" : "interior"} photograph, believable proportions, no people, no text, no watermark.`,
  ];
  if (p.userText) parts.push(`Owner's request: ${p.userText}`);
  return parts.join(" ");
}

// ------------------------------------------------------------- shop -----
// "Shop this look": country-routed affiliate products. Feeds plug in via
// the SHOP_FEEDS_JSON env var once affiliate programs approve us, e.g.
// {"SA":{"currency":"SAR","items":[{"id":"..","title":"..","price":499,
//   "store":"Noon","imageURL":"https://..","linkURL":"https://..",
//   "category":"Sofa","roomTypes":["Living room"],"styles":["Majlis"]}]}}
// Until a country has a feed the endpoint honestly reports available:false
// with no items — prices and links are never invented.
export const SHOP_DISCLOSURE =
  "Similar items, not the exact pieces pictured. We may earn a commission if you buy through these links, at no extra cost to you.";

function validHttpsUrl(value) {
  try {
    const u = new URL(String(value || ""));
    return u.protocol === "https:" ? u.toString() : null;
  } catch { return null; }
}

export function normalizeShopItem(raw, fallbackCurrency) {
  if (!raw || typeof raw !== "object") return null;
  const title = cleanString(raw.title, 140);
  const store = cleanString(raw.store, 60);
  const price = Number(raw.price);
  const imageURL = validHttpsUrl(raw.imageURL);
  const linkURL = validHttpsUrl(raw.linkURL);
  if (!title || !store || !Number.isFinite(price) || price <= 0 || !imageURL || !linkURL)
    return null;
  return {
    id: cleanString(raw.id, 80) || linkURL,
    title,
    price: Math.round(price * 100) / 100,
    currency: cleanString(raw.currency, 3).toUpperCase() ||
      cleanString(fallbackCurrency, 3).toUpperCase() || "USD",
    store,
    imageURL,
    linkURL,
    category: cleanString(raw.category, 60) || null,
    roomTypes: Array.isArray(raw.roomTypes) ? raw.roomTypes.map(String) : [],
    styles: Array.isArray(raw.styles) ? raw.styles.map(String) : [],
  };
}

export function shopForCountry(env, country, roomType, style) {
  const code = cleanString(country, 2).toUpperCase();
  let feeds = {};
  try { feeds = JSON.parse(env.SHOP_FEEDS_JSON || "{}") || {}; } catch { feeds = {}; }
  const feed = code && feeds[code];
  if (!feed || !Array.isArray(feed.items)) {
    return { ok: true, available: false, country: code || null, currency: null,
             items: [], total: null, disclosure: SHOP_DISCLOSURE,
             reason: "no_feed_for_country" };
  }
  let items = feed.items
    .map((raw) => normalizeShopItem(raw, feed.currency))
    .filter(Boolean);
  // Prefer items tagged for this room/style; untagged items always qualify.
  const tagged = items.filter((i) =>
    (!i.roomTypes.length || i.roomTypes.includes(roomType)) &&
    (!i.styles.length || i.styles.includes(style)));
  if (tagged.length) items = tagged;
  items = items.slice(0, 12).map(({ roomTypes, styles, ...item }) => item);
  const currency = items.length ? items[0].currency : (feed.currency || null);
  const total = items.length
    ? Math.round(items.reduce((sum, i) => sum + i.price, 0) * 100) / 100
    : null;
  return { ok: true, available: items.length > 0, country: code, currency,
           items, total, disclosure: SHOP_DISCLOSURE,
           reason: items.length ? null : "feed_empty" };
}

async function handleShop(request, env, url) {
  const country = url.searchParams.get("country") ||
    request.headers.get("cf-ipcountry") ||
    (request.cf && request.cf.country) || "";
  const roomType = pickEnum(url.searchParams.get("roomType"), ROOM_TYPES, "Living room");
  const style = pickEnum(url.searchParams.get("style"), STYLES, "Modern");
  return json(shopForCountry(env, country, roomType, style));
}

function pickEnum(value, list, fallback) {
  return typeof value === "string" && list.includes(value) ? value : fallback;
}

async function runImageEdit(env, mime, imageBytes, prompt, width, height) {
  const form = new FormData();
  form.append("input_image_0", new Blob([imageBytes], { type: mime }), "room.jpg");
  form.append("prompt", prompt);
  form.append("width", String(width));
  form.append("height", String(height));
  const serialized = new Response(form);
  const result = await env.AI.run(MODEL, {
    multipart: {
      body: serialized.body,
      contentType: serialized.headers.get("content-type"),
    },
  });
  // Workers AI image models return a stream; accept the other shapes
  // defensively so a platform change fails loudly, not silently.
  if (result && typeof result.getReader === "function") {
    const reader = result.getReader();
    const chunks = [];
    let total = 0;
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      chunks.push(value);
      total += value.length;
    }
    const out = new Uint8Array(total);
    let offset = 0;
    for (const chunk of chunks) { out.set(chunk, offset); offset += chunk.length; }
    return out;
  }
  if (result instanceof ArrayBuffer) return new Uint8Array(result);
  if (result instanceof Uint8Array) return result;
  const b64 = result && (result.image || (result.result && result.result.image));
  if (typeof b64 === "string" && b64) {
    const binary = atob(b64.replace(/^data:[^;]+;base64,/, ""));
    return Uint8Array.from(binary, (c) => c.charCodeAt(0));
  }
  throw new Error("unexpected_ai_response");
}

async function handleGenerate(request, env, ctx, now) {
  const { body, invalid, tooLarge } =
    await readJsonBody(request, MAX_GENERATE_BODY_BYTES);
  if (tooLarge) return error("payload_too_large", 413);
  if (invalid) return error("bad_input", 400);
  if (!dbReady(env)) return error("generation_unavailable", 503);
  if (!env.AI || typeof env.AI.run !== "function")
    return error("generation_unavailable", 503);

  const owner = await resolveOwner(request, env, now, body.device);
  if (!owner) return error("device_required", 400);

  const idempotencyKey = cleanString(body.idempotencyKey, 80);
  if (!/^[A-Za-z0-9\-_]{8,80}$/.test(idempotencyKey))
    return error("bad_input", 400);

  let b64 = typeof body.image_base64 === "string" ? body.image_base64 : "";
  b64 = b64.trim().replace(/^data:[^;]+;base64,/, "").replace(/\s/g, "");
  if (!/^[A-Za-z0-9+/]+={0,2}$/.test(b64) || b64.length < 100)
    return error("bad_input", 400);
  let imageBytes;
  try {
    const binary = atob(b64);
    imageBytes = Uint8Array.from(binary, (c) => c.charCodeAt(0));
  } catch { return error("bad_input", 400); }
  const mime = sniffMime(imageBytes);
  if (!mime || mime === "image/gif") return error("bad_input", 400);

  const prefs = {
    roomType: pickEnum(body.roomType, ROOM_TYPES, "Living room"),
    style: pickEnum(body.style, STYLES, "Modern"),
    palette: pickEnum(body.palette, PALETTES, PALETTES[0]),
    lighting: pickEnum(body.lighting, LIGHTING, LIGHTING[0]),
    furniture: pickEnum(body.furniture, FURNITURE, FURNITURE[0]),
    decorLevel: pickEnum(body.decorLevel, DECOR_LEVELS, DECOR_LEVELS[1]),
    mood: pickEnum(body.mood, MOODS, MOODS[1]),
    intensity: pickEnum(body.intensity, INTENSITIES, INTENSITIES[1]),
    mode: pickEnum(body.mode, DESIGN_MODES, "redesign"),
    userText: cleanString(body.userText, 300),
  };
  const width = Math.min(1024, Math.max(256, Math.round(Number(body.width) || 1024)));
  const height = Math.min(1024, Math.max(256, Math.round(Number(body.height) || 1024)));
  const prompt = buildPrompt(prefs);

  const limit = Number(env.GENERATE_RATE_LIMIT_PER_DAY) ||
    DEFAULT_GENERATE_RATE_LIMIT_PER_DAY;
  if (await rateLimited(request, env, ctx, { limit, bucket: "generate" }))
    return error("rate_limited", 429);

  await ensureCreditAccount(env, owner.ownerKey, now);

  // Idempotency: a completed key never charges or generates twice.
  const existing = await env.DB.prepare(
    "SELECT owner_key, status FROM generations WHERE id = ?"
  ).bind(idempotencyKey).first();
  if (existing) {
    if (existing.owner_key !== owner.ownerKey) return error("bad_input", 400);
    if (existing.status === "completed")
      return error("already_completed", 409);
    if (existing.status === "pending")
      return error("generation_in_progress", 409);
    // failed rows may be retried with the same key
    await env.DB.prepare("DELETE FROM generations WHERE id = ?")
      .bind(idempotencyKey).run();
  }

  // Hold one credit; it is only deducted on success.
  const hold = await env.DB.prepare(
    `UPDATE credit_accounts SET held = held + 1, updated_at = ?
     WHERE owner_key = ? AND balance - held >= 1`
  ).bind(now, owner.ownerKey).run();
  if (!hold || !hold.meta || hold.meta.changes !== 1) {
    const state = await creditState(env, owner.ownerKey, now);
    return json({ error: "insufficient_credits", ...state }, 402);
  }

  try {
    await env.DB.prepare(
      `INSERT INTO generations
         (id, owner_key, room_type, style, prompt, status, created_at)
       VALUES (?, ?, ?, ?, ?, 'pending', ?)`
    ).bind(idempotencyKey, owner.ownerKey, prefs.roomType, prefs.style,
           prompt, now).run();
  } catch {
    await releaseHold(env, owner.ownerKey, now);
    return error("generation_in_progress", 409);
  }

  let output;
  try {
    output = await runImageEdit(env, mime, imageBytes, prompt, width, height);
    if (!output || output.length < 100 || !sniffMime(output))
      throw new Error("empty_ai_output");
  } catch (err) {
    await releaseHold(env, owner.ownerKey, now);
    await env.DB.prepare(
      "UPDATE generations SET status = 'failed', error = ? WHERE id = ?"
    ).bind(String((err && err.message) || err).slice(0, 200), idempotencyKey).run()
      .catch(() => {});
    const msg = String((err && err.message) || err);
    if (/neuron|quota|3036|rate|429|capacity/i.test(msg))
      return error("ai_capacity", 429);
    return error("ai_failure", 502);
  }

  // Success: convert the hold into a deduction, exactly once.
  const charged = await env.DB.prepare(
    `UPDATE credit_accounts
     SET balance = balance - 1, held = held - 1, updated_at = ?
     WHERE owner_key = ? AND held >= 1 AND balance >= 1`
  ).bind(Date.now(), owner.ownerKey).run();
  if (charged && charged.meta && charged.meta.changes === 1) {
    await env.DB.prepare(
      `INSERT OR IGNORE INTO credit_ledger
         (id, owner_key, delta, reason, ref_id, created_at)
       VALUES (?, ?, -1, 'generation', ?, ?)`
    ).bind(crypto.randomUUID(), owner.ownerKey,
           "generation:" + idempotencyKey, Date.now()).run();
  }
  await env.DB.prepare(
    `UPDATE generations
     SET status = 'completed', credits_charged = 1, completed_at = ?
     WHERE id = ?`
  ).bind(Date.now(), idempotencyKey).run();

  const state = await creditState(env, owner.ownerKey, Date.now());
  return json({
    ok: true,
    generationId: idempotencyKey,
    image_base64: bytesToBase64(output),
    mime: sniffMime(output),
    model: MODEL,
    ...state,
  });
}

async function releaseHold(env, ownerKey, now) {
  await env.DB.prepare(
    "UPDATE credit_accounts SET held = MAX(held - 1, 0), updated_at = ? WHERE owner_key = ?"
  ).bind(now, ownerKey).run().catch(() => {});
}

async function handleHistory(request, env, now) {
  if (!dbReady(env)) return error("history_unavailable", 503);
  const owner = await resolveOwner(request, env, now);
  if (!owner) return error("device_required", 400);
  await ensureDecorTables(env);
  const rows = await env.DB.prepare(
    `SELECT id, room_type, style, status, credits_charged, created_at, completed_at
     FROM generations WHERE owner_key = ?
     ORDER BY created_at DESC LIMIT 100`
  ).bind(owner.ownerKey).all();
  return json({ ok: true, generations: (rows && rows.results) || [] });
}

// Product catalogue: server-side source of truth for credit grants.
// NOTE: grants trust the client's StoreKit-verified transaction id.
// Full server verification needs App Store Server API credentials
// (see README) — idempotency here stops replay of the same id.
export const PRODUCTS = {
  "com.abdulrahman.airoommakeover.premium.monthly": { credits: 50, premiumDays: 32 },
  "com.abdulrahman.airoommakeover.premium.yearly": { credits: 50, premiumDays: 370 },
  "com.abdulrahman.airoommakeover.credits.20": { credits: 20 },
  "com.abdulrahman.airoommakeover.credits.100": { credits: 100 },
  "com.abdulrahman.airoommakeover.support.small": { credits: 0 },
  "com.abdulrahman.airoommakeover.support.medium": { credits: 0 },
  "com.abdulrahman.airoommakeover.support.big": { credits: 0 },
};

async function handlePurchase(request, env, now) {
  const { body, response } = await readAuthBody(request);
  if (response) return response;
  if (!dbReady(env)) return error("credits_unavailable", 503);
  const owner = await resolveOwner(request, env, now, body.device);
  if (!owner) return error("device_required", 400);
  const productId = cleanString(body.productId, 120);
  const transactionId = cleanString(body.transactionId, 120);
  const product = PRODUCTS[productId];
  if (!product || !/^[A-Za-z0-9\-_]{4,120}$/.test(transactionId))
    return error("bad_input", 400);

  await ensureCreditAccount(env, owner.ownerKey, now);
  const inserted = await env.DB.prepare(
    `INSERT OR IGNORE INTO purchases_processed
       (transaction_id, owner_key, product_id, credits_granted, created_at)
     VALUES (?, ?, ?, ?, ?)`
  ).bind(transactionId, owner.ownerKey, productId, product.credits, now).run();
  const isNew = Boolean(inserted && inserted.meta && inserted.meta.changes === 1);
  if (isNew && product.credits > 0) {
    await env.DB.prepare(
      "UPDATE credit_accounts SET balance = balance + ?, updated_at = ? WHERE owner_key = ?"
    ).bind(product.credits, now, owner.ownerKey).run();
    await env.DB.prepare(
      `INSERT OR IGNORE INTO credit_ledger
         (id, owner_key, delta, reason, ref_id, created_at)
       VALUES (?, ?, ?, 'purchase', ?, ?)`
    ).bind(crypto.randomUUID(), owner.ownerKey, product.credits,
           "purchase:" + transactionId, now).run();
  }
  if (isNew && product.premiumDays) {
    const until = now + product.premiumDays * DAY_MS;
    await env.DB.prepare(
      `UPDATE credit_accounts
       SET premium_until = MAX(COALESCE(premium_until, 0), ?), updated_at = ?
       WHERE owner_key = ?`
    ).bind(until, now, owner.ownerKey).run();
  }
  const state = await creditState(env, owner.ownerKey, now);
  return json({ ok: true, granted: isNew ? product.credits : 0, duplicate: !isNew, ...state });
}

async function handleRewarded(request, env, now) {
  const { body, response } = await readAuthBody(request);
  if (response) return response;
  if (!dbReady(env)) return error("credits_unavailable", 503);
  const owner = await resolveOwner(request, env, now, body.device);
  if (!owner) return error("device_required", 400);
  await ensureCreditAccount(env, owner.ownerKey, now);
  const state0 = await creditState(env, owner.ownerKey, now);
  if (state0.premium) return error("premium_no_rewarded", 400);
  const cap = Number(env.REWARDED_PER_DAY) || 2;
  const day = new Date(now).toISOString().slice(0, 10);
  const claim = await env.DB.prepare(
    `INSERT INTO rewarded_claims (owner_key, day, count) VALUES (?, ?, 1)
     ON CONFLICT(owner_key, day) DO UPDATE SET count = count + 1
     WHERE rewarded_claims.count < ?`
  ).bind(owner.ownerKey, day, cap).run();
  if (!claim || !claim.meta || claim.meta.changes !== 1)
    return error("rewarded_cap_reached", 429);
  await env.DB.prepare(
    "UPDATE credit_accounts SET balance = balance + 1, updated_at = ? WHERE owner_key = ?"
  ).bind(now, owner.ownerKey).run();
  await env.DB.prepare(
    `INSERT INTO credit_ledger (id, owner_key, delta, reason, ref_id, created_at)
     VALUES (?, ?, 1, 'rewarded_ad', ?, ?)`
  ).bind(crypto.randomUUID(), owner.ownerKey,
         `rewarded:${owner.ownerKey}:${day}:${crypto.randomUUID()}`, now).run();
  const state = await creditState(env, owner.ownerKey, now);
  return json({ ok: true, granted: 1, ...state });
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    const path = url.pathname.replace(/\/+$/, "") || "/";
    const now = Date.now();
    const method = request.method;
    try {
      if (method === "OPTIONS") {
        return new Response(null, {
          status: 204,
          headers: {
            "access-control-allow-origin": "*",
            "access-control-allow-methods": "GET, POST, PUT, DELETE, OPTIONS",
            "access-control-allow-headers": "content-type, authorization, x-device-id",
            "access-control-max-age": "86400",
          },
        });
      }
      const routes = {
        "/health": { GET: () => json({ ok: true, service: "ai-room-makeover-api", ai_model: MODEL }) },
        "/credits": { GET: () => handleCredits(request, env, now) },
        "/credits/purchase": { POST: () => handlePurchase(request, env, now) },
        "/credits/rewarded": { POST: () => handleRewarded(request, env, now) },
        "/generate": { POST: () => handleGenerate(request, env, ctx, now) },
        "/history": { GET: () => handleHistory(request, env, now) },
        "/shop": { GET: () => handleShop(request, env, url) },
        "/auth/email/register": { POST: () => handleEmailRegister(request, env, ctx, now) },
        "/auth/email/login": { POST: () => handleEmailLogin(request, env, ctx, now) },
        "/auth/email/forgot": { POST: () => error("password_reset_unavailable", 501) },
        "/auth/apple": { POST: () => handleAuthApple(request, env, ctx, now) },
        "/auth/google": { POST: () => handleAuthGoogle(request, env, ctx, now) },
        "/auth/logout": { POST: () => handleAuthLogout(request, env) },
        "/auth/link-device": { POST: () => handleLinkDevice(request, env, now) },
        "/auth/me": {
          GET: () => handleAuthMe(request, env, now),
          DELETE: () => handleDeleteAccount(request, env, ctx, now),
        },
        "/auth/account": { DELETE: () => handleDeleteAccount(request, env, ctx, now) },
        "/auth/delete": { POST: () => handleDeleteAccount(request, env, ctx, now) },
      };
      const route = routes[path];
      if (!route) return error("not_found", 404);
      const handler = route[method];
      if (!handler) return error("method_not_allowed", 405);
      return await handler();
    } catch (err) {
      console.error("worker error", err && err.stack ? err.stack : err);
      return error("internal", 500);
    }
  },
};
