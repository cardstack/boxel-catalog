import { StringField } from '@cardstack/base/card-api';
import enumField from '@cardstack/base/enum';
import CircleDotIcon from '@cardstack/boxel-icons/circle-dot';
import {
  statusAtom,
  statusEmbedded,
  type StatusOption,
} from '@cardstack/catalog/fields/status/status';

// The lifecycles in the books. Only the cards' own operations move a status, so each graph is the
// moves those operations make.
//
// Editing a card shows its status rather than offering it, for the same reason: `edit` is the
// embedded pill.

const DOCUMENT_STATUS_OPTIONS: StatusOption[] = [
  {
    value: 'draft',
    hue: 'slate',
    meaning: 'Entered but not posted. It changes nothing in the books.',
  },
  {
    value: 'posted',
    hue: 'green',
    terminal: true,
    meaning: 'In the books. A correction is a reversal or a void.',
  },
  {
    value: 'journaled',
    hue: 'teal',
    terminal: true,
    meaning:
      'Posted into a journal month, which holds its lines; this card is the record of it.',
  },
];

const DocumentStatusEnum = enumField(StringField, {
  displayName: 'Document status',
  icon: CircleDotIcon,
  options: DOCUMENT_STATUS_OPTIONS,
});

export class DocumentStatusField extends DocumentStatusEnum {
  static statusOptions = DOCUMENT_STATUS_OPTIONS;
  static statusTransitions: Record<string, string[]> = {
    draft: ['posted', 'journaled'],
  };
  static embedded = statusEmbedded(DOCUMENT_STATUS_OPTIONS);
  static atom = statusAtom(DOCUMENT_STATUS_OPTIONS);
  static edit = this.embedded;
}

const RECONCILIATION_STATUS_OPTIONS: StatusOption[] = [
  {
    value: 'draft',
    hue: 'slate',
    meaning: 'Items are still being ticked off against the statement.',
  },
  {
    value: 'reconciled',
    hue: 'green',
    terminal: true,
    meaning:
      'The books agree with the bank statement at its end date. Only the owner can reopen it.',
  },
];

const ReconciliationStatusEnum = enumField(StringField, {
  displayName: 'Reconciliation status',
  icon: CircleDotIcon,
  options: RECONCILIATION_STATUS_OPTIONS,
});

export class ReconciliationStatusField extends ReconciliationStatusEnum {
  static statusOptions = RECONCILIATION_STATUS_OPTIONS;
  static statusTransitions: Record<string, string[]> = {
    draft: ['reconciled'],
  };
  static embedded = statusEmbedded(RECONCILIATION_STATUS_OPTIONS);
  static atom = statusAtom(RECONCILIATION_STATUS_OPTIONS);
  static edit = this.embedded;
}

const BANK_LINE_STATUS_OPTIONS: StatusOption[] = [
  {
    value: 'for-review',
    label: 'For review',
    hue: 'amber',
    meaning:
      'Came in from the bank and is waiting to be matched, added or excluded.',
  },
  {
    value: 'matched',
    hue: 'green',
    meaning: 'Matched to something already in the books.',
  },
  {
    value: 'added',
    hue: 'teal',
    meaning: 'Added to the books as a new entry.',
  },
  {
    value: 'excluded',
    hue: 'slate',
    meaning: 'Left out of the books, such as a duplicate or a personal charge.',
  },
];

const BankLineStatusEnum = enumField(StringField, {
  displayName: 'Bank line status',
  icon: CircleDotIcon,
  options: BANK_LINE_STATUS_OPTIONS,
});

export class BankLineStatusField extends BankLineStatusEnum {
  static statusOptions = BANK_LINE_STATUS_OPTIONS;
  static statusTransitions: Record<string, string[]> = {
    'for-review': ['matched', 'added', 'excluded'],
    matched: ['for-review'],
    added: ['for-review'],
    excluded: ['for-review'],
  };
  static embedded = statusEmbedded(BANK_LINE_STATUS_OPTIONS);
  static atom = statusAtom(BANK_LINE_STATUS_OPTIONS);
  static edit = this.embedded;
}

const MONTH_CLOSE_STATUS_OPTIONS: StatusOption[] = [
  {
    value: 'draft',
    hue: 'slate',
    meaning: "The month's totals, not yet checked and closed.",
  },
  {
    value: 'closed',
    hue: 'green',
    terminal: true,
    meaning: 'Every check passed. Reports read these totals.',
  },
];

const MonthCloseStatusEnum = enumField(StringField, {
  displayName: 'Close status',
  icon: CircleDotIcon,
  options: MONTH_CLOSE_STATUS_OPTIONS,
});

export class MonthCloseStatusField extends MonthCloseStatusEnum {
  static statusOptions = MONTH_CLOSE_STATUS_OPTIONS;
  static statusTransitions: Record<string, string[]> = { draft: ['closed'] };
  static embedded = statusEmbedded(MONTH_CLOSE_STATUS_OPTIONS);
  static atom = statusAtom(MONTH_CLOSE_STATUS_OPTIONS);
  static edit = this.embedded;
}

const JOURNAL_MONTH_STATUS_OPTIONS: StatusOption[] = [
  {
    value: 'open',
    hue: 'blue',
    meaning: 'Entries can post into this month.',
  },
  {
    value: 'closed',
    hue: 'amber',
    meaning: 'Nothing new posts. Sealing it makes that final.',
  },
  {
    value: 'sealed',
    hue: 'green',
    terminal: true,
    meaning: 'Final. Corrections post as reversals in an open month.',
  },
];

const JournalMonthStatusEnum = enumField(StringField, {
  displayName: 'Month status',
  icon: CircleDotIcon,
  options: JOURNAL_MONTH_STATUS_OPTIONS,
});

export class JournalMonthStatusField extends JournalMonthStatusEnum {
  static statusOptions = JOURNAL_MONTH_STATUS_OPTIONS;
  static statusTransitions: Record<string, string[]> = {
    open: ['closed'],
    closed: ['sealed'],
  };
  static embedded = statusEmbedded(JOURNAL_MONTH_STATUS_OPTIONS);
  static atom = statusAtom(JOURNAL_MONTH_STATUS_OPTIONS);
  static edit = this.embedded;
}

const YEAR_CLOSE_STATUS_OPTIONS: StatusOption[] = [
  {
    value: 'open',
    hue: 'blue',
    meaning: 'The year is still being reviewed.',
  },
  {
    value: 'signed off',
    hue: 'green',
    terminal: true,
    meaning: 'Reviewed and signed. Its statements are final.',
  },
];

const YearCloseStatusEnum = enumField(StringField, {
  displayName: 'Year status',
  icon: CircleDotIcon,
  options: YEAR_CLOSE_STATUS_OPTIONS,
});

export class YearCloseStatusField extends YearCloseStatusEnum {
  static statusOptions = YEAR_CLOSE_STATUS_OPTIONS;
  static statusTransitions: Record<string, string[]> = { open: ['signed off'] };
  static embedded = statusEmbedded(YEAR_CLOSE_STATUS_OPTIONS);
  static atom = statusAtom(YEAR_CLOSE_STATUS_OPTIONS);
  static edit = this.embedded;
}
