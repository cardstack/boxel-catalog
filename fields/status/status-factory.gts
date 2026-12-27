import { StringField } from 'https://cardstack.com/base/card-api';
import enumField from 'https://cardstack.com/base/enum';
import CircleDotIcon from '@cardstack/boxel-icons/circle-dot';

import { statusAtom, statusEmbedded, type StatusFieldConfig } from './status';

/**
 * Builds a status field bound to one lifecycle, for realms whose cards already
 * call it. Don't call it in a new definition: a class that a function returns
 * can't be read from its source, so every card that holds one can only be
 * indexed in a browser. Call `enumField` directly and extend the result:
 *
 * ```ts
 * const TICKET_STATUSES: StatusOption[] = [
 *   { value: 'Open', hue: 'teal' },
 *   { value: 'Resolved', hue: 'green', terminal: true },
 * ];
 *
 * const TicketStatusEnum = enumField(StringField, {
 *   displayName: 'Ticket Status',
 *   icon: CircleDotIcon,
 *   options: TICKET_STATUSES,
 * });
 *
 * export class TicketStatusField extends TicketStatusEnum {
 *   static statusOptions = TICKET_STATUSES;
 *   static statusTransitions: Record<string, string[]> = {
 *     Open: ['Resolved'],
 *     Resolved: ['Open'],
 *   };
 *   static embedded = statusEmbedded(TICKET_STATUSES);
 *   static atom = statusAtom(TICKET_STATUSES);
 * }
 * ```
 *
 * `displayName` is a string literal and `icon` an imported name. The edit view
 * is `enumField`'s dropdown, which can't store a value outside the list.
 */
export function statusField(config: StatusFieldConfig) {
  let { options, transitions } = config;

  let Base = enumField(StringField, {
    displayName: config.displayName ?? 'Status',
    icon: config.icon ?? CircleDotIcon,
    options: options.map((o) => ({
      value: o.value,
      label: o.label ?? o.value,
    })),
  });

  class Status extends Base {
    static displayName = config.displayName ?? 'Status';
    static statusOptions = options;
    static statusTransitions = transitions;
    static embedded = statusEmbedded(options);
    static atom = statusAtom(options);
  }

  return Status;
}
