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
import { stateColor } from '@cardstack/catalog/components/state-pill';

// Pipeline Stage: the opportunity stage vocabulary, built on the catalog's
// Status block. The transition graph below says which moves are
// legal. Absent edges carry meaning: nothing returns to an earlier stage (a
// deal that needs requalifying is a new deal, not a rewound one), and both
// closed states are terminal — a "reopened" deal is a new Opportunity record,
// not an edit to a closed one's history.

export const PIPELINE_STAGES = [
  'new lead',
  'contacted',
  'qualified',
  'discovery',
  'proposal',
  'negotiation',
  'closed won',
  'closed lost',
] as const;

export const STAGE_DEFAULT_PROBABILITY: Record<string, number> = {
  'new lead': 10,
  contacted: 20,
  qualified: 30,
  discovery: 50,
  proposal: 70,
  negotiation: 85,
  'closed won': 100,
  'closed lost': 0,
};

export function stageSlug(stage: string | undefined): string {
  return (stage ?? '').replace(/\s+/g, '-');
}

const PIPELINE_STAGE_OPTIONS: StatusOption[] = [
  {
    value: 'new lead',
    hue: 'slate',
    meaning: 'Not yet contacted.',
  },
  {
    value: 'contacted',
    hue: 'blue',
    meaning: 'A rep has reached out; no qualification yet.',
  },
  {
    value: 'qualified',
    hue: 'teal',
    meaning: 'Confirmed budget, authority, need, and timeline.',
  },
  {
    value: 'discovery',
    hue: 'purple',
    meaning: 'Scoping the actual solution with the prospect.',
  },
  {
    value: 'proposal',
    hue: 'amber',
    meaning: 'A priced proposal or quote is with the prospect.',
  },
  {
    value: 'negotiation',
    hue: 'orange',
    meaning: 'Terms are being finalized before signature.',
  },
  {
    value: 'closed won',
    hue: 'green',
    terminal: true,
    holds: true,
    meaning: 'Deal signed. Nothing further happens on this record.',
  },
  {
    value: 'closed lost',
    hue: 'red',
    terminal: true,
    holds: true,
    meaning: 'Deal will not close. A revival is a new Opportunity.',
  },
];

const PipelineStageEnum = enumField(StringField, {
  displayName: 'Pipeline Stage',
  icon: CircleDotIcon,
  options: PIPELINE_STAGE_OPTIONS,
});

export class PipelineStageField extends PipelineStageEnum {
  static statusOptions = PIPELINE_STAGE_OPTIONS;
  static statusTransitions: Record<string, string[]> = {
    'new lead': ['contacted', 'closed lost'],
    contacted: ['qualified', 'closed lost'],
    qualified: ['discovery', 'closed lost'],
    discovery: ['proposal', 'closed lost'],
    proposal: ['negotiation', 'closed lost'],
    negotiation: ['closed won', 'closed lost'],
  };
  static embedded = statusEmbedded(PIPELINE_STAGE_OPTIONS);
  static atom = statusAtom(PIPELINE_STAGE_OPTIONS);
}

// Theme-token colour per stage, taken from each option's hue.
export const STAGE_COLORS: Record<string, string> = Object.fromEntries(
  PipelineStageField.statusOptions.map((o) => [
    o.value,
    stateColor(o.hue ?? 'slate').ring,
  ]),
);

export { canTransition, nextStatuses };
