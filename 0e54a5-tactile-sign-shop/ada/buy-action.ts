// The one main action of a made-to-order sign's buy box, from where the design
// is: Make your own's button and its phone bar both read it, and
// buy-action.test.gts walks every case.
//
// A design opened from the cart and not changed only shows the cart: adding it
// again would make a second line. Changed words, colors or logo keep the price
// (cart.ts PRICE_RULE), so it updates its line; a new size needs a new price first.

export type BuyAction =
  | 'preview'
  | 'type'
  | 'fix'
  | 'update'
  | 'view'
  | 'add'
  | 'wait'
  | 'ask';

export interface BuyState {
  // the shop's owner, previewing: buying happens on the live shop
  owner: boolean;
  empty: boolean;
  // an ADA check fails
  blocked: boolean;
  // the revision on screen has a confirmed price
  priced: boolean;
  // a price was asked for this revision and isn't set yet
  waiting: boolean;
  // opened from a cart line that is still in the cart
  inCart: boolean;
  // what is on screen differs from that cart line
  changed: boolean;
}

export function buyAction(s: BuyState): BuyAction {
  if (s.owner) return 'preview';
  if (s.empty) return 'type';
  if (s.blocked) return 'fix';
  if (s.priced) return s.inCart ? (s.changed ? 'update' : 'view') : 'add';
  return s.waiting ? 'wait' : 'ask';
}
