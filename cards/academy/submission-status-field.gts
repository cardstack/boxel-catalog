import { StringField } from '@cardstack/base/card-api';
import enumField from '@cardstack/base/enum';
import FileCheckIcon from '@cardstack/boxel-icons/file-check';

import {
  statusAtom,
  statusEmbedded,
  type StatusOption,
} from '@cardstack/catalog/fields/status/status';

/**
 * Where one submission sits in the hand-in → feedback loop. Built on
 * the shared Status block; the loop is deliberately small because
 * every extra state is another thing a learner has to decode on a Friday
 * night. `returned` means "the grader wants another version", and a
 * resubmission is a NEW Submission card (version n+1), not a status reset.
 */
export const SUBMISSION_STATUSES: StatusOption[] = [
  {
    value: 'not_submitted',
    label: 'Not submitted',
    hue: 'slate',
    meaning: 'A draft exists but nothing has been handed in.',
  },
  {
    value: 'submitted',
    label: 'Submitted',
    hue: 'blue',
    meaning: 'Handed in and waiting for a grader.',
  },
  {
    value: 'returned',
    label: 'Returned',
    hue: 'amber',
    meaning: 'Sent back with feedback; a new version is expected.',
  },
  {
    value: 'graded',
    label: 'Graded',
    hue: 'green',
    meaning: 'Scored against the rubric. Counts toward completion.',
    terminal: true,
  },
];

const SubmissionStatusEnum = enumField(StringField, {
  displayName: 'Submission Status',
  icon: FileCheckIcon,
  options: SUBMISSION_STATUSES,
});

export class SubmissionStatusField extends SubmissionStatusEnum {
  static statusOptions = SUBMISSION_STATUSES;
  static statusTransitions: Record<string, string[]> = {
    not_submitted: ['submitted'],
    submitted: ['returned', 'graded'],
    returned: ['submitted'],
    graded: ['returned'],
  };
  static embedded = statusEmbedded(SUBMISSION_STATUSES);
  static atom = statusAtom(SUBMISSION_STATUSES);
}

export default SubmissionStatusField;
