import { randomUUID } from 'node:crypto';

export const CART_LINE_ID_MAX_LENGTH = 64;

/**
 * A cart line id is any non-empty string of at most 64 characters: the apps make one when they add a line, the
 * server makes one for a line that has none. Anything else is treated as if no id had been sent.
 */
export const asCartLineId = (value: unknown): string | undefined =>
  typeof value === 'string' && value.length > 0 && value.length <= CART_LINE_ID_MAX_LENGTH ? value : undefined;

export const newCartLineId = (): string => randomUUID();
