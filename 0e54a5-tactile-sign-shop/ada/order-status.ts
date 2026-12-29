// The shopper's view of one order: the public OrderStatus record in the back
// office, read by its own (long, random) id, and the key-checked writes the
// proof page makes. The full Order stays staff only; its address and the
// order key travel only in the shopper's link and this browser.
import { registerDestructor } from '@ember/destroyable';
import { APP_ROOT, realmRoot } from './realm-root';
import { designPicture } from './sign-art';

const SUBMISSIONS_REALM = APP_ROOT;
const OPS_TYPE =
  'application/vnd.api+json;ext="https://boxel.ai/ext/operations"';
const KEYS = 'tactile:order-keys';

// ---- Does this order need a proof? One rule, read by the back office and the shop.
// A large order keeps the proof step: this many signs or more, counted by quantity.
export const PROOF_MIN_SIGNS = 10;
export interface ProofRule {
  needed: boolean;
  // why, for staff and for the shopper
  staff: string;
  shopper: string;
}
// lines: each sign's quantity and logo. override: staff's own choice on the
// order ('ask' = send a proof anyway, 'skip' = print without one), with their reason.
// A staff change to a sign after ordering is not recorded anywhere yet, so
// staff mark that order with 'ask'.
export function proofRule(
  lines: { qty?: number | null; logoSvg?: string | null }[],
  override?: string | null,
  reason?: string | null,
): ProofRule {
  let why = reason ? ` Staff note: ${reason}` : '';
  if (override === 'ask')
    return {
      needed: true,
      staff: `Proof needed: staff asked for one.${why}`,
      shopper: 'We’ll send you a final preview to approve before we print.',
    };
  if (override === 'skip')
    return {
      needed: false,
      staff: `No proof needed: staff chose to skip it.${why}`,
      shopper: 'No final preview needed: we print it as you designed it.',
    };
  if (lines.some((l: any) => l.verdict))
    return {
      needed: true,
      staff: 'Proof needed: the customer has already answered on it.',
      shopper: 'We sent you a final preview to approve before we print.',
    };
  let total = lines.reduce((n, l) => n + (Number(l.qty) || 1), 0);
  let reasonText = lines.some((l) => l.logoSvg)
    ? 'this order has a logo'
    : total >= PROOF_MIN_SIGNS
      ? `this is a large order (${total} signs)`
      : '';
  if (reasonText)
    return {
      needed: true,
      staff: `Proof needed: ${reasonText}.`,
      shopper: 'We’ll send you a final preview to approve before we print.',
    };
  return {
    needed: false,
    staff: 'No proof needed: standard signs, printed as designed.',
    shopper: 'No final preview needed: we print it as you designed it.',
  };
}

const PROOF_STEPS = [
  { label: 'Paid' },
  { label: 'Proof' },
  { label: 'Approved' },
  { label: 'Printing' },
  { label: 'Out for delivery' },
];
const DIRECT_STEPS = [
  { label: 'Paid' },
  { label: 'Printing' },
  { label: 'Out for delivery' },
];
// the shopper never reads the word "proof"
const PREVIEW_STEPS = PROOF_STEPS.map((st) =>
  st.label === 'Proof' ? { label: 'Final preview' } : st,
);
export const ORDER_STEPS = PROOF_STEPS;
const STATUS_STEP: Record<string, number> = {
  paid: 0,
  'proof ready': 1,
  approved: 2,
  printing: 3,
  shipped: 4,
};
export const stepOf = (status: string) => STATUS_STEP[status] ?? 0;
// The steps an order goes through and the one it is at. An order already in
// its proof keeps the proof steps, whatever the rule says now.
export function orderSteps(
  status: string,
  needed: boolean,
  audience: 'staff' | 'shopper' = 'staff',
) {
  if (needed || status === 'proof ready' || status === 'approved')
    return {
      steps: audience === 'shopper' ? PREVIEW_STEPS : PROOF_STEPS,
      current: stepOf(status),
    };
  return {
    steps: DIRECT_STEPS,
    current: status === 'shipped' ? 2 : status === 'printing' ? 1 : 0,
  };
}

// Who acts at each step, and what happens next, in the shopper's words.
export const ORDER_WHO: Record<string, string> = {
  paid: 'Waiting on us',
  'proof ready': 'Waiting on you',
  approved: 'Waiting on us',
  printing: 'Waiting on us',
  shipped: 'Done',
};
export const ORDER_NEXT: Record<string, string> = {
  paid: 'We are preparing a final preview of every sign, usually within one business day. We’ll email you a link when it’s ready, and it also shows on your account and this page.',
  'proof ready':
    'Your final preview is ready. Check each sign, then approve the order. Nothing prints until you do.',
  approved: 'Thanks for approving. Your signs go on the printers next.',
  printing:
    'Your signs are on the printers. We deliver them when they are done.',
  shipped: 'Your signs are out for delivery. We deliver them ourselves.',
};
// the same, for an order that prints without a final preview
// deliveryBy: the day staff expect to deliver (YYYY-MM-DD), once the order is out for delivery
export function nextFor(status: string, needed: boolean, deliveryBy = '') {
  if (status === 'paid' && !needed)
    return 'No final preview needed: we print it as you designed it. Your signs go on the printers next.';
  let day =
    status === 'shipped' && deliveryBy
      ? new Date(`${deliveryBy}T12:00:00`)
      : null;
  if (day && !Number.isNaN(day.getTime()))
    return `Your signs are out for delivery. Expect them on ${day.toLocaleDateString('en-US', { weekday: 'long', month: 'long', day: 'numeric' })}. We deliver them ourselves.`;
  return ORDER_NEXT[status] ?? ORDER_NEXT.paid;
}

// ---- Reaching an order without a link. The order key and the address of the
// public status record both come from the cart's own token, which only the
// shopper's browser, their account and the shop hold. Neither can be worked
// back from the other, and the token itself never leaves those three.
async function digest(text: string): Promise<string> {
  let bytes = new Uint8Array(
    await globalThis.crypto.subtle.digest(
      'SHA-256',
      new TextEncoder().encode(text),
    ),
  );
  return [...bytes].map((b) => b.toString(16).padStart(2, '0')).join('');
}
export const orderKeyFor = (cartToken: string) =>
  digest(`tactile-order-key:${cartToken}`);
// the status record's own name, from the order key: reading it tells nobody the key
export const statusIdFor = async (orderKey: string) =>
  (await digest(`tactile-order-status:${orderKey}`)).slice(0, 40);
// keeps the key in this browser, as opening the full link does, so the proof page can answer
export function rememberOrderKey(id: string, key: string) {
  try {
    let keys = JSON.parse(localStorage.getItem(KEYS) || '{}');
    localStorage.setItem(KEYS, JSON.stringify({ ...keys, [id]: key }));
  } catch {
    // no storage: the proof page then needs the full link
  }
}

// Keeps a page that someone left open in step with the shop: reads again every
// 20 seconds while the page is visible, and when the shopper comes back to it.
export function keepFresh(owner: object, read: () => void, ms = 20_000) {
  if (!globalThis.document) return;
  let tick = () => {
    if (globalThis.document.visibilityState === 'visible') read();
  };
  let timer = globalThis.setInterval(tick, ms);
  globalThis.addEventListener('focus', tick);
  registerDestructor(owner, () => {
    globalThis.clearInterval(timer);
    globalThis.removeEventListener('focus', tick);
  });
}
// ?preview=1: staff looking at the customer's page; nothing on it can be answered
export const isPreview = () =>
  new URLSearchParams(globalThis.location?.search ?? '').get('preview') === '1';

// what a save says when the link's key is not this order's
export const BAD_LINK =
  'This link can’t change this order. Open the link from our latest email again, or find the order in your account.';

export interface StatusLine {
  lineId: string;
  sign: string;
  qty: number;
  verdict: string;
  comment: string;
  // the shop's note about this sign, shown above it
  staffNote: string;
  picture: string;
  detail: string;
}
// What the proof page remembers in this browser about one order, by its
// OrderView id, until the public record catches up (see proof-approval.gts).
export const proofHoldKey = (orderId: string) =>
  `tactile:proof-answers:${orderId}`;
// Whether this browser approved the order and the public record hasn't caught up yet.
export function approvedHere(orderId: string): boolean {
  try {
    return (
      Number(
        JSON.parse(
          globalThis.localStorage?.getItem(proofHoldKey(orderId)) ?? 'null',
        )?.approvedAt,
      ) > 0
    );
  } catch {
    return false;
  }
}

export interface OrderView {
  id: string;
  orderNumber: string;
  status: string;
  orderId: string;
  // the day staff expect to deliver, once the order is out for delivery
  deliveryBy: string;
  lines: StatusLine[];
  proof: ProofRule;
}

// ?id= and ?key= from the address; an id is a plain record name, nothing else
export function orderParams(): { id: string; key: string } {
  let q = new URLSearchParams(globalThis.location?.search ?? '');
  let id = q.get('id') ?? '';
  if (!/^[A-Za-z0-9_-]{8,}$/.test(id)) id = '';
  let key = q.get('key') ?? '';
  // the key is kept in this browser, so the proof link still works without it later
  try {
    let keys = JSON.parse(localStorage.getItem(KEYS) || '{}');
    if (id && key)
      localStorage.setItem(KEYS, JSON.stringify({ ...keys, [id]: key }));
    else if (id) key = keys[id] ?? '';
  } catch {
    // no storage: the key in the address is all there is
  }
  return { id, key };
}

// null: no such order (or no id)
export async function loadOrder(id: string): Promise<OrderView | null> {
  if (!id) return null;
  let response = await globalThis.fetch(
    `${SUBMISSIONS_REALM}OrderStatus/${id}`,
    { headers: { Accept: 'application/vnd.card+json' } },
  );
  if ([401, 403, 404, 410].includes(response.status)) return null;
  if (!response.ok)
    throw new Error(`Your order could not be loaded (${response.status}).`);
  let a = (await response.json())?.data?.attributes ?? {};
  return {
    id,
    orderNumber: a.orderNumber ?? '',
    status: a.status || 'paid',
    orderId: a.orderId ?? '',
    deliveryBy: a.deliveryBy ?? '',
    proof: proofRule((a.lines ?? []) as any[], a.proofOverride),
    lines: ((a.lines ?? []) as any[]).map((l) => ({
      lineId: l.lineId ?? '',
      sign: l.sign || 'Sign',
      qty: Number(l.qty) || 1,
      verdict: l.verdict ?? '',
      comment: l.comment ?? '',
      staffNote: l.staffNote ?? '',
      picture: designPicture(l),
      detail: [
        l.widthIn && l.heightIn ? `${l.widthIn} × ${l.heightIn} in` : '',
        `Quantity ${Number(l.qty) || 1}`,
      ]
        .filter(Boolean)
        .join(' · '),
    })),
  };
}

// One batch: the Order's key-checked operation, then the same change on the
// public record. Either both land or neither does.
async function invoke(
  ops: { name: string; href: string; data: Record<string, unknown> }[],
) {
  let response = await globalThis.fetch(`${await realmRoot()}_operations`, {
    method: 'POST',
    headers: { 'Content-Type': OPS_TYPE, Accept: OPS_TYPE },
    body: JSON.stringify({
      'boxel:operations': ops.map((o) => ({
        op: 'invoke',
        'boxel:name': o.name,
        href: o.href,
        data: o.data,
      })),
    }),
  });
  if (response.ok) return;
  let detail = '';
  try {
    detail = (await response.json())?.errors?.[0]?.detail ?? '';
  } catch {
    // no body
  }
  // a wrong key is refused by the order itself; a visitor's refusal can also come back as 401 or 404
  if (
    [401, 403, 404].includes(response.status) ||
    /not your order/i.test(detail)
  )
    detail = BAD_LINK;
  throw new Error(detail || `That did not save (${response.status}).`);
}

// The shopper's answer goes on the Order only (checked against the order key).
// The public OrderStatus catches up when staff open the order; the proof page
// keeps the answer on screen meanwhile.
export async function saveVerdict(
  o: OrderView,
  key: string,
  lineId: string,
  verdict: 'looks right' | 'change',
  comment: string,
  by: string,
) {
  await invoke([
    {
      name: 'setVerdict',
      href: o.orderId,
      data: {
        orderKey: key,
        lineId,
        verdict,
        comment,
        approvedBy: by,
        approvedAt: new Date().toISOString(),
      },
    },
  ]);
  if (verdict === 'change') await tellShop(o);
}

// Tells the shop the customer answered; a failed email never undoes the answer.
async function tellShop(o: OrderView) {
  try {
    await invoke([{ name: 'emailShop', href: o.orderId, data: {} }]);
  } catch (e) {
    console.warn('shop email not sent', e);
  }
}

// Approves, then asks the shop to email the buyer a confirmation. Answers
// whether the email went; a failed email never undoes the approval.
export async function approveOrder(
  o: OrderView,
  key: string,
  by: string,
): Promise<boolean> {
  await invoke([
    {
      name: 'approve',
      href: o.orderId,
      data: {
        orderKey: key,
        approvedBy: by,
        approvedAt: new Date().toISOString(),
      },
    },
  ]);
  await tellShop(o);
  try {
    await invoke([{ name: 'emailApproval', href: o.orderId, data: {} }]);
    return true;
  } catch (e) {
    console.warn('approval email not sent', e);
    return false;
  }
}
