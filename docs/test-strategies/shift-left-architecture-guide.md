# Shift-left testing and software architecture: a guide for QA engineers

> **Written:** 2026-12-06, branch `feat/main-shift-left-testing-12052026` at `f6ebc44`.
> **Audience:** a QA engineer who writes automated tests and works with developers. The guide explains the ideas first, then points to TokoMart.
> **What is general and what is TokoMart:** sections 1 to 10 are general and use a shopping app (React web, Flutter mobile, Express and TypeScript backend, MongoDB) as the example. Section 11 is the only part that describes this repository. Repository facts change; the notes in section 11 were read from file names and a few files, and no repository test was run for this guide.
> **Code samples** are simplified sketches, not repository code. They were run once in a scratch file outside the repo: the pricing test and the out-of-stock test pass.
> **Related:** the layer assignments for real TokoMart scenarios are in [shift-left-review-checkout.md](shift-left-review-checkout.md), [shift-left-review-core-flows.md](shift-left-review-core-flows.md), [shift-left-review-mobile.md](shift-left-review-mobile.md) and [shift-left-review-refunds-cancellations.md](shift-left-review-refunds-cancellations.md). The master plan is [test-strategy.md](test-strategy.md).

**The short answer.** Architecture decides how early and how cheaply you can test a rule. Keep each business rule in plain code that does not touch the network, the database or the screen. Then you can test it in milliseconds, before the UI exists.

- Shift-left means finding problems earlier. It starts before coding: review requirements, name risks, write acceptance criteria.
- Layers (how code is organised) and test levels (how big a slice a test runs) are different ideas. They do not map one-to-one.
- Separation of concerns, dependency injection, clear interfaces and inward dependencies let you swap slow parts for fast ones in a test.
- Choose real dependencies, fakes, mocks and contract tests on purpose, and keep a few end-to-end and production checks.

**Layer codes** used in this guide match the shift-left reviews: **U** unit, **CMP** component or widget, **I** integration (real MongoDB, payment provider replaced), **C** contract, **API** running backend over HTTP, **E-WEB** Playwright browser, **E-MOB** Patrol.

## Contents

1. [What shift-left means](#1-what-shift-left-means-and-what-happens-before-coding)
2. [Terms](#2-terms)
3. [Layers and test levels](#3-architectural-layers-and-test-levels-are-different)
4. [Dependency direction](#4-which-way-do-dependencies-point)
5. [What each layer does, and which tests fit it](#5-what-each-layer-does-and-which-tests-fit-it)
6. [What makes code easy to test early](#6-what-makes-code-easy-to-test-early)
7. [Layered, Clean and hexagonal architecture](#7-layered-clean-and-hexagonal-architecture)
8. [Checkout walkthrough](#8-checkout-walkthrough-testing-before-the-ui-is-ready)
9. [Test doubles: real, fake, stub, mock, contract](#9-test-doubles-real-fake-stub-mock-and-contract)
10. [Where checks belong in the workflow](#10-where-checks-belong-in-the-workflow)
11. [In TokoMart](#11-in-tokomart)
12. [Checklist for a QA engineer](#12-checklist-for-a-qa-engineer)
13. [References](#13-references)

## 1. What shift-left means, and what happens before coding

Picture a project timeline that runs from left (ideas) to right (production). **Shift-left testing** moves quality work toward the left. A gap found in a requirements review costs one conversation. The same gap found in production costs an incident, a fix and a release.

Shift-left does not mean developers test and QA steps back. It means QA work starts at the first requirement, not at the first build.

Before anyone writes code:

1. **Review the requirement.** Read it for gaps. Ask what happens when stock is zero, a coupon has expired or the card is declined.
2. **Name the risks.** List what could hurt most: charging twice, overselling, wrong totals. Rank each by impact and likelihood. The ranking tells you where to test first.
3. **Write acceptance criteria.** Turn each rule into an example with exact numbers. For example: 2 items at 25.00 with a 10% coupon give a 5.00 discount.
4. **Ask how it will be tested.** Agree with the developer where each rule will live and which kind of test will prove it. This is where architecture enters.
5. **Write tests with the code.** Each example becomes an automated test, written just before or together with the code that makes it pass.

## 2. Terms

| Term | Meaning |
| --- | --- |
| Acceptance criteria | A rule written as a checkable example, with inputs and the expected result. |
| Risk | Something that could go wrong, ranked by how bad and how likely. |
| Layer | A group of code with one kind of job, such as screens or data access. |
| Test level | The size of the slice a test runs: one function, one screen, several parts or the whole system. |
| Dependency | Anything a piece of code needs to do its job: a database, a payment service, another module. |
| Dependency injection (DI) | Giving a piece of code its dependencies from outside, for example as constructor arguments, instead of creating them inside. |
| Interface or port | A small contract that says what a dependency can do, without saying how. |
| Adapter | Code that implements a port using a real tool, such as MongoDB or Stripe. |
| Stub | A stand-in that returns fixed answers, for example stock is always 1. |
| Fake | A simple but working stand-in, such as an in-memory repository. |
| Mock | A stand-in that records calls so a test can check that they happened. |
| Contract test | A test that checks both sides of a boundary keep the agreed request and response shape. |

## 3. Architectural layers and test levels are different

A **layer** is a place in the code. A **test level** is the size of the slice a test runs. They do not map one-to-one: one test can cross several layers, and one layer can be tested at several levels.

| Test level | What it runs | Layers it can touch |
| --- | --- | --- |
| Unit (U) | One function or class, with its dependencies replaced | Usually one layer, for example the pricing rules in the domain layer |
| Component (CMP) | One UI component or screen, with a fake API | Presentation only: a React component or a Flutter widget |
| Integration (I) | Your code together with one or more real dependencies | Application and infrastructure, for example a checkout use case with a real database |
| Contract (C) | The agreement at one boundary between two systems | The edge between presentation and API, or between infrastructure and a provider |
| API | The running backend, called over HTTP | Controllers down to the database |
| End-to-end (E-WEB, E-MOB) | The whole running system, driven through the UI | All layers, plus deployment and configuration |

Two cases show the mismatch. The domain layer is tested by unit tests, by integration tests and again by a few end-to-end journeys. A Patrol or Playwright test is a single test level that crosses every layer.

## 4. Which way do dependencies point?

Read each arrow as "depends on" (imports or calls). In a testable design, arrows point inward toward the business rules. The database and Stripe adapters depend on the ports, never the other way around. This is called **dependency inversion**.

```mermaid
flowchart LR
  subgraph Presentation
    web[React web app]
    mobile[Flutter mobile app]
    api[Express controllers]
  end
  subgraph Application
    usecase[Checkout use case]
    ports[/Repository and payment ports/]
  end
  subgraph Domain
    rules[Pricing and stock rules]
  end
  subgraph Infrastructure
    mongo[Mongo repository]
    stripe[Stripe adapter]
  end
  web -->|HTTP| api
  mobile -->|HTTP| api
  api -->|calls| usecase
  usecase -->|uses| rules
  usecase -->|depends on| ports
  mongo -.->|implements| ports
  stripe -.->|implements| ports
```

| Box | Job |
| --- | --- |
| Express controllers | Translate HTTP into a call and the result back into a status code. No business rules here. |
| Checkout use case | Runs the steps of one user goal in order: check, price, pay, save. |
| Pricing and stock rules | Plain functions with no imports from frameworks, so a unit test needs no setup. |
| Repository and payment ports | TypeScript interfaces owned by the inner code. A test passes a fake that fits the same interface. |
| Mongo repository | The only place that knows MongoDB queries. Test it with a real database. |
| Stripe adapter | The only place that knows Stripe. Test its edge with a contract test or a provider simulator. |

## 5. What each layer does, and which tests fit it

The tests column names the cheapest level that can catch the defect. A defect can show up in a higher level, but you want to find it as low as you can.

| Layer | Responsibilities and example defects | Appropriate tests |
| --- | --- | --- |
| **Presentation**: React, Flutter, HTTP controllers | Show data, collect input, check its format, call the API. Controllers read the request and choose the status code. Defects: a pay button that stays active during payment, a controller that returns 200 for a bad body, a negative quantity accepted by the form. | CMP with a fake API. U for a controller with a fake use case. C for the API shape. A few E-WEB or E-MOB journeys. |
| **Application**: use cases | Run one user goal in order: load the cart, apply the rules, charge, save, handle retries. Defects: order saved before payment succeeds, a retry that charges twice, no rollback when saving fails. | U with fakes for ports. I with a real database for transactions. |
| **Domain**: business rules | Stock check, discount, totals, rounding, allowed state changes. Defects: a discount applied twice, cent errors from decimal rounding, an expired coupon accepted, a cancelled order that becomes shipped. | Fast U with many example inputs, including edges: zero, one, equal to the limit, over the limit. |
| **Infrastructure**: data and providers | MongoDB queries, Stripe calls, email, files. Defects: a query that returns another buyer's orders, a missing unique index, a renamed provider field that breaks parsing, no timeout. | I against a real database. C for providers. Manual checks in the provider's test mode. |

## 6. What makes code easy to test early?

Four habits do most of the work. Each one lets a test use a small, fast slice of the system.

| Principle | What it means | Why it helps tests |
| --- | --- | --- |
| Separation of concerns | Each part has one job: rules, flow, data or screen. | A rule test needs no browser and no database. |
| Dependency injection | A part receives its dependencies instead of creating them. | A test passes in a fake or stub. |
| Clear interfaces | Parts talk through small typed contracts. | Fakes match the contract, and a contract change shows up as a type error. |
| Dependency direction | Inner code never imports outer code. | Domain tests run without a web framework or driver. |

Dependency injection is a technique, not a library. Plain constructor or function arguments are enough. A DI container is an optional tool.

### TypeScript: tightly coupled and testable

First, the tightly coupled version. The 10% rule is real business logic, but you cannot run it without Express, MongoDB and Stripe.

```ts
// Hard to test: rules, database and payment in one controller
import type { Request, Response } from 'express';
import Stripe from 'stripe';
import { Product } from '../models/Product.js';
import { Order } from '../models/Order.js';

const stripe = new Stripe(process.env.STRIPE_KEY!);

export async function checkout(req: Request, res: Response) {
  const product = await Product.findById(req.body.productId);
  if (!product || product.stock < req.body.qty) {
    return res.status(409).json({ error: 'Out of stock' });
  }
  let total = product.price * req.body.qty;
  if (req.body.coupon === 'SAVE10') total = total * 0.9;
  await stripe.paymentIntents.create({ amount: Math.round(total * 100), currency: 'usd' });
  const order = await Order.create({ productId: product._id, total });
  res.status(201).json(order);
}
```

Now the same behavior in small pieces. The domain code has no imports.

```ts
// Domain: pure rules with whole minor units (cents)
export interface PriceInput {
  unitPriceMinor: number;
  qty: number;
  couponPercent: number;
  shippingMinor: number;
}

export function hasStock(available: number, wanted: number): boolean {
  return Number.isInteger(wanted) && wanted > 0 && wanted <= available;
}

export function priceOrder(i: PriceInput) {
  const subtotal = i.unitPriceMinor * i.qty;
  const discount = Math.round((subtotal * i.couponPercent) / 100);
  return { subtotal, discount, total: subtotal - discount + i.shippingMinor };
}
```

```ts
// Application: the use case depends on interfaces it owns
export interface ProductRepo {
  find(id: string): Promise<{ id: string; priceMinor: number; stock: number } | null>;
}
export interface Payments {
  authorize(amountMinor: number, idempotencyKey: string): Promise<{ id: string }>;
}
export interface OrderRepo {
  create(o: { productId: string; totalMinor: number; paymentId: string }): Promise<{ id: string }>;
}

export class CheckoutUseCase {
  constructor(
    private products: ProductRepo,
    private payments: Payments,
    private orders: OrderRepo,
  ) {}

  async run(cmd: { productId: string; qty: number; couponPercent: number; key: string }) {
    const product = await this.products.find(cmd.productId);
    if (!product) return { ok: false as const, reason: 'not_found' as const };
    if (!hasStock(product.stock, cmd.qty)) return { ok: false as const, reason: 'out_of_stock' as const };

    const price = priceOrder({
      unitPriceMinor: product.priceMinor,
      qty: cmd.qty,
      couponPercent: cmd.couponPercent,
      shippingMinor: 999,
    });
    const payment = await this.payments.authorize(price.total, cmd.key);
    const order = await this.orders.create({
      productId: product.id,
      totalMinor: price.total,
      paymentId: payment.id,
    });
    return { ok: true as const, orderId: order.id };
  }
}
```

```ts
// Tests: no database, no network, no browser
import { it, expect } from 'vitest';

it('applies a 10% coupon: 2 x 25.00 - 5.00 + 9.99 = 54.99', () => {
  const { total } = priceOrder({ unitPriceMinor: 2500, qty: 2, couponPercent: 10, shippingMinor: 999 });
  expect(total).toBe(5499);
});

it('does not charge when stock is too low', async () => {
  let charges = 0;
  const useCase = new CheckoutUseCase(
    { find: async () => ({ id: 'p1', priceMinor: 2500, stock: 1 }) },
    { authorize: async () => { charges++; return { id: 'pi_1' }; } },
    { create: async () => ({ id: 'o1' }) },
  );
  const result = await useCase.run({ productId: 'p1', qty: 2, couponPercent: 0, key: 'k1' });
  expect(result).toEqual({ ok: false, reason: 'out_of_stock' });
  expect(charges).toBe(0);
});
```

## 7. Layered, Clean and hexagonal architecture

All three separate concerns. They differ in how strictly they control the direction of dependencies. See [Clean Architecture](https://blog.cleancoder.com/uncle-bob/2012/08/13/the-clean-architecture.html) and [Hexagonal architecture](https://alistair.cockburn.us/hexagonal-architecture/).

| Style | Core idea and dependency rule | Extra structure pays off when |
| --- | --- | --- |
| Layered | Code is stacked: presentation, then application, then data. Each layer calls the one below it. The business rules often end up depending on the database layer. | The app is small or mostly create-read-update-delete, and the rules are simple. Watch for rules leaking into controllers and models. |
| Clean Architecture | Concentric circles: entities, use cases, adapters, frameworks. Source code dependencies point only inward. | The app has many business rules, several entry points (web, mobile, scheduled jobs) or a long life. |
| Hexagonal (ports and adapters) | The core defines ports. Adapters for HTTP, Mongo and Stripe plug in at the edge and depend on the core. | The app talks to many outside systems that you want to swap or fake, such as payments and email. |

Clean and hexagonal architecture share one key idea: infrastructure depends on the core. They differ mostly in vocabulary and in how many named circles they prescribe.

**Which parts are rules, and which are choices?**

| General principle: always apply | Optional design choice: apply when it pays off |
| --- | --- |
| Keep business rules out of controllers and database models. | A separate folder and package per layer. |
| Depend on small interfaces at boundaries to slow or external systems. | Use case classes instead of plain functions. |
| Point source dependencies inward. | A DI container such as InversifyJS or NestJS. |
| Make the rules runnable without a server. | Separate domain classes plus mapping code from database documents. |

> **A practical starting point.** This is a recommendation, not a rule. Start with pure functions for rules and small interfaces for outside services. Add more structure when a real pain appears, for example a second payment provider or a second entry point such as a scheduled job. Each extra layer costs files and mapping code.

## 8. Checkout walkthrough: testing before the UI is ready

The scenario: a buyer pays for two items. The system checks stock, applies a coupon, authorizes payment and creates the order. Every rule has a home in one layer, and every home has a test that needs no UI.

```mermaid
flowchart LR
  subgraph Presentation
    form[Check the form]
    show[Show the result]
  end
  subgraph Application
    start[Start checkout]
  end
  subgraph Domain
    stock[Check stock]
    price[Price the order]
  end
  subgraph Infrastructure
    pay[Authorize payment]
    save[Save the order]
  end
  form --> start --> stock --> price --> pay --> save --> show
```

| Rule | Layer | How to test it before the UI exists |
| --- | --- | --- |
| Show a clear message when the quantity is empty or below 1. | Presentation | CMP with a fake API. This is a hint for the buyer, not the guard. |
| Reject a request body with the wrong shape, with status 400. | Presentation: controller | U or API with a fake use case. |
| Quantity must not exceed available stock. | Domain | U of `hasStock` with 0, equal to stock and over stock. |
| Discount is a percent of the subtotal, rounded once. | Domain | U with exact numbers, as in the worked example below. |
| Never charge when stock is short. Reuse the same key on a retry. | Application | U with fake ports: assert zero charges, then one order after a retry. |
| Two buyers want the last item: exactly one succeeds. | Application and infrastructure | I on a real database, with two requests at once. |
| Saved totals match the charged amount. A buyer sees only their own orders. | Infrastructure | I against a real database. |
| The payment response has the fields we read. | Infrastructure edge | C, or a provider simulator. |

**Worked example (illustrative rules).** 2 items at 25.00 gives a subtotal of 50.00. A 10% coupon gives a discount of 5.00. Add 9.99 shipping: 50.00 - 5.00 + 9.99 = 54.99, which is 5499 in minor units. These rules are simplified; section 11 notes what the real TokoMart pricing adds.

## 9. Test doubles: real, fake, stub, mock and contract

Use the lightest option that still proves the behavior you care about. See [Mocks Aren't Stubs](https://martinfowler.com/articles/mocksArentStubs.html).

| Technique | Use it when | Main risk |
| --- | --- | --- |
| Real dependency | The behavior lives in the dependency: queries, transactions, unique indexes. | Slower. Needs setup, for example a replica set for transactions. |
| Fake | You need a working stand-in for many tests of use-case logic. | It can drift away from the real thing. Keep it honest with an integration or contract test. |
| Stub | You need canned answers to set up a scenario, for example stock is 1. | It hides the edge cases you did not think of. |
| Mock | The call itself is the result: charge once, never when out of stock. | It tests wiring, breaks on refactors and passes while the real API changes. |
| Contract test | Two systems meet at a boundary, such as web to API or API to provider. | It checks shapes, not business rules. Needs upkeep on both sides. See [Pact](https://docs.pact.io/). |

> **The risks of leaning too hard on mocks.**
>
> - A mock answers what you expect, not what the real service does. Example: a manual-capture payment first reports `requires_capture`. A mock that always says `succeeded` never exercises that state, and the test stays green while production fails.
> - Mocked tests check how code calls its dependencies, so a harmless refactor breaks them.
> - Mocks hide integration faults: a wrong field name, a missing index, a transaction that behaves differently.
> - A good rule of thumb: replace systems you do not own, such as Stripe. Use a real database for repository tests. Prefer a fake over a mock when the dependency holds state.

## 10. Where checks belong in the workflow

Run the fastest checks most often, and the slowest checks least often. Each stage catches what the earlier stages cannot.

| Stage | Checks | Why here |
| --- | --- | --- |
| Requirements review | Questions on gaps, risk list, acceptance criteria, testability agreement | Cheapest place to fix a problem: no code exists yet. |
| Local development | U and CMP tests, type-check, lint | Feedback in seconds, while the code is fresh. |
| Pull request | The fast checks again, plus I and C tests, and a review of the tests themselves | Stops a bad change before it reaches the shared branch. |
| CI on the main branch | Full suites, builds, API tests, a small set of E-WEB and E-MOB smoke tests | Proves the merged code still works as a whole. |
| Later validation | Staging end-to-end runs, production monitoring and alerts, gradual rollout | Only a real environment shows real configuration, data and traffic. |

Shift-left lowers the number of bugs that reach the later stages. It cannot prove that the parts work together in a real environment. These gaps remain:

- **Configuration:** wrong environment variables, secrets or URLs.
- **Version drift:** the web app and the API deployed at different versions.
- **Real providers:** behavior that a fake or contract did not capture.
- **Real browsers and devices:** rendering, permissions, keyboards.
- **Real data and load:** volumes, odd records, slow queries.
- **User behavior** that nobody predicted.

## 11. In TokoMart

Read on 2026-12-06 from file names and a few files; nothing here was run. Recheck before quoting.

| Topic | What the repository shows |
| --- | --- |
| Backend layout | `backend/src` has `routes`, `controllers`, `services` and `models` folders. Whether the services use explicit ports and adapters was not checked. |
| Unit and integration tests | `backend/src/services/__tests__` holds unit tests (for example `checkoutPricing.test.ts`) next to `*.integration.test.ts` files. |
| Pricing rules | `backend/src/services/checkoutPricing.ts` keeps rounding in one function, `toMinorUnits`, and defines `TAX_RATE` (0.08) and `STANDARD_SHIPPING_FEE` (9.99). The worked example in section 8 leaves tax and the shipping rules out. |
| Payment fake | `backend/src/services/__tests__/fixtures/paymentProvider.ts` is a stateful payment simulator. Its test payments start in the `requires_capture` state, which is the case the mock warning in section 9 describes. |
| Database for integration tests | Integration tests run only against a database whose name ends in `_test` on a replica set (see `AGENTS.md`). Stripe is mocked in tests and used in test mode only for manual checks. |
| Scenario layers | Which TokoMart scenario belongs at which level is decided in the four shift-left reviews linked at the top and applied in `test-strategy.md`. |

## 12. Checklist for a QA engineer

- [ ] Review each requirement and list questions for empty, zero, maximum, expired and failure cases.
- [ ] Rank the risks (money, stock, security, data loss) and decide which ones get the most tests.
- [ ] Turn each rule into an example with exact inputs and an expected result.
- [ ] Ask the developer which layer each rule lives in and which test level proves it.
- [ ] Give each rule one main test at the lowest useful level, and remove duplicates higher up.
- [ ] Check that the backend enforces every rule. Treat checks in the UI as hints.
- [ ] Ask that every outside service sits behind an interface, so tests can replace it.
- [ ] In a pull request, break the rule on purpose and confirm that a test fails.
- [ ] For each fake, find the integration or contract test that keeps it honest.
- [ ] Check that money tests use whole minor units and that rounding happens in one place.
- [ ] Test retries and races: the same request twice, and two buyers for the last item.
- [ ] Keep end-to-end tests for the few journeys that cross every layer, such as sign-in, checkout and refund.
- [ ] Agree what runs locally, in the pull request, in CI and after release, and keep the pull request checks fast enough that people run them.
- [ ] Choose production signals and an owner, for example payment failure rate and order creation errors.

## 13. References

- Martin Fowler, [The Practical Test Pyramid](https://martinfowler.com/articles/practical-test-pyramid.html).
- Alistair Cockburn, [Hexagonal architecture](https://alistair.cockburn.us/hexagonal-architecture/).
- Robert C. Martin, [The Clean Architecture](https://blog.cleancoder.com/uncle-bob/2012/08/13/the-clean-architecture.html).
- Martin Fowler, [Mocks Aren't Stubs](https://martinfowler.com/articles/mocksArentStubs.html).
- Pact, [consumer-driven contract testing](https://docs.pact.io/).
