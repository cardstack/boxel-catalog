import type { TemplateOnlyComponent } from '@ember/component/template-only';
import { tracked } from '@glimmer/tracking';
import { fn } from '@ember/helper';
import { on } from '@ember/modifier';
import {
  CardDef,
  Component,
  FieldDef,
  contains,
  containsMany,
  field,
  linksTo,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import DateField from '@cardstack/base/date';
import enumField from '@cardstack/base/enum';
import {
  OperationsError,
  bxl,
  linkTo,
  operation,
  operations,
  type OperationDeclaration,
} from '@cardstack/base/operations';
import { eq } from '@cardstack/boxel-ui/helpers';
import { FieldContainer } from '@cardstack/boxel-ui/components';
import { Alert } from '@cardstack/pretui/components/alert';
import ClipboardCheckIcon from '@cardstack/boxel-icons/clipboard-check';
import UserCheckIcon from '@cardstack/boxel-icons/user-check';
import { Chapter } from './chapter';
import { ReferralPartner } from './referral-partner';

// BNI's PALMS report without its M: sheets sit in a public realm, so a medical
// absence is recorded as Absent.
export const PALMS = ['Present', 'Absent', 'Late', 'Substitute'];

// One member's mark on one sheet. It means nothing without its sheet, so it is
// contained; the member exists on their own, so it is a link.
export class AttendanceMark extends FieldDef {
  static displayName = 'Attendance Mark';
  static icon = UserCheckIcon;

  @field member = linksTo(() => ReferralPartner);
  @field status = contains(enumField(StringField, { options: PALMS }));
  // who came in the member's place; often not a member, so a plain name
  @field substitute = contains(StringField);

  static embedded = class Embedded extends Component<typeof AttendanceMark> {
    <template>
      <span>{{@model.member.name}}:
        {{@model.status}}{{#if @model.substitute}}
          ({{@model.substitute}}){{/if}}</span>
    </template>
  };
}

function countOf(marks: { status?: string }[], status: string) {
  return marks.filter((m) => m.status === status).length;
}

export function dateLabel(date: Date | undefined) {
  return date
    ? new Date(date).toLocaleDateString('en-GB', {
        weekday: 'long',
        day: 'numeric',
        month: 'long',
        year: 'numeric',
      })
    : 'Date not set';
}

interface Mark {
  status: string;
  substitute: string;
}

class MarkSheet extends Component<typeof AttendanceSheet> {
  // taps are drawn at once; the writes catch up in order behind them
  @tracked local = new Map<string, Mark>();
  @tracked error: string | undefined;
  queue: Promise<void> = Promise.resolve();
  // the last mark the realm accepted for a member, until the card shows it
  confirmed = new Map<string, Mark>();
  // members this page has added a mark for, before the card catches up
  added = new Set<string>();

  // Waits for a definite yes. A public realm first shows saved HTML, where
  // the answer is still undefined and buttons would silently ignore taps.
  // ponytail: if the check itself fails, the buttons need a page reload.
  get canMark() {
    return (
      this.args.context?.canInvoke?.(
        'addMark',
        this.args.model as AttendanceSheet,
      ) === true
    );
  }
  get rows() {
    let marks = new Map<string, Mark>();
    let people = new Map<string, ReferralPartner>();
    for (let m of this.args.model.chapter?.members ?? []) {
      if (m?.id && !m.archived) people.set(m.id, m);
    }
    // someone who has since left the chapter stays on the sheets they were on
    for (let m of this.args.model.marks ?? []) {
      if (!m?.member?.id) continue;
      people.set(m.member.id, m.member);
      marks.set(m.member.id, {
        status: m.status ?? '',
        substitute: m.substitute ?? '',
      });
    }
    for (let [id, m] of this.local) marks.set(id, m);
    return [...people.values()]
      .sort((a, b) => (a.name ?? '').localeCompare(b.name ?? ''))
      .map((p) => ({
        id: p.id!,
        name: p.name ?? 'Unnamed',
        classification: p.classification,
        status: marks.get(p.id!)?.status ?? '',
        substitute: marks.get(p.id!)?.substitute ?? '',
      }));
  }
  get counts() {
    return PALMS.map((status) => ({
      status,
      count: countOf(this.rows, status),
    }));
  }
  get unmarked() {
    return this.rows.filter((r) => !r.status).length;
  }

  // Once the card shows a saved mark, stop drawing over it, so a later
  // correction made on another screen is seen here.
  // ponytail: checks four times a second for 30s, then leaves the mark drawn.
  settle = async (id: string, saved: Mark) => {
    for (let i = 0; i < 120 && this.confirmed.get(id) === saved; i++) {
      let m = (this.args.model.marks ?? []).find((m) => m?.member?.id === id);
      if (
        m?.status === saved.status &&
        (m.substitute ?? '') === saved.substitute
      ) {
        this.confirmed.delete(id);
        if (this.local.get(id) === saved) {
          let local = new Map(this.local);
          local.delete(id);
          this.local = local;
        }
        return;
      }
      await new Promise((done) => setTimeout(done, 250));
    }
  };

  save = (id: string, name: string, next: Mark) => {
    this.error = undefined;
    this.local = new Map(this.local).set(id, next);
    this.queue = this.queue.then(async () => {
      try {
        let ops = operations<typeof AttendanceSheet>(
          this.args.model as AttendanceSheet,
        );
        let marked =
          this.added.has(id) ||
          (this.args.model.marks ?? []).some((m) => m?.member?.id === id);
        if (marked) {
          await ops.changeMark({ member: id, ...next });
        } else {
          try {
            await ops.addMark({ member: id, ...next });
          } catch (err) {
            // Refused because another screen marked them first: change that
            // mark. Anything else, such as a lost connection, is a failure.
            if (
              !(err instanceof OperationsError) ||
              err.code !== 'assertion-failed'
            ) {
              throw err;
            }
            await ops.changeMark({ member: id, ...next });
          }
          this.added.add(id);
        }
        this.confirmed.set(id, next);
        void this.settle(id, next);
      } catch (err) {
        // back to what was last saved, not to an earlier tap that may have
        // failed too; a later tap has already replaced this one
        if (this.local.get(id) === next) {
          let local = new Map(this.local);
          let saved = this.confirmed.get(id);
          if (saved) local.set(id, saved);
          else local.delete(id);
          this.local = local;
        }
        let why =
          err instanceof OperationsError
            ? (err.detail ?? err.message)
            : String(err);
        this.error = `${name} was not saved: ${why}`;
      }
    });
  };
  setStatus = (id: string, name: string, status: string) =>
    this.save(id, name, { status, substitute: '' });
  setSubstitute = (id: string, name: string, event: Event) =>
    this.save(id, name, {
      status: 'Substitute',
      substitute: (event.target as HTMLInputElement).value.trim(),
    });

  <template>
    <article class='sheet'>
      <header>
        <p class='eyebrow'>{{@model.chapter.cardTitle}} · Attendance</p>
        <h1>{{dateLabel @model.meetingDate}}</h1>
        <ul class='counts'>
          {{#each this.counts as |c|}}
            <li><strong>{{c.count}}</strong> {{c.status}}</li>
          {{/each}}
          <li><strong>{{this.unmarked}}</strong> Not marked</li>
        </ul>
      </header>
      {{#if this.error}}
        <Alert @tone='danger' @title='Not saved'>{{this.error}}</Alert>
      {{/if}}
      <ul class='rows'>
        {{#each this.rows key='id' as |r|}}
          <li data-test-attendance-row={{r.name}}>
            <span class='who'>
              <strong>{{r.name}}</strong>
              <span>{{r.classification}}</span>
            </span>
            {{#if this.canMark}}
              <fieldset>
                <legend class='boxel-sr-only'>{{r.name}}</legend>
                {{#each PALMS as |status|}}
                  <label class='choice {{if (eq r.status status) "on"}}'>
                    <input
                      type='radio'
                      name={{r.id}}
                      checked={{eq r.status status}}
                      {{on 'change' (fn this.setStatus r.id r.name status)}}
                    />
                    {{status}}
                  </label>
                {{/each}}
              </fieldset>
              {{#if (eq r.status 'Substitute')}}
                <input
                  class='substitute'
                  aria-label='Who stood in for {{r.name}}'
                  placeholder='Who stood in?'
                  value={{r.substitute}}
                  {{on 'change' (fn this.setSubstitute r.id r.name)}}
                />
              {{/if}}
            {{else}}
              <span>{{if r.status r.status 'Not marked'}}{{#if r.substitute}}
                  ·
                  {{r.substitute}}{{/if}}</span>
            {{/if}}
          </li>
        {{else}}
          <li>No members found. Link this sheet to its chapter.</li>
        {{/each}}
      </ul>
    </article>
    <style scoped>
      .sheet {
        display: grid;
        gap: var(--boxel-sp-lg);
        max-width: 52rem;
        margin: 0 auto;
        padding: var(--boxel-sp-lg) var(--boxel-sp);
        color: var(--foreground, var(--boxel-dark));
      }
      .eyebrow,
      h1 {
        margin: 0;
      }
      .eyebrow,
      .who span {
        font-size: var(--boxel-font-size-sm);
        color: var(--muted-foreground, var(--boxel-450));
      }
      h1 {
        font-size: var(--boxel-font-size-xl);
      }
      ul {
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .counts {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-xs) var(--boxel-sp);
        margin-top: var(--boxel-sp-sm);
        font-size: var(--boxel-font-size-sm);
      }
      .rows li {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-xs) var(--boxel-sp);
        padding: var(--boxel-sp-sm) 0;
        border-top: 1px solid var(--border, var(--boxel-border-color));
      }
      .who {
        display: grid;
        flex: 1 1 12rem;
      }
      fieldset {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-4xs);
        margin: 0;
        padding: 0;
        border: 0;
      }
      .choice {
        position: relative;
        display: grid;
        place-items: center;
        min-height: 2.75rem;
        padding: 0 var(--boxel-sp-xs);
        border: 1px solid var(--border, var(--boxel-border-color));
        border-radius: var(--boxel-border-radius-sm);
        font-size: var(--boxel-font-size-sm);
        cursor: pointer;
      }
      .choice.on {
        background: var(--primary, var(--boxel-dark));
        color: var(--primary-foreground, var(--boxel-light));
        border-color: var(--primary, var(--boxel-dark));
      }
      .choice:focus-within {
        outline: 2px solid var(--ring, var(--boxel-highlight));
        outline-offset: 2px;
      }
      .choice input {
        position: absolute;
        inset: 0;
        margin: 0;
        opacity: 0;
        cursor: pointer;
      }
      .substitute {
        flex: 1 1 100%;
        min-height: 2.75rem;
        padding: 0 var(--boxel-sp-xs);
        border: 1px solid var(--border, var(--boxel-border-color));
        border-radius: var(--boxel-border-radius-sm);
        background: var(--background, var(--boxel-light));
        color: inherit;
        font: inherit;
      }
    </style>
  </template>
}

// Who was at one weekly meeting. Anyone who can read the
// chapter's realm can read these.
export class AttendanceSheet extends CardDef {
  static displayName = 'Meeting Attendance';
  static icon = ClipboardCheckIcon;

  @field meetingDate = contains(DateField);
  // whose roster this is; members are never copied onto the sheet
  @field chapter = linksTo(() => Chapter);
  // The attendance taker's Boxel username, `maria` not
  // `@maria:boxel.ai`. The realm policy lets this account mark the
  // sheet. No mark can write it, so a taker can't hand the sheet on.
  @field takerUserName = contains(StringField);
  @field marks = containsMany(AttendanceMark);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: AttendanceSheet) {
      return `Attendance · ${dateLabel(this.meetingDate)}`;
    },
  });

  // Two operations, not one: a realm program can't replace a contained entry
  // that holds a link, only append one or edit it in place.
  @operation static addMark = {
    base: 'transform',
    params: {
      member: linkTo(ReferralPartner),
      status: StringField,
      substitute: StringField,
    },
    transformations: bxl`
      assert(
        ["Present", "Absent", "Late", "Substitute"]
          | any(. == params("status"));
        "Attendance is Present, Absent, Late or Substitute"
      );
      assert(
        (.marks | any(.member.id == params("member"))) | not;
        "Someone else has just marked this member. Reload to see it"
      );
      append(.marks; {
        member: card(params("member")),
        status: params("status"),
        substitute: params("substitute")
      });
    `,
  } satisfies OperationDeclaration;

  @operation static changeMark = {
    base: 'transform',
    params: {
      member: linkTo(ReferralPartner),
      status: StringField,
      substitute: StringField,
    },
    transformations: bxl`
      assert(
        ["Present", "Absent", "Late", "Substitute"]
          | any(. == params("status"));
        "Attendance is Present, Absent, Late or Substitute"
      );
      (.marks[] | select(.member.id == params("member")) | .status)
        = params("status");
      (.marks[] | select(.member.id == params("member")) | .substitute)
        = params("substitute");
    `,
  } satisfies OperationDeclaration;

  static isolated = MarkSheet;

  // The marks are left out: they are made on the sheet itself, and an editor
  // for every field of every mark would crawl.
  static edit = class Edit extends Component<typeof AttendanceSheet> {
    <template>
      <div class='form'>
        <FieldContainer @label='Meeting date'><@fields.meetingDate
          /></FieldContainer>
        <FieldContainer @label='Chapter'><@fields.chapter /></FieldContainer>
        <FieldContainer @label="Attendance taker's Boxel username">
          <@fields.takerUserName />
        </FieldContainer>
      </div>
      <style scoped>
        .form {
          display: grid;
          gap: var(--boxel-sp);
          padding: var(--boxel-sp-lg);
        }
      </style>
    </template>
  };

  static embedded = class Embedded extends Component<typeof AttendanceSheet> {
    <template><SheetLine @model={{@model}} /></template>
  };

  static fitted = class Fitted extends Component<typeof AttendanceSheet> {
    <template><SheetLine @model={{@model}} /></template>
  };
}

const SheetLine: TemplateOnlyComponent<{
  Args: { model: { meetingDate?: Date; marks?: AttendanceMark[] } };
}> = <template>
  <div class='line'>
    <strong>{{dateLabel @model.meetingDate}}</strong>
    <span>{{countOf (marksOf @model) 'Present'}}
      present ·
      {{countOf (marksOf @model) 'Absent'}}
      absent</span>
  </div>
  <style scoped>
    .line {
      display: flex;
      flex-direction: column;
      justify-content: center;
      height: 100%;
      box-sizing: border-box;
      overflow: hidden;
      padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
    }
    strong,
    span {
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
    }
    span {
      font-size: var(--boxel-font-size-xs);
      color: var(--muted-foreground, var(--boxel-450));
    }
  </style>
</template>;

function marksOf(sheet: { marks?: AttendanceMark[] }) {
  return sheet.marks ?? [];
}
