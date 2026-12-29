// Written by the back office's Stripe desk each time it creates or checks
// Prices: the shop's Stripe Prices by lookup key (a variant SKU or an add-on
// key from pricing.ts). Don't edit by hand.
export const STRIPE_PRICES: Record<string, { id: string; amount: number }> = {};
