import { afterAll, afterEach, beforeAll, beforeEach, describe, expect, it, vi } from 'vitest';
import mongoose from 'mongoose';
import Product from '../../models/Product.js';
import Order from '../../models/Order.js';
import Coupon from '../../models/Coupon.js';
import Cart from '../../models/Cart.js';
import '../../models/User.js'; // getUserOrders populates the seller, so the model must be registered
import OrderPlacement from '../../models/OrderPlacement.js';
import { cancelOrderAsBuyer, createOrders, getUserOrders } from '../orderService.js';
import { cancelPendingOrder } from '../orderCancellation.js';
import { scanAcceptanceDeadlines } from '../acceptanceScanner.js';
import { PLACEMENT_STALE_MS, armCart, finishPlacement, recoverOrderPlacements, rollbackPlacement } from '../orderPlacement.js';
import { getCart, syncCart } from '../../controllers/cartController.js';
import { connectIntegrationDb } from './integrationDb.js';

// Stripe is never reached by these cash-on-delivery checkouts; the mock makes sure a mistake cannot call it.
vi.mock('../stripeService.js', async () => {
  const actual = await vi.importActual<typeof import('../stripeService.js')>('../stripeService.js');
  return { ...actual, retrievePaymentIntent: vi.fn(), cancelPaymentIntent: vi.fn() };
});

const buyer = new mongoose.Types.ObjectId();
const seller = new mongoose.Types.ObjectId();
const otherSeller = new mongoose.Types.ObjectId();
const address = { street: '1 Main', city: 'Town', state: 'ST', zipCode: '12345', country: 'PH' };
const cod = { type: 'cash-on-delivery' };

async function makeProduct(overrides: Record<string, unknown> = {}) {
  return Product.create({
    name: 'Item', description: 'd', category: 'Books', price: 20, stock: 8, soldCount: 2, image: 'i.png', sellerId: seller,
    ...overrides,
  });
}

function place(items: Array<{ productId: string; variantId?: string; quantity: number; cartLineId?: string }>, extra: Record<string, unknown> = {}, userId = buyer.toString()) {
  return createOrders({ userId, items, shippingAddress: address, paymentMethod: cod, ...extra });
}

async function makeVariantProduct(variantStock = 3, overrides: Record<string, unknown> = {}) {
  const product = await Product.create({
    name: 'Shirt', description: 'd', category: 'Clothing', price: 0, stock: 0, soldCount: 0, image: 'i.png', sellerId: seller,
    variantAttributes: [{ name: 'Size', values: ['M'] }],
    variants: [{ attributes: { Size: 'M' }, price: 12, stock: variantStock }],
    ...overrides,
  });
  return { product, variantId: String((product.variants as unknown as Array<{ _id: mongoose.Types.ObjectId }>)[0]._id) };
}

/** Everything a failed or interrupted placement must leave exactly as it was. */
async function snapshot(productIds: mongoose.Types.ObjectId[]) {
  const products = await Product.find({ _id: { $in: productIds } }).sort({ _id: 1 }).select('+reservationKeys').lean();
  return {
    orders: await Order.countDocuments(),
    products: products.map(p => ({ id: String(p._id), stock: p.stock, soldCount: p.soldCount, variants: (p.variants ?? []).map(v => v.stock), markers: p.reservationKeys ?? [] })),
    coupons: (await Coupon.find().sort({ code: 1 }).select('+reservationKeys').lean()).map(c => ({ code: c.code, usedCount: c.usedCount, markers: c.reservationKeys ?? [] })),
  };
}

/** A moment after which a placement that has not shown a heartbeat counts as dead. */
const afterStale = () => new Date(Date.now() + PLACEMENT_STALE_MS + 60_000);

/** A promise that never settles: the request "dies" here, without running any of its error handling. */
const dies = () => new Promise<never>(() => {});

/** Records that a call happened, then dies. Waiting for it means the request has done everything before that call. */
function diesWhenCalled() {
  const state = { reached: false };
  return { state, call: (() => { state.reached = true; return dies(); }) as never, reachedWait: () => vi.waitFor(() => expect(state.reached).toBe(true)) };
}


/** Calls a cart controller the way the router does, and returns what a client would receive over the wire. */
function callCart(handler: typeof getCart | typeof syncCart, userId: mongoose.Types.ObjectId, body?: unknown) {
  return new Promise<{ status: number; body: any }>((resolve, reject) => {
    const res = {
      statusCode: 200,
      status(code: number) { this.statusCode = code; return this; },
      json(payload: unknown) { resolve({ status: this.statusCode, body: JSON.parse(JSON.stringify(payload)) }); return this; },
    };
    (handler as (req: unknown, res: unknown) => Promise<unknown>)({ user: { id: userId.toString() }, body }, res).catch(reject);
  });
}

type ClientLine = { productId: string; variantId?: string; price: number; quantity: number; isSelected: boolean; cartLineId?: string };

/** The cart as the web and mobile apps hold it: what GET /api/cart returned, in the shape PUT /api/cart takes back. */
async function clientCart(userId: mongoose.Types.ObjectId): Promise<ClientLine[]> {
  const { body } = await callCart(getCart, userId);
  return body.sellers.flatMap((group: any) => group.items.map((i: any) => ({
    productId: String(i.product._id), variantId: i.variantId, price: i.price, quantity: i.quantity, isSelected: i.isSelected, cartLineId: i.cartLineId,
  })));
}

/** What the apps do on every change: replace the whole server cart with their own copy. */
async function clientSync(userId: mongoose.Types.ObjectId, items: ClientLine[]) {
  const { status } = await callCart(syncCart, userId, { items });
  expect(status).toBe(200);
}

describe('order placement: no double restore, and a durable way back (replica set, Stripe mocked)', () => {
  beforeAll(async () => {
    await connectIntegrationDb();
    await Promise.all([Product.init(), Order.init(), Coupon.init(), Cart.init(), OrderPlacement.init()]);
  });

  const clear = () => Promise.all([Product.deleteMany({}), Order.deleteMany({}), Coupon.deleteMany({}), Cart.deleteMany({}), OrderPlacement.deleteMany({})]);
  beforeEach(clear);

  afterEach(async () => {
    vi.restoreAllMocks();
    await clear();
  });

  afterAll(async () => {
    await mongoose.disconnect();
  });

  describe('an earlier seller\'s order cannot be acted on while a later seller\'s order is still being created', () => {
    it('hides the draft from the buyer and the seller, refuses every cancel, and so restores the stock exactly once', async () => {
      const a = await makeProduct();
      const b = await makeProduct({ sellerId: otherSeller });
      const before = await snapshot([a._id, b._id]);

      const realCreate = Order.create.bind(Order) as (...args: unknown[]) => Promise<unknown>;
      let calls = 0;
      const seen: { listed?: number; buyerCancel?: unknown; sellerCancel?: unknown; scanCancelled?: number } = {};
      vi.spyOn(Order, 'create').mockImplementation(((...args: unknown[]) => {
        calls += 1;
        if (calls === 1) return realCreate(...args);
        // The interleaving: the first seller's order exists, and the second seller's order is about to fail.
        return (async () => {
          seen.listed = (await getUserOrders(buyer.toString())).length;
          const [first] = await Order.find({ userId: buyer }).lean();
          seen.buyerCancel = await cancelOrderAsBuyer(first._id.toString(), buyer.toString()).then(() => 'cancelled', (err: { statusCode?: number }) => err.statusCode);
          seen.sellerCancel = await cancelPendingOrder(first._id, 'seller_cancelled', new Date(), { actor: { role: 'seller', id: seller.toString() } });
          seen.scanCancelled = (await scanAcceptanceDeadlines(new Date(Date.now() + 48 * 60 * 60 * 1000))).cancelled;
          throw new Error('second order failed');
        })();
      }) as never);

      await expect(place([
        { productId: a._id.toString(), quantity: 2 },
        { productId: b._id.toString(), quantity: 3 },
      ])).rejects.toThrow('second order failed');

      expect(seen).toEqual({ listed: 0, buyerCancel: 404, sellerCancel: null, scanCancelled: 0 });
      expect(await snapshot([a._id, b._id])).toEqual(before);
      expect((await OrderPlacement.findOne().lean())!.status).toBe('rolled_back');
    });

    it('shows the orders to the buyer, as pending, once every seller\'s order exists', async () => {
      const a = await makeProduct();
      const b = await makeProduct({ sellerId: otherSeller });

      const created = await place([
        { productId: a._id.toString(), quantity: 2 },
        { productId: b._id.toString(), quantity: 3 },
      ]);

      expect(created.map(order => order.status)).toEqual(['pending', 'pending']);
      const listed = await getUserOrders(buyer.toString());
      expect(listed).toHaveLength(2);
      expect(listed.every(order => order.status === 'pending')).toBe(true);
      const after = await snapshot([a._id, b._id]);
      expect(after.products.map(p => [p.stock, p.soldCount])).toEqual(expect.arrayContaining([[6, 4], [5, 5]]));
      expect(after.products.every(p => p.markers.length === 0)).toBe(true);
      expect((await OrderPlacement.findOne().lean())!.status).toBe('placed');
    });

    it('never rolls back a placement that has committed, and never deletes a published order', async () => {
      const a = await makeProduct();
      await place([{ productId: a._id.toString(), quantity: 2 }]);
      const placement = (await OrderPlacement.findOne().lean())!;
      const before = await snapshot([a._id]);

      expect(await rollbackPlacement(placement._id)).toBe('committed');

      expect(await snapshot([a._id])).toEqual(before);
      expect(await Order.countDocuments({ status: 'pending' })).toBe(1);
    });
  });

  describe('a clean-up that fails is retried, and what was already given back is not given back twice', () => {
    it('keeps going past the failing step, keeps the original error, and finishes on the next sweep', async () => {
      const a = await makeProduct();
      const b = await makeProduct({ sellerId: otherSeller });
      await Coupon.create({ code: 'SAVE10', sellerId: seller, discountType: 'percentage', discountValue: 10, usageLimit: 5, usedCount: 1, isActive: true });
      const before = await snapshot([a._id, b._id]);

      const realCreate = Order.create.bind(Order) as (...args: unknown[]) => Promise<unknown>;
      let creates = 0;
      vi.spyOn(Order, 'create').mockImplementation(((...args: unknown[]) => {
        creates += 1;
        return creates === 2 ? Promise.reject(new Error('second order failed')) : realCreate(...args);
      }) as never);
      // Giving back the second product's stock fails once, as if the database dropped the connection.
      const realUpdateOne = Product.updateOne.bind(Product) as (...args: unknown[]) => unknown;
      let failed = false;
      vi.spyOn(Product, 'updateOne').mockImplementation(((filter: { _id?: mongoose.Types.ObjectId }, ...rest: unknown[]) => {
        if (!failed && filter?._id?.equals(b._id)) {
          failed = true;
          return Promise.reject(new Error('connection lost'));
        }
        return realUpdateOne(filter, ...rest);
      }) as never);

      await expect(place(
        [{ productId: a._id.toString(), quantity: 2 }, { productId: b._id.toString(), quantity: 3 }],
        { couponCodes: { [seller.toString()]: 'SAVE10' } },
      )).rejects.toThrow('second order failed');

      // The step that failed did not stop the others: the first product and the coupon are already back.
      const partial = await snapshot([a._id, b._id]);
      const stockOf = (id: mongoose.Types.ObjectId) => partial.products.find(p => p.id === String(id))!;
      expect(stockOf(a._id)).toMatchObject({ stock: 8, soldCount: 2, markers: [] });
      expect(partial.coupons[0]).toMatchObject({ usedCount: 1, markers: [] });
      expect(stockOf(b._id)).toMatchObject({ stock: 5, soldCount: 5 });
      expect(stockOf(b._id).markers).toHaveLength(1);
      expect(partial.orders).toBe(0);
      const row = (await OrderPlacement.findOne().lean())!;
      expect(row).toMatchObject({ status: 'rolling_back', attempts: 1 });
      expect(row.lastError!.message).toBe('connection lost');

      // Before the row is stale the sweep leaves it alone: a retry too soon could run next to a live clean-up.
      expect(await recoverOrderPlacements()).toEqual({ rolledBack: 0, finished: 0, lateWrites: 0, failed: 0 });

      expect(await recoverOrderPlacements(afterStale())).toEqual({ rolledBack: 1, finished: 0, lateWrites: 0, failed: 0 });
      expect(await snapshot([a._id, b._id])).toEqual(before);
      expect((await OrderPlacement.findOne().lean())!.status).toBe('rolled_back');

      // Asking again changes nothing: every reservation is given back once, however often it is tried.
      expect(await recoverOrderPlacements(afterStale())).toEqual({ rolledBack: 0, finished: 0, lateWrites: 0, failed: 0 });
      expect(await snapshot([a._id, b._id])).toEqual(before);
    });

    it('hands a placement that keeps failing to support instead of retrying it forever', async () => {
      const a = await makeProduct();
      vi.spyOn(Order, 'create').mockRejectedValue(new Error('order failed') as never);
      vi.spyOn(Product, 'updateOne').mockRejectedValue(new Error('still down') as never);
      vi.spyOn(console, 'error').mockImplementation(() => {});

      await expect(place([{ productId: a._id.toString(), quantity: 2 }])).rejects.toThrow('order failed');
      for (let sweep = 0; sweep < 10; sweep += 1) await recoverOrderPlacements(new Date(Date.now() + (sweep + 1) * 10 * PLACEMENT_STALE_MS));

      expect((await OrderPlacement.findOne().lean())!.status).toBe('needs_support');
      expect(await recoverOrderPlacements(new Date(Date.now() + 1000 * PLACEMENT_STALE_MS))).toEqual({ rolledBack: 0, finished: 0, lateWrites: 0, failed: 0 });
    });
  });

  describe('a process that dies in the middle is recovered after a restart', () => {
    it('undoes a request that died between taking the stock and creating the first order, leaving other buyers\' orders alone', async () => {
      const a = await makeProduct();
      const b = await makeProduct({ sellerId: otherSeller });
      await Coupon.create({ code: 'SAVE10', sellerId: seller, discountType: 'percentage', discountValue: 10, usageLimit: 5, usedCount: 1, isActive: true });
      // Another buyer's order, placed completely before the crash.
      const otherBuyer = new mongoose.Types.ObjectId().toString();
      await place([{ productId: a._id.toString(), quantity: 1 }], {}, otherBuyer);
      const before = await snapshot([a._id, b._id]);
      expect(before.orders).toBe(1);

      const crash = diesWhenCalled();
      vi.spyOn(Order, 'create').mockImplementationOnce(crash.call);
      void place(
        [{ productId: a._id.toString(), quantity: 2 }, { productId: b._id.toString(), quantity: 3 }],
        { couponCodes: { [seller.toString()]: 'SAVE10' } },
      ).catch(() => {});
      await crash.reachedWait();
      // The process is "dead" now: the stock (8 - 1 - 2) and the coupon use are held, and no order exists for them.
      expect((await Product.findById(a._id).lean())!.stock).toBe(5);
      expect((await Coupon.findOne({ code: 'SAVE10' }).lean())!.usedCount).toBe(2);

      expect(await recoverOrderPlacements()).toEqual({ rolledBack: 0, finished: 0, lateWrites: 0, failed: 0 }); // a live request is not touched
      expect(await recoverOrderPlacements(afterStale())).toEqual({ rolledBack: 1, finished: 0, lateWrites: 0, failed: 0 });

      expect(await snapshot([a._id, b._id])).toEqual(before);
      const kept = await Order.findOne({ userId: otherBuyer }).lean();
      expect(kept).toMatchObject({ status: 'pending', items: [expect.objectContaining({ quantity: 1 })] });
    });

    it('gives back only what was really taken when the process died between two stock updates', async () => {
      const a = await makeProduct();
      const b = await makeProduct();
      const before = await snapshot([a._id, b._id]);

      const crash = diesWhenCalled();
      const realFindOneAndUpdate = Product.findOneAndUpdate.bind(Product) as (...args: unknown[]) => unknown;
      vi.spyOn(Product, 'findOneAndUpdate').mockImplementation(((filter: { _id?: mongoose.Types.ObjectId }, ...rest: unknown[]) => (
        filter?._id?.equals(b._id) ? (crash.call as () => Promise<never>)() : realFindOneAndUpdate(filter, ...rest)
      )) as never);
      void place([{ productId: a._id.toString(), quantity: 2 }, { productId: b._id.toString(), quantity: 3 }]).catch(() => {});
      await crash.reachedWait();
      await vi.waitFor(async () => {
        expect((await Product.findById(a._id).lean())!.stock).toBe(6); // the first update landed, the second never did
      });

      expect(await recoverOrderPlacements(afterStale())).toEqual({ rolledBack: 1, finished: 0, lateWrites: 0, failed: 0 });

      // The second product was never touched, so it must not receive stock it never lost.
      expect(await snapshot([a._id, b._id])).toEqual(before);
    });

    it('publishes the orders of a request that died after the decision point, and does not undo them', async () => {
      const a = await makeProduct();
      const b = await makeProduct({ sellerId: otherSeller });

      const crash = diesWhenCalled();
      vi.spyOn(Order, 'updateMany').mockImplementationOnce(crash.call);
      void place([{ productId: a._id.toString(), quantity: 2 }, { productId: b._id.toString(), quantity: 3 }]).catch(() => {});
      await crash.reachedWait();
      expect((await OrderPlacement.findOne().lean())!.status).toBe('committed');
      expect(await Order.countDocuments({ status: 'awaiting_payment' })).toBe(2);
      expect(await getUserOrders(buyer.toString())).toHaveLength(0);

      expect(await recoverOrderPlacements(afterStale())).toEqual({ rolledBack: 0, finished: 1, lateWrites: 0, failed: 0 });

      expect(await Order.countDocuments({ status: 'pending' })).toBe(2);
      expect(await getUserOrders(buyer.toString())).toHaveLength(2);
      const after = await snapshot([a._id, b._id]);
      expect(after.products.map(p => [p.stock, p.soldCount])).toEqual(expect.arrayContaining([[6, 4], [5, 5]]));
      expect(after.products.every(p => p.markers.length === 0)).toBe(true);
      expect((await OrderPlacement.findOne().lean())!.status).toBe('placed');
      expect(await recoverOrderPlacements(afterStale())).toEqual({ rolledBack: 0, finished: 0, lateWrites: 0, failed: 0 });
    });

    it('restores once when two sweeps (two servers) run at the same time', async () => {
      const a = await makeProduct();
      await Coupon.create({ code: 'SAVE10', sellerId: seller, discountType: 'percentage', discountValue: 10, usageLimit: 5, usedCount: 1, isActive: true });
      const before = await snapshot([a._id]);
      const crash = diesWhenCalled();
      vi.spyOn(Order, 'create').mockImplementationOnce(crash.call);
      void place([{ productId: a._id.toString(), quantity: 2 }], { couponCodes: { [seller.toString()]: 'SAVE10' } }).catch(() => {});
      await crash.reachedWait();

      const results = await Promise.all([recoverOrderPlacements(afterStale()), recoverOrderPlacements(afterStale())]);

      expect(results.reduce((sum, r) => sum + r.rolledBack, 0)).toBe(1);
      expect(await snapshot([a._id])).toEqual(before);
    });
  });

  describe('a request that was taken over cannot finish its order', () => {
    it('fails with 503, leaves no draft behind, and does not give anything back a second time', async () => {
      const a = await makeProduct();
      const before = await snapshot([a._id]);

      const realCreate = Order.create.bind(Order) as (...args: unknown[]) => Promise<unknown>;
      vi.spyOn(Order, 'create').mockImplementationOnce(((...args: unknown[]) => (async () => {
        // The request stalls here, long enough for the sweep to take its placement over and undo it.
        expect(await recoverOrderPlacements(afterStale())).toEqual({ rolledBack: 1, finished: 0, lateWrites: 0, failed: 0 });
        return realCreate(...args);
      })()) as never);

      await expect(place([{ productId: a._id.toString(), quantity: 2 }])).rejects.toMatchObject({
        statusCode: 503,
        code: 'order_placement_interrupted',
      });

      expect(await snapshot([a._id])).toEqual(before);
    });
  });

  describe('variants, refused orders and racing buyers keep the same guarantees', () => {
    it('takes the stock of a variant line, and gives it back when a later seller\'s order fails', async () => {
      const { product, variantId } = await makeVariantProduct(3);
      const other = await makeProduct({ sellerId: otherSeller });
      const before = await snapshot([product._id, other._id]);

      const realCreate = Order.create.bind(Order) as (...args: unknown[]) => Promise<unknown>;
      let creates = 0;
      vi.spyOn(Order, 'create').mockImplementation(((...args: unknown[]) => {
        creates += 1;
        return creates === 2 ? Promise.reject(new Error('second order failed')) : realCreate(...args);
      }) as never);

      await expect(place([
        { productId: product._id.toString(), variantId, quantity: 2 },
        { productId: other._id.toString(), quantity: 1 },
      ])).rejects.toThrow('second order failed');

      const after = await snapshot([product._id, other._id]);
      expect(after).toEqual(before);
      expect(after.products.find(p => p.id === String(product._id))!.variants).toEqual([3]);
    });

    it('places a variant order, leaves the variant stock reduced and no marker behind', async () => {
      const { product, variantId } = await makeVariantProduct(3);

      const [order] = await place([{ productId: product._id.toString(), variantId, quantity: 2 }]);

      expect(order.status).toBe('pending');
      const after = await snapshot([product._id]);
      expect(after.products[0]).toMatchObject({ variants: [1], soldCount: 2, markers: [] });
    });

    it('answers 400 for a variant with too little stock and leaves everything as it was', async () => {
      const { product, variantId } = await makeVariantProduct(1);
      const before = await snapshot([product._id]);

      await expect(place([{ productId: product._id.toString(), variantId, quantity: 2 }])).rejects.toMatchObject({
        statusCode: 400,
        message: 'Insufficient stock for variant of: Shirt',
      });

      expect(await snapshot([product._id])).toEqual(before);
    });

    it('gives back stock and coupon use when the address is refused after the stock was taken', async () => {
      const a = await makeProduct();
      await Coupon.create({ code: 'SAVE10', sellerId: seller, discountType: 'percentage', discountValue: 10, usageLimit: 5, usedCount: 1, isActive: true });
      const before = await snapshot([a._id]);

      await expect(createOrders({
        userId: buyer.toString(),
        items: [{ productId: a._id.toString(), quantity: 2 }],
        shippingAddress: {},
        paymentMethod: cod,
        couponCodes: { [seller.toString()]: 'SAVE10' },
      })).rejects.toMatchObject({ name: 'ValidationError' });

      expect(await snapshot([a._id])).toEqual(before);
    });

    it('lets exactly as many racing buyers through as there is stock, and undoes the rest', async () => {
      const a = await makeProduct({ stock: 2, soldCount: 0 });

      const results = await Promise.allSettled(Array.from({ length: 6 }, () => place(
        [{ productId: a._id.toString(), quantity: 1 }], {}, new mongoose.Types.ObjectId().toString(),
      )));

      expect(results.filter(r => r.status === 'fulfilled')).toHaveLength(2);
      for (const r of results.filter((r): r is PromiseRejectedResult => r.status === 'rejected')) {
        expect(r.reason).toMatchObject({ statusCode: 400, message: 'Insufficient stock for: Item' });
      }
      expect((await snapshot([a._id])).products[0]).toMatchObject({ stock: 0, soldCount: 2, markers: [] });
      expect(await Order.countDocuments({ status: 'pending' })).toBe(2);
      expect(await Order.countDocuments({ status: 'awaiting_payment' })).toBe(0);
      expect(await OrderPlacement.countDocuments({ status: 'placed' })).toBe(2);
      expect(await OrderPlacement.countDocuments({ status: 'rolled_back' })).toBe(4);
    });
  });

  describe('a reservation written after the takeover is still found and given back', () => {
    // The request stalls after its heartbeat check, the sweep takes its placement over and marks it rolled_back, then
    // the request wakes up, writes its stock, coupon and draft order, and dies before it notices.
    async function lateWritesThenDeath(a: { _id: mongoose.Types.ObjectId }) {
      let release!: () => void;
      const stall = new Promise<void>(resolve => { release = resolve; });
      const stalled = { value: false };
      const realFindOneAndUpdate = Product.findOneAndUpdate.bind(Product) as (...args: unknown[]) => unknown;
      vi.spyOn(Product, 'findOneAndUpdate').mockImplementationOnce(((...args: unknown[]) => (async () => {
        stalled.value = true;
        await stall;
        return realFindOneAndUpdate(...args);
      })()) as never);
      const died = { value: false };
      const realUpdateOne = OrderPlacement.updateOne.bind(OrderPlacement) as (...args: unknown[]) => unknown;
      vi.spyOn(OrderPlacement, 'updateOne').mockImplementation(((filter: unknown, update: { $set?: { status?: string } }, ...rest: unknown[]) => {
        if (update?.$set?.status === 'committed') { died.value = true; return dies(); }
        return realUpdateOne(filter, update, ...rest);
      }) as never);

      void place([{ productId: a._id.toString(), quantity: 2 }], { couponCodes: { [seller.toString()]: 'SAVE10' } }).catch(() => {});
      await vi.waitFor(() => expect(stalled.value).toBe(true));
      expect(await recoverOrderPlacements(afterStale())).toMatchObject({ rolledBack: 1 });
      expect((await OrderPlacement.findOne().lean())!.status).toBe('rolled_back');

      release();
      await vi.waitFor(() => expect(died.value).toBe(true));
    }

    it('gives stock, sold count, coupon use, markers and the draft back exactly once', async () => {
      const a = await makeProduct();
      await Coupon.create({ code: 'SAVE10', sellerId: seller, discountType: 'percentage', discountValue: 10, usageLimit: 5, usedCount: 1, isActive: true });
      const before = await snapshot([a._id]);

      await lateWritesThenDeath(a);

      // The leak the sweep used to miss: the placement is rolled_back, yet its late writes are in the database.
      const leaked = await snapshot([a._id]);
      expect(leaked.products[0]).toMatchObject({ stock: 6, soldCount: 4 });
      expect(leaked.products[0].markers).toHaveLength(1);
      expect(leaked.coupons[0]).toMatchObject({ usedCount: 2 });
      expect(leaked.coupons[0].markers).toHaveLength(1);
      expect(leaked.orders).toBe(1);
      expect(await Order.countDocuments({ status: 'awaiting_payment' })).toBe(1);

      expect(await recoverOrderPlacements(afterStale())).toMatchObject({ lateWrites: 1 });

      expect(await snapshot([a._id])).toEqual(before);
      expect((await OrderPlacement.findOne().lean())!.status).toBe('rolled_back');

      // Asking again changes nothing, so nothing is given back twice.
      expect(await recoverOrderPlacements(afterStale())).toMatchObject({ lateWrites: 0 });
      expect(await snapshot([a._id])).toEqual(before);
    });

    it('gives back once when two sweeps find the late writes at the same time', async () => {
      const a = await makeProduct();
      await Coupon.create({ code: 'SAVE10', sellerId: seller, discountType: 'percentage', discountValue: 10, usageLimit: 5, usedCount: 1, isActive: true });
      const before = await snapshot([a._id]);
      await lateWritesThenDeath(a);

      await Promise.all([recoverOrderPlacements(afterStale()), recoverOrderPlacements(afterStale())]);

      expect(await snapshot([a._id])).toEqual(before);
    });

    it('leaves the reservations of a request that is still working alone', async () => {
      const a = await makeProduct();
      const crash = diesWhenCalled();
      vi.spyOn(Order, 'create').mockImplementationOnce(crash.call);
      void place([{ productId: a._id.toString(), quantity: 2 }]).catch(() => {});
      await crash.reachedWait();
      const held = await snapshot([a._id]);

      expect(await recoverOrderPlacements()).toMatchObject({ rolledBack: 0, lateWrites: 0 });

      expect(await snapshot([a._id])).toEqual(held);
    });
  });

  describe('the cart is reconciled as part of completing the placement', () => {
    const lines = async (user: mongoose.Types.ObjectId) => {
      const cart = await Cart.findOne({ userId: user }).lean();
      return (cart?.sellers ?? []).flatMap(group => group.items.map(item => `${item.product}:${item.variantId ?? '-'}:${item.quantity}`)).sort();
    };

    async function cartScenario() {
      const simple = await makeProduct({ stock: 10 });
      const shirt = await makeVariantProduct(5, { variants: [
        { attributes: { Size: 'M' }, price: 12, stock: 5 },
        { attributes: { Size: 'L' }, price: 12, stock: 5 },
      ] });
      const [medium, large] = (shirt.product.variants as unknown as Array<{ _id: mongoose.Types.ObjectId }>).map(v => String(v._id));
      const elsewhere = await makeProduct({ sellerId: otherSeller });
      const item = (product: { _id: mongoose.Types.ObjectId }, quantity: number, variantId?: string, cartLineId?: string) => ({ product: product._id, variantId, price: 20, quantity, isSelected: true, cartLineId });
      await Cart.create({ userId: buyer, sellers: [
        { sellerId: seller, items: [item(simple, 3, undefined, 'line-simple'), item(shirt.product, 1, medium, 'line-medium'), item(shirt.product, 1, large, 'line-large')] },
        { sellerId: otherSeller, items: [item(elsewhere, 1, undefined, 'line-elsewhere')] },
      ] });
      const otherBuyer = new mongoose.Types.ObjectId();
      await Cart.create({ userId: otherBuyer, sellers: [{ sellerId: seller, items: [item(simple, 2, undefined, 'line-simple'), item(shirt.product, 1, medium, 'line-medium')] }] });
      // The checkout names the cart lines it buys, as the apps do.
      const order = () => place([
        { productId: simple._id.toString(), quantity: 2, cartLineId: 'line-simple' },
        { productId: shirt.product._id.toString(), variantId: medium, quantity: 1, cartLineId: 'line-medium' },
      ]);
      return { simple, shirt: shirt.product, medium, large, elsewhere, otherBuyer, order,
        key: (product: { _id: mongoose.Types.ObjectId }, quantity: number, variantId?: string) => `${product._id}:${variantId ?? '-'}:${quantity}` };
    }

    it('takes out exactly what was bought: the bought variant and quantity, nothing else, and no other buyer\'s cart', async () => {
      const s = await cartScenario();
      const otherBefore = await lines(s.otherBuyer);

      await s.order();

      expect(await lines(buyer)).toEqual([
        s.key(s.simple, 1),
        s.key(s.shirt, 1, s.large),
        s.key(s.elsewhere, 1),
      ].sort());
      expect(await lines(s.otherBuyer)).toEqual(otherBefore);
    });

    it('records on the placement which cart line each item was bought from', async () => {
      const s = await cartScenario();

      await s.order();

      const placement = (await OrderPlacement.findOne().lean())!;
      expect(placement.lines.map(line => `${line.productId}:${line.cartLineId}`).sort()).toEqual([
        `${s.simple._id}:line-simple`,
        `${s.shirt._id}:line-medium`,
      ].sort());
    });

    it('leaves the cart alone for an item that names no cart line, even when the cart holds the same product (a buy-now, or an API client)', async () => {
      const s = await cartScenario();
      const before = await lines(buyer);
      const otherBefore = await lines(s.otherBuyer);

      const orders = await place([
        { productId: s.simple._id.toString(), quantity: 2 },
        { productId: s.shirt._id.toString(), variantId: s.medium, quantity: 1 },
      ]);

      expect(orders).toHaveLength(1);
      expect(await lines(buyer)).toEqual(before);
      expect(await lines(s.otherBuyer)).toEqual(otherBefore);
      expect(JSON.stringify(await Cart.collection.find({}).toArray())).not.toContain('pendingPlacements');
    });

    it('takes out only the items that name a cart line when an order mixes the two', async () => {
      const s = await cartScenario();

      await place([
        { productId: s.simple._id.toString(), quantity: 2, cartLineId: 'line-simple' },
        { productId: s.shirt._id.toString(), variantId: s.medium, quantity: 1 },
      ]);

      expect(await lines(buyer)).toEqual([
        s.key(s.simple, 1),
        s.key(s.shirt, 1, s.medium),
        s.key(s.shirt, 1, s.large),
        s.key(s.elsewhere, 1),
      ].sort());
    });

    it('finishes the cart after a request that died right after the decision point, once', async () => {
      const s = await cartScenario();
      const crash = diesWhenCalled();
      vi.spyOn(Order, 'updateMany').mockImplementationOnce(crash.call);
      void s.order().catch(() => {});
      await crash.reachedWait();
      const cartBefore = await lines(buyer);
      expect(cartBefore).toHaveLength(4); // nothing was taken out of the cart yet
      const otherBefore = await lines(s.otherBuyer);

      expect(await recoverOrderPlacements(afterStale())).toMatchObject({ finished: 1 });

      const expected = [s.key(s.simple, 1), s.key(s.shirt, 1, s.large), s.key(s.elsewhere, 1)].sort();
      expect(await lines(buyer)).toEqual(expected);
      expect(await lines(s.otherBuyer)).toEqual(otherBefore);
      expect((await OrderPlacement.findOne().lean())!.status).toBe('placed');
      expect(await recoverOrderPlacements(afterStale())).toMatchObject({ finished: 0 });
      expect(await lines(buyer)).toEqual(expected);
    });

    it('finishes the cart after a request that died right before it touched the cart', async () => {
      const s = await cartScenario();
      // The first cart update of a request tags the lines it buys; the request dies on the one that cleans them.
      const crash = diesWhenCalled();
      const realUpdateOne = Cart.updateOne.bind(Cart) as (...args: unknown[]) => unknown;
      let calls = 0;
      vi.spyOn(Cart, 'updateOne').mockImplementation(((...args: unknown[]) => (++calls === 2 ? (crash.call as () => unknown)() : realUpdateOne(...args))) as never);
      void s.order().catch(() => {});
      await crash.reachedWait();
      expect(await lines(buyer)).toHaveLength(4);

      expect(await recoverOrderPlacements(afterStale())).toMatchObject({ finished: 1 });

      expect(await lines(buyer)).toEqual([s.key(s.simple, 1), s.key(s.shirt, 1, s.large), s.key(s.elsewhere, 1)].sort());
      expect(await Order.countDocuments({ status: 'pending' })).toBe(1);
    });

    it('undoes a request that died while tagging the cart, and leaves the cart and its tags as they were', async () => {
      const s = await cartScenario();
      const cartBefore = await lines(buyer);
      const crash = diesWhenCalled();
      vi.spyOn(Cart, 'updateOne').mockImplementationOnce(crash.call);
      void s.order().catch(() => {});
      await crash.reachedWait();

      expect(await recoverOrderPlacements(afterStale())).toMatchObject({ rolledBack: 1, finished: 0 });

      expect(await lines(buyer)).toEqual(cartBefore);
      expect(JSON.stringify(await Cart.collection.find({}).toArray())).not.toContain('pendingPlacements');
      expect(await Order.countDocuments()).toBe(0);
    });

    it('does not take out again what the cart gained after the first clean-up, when the request died before it was marked placed', async () => {
      const s = await cartScenario();
      const died = { value: false };
      const realUpdateOne = OrderPlacement.updateOne.bind(OrderPlacement) as (...args: unknown[]) => unknown;
      vi.spyOn(OrderPlacement, 'updateOne').mockImplementation(((filter: unknown, update: { $set?: { status?: string } }, ...rest: unknown[]) => {
        if (!died.value && update?.$set?.status === 'placed') { died.value = true; return dies(); }
        return realUpdateOne(filter, update, ...rest);
      }) as never);
      void s.order().catch(() => {});
      await vi.waitFor(() => expect(died.value).toBe(true));
      expect(await lines(buyer)).toEqual([s.key(s.simple, 1), s.key(s.shirt, 1, s.large), s.key(s.elsewhere, 1)].sort());

      // The buyer adds more of the same product, and a new line of the product just bought, before the sweep runs.
      await Cart.updateOne({ userId: buyer }, { $inc: { 'sellers.0.items.0.quantity': 2 } });
      await Cart.updateOne({ userId: buyer }, { $push: { 'sellers.0.items': { product: s.shirt._id, variantId: s.medium, price: 12, quantity: 1, isSelected: true } } });
      const afterEdits = await lines(buyer);

      expect(await recoverOrderPlacements(afterStale())).toMatchObject({ finished: 1 });

      expect(await lines(buyer)).toEqual(afterEdits);
      expect(await lines(buyer)).toContain(s.key(s.simple, 3));
      expect(await lines(buyer)).toContain(s.key(s.shirt, 1, s.medium));
    });
  });

  describe('a delayed clean-up takes out what was bought from the line that was bought, never from a later one', () => {
    const lines = async (user: mongoose.Types.ObjectId) => {
      const cart = await Cart.findOne({ userId: user }).lean();
      return (cart?.sellers ?? []).flatMap(group => group.items.map(item => `${item.product}:${item.variantId ?? '-'}:${item.quantity}`)).sort();
    };

    /**
     * `legacy` is a cart saved before line ids existed: the app's first GET gives its lines ids, and the checkout
     * names the line by the id that GET returned, as the apps do.
     */
    async function delayedCartScenario({ legacy = false } = {}) {
      const simple = await makeProduct({ stock: 10 });
      const elsewhere = await makeProduct({ sellerId: otherSeller });
      const item = (product: { _id: mongoose.Types.ObjectId }, quantity: number, cartLineId?: string) => ({ product: product._id, price: 20, quantity, isSelected: true, ...(legacy ? {} : { cartLineId }) });
      await Cart.create({ userId: buyer, sellers: [
        { sellerId: seller, items: [item(simple, 3, 'line-simple')] },
        { sellerId: otherSeller, items: [item(elsewhere, 1, 'line-elsewhere')] },
      ] });
      const otherBuyer = new mongoose.Types.ObjectId();
      await Cart.create({ userId: otherBuyer, sellers: [{ sellerId: seller, items: [item(simple, 2)] }] });
      const simpleId = legacy ? (await clientCart(buyer)).find(line => line.productId === String(simple._id))!.cartLineId! : 'line-simple';
      // The request commits the placement, then dies before it publishes the drafts and reconciles the cart.
      const crash = diesWhenCalled();
      vi.spyOn(Order, 'updateMany').mockImplementationOnce(crash.call);
      void place([{ productId: simple._id.toString(), quantity: 2, cartLineId: simpleId }]).catch(() => {});
      await crash.reachedWait();
      expect(await lines(buyer)).toEqual([`${simple._id}:-:3`, `${elsewhere._id}:-:1`].sort());
      return { simple, elsewhere, otherBuyer, simpleId, key: (product: { _id: mongoose.Types.ObjectId }, quantity: number) => `${product._id}:-:${quantity}` };
    }

    it('leaves a line the buyer removed and added again after checkout alone, through the real cart sync', async () => {
      const s = await delayedCartScenario();
      const otherBefore = await lines(s.otherBuyer);

      // The app removes the line (a sync without it), later adds the same product again (another sync), as a new line.
      const original = await clientCart(buyer);
      const simpleLine = original.find(line => line.productId === String(s.simple._id))!;
      await clientSync(buyer, original.filter(line => line !== simpleLine));
      expect(await lines(buyer)).toEqual([s.key(s.elsewhere, 1)]);
      await clientSync(buyer, [...(await clientCart(buyer)), { ...simpleLine, quantity: 1, cartLineId: 'line-readded' }]);
      expect(await lines(buyer)).toEqual([s.key(s.elsewhere, 1), s.key(s.simple, 1)].sort());

      expect(await recoverOrderPlacements(afterStale())).toMatchObject({ finished: 1 });

      expect(await lines(buyer)).toEqual([s.key(s.elsewhere, 1), s.key(s.simple, 1)].sort());
      expect(await lines(s.otherBuyer)).toEqual(otherBefore);
      expect(await recoverOrderPlacements(afterStale())).toMatchObject({ finished: 0 });
      expect(await lines(buyer)).toEqual([s.key(s.elsewhere, 1), s.key(s.simple, 1)].sort());
    });

    it('still takes it out of the original line when the buyer only changed its quantity through the cart sync', async () => {
      const s = await delayedCartScenario();

      const original = await clientCart(buyer);
      await clientSync(buyer, original.map(line => (line.productId === String(s.simple._id) ? { ...line, quantity: 5 } : line)));

      expect(await recoverOrderPlacements(afterStale())).toMatchObject({ finished: 1 });

      expect(await lines(buyer)).toEqual([s.key(s.elsewhere, 1), s.key(s.simple, 3)].sort());
    });

    it('leaves a line alone that was removed and added again inside the debounce, when only the final snapshot reaches the server', async () => {
      const s = await delayedCartScenario();
      const otherBefore = await lines(s.otherBuyer);

      // The web app sent nothing for the removal: its one PUT carries the same product as a new line with a new id.
      const original = await clientCart(buyer);
      await clientSync(buyer, original.map(line => (line.productId === String(s.simple._id) ? { ...line, quantity: 1, cartLineId: 'line-readded' } : line)));
      expect(await lines(buyer)).toEqual([s.key(s.elsewhere, 1), s.key(s.simple, 1)].sort());

      expect(await recoverOrderPlacements(afterStale())).toMatchObject({ finished: 1 });

      expect(await lines(buyer)).toEqual([s.key(s.elsewhere, 1), s.key(s.simple, 1)].sort());
      expect(await lines(s.otherBuyer)).toEqual(otherBefore);
      expect(await recoverOrderPlacements(afterStale())).toMatchObject({ finished: 0 });
      expect(await lines(buyer)).toEqual([s.key(s.elsewhere, 1), s.key(s.simple, 1)].sort());
    });

    it('still takes it out of the original line when the buyer changed its quantity, whatever else changed in the snapshot', async () => {
      const s = await delayedCartScenario();

      const original = await clientCart(buyer);
      await clientSync(buyer, original.map(line => (line.productId === String(s.simple._id) ? { ...line, quantity: 5 } : line)));
      expect((await clientCart(buyer)).find(line => line.productId === String(s.simple._id))!.cartLineId).toBe('line-simple');

      expect(await recoverOrderPlacements(afterStale())).toMatchObject({ finished: 1 });

      expect(await lines(buyer)).toEqual([s.key(s.elsewhere, 1), s.key(s.simple, 3)].sort());
    });

    // ── Legacy carts: lines saved before ids existed get their ids from the server, before checkout can depend on them ──

    it('gives the lines of a cart saved without ids their ids when the cart is loaded, stores them, and returns the same ones every time', async () => {
      const s = await delayedCartScenario({ legacy: true });

      const first = await clientCart(buyer);
      const second = await clientCart(buyer);

      expect(first.every(line => typeof line.cartLineId === 'string' && line.cartLineId.length > 0)).toBe(true);
      expect(new Set(first.map(line => line.cartLineId)).size).toBe(first.length);
      expect(second.map(line => line.cartLineId)).toEqual(first.map(line => line.cartLineId));
      const stored = await Cart.findOne({ userId: buyer }).lean();
      expect(stored!.sellers.flatMap(group => group.items.map(line => line.cartLineId)).sort()).toEqual(first.map(line => line.cartLineId).sort());
      expect(s.simpleId).toBe(first.find(line => line.productId === String(s.simple._id))!.cartLineId);
    });

    it('gives the same ids to everyone when several loads of a cart saved without ids race', async () => {
      const product = await makeProduct();
      await Cart.create({ userId: buyer, sellers: [{ sellerId: seller, items: [{ product: product._id, price: 20, quantity: 1, isSelected: true }] }] });

      const loads = await Promise.all([clientCart(buyer), clientCart(buyer), clientCart(buyer)]);

      expect(new Set(loads.map(load => load[0].cartLineId)).size).toBe(1);
      expect(loads[0][0].cartLineId).toBe((await clientCart(buyer))[0].cartLineId);
    });

    it('never writes an id to a position that changed between reading the cart and storing the ids', async () => {
      const first = await makeProduct();
      const second = await makeProduct({ sellerId: otherSeller });
      await Cart.create({ userId: buyer, sellers: [
        { sellerId: seller, items: [{ product: first._id, price: 20, quantity: 1, isSelected: true }] },
        { sellerId: otherSeller, items: [{ product: second._id, price: 20, quantity: 1, isSelected: true }] },
      ] });
      // The clean-up of an order removes the first seller's group (it does not bump `rev`) after the ids were chosen.
      const realUpdateOne = Cart.updateOne.bind(Cart) as (...args: unknown[]) => PromiseLike<unknown>;
      let changed = false;
      vi.spyOn(Cart, 'updateOne').mockImplementation(((...args: unknown[]) => {
        if (changed) return realUpdateOne(...args);
        changed = true;
        return Cart.collection.updateOne({ userId: buyer }, { $pull: { sellers: { sellerId: seller } } } as never).then(() => realUpdateOne(...args));
      }) as never);

      const loaded = await clientCart(buyer);

      expect(changed).toBe(true);
      expect(loaded.map(line => line.productId)).toEqual([String(second._id)]);
      expect(loaded[0].cartLineId).toEqual(expect.any(String));
      const raw = await Cart.collection.findOne({ userId: buyer }) as unknown as { sellers: unknown[] };
      expect(raw.sellers).toHaveLength(1); // nothing was padded or written under a position that no longer exists
      expect(raw.sellers.every(group => group !== null)).toBe(true);
    });

    it('does not mistake a replacement for a line of a cart saved without ids: checkout, then a debounced replacement before the first ordinary sync', async () => {
      const s = await delayedCartScenario({ legacy: true });
      const otherBefore = await lines(s.otherBuyer);

      // The app loaded the cart (ids), checked out, then removed and added the product again inside one debounce
      // window, so its only sync carries the product as a line with a new id and a quantity of 1.
      const loaded = await clientCart(buyer);
      await clientSync(buyer, loaded.map(line => (line.productId === String(s.simple._id) ? { ...line, quantity: 1, cartLineId: 'line-readded' } : line)));
      expect(await lines(buyer)).toEqual([s.key(s.elsewhere, 1), s.key(s.simple, 1)].sort());

      expect(await recoverOrderPlacements(afterStale())).toMatchObject({ finished: 1 });

      expect(await lines(buyer)).toEqual([s.key(s.elsewhere, 1), s.key(s.simple, 1)].sort());
      expect(await lines(s.otherBuyer)).toEqual(otherBefore);
      expect(await recoverOrderPlacements(afterStale())).toMatchObject({ finished: 0 });
      expect(await lines(buyer)).toEqual([s.key(s.elsewhere, 1), s.key(s.simple, 1)].sort());
    });

    it('still takes it out of a legacy line once it has its id, when the buyer only changed the quantity', async () => {
      const s = await delayedCartScenario({ legacy: true });

      const loaded = await clientCart(buyer);
      await clientSync(buyer, loaded.map(line => (line.productId === String(s.simple._id) ? { ...line, quantity: 5 } : line)));

      expect(await recoverOrderPlacements(afterStale())).toMatchObject({ finished: 1 });

      expect(await lines(buyer)).toEqual([s.key(s.elsewhere, 1), s.key(s.simple, 3)].sort());
    });

    it('never gives an id the app made up to a stored line that has none, so a legacy line is not taken over by a replacement', async () => {
      const product = await makeProduct({ stock: 10 });
      await Cart.create({ userId: buyer, sellers: [{ sellerId: seller, items: [{ product: product._id, price: 20, quantity: 3, isSelected: true }] }] });
      const storedId = (await clientCart(buyer))[0].cartLineId;

      // An app that never saw the stored id sends its own for the same product.
      await clientSync(buyer, [{ productId: String(product._id), price: 20, quantity: 3, isSelected: true, cartLineId: 'made-up-by-the-app' }]);

      const after = await clientCart(buyer);
      expect(after).toHaveLength(1);
      expect(after[0].cartLineId).toBe('made-up-by-the-app');
      expect(after[0].cartLineId).not.toBe(storedId);
    });

    it('does not name a checkout item that the cart does not hold, and tags and takes out nothing for it', async () => {
      const product = await makeProduct({ stock: 10 });
      await Cart.create({ userId: buyer, sellers: [{ sellerId: seller, items: [{ product: product._id, price: 20, quantity: 3, isSelected: true }] }] });
      await clientCart(buyer); // the ids exist now

      await place([{ productId: String(product._id), quantity: 2, cartLineId: 'local-id-the-server-never-saw' }]);

      expect(await lines(buyer)).toEqual([`${product._id}:-:3`]);
      expect(JSON.stringify(await Cart.collection.find({}).toArray())).not.toContain('pendingPlacements');
    });

    // ── Lines the app sends without a usable id never inherit a pending clean-up ──

    it('does not carry a pending clean-up to a line the app sent without an id, and gives that line an id of its own', async () => {
      const s = await delayedCartScenario();

      const original = await clientCart(buyer);
      await clientSync(buyer, original.map(({ cartLineId: _ignored, ...line }) => ({ ...line, quantity: line.productId === String(s.simple._id) ? 5 : line.quantity })));
      const stored = await clientCart(buyer);
      const simpleStored = stored.find(line => line.productId === String(s.simple._id))!;
      expect(typeof simpleStored.cartLineId).toBe('string');
      expect(simpleStored.cartLineId).not.toBe(s.simpleId);

      expect(await recoverOrderPlacements(afterStale())).toMatchObject({ finished: 1 });

      // Nothing could prove that this is the line that was bought, so nothing is taken out of it.
      expect(await lines(buyer)).toEqual([s.key(s.elsewhere, 1), s.key(s.simple, 5)].sort());
      expect(JSON.stringify(await Cart.collection.find({}).toArray())).not.toContain('pendingPlacements');
    });

    it('never carries a tag to a line of another product that reuses the id, and treats ids that are not ids as no id', async () => {
      const s = await delayedCartScenario();
      const fresh = await makeProduct({ stock: 10 });

      await clientSync(buyer, [
        { productId: String(fresh._id), price: 20, quantity: 2, isSelected: true, cartLineId: 'line-simple' },
        { productId: String(s.elsewhere._id), price: 20, quantity: 1, isSelected: true, cartLineId: 12345 as unknown as string },
      ]);
      const stored = await clientCart(buyer);
      expect(stored.find(line => line.productId === String(fresh._id))!.cartLineId).toBe('line-simple');
      expect(stored.find(line => line.productId === String(s.elsewhere._id))!.cartLineId).not.toBe('line-elsewhere');
      expect(typeof stored.find(line => line.productId === String(s.elsewhere._id))!.cartLineId).toBe('string');

      expect(await recoverOrderPlacements(afterStale())).toMatchObject({ finished: 1 });

      expect(await lines(buyer)).toEqual([`${fresh._id}:-:2`, s.key(s.elsewhere, 1)].sort());
    });

    // ── Checkout binds to the line that was submitted, even when a sync lands first ──

    it('does not tag a replacement line that a cart sync put in place just before the checkout tagged the cart', async () => {
      const simple = await makeProduct({ stock: 10 });
      const elsewhere = await makeProduct({ sellerId: otherSeller });
      const item = (product: { _id: mongoose.Types.ObjectId }, quantity: number, cartLineId: string) => ({ product: product._id, price: 20, quantity, isSelected: true, cartLineId });
      await Cart.create({ userId: buyer, sellers: [
        { sellerId: seller, items: [item(simple, 3, 'line-simple')] },
        { sellerId: otherSeller, items: [item(elsewhere, 1, 'line-elsewhere')] },
      ] });
      // The checkout starts for 'line-simple'; before it tags the cart, the app's sync replaces the line with a new one.
      const realUpdateOne = Cart.updateOne.bind(Cart) as (...args: unknown[]) => PromiseLike<unknown>;
      let landed = false;
      vi.spyOn(Cart, 'updateOne').mockImplementation(((...args: unknown[]) => {
        if (landed) return realUpdateOne(...args);
        landed = true;
        return clientCart(buyer).then(current => clientSync(buyer, current.map(line => (line.productId === String(simple._id) ? { ...line, quantity: 1, cartLineId: 'line-readded' } : line))))
          .then(() => realUpdateOne(...args));
      }) as never);

      const orders = await place([{ productId: String(simple._id), quantity: 2, cartLineId: 'line-simple' }]);

      expect(landed).toBe(true);
      expect(orders).toHaveLength(1);
      expect(await lines(buyer)).toEqual([`${elsewhere._id}:-:1`, `${simple._id}:-:1`].sort());
      expect((await OrderPlacement.findOne().lean())!.status).toBe('placed');
      expect(JSON.stringify(await Cart.collection.find({}).toArray())).not.toContain('pendingPlacements');
    });

    it('still takes it out of the submitted line when the sync that landed first only changed its quantity', async () => {
      const simple = await makeProduct({ stock: 10 });
      await Cart.create({ userId: buyer, sellers: [{ sellerId: seller, items: [{ product: simple._id, price: 20, quantity: 3, isSelected: true, cartLineId: 'line-simple' }] }] });
      const realUpdateOne = Cart.updateOne.bind(Cart) as (...args: unknown[]) => PromiseLike<unknown>;
      let landed = false;
      vi.spyOn(Cart, 'updateOne').mockImplementation(((...args: unknown[]) => {
        if (landed) return realUpdateOne(...args);
        landed = true;
        return clientCart(buyer).then(current => clientSync(buyer, current.map(line => ({ ...line, quantity: 6 })))).then(() => realUpdateOne(...args));
      }) as never);

      await place([{ productId: String(simple._id), quantity: 2, cartLineId: 'line-simple' }]);

      expect(await lines(buyer)).toEqual([`${simple._id}:-:4`]);
    });

    it('takes it out once when two workers finish the same placement at the same time', async () => {
      const s = await delayedCartScenario();
      const placement = (await OrderPlacement.findOne().lean())!;

      const results = await Promise.all([finishPlacement(placement._id), finishPlacement(placement._id), finishPlacement(placement._id)]);

      expect(results.filter(Boolean).length).toBeGreaterThanOrEqual(1);
      expect(await lines(buyer)).toEqual([s.key(s.elsewhere, 1), s.key(s.simple, 1)].sort());
      expect(await recoverOrderPlacements(afterStale())).toMatchObject({ finished: 0 });
      expect(await lines(buyer)).toEqual([s.key(s.elsewhere, 1), s.key(s.simple, 1)].sort());
    });

    it('keeps the tags of an order that tagged the cart between a sync reading it and writing it', async () => {
      const product = await makeProduct({ stock: 10 });
      await Cart.create({ userId: buyer, sellers: [{ sellerId: seller, items: [{ product: product._id, price: 20, quantity: 3, isSelected: true, cartLineId: 'line-a' }] }] });
      const placementId = new mongoose.Types.ObjectId();
      const realFindOneAndUpdate = Cart.findOneAndUpdate.bind(Cart) as (...args: unknown[]) => { populate: (path: unknown) => PromiseLike<unknown> };
      let first = true;
      vi.spyOn(Cart, 'findOneAndUpdate').mockImplementation(((...args: unknown[]) => ({
        populate: (path: unknown) => ({
          catch: (onError: (error: unknown) => unknown) => {
            // The order lands after the sync read the cart and before it writes (only on the first try).
            const landed = first ? armCart({ id: placementId, userId: buyer.toString(), lines: [{ productId: product._id, variantId: undefined, quantity: 2, cartLineId: 'line-a' }] }) : Promise.resolve();
            first = false;
            return landed.then(() => realFindOneAndUpdate(...args).populate(path)).catch(onError);
          },
        }),
      })) as never);

      const sync = await callCart(syncCart, buyer, { items: [{ productId: String(product._id), price: 20, quantity: 3, isSelected: true, cartLineId: 'line-a' }] });

      expect(sync.status).toBe(200);
      expect(JSON.stringify(sync.body)).not.toMatch(/pendingPlacements/);
      const stored = await Cart.collection.findOne({ userId: buyer }) as unknown as { sellers: Array<{ items: Array<{ pendingPlacements?: mongoose.Types.ObjectId[] }> }> };
      expect(stored.sellers[0].items[0].pendingPlacements?.map(String)).toEqual([String(placementId)]);
    });

    it('answers 409 instead of dropping the tags when the cart keeps changing under the sync', async () => {
      const product = await makeProduct({ stock: 10 });
      await Cart.create({ userId: buyer, sellers: [{ sellerId: seller, items: [{ product: product._id, price: 20, quantity: 3, isSelected: true }] }] });
      const real = Cart.findOneAndUpdate.bind(Cart) as (...args: unknown[]) => { populate: (path: unknown) => PromiseLike<unknown> };
      vi.spyOn(Cart, 'findOneAndUpdate').mockImplementation(((...args: unknown[]) => ({
        populate: (path: unknown) => ({
          // An order keeps changing the cart between every read and write of the sync.
          catch: (onError: (error: unknown) => unknown) => Cart.collection.updateOne({ userId: buyer }, { $inc: { rev: 1 } })
            .then(() => real(...args).populate(path)).catch(onError),
        }),
      })) as never);

      const sync = await callCart(syncCart, buyer, { items: [{ productId: String(product._id), price: 20, quantity: 9, isSelected: true }] });

      expect(sync.status).toBe(409);
      expect((await Cart.findOne({ userId: buyer }).lean())!.sellers[0].items[0].quantity).toBe(3);
    });

    it('never shows the clean-up bookkeeping to the apps, and leaves none after a placement is rolled back', async () => {
      const s = await delayedCartScenario();
      const placement = (await OrderPlacement.findOne().lean())!;
      expect(JSON.stringify((await callCart(getCart, buyer)).body)).not.toMatch(/pending|placement|applied/i);

      // Taken over before the decision point is impossible here (it committed), so undo a fresh placement instead.
      const fresh = await makeProduct({ stock: 10 });
      await Cart.updateOne({ userId: buyer }, { $push: { sellers: { sellerId: seller, items: [{ product: fresh._id, price: 20, quantity: 2, isSelected: true }] } } });
      await expect(place([{ productId: fresh._id.toString(), quantity: 99 }])).rejects.toThrow();

      expect(await lines(buyer)).toContain(`${fresh._id}:-:2`);
      expect(JSON.stringify(await Cart.collection.findOne({ userId: buyer }))).not.toContain(String((await OrderPlacement.find().lean()).find(p => p._id.toString() !== placement._id.toString())?._id ?? 'none'));
      expect(s.simple).toBeDefined();
    });
  });

  describe('a cleanup that already ran is never forgotten, however many later orders the buyer places', () => {
    it('does not take it out again for an old placement after twenty later placements, however often it is recovered', async () => {
      const product = await makeProduct({ stock: 100 });
      const item = (quantity: number) => ({ product: product._id, price: 20, quantity, isSelected: true, cartLineId: 'line-bulk' });
      await Cart.create({ userId: buyer, sellers: [{ sellerId: seller, items: [item(30)] }] });
      const quantity = async () => (await Cart.findOne({ userId: buyer }).lean())!.sellers[0].items[0].quantity;

      // The first placement cleans the cart, then the request dies before it is marked placed.
      const died = { value: false };
      const realUpdateOne = OrderPlacement.updateOne.bind(OrderPlacement) as (...args: unknown[]) => unknown;
      vi.spyOn(OrderPlacement, 'updateOne').mockImplementation(((filter: unknown, update: { $set?: { status?: string } }, ...rest: unknown[]) => {
        if (!died.value && update?.$set?.status === 'placed') { died.value = true; return dies(); }
        return realUpdateOne(filter, update, ...rest);
      }) as never);
      void place([{ productId: product._id.toString(), quantity: 2, cartLineId: 'line-bulk' }]).catch(() => {});
      await vi.waitFor(() => expect(died.value).toBe(true));
      expect(await quantity()).toBe(28);
      const first = (await OrderPlacement.findOne({ status: 'committed' }).lean())!;

      for (let i = 0; i < 20; i += 1) await place([{ productId: product._id.toString(), quantity: 1, cartLineId: 'line-bulk' }]);
      expect(await quantity()).toBe(8);

      // The sweep now finds the first placement, and so do other workers, again and again, at the same time.
      expect(await recoverOrderPlacements(afterStale())).toMatchObject({ finished: 1 });
      await Promise.all([finishPlacement(first._id), finishPlacement(first._id), recoverOrderPlacements(afterStale())]);
      await recoverOrderPlacements(afterStale());

      expect(await quantity()).toBe(8);
      expect((await OrderPlacement.findById(first._id).lean())!.status).toBe('placed');
    });
  });

  describe('coupon uses are taken atomically', () => {
    it('lets exactly as many buyers use a coupon as its limit allows', async () => {
      const a = await makeProduct({ stock: 10 });
      await Coupon.create({ code: 'ONCE', sellerId: seller, discountType: 'fixed', discountValue: 5, usageLimit: 1, usedCount: 0, isActive: true });

      const orders = await Promise.all(Array.from({ length: 4 }, () => place(
        [{ productId: a._id.toString(), quantity: 1 }],
        { couponCodes: { [seller.toString()]: 'ONCE' } },
        new mongoose.Types.ObjectId().toString(),
      )));

      expect(orders.flat().filter(order => order.couponCode === 'ONCE')).toHaveLength(1);
      expect((await snapshot([a._id])).coupons[0]).toEqual({ code: 'ONCE', usedCount: 1, markers: [] });
    });
  });
});
