import mongoose, { Schema, Document } from 'mongoose';

export interface ICartItem {
  /**
   * Made by the app when it adds the line and sent back on every sync (see cartController.syncCart): the same id is
   * the same line, a line removed and added again has a new one. This is what lets a pending order placement find
   * the line it bought even when the app only ever sends the final snapshot of the cart.
   */
  cartLineId?: string;
  product: mongoose.Types.ObjectId;
  variantId?: string;
  selectedAttributes?: Map<string, string>;
  price: number;
  stock?: number;
  image?: string;
  sku?: string;
  discount?: number;
  quantity: number;
  isSelected: boolean;
  /**
   * Order placements that bought this line and have not taken their quantity out of it yet (see orderPlacement.ts).
   * The token is what tells the line the buyer checked out with from a line added later: PUT /api/cart carries it
   * over to the line with the same product and variant that is stored, a removed line takes it along, and a line
   * added again starts without it. Never sent to the apps.
   */
  pendingPlacements?: mongoose.Types.ObjectId[];
}

export interface ICartSeller {
  sellerId: mongoose.Types.ObjectId | null;
  items: ICartItem[];
}

export interface ICart extends Document {
  userId: mongoose.Types.ObjectId;
  sellers: ICartSeller[];
  /** Bumped by every write that changes lines or their tokens, so PUT /api/cart can tell its read went stale. */
  rev?: number;
  updatedAt: Date;
}

const CartItemSchema = new Schema<ICartItem>({
  cartLineId: { type: String },
  product: { type: Schema.Types.ObjectId, ref: 'Product', required: true },
  variantId: { type: String },
  selectedAttributes: { type: Map, of: String },
  price: { type: Number, required: true, default: 0 },
  stock: { type: Number },
  image: { type: String },
  sku: { type: String },
  discount: { type: Number },
  quantity: { type: Number, required: true, min: 1, default: 1 },
  isSelected: { type: Boolean, required: true, default: true },
  pendingPlacements: { type: [Schema.Types.ObjectId], default: undefined },
}, {
  _id: false,
  // Internal bookkeeping: the apps get the line, not the tokens.
  toJSON: { transform: (_doc, ret) => { delete (ret as { pendingPlacements?: unknown }).pendingPlacements; return ret; } },
  toObject: { transform: (_doc, ret) => { delete (ret as { pendingPlacements?: unknown }).pendingPlacements; return ret; } },
});

const CartSellerSchema = new Schema<ICartSeller>({
  sellerId: { type: Schema.Types.ObjectId, ref: 'User', default: null },
  items: [CartItemSchema],
}, { _id: false });

const CartSchema = new Schema<ICart>({
  userId: { type: Schema.Types.ObjectId, ref: 'User', required: true, unique: true },
  sellers: [CartSellerSchema],
  rev: { type: Number },
}, { timestamps: true });

export default mongoose.model<ICart>('Cart', CartSchema);
