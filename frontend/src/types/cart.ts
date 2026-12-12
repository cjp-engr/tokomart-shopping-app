import type { Product } from './product';

export interface SelectedVariant {
  _id?: string;
  attributes: Record<string, string>;
  price: number;
  stock: number;
  sku?: string;
  discount?: number;
  image?: string;
  /** Stable composite key: "Attr1:Val1|Attr2:Val2" (sorted) */
  key: string;
}

export interface CartItem {
  /**
   * Cart lines only: the id of this line in the cart, made when the line is added and sent with every sync. The
   * server uses it to tell the line the buyer checked out with from one added again later (see
   * docs/features/cart-checkout/order-placement-recovery.md). Quantity changes keep it; removing the line ends it.
   */
  cartLineId?: string;
  /** Order lines only: the id of this line in the order, used to match refunds to items. */
  lineId?: string;
  product: Product;
  quantity: number;
  sellerId?: string;
  sellerName?: string;
  selectedVariant?: SelectedVariant;
  isSelected: boolean;
}

export interface Cart {
  items: CartItem[];
  totalItems: number;
  subtotal: number;
  tax: number;
  shipping: number;
  total: number;
}
