import { StringField } from '@cardstack/base/card-api';
import enumField from '@cardstack/base/enum';
import CalendarCheckIcon from '@cardstack/boxel-icons/calendar-check';

import {
  statusAtom,
  statusEmbedded,
  type StatusOption,
} from '@cardstack/catalog/fields/status/status';

const RSVP_STATUS_OPTIONS: StatusOption[] = [
  {
    value: 'Invited',
    hue: 'slate',
    meaning: 'Asked, no answer yet',
  },
  {
    value: 'Going',
    hue: 'green',
    meaning: 'Confirmed they will attend',
  },
  {
    value: 'Maybe',
    hue: 'amber',
    meaning: 'Interested but not committed',
  },
  {
    value: 'Waitlisted',
    hue: 'purple',
    meaning: 'Wants to attend; no place for them yet',
  },
  {
    value: 'Declined',
    hue: 'red',
    meaning: 'Said no — can still change their mind',
  },
];

const RsvpStatusEnum = enumField(StringField, {
  displayName: 'RSVP Status',
  icon: CalendarCheckIcon,
  options: RSVP_STATUS_OPTIONS,
});

/**
 * Where someone stands on attending something — the answer to an invitation,
 * not the payment for it and not the turnstile scan.
 *
 * RSVP is intent, so nothing here is terminal: people change their minds up to
 * the doors opening, and a Declined that could never become a Going would just
 * push consumers into deleting and recreating records. The graph instead
 * encodes the one move that IS illegal: nobody returns to Invited — an answer,
 * once given, can change but not un-happen.
 *
 * The options render as a constrained dropdown and as the Status block's
 * pills, and consumers can call that block's `nextStatuses` / `canTransition`
 * helpers against this class. Consumers with a different vocabulary (a
 * wedding's "Attending with guest") write their own status field the same way;
 * this export is the common five-answer form.
 */
export class RsvpStatusField extends RsvpStatusEnum {
  static statusOptions = RSVP_STATUS_OPTIONS;
  static statusTransitions: Record<string, string[]> = {
    Invited: ['Going', 'Maybe', 'Waitlisted', 'Declined'],
    Going: ['Maybe', 'Declined'],
    Maybe: ['Going', 'Waitlisted', 'Declined'],
    Waitlisted: ['Going', 'Declined'],
    Declined: ['Going', 'Maybe'],
  };
  static embedded = statusEmbedded(RSVP_STATUS_OPTIONS);
  static atom = statusAtom(RSVP_STATUS_OPTIONS);
}

export default RsvpStatusField;
