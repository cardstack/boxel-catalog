import { realmURL } from '@cardstack/runtime-common';
import { onSite } from './routes';

// Where a page's state lives: the card, for someone who may edit it (the shop
// owner), or this browser, for someone who may not (a shopper on the published
// site, which admits no writes).
export function isBrowserCopy(model: any, context: any): boolean {
  let answer = context?.canInvoke?.('update', model);
  if (answer !== undefined) return answer === false;
  // Before the realm answers: no one signs in on the site, so a page there
  // starts as a browser copy.
  let realm = model?.[realmURL]?.href;
  return onSite(realm);
}

// the shop owner: may edit the card, so sees the owner view, never a shopper's cart
export function isShopOwner(model: any, context: any): boolean {
  return !isBrowserCopy(model, context);
}
