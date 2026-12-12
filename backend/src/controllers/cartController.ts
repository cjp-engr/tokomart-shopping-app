import { Response } from 'express';
import mongoose from 'mongoose';
import Cart from '../models/Cart.js';
import Product from '../models/Product.js';
import { AuthRequest } from '../middleware/auth.js';
import { asCartLineId, newCartLineId } from '../utils/cartLineId.js';

// How often a sync recomputes itself when an order placement changed the cart under it.
const SYNC_ATTEMPTS = 5;

const lineKey = (productId: string, variantId?: string | null) => `${productId}:${variantId ?? ''}`;

/**
 * Gives every stored line that has no id one, and stores it, before the cart is returned. This is how a cart saved
 * before line ids existed gets stable ids that the apps (and so a checkout) can depend on: the server makes them,
 * once, and every later read returns the same ones. The write is tied to `rev` like a sync, so two reads that race
 * cannot store different ids for the same line: the one that loses reads again and finds them.
 */
async function ensureLineIds(userId: string | undefined): Promise<void> {
  for (let attempt = 0; attempt < SYNC_ATTEMPTS; attempt += 1) {
    const stored = await Cart.findOne({ userId }).select('rev sellers').lean();
    if (!stored) return;
    const ids: Record<string, string> = {};
    // Each id is written at the position it was read from, so the filter also checks that the line is still there:
    // not every writer of the cart bumps `rev` (the clean-up pulls empty lines and groups), and a stale position
    // must never take an id, or pad the array.
    const unchanged: Record<string, unknown> = {};
    stored.sellers.forEach((group, sellerIndex) => (group.items ?? []).forEach((line, lineIndex) => {
      if (line.cartLineId) return;
      const path = `sellers.${sellerIndex}.items.${lineIndex}`;
      ids[`${path}.cartLineId`] = newCartLineId();
      unchanged[`${path}.product`] = line.product;
      unchanged[`${path}.cartLineId`] = { $exists: false };
    }));
    if (Object.keys(ids).length === 0) return;
    const written = await Cart.updateOne({ userId, rev: stored.rev ?? null, ...unchanged }, { $set: ids, $inc: { rev: 1 } });
    if (written.matchedCount === 1) return;
  }
}

const serverError = (res: Response, error: unknown) =>
  res.status(500).json({
    success: false,
    message: error instanceof Error ? error.message : 'Server error',
  });

// Populate product fields + seller name/avatar within each seller group
const POPULATE = [
  {
    path: 'sellers.items.product',
    populate: { path: 'sellerId', select: 'firstName lastName avatar' },
  },
];

// @desc  Get current user's cart
// @route GET /api/cart
// @access Private
export const getCart = async (req: AuthRequest, res: Response) => {
  try {
    await ensureLineIds(req.user?.id);
    const cart = await Cart.findOne({ userId: req.user?.id }).populate(POPULATE);

    // Return sellers array so the client can render grouped by seller
    res.json({ success: true, sellers: cart?.sellers ?? [] });
  } catch (error) {
    serverError(res, error);
  }
};

// @desc  Sync entire cart — groups items by sellerId before saving
// @route PUT /api/cart
// @access Private
export const syncCart = async (req: AuthRequest, res: Response) => {
  try {
    const { items } = req.body as {
      items: {
        cartLineId?: string;
        productId: string;
        variantId?: string;
        selectedAttributes?: Record<string, string>;
        price?: number;
        stock?: number;
        image?: string;
        sku?: string;
        discount?: number;
        quantity: number;
        isSelected?: boolean;
      }[];
    };

    // Group by sellerId — batch-fetch all products in one query
    const validItems = (items ?? []).filter(i => i.quantity > 0);
    const productIds = validItems.map(i => i.productId);
    const products = await Product.find({ _id: { $in: productIds } })
      .select('sellerId price')
      .lean<{ _id: mongoose.Types.ObjectId; sellerId?: mongoose.Types.ObjectId; price: number }[]>();
    const productById = new Map(products.map(p => [
      p._id.toString(),
      { sellerId: p.sellerId?.toString() ?? '__unknown__', price: p.price },
    ]));

    const sellerMap = new Map<string, typeof validItems>();
    for (const item of validItems) {
      const sellerKey = productById.get(item.productId)?.sellerId ?? '__unknown__';
      if (!sellerMap.has(sellerKey)) sellerMap.set(sellerKey, []);
      sellerMap.get(sellerKey)!.push(item);
    }

    // The apps send their whole cart on every change, so the server only ever sees the final snapshot. What tells a
    // line from one that was removed and added again inside that snapshot is the id the app made for it
    // (`cartLineId`). The rule is strict, because nothing else can tell the two apart: a pending order placement (see
    // Cart.pendingPlacements) stays with an incoming line only when that line comes with the id of the stored line
    // that holds it, for the same product and variant. A line that comes with an id the server has not stored (a
    // replacement, or an id the app made up for a stored line that had none) is a new line, and so is a line that
    // comes with no usable id: neither inherits anything, and the second gets an id of its own. Read and write are
    // tied by `rev`: an order placement that tags lines in between makes the write miss, and the sync is computed again.
    for (let attempt = 0; attempt < SYNC_ATTEMPTS; attempt += 1) {
      const stored = await Cart.findOne({ userId: req.user?.id }).select('rev sellers').lean();
      const storedLines = (stored?.sellers ?? []).flatMap(group => group.items ?? []);
      const sentIds = new Set<string>();

      const sellers = Array.from(sellerMap.entries()).map(([sellerKey, groupItems]) => ({
        sellerId: sellerKey === '__unknown__' ? null : sellerKey,
        items: groupItems.map(i => {
          let sentId = asCartLineId(i.cartLineId);
          if (sentId && sentIds.has(sentId)) sentId = undefined; // one id names one line
          if (sentId) sentIds.add(sentId);
          const line = sentId
            ? storedLines.find(l => l.cartLineId === sentId && lineKey(String(l.product), l.variantId) === lineKey(i.productId, i.variantId))
            : undefined;
          const pendingPlacements = line?.pendingPlacements?.length ? line.pendingPlacements : undefined;
          return {
            cartLineId: sentId ?? newCartLineId(),
            product: i.productId,
            variantId: i.variantId,
            selectedAttributes: i.selectedAttributes,
            price: i.price ?? productById.get(i.productId)?.price ?? 0,
            stock: i.stock,
            image: i.image,
            sku: i.sku,
            discount: i.discount,
            quantity: i.quantity,
            isSelected: i.isSelected ?? true,
            ...(pendingPlacements ? { pendingPlacements } : {}),
          };
        }),
      }));

      const cart = await Cart.findOneAndUpdate(
        stored ? { userId: req.user?.id, rev: stored.rev ?? null } : { userId: req.user?.id },
        { $set: { sellers }, $inc: { rev: 1 } },
        { upsert: !stored, new: true }
      ).populate(POPULATE).catch(error => (error?.code === 11000 ? null : Promise.reject(error)));
      if (cart) {
        res.json({ success: true, sellers: cart.sellers });
        return;
      }
    }
    res.status(409).json({ success: false, message: 'Your cart changed while it was being saved. Please try again.' });
  } catch (error) {
    serverError(res, error);
  }
};

// @desc  Clear cart
// @route DELETE /api/cart
// @access Private
export const clearCart = async (req: AuthRequest, res: Response) => {
  try {
    await Cart.findOneAndUpdate(
      { userId: req.user?.id },
      { $set: { sellers: [] }, $inc: { rev: 1 } },
      { upsert: true }
    );
    res.json({ success: true });
  } catch (error) {
    serverError(res, error);
  }
};
