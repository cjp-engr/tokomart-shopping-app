# TokoMart Test Strategy

> **Input mode:** A — from `docs/test-cases/test-scenarios.md` and its web, mobile and API files (348 scenarios: web 112, mobile 81, API 155)  
> **Date:** 2026-08-03; first updated 2026-10-24 (code reviewed on branch `main` at `2251348`; no tests were run for that update); changed again up to **2026-11-08**: scenario ids added or renamed (TC-303 to TC-311, TC-400, TC-401, TC-500), the Patrol settlement test mapped to its scenarios and test results recorded in each scenario's tracking fields; layers updated **2026-11-28** from two shift-left reviews (`shift-left-review-checkout.md`, `shift-left-review-refunds-cancellations.md`)  
> **Platform scope:** Web (Playwright) + Mobile (Patrol) + API, with unit, integration, component and widget layers  
> **Background reading:** [shift-left-architecture-guide.md](shift-left-architecture-guide.md) explains why a rule belongs at a given layer (layers versus test levels, dependency direction, test doubles).

---

## 1. Summary

Test strategy for the **full scenario suite**. The 2026-10-24 update:
- assigns a layer to the **178 scenarios added for the authorize-at-checkout, cancellation, refund, saved-address and offline features** (TC-137–311, TC-400, TC-401 and TC-500, new §4c),
- assigns the **23 older scenarios the strategy had never listed** (TC-099–100, TC-102, TC-105–106, TC-123–136, TC-621–624; new §4d),
- corrects the tooling status (the unit, integration, component and widget layers **now exist**, so most new rules are pushed down to them),
- adds an **Integration** layer (backend tests against a MongoDB replica set with Stripe mocked), and an automation status map (§10).

The **2026-11-28 update** applies the two shift-left reviews (checkout: 37 scenarios; cancellations and refunds: 49). It changes the layer of 59 rows and leaves the scenario files as they are; a row's Override cell says `yes` where the layer now differs from the scenario's Suggested Layer:
- **24 rows go to Integration** (9 from Multi, 10 from API, 2 from Unit, 2 from Component, 1 from Manual): stored state, atomic claims, holds and refunds need a real database, and Stripe is mocked there,
- **8 rows go to Unit** (validators and pure rules) and **7 to Component** (what one page or widget shows),
- **8 rows are marked Trim**: E2E tests that repeat a lower layer or another E2E test (TC-023, TC-024, TC-032, TC-103, TC-104, TC-105, TC-106, TC-112). They were removed from `e2e-testing/` and Patrol on 2026-11-28 (TC-032 never had a test),
- **8 Multi rows lose their API leg** and stay E2E (TC-025, TC-049, TC-083, TC-146, TC-148, TC-153, TC-164, TC-180), and **4 Multi rows keep one API smoke** on top of Integration (TC-196, TC-205, TC-209, TC-214),
- **Assumption:** the E2E reference flow is `CHECKOUT_FLOW=manual_capture`, so TC-143 and TC-144 are the card journeys and TC-023 and TC-024 are trimmed. If `legacy` ships, keep one of TC-023 or TC-024 (Open question 7 in `tokomart-requirements`),
- nine scenarios were added to the scenario files the same day for requirements that had none: TC-312 to TC-316 (API: cancellation gives back stock, sold count and coupon use; a Cash on Delivery order is not refundable; refund amounts follow the allocation; a unit is not refunded twice; a cancelled or expired card order never leaves a charge) and TC-501 to TC-504 (the Cash on Delivery notes on web and mobile). They got strategy rows the same day (348 rows in total): TC-312, TC-314, TC-315 and TC-316 Integration, TC-313 Integration plus one API smoke, TC-501 Component plus one Playwright check, and TC-502 to TC-504 Component,
- the **core-flows review (TC-001 to TC-066, 2026-11-28)** is applied too: 34 rows changed layer (20 E2E rows to Unit, Integration, Component or API; 6 more are trimmed; 8 other rows moved too; see §6a). The older E2E block is now 47 E2E Web rows plus 59 mobile, not 73 plus 59. It also found and closed two gaps in the app: the web password rule had two copies (one unused and weaker), now one tested `validatePassword`; and the web had no way to test a form or page, so `jsdom` and Testing Library were added as dev dependencies (first test: `Signup.test.tsx`),
- the **mobile review (63 scenarios, 2026-11-30)** is applied too: 42 rows changed layer (14 E2E rows to Unit, 14 to Component, 4 to Integration, TC-182 stays a device test, TC-176 and TC-611 move down) and 9 more are trimmed. E2E Mobile falls from 59 to 21. The review found that `flutter test` has no test for `CartBloc`, `WishlistBloc`, `ProductBloc` paging, `AuthBloc`, the router redirect or the login, signup, cart and product screens, so item 45d lists tests to write. Four requirements were added for scenarios that had none (REQ-CAT-11, REQ-PRC-10, REQ-CART-10, REQ-SEL-09; TC-014, TC-073, TC-102, TC-615, TC-618, TC-621 to TC-624),
- the three missing E2E journeys were built and run on 2026-11-28 on an isolated local stack: TC-049 (seller cancel) and TC-153 (buyer cancel) pass, and TC-164 (refund, opt-in, Stripe test mode) passes. Running them found and fixed a leak (the order card showed the internal reason `buyer_cancelled`) and two stale spots in the automation (the Cash on Delivery selector and a fresh-user email collision),
- the stock decrement of Cash on Delivery orders is guarded and a failed order gives back its stock, and `createOrderRules` now checks the four required address fields (Open questions 18 and 19 in `tokomart-requirements`).

**Tooling status (verified by listing the repo on 2026-10-24; none of these suites were run for this update):**
| Tool | Status |
|------|--------|
| Playwright web | `e2e-testing/tests/web/` — 15 specs (buyer, seller, mixed), recounted 2026-11-28; only some carry `TC-` tags (§10) |
| Playwright API | `e2e-testing/tests/api/` — 13 specs (auth, cart, orders, security, rate limit, webhook, …), recounted 2026-11-28 |
| Patrol mobile | `frontend-mobile/patrol_test/` — 19 tests (auth, seller CRUD, buyer checkout incl. manual-capture) |
| Unit | **Exists** — backend Vitest (39 unit files, recounted 2026-11-28), web Vitest (37 files incl. utils, components and 5 DOM tests with `jsdom`) |
| Integration | **Exists** — backend `vitest.integration.config.ts` (32 files, recounted 2026-11-28; replica set only, Stripe mocked) and `npm run test:contracts` |
| Component | **Exists** — web: static-render tests for props-driven components, and DOM tests with `jsdom` + Testing Library since 2026-11-28 (a test opts in with `// @vitest-environment jsdom` and `import '../test/dom'`; first one `src/pages/Signup.test.tsx`); Flutter widget tests (36 files) |
| Patrol keys | **Partial** — `auth`, `products`, `orders`, `seller`, `cart.checkoutButton` exist; refund screens, saved-address/payment-methods, offline have none |

**Key strategy choices:**
- Push pricing, auth, status codes, and coupon rules to **API** layer (shared web + mobile)
- Push **state machines and money rules** (acceptance, capture, cancellation, refund allocation, webhooks) to **Integration**: they need real transactions and races that HTTP cannot reproduce
- Push **presentation rules** (payment notices, button visibility, chips, tabs, deadlines) to **Unit/Component**; keep one E2E journey per flow
- Keep multi-page buyer/seller journeys at **E2E** (Playwright web / Patrol mobile); smoke flows S5–S7 get exactly one E2E leg each
- **Multi-layer** for revenue-critical flows (multi-seller orders, card authorization, capture, cancellation, refunds)
- Treat existing test files as **candidates**: a file with a matching name exists, but its assertions were not compared with the scenario; check before claiming coverage
- Playwright and Patrol steps are the owner's work (AGENTS.md rule 1); the app-side layers can be done by an agent

---

## 2. Pyramid distribution

Counts are recomputed from the assignment tables in §4–§4d (348 scenarios, each counted once by its primary layer). Recomputed on 2026-11-28 after the shift-left reviews. Run times were not measured.

| Layer | Count | Focus | Tool |
|-------|-------|-------|------|
| Unit | 44 | Pure rules: payment notices, deadlines, button visibility, refund validators and shipping, query rules, order-creation, auth and password validators, cart rules and wizard step checks (web); on mobile the router redirect and the `CartBloc`, `WishlistBloc`, `ProductBloc`, `AuthBloc` and `UserProfileBloc` logic | Vitest (backend, web), `flutter test` |
| Integration | 49 | Acceptance deadline, races, hold release, capture, cancellation and refund state, webhooks, flag off, order creation and history, stored pricing, the product list query, reviews, confirm receipt, coupon validation | Vitest, `vitest.integration.config.ts` (replica set, Stripe mocked) |
| API | 98 | Routing and role checks, auth, rate limiting, ownership of products, seller pipeline smoke, voucher reasons, follow, product update and delete, one smoke per flow | Playwright `request` |
| Component / widget | 38 | Refund panels, chips, tabs, notices, offline banner, seller dialogs, cancel and refund screens, price display, variant guard, loading and empty states, mobile screens (signup rule, cart selection, variant guard, strikethrough, scroll paging, addresses, payment methods) | Vitest + Testing Library (jsdom), `flutter_test` |
| E2E Web | 47 | One journey per area: login, signup, logout, guest, cart, COD checkout, multi-seller, address check, review, become a seller, seller wizard (simple and variant), seller pipeline, voucher, route guards, cart selection, catalog, seller cancel, buyer cancel, refund (opt-in) | Playwright `page` |
| E2E Mobile | 21 | One journey per area: login and logout, auth gate, browse, cart subset, become a seller, seller wizards, seller pipeline, voucher, seller product steps, checkout (COD, saved card, new card, variant COD, multi-seller), cancel, accept | Patrol |
| Multi (≥ 2 layers) | 20 | Web 6 · Mobile 0 · API 14: card authorization, capture, with the API leg limited to one smoke | Mixed |
| Trim | 23 | Remove, covered elsewhere: TC-023, TC-024, TC-032, TC-103, TC-104, TC-105, TC-106, TC-112 (removed 2026-11-28; TC-032 never had a test); core flows: TC-007, TC-009, TC-013, TC-021, TC-039, TC-061 (only TC-013 had a test; removed 2026-11-28); mobile: TC-073, TC-076, TC-600, TC-601, TC-602, TC-606, TC-608, TC-618, TC-620 (only TC-618 and TC-620 have Patrol files; they are not removed, check their steps first) | — |
| Manual / Blocked | 8 | Manual: TC-052, TC-178, TC-270, TC-300, TC-604, TC-605 · Blocked: TC-062, TC-603 | — |

*After the 2026-11-28 and 2026-11-30 reviews (checkout, cancellations, refunds, core flows, mobile), E2E is 68 of 348 (20%) by primary layer (47 web, 21 mobile), plus 6 Multi rows with an E2E leg, and 23 scenarios are marked Trim. Before the reviews, E2E was 134 (40%) plus 25 Multi rows with an E2E leg. 207 of the 348 scenarios have been reviewed and 135 rows changed. The 141 not reviewed are mostly already at the API layer (78 API rows and 10 web API rows); the rest are 18 web E2E rows (saved addresses, pagination, variants, security) and a few Multi, Integration, Unit and Manual rows.*

---

## 3. Smoke assignments (S1–S7)

| ID | Scenario | Final layer | Tool | Platform | Priority | Source | Rationale |
|----|----------|-------------|------|----------|----------|--------|-----------|
| S1 | Login → cart → checkout COD → order history | Multi | Playwright + Playwright-API | Web | P0 | TC-001, TC-016, TC-022, TC-098; `checkout.spec.ts`, `variant-checkout.spec.ts` | P0 buyer smoke; variant path in TC-098. TC-022 checks that the order is listed in the history; TC-016 has no script yet |
| S2 | Mobile login → browse → cart | E2E | Patrol | Mobile | P0 | TC-067, TC-072, TC-073; `login_test.dart` | Extend existing Patrol; keys partial |
| S3 | Become seller → simple + variant listing | Multi | Playwright + Patrol | Both | P0 | Web: TC-041, TC-042, TC-064 · Mobile: TC-089, TC-090, TC-091 | Wizard has 6 steps on web and mobile; mobile asks for media permission |
| S4 | 2-seller cart → 2 orders | Multi | Playwright-API + Playwright/Patrol | Both | P0 | API: TC-025 · Web E2E: TC-021/025 · Mobile E2E: TC-083 | The split is an integration rule (`orderService.cod.integration`, `checkoutFinalization`); the API leg of TC-025 is dropped (2026-11-28 review); platform E2E confirms the UI |
| S5 | Card checkout reserves the amount → seller accepts → payment captured | Multi | Integration + Playwright-API + Playwright + Patrol | Both | P0 | Web: TC-143, TC-155 · Mobile: TC-176, TC-182 · API: TC-199 · Integration: `orderCapture.integration.test.ts` | Money-critical: integration proves exact capture; one E2E per platform; needs `CHECKOUT_FLOW=manual_capture` |
| S6 | Pending order cancelled by buyer and by seller; hold released | Multi | Integration + Playwright-API + Playwright + Patrol | Both | P0 | Web: TC-152, TC-157 · Mobile: TC-180, TC-183 · API: TC-205, TC-209 | Release and restore-once are backend rules (Integration; TC-152, TC-157 and mobile TC-183 moved down 2026-11-28); E2E keeps one buyer-cancel journey (TC-153) and one seller-cancel journey (TC-049 web, TC-180 mobile) |
| S7 | Delivered order → refund requested → seller approves → refund settles | Multi | Integration + Playwright-API + Playwright + Patrol | Both | P0 | Web: TC-162, TC-164 · Mobile: TC-185, TC-186 · API: TC-223 · Integration: `deliveredRefund.integration.test.ts` | Allocation and settlement are backend (Integration; TC-162 and mobile TC-185, TC-186 moved down 2026-11-28); one opt-in web E2E (TC-164, Stripe test mode) and no mobile E2E leg; needs `DELIVERED_REFUNDS_ENABLED=true` |

---

## 4. Scenario assignments

| ID | Scenario | Final layer | Tool | Platform | Priority | Source | Rationale | Override |
|----|----------|-------------|------|----------|----------|--------|-----------|----------|
| TC-001 | Successful login | E2E | Playwright | Web | P0 | `login-form`, `login-submit-btn` | Auth smoke | |
| TC-002 | Login failure | E2E | Playwright | Web | P1 | `login-error-alert` | UI error display | |
| TC-003 | Successful signup | E2E | Playwright | Web | P1 | `signup-form` | Web password rules | |
| TC-004 | Signup weak password | Unit | Vitest | Web | P1 | `signup-form` | Client validation. Shift-left review 2026-11-28 (core flows): moved from E2E; see `shift-left-review-core-flows.md`. | yes |
| TC-005 | Logout clears session | E2E | Playwright | Web | P1 | `nav-signout-btn` | Session + redirect | |
| TC-006 | Cart restored on re-login | API | Playwright-API | Web | P1 | `GET /api/cart` | Server cart sync. Shift-left review 2026-11-28 (core flows): moved from E2E; see `shift-left-review-core-flows.md`. | yes |
| TC-007 | Checkout auth redirect | Trim | — | Web | P0 | `/login?redirect=/checkout` | Protected route. Shift-left review 2026-11-28 (core flows): **trim**; covered by TC-055 (the guard journey; add `/checkout` as an assertion there). | yes |
| TC-008 | Guest browse products | E2E | Playwright | Web | P0 | `products-page` | Web-only guest | |
| TC-009 | Guest view cart | Trim | — | Web | P1 | `cart-page` | Guest cart. Shift-left review 2026-11-28 (core flows): **trim**; covered by TC-055 (add `/cart` for a guest as an assertion there). | yes |
| TC-010 | Search products | Integration | Vitest (integration) | Web | P1 | `product-search-input` | Catalog filter. Shift-left review 2026-11-28 (core flows): moved from E2E; see `shift-left-review-core-flows.md`. | yes |
| TC-011 | Filter by category | Integration | Vitest (integration) | Web | P1 | `category-filter-{slug}` | Category enum. Shift-left review 2026-11-28 (core flows): moved from E2E; see `shift-left-review-core-flows.md`. | yes |
| TC-012 | Sale strikethrough price | Component | Vitest (component) | Web | P1 | `product-price` | UI display; Component deferred. Shift-left review 2026-11-28 (core flows): moved from E2E; see `shift-left-review-core-flows.md`. | yes |
| TC-013 | Variant selection add to cart | Trim | — | Web | P0 | `variant-value-*` | Variant happy path. Shift-left review 2026-11-28 (core flows): **trim**; covered by TC-098 (select variant M, add to cart and check out). Its test was removed on 2026-11-28. | yes |
| TC-014 | Add blocked without variant | Component | Vitest (component) | Web | P1 | `add-to-cart-btn` | Validation UX. Shift-left review 2026-11-28 (core flows): moved from E2E; see `shift-left-review-core-flows.md`. | yes |
| TC-015 | Own products hidden | Integration | Vitest (integration) | Web | P1 | `products-grid` | Listing visibility rule. Shift-left review 2026-11-28 (core flows): moved from E2E; see `shift-left-review-core-flows.md`. | yes |
| TC-065 | Buyer sees seller listing | E2E | Playwright | Web | P0 | `product-card-{id}` | Catalog visibility | |
| TC-066 | Find listing search/filter | Integration | Vitest (integration) | Web | P1 | `product-search-input` | Discoverability. Shift-left review 2026-11-28 (core flows): moved from E2E; see `shift-left-review-core-flows.md`. | yes |
| TC-016 | Cart qty update/remove | E2E | Playwright | Web | P0 | `qty-increment`, `cart-item-{id}` | Cart smoke | |
| TC-017 | Qty capped at stock | Unit | Vitest | Web | P1 | `qty-increment` | Stock UI cap. Shift-left review 2026-11-28 (core flows): moved from E2E; see `shift-left-review-core-flows.md`. | yes |
| TC-018 | Per-seller delivery | Unit | Vitest | Web | P0 | `cart-seller-group-{id}` | Multi-seller cart. Shift-left review 2026-11-28 (core flows): moved from E2E; see `shift-left-review-core-flows.md`. | yes |
| TC-019 | Apply valid voucher | Unit | Vitest | Web | P1 | `select-voucher-btn-{id}` | Coupon UI. Shift-left review 2026-11-28 (core flows): moved from E2E; see `shift-left-review-core-flows.md`. | yes |
| TC-020 | Invalid voucher | API | Playwright-API | Web | P1 | `POST /api/coupons/validate` | API for codes; E2E for error UX. Shift-left review 2026-11-28 (core flows): moved from Multi; see `shift-left-review-core-flows.md`. | yes |
| TC-021 | Multi-seller cart groups | Trim | — | Web | P0 | `cart-seller-group-{id}` | Structural rule. Shift-left review 2026-11-28 (core flows): **trim**; covered by TC-025 (a cart with one product from each seller). No test exists to remove. | yes |
| TC-022 | Checkout COD | E2E | Playwright | Web | P0 | `place-order-btn` | P0 checkout smoke. Reads the new order back (`pending`, `not_required`, seller, 24-hour deadline, cart cleared). The backend rule has its own row, TC-262 (API; integration candidate `orderService.cod.integration.test.ts`), so this E2E does not have to cover every COD field | |
| TC-023 | Checkout saved card | Trim | — | Web | P1 | `payment-section` | Saved payment; result depends on `CHECKOUT_FLOW` (legacy charges, `manual_capture` holds, see TC-144). Runs under either flow; the authorization checks run only under `manual_capture`, where it overlaps TC-144 on purpose (TC-023 is the flow-independent smoke, TC-144 the authorization case). The legacy flow has not been run. Shift-left review 2026-11-28: **trim**; covered by TC-144. The test was removed on 2026-11-28. | yes |
| TC-024 | Checkout new card | Trim | — | Web | P1 | `payment-section` | The new-card path places a pending order. The card is typed into Stripe's frame, which validates it, so card-number and CVV validation is not asserted, and the order keeps no last four digits. Under `manual_capture` it overlaps TC-143 on purpose. Shift-left review 2026-11-28: **trim**; covered by TC-143. The test was removed on 2026-11-28. | yes |
| TC-098 | Checkout COD with variant product | E2E | Playwright | Web | P0 | `variant-value-*`, `variant-checkout.spec.ts` | API setup + buyer COD; order variant assert | |
| TC-025 | Multi-seller → 2 orders | E2E | Playwright | Web | P0 | `POST /api/orders` | API split (`orders.api.spec.ts`) + E2E history (`checkout.spec.ts`, Cash on Delivery, two sellers); both legs exist. Shift-left review 2026-11-28: the API leg is dropped and the journey stays E2E; see `shift-left-review-checkout.md`. | yes |
| TC-026 | Order total formula | Unit | Vitest | Web | P0 | `POST /api/orders`, `orderService.ts` | Pricing truth source. Shift-left review 2026-11-28 (core flows): moved from API; see `shift-left-review-core-flows.md`. | yes |
| TC-027 | Shipping is a flat $9.99 when the seller set no shipping fee | Unit | Vitest | Web | P1 | `POST /api/orders` | Older products only: the API can no longer create a product without shipping settings, so the unit tests assert the flat $9.99 (`checkoutPricing.test.ts`) | |
| TC-028 | A large order still pays the flat shipping fee | Unit | Vitest | Web | P1 | `POST /api/orders` | Older products only: the API can no longer create a product without shipping settings, so the unit tests assert the flat $9.99; only a seller-set `free` ships free (see TC-257) | |
| TC-029 | Missing address blocked | E2E | Playwright | Web | P1 | `shipping-section` | Empty fields are blocked by the browser's own required check; the app's messages show only for spaces. Both are tested in `checkout.spec.ts` | |
| TC-030 | Order history tabs | Unit | Vitest | Web | P1 | `order-tab-{key}` | Status filters; tabs now include Return/Refund and All; filter logic already unit-tested (`utils/orderTabs.test.ts`), so keep one E2E. Shift-left review 2026-11-28: moved from E2E; see `shift-left-review-checkout.md`. | yes |
| TC-031 | Confirm receipt | Integration | Vitest (integration) | Web | P1 | `confirm-received-btn` | Buyer action. Shift-left review 2026-11-28 (core flows): moved from E2E; see `shift-left-review-core-flows.md`. | yes |
| TC-032 | Buyer cancel pending | Trim | — | Web | P1 | `PUT /api/orders/:id/status`; `orderCancellation.integration.test.ts` | E2E UX + API stock restore; pending-only, confirm dialog; card/COD detail in TC-152, TC-153. Shift-left review 2026-11-28: **trim**; covered by TC-153. No test was ever written. | yes |
| TC-033 | Cancel processing blocked | Integration | Vitest (integration) | Web | P1 | `PUT /api/orders/:id/status` | Pending-only rule: 400 on legacy-shape orders, 409 `cancellation_conflict` on manual-capture/COD (see TC-206). Shift-left review 2026-11-28 (core flows): moved from API; see `shift-left-review-core-flows.md`. | yes |
| TC-034 | Leave review | E2E | Playwright | Web | P1 | `review-btn-{id}` | Post-delivery UX | |
| TC-035 | Duplicate review blocked | Integration | Vitest (integration) | Web | P1 | `POST /api/reviews` | 409 unique index. Shift-left review 2026-11-28 (core flows): moved from API; see `shift-left-review-core-flows.md`. | yes |
| TC-036 | Review before delivery | Integration | Vitest (integration) | Web | P1 | `POST /api/reviews` | 403 eligibility. Shift-left review 2026-11-28 (core flows): moved from API; see `shift-left-review-core-flows.md`. | yes |
| TC-037 | Follow/unfollow seller | API | Playwright-API | Web | P2 | `/users/:id` | Social UX. Shift-left review 2026-11-28 (core flows): moved from E2E; see `shift-left-review-core-flows.md`. | yes |
| TC-038 | Dark mode toggle | Unit | Vitest | Web | P2 | `theme-toggle-btn` | Web-only. Shift-left review 2026-11-28 (core flows): moved from E2E; see `shift-left-review-core-flows.md`. | yes |
| TC-039 | Order card persisted total | Trim | — | Web | P1 | `order-card-{id}` | Display rule. Shift-left review 2026-11-28 (core flows): **trim**; covered by TC-022 (assert the card total against the stored total there) and TC-026. No test exists to remove. | yes |
| TC-040 | Products loading/empty | Component | Vitest (component) | Web | P2 | `products-loading` | UI states. Shift-left review 2026-11-28 (core flows): moved from E2E; see `shift-left-review-core-flows.md`. | yes |
| TC-041 | Become seller | E2E | Playwright | Web | P0 | `PUT /api/auth/profile` | Role promotion | |
| TC-042 | Simple product listing | E2E | Playwright | Web | P0 | `add-product-btn`, 6-step wizard | P0 seller listing | |
| TC-064 | Variant product listing | E2E | Playwright | Web | P0 | `variant-value-*` | Variant listing | |
| TC-043 | Wizard validation | Unit | Vitest | Web | P1 | wizard steps | Negative UX. Shift-left review 2026-11-28 (core flows): moved from E2E; see `shift-left-review-core-flows.md`. | yes |
| TC-044 | Edit product price/stock | API | Playwright-API | Web | P1 | `edit-product-{id}` | Seller CRUD. Shift-left review 2026-11-28 (core flows): moved from E2E; see `shift-left-review-core-flows.md`. | yes |
| TC-120 | Edit variant product — price, stock, new option | E2E | Playwright | Web | P1 | `edit-product-{id}`, `wizard-variant-row-{i}-price`, `variant-value-{attr}-{value}` | Variant CRUD | |
| TC-122 | My Products list view | E2E | Playwright | Web | P1 | `my-products-page`, `product-card-{id}` | Web-only | |
| TC-045 | My Products preview | E2E | Playwright | Web | P2 | `/my-products` | Web-only | |
| TC-121 | My Products preview — variant product | E2E | Playwright | Web | P2 | `my-products-page`, `variant-value-{attr}-{value}` | Web-only | |
| TC-046 | Delete product | API | Playwright-API | Web | P2 | `delete-product-{id}` | Seller CRUD. Shift-left review 2026-11-28 (core flows): moved from E2E; see `shift-left-review-core-flows.md`. | yes |
| TC-047 | Order status pipeline | E2E | Playwright | Web | P0 | `seller-order-action-btn` | Seller smoke; `pending → preparing` is now the acceptance/capture step (TC-155) | |
| TC-048 | Invalid status transition | API | Playwright-API | Web | P1 | `PUT /api/seller/orders/:id/status` | Transition matrix; `shipped → cancelled` removed (TC-212); unit exists (`sellerTransitions.test.ts`) | |
| TC-049 | Seller cancel order | E2E | Playwright | Web | P1 | `seller-cancel-order-btn`; TC-209–213 | Rule is split by state (pending needs a reason and the server flag; later COD only); backend rules go to API/integration. Shift-left review 2026-11-28: the API leg is dropped and the journey stays E2E; see `shift-left-review-refunds-cancellations.md`. | yes |
| TC-050 | Voucher create + apply E2E | E2E | Playwright | Web | P1 | `POST /api/coupons` | End-to-end coupon | |
| TC-051 | Payment/delivery labels | Unit | Vitest | Web | P1 | `seller-order-detail-page` | Display formatting. Shift-left review 2026-11-28 (core flows): moved from E2E; see `shift-left-review-core-flows.md`. | yes |
| TC-052 | New order toast | Manual | Manual | Web | P2 | `seller-dashboard` polling | Timing-sensitive; optional Playwright | yes |
| TC-053 | Buyer blocked seller API | API | Playwright-API | Web | P0 | `PUT /api/seller/orders/:id/status` | 403 requireSeller | |
| TC-054 | Cross-seller edit/delete blocked | API | Playwright-API | Web | P1 | `PUT /api/products/:id`, `DELETE /api/products/:id` | 403 ownership (edit + delete) | |
| TC-055 | Protected routes auth | E2E | Playwright | Web | P0 | `/orders`, `/profile`, `/seller` | Auth gate | |
| TC-056 | Insufficient stock 400 | Integration | Vitest (integration) | Web | P1 | `POST /api/orders` | Stock validation. Shift-left review 2026-11-28 (core flows): moved from API; see `shift-left-review-core-flows.md`. | yes |
| TC-057 | Coupon min order 400 | Integration | Vitest (integration) | Web | P1 | `POST /api/coupons/validate` | Coupon rules. Shift-left review 2026-11-28 (core flows): moved from API; see `shift-left-review-core-flows.md`. | yes |
| TC-058 | Description max 200 | Unit | Vitest | Web | P2 | `POST /api/products` | Field validation. Shift-left review 2026-11-28 (core flows): moved from API; see `shift-left-review-core-flows.md`. | yes |
| TC-059 | Stale cart cleanup | Unit | Vitest | Web | P2 | `cart-page` | Web stale removal. Shift-left review 2026-11-28 (core flows): moved from E2E; see `shift-left-review-core-flows.md`. | yes |
| TC-060 | Guest catalog access | E2E | Playwright | Web | P1 | public routes | Overlaps TC-008 | |
| TC-061 | Web 6-step wizard parity | Trim | — | Web | P2 | `add-product-btn` | Parity doc only. Shift-left review 2026-11-28 (core flows): **trim**; covered by TC-042 and TC-064, which walk through every wizard step. No test exists to remove. | yes |
| TC-062 | Wishlist N/A on web | Blocked | — | Web | P3 | N/A | Mobile-only feature | |
| TC-063 | All cart items checkout | E2E | Playwright | Web | P2 | `checkout-btn` | Web vs mobile parity | |
| TC-107 | Cart GET returns own items | API | Playwright-API | Web | P1 | `GET /api/cart` | Server-side cart smoke | |
| TC-108 | Cart isolation — buyer2 cannot see buyer1 items (API) | API | Playwright-API | Web | P1 | `GET /api/cart` | userId-scoped isolation | |
| TC-109 | Cart isolation — buyer2 sees own empty cart in UI | E2E | Playwright | Web | P1 | `cart-empty`, `cart-item-{id}` | UI reflects server isolation | |
| TC-110 | Order list isolation — buyer2 cannot see buyer1 orders (API) | API | Playwright-API | Web | P1 | `GET /api/orders` | userId-scoped order list | |
| TC-111 | Order detail isolation — buyer2 gets 403 on buyer1 order (API) | API | Playwright-API | Web | P1 | `GET /api/orders/:id` | Ownership enforcement | |
| TC-112 | Order history isolation — buyer2 sees only own orders in UI | Trim | — | Web | P1 | `orders-page`, `order-card-{id}` | UI reflects server isolation. Shift-left review 2026-11-28: **trim**; covered by API TC-110. The test was removed on 2026-11-28. | yes |
| TC-113 | User cannot follow themselves | API | Playwright-API | Web | P1 | `POST /api/users/:id/follow` | 400 self-follow guard | |
| TC-114 | Auth route includes RateLimit headers | API | Playwright-API | Web | P1 | `POST /api/auth/login` | Middleware wired up | |
| TC-115 | API route includes RateLimit headers | API | Playwright-API | Web | P1 | `GET /api/products` | Middleware wired up | |
| TC-116 | RateLimit-Remaining decrements per request | API | Playwright-API | Web | P1 | `GET /api/products` | Counter behaviour | |
| TC-117 | Auth route returns 429 after limit exhausted | API | Playwright-API | Web | P1 | `POST /api/auth/login` | Brute-force guard | Requires `RATE_LIMIT_AUTH_MAX=3` on backend |
| TC-118 | 429 includes Retry-After header | API | Playwright-API | Web | P1 | `POST /api/auth/login` | Client back-off signal | Requires `RATE_LIMIT_AUTH_MAX=3` on backend |
| TC-119 | General API route returns 429 after limit exhausted | API | Playwright-API | Web | P1 | `GET /api/products` | General throttle | Requires `RATE_LIMIT_API_MAX=5` on backend |

---

## 4b. Mobile scenario assignments

| ID | Scenario | Final layer | Tool | Platform | Priority | Source | Rationale | Override |
|----|----------|-------------|------|----------|----------|--------|-----------|----------|
| TC-067 | Mobile login smoke | E2E | Patrol | Mobile | P0 | `keys.auth.*`, `keys.products.*`, `login_test.dart` | S2 baseline — **exists** | |
| TC-068 | Auth gate redirect | E2E | Patrol | Mobile | P0 | `app_router.dart` redirect | Mobile requires login for all routes | |
| TC-069 | Redirect from login when authed | Unit | flutter test | Mobile | P1 | `products_homeScreen` | Auth route guard. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes |
| TC-070 | Mobile signup (6-char password) | Component | flutter_test (widget) | Mobile | P1 | `POST /api/auth/signup` | Divergent from web TC-004. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes |
| TC-071 | Mobile logout | Unit | flutter test | Mobile | P1 | Profile sign-out | Session clear. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes |
| TC-607 | Cart restored on re-login | Unit | flutter test | Mobile | P1 | `GET /api/cart` | Server cart sync. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes |
| TC-072 | Browse products home | E2E | Patrol | Mobile | P0 | `products_homeScreen` | S2 browse leg | |
| TC-073 | Open cart from products | Trim | — | Mobile | P0 | `AppStrings.openCart` semantics | S2 cart leg — **key missing**. Shift-left review 2026-11-30 (mobile): **trim**; covered by TC-072 (one Patrol journey: login, browse, the cart is visible). No test exists to remove. | yes |
| TC-074 | Search products | Integration | Vitest (integration) | Mobile | P1 | `products_searchField` | Search filter. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes |
| TC-075 | Filter by category | Integration | Vitest (integration) | Mobile | P1 | Category chips | Catalog filter — **keys missing**. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes |
| TC-076 | Variant + add to cart | Trim | — | Mobile | P0 | `/products/:id` | P0 buyer path — **keys missing**. Shift-left review 2026-11-30 (mobile): **trim**; covered by TC-101 (variant COD checkout) and TC-102 (the Add-to-Cart guard as a widget test). No test exists to remove. | yes |
| TC-609 | Sale strikethrough | Component | flutter_test (widget) | Mobile | P1 | Price widgets | UI display. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes |
| TC-608 | Buyer sees seller listing | Trim | — | Mobile | P0 | `products_homeScreen` | Catalog visibility. Shift-left review 2026-11-30 (mobile): **trim**; covered by the backend list test (`productController.list.integration.test.ts`) and web TC-065 (the one cross-role journey). No test exists to remove. | yes |
| TC-610 | Own products hidden | Integration | Vitest (integration) | Mobile | P1 | `GET /api/products` | Listing rule. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes |
| TC-077 | Cart add/update/remove | Unit | flutter test | Mobile | P0 | `cart_screen.dart` | Cart operations — **keys missing**. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes |
| TC-078 | Cart checkbox subset checkout | E2E | Patrol | Mobile | P0 | Checkbox + route `extra['selected']` | **Mobile-only** critical UX | |
| TC-079 | Checkout disabled — zero selected | Component | flutter_test (widget) | Mobile | P1 | `selectedCount == 0` | Negative UX. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes |
| TC-080 | Select all / deselect all | Component | flutter_test (widget) | Mobile | P2 | Header checkbox | Edge case. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes |
| TC-081 | Per-seller delivery on cart | Unit | flutter test | Mobile | P0 | `extra['deliverySelections']` | Multi-seller cart. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes |
| TC-082 | Voucher via route extra | Unit | flutter test | Mobile | P1 | `extra['voucherSelections']` | Coupon UI path. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes |
| TC-095 | COD checkout complete | E2E | Patrol | Mobile | P0 | `CheckoutScreen` | P0 mobile checkout smoke | |
| TC-096 | Checkout with saved credit card | E2E | Patrol | Mobile | P1 | `keys.orders.paymentSavedCardsTab`, `keys.orders.savedPaymentCard(id)`, `keys.orders.paymentSubmitButton` | Saved card path; under `manual_capture` it holds, not charges. Updated 2026-11-08 to the payment screen; passed (opt-in local, `simple_saved_credit_checkout_test.dart`); replaces the separate TC-176 saved-card test | |
| TC-097 | Checkout with new card entry | E2E | Patrol | Mobile | P1 | Native Stripe card sheet, `keys.orders.paymentSubmitButton` (the unused `checkoutCardNumberField` and `checkoutCardHolderField` keys were removed from the app on 2026-11-08) | New card path; authorization disclosure shown. Updated 2026-11-08 to the native sheet; passed (opt-in local, `simple_new_credit_checkout_test.dart`); replaces the separate TC-176 new-card test | |
| TC-101 | COD checkout with variant product | E2E | Patrol | Mobile | P1 | `keys.products.variantValue` | Variant + COD | |
| TC-103 | Checkout new CC — variant product | Trim | — | Mobile | P1 | Native Stripe card sheet, `keys.orders.paymentSubmitButton` | Variant + new card. Updated 2026-11-08; passed (opt-in local, `variant_new_credit_checkout_test.dart`), including `Size: M` on the order item. Shift-left review 2026-11-28: **trim**; covered by TC-097 and TC-101. The test was removed on 2026-11-28. | yes |
| TC-104 | Checkout saved CC — variant product | Trim | — | Mobile | P1 | `keys.orders.paymentSavedCardsTab`, `keys.orders.savedPaymentCard(id)`, `keys.orders.paymentSubmitButton` | Variant + saved card. Updated 2026-11-08; passed (opt-in local, `variant_saved_credit_checkout_test.dart`), including `Size: M` on the order item. Shift-left review 2026-11-28: **trim**; covered by TC-096 and TC-101. The test was removed on 2026-11-28. | yes |
| TC-083 | Multi-seller → 2 orders | E2E | Patrol | Mobile | P0 | `POST /api/orders` + checkout UI | S4 mobile leg; API shared with TC-025. Card leg: `multi_seller_card_checkout_test.dart` (opt-in local, passed 2026-11-08, one hold per seller); COD leg not mapped. Shift-left review 2026-11-28: the API leg is dropped and the journey stays E2E; see `shift-left-review-checkout.md`. | yes |
| TC-084 | Order history + detail | Component | flutter_test (widget) | Mobile | P1 | `/orders`, `/orders/:id` | Buyer orders — **keys missing**; tabs now include Return/Refund (unit/widget tests exist: TC-187). Shift-left review 2026-11-28: moved from E2E; see `shift-left-review-checkout.md`. | yes |
| TC-085 | Confirm receipt | Integration | Vitest (integration) | Mobile | P1 | `PUT /api/orders/:id/confirm-received` | Buyer action — **keys missing**; also starts the refund window (TC-227). Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes |
| TC-612 | Invalid login error | Unit | flutter test | Mobile | P1 | `auth_loginButton` | Error display. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes |
| TC-613 | Variant required | E2E | Patrol | Mobile | P1 | Product detail | Validation UX | |
| TC-614 | Qty stock cap | Unit | flutter test | Mobile | P1 | Qty increment | Stock UI cap. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes |
| TC-086 | Wishlist add/remove | Unit | flutter test | Mobile | P1 | `WishlistBloc`, `/wishlist` | Mobile-only — **keys missing**. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes |
| TC-087 | Wishlist clear all | Unit | flutter test | Mobile | P2 | `WishlistCleared` | In-memory clear. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes |
| TC-088 | Follow/unfollow seller | Unit | flutter test | Mobile | P2 | `/seller-profile/:sellerId` | Social UX — **keys missing**. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes |
| TC-089 | Become seller | E2E | Patrol | Mobile | P0 | `PATCH /api/users/me/seller` | S3 mobile leg | |
| TC-090 | Simple product 6-step wizard | E2E | Patrol | Mobile | P0 | `/seller/add`, `_WizardStepper` | S3 mobile leg — **keys missing** | |
| TC-091 | Variant product 6-step wizard | E2E | Patrol | Mobile | P0 | Variants inside the Pricing step | Variant listing — **keys missing** | |
| TC-615 | Seller views simple product in dashboard (Read) | E2E | Patrol | Mobile | P1 | `keys.seller.productTile(id)` (exists) | Parity TC-045 (divergent) | |
| TC-616 | Seller edits simple product from dashboard (Update) | E2E | Patrol | Mobile | P1 | `keys.seller.editProductButton(id)` (exists) | Parity TC-044 (divergent) | |
| TC-617 | Seller deletes simple product from dashboard (Delete) | E2E | Patrol | Mobile | P1 | `keys.seller.deleteProductButton(id)` (exists) | Parity TC-046 (both) | |
| TC-618 | Seller views variant product in dashboard (Read) | Trim | — | Mobile | P1 | `keys.seller.productTile(id)` (exists); `SellerApiClient.createVariantProduct()` — **method missing** | Divergent (no web equivalent). Shift-left review 2026-11-30 (mobile): **trim**; covered by TC-615 and TC-091 (same read, on a variant product). **Verify the steps match before removing `read_product_variant_test.dart`; the review did not read it.** The owner removes the test. | yes |
| TC-619 | Seller edits variant product from dashboard (Update) | E2E | Patrol | Mobile | P1 | `keys.seller.editProductButton(id)` (exists); `keys.seller.wizardVariantPriceField(label)` (exists) | Parity TC-120 (both) | |
| TC-620 | Seller deletes variant product from dashboard (Delete) | Trim | — | Mobile | P1 | `keys.seller.deleteProductButton(id)` (exists) | Parity TC-046 (both). Shift-left review 2026-11-30 (mobile): **trim**; covered by TC-617 (same delete, on a variant product). **Verify the steps match before removing `delete_product_variant_test.dart`; the review did not read it.** The owner removes the test. | yes |
| TC-092 | Seller order pipeline | E2E | Patrol | Mobile | P0 | `/seller?tab=orders`; `keys.seller.acceptOrderButton(id)` | Seller smoke; first step is now "Accept & start preparing" (TC-182) | |
| TC-093 | Seller voucher CRUD + apply | E2E | Patrol | Mobile | P1 | `/seller?tab=vouchers` | End-to-end coupon | |
| TC-094 | Preview as buyer | Component | flutter_test (widget) | Mobile | P2 | `/products/:id?hideEdit=1` | Divergent from web TC-045. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes |
| TC-611 | Buyer blocked from seller routes | Unit | flutter test | Mobile | P0 | `GET /api/seller/*` → 403 | Shared API with TC-053. Shift-left review 2026-11-30 (mobile): moved from Multi; see `shift-left-review-mobile.md`. | yes |
| TC-600 | Auth gate vs web guest | Trim | — | Mobile | P1 | Cold launch redirect | Parity documentation. Shift-left review 2026-11-30 (mobile): **trim**; covered by TC-068 (the auth gate on a device) and TC-069 (the redirect rule as a unit test). No test exists to remove. | yes |
| TC-601 | Wizard step count (6) | Trim | — | Mobile | P2 | `add_edit_product_screen.dart` | Parity vs TC-061. Shift-left review 2026-11-30 (mobile): **trim**; covered by TC-090 and TC-091, which walk through every wizard step. No test exists to remove. | yes |
| TC-602 | Checkbox subset parity | Trim | — | Mobile | P2 | TC-078 | Unchecked items remain in cart. Shift-left review 2026-11-30 (mobile): **trim**; covered by TC-078 (the cart subset on a device). No test exists to remove. | yes |
| TC-603 | Wishlist in-memory only | Blocked | — | Mobile | P3 | No wishlist API | Cannot API-test persistence | |
| TC-604 | Notifications bell stub | Manual | Manual | Mobile | P3 | `onPressed: () {}` | No behavior to automate | yes |
| TC-605 | Seller order notification + deep link | Manual | Manual / Patrol | Mobile | P2 | `NotificationService`, polling | Native notification timing | yes |
| TC-606 | 6-char password accepted | Trim | — | Mobile | P2 | Signup form | Parity vs TC-004. Shift-left review 2026-11-30 (mobile): **trim**; covered by TC-070 (the 6-character rule as a widget test). No test exists to remove. | yes |

---

## 4c. Scenarios added 2026-10-24 and previously unassigned scenarios

> **Layers:** Unit and Component run in Vitest (backend/web) or `flutter_test`; **Integration** is the backend suite in `vitest.integration.config.ts` (replica set, Stripe mocked, never the 27017 database); API is Playwright `request`; E2E is Playwright (web) or Patrol (mobile).
> **Existing coverage** lists files that exist in the repo and look relevant by name. They are *candidates*: their assertions were not compared with the scenario and none were run for this update. "Exists (tagged)" means the spec references the `TC-` id. "None" means no matching file was found.
> **Override** `yes` means the layer differs from the scenario's `Suggested Layer`/`Automation`; the reason is in §6.

### 4c-1. Web (TC-137–171, TC-400, TC-500, TC-501, TC-503)

| ID | Scenario | Final layer | Tool | Platform | Priority | Source | Rationale | Override | Existing coverage |
|----|----------|-------------|------|----------|----------|--------|-----------|----------|-------------------|
| TC-137 | Save a new address at checkout | E2E | Playwright | Web | P1 | `Checkout.tsx` save-address checkbox; `POST /api/auth/saved-addresses` | Cross-page (checkout → profile); API leg is TC-190 |  | None |
| TC-138 | Edit a saved address in the profile | Multi | Playwright + Playwright-API | Web | P1 | `Profile.tsx` edit form; `PUT /api/auth/saved-addresses/:id` | API proves persistence (TC-190); one E2E proves the UI |  | None |
| TC-139 | Saved address edit requires street and city | E2E | Playwright | Web | P2 | `Profile.tsx` inline error | Edit form is private to `Profile.tsx`, so no isolated component test; API leg TC-191 |  | None |
| TC-140 | Set a default address; checkout preselects it | Multi | Playwright + Playwright-API | Web | P2 | `PUT /saved-addresses/:id/default`; checkout preselect | One default rule at API; preselect needs the UI |  | None |
| TC-141 | Delete a saved address (web removes it without a dialog) | E2E | Playwright | Web | P2 | delete control title "Delete address" | Parity record: web has no confirm dialog (mobile TC-174) |  | None |
| TC-142 | Saved cards on the profile — list, set default, delete | Multi | Playwright + Playwright-API | Web | P1 | `SavedCardsCard`; `/api/auth/payment-methods` | Ownership and default at API (TC-192); list UI at E2E |  | None |
| TC-143 | Card checkout with a new card reserves the amount without charging | E2E | Playwright (Stripe test mode) | Web | P0 | `card-authorization-panel`, `place-order-btn`; `/api/checkout/sessions` | Core S5 leg; Stripe Elements needs a real browser |  | Exists (tagged): `web/buyer/card-checkout-authorization.spec.ts` (test TC-143) |
| TC-144 | Card checkout with a saved card reserves the amount | E2E | Playwright (Stripe test mode) | Web | P1 | saved-card branch of `Checkout.tsx` | Saved card path differs from new card |  | Exists (tagged): `web/buyer/card-checkout-authorization.spec.ts` (test TC-144) |
| TC-145 | Checkout explains the reservation before the buyer pays | Component | Vitest + RTL | Web | P1 | `card-authorization-panel` text | Static copy; assert once in E2E TC-143, not a separate journey | yes | None (no Checkout page test) |
| TC-146 | Declined card places no order and loses nothing | E2E | Playwright | Web | P0 | `checkoutCompensation.integration.test.ts` | Compensation (release, stock restore) is backend logic; E2E only shows the message. Shift-left review 2026-11-28: the API leg is dropped and the journey stays E2E; see `shift-left-review-checkout.md`. | yes | Exists (tagged, E2E leg): `web/buyer/card-checkout-authorization.spec.ts` (test TC-146); candidate: `checkoutCompensation.integration.test.ts` |
| TC-147 | 3-D Secure card completes only after authentication | E2E | Playwright (Stripe test mode) | Web | P1 | Stripe 3DS challenge; `/api/checkout/sessions/:id/confirm` | Needs the Stripe challenge iframe |  | Exists (tagged): `web/buyer/card-checkout-authorization.spec.ts` (test TC-147, cancel then resume) |
| TC-148 | Multi-seller card checkout holds each seller's amount separately | E2E | Playwright | Web | P0 | `checkoutAuthorization.integration.test.ts`, `checkoutFinalization.integration.test.ts` | Per-seller intents and all-or-nothing are revenue-critical: integration + API + one E2E. Shift-left review 2026-11-28: the API leg is dropped and the journey stays E2E; see `shift-left-review-checkout.md`. | yes | Exists (tagged, E2E leg): `web/buyer/card-checkout-authorization.spec.ts` (test TC-148); candidate: the two integration files |
| TC-149 | Buyer order detail shows the payment state accurately | Unit | Vitest | Web | P1 | `utils/orderPayment.ts` `paymentStatusNotice` | Pure mapping from payment state to notice text | yes | Candidate: `utils/orderPayment.test.ts` |
| TC-150 | Short card authorization window is disclosed | Unit | Vitest | Web | P3 | `hasShortAcceptanceWindow` | Pure date rule; cannot be reproduced by hand | yes | Candidate: `utils/orderPayment.test.ts` (hasShortAcceptanceWindow cases) |
| TC-151 | Interrupted checkout resumes without a second authorization | Integration | Vitest (integration) | Web | P2 | `utils/checkoutAttempt.ts`, `checkoutSession.ts` | Resume logic is pure; end-to-end interruption stays manual. Shift-left review 2026-11-28: moved from Unit; see `shift-left-review-checkout.md`. | yes | Exists (tagged, partly): `web/buyer/card-checkout-authorization.spec.ts` (test TC-147 resumes the same session); candidate: `checkoutAttempt.test.ts`, `checkoutSession.test.ts` |
| TC-152 | Buyer cancels a pending card order — the hold is released | Integration | Vitest (integration) | Web | P0 | `orderCancellation.integration.test.ts`; `PUT /api/orders/:id/status` | Hold release + stock restore once is revenue-critical: integration + API (TC-205) + one E2E. Shift-left review 2026-11-28: moved from Multi; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `orderCancellation.integration.test.ts` |
| TC-153 | Buyer cancels a pending COD order | E2E | Playwright | Web | P1 | `orderService.cod.integration.test.ts` | COD cancel shares the atomic claim; E2E shows dialog and result. Shift-left review 2026-11-28: the API leg is dropped and the journey stays E2E; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `orderService.cod.integration.test.ts` |
| TC-154 | Cancel is unavailable once the seller accepts; "Keep Order" cancels nothing | Component | Vitest (component) | Web | P1 | `canBuyerCancel` in `orderPayment.ts` | Button visibility is a pure function; keep one E2E for the dialog. Shift-left review 2026-11-28: moved from Unit; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `utils/orderPayment.test.ts` (canBuyerCancel) |
| TC-155 | Seller accepts a pending card order — payment is captured | Multi | Vitest (integration) + Playwright-API + Playwright | Web | P0 | `orderAcceptance.integration.test.ts`, `orderCapture.integration.test.ts` | Capture of exactly the held amount is money-critical; S5 needs one E2E |  | Candidate: the two integration files |
| TC-156 | Seller sees the acceptance deadline only while the order is pending | Unit | Vitest | Web | P2 | `utils/sellerAcceptance.ts`, `acceptanceDeadline` | Pure deadline presentation | yes | Candidate: `sellerAcceptance.test.ts`, `orderPayment.test.ts` |
| TC-157 | Seller cancels a pending card order with a reason — hold released, buyer sees why | Integration | Vitest (integration) | Web | P0 | `sellerCancellation.integration.test.ts`; `seller-cancel-*` ids | Release + audit fields are backend; S6 needs one E2E. Shift-left review 2026-11-28: moved from Multi; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `sellerCancellation.integration.test.ts` |
| TC-158 | Seller pending cancellation needs a valid reason | Component | Vitest (component) | Web | P1 | `PUT /api/seller/orders/:id/status` (TC-210) | Reason rule (1–1000) is server-enforced; dialog message is covered by the mobile/web unit tests. Shift-left review 2026-11-28: moved from API; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `sellerCancellation.integration.test.ts`, `services/sellerService.test.ts` |
| TC-159 | Seller cancels a pending COD order without any Stripe request | Integration | Vitest (integration) | Web | P1 | `sellerCancellation.integration.test.ts` (COD) | Zero-Stripe-call guarantee is backend; E2E confirms the UI path. Shift-left review 2026-11-28: moved from Multi; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `sellerCancellation.integration.test.ts` |
| TC-160 | Seller cannot cancel from shipped, and cannot cancel card orders after pending | Unit | Vitest + Playwright-API | Web | P1 | `canSellerCancel`; `VALID_TRANSITIONS` | Visibility is pure; the rule itself is API (TC-212) | yes | Candidate: `orderPayment.test.ts`, `sellerTransitions.test.ts` |
| TC-161 | Refund request is offered for a delivered card order inside the 7-day window | Component | Vitest + RTL | Web | P1 | `RefundRequestPanel.tsx`; `GET /refund-eligibility` | Panel states are component logic; eligibility is API (TC-214) | yes | Candidate: `components/orders/RefundRequestPanel.test.tsx` |
| TC-162 | Buyer submits a partial refund request | Integration | Vitest (integration) | Web | P0 | `refundRequest.integration.test.ts`, `refundAllocation.test.ts` | Server-side amount allocation is money-critical; S7 needs one E2E. Shift-left review 2026-11-28: moved from Multi; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `refundRequest.integration.test.ts`, `refundAllocation.test.ts`, `RefundRequestForm.test.tsx` |
| TC-163 | Refund form validation | Component | Vitest + RTL | Web | P1 | `RefundRequestForm.tsx` | Form validation is component logic | yes | Candidate: `RefundRequestForm.test.tsx`, `refundValidators.test.ts` |
| TC-164 | Seller approves a refund request — refund settles | E2E | Playwright | Web | P0 | `deliveredRefund.integration.test.ts`; `refund-group-*` | Settlement and aggregates are backend; S7 needs one E2E (Stripe test mode). Shift-left review 2026-11-28: the API leg is dropped and the journey stays E2E; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `deliveredRefund.integration.test.ts`, `RefundRequestReview.test.tsx` |
| TC-165 | Seller rejects a refund request with a required explanation | Integration | Vitest (integration) | Web | P1 | `RefundRequestReview.tsx` | Reject-needs-reason is component state; API leg TC-224. Shift-left review 2026-11-28: moved from Component; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `components/seller/RefundRequestReview.test.tsx` |
| TC-166 | Only one active request per order; a second request follows resolution | Integration | Vitest (integration) | Web | P1 | `POST /api/orders/:id/refund-requests` (TC-218) | Active-request rule is server-side. Shift-left review 2026-11-28: moved from API; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `refundRequest.integration.test.ts` |
| TC-167 | Shipping is refunded only with the last paid unit for a seller-fault reason | Unit | Vitest | Web | P2 | `refundShipping.ts`; `utils/refund.ts` `refundShippingQuote` | Pure rule over reason and selection | yes | Candidate: `refundShipping.test.ts`, `utils/refund.test.ts` |
| TC-168 | Refund chips and order tabs reflect refund state | Component | Vitest + RTL | Web | P1 | `RefundChip`, `OrderRefundBadge`, `utils/orderTabs.ts` | Presentation and tab filter are pure/component logic | yes | Candidate: `RefundPresentation.test.tsx`, `OrderRefundBadge.test.tsx`, `RefundItemMark.test.tsx`, `orderTabs.test.ts`, `refund.test.ts` |
| TC-169 | Refund is unavailable when the order is not eligible | Component | Vitest (component) | Web | P1 | `refund-eligibility` reasons (TC-215, TC-219) | Ineligibility is a server decision; UI text is covered by `refund.test.ts`. Shift-left review 2026-11-28: moved from API; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `refundEligibility.integration.test.ts` |
| TC-170 | Seller Return/Refund tab groups requests and shows a badge | Component | Vitest + RTL | Web | P2 | `RefundRequestReview.tsx` groups and badge | Grouping is component logic | yes | Candidate: `RefundRequestReview.test.tsx` |
| TC-171 | Offline banner appears when the connection drops | Component | Vitest + RTL | Web | P2 | `OfflineBanner.tsx`, `useOnlineStatus` | Small component; Playwright `setOffline` optional | yes | None |
| TC-400 | An expired checkout is not resumed and its stored attempt is cleared | Unit | Vitest | Web | P2 | `checkoutAttempt` storage; `Checkout.tsx` resume effect; `GET /api/checkout/sessions/:id` | Edge case of the resume rule in TC-151; the page logic is one small effect, so a Vitest test of it is a candidate. Shift-left review 2026-11-28: moved from E2E; see `shift-left-review-checkout.md`. | yes | Exists (tagged): `web/buyer/card-checkout-authorization.spec.ts` (test TC-400) |
| TC-500 | The Stripe card field renders on the payment step | E2E | Playwright (Stripe test mode) | Web | P2 | `payment-section`; the Stripe card frame | UI state of the payment step; TC-024 and TC-143 depend on it | | Exists (tagged): `web/buyer/checkout.spec.ts` (test TC-500) |
| TC-501 | The "Inspect before you pay" note shows under Cash on Delivery at checkout, and only then | Multi | Vitest (component) + Playwright (1 check) | Web | P2 | `cod-inspect-notice`, `payment-option-cod`; `CashOnDeliveryNotice`, `Checkout.tsx` | The wording is a component test; "only under Cash on Delivery" is a condition in `Checkout.tsx`, so one assertion inside TC-022 (shown for Cash on Delivery, hidden for a card) proves it | | Exists: `CashOnDeliveryNotice.test.tsx` (the wording); the condition has no test |
| TC-503 | A delivered Cash on Delivery order shows the "Inspect before you pay" note instead of the refund policy | Component | Vitest (component) | Web | P2 | `cod-inspect-notice`, `RefundRequestPanel` | A props-driven panel; the rule itself is TC-313 | | Exists: `RefundRequestPanel.test.tsx` ("is not shown for Cash on Delivery orders"), `CashOnDeliveryNotice.test.tsx` |

### 4c-2. Mobile (TC-172–189, TC-401, TC-502, TC-504)

| ID | Scenario | Final layer | Tool | Platform | Priority | Source | Rationale | Override | Existing coverage |
|----|----------|-------------|------|----------|----------|--------|-----------|----------|-------------------|
| TC-172 | Save a new address at checkout (mobile) | Component | flutter_test (widget) | Mobile | P1 | `orders_checkoutNewAddressOption`; save toggle (key missing) | Cross-screen; needs a key on the toggle. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes | None |
| TC-173 | Edit a saved address (mobile) | Component | flutter_test (widget) | Mobile | P1 | address bottom sheet (keys missing) | Sheet is private to `profile_screen.dart`. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes | None |
| TC-174 | Deleting a saved address asks for confirmation (mobile) | Component | flutter_test (widget) | Mobile | P2 | delete confirm dialog (key missing) | Parity record vs web TC-141. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes | None |
| TC-175 | Payment Methods screen — list, set default, delete a card (mobile) | Component | flutter_test (widget) | Mobile | P1 | `payment_methods_screen.dart` | Needs real saved cards; no widget test exists. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes | None |
| TC-176 | Card checkout reserves the amount and explains it (mobile) | Component | flutter_test (widget) | Mobile | P0 | `payment_bloc_checkout_session_test.dart`; `keys.orders.paymentSubmitButton` | Session payload and bloc are unit-testable; one Patrol per card mode. Shift-left review 2026-11-30 (mobile): moved from Multi; see `shift-left-review-mobile.md`. | yes | Partial (opt-in local, passed 2026-11-08): covered by the Patrol tests TC-097 (new card), TC-096 (saved card) and TC-083 (one hold per seller); the separate TC-176 test files were removed as duplicates. Candidate: `payment_bloc_checkout_session_test.dart`, `checkout_session_payload_test.dart` |
| TC-177 | Declined card places no order (mobile) | Integration | Vitest (integration) | Mobile | P1 | `payment_bloc.dart` error state | Decline handling is bloc logic; no E2E needed beyond TC-146. Shift-left review 2026-11-28: moved from Component; see `shift-left-review-checkout.md`. | yes | Candidate: `payment_bloc_test.dart` |
| TC-178 | 3-D Secure card on mobile | Manual | Manual | Mobile | P1 | Stripe native 3DS sheet | Open item M4: no Patrol flow; native sheet |  | None |
| TC-179 | Buyer order detail shows payment notices (mobile) | Component | flutter_test | Mobile | P1 | `order_payment_notice.dart`, `order_payment_notice_card.dart` | Notice mapping is pure | yes | Candidate: `order_payment_notice_test.dart`, `order_payment_notice_card_test.dart`, `cancelled_by_seller_notice_test.dart`. Patrol `local_charged_payment_notice_test.dart` (opt-in local, id in the test title) reads 1 of the 9 titles |
| TC-180 | Buyer cancels a pending order (mobile) | E2E | Patrol | Mobile | P0 | `orders_cancelOrderButton` (exists); TC-205 | API proves release/restore; Patrol proves the dialog. Shift-left review 2026-11-28: the API leg is dropped and the journey stays E2E; see `shift-left-review-refunds-cancellations.md`. | yes | Partial (opt-in local, id in the test title): `local_buyer_cancels_order_test.dart` cancels a card order and reads "Reservation released"; "Keep order", the reason and COD are not covered |
| TC-181 | No cancel after the seller accepts (mobile) | Component | flutter_test | Mobile | P2 | `OrderEntity` cancel eligibility | Visibility rule; no separate journey | yes | Candidate: `order_model_payment_test.dart` (verify) |
| TC-182 | Seller accepts a pending card order (mobile) | E2E | Patrol | Mobile | P0 | `seller_acceptOrderButton_<id>`, `seller_acceptDeadlineText_<id>` | Widget tests cover states; one Patrol is the S5 mobile leg. Shift-left review 2026-11-30 (mobile): moved from Multi; see `shift-left-review-mobile.md`. | yes | Partial (opt-in local, id in the test title): `local_seller_accepts_order_test.dart` accepts and waits for capture, without the deadline or charging-state checks. Candidate: `seller_dashboard_accept_test.dart`, `seller_acceptance_test.dart` |
| TC-183 | Seller cancels a pending order with a required reason (mobile) | Component | flutter_test (widget) | Mobile | P0 | `seller_cancelOrderButton_<id>`, `seller_cancelReasonField` | Dialog validation is widget-level; one Patrol is the S6 mobile leg. Shift-left review 2026-11-28: moved from Multi; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `seller_dashboard_cancel_test.dart`, `seller_cancellation_test.dart`, `seller_bloc_cancel_test.dart` |
| TC-184 | Cancel is hidden when the seller may not cancel (mobile) | Component | flutter_test | Mobile | P2 | `SellerOrderData.canCancel` | Pure visibility rule | yes | Candidate: `seller_cancellation_test.dart` |
| TC-185 | Buyer requests a refund for a delivered order (mobile) | Component | flutter_test (widget) | Mobile | P0 | `refunds/presentation/refund_request_panel.dart` (keys missing) | Form states are widget-level; one Patrol is the S7 mobile leg. Shift-left review 2026-11-28: moved from Multi; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `refund_request_form_test.dart`, `refund_widgets_test.dart`, `refund_bloc_test.dart` |
| TC-186 | Seller approves or rejects a refund request (mobile) | Component | flutter_test (widget) | Mobile | P0 | `refund_review_panel.dart` (keys missing) | Decision UI is widget-level; one Patrol for S7. Shift-left review 2026-11-28: moved from Multi; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `seller_dashboard_refund_tab_test.dart`, `refund_lists_scroll_test.dart` |
| TC-187 | Return/Refund tab and Complete tab behaviour (mobile) | Component | flutter_test | Mobile | P1 | `ordersForTab`, `orders_screen.dart` tabs | Tab filter is pure | yes | Candidate: `order_tabs_test.dart`, `orders_screen_tabs_test.dart` |
| TC-188 | Offline banner (mobile) | Component | flutter_test + Manual | Mobile | P2 | `ConnectivityCubit`, `offline_banner.dart` | Cubit and banner are unit-testable; airplane-mode check stays manual | yes | None |
| TC-189 | Interrupted card checkout resumes (mobile) | Integration | Vitest (integration) | Mobile | P2 | `checkout_attempt_store.dart` | Kill/restart timing; store logic is covered indirectly. Shift-left review 2026-11-28: moved from Manual; see `shift-left-review-checkout.md`. | yes | Candidate: `payment_bloc_checkout_session_test.dart` (indirect) |
| TC-401 | An order the seller never accepted shows "Reservation released" (mobile) | Component | flutter_test (widget) | Mobile | P2 | `orders_paymentNoticeTitle_<title>`, `orders_orderCard_<id>`; the rule itself is TC-203 | The deadline rule is TC-203 and its integration tests; this is only the buyer's view of the result. It needs an order past its deadline, so it stays an opt-in local run. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes | Partial (opt-in local, id in the test title): `local_expired_order_notice_test.dart` |
| TC-502 | The "Inspect before you pay" note shows under Cash on Delivery at checkout, and only then (mobile) | Component | flutter_test (widget) | Mobile | P2 | `CashOnDeliveryNoticeCard` in `checkout_screen.dart` | A widget with no server; the same wording as web | | Exists: `cash_on_delivery_notice_test.dart` (the wording); the condition has no test |
| TC-504 | A delivered Cash on Delivery order shows the "Inspect before you pay" note instead of the refund policy (mobile) | Component | flutter_test (widget) | Mobile | P2 | `CashOnDeliveryNoticeCard` in `refund_request_panel.dart` | A widget with no server; the rule itself is TC-313 | | Exists: `refund_cod_panel_test.dart`, `cash_on_delivery_notice_test.dart` |

### 4c-3. API (TC-190–316)

| ID | Scenario | Final layer | Tool | Platform | Priority | Source | Rationale | Override | Existing coverage |
|----|----------|-------------|------|----------|----------|--------|-----------|----------|-------------------|
| TC-190 | Saved address create, update, default and delete | API | Playwright-API | API | P1 | `/api/auth/saved-addresses` | Contract and default rule |  | None |
| TC-191 | Saved address requires street and city | API | Playwright-API | API | P2 | `/api/auth/saved-addresses` | Validation |  | None |
| TC-192 | Saved addresses and cards are scoped to their owner | API | Playwright-API | API | P0 | `/api/auth/saved-addresses/:id`, `/payment-methods/:id` | Ownership (IDOR) |  | None |
| TC-193 | Card order through the old endpoint is refused with 426 | API | Playwright-API + Vitest | API | P0 | `checkoutFlowGuard.ts` `rejectLegacyCardOrder` | Guard unit-tested; API proves wiring on the route |  | Exists (tagged, partly): `api/stripe-webhook.api.spec.ts` (test TC-295, credit-card under both flows); unit: `middleware/__tests__/checkoutFlowGuard.test.ts` |
| TC-194 | Client-trusted payment intent is refused with 426 | Unit | Vitest | API | P0 | `rejectLegacyCardIntent` | Same guard on `create-intent`. Shift-left review 2026-11-28: moved from API; see `shift-left-review-checkout.md`. | yes | Candidate: `checkoutFlowGuard.test.ts` |
| TC-195 | Checkout session prices from the server, never from the client | Integration | Vitest (integration) | API | P0 | `checkoutPricing.ts`, `checkoutRequestValidation.ts` | Pricing is pure; API proves the client cannot override. Shift-left review 2026-11-28: moved from Multi; see `shift-left-review-checkout.md`. | yes | Candidate: `checkoutPricing.test.ts`, `checkoutRequestValidation.test.ts` |
| TC-196 | Checkout session is idempotent | Multi | Vitest (integration) + Playwright-API (1 smoke) | API | P1 | `checkoutService.integration.test.ts` | Idempotency needs real transactions; one API replay. Shift-left review 2026-11-28: now integration plus one API smoke; see `shift-left-review-checkout.md`. | yes | Candidate: `checkoutService.integration.test.ts`, `checkoutFinalization.integration.test.ts` |
| TC-197 | Checkout sessions and saved cards are owner-only | Integration | Vitest (integration) | API | P0 | `checkoutRoutes.ts` owner checks | IDOR on sessions and saved cards. Shift-left review 2026-11-28: moved from API; see `shift-left-review-checkout.md`. | yes | Candidate: `checkoutSessionRead.integration.test.ts`, `checkoutController.test.ts` |
| TC-198 | Insufficient stock aborts the whole session | API | Playwright-API | API | P1 | `POST /api/checkout/sessions` stock | Extends TC-056 to sessions |  | Candidate: `checkoutCompensation.integration.test.ts` |
| TC-199 | Seller accept captures exactly the held amount | Multi | Vitest (integration) + Playwright-API | API | P0 | `orderCapture.integration.test.ts` | Exact-amount capture; API in Stripe test mode |  | Candidate: `orderCapture.integration.test.ts`, `orderAcceptance.integration.test.ts` |
| TC-200 | Repeat or late accept returns 409 `order_not_pending` | API | Playwright-API | API | P1 | `orderAcceptance.ts` `order_not_pending` | Status code and code string |  | Candidate: `orderAcceptance.test.ts` |
| TC-201 | Another seller cannot accept or cancel the order | API | Playwright-API | API | P0 | `not_order_seller` | Seller IDOR |  | Candidate: `orderAcceptance.integration.test.ts` |
| TC-202 | Accept after the deadline is refused | Integration | Vitest | API | P1 | `orderAcceptance.integration.test.ts` (clock control) | Needs a controlled clock, which the integration suite has; downgraded from Blocked because the harness exists | yes | Candidate: `orderAcceptance.integration.test.ts` |
| TC-203 | Unaccepted orders are cancelled automatically at the deadline | Integration | Vitest | API | P1 | `acceptanceScanner.integration.test.ts` | Scanner and catch-up need real DB state; keep a manual run with a short interval | yes | Candidate: `acceptanceScanner.integration.test.ts` |
| TC-204 | Accept racing cancel has exactly one winner | Integration | Vitest | API | P1 | `orderCancellation.integration.test.ts`, `orderAcceptance.integration.test.ts` | Races need controlled concurrency; not reproducible through HTTP | yes | Candidate: both files |
| TC-205 | Buyer cancels a pending order; the result is idempotent | Multi | Vitest (integration) + Playwright-API (1 smoke) | API | P0 | `PUT /api/orders/:id/status` | Idempotency + release; API in Stripe test mode. Shift-left review 2026-11-28: now integration plus one API smoke; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `orderCancellation.integration.test.ts`, `orderService.cod.integration.test.ts` |
| TC-206 | Buyer cancel after acceptance is a conflict | Integration | Vitest (integration) | API | P0 | `cancellation_conflict` | Extends TC-033 for the new flow. Shift-left review 2026-11-28: moved from API; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `orderCancellation.integration.test.ts` |
| TC-207 | Buyer cancel reason is limited to 500 characters | Unit | Vitest | API | P2 | `invalid_cancel_reason` (500) | Validation. Shift-left review 2026-11-28: moved from API; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `controllers/__tests__/*` |
| TC-208 | Buyer cannot cancel someone else's order | Integration | Vitest (integration) | API | P0 | `PUT /api/orders/:id/status` 403 | Ownership. Shift-left review 2026-11-28: moved from API; see `shift-left-review-refunds-cancellations.md`. | yes | None |
| TC-209 | Seller cancels a pending order — 200 with the payment operation | Multi | Vitest (integration) + Playwright-API (1 smoke) | API | P0 | `sellerCancellation.integration.test.ts` | Response envelope + audit fields. Shift-left review 2026-11-28: now integration plus one API smoke; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `sellerCancellation.integration.test.ts` |
| TC-210 | Seller cancel validation and ownership errors | Integration | Vitest (integration) | API | P1 | `invalid_cancel_reason`, `not_order_seller`, `order_not_found` | Status codes. Shift-left review 2026-11-28: moved from API; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `sellerCancellation.integration.test.ts` |
| TC-211 | Seller cancel conflicts and unsupported order shapes | Integration | Vitest | API | P1 | `sellerCancellation.integration.test.ts` | Legacy-shaped and no-`sellerId` orders cannot be built through the public API | yes | Candidate: `sellerCancellation.integration.test.ts` |
| TC-212 | Seller cannot cancel a shipped order | Unit | Vitest | API | P1 | `VALID_TRANSITIONS` | Rule change; unit exists. Shift-left review 2026-11-28: moved from API; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `sellerTransitions.test.ts` |
| TC-213 | `canSellerCancelPending` is derived by the server | Unit | Vitest | API | P1 | `canSellerCancelPending` in `GET /api/seller/orders` | Server-derived capability. Shift-left review 2026-11-28: moved from API; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `controllers/__tests__/sellerController.test.ts` |
| TC-214 | Refund eligibility for a delivered, captured card order | Multi | Vitest (integration) + Playwright-API (1 smoke) | API | P0 | `refundEligibility.integration.test.ts` | Allocation sums + API envelope. Shift-left review 2026-11-28: now integration plus one API smoke; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `refundEligibility.integration.test.ts`, `refundAllocation.test.ts` |
| TC-215 | Ineligible refund reasons | Integration | Vitest | API | P1 | `refundEligibility.integration.test.ts` | Most reasons need seeded states (old delivery date, review-needed) that the API cannot create | yes | Candidate: `refundEligibility.integration.test.ts` |
| TC-216 | Refund request body validation | Unit | Vitest | API | P1 | `refundValidators.ts` | Request-body rules are pure; one API smoke is enough | yes | Candidate: `validators/__tests__/refundValidators.test.ts` |
| TC-217 | Refund request idempotency | Integration | Vitest (integration) | API | P1 | `refundRequest.integration.test.ts` | Idempotency needs real storage; one API replay. Shift-left review 2026-11-28: moved from Multi; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `refundRequest.integration.test.ts` |
| TC-218 | One unresolved refund request per order | Integration | Vitest (integration) | API | P1 | `refund_conflict` | Active-request rule. Shift-left review 2026-11-28: moved from API; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `refundRequest.integration.test.ts` |
| TC-219 | Refunds can be switched off | Integration | Vitest | API | P1 | `deliveredRefundsEnabled()`; `delivered_refunds_disabled` | Needs a backend started with the flag off; config and controller are unit/integration-testable | yes | Candidate: `config/__tests__/checkout.test.ts`, `refundRequestController.test.ts` |
| TC-220 | Refund amount is never taken from the client | Integration | Vitest (integration) | API | P0 | `refundAllocation.ts` | Allocation math is unit; API proves tampered input is ignored. Shift-left review 2026-11-28: moved from Multi; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `refundAllocation.test.ts`, `refundRequest.integration.test.ts` |
| TC-221 | Buyer isolation on refund endpoints | Integration | Vitest (integration) | API | P0 | `/api/orders/:id/refund-*` | Buyer IDOR. Shift-left review 2026-11-28: moved from API; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `refundRequestController.test.ts` |
| TC-222 | Seller isolation and role checks on refund decisions | Integration | Vitest (integration) | API | P0 | `/api/seller/refund-requests*` | Seller IDOR and role. Shift-left review 2026-11-28: moved from API; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `sellerOrderRefunds.integration.test.ts` |
| TC-223 | Approve starts one refund; repeat and races converge | Integration | Vitest (integration) | API | P0 | `deliveredRefund.integration.test.ts` | Races/duplicates need integration; API in Stripe test mode. Shift-left review 2026-11-28: moved from Multi; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `deliveredRefund.integration.test.ts` |
| TC-224 | Rejection needs an explanation | Unit | Vitest | API | P1 | `refundValidators.ts` decide rules | Validation unit + status code at API. Shift-left review 2026-11-28: moved from Multi; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `refundValidators.test.ts` |
| TC-225 | A refund does not undo fulfillment | API | Playwright-API | API | P1 | order after settled refund | State assertions across order, product, coupon |  | Candidate: `deliveredRefund.integration.test.ts` |
| TC-226 | Seller refund list pagination and filters | Integration | Vitest (integration) | API | P2 | `sellerRefundListRules` | Query rules are pure. Shift-left review 2026-11-28: moved from Unit; see `shift-left-review-refunds-cancellations.md`. | yes | Candidate: `refundValidators.test.ts` |
| TC-227 | Delivery records `deliveredAt` and the 7-day deadline on every path | Multi | Vitest (integration) + Playwright-API | API | P1 | `orderDelivery.ts`, `jobs/autoCompleteOrders.ts` | Three delivery paths; the auto-complete path needs the job harness |  | Candidate: `orderDelivery.integration.test.ts`, `jobs/__tests__/autoCompleteOrders.test.ts` |
| TC-228 | API documentation is served outside production only | Unit | Vitest | API | P2 | `swagger.ts`, `swaggerUi.ts` (`npm run test:contracts`) | Contract tests already guard drift | yes | Candidate: `config/__tests__/swagger.test.ts`, `swaggerUi.test.ts` |
| TC-229 | Stripe webhook rejects an invalid signature | API | Playwright-API | API | P1 | `paymentController.ts` signature check | Security |  | Exists (tagged): `api/stripe-webhook.api.spec.ts` (test TC-229, wrong signature only); unit: `paymentController.test.ts` |
| TC-230 | Payment events never advance fulfillment | Integration | Vitest | API | P1 | `checkoutWebhook.integration.test.ts`, `stripeInboxWorker.integration.test.ts` | Needs signed events; integration suite has them; downgraded from Blocked because the harness exists | yes | Candidate: both files |
| TC-231 | Draft (`awaiting_payment`) orders stay hidden | Integration | Vitest (integration) | API | P1 | `orderVisibility.ts` | Visibility rule is unit; API proves routes honour it. Shift-left review 2026-11-28: moved from Multi; see `shift-left-review-checkout.md`. | yes | Candidate: `orderVisibility.test.ts`, `orderVisibility.integration.test.ts` |
| TC-232 | Login returns a token for valid credentials | API | Playwright-API | API | P0 | `POST /api/auth/login`; `auth.api.spec.ts` | Contract and token issue; also the shared proof for web TC-001 and mobile TC-067 | | Exists (tagged): `api/auth.api.spec.ts` |
| TC-233 | Login rejects an invalid password | API | Playwright-API | API | P1 | `POST /api/auth/login` → 401 | Status code and no token; the spec asserts any status >= 400, tighten to 401 | | Exists (tagged): `api/auth.api.spec.ts` |
| TC-234 | `GET /api/auth/me` returns the logged-in user | API | Playwright-API | API | P1 | `GET /api/auth/me` | Authenticated read; the no-token case is TC-132 | | Exists (tagged): `api/auth.api.spec.ts` |
| TC-235 | Validate returns the discount for a valid percentage coupon | API | Playwright-API | API | P1 | `POST /api/coupons/validate` | Contract and amount | | None |
| TC-236 | Percentage discount is capped by `maxDiscount` | Multi | Vitest + Playwright-API | API | P1 | `couponDiscountFor` in `checkoutPricing.ts` | Cap math is pure and shared with checkout; one API check that validate agrees | | None (`couponDiscountFor` has no direct unit test) |
| TC-237 | Fixed coupon never discounts more than the order amount | Multi | Vitest + Playwright-API | API | P1 | `couponDiscountFor`; `validateCoupon` | Rule is pure; the validate endpoint disagrees with it today (open mismatch) | | None |
| TC-238 | Unknown voucher code is rejected | API | Playwright-API | API | P1 | `validateCoupon` 404 | API leg of web TC-020 | | None |
| TC-239 | Inactive voucher is rejected | API | Playwright-API | API | P1 | `validateCoupon` 400 | Status and message | | None |
| TC-240 | Expired voucher is rejected | API | Playwright-API | API | P1 | `validateCoupon` 400 | The create endpoint accepts a past date, so no clock control is needed | | None |
| TC-241 | Voucher that reached its usage limit is rejected | API | Playwright-API | API | P1 | `usageLimit`, `usedCount` | Needs one order first (TC-252) | | None |
| TC-242 | A voucher cannot be used with another seller | API | Playwright-API | API | P1 | `code` + `sellerId` lookup | Cross-seller isolation | | None |
| TC-243 | Validate needs a code, a seller id and a token | API | Playwright-API | API | P2 | `validateCoupon` 400/401 | Input and auth | | None |
| TC-244 | Validate without an order amount skips the minimum check | API | Playwright-API | API | P2 | `validateCoupon` | Documents current behaviour; needs a decision | | None |
| TC-245 | Malformed seller id is handled without a server error | API | Playwright-API | API | P3 | Mongoose cast on `sellerId` | Probably 500 today; verify first | | None |
| TC-246 | Seller creates a coupon; the code is stored upper case | API | Playwright-API | API | P1 | `POST /api/coupons/seller` | Contract and normalisation | | None |
| TC-247 | Coupon creation validation and duplicate codes | API | Playwright-API | API | P1 | `createCoupon` 400/409 | Validation and uniqueness | | None |
| TC-248 | A buyer cannot manage coupons | API | Playwright-API | API | P0 | `requireSeller` on `/seller` routes | Role enforcement (extends TC-135) | | None |
| TC-249 | A seller cannot change or delete another seller's coupon | API | Playwright-API | API | P0 | `updateCoupon`, `deleteCoupon` | Ownership (extends TC-054) | | None |
| TC-250 | Seller updates and deletes their own coupon | API | Playwright-API | API | P2 | `PUT/DELETE /api/coupons/seller/:id` | Allowed-field list and delete | | None |
| TC-251 | Available vouchers list only returns usable coupons | API | Playwright-API | API | P1 | `getAvailableCoupons` | Filters and sort are server-side | | None |
| TC-252 | An applied coupon discounts the order and counts one use | API | Playwright-API | API | P1 | `POST /api/orders`; `orderService.ts` `usedCount` | Money rule; the session flow reserves capacity (see TC-205) | | Candidate: `orderService.cod.integration.test.ts` |
| TC-253 | Out-of-range coupon values are rejected | Multi | Vitest + Playwright-API | API | P2 | model validators; `couponDiscountFor` | Limits are model/pricing rules; API shows the status code | | None |
| TC-254 | Order creation requires authentication | API | Playwright-API | API | P1 | `POST /api/orders` 401 | Auth guard | | None |
| TC-255 | Order creation rejects an invalid body | Unit | Vitest | API | P1 | `createOrderRules`; Order model validation | Validator messages; address and payment-type checks need verifying. Shift-left review 2026-11-28: moved from API; see `shift-left-review-checkout.md`. | yes | None (no validator test found) |
| TC-256 | Unknown product or variant returns 404 and changes nothing | Integration | Vitest (integration) | API | P1 | `createOrders` 404s | Status plus "nothing changed" assertions. Shift-left review 2026-11-28: moved from API; see `shift-left-review-checkout.md`. | yes | None |
| TC-257 | Delivery option and seller shipping settings set the fee | Multi | Vitest + Playwright-API | API | P1 | `computeSellerTotals` in `checkoutPricing.ts` | Resolution order and fee table are pure; API proves the wiring | | Exists (tagged): `api/orders.api.spec.ts`; unit: `checkoutPricing.test.ts` |
| TC-258 | Variant order uses the variant's price, discount and attributes | Multi | Vitest + Playwright-API | API | P1 | `priceLine` | Pure price rule; API proves variant stock and stored attributes | | Candidate: `checkoutPricing.test.ts` |
| TC-259 | An unknown or ineligible coupon code does not block the order | API | Playwright-API | API | P2 | `applyCoupon` | Documents silent fallback; needs a decision | | None |
| TC-260 | Placing an order deducts stock and counts the sale; cancelling restores stock | API | Playwright-API | API | P1 | `createOrders`, `cancelOrderAsBuyer` | Cross-resource assertions (order, product) | | Candidate: `orderService.cod.integration.test.ts`, `orderCancellation.integration.test.ts` |
| TC-261 | Ordered items leave the server cart; other items stay | API | Playwright-API | API | P2 | `createOrders` cart `$pull` | Legacy path removes by product id (verify variants) | | None |
| TC-262 | A COD order starts pending with the acceptance fields set | Integration | Vitest (integration) | API | P1 | `createOrders` acceptance block | Shape under both `CHECKOUT_FLOW` values. Shift-left review 2026-11-28: moved from API; see `shift-left-review-checkout.md`. | yes | Candidate: `orderService.cod.integration.test.ts` |
| TC-263 | No free-shipping boundary at $50 | Unit | Vitest | API | P1 | `computeSellerTotals`; `orders.api.spec.ts` | $49.99, $50 and $99 all pay 9.99; asserted by the unit tests (the API cannot create the product) | | Candidate: `checkoutPricing.test.ts` |
| TC-264 | The limit resets after the window | API | Playwright-API | API | P2 | `POST /api/auth/login`, `Retry-After` | Takes about a minute; tag slow and run alone in low-limit mode | | None |
| TC-265 | A limit set to 0 disables rate limiting | API | Playwright-API | API | P2 | `server.ts` `authMax`/`apiMax` (0 becomes Infinity) | Needs a backend started with 0; separate run | | None |
| TC-266 | Checkout routes are rate limited like other API routes | API | Playwright-API | API | P2 | `/api/checkout` behind `apiLimiter` | Headers always; 429 in low-limit mode | | None |
| TC-267 | Payments routes, the Stripe webhook and health are never rate limited | API | Playwright-API | API | P1 | `/api/payments`, `/health` | Stripe retries must never be blocked; low-limit mode | | Candidate: `api/stripe-webhook.api.spec.ts` (invalid signature only) |
| TC-268 | All auth routes share one bucket, including profile, addresses and cards | API | Playwright-API | API | P2 | `authLimiter` on `/api/auth` | Low-limit mode; records a product risk | | None |
| TC-269 | A spoofed forwarding header cannot bypass the limit | API | Playwright-API | API | P1 | `configureTrustProxy` in `config/deployment.ts` | Security; low-limit mode, `TRUST_PROXY_HOPS` unset | | Candidate: `config/__tests__/deployment.test.ts` (trust-proxy parsing) |
| TC-270 | Behind the real proxy, separate clients get separate buckets | Manual | Manual | API | P1 | hosted host, `TRUST_PROXY_HOPS` | Needs two real clients behind the proxy | | None |
| TC-271 | The 429 response has a consistent body | API | Playwright-API | API | P3 | `TooManyRequests` in `config/swagger.ts` | Contract check; decide on a `code` first | | Candidate: `config/__tests__/swagger.test.ts` |
| TC-272 | Review endpoints require authentication | API | Playwright-API | API | P1 | `reviewRoutes.ts` (`protect` after the public list) | Auth guard per endpoint | | None |
| TC-273 | Create-review validation | API | Playwright-API | API | P1 | `createReview` 400s | Required fields and 1 to 5 rating | | None |
| TC-274 | Over-long or malformed values return a client error, not 500 | API | Playwright-API | API | P1 | `Review` model validators; controller catch | Probably 500 today; decide the expected result first | | None |
| TC-275 | A review needs the buyer's own delivered order that contains the product | API | Playwright-API | API | P1 | `createReview` order lookup | Ownership and eligibility, same message for every case | | None |
| TC-276 | A seller cannot review their own product | API | Playwright-API | API | P2 | `createReview` (no owner check) | Not enforced today; needs a decision | | None |
| TC-277 | Product rating and count follow the reviews | API | Playwright-API | API | P1 | `Review.aggregate` in `createReview` | Cross-resource assertion over several buyers | | None |
| TC-278 | Buyer edits their own review | API | Playwright-API | API | P1 | `PUT /api/reviews/:id` | Edit and recalculation | | None |
| TC-279 | A buyer cannot edit someone else's review | API | Playwright-API | API | P0 | `updateReview` ownership filter | IDOR, same 404 for missing and foreign | | None |
| TC-280 | The product review list is public, paged and newest first | API | Playwright-API | API | P1 | `getProductReviews` | Contract, order, privacy of reviewer fields | | None |
| TC-281 | Odd paging values and ids are handled safely | API | Playwright-API | API | P2 | `getProductReviews` paging | No cap on limit; negative page probably 500; verify | | None |
| TC-282 | `GET /api/reviews/check/:productId` reports whether the buyer reviewed | API | Playwright-API | API | P2 | `checkUserReview` | Caller-scoped flag | | None |
| TC-283 | Two simultaneous reviews create only one | API | Playwright-API | API | P2 | unique `(userId, productId)` index; `err.code === 11000` | Race decided by the index; `Promise.all` in one test | | None |
| TC-284 | Reviews cannot be deleted | API | Playwright-API | API | P3 | no `DELETE /api/reviews/:id` | Documents a doc/code mismatch; needs a decision | | None |
| TC-285 | Product ownership holds on both product route sets | API | Playwright-API | API | P1 | `/api/products/:id`, `/api/seller/products/:id` | Ownership (IDOR) on the second route set | | Candidate: `api/seller-access.api.spec.ts` (first set only) |
| TC-286 | More protected routes return 401 without a token | API | Playwright-API | API | P1 | route table across `*Routes.ts` | Extends TC-132; table-driven | | Candidate: `api/security.api.spec.ts` (TC-132, 5 routes) |
| TC-287 | Malformed, expired and foreign tokens are rejected | API | Playwright-API | API | P1 | `middleware/auth.ts`, `utils/jwt.ts` | Extends TC-133; the expired case needs a short `JWT_EXPIRES_IN` | | Candidate: `api/security.api.spec.ts` (TC-133, one variant) |
| TC-288 | A buyer is blocked from every seller-only route | API | Playwright-API | API | P0 | `requireSeller` on seller, coupon and product routes | Extends TC-053 and TC-135; table-driven | | Candidate: `api/security.api.spec.ts` (TC-135, 4 routes) |
| TC-289 | Signup validation | API | Playwright-API | API | P1 | `signupRules`, `signupUser` | Includes the 400-not-409 duplicate and enumeration decision | | Candidate: `api/security.api.spec.ts` (TC-136, one case) |
| TC-290 | Follow and unfollow update the counts and are idempotent | API | Playwright-API | API | P1 | `userService.followUser` (`$addToSet`) | Counts and idempotence | | None |
| TC-291 | Follow and unfollow with bad inputs | API | Playwright-API | API | P2 | `userService` id checks | Unfollow has no id check; verify | | Candidate: `api/users.api.spec.ts` (TC-113 only) |
| TC-292 | User search | API | Playwright-API | API | P2 | `userService.searchUsers` | Cap, self-exclusion, public fields | | None |
| TC-293 | Search text with regex characters is handled safely | API | Playwright-API | API | P2 | `searchUsers` `$regex` | Probably 500 on `(`; verify and fix by escaping | | None |
| TC-294 | Public profile, followers and following lists | API | Playwright-API | API | P2 | `getUserProfile`, `getFollowers`, `getFollowing` | Shape, `isFollowing`, inconsistent 404 | | None |
| TC-295 | A card order without a payment intent | API | Playwright-API | API | P0 | `rejectLegacyCardOrder`; `createOrders` mock-card path | Replaces the stale `TC-STRIPE-WH-02`; legacy gap needs a decision | | Exists (tagged): `api/stripe-webhook.api.spec.ts` (test TC-295, credit-card only) |
| TC-296 | A card order with an unconfirmed or reused payment intent | Multi | Vitest + Playwright-API | API | P1 | `orderService.createOrders` 402/409 | Stripe is mocked in the backend test; API needs real intents | | Candidate: `orderService.stripe.test.ts` |
| TC-297 | Error responses use one envelope | API | Playwright-API | API | P3 | `errorHandler`, `sendError`, limiter, webhook | Contract consistency; decide the target shape | | None |
| TC-298 | Health and root endpoints respond | API | Playwright-API | API | P1 | `GET /health`, `GET /` | Smoke | | Exists (tagged): `api/health.api.spec.ts` |
| TC-299 | Unknown routes return a JSON 404 | API | Playwright-API | API | P3 | `notFound` middleware | Error shape | | None |
| TC-300 | `/health` does not reflect the database | Manual | Manual | API | P3 | `GET /health` | Needs a stoppable test database | | None |
| TC-301 | A product with no shipping fee pays the same flat $9.99 on every platform | Unit | Vitest + flutter_test | API | P1 | `computeSellerTotals`; `utils/shipping.ts`; `seller_shipping.dart` | One rule in three codebases, asserted by a unit test in each (the API cannot create the product) | | Candidate: `checkoutPricing.test.ts`, `shipping.test.ts`, `seller_shipping_test.dart` |
| TC-302 | A buyer-pays product with no fee configured pays $9.99; an explicit 0 stays 0 | Unit | Vitest + flutter_test | API | P1 | `computeSellerTotals` buyer-pays branch | Pure fallback rule asserted by a unit test in each codebase (the API cannot create the product) | | Candidate: `checkoutPricing.test.ts`, `shipping.test.ts`, `seller_shipping_test.dart` |
| TC-303 | Shipping settings are required when a product is created or updated | Multi | Vitest + Playwright-API | API | P1 | `validateShippingSettings`; `sellerService`; `productController` | One rule shared by both product route sets; unit and API tests exist, an older product without settings can only be tested at unit level | | Exists (tagged): `api/seller-products.api.spec.ts`; unit: `validators/__tests__/shippingSettings.test.ts`, `services/__tests__/sellerProductShipping.test.ts` |
| TC-304 | Creating a product needs a name, description, price and category | API | Playwright-API | API | P1 | `POST /api/seller/products` | Controller check plus model trim; the wizards cannot send an empty required field, so only the API guards it | | Exists (tagged): `api/seller-products.api.spec.ts` |
| TC-305 | Optional product fields can be left out and get their defaults | API | Playwright-API | API | P2 | `POST /api/seller/products` | Defaults and the fixed field list; also proves the client cannot set `rating`, `soldCount` or `sellerId` | | Exists (tagged): `api/seller-products.api.spec.ts` |
| TC-306 | Creating a product rejects values outside the allowed range | API | Playwright-API | API | P1 | `POST /api/seller/products` | Model rules, one field at a time; includes the 200-character boundary of TC-058 | | Exists (tagged): `api/seller-products.api.spec.ts` |
| TC-307 | Updating a product needs no field, but a changed field must stay valid | API | Playwright-API | API | P1 | `PUT /api/seller/products/:id` | Update has no required field; the model rejects a blank or out-of-range value on save | | Exists (tagged): `api/seller-products.api.spec.ts` |
| TC-308 | Updating a product with an unknown, malformed or someone else's id | API | Playwright-API | API | P2 | `PUT /api/seller/products/:id` | Ownership is checked before the field rules; complements TC-054 and TC-285 | | Exists (tagged): `api/seller-products.api.spec.ts` |
| TC-309 | Malformed JSON in a product field returns 400 | API | Playwright-API | API | P2 | `POST/PUT /api/seller/products` | Fixed 2026-10-27: 400 `invalid_product_json`; unit tests exist | | Exists (tagged): `api/seller-products.api.spec.ts` |
| TC-310 | Empty strings for number fields are never turned into 0 | API | Playwright-API | API | P2 | `POST/PUT /api/seller/products` | Fixed 2026-10-27: an empty price or stock is rejected, a space-only description is rejected; unit tests exist | | Exists (tagged): `api/seller-products.api.spec.ts` |
| TC-311 | Leading and trailing spaces are trimmed before saving | API | Playwright-API | API | P2 | `POST/PUT /api/seller/products` | Model `trim` on text, tags and attribute values plus a validation hook for attribute keys; list values (category, delivery option) are rejected, not trimmed | | Exists (tagged): `api/seller-products.api.spec.ts`; unit: `models/__tests__/Product.test.ts` |
| TC-312 | Cancelling an order gives back stock, sold count and coupon use, once | Integration | Vitest (integration) | API | P1 | `restoreOrderReservations` in `orderCancellation.ts`; `PUT /api/orders/:id/status`, `PUT /api/seller/orders/:id/status` | One transaction gives back stock, sold count and coupon use under the atomic claim, and a repeat finds nothing to give back. Old-shape orders give back stock only (Open question 20); decide that before testing it | | Candidates (matched by topic): `orderCancellation.integration.test.ts`, `sellerCancellation.integration.test.ts`, `legacyPayments.integration.test.ts`; check each asserts stock, sold count and coupon use |
| TC-313 | A delivered Cash on Delivery order cannot be refunded in the app | Multi | Vitest (integration) + Playwright-API (1 smoke) | API | P1 | `getRefundEligibility` (`unsupported_payment`); `GET /api/orders/:id/refund-eligibility`, `POST /api/orders/:id/refund-requests` | The order of the reasons and the 409 are service rules; one API case proves the route and that the flag is checked first | | Candidates: `refundEligibility.integration.test.ts`, `refundRequest.integration.test.ts` |
| TC-314 | A refund for chosen units follows the order's own allocation of price, discount and tax | Integration | Vitest (integration) | API | P0 | `ensureRefundAllocation`, `refundableUnits`; `POST /api/orders/:id/refund-requests` | The allocation is stored with the order and the amounts come from it, never from the client; the arithmetic is already a unit test (scenario says Unit + Integration) | | Candidates: `refundAllocation.test.ts` (unit), `refundShipping.test.ts`, `refundRequest.integration.test.ts`, `deliveredRefund.integration.test.ts` |
| TC-315 | A unit already requested or refunded cannot be requested again, and the refunds never exceed the payment | Integration | Vitest (integration) | API | P1 | `submitRefundRequest` in `refundRequestService.ts` | One open request per order, units taken, the balance check and idempotency need stored state and a transaction | | Candidates: `refundRequest.integration.test.ts`, `refundEligibility.integration.test.ts`, `deliveredRefund.integration.test.ts` |
| TC-316 | A card order that is cancelled or expires never leaves a charge | Integration | Vitest (integration) | API | P0 | `cancelPendingOrder`, `releaseIntentOperation`; the three triggers (buyer, seller, deadline scanner) | Stripe is mocked: "never charged" is proved by the mock never receiving a capture and by the release being recorded (R5); the race with acceptance is TC-204 | | Candidates: `orderCancellation.integration.test.ts`, `sellerCancellation.integration.test.ts`, `acceptanceScanner.integration.test.ts`, `orderAcceptance.integration.test.ts` |

### 4d. Previously unassigned scenarios (23)

| ID | Scenario | Final layer | Tool | Platform | Priority | Source | Rationale | Override | Existing coverage |
|----|----------|-------------|------|----------|----------|--------|-----------|----------|-------------------|
| TC-099 | Variant checkout — insufficient stock (web) | Multi | Playwright-API + Playwright | Web | P1 | `POST /api/orders` variant stock | Stock rule at API (as TC-056); E2E for the message |  | None |
| TC-100 | Cart holds two variants of same product (web) | E2E | Playwright | Web | P1 | `cart-item-*` variant lines | Cart line identity needs the UI |  | None |
| TC-102 | Add to cart blocked without variant — mobile guard (Patrol) | Component | flutter_test (widget) | Mobile | P1 | add-to-cart guard on product detail | Overlaps TC-613; implement once. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes | None |
| TC-105 | Checkout with new card — variant product (web) | Trim | — | Web | P1 | `web/buyer/variant-checkout.spec.ts` | Variant + new card. Shift-left review 2026-11-28: **trim**; covered by TC-143 and TC-098. The test was removed on 2026-11-28. | yes | Exists: `variant-checkout.spec.ts` (tagged) |
| TC-106 | Checkout with saved card — variant product (web) | Trim | — | Web | P1 | `web/buyer/variant-checkout.spec.ts` | Variant + saved card. Shift-left review 2026-11-28: **trim**; covered by TC-144 and TC-098. The test was removed on 2026-11-28. | yes | Exists: `variant-checkout.spec.ts` (tagged) |
| TC-123 | Products page — navigate to next page loads different products | E2E | Playwright | Web | P1 | `Pagination.tsx` on `/products` | Server-side numbered pagination |  | None |
| TC-124 | Products page — category filter resets to page 1 | E2E | Playwright | Web | P1 | category filter resets page | Page-reset is UI state |  | None |
| TC-125 | Products page — sort change resets to page 1 | E2E | Playwright | Web | P1 | sort change resets page | Page-reset is UI state |  | None |
| TC-126 | Products page — count label shows total across all pages | E2E | Playwright | Web | P1 | count label | Display |  | None |
| TC-127 | Products page — pagination hidden when results fit on one page | E2E | Playwright | Web | P1 | pagination hidden on one page | Display |  | None |
| TC-128 | MyProducts page — navigate to next page | E2E | Playwright | Web | P1 | `/my-products` client-side pages | Paging maths covered by `pagedList.test.ts` |  | Candidate: `utils/pagedList.test.ts` |
| TC-129 | MyProducts page — category filter resets to page 1 | E2E | Playwright | Web | P1 | `/my-products` filter | Page-reset |  | Candidate: `pagedList.test.ts` |
| TC-130 | MyProducts page — next button disabled on last page | E2E | Playwright | Web | P1 | next disabled on last page | Display |  | Candidate: `pagedList.test.ts` |
| TC-131 | MyProducts page — pagination hidden when products fit on one page | E2E | Playwright | Web | P1 | pagination hidden | Display |  | Candidate: `pagedList.test.ts` |
| TC-132 | Protected routes return 401 with no token | API | Playwright-API | API | P1 | `security.api.spec.ts` | 401 on protected routes |  | Exists: `api/security.api.spec.ts` (tagged) |
| TC-133 | Tampered JWT returns 401 | API | Playwright-API | API | P1 | `security.api.spec.ts` | Tampered JWT |  | Exists (tagged) |
| TC-134 | Seller order list is scoped to own account (IDOR) | API | Playwright-API | API | P1 | `GET /api/seller/orders` | IDOR |  | Exists (tagged) |
| TC-135 | Buyer blocked from all key seller routes | API | Playwright-API | API | P1 | seller routes as buyer | 403 |  | Exists (tagged) |
| TC-136 | Weak password on signup returns 400 | API | Playwright-API | API | P1 | signup weak password | 400 |  | Exists (tagged) |
| TC-621 | Initial product list loads first 20 products | Unit | flutter test | Mobile | P1 | `keys.products.productList` | Divergent from web TC-123. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes | None |
| TC-622 | Scrolling to the bottom loads more products | Component | flutter_test (widget) | Mobile | P1 | `keys.products.productList` | Divergent from web TC-123. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes | None |
| TC-623 | Loading spinner visible while fetching more products | Component | flutter_test (widget) | Mobile | P1 | `keys.products.loadMoreSpinner` (key may be missing) | Divergent. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes | None |
| TC-624 | No further fetch when all products are loaded | Unit | flutter test | Mobile | P1 | `keys.products.loadMoreSpinner` (absent check) | Divergent. Shift-left review 2026-11-30 (mobile): moved from E2E; see `shift-left-review-mobile.md`. | yes | None |

---

## 5. Implementation order (for `/generate-tests`)

### Phase 1 — P0 foundation (API + smoke)
1. **API:** `health.api.spec.ts` (exists) → `orders.api.spec.ts` — TC-026, TC-053, TC-025 (API leg) *(2026-11-28: TC-025's API leg is dropped; the order split is an integration rule.)*
2. **API:** `coupons.api.spec.ts` — TC-057
3. **E2E Web:** Extend `login.spec.ts` — TC-001, TC-007, TC-055
4. **E2E Web:** `checkout.spec.ts` — S1 / TC-022 (TC-016, the cart edit, is not in this file and has no script)
5. **E2E Web:** `cart.spec.ts` — TC-021, TC-018

### Phase 2 — P0 seller + catalog
6. **E2E Web:** `seller/onboarding.spec.ts` — TC-041
7. **E2E Web:** `seller/product-wizard.spec.ts` — S3 / TC-042, TC-064
8. **E2E Web:** `products/catalog.spec.ts` — TC-065, TC-008, TC-013 *(2026-11-28 core-flows review: TC-013 is trimmed; TC-065 stays the one catalog journey, TC-008 the guest one.)*
9. **E2E Web:** `seller/orders.spec.ts` — TC-047, S4 (E2E leg)

### Phase 3 — P1 API batch
10. **API:** `orders.api.spec.ts` — TC-033, TC-048, TC-056, TC-032 (API leg) *(2026-11-28: TC-032 is trimmed, covered by TC-153; skip its API leg.)*
11. **API:** `reviews.api.spec.ts` — TC-035, TC-036 *(2026-11-28: TC-035 and TC-036 are integration tests now (`reviewController.integration.test.ts`); keep one API case as the route smoke.)*
12. **API:** `products.api.spec.ts` — TC-054, TC-058 *(2026-11-28: TC-058 is a unit test on the product validator.)*
13. **API:** `coupons.api.spec.ts` — TC-020 (API leg) = TC-238; the rest of the coupon rules are TC-235 to TC-253 (Phase 9, item 48a)

### Phase 4 — P1 E2E remainder
14. **E2E Web:** `checkout.spec.ts` — TC-023, TC-024, TC-029 and the E2E leg of TC-025 (all in the file, written and run 2026-11-04); TC-025's API leg is in `orders.api.spec.ts`, and a two-seller card checkout is covered by TC-148 *(2026-11-28: under `manual_capture` TC-023 and TC-024 are trimmed, they repeat TC-144 and TC-143; keep one only if `legacy` ships. TC-025's API leg is dropped.)*
15. **E2E Web:** `cart.spec.ts` — TC-019, TC-020 (E2E leg), TC-017 *(2026-11-28: TC-017 is a unit test; TC-019 is a unit test and TC-020 an API case, with one valid and one invalid code asserted inside TC-050.)*
16. **E2E Web:** `orders/buyer.spec.ts` — TC-030, TC-031, TC-032, TC-034, TC-039 *(2026-11-28: TC-030 moves to a unit test and TC-032 is trimmed; TC-153, the buyer-cancel journey, was built on 2026-11-28 in `order-cancellation.spec.ts`.)*
17. **E2E Web:** `seller/vouchers.spec.ts` — TC-050
18. **E2E Web:** `auth.spec.ts` — TC-002, TC-003, TC-004, TC-005, TC-006 *(2026-11-28: TC-004 is a unit test plus a form test (done); TC-006 is an API case; TC-002, TC-003 and TC-005 stay E2E.)*

### Phase 5 — P2/P3 + manual
19. **E2E Web:** remaining P2 — TC-037, TC-038, TC-040, TC-043–046, TC-051, TC-059, TC-061, TC-063, TC-066 *(2026-11-28 core-flows review: TC-037 and TC-046 are API, TC-038, TC-043, TC-051 and TC-059 are unit tests, TC-040 a component test, TC-066 an integration test and TC-061 is trimmed; only TC-045 and TC-063 stay E2E here.)*
20. **Manual:** TC-052 (toast polling)
21. **Blocked:** TC-062 (wishlist — mobile only)

### Phase 6 — Mobile P0 (Patrol)

*2026-11-30 mobile review: most items in Phases 6 and 7 below moved to unit, widget or integration tests (see item 45d). These stay as Patrol tests: TC-067, 068, 072, 078, 083, 089, 090, 091, 092, 093, 095, 096, 097, 101, 180, 182, 615, 616, 617, 619.*

**Prerequisite:** Add `ValueKey`s following the existing `keys.dart` naming — cart, checkout, orders, seller, wishlist.

22. **Patrol keys:** `lib/features/cart/keys.dart`, `checkout/keys.dart`, `orders/keys.dart`, `seller/keys.dart`, `wishlist/keys.dart` → register in `lib/keys.dart`
23. **Patrol:** Extend `login_test.dart` → S2 / TC-067, TC-072, TC-073
24. **Patrol:** `auth_gate_test.dart` — TC-068, TC-069
25. **Patrol:** `product_detail_test.dart` — TC-076
26. **Patrol:** `cart_checkbox_test.dart` — TC-078, TC-079, TC-080
27. **Patrol:** `checkout_cod_test.dart` — TC-095 (S2 completion path)
28. **Patrol:** `seller/onboarding_test.dart` — TC-089
29. **Patrol:** `seller/product_wizard_test.dart` — S3 / TC-090, TC-091
30. **Patrol:** `seller/orders_test.dart` — TC-092
31. **Patrol:** `multi_seller_checkout_test.dart` — S4 / TC-083 (+ shared API TC-025)
32. **Patrol:** `catalog_test.dart` — TC-608, TC-610

### Phase 7 — Mobile P1/P2 + manual

33. **Patrol:** `auth_test.dart` — TC-070, TC-071, TC-607, TC-612, TC-606
34. **Patrol:** `browse_test.dart` — TC-074, TC-075, TC-609
35. **Patrol:** `cart_delivery_voucher_test.dart` — TC-077, TC-081, TC-082
36. **Patrol:** `orders_test.dart` — TC-084, TC-085, TC-613, TC-614 *(2026-11-28: TC-084 moves to a widget test.)*
37. **Patrol:** `wishlist_test.dart` — TC-086, TC-087
38. **Patrol:** `seller/vouchers_test.dart` — TC-093
39. **Patrol:** parity tests — TC-600, TC-601, TC-602, TC-094, TC-088
40. **Manual:** TC-604 (bell stub), TC-605 (local notifications)
41. **Blocked:** TC-603 (wishlist persistence — no API)

### Phase 8 — 2026-10 features: app-side layers (unit, integration, widget)

These need no Playwright or Patrol and can be done by an agent under AGENTS.md. Run only the file being changed until the owner asks for the full suites.

42. **Verify the candidates.** For each "Existing coverage" file in §4c, check that it really asserts the scenario, then add the `TC-` id to the test name so the strategy traces to it. Start with the P0 rows: `orderCapture`, `orderAcceptance`, `orderCancellation`, `sellerCancellation`, `deliveredRefund`, `refundRequest`, `refundEligibility` integration tests.
43. **Integration (backend):** confirm cases exist for TC-202 (deadline boundary), TC-204 (accept/cancel races), TC-211 (legacy-shaped and no-`sellerId` orders), TC-215 (every ineligible reason), TC-219 (flag off), TC-230 (duplicate, late, out-of-order events). Add the missing ones.
44. **Component (web, Vitest + RTL):** new tests for TC-145 (`card-authorization-panel` copy) and TC-171 (`OfflineBanner`, `useOnlineStatus`). Optional: extract the saved-address edit card from `Profile.tsx` so TC-139 can be tested without a browser.
45. **Widget (mobile, `flutter_test`):** new tests for TC-188 (`ConnectivityCubit`, `offline_banner.dart`) and optionally TC-175 (`payment_methods_screen.dart`) and the saved-address sheet (TC-173).
45a. **From the 2026-11-28 reviews.** Move to Integration (backend, replica set): TC-151, TC-152, TC-157, TC-159, TC-162, TC-165, TC-166, TC-177, TC-189, TC-195, TC-197, TC-206, TC-208, TC-210, TC-217, TC-218, TC-220 to TC-223, TC-226, TC-231, TC-256, TC-262. Move to Unit: TC-030, TC-194, TC-207, TC-212, TC-213, TC-224, TC-255, TC-400. Move to Component: TC-084, TC-154, TC-158, TC-169, TC-183, TC-185, TC-186. Already written (2026-11-28): `orderService.createOrders.integration.test.ts`, `orderService.history.integration.test.ts`, `reviewController.integration.test.ts`, `orderValidators.test.ts`, `authValidators.test.ts`. Still missing: unit tests for `createRefundRules` and `decideRefundRules`, the buyer 500-character reason limit, an integration test for the buyer cancel route (`409 cancellation_conflict` and the legacy "only pending" message), a web buyer cancel button test, and a web seller Return/Refund tab test. Run only the file being changed.
45b. **From the core-flows review (2026-11-28): done.** Web: `validators.test.ts` and `Signup.test.tsx` (TC-004); `cartRules.test.ts` with the cart rules lifted out of `CartContext` into `utils/cartRules.ts` (TC-017, TC-059, the selection rule of TC-063); `wizardRules.test.ts` with the step checks lifted out of `ProductWizard.tsx` into `utils/wizardRules.ts` (TC-043); `orderUtils.test.ts` (TC-051); `ThemeContext.test.tsx` (TC-038); `ProductDetails.test.tsx` (TC-012, TC-014, loading and error states) and `Products.test.tsx` (TC-040, TC-015). Backend: `couponRules.test.ts` with the discount lifted out of `validateCoupon` into `services/couponRules.ts` (TC-019), `couponController.validate.integration.test.ts` (TC-020, TC-057), `productController.list.integration.test.ts` (TC-010, TC-011, TC-015, TC-066, TC-065) and two more cases in `orderDelivery.integration.test.ts` (TC-031). TC-013's Playwright test is removed. The duplicate Playwright tests were removed the same day: `product-detail.spec.ts` (TC-012, TC-014) and `product-browse.spec.ts` (TC-010, TC-011; TC-066 never had one). **Left:** the cart merge after login (TC-006) and the login-with-unknown-email API case (REQ-AUTH-04).
45c. **From the nine scenarios added 2026-11-28.** Verify the candidate files in §4c-3 (TC-312 to TC-316): add the missing assertions (stock, sold count and coupon use together for TC-312; the three triggers and the race for TC-316; the allocation matrix and the balance check for TC-314 and TC-315). Add one assertion inside TC-022 that the COD note shows for Cash on Delivery and not for a card (TC-501), and widget tests for the conditions behind TC-502 and TC-504. Decide Open question 20 before a test for old-shape orders.
45d. **From the mobile review (2026-11-30).** To write (app side, no Patrol). Unit: lift the router redirect in `app_router.dart` into a function and test it (TC-069, TC-611); `CartBloc` add, change quantity and the stock clamp (TC-077, TC-607, TC-614); `WishlistBloc` (TC-086, TC-087); `ProductBloc` paging (TC-621, TC-624); `AuthBloc` logout and a failed login (TC-071, TC-612); `UserProfileBloc` follow (TC-088). Widget: the signup 6-character rule (TC-070); cart selection, select all and the checkout button in `cart_screen.dart` (TC-079, TC-080); the variant guard (TC-102); the strikethrough price (TC-609); the preview mode (TC-094); scroll paging and its spinner (TC-622, TC-623); the address and payment-methods screens (TC-172 to TC-175); the expired-order notice (TC-401). Already covered: TC-081 and TC-082 (`seller_shipping_test.dart`, `delivery_caption_test.dart`, `checkout_session_payload_test.dart`) and TC-074, TC-075, TC-085, TC-610 (the product list and delivery integration tests). Patrol: no new tests. `read_product_variant_test.dart` and `delete_product_variant_test.dart` (TC-618, TC-620) are removal candidates once their steps are compared with TC-615 and TC-617; the opt-in Patrol tests for TC-179 and TC-401, and the file TC-176 shares with TC-097, repeat notices that widget tests prove. **Done 2026-11-30 (branch `feat/main-shift-left-testing-11302026`, not committed):** the five bloc unit tests in `frontend-mobile/test/features/` (`cart/cart_bloc_test.dart`, `wishlist/wishlist_bloc_test.dart`, `products/product_bloc_paging_test.dart`, `auth/auth_bloc_test.dart`, `follow/user_profile_bloc_test.dart`, with shared fixtures in `test/support/shop_fixtures.dart`): 65 tests pass (the analyzer is clean for the whole app; the full mobile suite was not run). **The router redirect is lifted and tested (2026-11-30):** `authRedirect` in `lib/routes/auth_redirect.dart` (`app_router.dart` calls it, same behaviour) and `test/routes/auth_redirect_test.dart`, 35 tests for TC-069 and the UI leg of TC-611. The redirect checks sign-in status only, not the role: a signed-in buyer is not redirected from `/seller/add`, so TC-611's seller-only rule rests on the API 403 (TC-053) and the seller screens. **Widget tests, first one done (2026-11-30):** the signup form, `test/features/auth/signup_screen_test.dart`, 13 tests for TC-070 and TC-606 (5, 6 and 7 characters, a 6-character password with no capital or digit, confirmation, email, names, what is sent, the disabled button, the failure message). The mobile minimum of 6 matches the API (`authValidators.ts`); only the web form is stricter. **Second widget test done (2026-11-30):** the cart screen, `test/features/cart/cart_screen_test.dart`, 31 tests pass for TC-079, TC-080 and the screen side of TC-614 (selection and the checkout button, select all per seller with the in-between state, the summary counting only selected lines, the lines sent to checkout, the quantity buttons at the stock limit, the empty cart). It runs the real `CartBloc` against a fake server, and loads the app font through `test/support/load_app_fonts.dart` (without it the placeholder test font makes screens overflow). **Two defects found and fixed the same day, test first:** (1) the cart kept its selection by product id, so one variant of a product could not be unchecked while the other stayed checked (the box snapped back, and checkout sent the product id). Selection is now by line key (`CartItemEntity.lineKey`: the product id, plus the variant label for a variant line; a plain product's key is its id), end to end: the cart screen, `linesForCheckout` in `cart/domain/cart_selection.dart` (used by the checkout screen), and `CartItemsCheckedOut(lineKeys)` in the bloc; `cart_selection_test.dart` has 8 tests. (2) for a product with no `shippingFee` (the backend then charges $9.99) the overall summary showed shipping "FREE" and its "Total Payment*" line could never appear. It now says "At checkout" when any selected seller has no shipping set; the total still carries the known fees. Not covered by a test: the checkout screen itself (only `linesForCheckout` is). **Third widget test done (2026-11-30):** the variant guard on the product page, `test/features/products/product_detail_variant_test.dart`, 15 tests for TC-102 (and its alias TC-613, REQ-PRC-10): add to cart and buy now are off until every option is chosen, the hint "Select all options to continue", the "From" price, a disabled press adds nothing and leaves the cart badge empty, a chosen variant is added with its label, quantity capped by the variant's stock and reset when an option changes, a sold-out combination cannot be chosen, and a product without options is not blocked. It runs the real `ProductBloc`, `CartBloc` and `WishlistBloc` against mocked repositories; with the guard removed on purpose, 4 of the tests fail. No Patrol file exists for TC-102 or TC-613, so none can be removed. **Fourth and fifth widget tests done (2026-11-30):** the sale price on the product page, `product_detail_price_test.dart`, 10 tests for TC-609 (REQ-PRC-08: percentage, sale price, struck original, "Save", rounding, a variant's own discount, the product-level discount ignored for variant products, and the page price equal to the cart's `effectivePrice`); and the seller's own product, `product_detail_preview_test.dart`, 12 tests for TC-094 (REQ-SEL-07: Edit button, `hideEditButton`, the eye icon preview, buying controls always off for the owner, other users unaffected). All three product page files share `test/support/product_detail_harness.dart`. Both new files fail on purpose-broken code (5 and 4 tests). Not covered: the router line that turns `?hideEdit=1` into `hideEditButton`. **Sixth widget test done (2026-12-05):** scroll paging on the product list, `test/features/products/products_screen_paging_test.dart`, 13 tests for TC-622 and TC-623 (REQ-CAT-11): the screen asks for page 2 (limit 20) within 300 pixels of the bottom and not at 400, the new cards are reachable, page 1 stays, a short last page or a short first page ends the paging, a failed page 2 keeps the list with no error screen and the next scroll tries again, and the loading spinner shows while a page is on its way, once only, and goes on success or failure. The spinner had no key, so `keys.products.loadMoreSpinner` was added (`products/keys.dart`, `products_screen.dart`). With the scroll threshold or the spinner broken on purpose, tests fail (8, 1, 1 and 1). The test does not count 20+ cards in the tree as TC-622 words it, because the grid builds only the cards on screen; it checks that the last card of each page can be reached. Known gap, not changed: the screen asks for the next page only on a scroll, so a screen tall enough to show all 20 products of page 1 would never load page 2 (not reachable on a phone). **Seventh to tenth widget tests done (2026-12-05), which finishes the widget list of this item:** (a) the payment-methods screen, `test/features/profile/payment_methods_screen_test.dart`, 21 tests for TC-175 (REQ-PAY-14; the card list with brand, last four digits and zero-padded expiry, one "Default" label, the default card's button off, set as default, delete after a confirmation naming the card, Cancel sends nothing, the empty state, a failed load with Retry, and a refused set-default or delete: no success message, the cards stay, the reason is shown, trying again works); it runs the real `PaymentBloc` against a small fake card server. (b) the saved addresses on the profile screen, `test/features/profile/saved_addresses_test.dart`, 24 tests for TC-173 and TC-174 and the profile side of TC-172 (the list and its Default label, set as default, add with trimmed fields and a blank label saved as "Home", edit, an empty street or city sends nothing, says "Required" under that field and keeps the sheet open, the sheet starts empty after an edit, delete after a confirmation). (c) the "Save this address to my profile" switch on the checkout screen, `test/features/orders/checkout_address_test.dart`, 13 tests for the checkout side of TC-172 (switch on saves the address once with country PH and places the order, switch off or turned off again saves nothing, a saved address is used as it is, the switch resets when the buyer picks a saved address, a missing field blocks the order); the switch had no key, so `keys.orders.checkoutSaveAddressToggle` was added. This is also the first test of the checkout screen itself (Cash on Delivery path only; the card path goes on to the payment screen and is not covered). (d) the expired-order notice, `test/features/orders/expired_order_notice_test.dart`, 11 tests for TC-401 (REQ-PAY-04: an expired order shows "Reservation released" on the order screen, is under Cancelled and not under Pending, shows no internal reason code, a seller's typed reason is still shown, a hold still being released says "Releasing reservation", a waiting order shows "Payment reserved" and its deadline, an old-flow order shows no notice). Each file fails on purpose-broken code (the checkout file has one harmless mutant left: dropping the "new address" condition changes nothing, because the switch is already reset when a saved address is picked). **Not covered:** the card path of the checkout screen, and the Patrol-only parts of TC-401 (the real scanner and the real backend). **Three problems found by these tests, all fixed the same day, test first (the owner said to fix them):** (1) the mobile order screens printed the internal cancel reason code for an expired order ("Reason: seller_acceptance_timeout") on the order detail screen and the My Orders card; they now use `shownCancelReason` in `lib/core/utils/order_payment_notice.dart` (same rule as `frontend/src/utils/orderPayment.ts`: a typed reason is shown, the four server codes are not), with `test/core/utils/shown_cancel_reason_test.dart` (9 tests); (2) the Payment Methods screen said "Card deleted successfully" (and "set as default") as soon as the button was pressed, before the server answered, and a refused action replaced the list with "Failed to load payment methods"; it now shows the success message only when the server confirms, keeps the cards on screen on a refusal and shows the refusal reason, and a new message replaces the one still showing; (3) the saved-address sheet ignored an empty street or city without a message; it is now a `Form` with "Required" under the empty field (same word as the profile form), for add and edit. With each fix broken on purpose, tests fail (checked for all of them). Not changed: `cancelledBySellerNotice` (the "Cancelled by the seller" box) still prints the seller's reason as stored, so a raw `seller_cancelled` code would show there; the web does the same. Also noted: the delete dialog title in code is "Delete" (`AppStrings.deleteCard`), not "Delete card" as TC-175 words it. **Two defects found while writing them, both fixed the same day, test first:** `AuthState.copyWith(user: null)` kept the old user, so logout left the previous user's profile in memory (`AuthState.copyWith` now has `clearUser`, and `AuthBloc` logout uses it); `CartBloc` threw `ArgumentError` on a quantity change for a line whose stock is 0 (`clamp(1, 0)`), and now leaves a sold-out line as it is.

### Phase 9 — 2026-10 features: API (Playwright-API) — owner

Needs the matching backend flags (see the master scenarios file) and a Stripe test-mode key; never the 27017 database.

46. **P0 security and contract (API):** TC-192, TC-193 (426 guard), TC-201. TC-194 (the same guard on `create-intent`) is a unit test. TC-195 (server pricing), TC-197, TC-208, TC-221 and TC-222 (IDOR/role) are Integration since the 2026-11-28 review; see item 45a
47. **P0 flows:** TC-199 (capture, Integration plus API). TC-205, TC-209 and TC-214 are Integration with one API smoke each. TC-206 (buyer cancel), TC-220 and TC-223 (refund) are Integration only
48. **P1 (API):** TC-190, TC-198, TC-200, TC-225, TC-229; TC-227 (Integration plus API) and TC-196 (Integration plus one API smoke); **P2:** TC-191. Integration: TC-210, TC-217, TC-218, TC-231 and TC-226 (P2). Unit: TC-207, TC-212, TC-213, TC-224
48a. **Coupons (TC-235 to TC-253):** P0 TC-248, TC-249; P1 TC-235 to TC-243, TC-246, TC-247, TC-251, TC-252 (TC-236, TC-237 also as unit tests on `couponDiscountFor`); P2/P3 TC-244, TC-245, TC-250, TC-253. Decide TC-237, TC-244, TC-245 and TC-253 first, they record behaviour that may be wrong.
48b. **Order creation (TC-254 to TC-262):** P1 TC-254 to TC-258, TC-260, TC-262; P2 TC-259, TC-261 (TC-257, TC-258 also as unit tests, they exist in `checkoutPricing.test.ts`). Decide TC-259 and TC-261 first, they record behaviour that may be wrong. TC-255 is a unit test only, TC-256 and TC-262 are Integration tests (2026-11-28 review).
48c. **Rate limiting (TC-264 to TC-271):** P1 TC-267, TC-269 (low-limit run, alone), TC-270 manual on the hosted host; P2 TC-264 to TC-266, TC-268; P3 TC-271. Decide TC-268 and TC-271 first, they record behaviour that may be wrong.
48d. **Reviews (TC-272 to TC-284):** P0 TC-279; P1 TC-272 to TC-275, TC-277, TC-278, TC-280; P2 TC-276, TC-281 to TC-283; P3 TC-284. Decide TC-274, TC-276, TC-281 and TC-284 first, they record behaviour that may be wrong.
48e. **Seller access, security, users, Stripe, health (TC-285 to TC-300):** P0 TC-288, TC-295; P1 TC-285 to TC-287, TC-289, TC-290, TC-296, TC-298; P2 TC-291 to TC-294; P3 TC-297, TC-299, TC-300 (manual). Decide TC-289, TC-293, TC-295 and TC-297 first, they record behaviour that may be wrong.
48f. **Shipping default and required settings (TC-301 to TC-303):** P1; the unit tests exist for all three codebases, and the API can no longer create a product without shipping settings, so TC-301 and TC-302 are unit-only. The backend now rejects missing or invalid shipping settings on create and update (TC-303); its API tests are in `seller-products.api.spec.ts`, and only the older-product case stays unit-only.
48g. **Seller product create and update validation (TC-304 to TC-311):** P1 TC-304, TC-306, TC-307; P2 TC-305, TC-308 to TC-311. One spec, `api/seller-products.api.spec.ts` (101 tests including TC-303, written and run 2026-10-27), runs on `/api/seller/products` (the route both apps use); `POST/PUT /api/products` is not used by the apps. TC-309 and TC-310 were fixed in the backend on 2026-10-27 (400 for malformed JSON; an empty price or stock is rejected, a space-only description is rejected); unit tests and the API tests exist.

### Phase 10 — 2026-10 smoke S5–S7 (E2E) — owner

49. **Web (Playwright):** S5 TC-143 → TC-155; S6 TC-152 → TC-157; S7 TC-162 → TC-164. 2026-11-28: the S6 web journeys are built (`buyer/order-cancellation.spec.ts` for TC-153, `seller/seller-cancel-order.spec.ts` for TC-049) and the S7 journey is the opt-in `mixed/refund-journey.spec.ts` for TC-164. Map the existing spec that still uses its own ids (`local-payment-settlement.spec.ts`) to these scenario ids where it already covers them; `card-checkout-authorization.spec.ts` is mapped. 2026-11-28: the S6 E2E journey is TC-153 (buyer cancel) and TC-049 (seller cancel), both still to build; TC-152 and TC-157 are Integration; S7 is TC-164 only (opt-in), TC-162 is Integration.
50. **Mobile (Patrol):** first add `ValueKey`s for the refund request and review screens, the save-address toggle, and the payment-methods screen; then S5 TC-176 → TC-182; S6 TC-180 → TC-183; S7 TC-185 → TC-186. The Android build is blocked until the Gradle loopback issue is fixed by the owner. 2026-11-28: only TC-180 stays E2E on mobile for S6 and S7; TC-183, TC-185 and TC-186 are widget tests, so the refund screens need no Patrol keys for S7.

### Phase 11 — 2026-10 remainder — owner

51. **E2E P1/P2:** saved addresses and cards TC-137–142 (web), TC-172–175 (mobile); TC-146, TC-147, TC-148 (declined, 3DS, multi-seller card); TC-153, TC-154, TC-159, TC-160; TC-161–170 thin E2E only where no component test covers the screen 2026-11-28: TC-146, TC-148 and TC-153 stay E2E without an API leg; TC-154 is now a component test and TC-159 an integration test.
52. **Manual:** TC-178 (3DS on mobile; open item M4), TC-189 (kill/restart resume), TC-188 airplane-mode check
53. **Previously unassigned (§4d):** pagination TC-123–131 and TC-621–624, variant TC-099, TC-100, TC-102; security TC-132–136 and TC-105/106 are already automated (see §10)

---

## 6. Contested decisions

| ID | Scenario suggested | Strategy decision | Reason |
|----|-------------------|-------------------|--------|
| TC-012 | E2E Web | E2E only (Component deferred) | No RTL harness; strikethrough assertable in E2E |
| TC-020 | E2E + API | **Multi** — API first | Validate coupon at API; one E2E for error toast |
| TC-025 | E2E + API | **Multi** — API first | Order split is business-critical; E2E confirms UI | **Superseded by §6a.**
| TC-026 | API | API only (Unit later) | No Vitest yet; add unit for `orderService` when unblocked |
| TC-052 | E2E optional | **Manual** primary | Polling toast flaky; Playwright optional P2 |
| TC-060 | E2E | Keep; overlaps TC-008 | TC-060 documents route list; implement once |
| TC-604 | E2E suggested | **Manual** | Bell is explicit no-op — nothing to assert |
| TC-605 | E2E suggested | **Manual** primary | Native notification + poll timing; Patrol optional P2 |
| TC-083 | E2E only | **Multi** — API + Patrol | Reuse TC-025 API leg for order split proof | **Superseded by §6a.**
| TC-145, TC-149, TC-150, TC-154, TC-156, TC-160 | Playwright / Manual | **Unit / Component** (Vitest) | Pure presentation and visibility rules; `orderPayment.test.ts` and `sellerAcceptance.test.ts` already hold the cases. TC-150 was Manual only because it cannot be reproduced by hand |
| TC-161, TC-163, TC-165, TC-167, TC-168, TC-170 | Playwright | **Component / Unit** | The refund components have RTL tests; keep S7 (TC-162, TC-164) as the E2E legs | **TC-165 superseded by §6a (Integration).**
| TC-158, TC-166, TC-169 | Playwright | **API** | The reason, active-request and eligibility rules are server-enforced; the UI only displays them | **Superseded by §6a.**
| TC-202, TC-204, TC-230 | Blocked | **Integration** | They needed clock control, concurrency or signed Stripe events; the integration suite supplies all three. Not downgraded to Manual |
| TC-203, TC-211, TC-215, TC-219 | Playwright-API / Manual | **Integration** | They need seeded or time-shifted state, orders of an unsupported shape, or a backend started with a flag off; the public API cannot create these |
| TC-216, TC-226, TC-228 | Playwright-API | **Unit** | Validator rules and the OpenAPI contract are pure; `npm run test:contracts` already guards drift | **TC-226 superseded by §6a (Integration).**
| TC-177, TC-179, TC-181, TC-184, TC-187 | Patrol | **Component** (`flutter_test`) | Bloc and presentation logic; Patrol only for the S5–S7 legs | **TC-177 superseded by §6a (Integration).**
| TC-171, TC-188 | Playwright / Manual | **Component** | Small banner components; a Playwright `setOffline` run is optional, an airplane-mode check stays manual |
| TC-139 | Component would be better | **E2E** | The edit form is private to `Profile.tsx`; extract it (Phase 8, item 44) to move this down |
| TC-143, TC-144 | Playwright | Keep E2E (Stripe test mode) | Stripe Elements needs a real browser; amount and capture rules sit in integration |
| TC-022, TC-023, TC-024 | E2E | Keep E2E; the backend rules sit lower | The Cash on Delivery order shape is TC-262 (API, integration candidate). The card tests run under either `CHECKOUT_FLOW` and overlap TC-143 / TC-144 on purpose: TC-023 and TC-024 are the flow-independent smoke, TC-143 and TC-144 the authorization case | **TC-023 and TC-024 superseded by §6a (trimmed).**
| `TC-STRIPE-01`, `TC-STRIPE-02` (ids a spec used) | Never a scenario | **Removed 2026-11-05** | They duplicated TC-024 and TC-143 (successful card payment) and TC-146 (declined card), which check more. The spec's third test became TC-500 |
| TC-500 | none | One small E2E Web test | A UI-state check on Stripe's frame has no cheaper layer. TC-024 and TC-143 would also fail if the field did not render, so it stays small and P2 |
| TC-147 | Playwright | Keep E2E; cancel through Stripe's own Cancel button | Stripe draws its test buttons before its script is ready and ignores an early click, so the test clicks again until the result shows. The Cancel button does not depend on Stripe's test page |

---

### 6a. Shift-left review 2026-11-28 (checkout, cancellations, refunds)

Rows below record where the reviews changed a decision above. The layer in the assignment tables is the current one; the full reasoning is in `shift-left-review-checkout.md` and `shift-left-review-refunds-cancellations.md`.

| ID | Before | Now | Reason |
|----|--------|-----|--------|
| TC-023, TC-024 | Keep E2E | **Trim** | Under `manual_capture` they repeat TC-144 and TC-143. Keep one only if `legacy` ships |
| TC-032, TC-112, TC-105, TC-106 | Multi / E2E | **Trim** | Covered by TC-153, API TC-110, and TC-143 + TC-098 / TC-144 + TC-098 |
| TC-103, TC-104 | E2E Mobile | **Trim** | Covered by TC-097 + TC-101 and TC-096 + TC-101 |
| TC-025, TC-083 | Multi (API first) | **E2E**, API leg dropped | The split is an integration rule; one UI journey per platform is enough |
| TC-049, TC-153, TC-164, TC-180 | Multi | **E2E** (TC-049, TC-153 and TC-164 built and run 2026-11-28; TC-164 opt-in) | The one seller-cancel, buyer-cancel, refund and mobile cancel journeys; no API duplicate |
| TC-146, TC-148 | Multi | **E2E** | Declined card and two-seller card journeys; the API leg added nothing |
| TC-196, TC-205, TC-209, TC-214 | Multi | **Multi**: Integration + one API smoke | The rule is stored state or an atomic claim (R1); the API keeps the header or status proof |
| TC-151, TC-152, TC-157, TC-159, TC-162, TC-165, TC-166, TC-177, TC-189, TC-195, TC-197, TC-206, TC-208, TC-210, TC-217, TC-218, TC-220–TC-223, TC-226, TC-231, TC-256, TC-262 | API, Multi, Unit, Component or Manual | **Integration** | Stored state, atomic claims, holds and refunds need a real database; Stripe stays mocked |
| TC-030, TC-194, TC-207, TC-212, TC-213, TC-224, TC-255, TC-400 | API or E2E | **Unit** | Pure validators and rules |
| TC-084, TC-154, TC-158, TC-169, TC-183, TC-185, TC-186 | E2E, API, Unit or Multi | **Component** | What one page or widget shows |

#### Core flows (TC-001 to TC-066), 2026-11-28

Details in `shift-left-review-core-flows.md`. 34 rows changed; the other 32 already agreed.

| ID | Before | Now | Reason |
|----|--------|-----|--------|
| TC-004, TC-017, TC-018, TC-038, TC-043, TC-051, TC-059 | E2E Web | **Unit** | A pure rule inside a page or context; extract it and test it (TC-004 is done, with a form test) |
| TC-019 | E2E Web | **Unit** | The discount amount is arithmetic (`couponDiscountFor`), untested today; TC-050 stays the one voucher journey |
| TC-026, TC-058 | API | **Unit** | The order total is `computeSellerTotals`; the description limit is a validator rule (TC-026 keeps one API case for the stored total) |
| TC-010, TC-011, TC-015, TC-066, TC-031 | E2E Web | **Integration** | The product list query (search, category, own products hidden) and confirm receipt depend on the database; TC-065 and TC-047 stay the E2E journeys |
| TC-033, TC-035, TC-036, TC-056, TC-057 | API | **Integration** | A route test, a unique index, a stored-state check, a guarded decrement and a coupon read; each keeps at most one API case as the route smoke |
| TC-012, TC-014, TC-040 | E2E Web | **Component** | A props-driven price block, the variant guard and the loading and empty states |
| TC-006, TC-037, TC-044, TC-046 | E2E Web | **API** | The rule is the route (cart per user, follow, product update, product delete) |
| TC-020 | Multi | **API** | The reasons are the API matrix TC-238 to TC-241; one invalid code is asserted inside TC-050 |
| TC-007, TC-009, TC-013, TC-021, TC-039, TC-061 | E2E Web | **Trim** | Covered by TC-055, TC-055, TC-098, TC-025, TC-022 and TC-026, TC-042 and TC-064 |
| TC-062 | Blocked | **Blocked** (unchanged) | There is no web wishlist; nothing to automate. Delete the scenario if you do not want it |

#### Mobile (63 scenarios), 2026-11-30

Details in `shift-left-review-mobile.md`. 42 rows changed; 21 already agreed. TC-613 is an alias of TC-102 and stays as it is.

| ID | Before | Now | Reason |
|----|--------|-----|--------|
| TC-069, TC-071, TC-607, TC-077, TC-081, TC-082, TC-611, TC-612, TC-614, TC-086, TC-087, TC-088, TC-621, TC-624 | E2E Mobile (TC-611 Multi) | **Unit** | A function or a bloc: the router redirect, `AuthBloc`, `CartBloc`, `WishlistBloc`, `ProductBloc`, `UserProfileBloc`; TC-081 and TC-082 are already unit-tested |
| TC-070, TC-079, TC-080, TC-102, TC-094, TC-609, TC-622, TC-623, TC-172, TC-173, TC-174, TC-175, TC-176, TC-401 | E2E Mobile (TC-176 Multi) | **Component** | One screen or widget state; TC-176 and TC-401 repeat notices that widget tests prove |
| TC-074, TC-075, TC-085, TC-610 | E2E Mobile | **Integration** | The product list query and confirm receipt are backend rules, already covered by integration tests |
| TC-073, TC-076, TC-600, TC-601, TC-602, TC-606, TC-608, TC-618, TC-620 | E2E Mobile | **Trim** | Covered by TC-072, TC-101 and TC-102, TC-068 and TC-069, TC-090 and TC-091, TC-078, TC-070, the backend list test, TC-615, TC-617 |
| TC-182 | Multi | **E2E Mobile** | The one seller-accepts journey on a device; the dialogs and the rule are tested lower |

## 7. Gaps

Rules or behaviours with no assigned or verified test. "Harness exists" means the layer is available in the repo; the test itself still has to be written.

| Rule / behaviour | Domain ref | Suggested layer | Status / unblocker |
|------------------|------------|-----------------|--------------------|
| Offline banner (web `OfflineBanner`, `useOnlineStatus`; mobile `ConnectivityCubit`) | Offline spec 2026-08-06 | Component | **No test found on either platform**; harness exists (TC-171, TC-188) |
| Checkout authorization panel copy (web) | Authorize-capture §Clients | Component | No page-level test for `Checkout.tsx`; harness exists (TC-145) |
| Saved-address and saved-card screens (web `Profile.tsx`, mobile `profile_screen.dart`, `payment_methods_screen.dart`) | §8 Profile | Component / E2E | Mobile now has widget tests (TC-172 to TC-175, 2026-12-05); the web edit form is private to the page and has none (TC-139) |
| Coupon discount amount math | §6 | Unit + API | Scenarios now exist (TC-236, TC-237, TC-253) but `couponDiscountFor` has no direct unit test and only TC-057 is automated at API. Open mismatch: `validateCoupon` does not cap a fixed coupon at the order amount (TC-237); a percentage coupon over 100% is not capped (TC-253) |
| Sale strikethrough component | §5 Display | Component | Harness now exists; no `ProductCard` test found (TC-012 is E2E only) |
| Seller revenue subtracts confirmed refunds only | Delivered-item refund spec §Clients | Integration / Component | Not tied to a scenario; check `sellerOrderRefunds.integration.test.ts` and add a TC if missing |
| Seller cancel of `preparing`/`processing` COD orders restores product-level stock only | §13 | API / Integration | Known limitation (domain gap 10); document it with a test or fix it |
| Cancellation spec vs code for seller cancel in `preparing` | Seller cancellation spec | Decision | The spec says 409 `cancellation_conflict`; code allows COD and answers `cancellation_unavailable` for cards (TC-160, TC-211). Owner decision needed first |
| `legacy_payment_review` shown to the user | Authorize-capture open items | Component | No client shows a specific message; product gap, not only a test gap |
| Stripe inbox retries forever (no attempt cap) | Open items §9 | Integration | Decision needed (cap or dead-letter) before a test can assert behaviour |
| COD buyers are not told about the 24-hour deadline on mobile (web hides it for any non-manual-capture order) | Open items §9 | Component | Decide intended behaviour; TC-179 records it |
| Test traceability for the Stripe/manual-capture specs | — | — | `local-payment-settlement.spec.ts` still uses `TC-AUTH-03`, which has no scenario entry, and `role-switch.smoke.spec.ts` has no id (§10); the Patrol local files (the four `local_*` tests split from `local_payment_settlement_test.dart`, and the card checkout tests TC-096, TC-097, TC-103, TC-104 and TC-083) carry scenario ids in their titles since 2026-11-08 |
| Patrol keys for refund screens, save-address toggle, payment-methods, offline banner | §11 | E2E Mobile | Add `ValueKey`s before any Patrol test for TC-172–175, TC-185–188 |
| Validators `createRefundRules` and `decideRefundRules` | Refund requests | Unit | **Closed 2026-11-28**: `validators/__tests__/refundValidators.test.ts`. `sellerRefundListRules` already had tests in the same file |
| Buyer cancel reason is limited to 500 characters | §12 Cancellations | Unit | **Closed 2026-11-28**: `services/__tests__/orderService.cancelReason.test.ts` (unit) and the route test below |
| Buyer cancel route answers `409 cancellation_conflict`, and the legacy flow says "only pending" | §12 Cancellations | Integration | **Closed 2026-11-28**: `controllers/__tests__/orderController.cancel.integration.test.ts` |
| Web buyer cancel button and the seller Return/Refund tab | §12 / §13 | Component | No component test found |
| Requirements with no scenario: REQ-CAN-04, REQ-REF-02, REQ-REF-04, REQ-ORD-13, REQ-ORD-14 | `requirements-trace.md` | Scenario first | **Closed 2026-11-28**: scenarios TC-312 to TC-316 and TC-501 to TC-504 were written and given strategy rows |
| Product list query: search, category filter, own products hidden, stock filter (`productController.getProducts`) | §2 Catalog | Integration | **No test at any layer** except TC-010, TC-011 and TC-065 in the browser (core-flows review) | **Closed 2026-11-28**: `productController.list.integration.test.ts` (19 tests).
| Coupon validation and discount (`validateCoupon`, `couponDiscountFor`) | §6 | Unit + Integration | No unit or integration test; only API TC-057 (updates the older gap above) | **Closed 2026-11-28**: `couponRules.test.ts` and `couponController.validate.integration.test.ts`. Two behaviours are recorded as current, not approved: a fixed coupon is not capped at the order amount (TC-237) and a percentage over 100 is not capped (TC-253); the minimum is not checked when no order amount is sent.
| Login with an unknown email gives the same message as a wrong password (REQ-AUTH-04) | §1 Auth | API | TC-233 covers the wrong password only; add the unknown-email case |
| Cart rules in `CartContext` (quantity cap, stale products, selected lines, merge after login) | §4 Cart | Unit | Inside a React context; extract them first (TC-017, TC-059, TC-063, TC-006) | **Closed 2026-11-28 except the merge after login**: `cartRules.test.ts` (cap, stale products, selected lines, totals).
| Wizard step checks, stored theme, payment and delivery labels (web) | §2 / §8 | Unit | Inside pages; extract them first (TC-043, TC-038, TC-051) | **Closed 2026-11-28**: `wizardRules.test.ts`, `ThemeContext.test.tsx`, `orderUtils.test.ts`.
| TC-029 and TC-051 have no `REQ-*` entry (TC-014, TC-073, TC-102, TC-615, TC-618 and TC-621 to TC-624 got one on 2026-11-30: REQ-PRC-10, CART-10, SEL-09, CAT-11) | `requirements-trace.md` | — | Add requirements or mark them UI-only |
| Mobile logic with no test: the login, signup, cart, product, address and payment-methods screens (the five blocs `CartBloc`, `WishlistBloc`, `ProductBloc` paging, `AuthBloc` and `UserProfileBloc` got unit tests, and the router redirect a unit test, on 2026-11-30) | mobile review 2026-11-30 | Unit / Component | **No test at any layer** except the Patrol journeys; item 45d lists them |
| Most Patrol files carry no `tc-` tag (login, signup, the six seller product files, three checkout files); TC-068's mapped file tests signup, not the auth gate | mobile review 2026-11-30 | — | The strategy matches them by file name; add the tags when you next touch them |
| A COD order takes stock before `Order.create`, outside a transaction | `tokomart-requirements` Open question 18 | Integration | The refused-order case and the race for the last unit are fixed and tested (2026-11-28: compensation and a guarded decrement in `createOrders`). A crash between the steps can still leave stock taken; making the order atomic needs a replica set (owner decision) |

Closed since the last version: pure 8% tax and pricing math (candidate `checkoutPricing.test.ts`), auto-complete shipped→delivered (candidates `jobs/__tests__/autoCompleteOrders.test.ts`, `orderDelivery.integration.test.ts`), and the "no unit or component harness" blocker. Closed 2026-11-28: no integration test for order creation, order history or reviews, and no unit test for the auth and order validators (see item 45a for the files). Closed 2026-11-28 (core flows): the web password rule had two copies and no test (now one `validatePassword` with unit and form tests), and there was no way to test a web form or page (`jsdom` and Testing Library added). Closed 2026-11-28 (item 45b): the product list query, coupon validation and discount, the cart rules, the wizard step checks, the stored theme and the order labels all have tests now.

---

## 8. Anti-patterns

| Issue | Status | Action |
|-------|--------|--------|
| E2E is 68 of 348 scenarios (20%) by primary layer (47 web, 21 mobile), plus 6 Multi rows with an E2E leg (134 and 25 before the reviews), and 23 more are marked Trim | **Risk, resolved for web and mobile** | Both E2E blocks are reviewed. The 141 scenarios not yet reviewed are mostly at the API layer already, so no more E2E reduction is expected; no new logic-only scenario should be E2E |
| Money state machines (capture, release, refund, webhooks) tested only through the UI | Avoid | Integration first; one E2E per smoke flow (S5–S7) |
| Flag-dependent scenarios run without declaring the flag | **Risk** | Every S5–S7 and TC-143–231 run states `CHECKOUT_FLOW`, `SELLER_SEES_MANUAL_CAPTURE`, `DELIVERED_REFUNDS_ENABLED` (see the scenarios master) |
| Specs whose ids are not in the scenario docs, or that have none | Existing | Map or rename them (§10) so coverage can be traced to scenarios |
| Pricing tested only at E2E | Avoid | TC-026/027/028 at API; TC-195 at unit + API |
| Playwright for TC-062/086 wishlist | N/A | Patrol for TC-086; TC-062 Blocked on web |
| Patrol without keys | **Risk** | Refund, saved-address, payment-methods and offline screens need keys first |
| API coupon logic in Patrol | Avoid | TC-082 UI only; TC-057 at API |
| Stripe test-mode E2E for rules that integration tests already prove | Avoid | Keep Stripe test mode for S5–S7, TC-146, TC-147 only |
| An API test that repeats an integration or unit matrix | **Fixed 2026-11-28 for checkout, cancellations and refunds** | An API test stays only for routing, auth middleware, headers, flags and one smoke per flow; 10 rows moved to Integration, 5 to Unit and 2 to Component |

---

## 9. Blocked items

| ID | Reason | Unblocker |
|----|--------|-----------|
| TC-062 | No web wishlist route | Patrol TC-086 when keys added |
| TC-603 | Wishlist in-memory only | Manual restart test; no API |
| TC-178 | No Patrol flow for the Stripe 3DS sheet (open item M4) | Manual until a native-sheet Patrol flow is written |
| Patrol on Android | Build blocked by a Gradle loopback error (recorded 2026-10-18) | A system/network change that only the owner can make; an agent must not attempt it |
| Mobile Patrol for refunds, saved addresses, payment methods, offline | Missing `ValueKey`s | Add keys in `lib/features/*/keys.dart` (Phase 10, item 50) |
| Flag-dependent E2E and API runs | Need a replica set and the manual-capture stack (backend 5055, web 5174, database `tokomart_manual` on 27018) | Start that stack separately on those ports; never touch 5000/5173 or the 27017 database |
| Stripe webhook scenarios (TC-229, TC-230) in a hosted run | The endpoint must subscribe to `payment_intent.canceled` | Stripe dashboard setup by the owner |
| TC-052 automation | Polling timing | Manual QA or Playwright with long timeout |
| TC-605 automation | Native notification + poll | Manual primary; Patrol with device permissions optional |

Removed from this list: the unit and component harness blockers (both exist now) and TC-202, TC-204, TC-230 (moved to Integration).

---

## 10. Automation status (updated 2026-11-05)

Read-only grep of `TC-` ids in the existing specs. This is a traceability map, not a test result: nothing was run.

| Suite | File | Scenario ids it references |
|-------|------|----------------------------|
| Playwright web | `buyer/login.spec.ts` | TC-001 |
| | `buyer/product-browse.spec.ts` | removed 2026-11-28 (TC-010, TC-011 are integration tests now) |
| | `buyer/product-detail.spec.ts` | removed 2026-11-28 (TC-012 and TC-014 are component tests now, TC-013 is trimmed) |
| | `buyer/checkout.spec.ts` | TC-022, TC-025, TC-029, TC-500 (TC-023 and TC-024 removed 2026-11-28; folded in on 2026-11-05 from the deleted `stripe-checkout.spec.ts`). Run on 2026-11-05 against the manual-capture stack: 3 full runs in a row, all seven tests pass. The tests read the new order from `GET /api/orders` and check its status, payment state and seller, the order history list, the order detail page and the emptied cart; TC-025 checks one order per seller with 8% tax each; TC-029 covers the browser's own required check and the app's messages for spaces (see each scenario for what is still not asserted). Every test creates its own in-stock product through the API (TC-022 finds it through the product list search), so none depends on the first product in the catalog or on its stock. The legacy flow was not run. `stripe-checkout.spec.ts` held two more tests, `TC-STRIPE-01` and `TC-STRIPE-02`; they were removed as duplicates of TC-024, TC-143 and TC-146, and the file is gone |
| | `playwright.config.ts` | The `web-buyer` project is limited to **one worker** (2026-11-05). The buyer specs share one buyer and its server-side cart, and each clears it before every test. Run in parallel, three of them failed in 3 of 3 runs (wrong cart counts, a missing checkout button, a variant order); with the limit, the same run passes 3 of 3 even when more workers are requested |
| | `buyer/variant-checkout.spec.ts` | TC-098 (TC-105 and TC-106 removed 2026-11-28) |
| | `buyer/order-cancellation.spec.ts` | TC-153 (built and run 2026-11-28: passed on the second run, after a web fix) |
| | `mixed/cart-isolation.spec.ts` | TC-109 |
| | `mixed/refund-journey.spec.ts` | TC-164 (opt-in, Stripe test mode; built and run 2026-11-28, passed) |
| | `mixed/product-catalog-visibility.spec.ts` | TC-008, TC-065 |
| | `seller/seller-access.spec.ts` | TC-054 |
| | `seller/seller-cancel-order.spec.ts` | TC-049 (built and run 2026-11-28, passed) |
| | `seller/seller-product-wizard.spec.ts` | TC-064 |
| | `seller/seller-simple-product-crud.spec.ts` | TC-042, TC-044, TC-045, TC-046, TC-122 |
| | `seller/seller-variant-product-crud.spec.ts` | TC-046, TC-120, TC-121 |
| Playwright API | `api/auth.api.spec.ts` | TC-232, TC-233, TC-132, TC-234 (`{ tag }` annotations added 2026-10-24) |
| | `api/cart.api.spec.ts` | TC-107, TC-108, TC-132 (`{ tag }` annotations; the old TC-109 reference was wrong, TC-109 is the web UI scenario) |
| | `api/coupons.api.spec.ts` | TC-057 (`{ tag }` annotation added 2026-10-25; uses a fresh buyer and deletes its coupon) |
| | `api/order-isolation.api.spec.ts` | TC-110, TC-111 (`{ tag }` annotations added 2026-10-25; fresh buyers, positive controls, cleanup) |
| | `api/orders.api.spec.ts` | TC-025, TC-026, TC-033, TC-056, TC-257 (`{ tag }` annotations added 2026-10-25; fresh buyer, exact amounts, cleanup; TC-033 asserts 409 for COD; products now carry explicit shipping settings, TC-257 covers free, per-option fees and the first-option fallback) |
| | `api/seller-products.api.spec.ts` | TC-303 to TC-311 (TC-303 and TC-304 to TC-311 new 2026-10-27; fresh sellers per worker, unique product names so tests run in parallel, cleanup in afterAll; 101 tests passed 3 times against a private backend and test database) |
| | `api/rate-limit.api.spec.ts` | TC-114 to TC-119 (`{ tag }` annotations added 2026-10-25; limits probed from the backend, serial mode, `@low-limit` tag for TC-117 to TC-119) |
| | `api/reviews.api.spec.ts` | TC-035, TC-036 (`{ tag }` annotations added 2026-10-25; fresh buyer, TC-036 covers a pending and a shipped order, TC-035 checks the product rating and count, cleanup of what the API allows) |
| | `api/security.api.spec.ts` | TC-132 to TC-136 (tag annotations existed; TC-134 now has a positive control and cleanup 2026-10-25) |
| | `api/stripe-webhook.api.spec.ts` | 2 tests, titled with their scenario ids since 2026-11-02 (they were `TC-STRIPE-WH-01` and `TC-STRIPE-WH-02`). `TC-229` is a wrong `stripe-signature`, 400 `{ error: "Invalid signature" }`. `TC-295`, also tagged TC-193, is (a credit-card order with no payment intent: 426 under `manual_capture`, 201 under legacy, recorded as a known gap; rewritten 2026-10-25). Both passed on 2026-11-02 on each `CHECKOUT_FLOW` value against a private backend. **Not covered by this spec:** TC-229 with no signature header (checked by hand, 400), debit-card and cash on delivery (TC-193 step 2), and a valid signature (TC-230, integration suite) |
| | `api/health.api.spec.ts` | TC-298 (tags added 2026-10-25) |
| | `api/seller-access.api.spec.ts` | TC-048, TC-053, TC-054 (`{ tag }` annotations added 2026-10-25; fresh buyer, unique product names, cleanup) |
| | `api/users.api.spec.ts` | TC-113 (`{ tag }` annotation added 2026-10-25) |
| Patrol | `0_auth/login_test.dart` | TC-067 |
| | `0_auth/signup_test.dart` | tagged TC-068, but its comment describes signup with valid data, which is TC-070; TC-068 (auth-gate redirect) is not covered by this file. Fix the tag |
| | `1_seller/*` (8 files) | TC-090, TC-091, TC-615 to TC-620 |
| | `2_buyer/simple_cod`, `simple_new_credit`, `simple_saved_credit` | TC-095, TC-097, TC-096 |
| | `2_buyer/variant_cod` | TC-101 (`variant_new_credit` and `variant_saved_credit`, TC-103 and TC-104, removed 2026-11-28) |

**Automation with its own id series (not in the scenario docs):** these files carry ids that have no scenario entry, so they are not traceable to the 259 scenarios yet.

| File | Own ids | Likely scenarios |
|------|---------|------------------|
| web `buyer/card-checkout-authorization.spec.ts` | TC-143, TC-144, TC-146, TC-147 (also TC-151), TC-148, TC-400; formerly TC-AUTH-01 to 06, renamed 2026-11-04 to follow the `TC-<NNN>` rule | TC-AUTH-01 was TC-143, 02 was TC-144, 03 was TC-148, 04 was TC-146, 05 was TC-147 and TC-151, 06 had no scenario and is the new TC-400. Run on 2026-11-04 against the running manual-capture stack: all six tests pass, 3 full runs in a row. TC-147 had failed 3 of 3 runs because a click on Stripe's 3DS button made right after it appears is ignored; the test now clicks until the result shows and cancels through the modal's own Cancel button |
| web `buyer/checkout.spec.ts` (was `buyer/stripe-checkout.spec.ts`, folded in and deleted 2026-11-05) | TC-500; formerly TC-STRIPE-04. TC-STRIPE-01 and TC-STRIPE-02 were removed on 2026-11-05 | TC-STRIPE-01 duplicated TC-024 and TC-143, and TC-STRIPE-02 duplicated TC-146 (both are covered by stronger tests); TC-STRIPE-04 had no scenario and is the new TC-500 |
| web `buyer/local-payment-settlement.spec.ts` | TC-AUTH-03 | S5 settlement path (check) |
| API `stripe-webhook.api.spec.ts` | TC-229, TC-295 (also tagged TC-193); formerly titled TC-STRIPE-WH-01 and TC-STRIPE-WH-02, renamed 2026-11-02 to follow the `TC-<NNN>` rule | TC-229 was WH-01. TC-295 was WH-02 and was rewritten on 2026-10-25: it used to expect 402 for a missing payment intent, which the code never returns; it now uses a real product and asserts 426 under `manual_capture` and records the legacy result (order accepted unverified) as a known gap, TC-295 |

**No ids at all:** web `mixed/role-switch.smoke.spec.ts`. The Patrol settlement test was split on 2026-11-08 into four one-test files whose titles carry scenario ids (TC-182, TC-180, TC-179, TC-401). Recommended fix (owner): either add scenarios for the remaining `TC-AUTH-xx` ids or rename them to the scenario ids above.

**Not yet automated at E2E or API:** all of TC-137–231 except TC-143, TC-144, TC-146, TC-147, TC-148 and TC-151 (`card-checkout-authorization.spec.ts`) and TC-193 and TC-229 (`stripe-webhook.api.spec.ts`), plus the pagination, mobile browse/cart/wishlist and most P1 mobile scenarios listed in §4b.

---

## Downstream

| Skill | Input |
|-------|-------|
| `/generate-tests` | This file + filtered views. Phases 1–7 are the original plan; the 2026-10 work starts at **Phase 8** (app-side layers, agent-doable) then Phases 9–11 (API and E2E, owner) |
| `/review-tests` | Strategy + `docs/test-cases/test-scenarios.md` |
