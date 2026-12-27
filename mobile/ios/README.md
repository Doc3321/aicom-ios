# AICOM for iPhone

A native SwiftUI client for the AICOM API: sign in, request access, your stores, create a store by chat, follow research
and builds, approve products and storefronts, preview the store, products, orders, approvals, notifications and settings.
It calls only endpoints that exist in `backend/src/Aicom.Api/Endpoints`, and it marks simulated features the way the
web app does.

**Proof of build.** This app was written without a Mac. Nobody has compiled the SwiftUI layer yet: the
[iOS workflow](../../.github/workflows/ios.yml) is what proves it builds, passes its UI tests and archives. Run it before
you trust anything else here. The shared logic (`Core/`) was compiled and tested on Linux, including against a real AICOM
backend (see "Tests").

## Layout

```
project.yml            XcodeGen spec (the Xcode project is generated on the runner, never committed)
Core/                  Swift package AicomCore: models, API client, rules and view models. No UI, so it builds on Linux too.
  Sources/AicomCore/   Models.swift, API.swift, Format.swift, Flow.swift, Approvals.swift, ViewModels.swift
  Tests/AicomCoreTests unit tests, view-model tests on a fake server, and a live contract test (opt-in)
Aicom/                 the SwiftUI app: App/, Design/Theme.swift, Features/*.swift, Assets.xcassets
  App/Fixtures.swift   real API answers captured from a local backend, for UI tests only (compiled in Debug only)
AicomUITests/          walks every screen on the simulator and attaches screenshots
scripts/               Xcode/SDK preflight, archive SDK check, CI certificate cleanup (same as jarvis-ios)
```

## Screens and the API they use

| Screen | Endpoints |
|---|---|
| Sign in, login token, request access | `POST /api/auth/login`, `POST /api/auth/login/token`, `POST /api/auth/register`, `GET /api/auth/me`, `POST /api/auth/logout` |
| Stores | `GET /api/stores`, `POST /api/stores` (an explicit tap, as on the web), `GET /api/ops/overview` (simulated-AI note) |
| Create a store by chat | `GET /api/stores/{id}/onboarding`, `POST /api/stores/{id}/messages`, `POST /api/stores/{id}/research`, `POST /api/stores/{id}/revise` |
| Job progress | `GET /api/stores/{id}/activity` (polled every 3 s while work runs), `GET /api/jobs`, `GET /api/jobs/{id}`, `POST /api/jobs/{id}/cancel`, `POST /api/jobs/{id}/retry`, `POST /api/stores/{id}/research/retry`, `POST /api/stores/{id}/build/retry` |
| Product approval and build | `GET /api/stores/{id}/recommendations`, `POST /api/stores/{id}/products/approve`, `POST /api/stores/{id}/build` |
| Storefront | `GET /api/stores/{id}/storefront`, `POST /api/stores/{id}/storefront/edit`, `POST /api/stores/{id}/storefront/approve`, `POST /api/stores/{id}/storefront/reopen`, `GET /api/stores/{id}/launch-readiness` |
| Store preview | the web app's owner-only page `/preview/{storeId}` in a web view; the app copies its session cookie into the web view |
| Products | `GET /api/stores/{id}/catalog/products`, `PUT /api/stores/{id}/catalog/products/{productId}/sold-out` |
| Orders | `GET /api/orders` (filters all / attention / unfulfilled / unpaid, cursor paging), `GET /api/orders/{id}`, `POST .../purchase/approve`, `.../refund`, `.../cancel`, `.../close`, `.../simulate/ship`, `.../simulate/deliver` |
| Approvals | built from `GET /api/stores`, `GET /api/orders?filter=attention`, `GET /api/stores/{id}/operator/messages` with `POST .../operator/actions/{id}/approve` and `/reject`, and for admins `GET /api/admin/users?status=Pending` with `/approve` and `/reject` |
| Inbox | `GET /api/notifications`, `POST /api/notifications/{id}/read` |
| Settings | `GET /api/ops/overview`, `GET /api/ops/capabilities`, `GET /api/settings/credentials`, `POST /api/ops/emergency-stop` |
| Session | the `aicom_session` cookie from sign-in, kept by the system cookie store (90 days with "remember me"); every write sends `X-AICOM-Request: 1`, the API's CSRF guard |

### Simulated features are marked

- Research on the simulated supplier: "Simulated" on each product and a note on the list (`source == "Simulated"`, `researchResult.simulated`).
- AI without a key: a note on Stores (`ops/overview.ai.simulated`) and on job details (provider `simulated`).
- Payments and supplier purchasing: notes on Orders and on each order (`simulatedPayment`, `isTest`, `purchase.simulated`). "Simulate shipment" and "Simulate delivery" say that nothing ships.
- Products from the simulated supplier: "(simulated)" next to the supplier and a note on the list.
- Settings shows the server's own capability matrix (`/api/ops/capabilities`): working, simulated or not available.
- Launch checks show "Not built yet" for payments, fulfilment, policies and domains, as the API reports them.

## API gaps

Things the app would need that the API doesn't have. The app does not fake any of them.

1. **No push notifications.** There's no endpoint to register an APNs device token and nothing on the server sends
   pushes. The inbox refreshes when the app opens or comes to the foreground.
2. **No in-app account deletion.** Accounts can be requested in the app, but only an admin can delete one
   (`DELETE /api/admin/users/{id}`). App Review requires apps that create accounts to offer deletion
   (guideline 5.1.1(v)). That's fine for TestFlight, but it blocks a public App Store release until there's a
   self-service delete endpoint.
3. **No single approvals inbox.** The Approvals tab makes one call per source, plus one Operator call per store with
   a storefront (capped at 10 stores). An endpoint like `GET /api/approvals` would replace that.
4. **Enums sent as numbers in two answers.** `POST /api/stores` and `GET /api/stores/{id}/onboarding` return
   `"status": 1`, and `GET /api/stores/{id}/launch-readiness` returns `"outcome": 0 | 1 | 2`, where every other
   endpoint sends names. The app reads both. **The web app is affected:** `web/src/components/workspace/activity-panel.tsx`
   compares `outcome === "Passed"`, so its launch checklist never shows a check as passed. Adding
   `[JsonConverter(typeof(JsonStringEnumConverter))]` to `LaunchCheckOutcome` and `StoreStatus` (or a global
   string-enum converter) fixes both.
5. **No "mark all read".** The app marks notifications one at a time.
6. **No native storefront rendering contract.** The preview is the web app's page in a web view. Rendering it natively
   would mean re-implementing the web storefront renderer.
7. Out of scope for the API today, and shown as such: real payments, real supplier purchasing, published policies,
   domains and publishing.

Kept on the web on purpose: connecting provider keys and integrations (the API asks for the password again), the
builder's theme, history and quality tools, marketing, growth, creative and analytics.

## Tests

| What | Where it ran | Result |
|---|---|---|
| Core unit and view-model tests (`swift test` in `Core/`: 39 tests, plus the live test, which skips itself without a server) | here, on Linux, Swift 6.2.3 | pass |
| Live contract test: the whole owner flow through the app's own client against a real AICOM API and worker (PostgreSQL, simulated AI and supplier): sign in, create a store by chat, research, approve products, build, preview, edit by chat, sold-out switch, approvals, approve storefront, a test order, all order filters, refund, notifications, jobs, settings, request access, sign out | here, against a local backend from this repository | pass |
| UI-test fixtures decoded through the view models | here, on Linux | pass |
| SwiftUI app build, UI tests with screenshots, unsigned Release archive | **only in the workflow** (needs Xcode) | not run yet |

Run the live contract test against a local or staging server, never production (it creates a store, a test order and an
account request):

```bash
cd mobile/ios/Core
AICOM_LIVE_URL=http://127.0.0.1:5080 AICOM_LIVE_EMAIL=owner@aicom.local AICOM_LIVE_PASSWORD=aicom-dev-password swift test
```

## Build

On a Mac: `brew install xcodegen && cd mobile/ios && xcodegen generate`, then open `Aicom.xcodeproj` (Xcode 27, iOS 18
or later). Running the app in Debug with the launch argument `-ui-fixtures` uses captured answers instead of a server.

### Workflow

Actions → **iOS** → Run workflow (manual only, never on pull requests, so secrets never reach forks).

- `core`: `swift test` on Linux.
- `ui`: generates the project, builds for the simulator, runs every UI test and uploads the screenshots as the
  `ios-screenshots` artifact.
- `archive`: unsigned Release archive, an iOS SDK check, and a check that Release contains no test fixtures.
- `testflight` (only with "Sign and upload to TestFlight" ticked): signs with the App Store Connect API key and uploads.

The jobs run on the `xcode-27` runner label, as in jarvis-ios. If that runner is set up per repository, give this
repository access to it too.

## What Ilay must add

**GitHub → Doc3321/Aicom → Settings → Secrets and variables → Actions → New repository secret.** These are only needed for
the `testflight` job. If they already exist in jarvis-ios for the same Apple account, the same values work here.

| Secret | Value |
|---|---|
| `ASC_KEY_ID` | Key ID of an App Store Connect API key (Users and Access → Integrations → App Store Connect API), role Admin so cloud signing can create the certificate and profile |
| `ASC_ISSUER_ID` | The issuer ID shown on that page |
| `ASC_KEY_P8` | The full contents of the downloaded `AuthKey_<KeyID>.p8`, including the BEGIN and END lines |
| `APPLE_TEAM_ID` | The 10-character Team ID (developer.apple.com → Membership) |
| `AICOM_HOST` | Optional: the production host name only, for example `aicom.example.com`. Without it the app asks for the address at sign-in |

**Apple Developer → Certificates, Identifiers and Profiles → Identifiers → +:** an explicit App ID with bundle ID
`com.doc3321.aicom`. No capabilities are needed.

**App Store Connect → Apps → + → New App:** platform iOS, name `AICOM` (if that name is taken, for example
`AICOM Stores`), primary language English (U.S.), bundle ID `com.doc3321.aicom`, SKU `aicom-ios`, full access. Then
open TestFlight, create an internal group and add yourself. Export compliance is answered in the build
(`ITSAppUsesNonExemptEncryption = false`).

Then run the workflow once without TestFlight, check the screenshots, and run it again with TestFlight ticked.
