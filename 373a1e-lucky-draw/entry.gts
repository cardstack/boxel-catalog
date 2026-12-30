import { CardDef } from '@cardstack/base/card-api';
import TicketIcon from '@cardstack/boxel-icons/ticket';

// The base every event's entry extends. A draw counts every entry of its
// configured type in its entries realm.
export class Entry extends CardDef {
  static displayName = 'Entry';
  static icon = TicketIcon;
}
