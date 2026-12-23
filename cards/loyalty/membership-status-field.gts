import { StringField } from '@cardstack/base/card-api';
import enumField from '@cardstack/base/enum';
import CircleDotIcon from '@cardstack/boxel-icons/circle-dot';
import {
  statusAtom,
  statusEmbedded,
  type StatusOption,
} from '@cardstack/catalog/fields/status/status';

const MEMBERSHIP_STATUS_OPTIONS: StatusOption[] = [
  { value: 'Active', hue: 'green', meaning: 'In good standing' },
  {
    value: 'Lapsed',
    hue: 'amber',
    meaning: 'Renewal missed — recoverable',
    holds: true,
  },
  {
    value: 'Closed',
    hue: 'slate',
    meaning: 'Deliberately ended',
    terminal: true,
    holds: true,
  },
];

const MembershipStatusEnum = enumField(StringField, {
  displayName: 'Membership Status',
  icon: CircleDotIcon,
  options: MEMBERSHIP_STATUS_OPTIONS,
});

/**
 * Membership standing: Active is the working state, Lapsed is recoverable
 * neglect (renewal missed, points frozen by program rules), Closed is a
 * deliberate end that can still be reopened by re-enrolment.
 */
export class MembershipStatusField extends MembershipStatusEnum {
  static statusOptions = MEMBERSHIP_STATUS_OPTIONS;
  static statusTransitions: Record<string, string[]> = {
    Active: ['Lapsed', 'Closed'],
    Lapsed: ['Active', 'Closed'],
    Closed: ['Active'],
  };
  static embedded = statusEmbedded(MEMBERSHIP_STATUS_OPTIONS);
  static atom = statusAtom(MEMBERSHIP_STATUS_OPTIONS);
}

export default MembershipStatusField;
