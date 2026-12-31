# AI Room Makeover

Native SwiftUI iOS app (iPhone + iPad, iOS 17+): upload a room photo,
pick room type + style + preferences, get an AI redesign that keeps
the room's structure. Bundle `com.abdulrahman.airoommakeover`.

Project folder kept as `decor-ai/` (app was renamed from Decor AI —
name taken). Target/scheme: `AIRoomMakeover`.

## What is real

- **AI generation** — Cloudflare Workers AI
  `@cf/black-forest-labs/flux-2-klein-4b` image edit via the backend
  Worker. Input resized below 512px (model limit), output up to
  1024px. Verified live twice (Scandinavian + Luxury test rooms,
  ~5–8s, layout preserved): `store/live-test-*.jpg`.
- **Backend deployed** — `https://ai-room-makeover-api.abdulrahman-apps.workers.dev`
  (Worker `ai-room-makeover-api` + D1 `ai-room-makeover`
  `6fa5bb9c-c274-4c39-89b3-eb6008840621`). Accounts
  (Apple/Google/email + guest device), credits, generation history
  metadata. Photos are never stored server-side.
- **Credits** — 1 free generation per guest device/account, held
  during generation and deducted only on success, idempotent by
  generation key and by App Store transaction id. Guest credits
  merge into the account on sign-in (free credit not doubled).
  Rewarded-ad credit capped at 2/day server-side.
- **App** — 5 tabs (Home, Explore, My Designs, Premium, Profile),
  13 space types (incl. house exterior, garden, balcony), 19 styles
  (incl. Majlis, Arabic, Moroccan, Andalusian), redesign + virtual
  staging modes, watermark on free exports (removed by Premium),
  before/after share card, and "Shop this look" (below), palette/lighting/furniture/decor/mood/
  intensity + free text, photo picker + camera, before/after slider,
  save to Photos/share, local library with rename/delete, StoreKit 2
  (Premium $5.99/mo · $39.99/yr with 50 credits/mo, 20 credits
  $2.99, 100 credits $9.99, support $5.99/$9.99/$15.99), restore,
  Appodeal banner (free only, Home/Explore, never during generation)
  + rewarded, Help/FAQ, delete account, flat arch-and-sofa icon.
- **Shop this look** — `GET /shop?country=&roomType=&style=` on the
  backend, country-routed (app sends its region; Cloudflare country
  header is the fallback). Feeds plug in via the `SHOP_FEEDS_JSON`
  Worker var once affiliate programs approve (Noon/Admitad SA+EG,
  Awin UK/EU, CJ US/CA — see `affiliate-research.md`): per-country
  `{currency, items[{id,title,price,store,imageURL,linkURL,category,
  roomTypes,styles}]}`. Items are validated (https links, real price),
  filtered by room/style tags, totalled for the "estimated total"
  line, and shown with the commission disclosure. No feed for a
  country = honest "coming soon in your country", never fake
  prices/links. **Backend must be redeployed for /shop + staging +
  new types/styles to go live.**
- **Arabic in-app (next version only — NOT in in-review build 113)** —
  `AIRoomMakeover/Localization.swift`: in-code EN/AR table (276 keys:
  UI, errors, FAQ, 13 room types, 19 styles + summaries, 28 preference
  options), default follows iPhone/per-app language
  (`Locale.preferredLanguages`, Arabic → Arabic + RTL first launch),
  manual System/English/العربية override in Profile. Canonical
  room/style/option values stay English in state/storage/backend;
  only display is localized. `ar` in knownRegions +
  CFBundleLocalizations [en, ar]. Static-verified only (key/placeholder
  parity, plist/JSON, brace balance); compile happens in CI on the
  next build. Shop feed item titles/disclosure still come from the
  backend in its language.
- **Tests** — backend `node --test` 13/13 (free credit, deduct-on-
  success, failure-no-charge, idempotency, purchase grants, rewarded
  cap, email flow + guest merge) against real SQL via node:sqlite.
  Swift files parse-checked (tree-sitter); no Xcode here, so first
  compile happens in CI.

## AI cost / cap (important)

Workers AI free allocation is **10,000 neurons/day shared across the
whole Cloudflare account** (Grand Vault identification uses the same
pool). One 1024px edit ≈ 5.37 (input tile) + 4 × 26.05 (output
tiles) ≈ **110 neurons**, so roughly **~91 edits/day free** if
nothing else runs. Past the cap, generation returns `ai_capacity`
and no credit is deducted. Workers Paid ($5/mo) makes extra edits
~$0.0012 each. A Premium user burning 50 credits costs ~$0.06 in AI
at paid rates — margins are fine; the free cap is the launch limit.

## Placeholders / blockers (main agent account steps)

1. **GitHub repo + secrets + signing** — not created. Workflow ready
   at `.github/workflows/testflight.yml` (macos-15-intel, manual,
   build 100+run, manual signing app target only). Needs repo,
   shared stamp secrets, provisioning profile for
   `com.abdulrahman.airoommakeover`, ASC app record + Internal Auto
   TestFlight group. Name "AI Room Makeover" availability in ASC
   still to confirm at record creation.
2. **ASC products** — create exactly: subscription group "AI Room
   Makeover Premium" with `…premium.monthly` $5.99 and
   `…premium.yearly` $39.99; consumables `…credits.20` $2.99,
   `…credits.100` $9.99; support consumables `…support.small`
   $5.99, `…support.medium` $9.99, `…support.big` $15.99
   (full IDs in `AIRoomMakeover/AppConfig.swift`). Terms + Privacy
   links must go in the store description (automated rejection
   otherwise — learned from Daily Light).
3. **Google OAuth** — create iOS client for the bundle, then set
   `AppConfig.googleIOSClientID`, Info.plist `GIDClientID` +
   reversed-ID URL scheme, and backend `GOOGLE_CLIENT_IDS` var
   (currently TODO; Google button reports not set up until then).
   Apple + email sign-in work without it.
4. **Appodeal app** — create app, set `AppConfig.appodealAppKey`
   (currently TODO; no ads/ATT prompt until then), enable banner +
   rewarded.
5. **Legal pages** — drafts in `pages/` (support/privacy/terms,
   squidsaifsupport@gmail.com). Publish to
   `deathcreationmachine.github.io/ai-room-makeover/` before
   submission; app already links those URLs.
6. **Email verification / password reset** — no email service on
   the backend; reset honestly tells users to email support.
   Add a mail provider before marketing email accounts heavily.
7. **Purchase verification** — backend grants credits from the
   client's StoreKit-verified transaction id, idempotent against
   replay. Full server-side verification needs App Store Server API
   credentials; add before scale (fraud risk is forged transaction
   ids from a modified client).
8. **Old Decor AI backend** — Worker `decor-ai-api` + D1 `decor-ai`
   still exist from the pre-rename deploy (test data only). Delete
   when convenient; nothing points at them.
9. **Explore imagery** — real bundled before/after example
   (same room, Scandinavian + Luxury live-model outputs) with
   drag slider + try-style CTA; style cards remain labelled
   material previews. Next-version only, not in review build 113.
   Paywall shows benefit checklist, yearly monthly-equivalent +
   savings and per-design pack prices from live StoreKit prices
   only (hidden until products load).

## Layout

- `AIRoomMakeover/` — SwiftUI app (13 Swift files)
- `backend/` — Worker + D1 (`src/index.js`, `migrations/`, `test/`)
- `pages/` — support/privacy/terms drafts
- `store/` — listing draft + live-test evidence images
- `.github/workflows/testflight.yml` — manual TestFlight build
