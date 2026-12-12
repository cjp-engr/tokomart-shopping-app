import mongoose, { Schema, Document } from 'mongoose';

/**
 * One row per `createOrders` call: the durable plan of what that call may take (stock, sold count, coupon uses)
 * and which draft orders it may create, so a restart can finish or undo it. See orderPlacement.ts.
 *
 *  - reserving:    the request is taking stock and creating draft orders. A restart undoes it.
 *  - committed:    every order exists and every reservation is held. A restart publishes the drafts.
 *  - rolling_back: the placement is being undone; retried until nothing is left to give back.
 *  - placed / rolled_back: finished.
 *  - needs_support: undoing or publishing kept failing; a person has to look (see `lastError`).
 */
export const ORDER_PLACEMENT_STATUSES = ['reserving', 'committed', 'rolling_back', 'placed', 'rolled_back', 'needs_support'] as const;
export type OrderPlacementStatus = typeof ORDER_PLACEMENT_STATUSES[number];

export interface IPlacementLine {
  /** Marker written on the product in the same update that takes the stock. */
  key: string;
  productId: mongoose.Types.ObjectId;
  variantId?: string;
  quantity: number;
  /**
   * The cart line the buyer checked this item out from, as the app named it in the order. Only a line with this id
   * (and this product and variant) is tagged and cleaned up afterwards; an item without one leaves the cart alone.
   */
  cartLineId?: string;
}

export interface IPlacementCoupon {
  /** Marker written on the coupon in the same update that takes one use. */
  key: string;
  code: string;
  sellerId: mongoose.Types.ObjectId;
}

export interface IOrderPlacement extends Document {
  userId: mongoose.Types.ObjectId;
  status: OrderPlacementStatus;
  lines: IPlacementLine[];
  coupons: IPlacementCoupon[];
  /** Ids of the draft orders, chosen before the first one is created. */
  orderIds: mongoose.Types.ObjectId[];
  /** Last sign of life of whoever works on this row; a row whose heartbeat is old belongs to a dead request. */
  heartbeatAt: Date;
  attempts: number;
  lastError?: { message: string; at: Date };
  finishedAt?: Date;
  createdAt: Date;
  updatedAt: Date;
}

const OrderPlacementSchema = new Schema<IOrderPlacement>({
  userId: { type: Schema.Types.ObjectId, ref: 'User', required: true },
  status: { type: String, enum: ORDER_PLACEMENT_STATUSES, required: true, default: 'reserving' },
  lines: {
    type: [new Schema({
      key: { type: String, required: true },
      productId: { type: Schema.Types.ObjectId, ref: 'Product', required: true },
      variantId: { type: String },
      quantity: { type: Number, required: true, min: 1 },
      cartLineId: { type: String },
    }, { _id: false })],
    default: [],
  },
  coupons: {
    type: [new Schema({
      key: { type: String, required: true },
      code: { type: String, required: true },
      sellerId: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    }, { _id: false })],
    default: [],
  },
  orderIds: { type: [Schema.Types.ObjectId], default: [] },
  heartbeatAt: { type: Date, required: true, default: () => new Date() },
  attempts: { type: Number, required: true, default: 0, min: 0 },
  lastError: { message: String, at: Date },
  finishedAt: { type: Date },
}, { timestamps: true });

// The recovery sweep looks for unfinished rows whose heartbeat is old.
OrderPlacementSchema.index({ status: 1, heartbeatAt: 1 });
// Finished rows are kept for two weeks as a record, then removed.
OrderPlacementSchema.index({ finishedAt: 1 }, { expireAfterSeconds: 14 * 24 * 60 * 60 });

export default mongoose.model<IOrderPlacement>('OrderPlacement', OrderPlacementSchema);
