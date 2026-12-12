import mongoose from 'mongoose';
import Order from '../models/Order.js';
import Product from '../models/Product.js';
import Coupon from '../models/Coupon.js';
import Cart from '../models/Cart.js';
import OrderPlacement, { type IPlacementCoupon, type IPlacementLine, type OrderPlacementStatus } from '../models/OrderPlacement.js';
import { orderPlacementRecoveryIntervalMs } from '../config/checkout.js';

/**
 * Durable bookkeeping for `createOrders`. A checkout there takes stock, sold count and coupon uses and creates one
 * order per seller, and it must work on a standalone database, so it cannot use a transaction. What it uses instead:
 *
 *  1. Before anything is taken, one OrderPlacement row records the whole plan: every stock line, every coupon use
 *     and the ids of the orders to create.
 *  2. Each reservation is taken by one atomic update that also writes a marker (`reservationKeys`) on the product or
 *     coupon it changed. The marker, not the plan, says whether a reservation was really taken, so a crash between
 *     the update and anything recorded afterwards cannot leave the truth unknown.
 *  3. The orders are created as `awaiting_payment` drafts, which no buyer or seller list shows and no cancel, accept
 *     or deadline path can claim. They become `pending` only after the placement is committed.
 *  4. Giving a reservation back is one atomic update that matches only while the marker is present and removes it,
 *     so it happens at most once however often, and from however many workers, it is tried.
 *  5. `committed` is the single decision point (an atomic status change from `reserving`). Before it, a failure or a
 *     restart rolls the placement back; after it, a restart only finishes publishing. The two can never both happen.
 *
 *  6. A request that stalls can still write after the sweep rolled its placement back. Such a write is not lost: its
 *     marker is named after the placement and its draft order carries `placementId`, so the sweep finds it by what
 *     it is, not by the row (recoverLateWrites), and gives it back through the same idempotent steps.
 *  7. What was bought leaves the buyer's cart as part of finishing a committed placement (reconcileCart), once.
 *     The order names the cart line each item comes from (`cartLineId`, which the plan keeps on the placement row).
 *     When the placement opens, exactly those lines are tagged with its id (armCart): the line must carry that id
 *     and that product and variant, so a line that replaced it under another id is never tagged, however alike it
 *     looks. An item that names no cart line (a buy-now, an API client) tags nothing and leaves the cart alone. The
 *     clean-up is one atomic update that only acts on lines that still carry the tag, takes the quantity off and
 *     removes the tag, so a second worker, a retry, or any number of later placements find nothing to do: there is
 *     no history to evict. A line the buyer removed takes its tag along, and a line added again has a new id and
 *     no tag, so later additions are never touched. PUT /api/cart carries a tag only to the line the app sends
 *     back under the same id.
 *
 * A row whose heartbeat is old belongs to a request that died; recoverOrderPlacements() finishes or undoes it.
 */

const LOG_PREFIX = '[OrderPlacement]';
/** How long a row may go without a heartbeat before the sweep treats its request as dead. */
export const PLACEMENT_STALE_MS = 2 * 60 * 1000;
const MAX_ATTEMPTS = 10;
const BATCH_SIZE = 50;

type Id = mongoose.Types.ObjectId;

export interface PlacementPlan {
  id: Id;
  userId: string;
  lines: Array<Pick<IPlacementLine, 'key' | 'productId' | 'variantId' | 'quantity' | 'cartLineId'>>;
  coupons: Array<Pick<IPlacementCoupon, 'key' | 'code' | 'sellerId'>>;
  orderIds: Id[];
}

function errorMessage(err: unknown): string {
  return err instanceof Error ? err.message : String(err);
}

/** Records the plan. Nothing may be taken before this has returned. */
export async function openPlacement(plan: PlacementPlan, now: Date = new Date()): Promise<void> {
  await OrderPlacement.create({
    _id: plan.id,
    userId: plan.userId,
    lines: plan.lines,
    coupons: plan.coupons,
    orderIds: plan.orderIds,
    heartbeatAt: now,
  });
}

/** Refreshes the heartbeat. False means the placement was taken over (rolled back) and the request must stop. */
export async function keepPlacementAlive(id: Id, now: Date = new Date()): Promise<boolean> {
  const result = await OrderPlacement.updateOne({ _id: id, status: 'reserving' }, { $set: { heartbeatAt: now } });
  return result.matchedCount === 1;
}

/** Takes the stock of one planned line, or nothing. False means there is not enough stock. */
export async function takeStock(line: PlacementPlan['lines'][number]): Promise<boolean> {
  // The filter holds the stock check again, so the check and the decrement are one atomic step: buyers racing
  // for the last units all pass the earlier read, and all but the winners match nothing here.
  const taken = line.variantId
    ? await Product.findOneAndUpdate(
      {
        _id: line.productId,
        reservationKeys: { $ne: line.key },
        variants: { $elemMatch: { _id: line.variantId, stock: { $gte: line.quantity } } },
      },
      { $inc: { 'variants.$.stock': -line.quantity, soldCount: line.quantity }, $push: { reservationKeys: line.key } },
    )
    : await Product.findOneAndUpdate(
      { _id: line.productId, reservationKeys: { $ne: line.key }, stock: { $gte: line.quantity } },
      { $inc: { stock: -line.quantity, soldCount: line.quantity }, $push: { reservationKeys: line.key } },
    );
  return taken !== null;
}

/** Takes one use of a planned coupon, or nothing. False means the coupon is gone, inactive or used up. */
export async function takeCouponUse(coupon: PlacementPlan['coupons'][number]): Promise<boolean> {
  const taken = await Coupon.findOneAndUpdate(
    {
      code: coupon.code,
      sellerId: coupon.sellerId,
      isActive: true,
      reservationKeys: { $ne: coupon.key },
      // No usage limit means unlimited; otherwise a use is left only while usedCount is below the limit.
      $expr: { $or: [{ $eq: [{ $ifNull: ['$usageLimit', null] }, null] }, { $lt: ['$usedCount', '$usageLimit'] }] },
    },
    { $inc: { usedCount: 1 }, $push: { reservationKeys: coupon.key } },
  );
  return taken !== null;
}

/** Gives one line's stock and sold count back, if and only if its marker is still on the product. */
async function giveBackStock(line: IPlacementLine): Promise<void> {
  const restored = await Product.updateOne(
    { _id: line.productId, reservationKeys: line.key, ...(line.variantId ? { 'variants._id': line.variantId } : {}) },
    {
      $inc: line.variantId
        ? { 'variants.$.stock': line.quantity, soldCount: -line.quantity }
        : { stock: line.quantity, soldCount: -line.quantity },
      $pull: { reservationKeys: line.key },
    },
  );
  if (restored.matchedCount === 0 && line.variantId) {
    // The variant has been removed since: there is no stock to put back, but the sold count and the marker still go.
    await Product.updateOne(
      { _id: line.productId, reservationKeys: line.key },
      { $inc: { soldCount: -line.quantity }, $pull: { reservationKeys: line.key } },
    );
  }
}

/** Gives one coupon use back, if and only if its marker is still on the coupon. */
async function giveBackCoupon(coupon: IPlacementCoupon): Promise<void> {
  await Coupon.updateOne(
    { code: coupon.code, sellerId: coupon.sellerId, reservationKeys: coupon.key },
    { $inc: { usedCount: -1 }, $pull: { reservationKeys: coupon.key } },
  );
}

/**
 * Removes the draft orders and gives back every reservation. Every step is attempted even when another one fails,
 * and every step is idempotent, so it is safe to run twice, concurrently, or after a partial run. Returns the failures.
 */
async function compensate(placement: { _id: Id; userId: Id | string; orderIds: Id[]; lines: IPlacementLine[]; coupons: IPlacementCoupon[] }): Promise<unknown[]> {
  const failures: unknown[] = [];
  const attempt = async (step: () => Promise<unknown>) => {
    try { await step(); } catch (err) { failures.push(err); }
  };
  await Promise.all([
    // Only drafts: an order that was published is never deleted by a rollback.
    attempt(() => Order.deleteMany({ _id: { $in: placement.orderIds }, status: 'awaiting_payment' })),
    ...placement.lines.map(line => attempt(() => giveBackStock(line))),
    ...placement.coupons.map(coupon => attempt(() => giveBackCoupon(coupon))),
    attempt(() => disarmCart(placement.userId, placement._id)),
  ]);
  return failures;
}

/** Counts a failed attempt on the row; after too many, hands it to a person instead of retrying forever. */
async function recordFailure(id: Id, status: OrderPlacementStatus, error: unknown): Promise<void> {
  const message = errorMessage(error);
  console.error(`${LOG_PREFIX} Placement ${id} is not finished (${status}): ${message}`);
  try {
    const row = await OrderPlacement.findOneAndUpdate(
      { _id: id, status },
      { $inc: { attempts: 1 }, $set: { lastError: { message, at: new Date() } } },
      { new: true },
    );
    if (row && row.attempts >= MAX_ATTEMPTS) {
      await OrderPlacement.updateOne({ _id: id, status }, { $set: { status: 'needs_support' } });
      console.error(`${LOG_PREFIX} Placement ${id} failed ${row.attempts} times and needs support review`);
    }
  } catch (err) {
    console.error(`${LOG_PREFIX} Could not record the failure of placement ${id}: ${errorMessage(err)}`);
  }
}

/** The decision point. False means the placement was already taken over; the request must not return orders. */
export async function commitPlacement(id: Id, now: Date = new Date()): Promise<boolean> {
  const result = await OrderPlacement.updateOne({ _id: id, status: 'reserving' }, { $set: { status: 'committed', heartbeatAt: now } });
  return result.matchedCount === 1;
}

export type RollbackOutcome =
  /** Everything is given back and the drafts are gone. */
  | 'rolled_back'
  /** Something could not be given back; the sweep retries it. */
  | 'incomplete'
  /** The placement had already committed: it cannot be rolled back and the orders stand. */
  | 'committed'
  /** Nothing left to do (finished earlier, or waiting for a person). */
  | 'settled';

/**
 * Undoes a placement: removes its drafts and gives back its reservations exactly once. Used by the request that
 * failed and by the recovery sweep; whichever reaches the row first moves it out of `reserving`, which also
 * stops the request from committing later.
 *
 * A row that is already `rolled_back` is opened again and re-run. That is for a request that was taken over: the
 * sweep undid its placement while it was stalled, and it may have created a draft or taken a reservation after
 * that. Re-running is safe because every step only acts on what still exists.
 */
export async function rollbackPlacement(id: Id, now: Date = new Date()): Promise<RollbackOutcome> {
  const placement = await OrderPlacement.findOneAndUpdate(
    { _id: id, status: { $in: ['reserving', 'rolling_back', 'rolled_back'] } },
    { $set: { status: 'rolling_back', heartbeatAt: now }, $unset: { finishedAt: 1 } },
    { new: true },
  );
  if (!placement) {
    const current = await OrderPlacement.findById(id).select('status').lean();
    return current?.status === 'committed' || current?.status === 'placed' ? 'committed' : 'settled';
  }

  const failures = await compensate(placement);
  if (failures.length > 0) {
    await recordFailure(placement._id, 'rolling_back', failures[0]);
    return 'incomplete';
  }
  await OrderPlacement.updateOne({ _id: id, status: 'rolling_back' }, { $set: { status: 'rolled_back', finishedAt: now } });
  return 'rolled_back';
}

type CartLineQuantity = { cartLineId: string; productId: Id; variantId: string | null; quantity: number };

/** What a placement bought from the cart, one entry per cart line. Items that name no cart line are not in it. */
function boughtLines(lines: Array<Pick<IPlacementLine, 'productId' | 'variantId' | 'quantity' | 'cartLineId'>>): CartLineQuantity[] {
  const bought = new Map<string, CartLineQuantity>();
  for (const line of lines) {
    if (!line.cartLineId) continue;
    const id = `${line.cartLineId}:${line.productId}:${line.variantId ?? ''}`;
    const entry = bought.get(id) ?? { cartLineId: line.cartLineId, productId: line.productId, variantId: line.variantId ?? null, quantity: 0 };
    entry.quantity += line.quantity;
    bought.set(id, entry);
  }
  return [...bought.values()];
}

/** The array filter that selects exactly the cart line an entry was bought from. */
const lineFilter = (name: string, entry: CartLineQuantity) => ({
  [`${name}.cartLineId`]: entry.cartLineId,
  [`${name}.product`]: entry.productId,
  [`${name}.variantId`]: entry.variantId,
});

/**
 * Tags the buyer's cart lines that the order named with the placement's id. This is how the clean-up later tells
 * the line the buyer checked out with from one added afterwards. A line is tagged only when it carries the id the
 * order named and the same product and variant: a line that replaced it under another id, or an id the cart never
 * held, tags nothing. Safe to run twice. Items that name no cart line tag nothing and take nothing out of the cart.
 */
export async function armCart(placement: { id: Id; userId: string; lines: Array<Pick<IPlacementLine, 'productId' | 'variantId' | 'quantity' | 'cartLineId'>> }): Promise<void> {
  const entries = boughtLines(placement.lines);
  if (entries.length === 0) return;
  await Cart.updateOne(
    { userId: placement.userId },
    {
      $addToSet: Object.fromEntries(entries.map((_, i) => [`sellers.$[].items.$[line${i}].pendingPlacements`, placement.id])),
      $inc: { rev: 1 },
    },
    { arrayFilters: entries.map((entry, i) => lineFilter(`line${i}`, entry)) },
  );
}

/** Releases the tags of a placement that is undone: nothing was bought, so nothing may be taken out later. */
async function disarmCart(userId: Id | string, placementId: Id): Promise<void> {
  await Cart.updateOne(
    { userId },
    { $pull: { 'sellers.$[].items.$[].pendingPlacements': placementId }, $inc: { rev: 1 } },
  );
}

/**
 * Takes what the placement bought out of the buyer's cart: every line that still carries the placement's tag loses
 * the bought quantity and the tag, in one atomic update. Lines the buyer removed are gone with their tag, lines
 * added since have none, other variants and other buyers' carts are never matched. Run twice, or by two workers at
 * once, the second finds no tag and changes nothing, however many placements happened in between. The two steps
 * after it only remove what is already empty, so they are safe to repeat.
 */
async function reconcileCart(placement: { _id: Id; userId: Id; lines: IPlacementLine[] }): Promise<void> {
  // Only the lines the order named can carry the tag (armCart), so a placement without any leaves the cart alone.
  const entries = boughtLines(placement.lines);
  if (entries.length === 0) return;
  await Cart.updateOne(
    { userId: placement.userId, 'sellers.items.pendingPlacements': placement._id },
    {
      $inc: { ...Object.fromEntries(entries.map((entry, i) => [`sellers.$[].items.$[line${i}].quantity`, -entry.quantity])), rev: 1 },
      $pull: Object.fromEntries(entries.map((_, i) => [`sellers.$[].items.$[line${i}].pendingPlacements`, placement._id])),
    },
    {
      arrayFilters: entries.map((entry, i) => ({ ...lineFilter(`line${i}`, entry), [`line${i}.pendingPlacements`]: placement._id })),
    },
  );
  await Cart.updateOne({ userId: placement.userId }, { $pull: { 'sellers.$[].items': { quantity: { $lte: 0 } } } });
  await Cart.updateOne({ userId: placement.userId }, { $pull: { sellers: { items: { $size: 0 } } } });
}

/**
 * Publishes the drafts of a committed placement, clears its markers and reconciles the buyer's cart. Idempotent, so
 * a restart can run it again.
 * Never throws: the placement is committed, so its failure is retried by the sweep, not reported to the buyer.
 * Returns whether the placement is now fully placed.
 */
export async function finishPlacement(id: Id, now: Date = new Date()): Promise<boolean> {
  try {
    const placement = await OrderPlacement.findOne({ _id: id, status: 'committed' });
    if (!placement) return false;

    // Only drafts are touched: an order already published (and maybe cancelled since) keeps its state.
    await Order.updateMany({ _id: { $in: placement.orderIds }, status: 'awaiting_payment' }, { $set: { status: 'pending' } });

    const stockKeys = placement.lines.map(line => line.key);
    if (stockKeys.length > 0) {
      await Product.updateMany(
        { _id: { $in: placement.lines.map(line => line.productId) }, reservationKeys: { $in: stockKeys } },
        { $pull: { reservationKeys: { $in: stockKeys } } },
      );
    }
    const couponKeys = placement.coupons.map(coupon => coupon.key);
    if (couponKeys.length > 0) {
      await Coupon.updateMany(
        { code: { $in: placement.coupons.map(coupon => coupon.code) }, reservationKeys: { $in: couponKeys } },
        { $pull: { reservationKeys: { $in: couponKeys } } },
      );
    }

    await reconcileCart(placement);

    await OrderPlacement.updateOne({ _id: id, status: 'committed' }, { $set: { status: 'placed', finishedAt: now } });
    return true;
  } catch (err) {
    await recordFailure(id, 'committed', err);
    return false;
  }
}

export interface PlacementRecoveryResult {
  rolledBack: number;
  finished: number;
  /** Placements that were already rolled back but had reservations or drafts written after that, now given back. */
  lateWrites: number;
  failed: number;
}

/**
 * A request that stalled, was taken over, and then woke up may still have written a reservation or a draft order
 * for a placement that is already `rolled_back`, and then died before it noticed. The row no longer says so, but
 * the writes do: every marker is named after its placement and every draft carries `placementId`. This finds the
 * placements that still own such writes while their row says rolled back, and runs the same idempotent undo again.
 * A placement that is still working (or committed) is left alone; one whose row is gone is reported, since its
 * quantities are no longer known.
 */
export async function recoverLateWrites(now: Date = new Date()): Promise<number> {
  const owners = new Set<string>();
  const addKey = (key: string) => { owners.add(key.split(':')[0]); };
  (await Product.distinct('reservationKeys', { reservationKeys: { $gt: '' } })).forEach(addKey);
  (await Coupon.distinct('reservationKeys', { reservationKeys: { $gt: '' } })).forEach(addKey);
  (await Order.distinct('placementId', { placementId: { $exists: true }, status: 'awaiting_payment' })).forEach(id => owners.add(String(id)));

  const ids = [...owners].filter(id => mongoose.isValidObjectId(id));
  if (ids.length === 0) return 0;
  const rows = await OrderPlacement.find({ _id: { $in: ids } }).select('status').lean();
  for (const id of ids) {
    if (!rows.some(row => String(row._id) === id)) {
      console.warn(`${LOG_PREFIX} Reservations or drafts remain for placement ${id}, which no longer exists; its quantities are unknown`);
    }
  }

  let undone = 0;
  for (const row of rows.filter(candidate => candidate.status === 'rolled_back')) {
    try {
      if ((await rollbackPlacement(row._id, now)) === 'rolled_back') undone += 1;
    } catch (err) {
      console.error(`${LOG_PREFIX} Could not give back the late writes of placement ${row._id}: ${errorMessage(err)}`);
    }
  }
  return undone;
}

/**
 * Finishes or undoes every placement whose request died or whose compensation failed: `reserving` and
 * `rolling_back` rows are rolled back, `committed` rows are published. Several sweeps (or servers) may overlap:
 * each row is claimed by moving the heartbeat that was read, so one wins, and every step is idempotent anyway.
 */
export async function recoverOrderPlacements(now: Date = new Date()): Promise<PlacementRecoveryResult> {
  const cutoff = new Date(now.getTime() - PLACEMENT_STALE_MS);
  const result: PlacementRecoveryResult = { rolledBack: 0, finished: 0, lateWrites: 0, failed: 0 };
  const seen: Id[] = [];

  for (;;) {
    const batch = await OrderPlacement.find({
      _id: { $nin: seen },
      status: { $in: ['reserving', 'committed', 'rolling_back'] },
      heartbeatAt: { $lt: cutoff },
    })
      .sort({ heartbeatAt: 1 })
      .limit(BATCH_SIZE)
      .select('status heartbeatAt')
      .lean();
    if (batch.length === 0) break;

    for (const candidate of batch) {
      seen.push(candidate._id);
      try {
        const claimed = await OrderPlacement.updateOne(
          { _id: candidate._id, status: candidate.status, heartbeatAt: candidate.heartbeatAt },
          { $set: { heartbeatAt: now } },
        );
        if (claimed.matchedCount === 0) continue;

        if (candidate.status === 'committed') {
          if (await finishPlacement(candidate._id, now)) result.finished += 1;
          else result.failed += 1;
          continue;
        }
        const outcome = await rollbackPlacement(candidate._id, now);
        if (outcome === 'rolled_back') result.rolledBack += 1;
        else if (outcome === 'incomplete') result.failed += 1;
      } catch (err) {
        result.failed += 1;
        console.error(`${LOG_PREFIX} Could not recover placement ${candidate._id}: ${errorMessage(err)}`);
      }
    }
  }

  try {
    result.lateWrites = await recoverLateWrites(now);
  } catch (err) {
    result.failed += 1;
    console.error(`${LOG_PREFIX} Could not look for late writes: ${errorMessage(err)}`);
  }
  return result;
}

export function startOrderPlacementRecovery(): () => void {
  let running = false;
  const run = async () => {
    if (running) return;
    running = true;
    try {
      const result = await recoverOrderPlacements();
      if (result.rolledBack > 0 || result.finished > 0 || result.lateWrites > 0 || result.failed > 0) {
        console.log(`${LOG_PREFIX} Rolled back ${result.rolledBack}, finished ${result.finished}, gave back late writes of ${result.lateWrites}; ${result.failed} could not be completed`);
      }
    } catch (err) {
      console.error(`${LOG_PREFIX} Recovery run failed:`, err);
    } finally {
      running = false;
    }
  };

  void run();
  const timer = setInterval(() => void run(), orderPlacementRecoveryIntervalMs());
  timer.unref?.();
  return () => clearInterval(timer);
}
