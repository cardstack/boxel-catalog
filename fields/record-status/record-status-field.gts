import { StringField } from '@cardstack/base/card-api';
import enumField from '@cardstack/base/enum';
import CircleDotIcon from '@cardstack/boxel-icons/circle-dot';
import {
  statusAtom,
  statusEmbedded,
  type StatusOption,
} from '@cardstack/catalog/fields/status/status';

const RECORD_STATUS_OPTIONS: StatusOption[] = [
  {
    value: 'Draft',
    hue: 'slate',
    meaning: 'Being set up — not yet part of the working set.',
  },
  {
    value: 'Active',
    hue: 'teal',
    meaning: 'In use — working views include it.',
  },
  {
    value: 'Archived',
    hue: 'slate',
    terminal: true,
    holds: true,
    meaning: 'Kept for reference, hidden from working views. Not deleted.',
  },
];

const RecordStatusEnum = enumField(StringField, {
  displayName: 'Record Status',
  icon: CircleDotIcon,
  options: RECORD_STATUS_OPTIONS,
});

/**
 * The record's own existence lifecycle — distinct from any domain status. A
 * quest can be mid-flight and archived; an invoice can be paid and archived.
 * Domain process goes in a status field of the consumer's own; this field
 * answers only "is this record part of the working set?". Archived is a soft
 * delete: kept, queryable, hidden from working views, always reversible.
 */
export class RecordStatusField extends RecordStatusEnum {
  static statusOptions = RECORD_STATUS_OPTIONS;
  static statusTransitions: Record<string, string[]> = {
    Draft: ['Active', 'Archived'],
    Active: ['Archived'],
    Archived: ['Active'],
  };
  static embedded = statusEmbedded(RECORD_STATUS_OPTIONS);
  static atom = statusAtom(RECORD_STATUS_OPTIONS);
}

export default RecordStatusField;
