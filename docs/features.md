# TokoMart feature inventory

One line per feature, grouped by area. Each link goes to a file that holds the rules, support (backend, web, mobile) and status of that feature. Implemented code does not prove a feature is tested, enabled or deployed: read the Status table in the file.

> **This index is not complete.** It was missing until 2026-12-12 and only lists the features that have a file under `docs/features/`. A feature that is absent here has not been documented yet, not proven missing. Add its file and link when you work on it.

## Accounts & Profiles

_No feature files yet._

## Products & Catalog

_No feature files yet._

## Cart & Checkout

- [Shipping fee](features/cart-checkout/shipping-fee.md): per-seller shipping, set by the seller on each product.
- [Order placement and its recovery](features/cart-checkout/order-placement-recovery.md): how `createOrders` takes stock and coupon uses, gives them back exactly once after a failure, a restart or a late write, and takes what was bought out of the cart exactly once, from the line the order named (every cart line carries a stable id, which the checkout sends back).

## Payments

- [Saved card management (mobile)](features/payments/saved-card-management.md): the Payment Methods screen: set a default card, delete a card, one action at a time, with every attempt (even a repeated refusal) ending in a visible state.

## Orders & Delivery

_No feature files yet._

## Cancellations & Refunds

_No feature files yet._

## Seller Tools

_No feature files yet._

## Reviews & Ratings

_No feature files yet._
