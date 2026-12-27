import { StringField } from '@cardstack/base/card-api';
import enumField from '@cardstack/base/enum';
import CircleDotIcon from '@cardstack/boxel-icons/circle-dot';
import {
  canTransition,
  nextStatuses,
  statusAtom,
  statusEmbedded,
  type StatusOption,
} from '@cardstack/catalog/fields/status/status';

// Payment Status — where an invoice's money stands, built on the catalog's
// Status block so the graph below says which moves are legal. Invoice also
// exports it under the invoice-side name `InvoiceStatusField`. `overdue` is
// deliberately NOT one of the stored options — it stays
// a derived field on Invoice (`isOverdue`/`displayStatus`), because overdue
// is what "unpaid past the due date" looks like, not a state anyone sets.
// Storing it would let a stored flag disagree with the dates it is derived
// from.

const PAYMENT_STATUS_OPTIONS: StatusOption[] = [
  {
    value: 'draft',
    hue: 'slate',
    meaning: 'Not yet sent to the customer.',
  },
  { value: 'sent', hue: 'blue', meaning: 'Delivered, not yet opened.' },
  { value: 'viewed', hue: 'purple', meaning: 'Customer has opened it.' },
  {
    value: 'partial',
    hue: 'amber',
    meaning: 'Some payments recorded, balance remains.',
  },
  {
    value: 'paid',
    hue: 'green',
    terminal: true,
    holds: true,
    meaning: 'Fully paid. Nothing further happens on this record.',
  },
  {
    value: 'void',
    hue: 'red',
    terminal: true,
    holds: true,
    meaning: 'Cancelled. A correction is a new invoice, not an edit.',
  },
  // ---- AP (buy-side) leg. A vendor invoice arrives 'received' rather
  // than being drafted, runs the three-way match, and only a clean or
  // fully resolved match can reach payment.
  {
    value: 'received',
    hue: 'slate',
    meaning: "Vendor's invoice recorded, match not yet run.",
  },
  {
    value: 'matching',
    hue: 'blue',
    meaning: 'Being compared line-by-line against PO and receipts.',
  },
  {
    value: 'matched',
    hue: 'green',
    meaning: 'Every line clean within tolerance.',
  },
  {
    value: 'exception',
    hue: 'red',
    meaning: 'At least one line has an unresolved variance — payment blocked.',
  },
  {
    value: 'approved-for-payment',
    hue: 'green',
    meaning: 'Match clean or all variances resolved; payment may proceed.',
  },
];

const PaymentStatusEnum = enumField(StringField, {
  displayName: 'Payment Status',
  icon: CircleDotIcon,
  options: PAYMENT_STATUS_OPTIONS,
});

export class PaymentStatusField extends PaymentStatusEnum {
  static statusOptions = PAYMENT_STATUS_OPTIONS;
  static statusTransitions: Record<string, string[]> = {
    draft: ['sent', 'void'],
    sent: ['viewed', 'partial', 'paid', 'void'],
    viewed: ['partial', 'paid', 'void'],
    partial: ['paid', 'void'],
    received: ['matching', 'void'],
    matching: ['matched', 'exception', 'void'],
    exception: ['matching', 'void'],
    // A matched invoice whose lines, PO or receipts change goes back into the
    // match.
    matched: ['approved-for-payment', 'matching', 'void'],
    'approved-for-payment': ['partial', 'paid', 'void'],
  };
  static embedded = statusEmbedded(PAYMENT_STATUS_OPTIONS);
  static atom = statusAtom(PAYMENT_STATUS_OPTIONS);
}

export { canTransition, nextStatuses };

/**
 * The shortest legal walk from one status to another through the graph above,
 * excluding the start: `['matching', 'matched']` from 'received' to
 * 'matched'. `undefined` when the graph has no way there. Commands walk it
 * rather than restating the graph.
 */
export function statusPath(
  from: string | undefined | null,
  to: string,
): string[] | undefined {
  if (!from) {
    return undefined;
  }
  if (from === to) {
    return [];
  }
  let previous = new Map<string, string>([[from, '']]);
  let queue = [from];
  while (queue.length) {
    let at = queue.shift()!;
    // The graph itself, not nextStatuses: a status with no edges (paid, void)
    // has nowhere to go.
    for (let next of PaymentStatusField.statusTransitions?.[at] ?? []) {
      if (previous.has(next)) {
        continue;
      }
      previous.set(next, at);
      if (next === to) {
        let path = [next];
        for (let p = at; p !== from; p = previous.get(p)!) {
          path.unshift(p);
        }
        return path;
      }
      queue.push(next);
    }
  }
  return undefined;
}
