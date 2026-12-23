import { Component, StringField } from 'https://cardstack.com/base/card-api';
import enumField from 'https://cardstack.com/base/enum';
import CircleDotIcon from '@cardstack/boxel-icons/circle-dot';

import { StatePill, type Hue } from '../../components/state-pill';

/**
 * A lifecycle status: the option set, the colour of each option, and the legal
 * moves between them are all supplied by the consumer.
 *
 * The transition graph is the part worth having. Without it every status field
 * is a free-text dropdown and every lifecycle is one careless click away from a
 * record that skipped the middle of its own process. Storing the graph next to
 * the options lets the field answer "may I?" instead of only "what are the
 * choices?".
 */
export interface StatusOption {
  value: string;
  label?: string;
  hue?: Hue;
  /**
   * Nothing follows a terminal status except a deliberate re-open. Consumers
   * read it to grey out actions rather than to block them.
   */
  terminal?: boolean;
  /**
   * Free-form marker for consumers with a clock: a service desk reads it to
   * stop the SLA timer, a billing app to stop dunning. The block itself never
   * interprets it.
   */
  holds?: boolean;
  /**
   * One line explaining what the status MEANS, in the reader's words: the
   * consequence, not the name restated. Consumers render it where the choice
   * is made, as a menu subtitle or hover hint.
   */
  meaning?: string;
}

export interface StatusFieldConfig {
  options: StatusOption[];
  /** value → the values that may follow it. Absent = anything goes. */
  transitions?: Record<string, string[]>;
  displayName?: string;
  icon?: unknown;
}

export interface StatusFieldClass {
  statusOptions: StatusOption[];
  statusTransitions?: Record<string, string[]>;
}

function optionOf(
  options: StatusOption[],
  value?: string | null,
): StatusOption | undefined {
  return options.find((o) => o.value === value);
}

/**
 * The embedded view of a status field with these options: the option's label in
 * a pill of its hue, with a dot.
 */
export function statusEmbedded(options: StatusOption[]) {
  return class StatusEmbedded extends Component<typeof StringField> {
    get option() {
      return optionOf(options, this.args.model);
    }
    <template>
      <StatePill
        @label={{if this.option.label this.option.label @model}}
        @hue={{this.option.hue}}
        @dot={{true}}
      />
    </template>
  };
}

/** The atom view of a status field with these options: the same pill, no dot. */
export function statusAtom(options: StatusOption[]) {
  return class StatusAtom extends Component<typeof StringField> {
    get option() {
      return optionOf(options, this.args.model);
    }
    <template>
      <StatePill
        @label={{if this.option.label this.option.label @model}}
        @hue={{this.option.hue}}
      />
    </template>
  };
}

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

/** Whether `to` may follow `from` under this field's graph. */
export function canTransition(
  fieldClass: StatusFieldClass,
  from?: string | null,
  to?: string | null,
): boolean {
  if (!from || !to || from === to) {
    return false;
  }
  let graph = fieldClass.statusTransitions;
  if (!graph) {
    return true;
  }
  return (graph[from] ?? []).includes(to);
}

/** The statuses reachable from here, which is what an action menu should offer. */
export function nextStatuses(
  fieldClass: StatusFieldClass,
  from?: string | null,
): StatusOption[] {
  let graph = fieldClass.statusTransitions;
  let allowed = from && graph ? (graph[from] ?? []) : undefined;
  return fieldClass.statusOptions.filter((o) =>
    allowed ? allowed.includes(o.value) : o.value !== from,
  );
}

export function statusOption(
  fieldClass: StatusFieldClass,
  value?: string | null,
): StatusOption | undefined {
  return optionOf(fieldClass.statusOptions, value);
}

export function statusHue(
  fieldClass: StatusFieldClass,
  value?: string | null,
): Hue {
  return optionOf(fieldClass.statusOptions, value)?.hue ?? 'slate';
}

/**
 * The status's place in the option order, which is the lifecycle order, for a
 * sort key. An unknown or unset value has no rank, so a sort puts it last.
 */
export function statusRank(
  fieldClass: StatusFieldClass,
  value?: string | null,
): number | undefined {
  let idx = fieldClass.statusOptions.findIndex((o) => o.value === value);
  return idx < 0 ? undefined : idx;
}

const STATUS_OPTIONS: StatusOption[] = [
  { value: 'Draft', hue: 'slate' },
  { value: 'Active', hue: 'teal' },
  { value: 'Done', hue: 'green', terminal: true, holds: true },
  { value: 'Cancelled', hue: 'slate', terminal: true, holds: true },
];

const StatusEnum = enumField(StringField, {
  displayName: 'Status',
  icon: CircleDotIcon,
  options: STATUS_OPTIONS,
});

/**
 * A neutral four-state lifecycle for consumers that just want a status and do
 * not have opinions yet. Anything with a real process should write a status
 * field with its own options instead of adopting this.
 */
export class StatusField extends StatusEnum {
  static statusOptions = STATUS_OPTIONS;
  static statusTransitions: Record<string, string[]> = {
    Draft: ['Active', 'Cancelled'],
    Active: ['Done', 'Cancelled'],
    Done: ['Active'],
    Cancelled: ['Active'],
  };
  static embedded = statusEmbedded(STATUS_OPTIONS);
  static atom = statusAtom(STATUS_OPTIONS);
}

export default StatusField;
