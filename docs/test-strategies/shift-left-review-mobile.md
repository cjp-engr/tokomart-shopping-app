# Shift-left review: mobile (the scenarios no earlier review covered)

> **Date:** 2026-11-30. **Scope:** 63 of the 81 mobile scenarios. The other 18 were reviewed already (checkout, cancellations and refunds). Read from `test-scenarios-mobile.md`, the strategy rows, the Patrol tests and `frontend-mobile/test`. Existing tests were found by tag and by topic, never run.
> **Not read:** the bodies of the Patrol files (the six seller product files, the checkout files). Where a row says "verify", the call rests on the scenario text and the file name.

## What is different about mobile

- **There is no test of the main logic holders.** `frontend-mobile/test` has no test for `CartBloc`, `WishlistBloc`, `ProductBloc` (paging), `AuthBloc`, the router redirect, or the login, signup, cart and product screens. Almost every row below that moves down needs a new test, not a link to an existing one.
- **Some rules sit in the wrong place to test.** The router redirect is a closure inside `app_router.dart`; the cart's checkbox selection and "select all" live in the screen's own state, not in `CartBloc`; the password rule is an inline validator in the screens. Lift the redirect into a function first (the way the web cart rules were lifted); the screens can take widget tests as they are.
- **Flutter makes the lower layers cheap.** Blocs and widgets are testable with `flutter test`, no device needed, which is why 32 of the 63 scenarios can move down.

## 1. Layer assignment

Codes: U unit (a function or a bloc), CMP widget test, I integration, API, E-MOB Patrol, Manual, Blocked, trim (covered elsewhere), N/A.

| TC | Scenario | REQ | Current layer | Recommended layer | Rule used | Why this layer | Why not lower | Existing test |
|---|---|---|---|---|---|---|---|---|
| 067 | Mobile login smoke (Patrol baseline) | AUTH-03 | E-MOB | **E-MOB** | Q6, R7 | The one login journey on a device; smoke S2 starts here. Add logout to the same journey (TC-071) | The login call is API TC-232; the screen and the redirect after it need the app | `0_auth/login_test.dart` (no tc tag) |
| 068 | Auth gate redirects unauthenticated user to login | PAR-01 | E-MOB | **E-MOB** | Q6, R7 | The one auth-gate journey on a device (an unauthenticated user is sent to login). The redirect rule itself is U (TC-069, TC-600, TC-611) | The rule is U; the gate working inside the real app is not | `0_auth/signup_test.dart` (tagged TC-068 but it tests signup) |
| 069 | Authenticated user redirected away from login/signup | PAR-01 | E-MOB | **U** | Q1 | The redirect rule in `app_router.dart` is a small decision on the auth status and the location: lift it into a function and test every status and route | — | **none** |
| 070 | Mobile signup with minimum password rules | PAR-03 | E-MOB | **CMP** | Q2, R12 | The 6-character rule is an inline validator in `signup_screen.dart` (the API also asks for 6): a widget test with the auth bloc mocked | No server is needed | **none** |
| 071 | Mobile logout clears session and returns to login | AUTH-13 | E-MOB | **U** | Q1, R11 | `AuthLogoutRequested` in `AuthBloc` clears the session; test the bloc. The device check is one step of the TC-067 journey | Bloc logic needs no device | **none** |
| 072 | Browse products home after login | CAT-01 | E-MOB | **E-MOB** | Q6, R7 | The one browse smoke on a device (S2: login, browse, the cart is visible) | The home list is the API and `ProductBloc`; what a person sees needs the app | **none** |
| 073 | Open cart from products screen (S2 smoke) | CART-10 | E-MOB | **trim** | R7 | Opening the cart is the last step of the TC-072 journey (S2); one Patrol test covers both | — | TC-072 |
| 074 | Search products by keyword | CAT-04 | E-MOB | **I** | Q3, R1, R11 | Search is a text-index query in the backend; the web list test already covers it. The bloc only passes the term | A mock would hide the query | `productController.list.integration.test.ts` (topic) |
| 075 | Filter products by category | CAT-03 | E-MOB | **I** | Q3, R1, R11 | The category filter is the same backend query | Same as TC-074 | `productController.list.integration.test.ts` (topic) |
| 076 | Product detail — select variant and add to cart | PRC-02 | E-MOB | **trim** | R7 | TC-101 selects a variant and checks out on a device; the Add-to-Cart guard is TC-102 as a widget test | — | TC-101; TC-102 |
| 077 | Add, update quantity, and remove cart item (mobile) | CART-01 | E-MOB | **U** | Q1 | `CartBloc` add, change quantity and remove. The device journey is part of TC-095 (cart, then checkout) | Bloc logic needs no device | **none**: there is no `CartBloc` test |
| 078 | Cart checkbox subset checkout | CART-05 | E-MOB | **E-MOB** | Q6, R11 | One case that a checked subset reaches checkout. The selection lives in the cart screen's own state (`cart_screen.dart`), not the bloc, so a widget test covers the screen and one Patrol test the hand-over to checkout | The hand-over crosses two screens | **none** |
| 079 | Checkout button disabled when no items selected | CART-05 | E-MOB | **CMP** | Q2, R12 | The checkout button is disabled when nothing is checked: one widget state | No server is needed | **none** |
| 080 | Select all / deselect all cart checkboxes | CART-05 | E-MOB | **CMP** | Q2, R12 | Select all and deselect all are screen state | No server is needed | **none** |
| 081 | Per-seller delivery option on cart (mobile) | CART-04, PRC-05 | E-MOB | **U** | Q1, R11 | The fee for a chosen delivery option is already unit-tested (`seller_shipping_test.dart`, `delivery_caption_test.dart`) and API TC-257; the multi-seller journey TC-083 carries one choice | — | `seller_shipping_test.dart`, `delivery_caption_test.dart` |
| 082 | Voucher selection passed via route extra | CART-04, CPN-03 | E-MOB | **U** | Q1 | The voucher selection goes into the checkout payload, already unit-tested; the apply journey is TC-093 | — | `checkout_session_payload_test.dart` |
| 085 | Confirm receipt when order shipped (mobile) | FUL-06 | E-MOB | **I** | Q3, R1, R11 | `confirmOrderReceived` is the backend rule (integration test exists); the button is a widget state | It depends on stored state | `orderDelivery.integration.test.ts` (topic) |
| 086 | Add and remove product from wishlist | PAR-02 | E-MOB | **U** | Q1 | `WishlistBloc` toggle is in-memory logic (mobile only, no API) | No server or device is needed | **none** |
| 087 | Wishlist clear all | PAR-02 | E-MOB | **U** | Q1 | `WishlistBloc` clear | Same as TC-086 | **none** |
| 088 | Follow and unfollow seller from seller profile | PRO-03 | E-MOB | **U** | Q1, R11 | `UserProfileBloc` follow and unfollow; the server rule is API TC-290 | The rule is server side | **none** |
| 089 | Become a seller (mobile) | AUTH-06 | E-MOB | **E-MOB** | Q6, R7 | Smoke S3 starts here: the one become-a-seller journey on a device (web TC-041) | The role change is the API; the screens after it need the app | **none** |
| 090 | Seller creates simple product — mobile 6-step wizard | SEL-06 | E-MOB | **E-MOB** | Q6, R7 | Smoke S3: the one simple-product wizard journey | Product rules are API TC-304 to TC-311 and unit tests | `1_seller/add_product_simple_test.dart` (no tc tag) |
| 091 | Seller creates variant product — mobile 6-step wizard | SEL-03, SEL-06 | E-MOB | **E-MOB** | Q6, R7 | Smoke S3: the one variant wizard journey (variants are set up inside the wizard) | Variant rules are API and unit tests | `1_seller/add_product_variant_test.dart` (no tc tag) |
| 092 | Seller advances order through status pipeline (mobile) | FUL-01 | E-MOB | **E-MOB** | Q6, R7 | The one seller pipeline journey on a device (smoke S4 leg). The allowed moves are `seller_bloc_status_test.dart` and `VALID_TRANSITIONS` | The status buttons need the app | `seller_bloc_status_test.dart` (topic) |
| 093 | Seller voucher CRUD and buyer apply (mobile) | CPN-01, CPN-02, CPN-03 | E-MOB | **E-MOB** | Q6, R7 | The one voucher journey on mobile: the seller creates, the buyer applies. Discount math and reasons are backend tests (couponRules, validate) | Two roles and several screens | **none** |
| 094 | Preview product as buyer from seller dashboard | SEL-07 | E-MOB | **CMP** | Q2, R12 | The preview mode of the product screen reached from the dashboard is a widget state (web preview, TC-045, is a separate page) | No server is needed | **none** |
| 102 | Add to cart blocked without variant — mobile guard (Patrol) | PRC-10 | E-MOB | **CMP** | Q2, R12 | `product_detail_screen.dart` shows "Select all options to continue" and disables the buttons until every option is chosen: a widget test (TC-613 is its alias) | No server is needed | **none** |
| 172 | Save a new address at checkout (mobile) | PRO-01 | E-MOB | **CMP** | Q2, R12 | The save-this-address switch and its payload: a widget test (the payload builder is unit-tested) | No server is needed | `checkout_session_payload_test.dart` (topic); no widget test |
| 173 | Edit a saved address (mobile) | PRO-01 | E-MOB | **CMP** | Q2, R12 | The edit-address sheet: a widget test with the auth bloc mocked | No server is needed | **none** |
| 174 | Deleting a saved address asks for confirmation (mobile) | PRO-01 | E-MOB | **CMP** | Q2, R12 | The delete confirmation is a dialog | No server is needed | **none** |
| 175 | Payment Methods screen — list, set default, delete a card (mobile) | PRO-02 | E-MOB | **CMP** | Q2, R12 | The Payment Methods screen (list, set default, delete): a widget test; the server rules are API | No server is needed | **none**; no Patrol keys exist for this screen |
| 176 | Card checkout reserves the amount and explains it (mobile) | PAY-02 | E-MOB | **CMP** | Q2, R12, R5 | The text that explains the reservation is a notice (a widget test exists for it); the card journey on a device is TC-097, which uses the same Patrol file | No server is needed for the text | `order_payment_notice_card_test.dart` (topic); `2_buyer/simple_new_credit_checkout_test.dart` (shared with TC-097) |
| 179 | Buyer order detail shows payment notices (mobile) | PAY-02 | CMP | **CMP** | Q2, R12 | Agrees with the strategy: payment notices are widget tests. The opt-in Patrol test (tc-179) repeats them | No server is needed | `order_payment_notice_card_test.dart`; `2_buyer/local_charged_payment_notice_test.dart` (tc-179, opt-in) |
| 182 | Seller accepts a pending card order (mobile) | PAY-02, FUL-04 | E-MOB | **E-MOB** | Q6, R7 | The one seller-accepts journey on a device (smoke S5 leg). The acceptance rule is integration; the dialogs are widget tests | The accept flow needs the app | `1_seller/local_seller_accepts_order_test.dart` (tc-182, opt-in); `seller_dashboard_accept_test.dart` |
| 188 | Offline banner (mobile) | PAR-07 | CMP | **CMP** | Q2, R12 | Agrees with the strategy: the offline banner is one widget driven by `ConnectivityCubit`; the airplane-mode check stays manual | No server is needed | **none** found |
| 401 | An order the seller never accepted shows "Reservation released" (mobile) | PAY-04 | E-MOB | **CMP** | Q2, R9, R12 | The "Reservation released" text is one notice (`order_payment_notice_test.dart` covers the wording); the deadline rule is TC-203 at integration. TC-180 already shows this notice on a device, so the opt-in Patrol test repeats it | No server is needed for the text | `order_payment_notice_test.dart`, `order_payment_notice_card_test.dart` (topic); `2_buyer/local_expired_order_notice_test.dart` (tc-401, opt-in) |
| 502 | The "Inspect before you pay" note shows under Cash on Delivery at checkout, and only then (mobile) | ORD-14 | CMP | **CMP** | Q2, R12 | Agrees with the strategy (new scenario) | No server is needed | `cash_on_delivery_notice_test.dart` |
| 504 | A delivered Cash on Delivery order shows the "Inspect before you pay" note instead of the refund policy (mobile) | REF-02 | CMP | **CMP** | Q2, R12 | Agrees with the strategy (new scenario) | No server is needed | `refund_cod_panel_test.dart`, `cash_on_delivery_notice_test.dart` |
| 600 | Mobile auth gate vs web guest browse | PAR-01 | E-MOB | **trim** | R7 | The auth gate on a device is TC-068; the redirect rule is TC-069 as a unit test. "Versus web guest browse" is a parity note, not a rule | — | TC-068, TC-069 |
| 601 | Mobile seller wizard step count | SEL-06 | E-MOB | **trim** | R7 | TC-090 and TC-091 walk through every wizard step, so a step count adds nothing (same as web TC-061) | — | TC-090, TC-091 |
| 602 | Mobile cart checkbox subset (parity assertion) | CART-05 | E-MOB | **trim** | R11 | A parity restatement of TC-078; web TC-063 is the matching case | — | TC-078 |
| 603 | Wishlist in-memory only — no API persistence | PAR-02 | Manual | **Blocked** | — | The wishlist has no API; nothing to persist. The strategy keeps it Blocked | — | — |
| 604 | Notifications bell is UI stub (no-op) | None yet | Manual | **Manual** | — | The bell does nothing; nothing to assert | — | — |
| 605 | Seller local order notification and deep link | PAR-04 | Manual | **Manual** | R9 | A native notification and polling timing; keep Manual | — | — |
| 606 | Mobile signup accepts 6-character password | PAR-03 | E-MOB | **trim** | R7 | The 6-character rule is TC-070 (one widget test) | — | TC-070 |
| 607 | Cart restored after re-login (mobile) | CART-01, CART-08 | E-MOB | **U** | Q1, R11 | `CartLoadRequested` loads the server cart into the bloc; the server keeps it per user (web TC-006 is API). Test the bloc with a fake remote | Persistence is the API; the bloc is plain logic | **none** |
| 608 | Buyer sees new seller listing in catalog (mobile) | CAT-01 | E-MOB | **trim** | R11 | A new listing shows in the list is a backend rule (integration test); web TC-065 is the one cross-role journey | — | `productController.list.integration.test.ts` (topic); web TC-065 |
| 609 | Sale price strikethrough on product detail (mobile) | PRC-08 | E-MOB | **CMP** | Q2, R12 | The struck-through price is drawn by `cart_item_tile.dart` and the product screen; a widget test | No server is needed | **none** |
| 610 | Seller's own products hidden from buyer catalog (mobile) | CAT-10 | E-MOB | **I** | Q3, R1, R11 | The server leaves out the seller's own products (`excludeSellerId`); the bloc passes the id | The filter is a database condition | `productController.list.integration.test.ts` (topic) |
| 611 | Buyer blocked from seller routes (mobile auth gate + role) | AUTH-07, PAR-01 | E-MOB | **U** | Q1, R8 | The redirect rule (TC-069) plus the role check, which is API TC-053; the scenario's Playwright-API leg duplicates TC-053 | The role check is API TC-053 | API TC-053 |
| 612 | Invalid login shows error (mobile) | AUTH-04, AUTH-11 | E-MOB | **U** | Q1, R11 | `AuthBloc` turns a failed login into the server message. The rule (the same reply for a wrong password and an unknown email) is the API (TC-233 covers the wrong password only) | The rule is server side | **none**; API TC-233 |
| 613 | Add to cart blocked without variant (mobile) | Alias of TC-102; see that case | E-MOB | **N/A** | — | Alias of TC-102; counted once | — | — |
| 614 | Cart quantity capped at stock (mobile) | INV-07 | E-MOB | **U** | Q1, R3 | `CartBloc` clamps the quantity to the stock; test stock − 1, stock, stock + 1 and a variant stock | — | **none** |
| 615 | Seller views simple product in seller dashboard (mobile Read) | SEL-09 | E-MOB | **E-MOB** | Q6, R7 | Read of a simple product: step one of the simple CRUD journey on a device | The dashboard list needs the app | `1_seller/read_product_simple_test.dart` (no tc tag) |
| 616 | Seller edits simple product from dashboard (mobile Update) | SEL-04 | E-MOB | **E-MOB** | Q6, R7 | Edit a simple product: step two of the same journey. The update rules are API | The wizard re-opened with data needs the app | `1_seller/edit_product_simple_test.dart` (no tc tag) |
| 617 | Seller deletes simple product from dashboard (mobile Delete) | SEL-04 | E-MOB | **E-MOB** | Q6, R7 | Delete a simple product with its confirmation: step three. Ownership is API | The confirm dialog and the list update need the app | `1_seller/delete_product_simple_test.dart` (no tc tag) |
| 618 | Seller views variant product in dashboard (mobile Read) | SEL-09 | E-MOB | **trim** | R7, R11 | The same read as TC-615 on a variant product; TC-091 already creates one and lands on the dashboard. **Verify the steps match before removing the Patrol test; I did not read it** | — | `1_seller/read_product_variant_test.dart`; TC-615, TC-091 |
| 619 | Seller edits variant product from dashboard (mobile Update) | SEL-03, SEL-04 | E-MOB | **E-MOB** | Q6, R7 | The one variant edit on a device: per-variant price and stock have their own screen. The server rules are API | Per-variant editing is a distinct screen | `1_seller/edit_product_variant_test.dart` (no tc tag) |
| 620 | Seller deletes variant product from dashboard (mobile Delete) | SEL-04 | E-MOB | **trim** | R7, R11 | The same delete as TC-617 on a variant product. **Verify the steps match before removing the Patrol test; I did not read it** | — | `1_seller/delete_product_variant_test.dart`; TC-617 |
| 621 | Initial product list loads first 20 products | CAT-11 | E-MOB | **U** | Q1 | `ProductBloc` loads the first page of 20 and sets `hasMore` | Bloc logic needs no device | **none** |
| 622 | Scrolling to the bottom loads more products | CAT-11 | E-MOB | **CMP** | Q2, R12 | Scrolling near the bottom asks the bloc for the next page: a widget test with a scroll | No server is needed | **none** |
| 623 | Loading spinner visible while fetching more products | CAT-11 | E-MOB | **CMP** | Q2, R12 | The spinner shows while `isLoadingMore` is true: a widget state | No server is needed | **none** |
| 624 | No further fetch when all products are loaded | CAT-11 | E-MOB | **U** | Q1 | `ProductBloc` does not fetch again when `hasMore` is false or a load is running | Bloc logic needs no device | **none** |

## 2. Overlap analysis

| Requirement | Layers where it appears | What each layer proves | Verdict | Action |
|---|---|---|---|---|
| REQ-PAR-01 auth gate | E-MOB TC-068, TC-600; E-MOB+API TC-611; E-MOB TC-069 | Four device tests of one redirect rule | ❌ | Lift the rule into a function (U); keep TC-068 as the one device test; trim TC-600; TC-611's API leg is TC-053 |
| REQ-CART-05 checkbox selection | E-MOB TC-078, TC-079, TC-080, TC-602 | Subset, button state, select all, and a parity restatement | ⚠️ | Widget tests for TC-079 and TC-080; keep TC-078 as the one device case; trim TC-602 |
| REQ-PAR-03 mobile password rule | E-MOB TC-070, TC-606 | The same 6-character rule twice | ❌ | One widget test (TC-070); trim TC-606 |
| REQ-CAT-03, 04, 10 search, filter, own products | E-MOB TC-074, TC-075, TC-608, TC-610 | Four device tests of one server query | ❌ | Covered by the backend list test; the bloc passes the parameters; keep only TC-072 on the device |
| REQ-SEL-04 seller product CRUD | E-MOB TC-615 to TC-620 (six Patrol files) | Read, edit and delete on a simple and on a variant product | ⚠️ | Keep the simple journey (615, 616, 617) and the variant edit (619); trim 618 and 620 after checking their steps |
| REQ-SEL-06 wizard | E-MOB TC-090, TC-091, TC-601 | Two wizard journeys and a step count | ⚠️ | Keep TC-090 and TC-091; trim TC-601 |
| REQ-PAY-02, REQ-PAY-04, REQ-CAN-01 payment notices | E-MOB TC-179, TC-401, TC-176 (opt-in Patrol tests); CMP `order_payment_notice_*_test.dart` | The same notice text on a device and in a widget | ⚠️ | The widget tests prove the text; keep TC-180 (cancel) and TC-182 (accept) as the device journeys |
| REQ-ORD-10 card checkout | E-MOB TC-096, TC-097 and TC-176 (TC-097 and TC-176 share a file) | Saved and new card, and the reservation text | ⚠️ | Decided in the checkout review; TC-176 is merged into TC-097's file |

## 3. Shift-left opportunities

**E-MOB to U (a function or a bloc):** TC-069, TC-071, TC-607, TC-077, TC-081, TC-082, TC-612, TC-614, TC-086, TC-087, TC-088, TC-621, TC-624, TC-611.
**E-MOB to CMP (a widget test):** TC-070, TC-609, TC-079, TC-080, TC-102, TC-094, TC-622, TC-623, TC-172, TC-173, TC-174, TC-175, TC-176, TC-401.
**E-MOB to I (the backend list and delivery rules, already tested):** TC-074, TC-075, TC-610, TC-085.
**Trim (covered by another case):** TC-073, TC-076, TC-600, TC-601, TC-602, TC-606, TC-608, TC-618, TC-620.
**Single device cases that stay:** TC-067 (login and logout), TC-068 (auth gate), TC-072 (browse, with TC-073), TC-078 (cart subset), TC-089 (become a seller), TC-090 and TC-091 (wizards), TC-092 (pipeline), TC-093 (voucher), TC-615 to TC-617 and TC-619 (seller product), TC-182 (seller accepts).

## 4. Gaps

- **No test for these logic holders:** `CartBloc`, `WishlistBloc`, `ProductBloc` paging, `AuthBloc`, `UserProfileBloc`, the router redirect, and the login, signup, cart, product-detail, address and payment-methods screens.
- **Scenarios that had no requirement:** TC-073, TC-102, TC-615, TC-618 and TC-621 to TC-624 got one on 2026-11-30 (REQ-CART-10, REQ-PRC-10, REQ-SEL-09, REQ-CAT-11; the web twin TC-014 got REQ-PRC-10). TC-604 (the bell stub) still has none.
- **Patrol tags:** most Patrol files carry no `tc-` tag (login, signup, the six seller files, the three checkout files without ids); the strategy matches them by file name. TC-068's mapped file tests signup, not the gate.
- **No Patrol keys** for the address and payment-methods screens (the strategy notes this); moving those four scenarios to widget tests avoids needing them.

## 5. Pyramid summary

**Current** (the scenario's Suggested Layer):
```
E-MOB    ████████████████████████████  56
CMP      ██                            4
Manual   ██                            3
```
**Recommended:**
```
E-MOB    ███████                       14
I        ██                            4
CMP      █████████                     18
U        ███████                       14
Manual   █                             2
Blocked  █                             1
trim     █████                         9
N/A      █                             1
```
Today 56 of 63 scenarios (89%) are device tests. Recommended, 14 stay on a device (22%), 9 are trimmed, and 36 move to unit, widget or integration tests. The base is thin: the layers that most rows move to have no tests yet.

## 6. Open questions

1. **TC-618 and TC-620** (variant read and delete): I recommend trimming them because they look like TC-615 and TC-617 on a variant product. I did not read the Patrol files; compare the steps first.
2. **TC-401, TC-179 and TC-176** each have an opt-in Patrol test that repeats a notice a widget test already proves. Say whether to remove those Patrol tests (they need a local Stripe stack to run).
3. **Cart selection** lives in `cart_screen.dart` state while `CartBloc` also has a `CartItemSelectionChanged` event. Is the bloc event used, or dead code?
4. ~~**TC-073, TC-102, TC-615, TC-618, TC-621 to TC-624** have no requirement entry~~ **Done 2026-11-30** (the owner agreed): four requirements were added, each checked against the code.
5. **TC-605** stays Manual, **TC-604** (the bell stub) stays Manual, **TC-603** stays Blocked.

## 7. Hand-off

Recommended layer per scenario, in plain words:
- **Stay on a device (Patrol):** TC-067, TC-068, TC-072, TC-078, TC-089, TC-090, TC-091, TC-092, TC-093, TC-182, TC-615, TC-616, TC-617, TC-619.
- **Unit test (a function or a bloc):** TC-069, TC-071, TC-077, TC-081, TC-082, TC-086, TC-087, TC-088, TC-607, TC-611, TC-612, TC-614, TC-621, TC-624.
- **Widget test:** TC-070, TC-079, TC-080, TC-094, TC-102, TC-172, TC-173, TC-174, TC-175, TC-176, TC-179, TC-188, TC-401, TC-502, TC-504, TC-609, TC-622, TC-623.
- **Integration (the backend, already tested):** TC-074, TC-075, TC-085, TC-610.
- **Trim:** TC-073, TC-076, TC-600, TC-601, TC-602, TC-606, TC-608, TC-618, TC-620.
- **Unchanged:** TC-604, TC-605 manual, TC-603 blocked, TC-613 alias.

**Applied to the strategy on 2026-11-30** (the owner asked for it): 42 rows changed layer in `test-strategy.md` and its views, and the other 21 already agreed. The pyramid there is now E2E Mobile 21 (was 59), Unit 44, Component 38, Integration 49, Trim 23. The tests the review calls for are listed in item 45d of the strategy. No Patrol file was removed: TC-618 and TC-620 have files, and they wait for you to compare their steps first.
