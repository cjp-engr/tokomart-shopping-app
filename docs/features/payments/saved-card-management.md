# Saved card management (mobile)

| | |
|---|---|
| **Area** | Payments |
| **Roles** | Buyer |
| **Support** | Backend (`/api/auth/payment-methods`), mobile (Payment Methods screen). The web app reads and changes saved cards through the same endpoints (`frontend/src/config/api.ts`, `AuthContext`); this document covers only the mobile screen and web was not checked for this change |
| **Last verified** | 2026-12-12 on branch `feat/main-shift-left-testing-12122026`, uncommitted working tree (`flutter analyze` and `payment_methods_screen_test.dart`; see Status) |

## What it does

The Payment Methods screen (`PaymentMethodsScreen`, route `/profile/payment-methods`) lists the buyer's saved cards with brand, last four digits and expiry, marks the default card, lets the buyer make another card the default, and deletes a card after a confirmation dialog. It shows a message when the server answers, and an empty state when no card is saved. The rules of the requests themselves (REQ-PAY-14) are in the bloc: `PaymentBloc` handles `LoadSavedPaymentMethods`, `SetDefaultPaymentMethod` and `DeletePaymentMethod`.

## Main rules

- **One action at a time.** After a set-default or a delete is sent, the default and delete buttons of every card are off until the server answers. The bloc answers every action with the same `PaymentMethodsLoaded` state, so with two requests in flight the first answer used to be shown as the success of the second (for example "Card deleted successfully" while the delete had not been answered).
- **Every attempt ends in a visible state change.** The bloc emits `UpdatingSavedPaymentMethod` when a set-default or delete starts, and then either `PaymentMethodsLoaded` or `PaymentFailed`. Without it, two refusals in a row were the same `PaymentFailed` state, BLoC dropped the second one, and the screen never learned the second attempt had finished: every button stayed off. The cards stay on screen during the update.
- **A message only for its own action.** "… set as default" or "Card deleted successfully" appears only after the server accepted that action. A refused action shows its own failure message (`failedToSetDefaultPaymentMethod`, `failedToDeleteCard`) and never a success message.
- **A refusal keeps the cards on screen** and turns the buttons back on, so the buyer can try again. Only a failed load shows the full-screen error with Retry.
- The default card's own set-default button is off. A default card can be deleted.

## Known limitations

- The guard is on the screen, not in the bloc: another screen that sends the same events to a shared `PaymentBloc` is not covered.
- Closing the confirmation dialog or leaving the screen does not cancel a request that was already sent.

## Status

| | |
|---|---|
| Implemented | Yes, in the working tree (uncommitted): `payment_methods_screen.dart`, `payment_bloc.dart`, `payment_state.dart` |
| Verified | 2026-12-12: `flutter analyze` on the changed screen, bloc folder and test file found no issues, and `payment_methods_screen_test.dart` passed (30 tests: 6 in "overlapping actions", 3 in "the same refusal twice in a row"). Before each fix the new tests failed: "Card deleted successfully" was shown while the delete was unanswered, and after the same refusal twice the buttons stayed off. The full mobile suite was not run, so other tests of `PaymentBloc` were not rerun after it gained a new state. Not tried on a device or emulator |
| Enabled | Always on; there is no flag |
| Deployed | Not deployed |

## Code

`frontend-mobile/lib/features/profile/presentation/screens/payment_methods_screen.dart`, `frontend-mobile/lib/features/checkout/bloc/payment_bloc.dart`, `frontend-mobile/lib/features/checkout/bloc/payment_state.dart`, `frontend-mobile/test/features/profile/payment_methods_screen_test.dart` (groups "overlapping actions" and "the same refusal twice in a row"). Related: [order placement and its recovery](../cart-checkout/order-placement-recovery.md) (same review, backend side).
