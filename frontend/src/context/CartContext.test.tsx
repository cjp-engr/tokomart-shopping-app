// @vitest-environment jsdom
import { useEffect } from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { act, render } from '@testing-library/react';
import '../test/dom';
import { CartProvider, useCart } from './CartContext';
import { STORAGE_KEYS } from '../utils/constants';
import type { Product } from '../types/product';

// The web cart's sync with the server (REQ-CART-01, REQ-CART-08). The cart is pushed 600 ms after the last change,
// as one snapshot of the whole cart, so the server never sees a change that was undone inside that window. What it
// needs to tell the line the buyer checked out with from a line added again later is a stable id on every line
// (`cartLineId`): made when the line is added, kept by quantity changes, gone with the line.

const product = {
  id: 'p1', name: 'Mug', description: '', price: 20, category: 'Home', image: '', stock: 10, rating: 0, reviews: 0, createdAt: '', sellerId: 's1',
} as Product;

const serverLine = (extra: Record<string, unknown> = {}) => ({
  product: { _id: 'p1', name: 'Mug', price: 20, stock: 10, category: 'Home', sellerId: 's1' },
  quantity: 3,
  isSelected: true,
  ...extra,
});

// The latest cart API, kept for the test to call (set in an effect, as a component may not write outside itself while rendering).
const probe: { current?: ReturnType<typeof useCart> } = {};
const cart = () => probe.current!;
function Probe() {
  const value = useCart();
  useEffect(() => { probe.current = value; });
  return null;
}

type SyncedLine = { productId: string; quantity: number; cartLineId?: string };
const puts: Array<{ items: SyncedLine[] }> = [];

/** The server: answers the first load with these lines, and records every PUT. */
function serverHolds(lines: unknown[] | null) {
  vi.stubGlobal('fetch', vi.fn(async (_url: string, init?: { method?: string; body?: string }) => {
    if (init?.method === 'PUT') {
      puts.push(JSON.parse(init.body ?? '{}'));
      return { ok: true, json: async () => ({ success: true, sellers: [] }) };
    }
    if (lines === null) return { ok: false, json: async () => ({}) };
    return { ok: true, json: async () => ({ success: true, sellers: [{ sellerId: 's1', items: lines }] }) };
  }));
}

async function mount() {
  render(<CartProvider><Probe /></CartProvider>);
  await act(async () => { await vi.advanceTimersByTimeAsync(0); }); // the load from the server settles
}

/** Lets the 600 ms debounce run out. */
const debounce = () => act(async () => { await vi.advanceTimersByTimeAsync(600); });

describe('the web cart sync', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    localStorage.clear();
    localStorage.setItem(STORAGE_KEYS.AUTH_TOKEN, 'test-token');
    puts.length = 0;
  });
  afterEach(() => {
    vi.useRealTimers();
    vi.unstubAllGlobals();
  });

  it('sends a line that was removed and added again inside the debounce as a new line, with its new quantity', async () => {
    serverHolds([serverLine({ cartLineId: 'line-original' })]);
    await mount();

    act(() => cart().removeFromCart('p1'));
    act(() => cart().addToCart(product, 1));
    await debounce();

    // Only the final snapshot reaches the server: one PUT, the same product, one unit.
    expect(puts).toHaveLength(1);
    expect(puts[0].items).toHaveLength(1);
    expect(puts[0].items[0]).toMatchObject({ productId: 'p1', quantity: 1 });
    expect(puts[0].items[0].cartLineId).toEqual(expect.any(String));
    expect(puts[0].items[0].cartLineId).not.toBe('line-original');
  });

  it('keeps the id of the line when only its quantity changes', async () => {
    serverHolds([serverLine({ cartLineId: 'line-original' })]);
    await mount();

    act(() => cart().updateQuantity('p1', 5));
    await debounce();

    expect(puts).toHaveLength(1);
    expect(puts[0].items[0]).toMatchObject({ productId: 'p1', quantity: 5, cartLineId: 'line-original' });
  });

  it('keeps the id of the line when more of the same product is added to it', async () => {
    serverHolds([serverLine({ cartLineId: 'line-original' })]);
    await mount();

    act(() => cart().addToCart(product, 2));
    await debounce();

    expect(puts[0].items[0]).toMatchObject({ productId: 'p1', quantity: 5, cartLineId: 'line-original' });
  });

  it('gives every line its own id, and a different one each time a line is added again', async () => {
    serverHolds([]);
    await mount();
    const other = { ...product, id: 'p2', name: 'Plate' } as Product;

    act(() => cart().addToCart(product, 1));
    act(() => cart().addToCart(other, 1));
    await debounce();
    const [first, second] = puts[0].items.map(line => line.cartLineId);
    expect(first && second && first !== second).toBe(true);

    act(() => cart().removeFromCart('p1'));
    await debounce();
    act(() => cart().addToCart(product, 1));
    await debounce();
    const again = puts[2].items.find(line => line.productId === 'p1')!.cartLineId;
    expect(again).toEqual(expect.any(String));
    expect(again).not.toBe(first);
  });

  it('does not make up an id for a line the server holds without one: the server makes the ids of lines it saved earlier', async () => {
    serverHolds([serverLine()]);
    await mount();

    act(() => cart().updateQuantity('p1', 2));
    await debounce();

    // An id made here would be one the server never saw, and the server would not accept it for a line it already has.
    expect(puts[0].items[0]).toMatchObject({ productId: 'p1', quantity: 2 });
    expect(puts[0].items[0].cartLineId).toBeUndefined();
  });

  it('keeps the ids of the lines the server returned, for the sync and for the checkout that follows', async () => {
    serverHolds([serverLine({ cartLineId: 'line-from-server' })]);
    await mount();

    expect(cart().cart.items.map(line => line.cartLineId)).toEqual(['line-from-server']);
  });

  it('keeps the id of a line saved in the browser across a reload, and does not invent one for a line saved without it', async () => {
    serverHolds(null); // the server cannot be reached: the saved copy is all there is
    const other = { ...product, id: 'p2', name: 'Plate' } as Product;
    localStorage.setItem(STORAGE_KEYS.CART_DATA, JSON.stringify([
      { cartLineId: 'line-saved', product, quantity: 2, isSelected: true },
      { product: other, quantity: 1, isSelected: true },
    ]));

    await mount();
    await debounce();
    expect(puts[0].items.map(line => line.cartLineId)).toEqual(['line-saved', undefined]);

    // A reload: a new provider reads the copy this one saved.
    puts.length = 0;
    document.body.innerHTML = '';
    await mount();
    await debounce();
    expect(puts[0].items.map(line => line.cartLineId)).toEqual(['line-saved', undefined]);
  });
});
