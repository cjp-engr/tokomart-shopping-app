import React, { createContext, useContext, useState, useEffect, useCallback, useRef, type ReactNode } from 'react';
import type { Cart, CartItem, SelectedVariant } from '../types/cart';
import type { Product } from '../types/product';
import { STORAGE_KEYS } from '../utils/constants';
import { addLine, buildCartKey, calculateCartTotals, cartItemKey, setLineQuantity, setLineSelected, staleCartKeys, stockOf } from '../utils/cartRules';
import storageService from '../services/storageService';
import { API_ENDPOINTS, getHeaders } from '../config/api';

interface CartContextType {
  cart: Cart;
  addToCart: (product: Product, quantity?: number, selectedVariant?: SelectedVariant) => void;
  removeFromCart: (productId: string, variantKey?: string) => void;
  updateQuantity: (productId: string, quantity: number, variantKey?: string) => void;
  setItemSelected: (productId: string, isSelected: boolean, variantKey?: string) => void;
  clearCart: () => void;
  getItemQuantity: (productId: string, variantKey?: string) => number;
  validateCart: () => Promise<number>;
  syncCart: () => Promise<CartItem[]>;
}

const CartContext = createContext<CartContextType | undefined>(undefined);

// eslint-disable-next-line react-refresh/only-export-components -- context hook is colocated with its provider
export const useCart = () => {
  const context = useContext(CartContext);
  if (!context) {
    throw new Error('useCart must be used within CartProvider');
  }
  return context;
};

interface CartProviderProps {
  children: ReactNode;
}

// The cart rules live in utils/cartRules.ts (pure, tested); the pages still import the key builder from here.
// eslint-disable-next-line react-refresh/only-export-components -- re-export of a pure helper used alongside the cart provider
export { buildCartKey };

const getAuthToken = () => localStorage.getItem(STORAGE_KEYS.AUTH_TOKEN);

// Push current cart items to backend (best-effort, non-blocking)
const syncToBackend = (items: CartItem[]) => {
  const token = getAuthToken();
  if (!token) return;
  fetch(API_ENDPOINTS.CART, {
    method: 'PUT',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
    body: JSON.stringify({
      items: items.map(i => ({
        cartLineId: i.cartLineId,
        productId: i.product.id,
        variantId: i.selectedVariant?._id,
        selectedAttributes: i.selectedVariant?.attributes,
        price: i.selectedVariant?.price ?? i.product.price,
        stock: i.selectedVariant?.stock ?? i.product.stock,
        image: i.selectedVariant?.image ?? i.product.image,
        sku: i.selectedVariant?.sku ?? i.product.sku,
        discount: i.selectedVariant?.discount,
        quantity: i.quantity,
        isSelected: i.isSelected,
      })),
    }),
  }).catch(() => {});
};

// Fetch cart from backend and map to CartItem[]
const loadFromBackend = async (): Promise<CartItem[] | null> => {
  const token = getAuthToken();
  if (!token) return null;
  try {
    const res = await fetch(API_ENDPOINTS.CART, {
      headers: { Authorization: `Bearer ${token}` },
    });
    if (!res.ok) return null;
    const data = await res.json();
    if (!data.success) return null;

    const items: CartItem[] = [];
    for (const seller of data.sellers ?? []) {
      const sellerIdStr =
        seller.sellerId?._id?.toString() ?? seller.sellerId?.toString() ?? '__unknown__';
      // seller.sellerId is a raw ObjectId string (not populated); read name from the product's populated sellerId
      const populatedSeller = seller.items?.[0]?.product?.sellerId;
      const sellerName = populatedSeller?.firstName
        ? `${populatedSeller.firstName} ${populatedSeller.lastName ?? ''}`.trim()
        : '';

      for (const entry of seller.items ?? []) {
        const p = entry.product;
        if (!p) continue;

        // Reconstruct selectedVariant from stored cart data
        let selectedVariant: import('../types/cart').SelectedVariant | undefined;
        if (entry.variantId && entry.selectedAttributes) {
          const attrs: Record<string, string> =
            entry.selectedAttributes && typeof entry.selectedAttributes === 'object'
              ? { ...entry.selectedAttributes }
              : {};
          const key = Object.entries(attrs)
            .sort(([a], [b]) => a.localeCompare(b))
            .map(([k, v]) => `${k}:${v}`)
            .join('|');
          // Fall back to current product variant data if discount wasn't stored in cart
          const productVariant = Array.isArray(p.variants)
            ? p.variants.find((v: { _id?: unknown; discount?: number }) =>
                v._id?.toString() === entry.variantId?.toString())
            : undefined;
          selectedVariant = {
            _id: entry.variantId,
            attributes: attrs,
            price: entry.price ?? p.price ?? 0,
            stock: entry.stock ?? p.stock ?? 0,
            sku: entry.sku,
            discount: entry.discount ?? productVariant?.discount,
            image: entry.image
              ?? productVariant?.images?.[0]
              ?? (productVariant as { image?: string } | undefined)?.image,
            key,
          };
        }

        items.push({
          // The server stores an id for every line before it answers, including lines saved before ids existed. A line
          // that comes without one is kept without one: an id made here would be one the server never saw.
          cartLineId: typeof entry.cartLineId === 'string' && entry.cartLineId ? entry.cartLineId : undefined,
          product: {
            id: p._id?.toString() ?? p.id,
            name: p.name ?? '',
            description: p.description ?? '',
            price: p.price ?? 0,
            category: p.category ?? '',
            image: p.images?.[0] ?? p.image ?? '',
            images: p.images ?? [],
            stock: p.stock ?? 0,
            rating: p.rating ?? 0,
            reviews: p.reviewCount ?? p.reviews ?? 0,
            sellerId: sellerIdStr,
            sellerName,
            createdAt: p.createdAt ?? '',
            discount: p.discount,
            shippingOptions: p.shippingOptions,
            shippingFee: p.shippingFee,
            shippingFeeAmounts: p.shippingFeeAmounts,
          },
          quantity: entry.quantity,
          selectedVariant,
          isSelected: entry.isSelected ?? true,
        });
      }
    }
    return items;
  } catch {
    return null;
  }
};

export const CartProvider: React.FC<CartProviderProps> = ({ children }) => {
  const [cart, setCart] = useState<Cart>(() => {
    // The saved copy keeps each line's id (and a line saved without one stays without), so a reload does not change them.
    const saved = storageService.get<CartItem[]>(STORAGE_KEYS.CART_DATA);
    return calculateCartTotals(saved || []);
  });

  // Track whether the current cart state came from a backend load so we don't
  // immediately re-sync it back before the items settle.
  const skipNextSync = useRef(false);
  const cartItemsRef = useRef(cart.items);

  // Keep ref in sync so syncCart fallback is never stale
  useEffect(() => {
    cartItemsRef.current = cart.items;
  }, [cart.items]);

  // Persist to localStorage on every change
  useEffect(() => {
    storageService.set(STORAGE_KEYS.CART_DATA, cart.items);
  }, [cart.items]);

  // Sync to backend on every cart change (debounced 600 ms)
  useEffect(() => {
    if (skipNextSync.current) {
      skipNextSync.current = false;
      return;
    }
    const timer = setTimeout(() => syncToBackend(cart.items), 600);
    return () => clearTimeout(timer);
  }, [cart.items]);

  // On mount: if the user is already logged in, load their cart from the backend
  useEffect(() => {
    loadFromBackend().then(items => {
      if (items !== null) {
        skipNextSync.current = true;
        setCart(calculateCartTotals(items));
        storageService.set(STORAGE_KEYS.CART_DATA, items);
      }
    });
  }, []);

  // Auth event handlers
  useEffect(() => {
    const handleLoad = async () => {
      const items = await loadFromBackend();
      if (items !== null) {
        skipNextSync.current = true;
        setCart(calculateCartTotals(items));
        storageService.set(STORAGE_KEYS.CART_DATA, items);
      }
    };

    const handleClear = () => {
      // Skip the next sync so clearing local state does NOT overwrite
      // the backend cart — the user's items must survive logout.
      skipNextSync.current = true;
      setCart(calculateCartTotals([]));
    };

    window.addEventListener('cart:load', handleLoad);
    window.addEventListener('cart:clear', handleClear);
    return () => {
      window.removeEventListener('cart:load', handleLoad);
      window.removeEventListener('cart:clear', handleClear);
    };
  }, []);

  const addToCart = (product: Product, quantity: number = 1, selectedVariant?: SelectedVariant) => {
    setCart(prevCart => calculateCartTotals(addLine(prevCart.items, product, quantity, selectedVariant)));
  };

  const removeFromCart = (productId: string, variantKey?: string) => {
    const key = buildCartKey(productId, variantKey);
    setCart(prev => calculateCartTotals(prev.items.filter(i => cartItemKey(i) !== key)));
  };

  const updateQuantity = (productId: string, quantity: number, variantKey?: string) => {
    if (quantity <= 0) { removeFromCart(productId, variantKey); return; }
    setCart(prev => calculateCartTotals(setLineQuantity(prev.items, productId, quantity, variantKey)));
  };

  const setItemSelected = (productId: string, isSelected: boolean, variantKey?: string) => {
    setCart(prev => calculateCartTotals(setLineSelected(prev.items, productId, isSelected, variantKey)));
  };

  const clearCart = () => setCart(calculateCartTotals([]));

  const syncCart = useCallback(async (): Promise<CartItem[]> => {
    const items = await loadFromBackend();
    if (items !== null) {
      skipNextSync.current = true;
      setCart(calculateCartTotals(items));
      storageService.set(STORAGE_KEYS.CART_DATA, items);
      return items;
    }
    return cartItemsRef.current;
  }, []);

  const getItemQuantity = (productId: string, variantKey?: string) => {
    const key = buildCartKey(productId, variantKey);
    return cart.items.find(i => cartItemKey(i) === key)?.quantity ?? 0;
  };

  const validateCart = useCallback(async (): Promise<number> => {
    const items = storageService.get<CartItem[]>(STORAGE_KEYS.CART_DATA) ?? [];
    if (items.length === 0) return 0;

    const results = await Promise.allSettled(
      items.map(item =>
        fetch(API_ENDPOINTS.PRODUCT(item.product.id), { headers: getHeaders() })
          .then(async r => {
            if (!r.ok) return { id: item.product.id, remove: true };
            const data = await r.json();
            const p = data.product ?? data;
            const stock = stockOf(p, item.selectedVariant?._id);
            return { id: item.product.id, variantKey: item.selectedVariant?.key, remove: stock <= 0 };
          })
          .catch(() => ({ id: item.product.id, variantKey: undefined, remove: true }))
      )
    );

    const staleItems = results
      .filter(r => r.status === 'fulfilled' && r.value.remove)
      .map(r => (r as PromiseFulfilledResult<{ id: string; variantKey?: string; remove: boolean }>).value);

    if (staleItems.length === 0) return 0;

    const staleKeys = staleCartKeys(staleItems);
    setCart(prev => calculateCartTotals(
      prev.items.filter(i => !staleKeys.has(cartItemKey(i)))
    ));
    return staleItems.length;
  }, []);

  return (
    <CartContext.Provider
      value={{ cart, addToCart, removeFromCart, updateQuantity, setItemSelected, clearCart, getItemQuantity, validateCart, syncCart }}
    >
      {children}
    </CartContext.Provider>
  );
};
