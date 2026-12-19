# ai-room-makeover-api

Cloudflare Worker + D1 + Workers AI. Deployed:
`https://ai-room-makeover-api.abdulrahman-apps.workers.dev`
D1 `ai-room-makeover` (`6fa5bb9c-c274-4c39-89b3-eb6008840621`).
Tables are created lazily; `migrations/0001_init.sql` is the same
schema for reference.

## Routes

- `GET /health`
- `GET /credits` — bearer token or `X-Device-Id` (guest). Creates
  the account with 1 free credit on first call.
- `POST /generate` — `{device, idempotencyKey, image_base64,
  roomType, style, palette, lighting, furniture, decorLevel, mood,
  intensity, userText, width, height}`. Holds 1 credit, runs FLUX.2
  klein 4B (`input_image_0` multipart, input <512px), deducts only
  on success. Errors: `402 insufficient_credits`,
  `409 already_completed|generation_in_progress`,
  `429 rate_limited|ai_capacity`, `502 ai_failure` (no charge).
- `GET /history` — generation metadata only, no photos.
- `POST /credits/purchase` — `{device, productId, transactionId}`,
  idempotent grant (see PRODUCTS in `src/index.js`).
- `POST /credits/rewarded` — +1 credit, cap `REWARDED_PER_DAY` (2).
- `POST /auth/apple|google|email/register|email/login|logout`,
  `GET|DELETE /auth/me`, `POST /auth/email/forgot` (501 until a
  mail provider exists).

## Cost

~110 neurons per 1024px edit; 10,000 free neurons/day shared across
the account ≈ ~91 edits/day. See project README.

## Deploy

`npx wrangler deploy` (needs wrangler auth), or via the Cloudflare
connector as originally deployed. Set `GOOGLE_CLIENT_IDS` var when
the Google iOS client exists. Optional `DEVICE_SALT` secret before
launch only.
