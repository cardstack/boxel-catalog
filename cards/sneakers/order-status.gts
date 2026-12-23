import { StringField } from '@cardstack/base/card-api';
import enumField from '@cardstack/base/enum';
import ReceiptIcon from '@cardstack/boxel-icons/receipt';
import {
  canTransition,
  nextStatuses,
  statusAtom,
  statusEmbedded,
  type StatusOption,
} from '@cardstack/catalog/fields/status/status';

export type OrderStatus =
  | 'pending-payment'
  | 'paid'
  | 'shipped'
  | 'authenticating'
  | 'delivered'
  | 'completed'
  | 'disputed'
  | 'refunded';

const ORDER_STATUS_OPTIONS: StatusOption[] = [
  {
    value: 'pending-payment',
    label: 'Pending payment',
    hue: 'slate',
    meaning: 'Placed, but the buyer has not paid yet. Nothing is held.',
  },
  {
    value: 'paid',
    label: 'Paid',
    hue: 'blue',
    holds: true,
    meaning:
      'Funds are held in escrow. The seller owes a shipment; the platform owes a refund if anything fails.',
  },
  {
    value: 'shipped',
    label: 'Shipped',
    hue: 'purple',
    holds: true,
    meaning: 'In transit to the authentication centre, not to the buyer.',
  },
  {
    value: 'authenticating',
    label: 'Authenticating',
    hue: 'amber',
    holds: true,
    meaning:
      'Received and under inspection. The verdict decides whether this completes or refunds.',
  },
  {
    value: 'delivered',
    label: 'Delivered',
    hue: 'teal',
    holds: true,
    meaning: 'With the buyer, awaiting their confirmation.',
  },
  {
    value: 'completed',
    label: 'Completed',
    hue: 'green',
    terminal: true,
    holds: true,
    meaning: 'Buyer confirmed. Funds released to the seller.',
  },
  {
    value: 'disputed',
    label: 'Disputed',
    hue: 'orange',
    holds: true,
    meaning: 'Someone has raised a problem. Funds stay held until resolved.',
  },
  {
    value: 'refunded',
    label: 'Refunded',
    hue: 'red',
    terminal: true,
    holds: true,
    meaning: 'Money returned to the buyer. The item goes back to the seller.',
  },
];

const OrderStatusEnum = enumField(StringField, {
  displayName: 'Order Status',
  icon: ReceiptIcon,
  options: ORDER_STATUS_OPTIONS,
});

export class OrderStatusField extends OrderStatusEnum {
  static statusOptions = ORDER_STATUS_OPTIONS;
  // The edges that are ABSENT carry as much meaning as the ones present:
  //
  //   * Nothing returns to `pending-payment`. Un-charging a card is a refund,
  //     which is its own terminal state with its own money movement.
  //   * `completed` leads nowhere. Once funds are released the platform no
  //     longer holds anything, so there is nothing left for this graph to move;
  //     a later problem is a new dispute record, not an edit to this one.
  //   * `refunded` leads nowhere for the same reason, in the other direction.
  //   * `authenticating → delivered` is the pass: the item passed
  //     authentication and its buyer leg arrived. A failed check is
  //     `authenticating → refunded`, which refunds the buyer and returns the
  //     item, so a fake never reaches the buyer.
  //   * Every money-holding state can reach `disputed`, because a problem can
  //     surface at any point while funds are held.
  static statusTransitions: Record<string, string[]> = {
    'pending-payment': ['paid', 'refunded'],
    paid: ['shipped', 'disputed', 'refunded'],
    shipped: ['authenticating', 'disputed', 'refunded'],
    authenticating: ['delivered', 'refunded', 'disputed'],
    delivered: ['completed', 'disputed'],
    disputed: ['completed', 'refunded'],
    completed: [],
    refunded: [],
  };
  static embedded = statusEmbedded(ORDER_STATUS_OPTIONS);
  static atom = statusAtom(ORDER_STATUS_OPTIONS);
}

/** Re-exported so a command can ask permission without importing the field. */
export function canOrderTransition(from?: string | null, to?: string | null) {
  return canTransition(OrderStatusField, from, to);
}

/** What an action menu should offer for the current state. */
export function nextOrderStatuses(from?: string | null) {
  return nextStatuses(OrderStatusField, from);
}
