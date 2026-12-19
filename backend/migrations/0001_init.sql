-- AI Room Makeover schema (also created lazily by the Worker; safe to re-run).

CREATE TABLE IF NOT EXISTS users (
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
   );

CREATE UNIQUE INDEX IF NOT EXISTS idx_users_email
     ON users (email) WHERE email IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS idx_users_apple_sub
     ON users (apple_sub) WHERE apple_sub IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS idx_users_google_sub
     ON users (google_sub) WHERE google_sub IS NOT NULL;

CREATE TABLE IF NOT EXISTS sessions (
     token_hash TEXT PRIMARY KEY,
     user_id TEXT NOT NULL,
     device_hash TEXT,
     created_at INTEGER NOT NULL,
     expires_at INTEGER NOT NULL,
     last_seen INTEGER NOT NULL
   );

CREATE INDEX IF NOT EXISTS idx_sessions_user ON sessions (user_id);

CREATE TABLE IF NOT EXISTS user_devices (
     device_hash TEXT PRIMARY KEY,
     user_id TEXT NOT NULL,
     linked_at INTEGER NOT NULL
   );

CREATE INDEX IF NOT EXISTS idx_user_devices_user ON user_devices (user_id);

CREATE TABLE IF NOT EXISTS garage_backups (
     user_id TEXT PRIMARY KEY,
     garage_json TEXT NOT NULL,
     alias TEXT,
     garage_value REAL NOT NULL DEFAULT 0,
     scan_count INTEGER NOT NULL DEFAULT 0,
     updated_at INTEGER NOT NULL
   );

CREATE TABLE IF NOT EXISTS credit_accounts (
     owner_key TEXT PRIMARY KEY,
     balance INTEGER NOT NULL DEFAULT 0,
     held INTEGER NOT NULL DEFAULT 0,
     free_granted INTEGER NOT NULL DEFAULT 0,
     premium_until INTEGER,
     merged_into TEXT,
     created_at INTEGER NOT NULL,
     updated_at INTEGER NOT NULL
   );

CREATE TABLE IF NOT EXISTS credit_ledger (
     id TEXT PRIMARY KEY,
     owner_key TEXT NOT NULL,
     delta INTEGER NOT NULL,
     reason TEXT NOT NULL,
     ref_id TEXT UNIQUE,
     created_at INTEGER NOT NULL
   );

CREATE INDEX IF NOT EXISTS idx_ledger_owner ON credit_ledger (owner_key);

CREATE TABLE IF NOT EXISTS generations (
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
   );

CREATE INDEX IF NOT EXISTS idx_generations_owner
     ON generations (owner_key, created_at);

CREATE TABLE IF NOT EXISTS purchases_processed (
     transaction_id TEXT PRIMARY KEY,
     owner_key TEXT NOT NULL,
     product_id TEXT NOT NULL,
     credits_granted INTEGER NOT NULL DEFAULT 0,
     created_at INTEGER NOT NULL
   );

CREATE TABLE IF NOT EXISTS rewarded_claims (
     owner_key TEXT NOT NULL,
     day TEXT NOT NULL,
     count INTEGER NOT NULL DEFAULT 0,
     PRIMARY KEY (owner_key, day)
   );
