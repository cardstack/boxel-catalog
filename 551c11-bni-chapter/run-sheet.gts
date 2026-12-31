import type { TemplateOnlyComponent } from '@ember/component/template-only';
import { tracked } from '@glimmer/tracking';
import { registerDestructor } from '@ember/destroyable';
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
  linksToMany,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import DateField from '@cardstack/base/date';
import TextAreaField from '@cardstack/base/text-area';
import enumField from '@cardstack/base/enum';
import { eq } from '@cardstack/boxel-ui/helpers';
import { Button, FieldContainer } from '@cardstack/boxel-ui/components';
import ListIcon from '@cardstack/boxel-icons/list-ordered';
import TimerIcon from '@cardstack/boxel-icons/timer';
import { AttendanceSheet, PALMS, dateLabel } from './attendance';
import { Chapter, holderOf } from './chapter';
import { BniPerson, Portrait } from './person';
import { CONTACT_SPHERES } from './referral-partner';
import { Visitor, inviterNames } from './visitor';

// What an agenda item can put on screen from the chapter's own cards.
export const SHOWS = ['Members', 'Visitors', 'Leadership team', 'Attendance'];

// One part of the meeting. It means nothing outside its run sheet, so it is
// contained; whoever leads it exists on their own, so that is a link.
export class AgendaItem extends FieldDef {
  static displayName = 'Agenda Item';
  static icon = ListIcon;

  @field title = contains(StringField);
  @field minutes = contains(NumberField);
  @field shows = contains(enumField(StringField, { options: SHOWS }));
  // seconds each when members (or visitors, if shown) take turns; else blank
  @field secondsEach = contains(NumberField);
  @field lead = linksTo(() => BniPerson);
  // the hat the lead is wearing, "President"
  @field leadRole = contains(StringField);
  // what to say or remember
  @field cue = contains(TextAreaField);

  static embedded = class Embedded extends Component<typeof AgendaItem> {
    <template>
      <span>{{@model.title}} · {{@model.minutes}} min</span>
    </template>
  };
}

// 95 -> "1:35", -5 -> "-0:05"
export function clock(seconds: number) {
  let s = Math.abs(seconds);
  let rest = String(s % 60).padStart(2, '0');
  return `${seconds < 0 ? '-' : ''}${Math.floor(s / 60)}:${rest}`;
}

function planned(item: AgendaItem | undefined) {
  return item?.minutes ?? 0;
}
function total(items: AgendaItem[]) {
  return items.reduce((sum, i) => sum + planned(i), 0);
}
function itemsOf(sheet: { agenda?: AgendaItem[] }) {
  return sheet.agenda ?? [];
}
const plus = (n: number) => n + 1;

class RunScreen extends Component<typeof RunSheet> {
  @tracked index = 0;
  @tracked lastTurn = 0;
  @tracked turnId: string | undefined;
  @tracked now = 0;
  // when the clock on screen started; moves forward by the length of a pause
  @tracked clockStart = 0;
  @tracked itemStart = 0;
  // when the meeting would have started had it kept to plan
  @tracked meetingStart = 0;
  @tracked pausedAt = 0;
  timer: ReturnType<typeof setInterval> | undefined;

  constructor(owner: any, args: any) {
    super(owner, args);
    registerDestructor(this, () => clearInterval(this.timer));
    this.restore();
  }

  // The tab remembers where the meeting is, so a reload, or Boxel redrawing
  // the page while it loads, carries on instead of stopping the clock.
  get storeKey() {
    return `run-sheet:${this.args.model.id}`;
  }
  remember() {
    try {
      sessionStorage.setItem(
        this.storeKey,
        JSON.stringify({
          index: this.index,
          lastTurn: this.lastTurn,
          turnId: this.turnId,
          clockStart: this.clockStart,
          itemStart: this.itemStart,
          meetingStart: this.meetingStart,
          pausedAt: this.pausedAt,
        }),
      );
    } catch {
      // storage is blocked: the meeting still runs, a reload just stops it
    }
  }
  restore() {
    try {
      let saved = JSON.parse(sessionStorage.getItem(this.storeKey) ?? 'null');
      if (!saved) return;
      this.index = saved.index;
      this.lastTurn = saved.lastTurn;
      this.turnId = saved.turnId;
      this.clockStart = saved.clockStart;
      this.itemStart = saved.itemStart;
      this.meetingStart = saved.meetingStart;
      this.pausedAt = saved.pausedAt;
      this.now = Date.now();
      if (this.started) this.timer = setInterval(this.tick, 250);
    } catch {
      // nothing usable was saved: start from the top
    }
  }

  // The page first paints saved HTML whose buttons do nothing. Only a live
  // page gets an answer here, so the controls stay off until then.
  get notReady() {
    return (
      this.args.context?.canInvoke?.('read', this.args.model as RunSheet) !==
      true
    );
  }
  get cantGoBack() {
    return this.notReady || (this.index === 0 && this.turn === 0);
  }
  get cantGoNext() {
    return this.notReady || !this.upNext;
  }
  get items() {
    return itemsOf(this.args.model as RunSheet);
  }
  get item() {
    return this.items[this.index];
  }
  get started() {
    return this.meetingStart !== 0;
  }
  get running() {
    return this.started && !this.pausedAt;
  }
  get plannedTotal() {
    return total(this.items);
  }

  // everyone who takes a turn on this item
  get people() {
    if (!this.item?.secondsEach) return [];
    if (this.item.shows === 'Visitors') return this.visitors;
    return (this.item.shows ?? 'Members') === 'Members' ? this.members : [];
  }
  get visitors() {
    return (this.args.model.visitors ?? [])
      .filter((v) => v?.id)
      .map((v) => {
        let inviters = inviterNames(v);
        return {
          id: v.id,
          name: v.name || 'Unnamed',
          note: inviters ? `Invited by ${inviters}` : undefined,
          detail: [v.profession, v.company].filter(Boolean).join(' · '),
          lookingFor: [] as string[],
          photo: v.photo?.url,
          frame: v.photoFrame,
        };
      });
  }
  // what the item shows beside the clock when nobody is taking turns
  get panel() {
    if (this.isRound) return [];
    switch (this.item?.shows) {
      case 'Visitors':
        return this.visitors.map((v) => ({
          name: v.name,
          detail: [v.detail, v.note].filter(Boolean).join(' · '),
        }));
      case 'Leadership team':
        return (this.args.model.chapter?.roles ?? [])
          .map((role) => holderOf(role))
          .filter((h) => h?.name)
          .map((h) => ({ name: h!.name, detail: h!.title }));
      case 'Attendance': {
        let marks = this.args.model.attendance?.marks ?? [];
        if (!marks.length) return [];
        return [
          ...PALMS.map((status) => ({
            name: String(marks.filter((m) => m?.status === status).length),
            detail: status,
          })),
          { name: String(this.visitors.length), detail: 'Visitors' },
        ];
      }
      default:
        return [];
    }
  }
  // by contact sphere, as the deck shows them
  get members() {
    let marks = new Map(
      (this.args.model.attendance?.marks ?? [])
        .filter((m) => m?.member?.id)
        .map((m) => [m.member.id, m]),
    );
    let order = (sphere?: string) => {
      let i = CONTACT_SPHERES.indexOf(sphere ?? '');
      return i < 0 ? CONTACT_SPHERES.length : i;
    };
    return (this.args.model.chapter?.members ?? [])
      .filter(
        (m) => m?.id && !m.archived && marks.get(m.id)?.status !== 'Absent',
      )
      .sort(
        (a, b) =>
          order(a.contactSphere) - order(b.contactSphere) ||
          (a.name ?? '').localeCompare(b.name ?? ''),
      )
      .map((m) => {
        let mark = marks.get(m.id);
        let standIn =
          mark?.status === 'Substitute' ? mark.substitute : undefined;
        return {
          id: m.id,
          name: standIn || m.name || 'Unnamed',
          note: standIn ? `Standing in for ${m.name}` : undefined,
          detail: [m.classification, m.company].filter(Boolean).join(' · '),
          lookingFor: m.lookingFor ?? [],
          photo: standIn ? undefined : m.photo?.url,
          frame: m.photoFrame,
        };
      });
  }
  // Whose turn it is, followed by person: attendance marked during the round
  // changes the list, and a position alone would skip somebody.
  get turn() {
    let i = this.people.findIndex((p) => p.id === this.turnId);
    return i < 0
      ? Math.min(this.lastTurn, Math.max(this.people.length - 1, 0))
      : i;
  }
  get isRound() {
    return !!this.item?.secondsEach && this.people.length > 0;
  }
  get person() {
    return this.isRound ? this.people[this.turn] : undefined;
  }
  get upNext() {
    let next = this.isRound ? this.people[this.turn + 1]?.name : undefined;
    return next ?? this.items[this.index + 1]?.title;
  }

  get secondsLeft() {
    let limit = this.isRound
      ? (this.item?.secondsEach ?? 0)
      : planned(this.item) * 60;
    if (!this.started) return limit;
    let at = this.pausedAt || this.now;
    return limit - Math.floor((at - this.clockStart) / 1000);
  }
  get over() {
    return this.secondsLeft < 0;
  }
  // Minutes behind plan. An item under way counts as on time until its own
  // minutes run out, and finishing early earns time back.
  get pace() {
    if (!this.started) return undefined;
    let at = this.pausedAt || this.now;
    let spent = (at - this.itemStart) / 60000;
    let due =
      total(this.items.slice(0, this.index)) +
      Math.min(spent, planned(this.item));
    let behind = Math.round((this.now - this.meetingStart) / 60000 - due);
    if (behind > 0) return `${behind} min behind`;
    if (behind < 0) return `${-behind} min ahead`;
    return 'On time';
  }

  tick = () => {
    this.now = Date.now();
  };
  start = () => {
    this.now = Date.now();
    this.itemStart = this.now;
    this.clockStart = this.now;
    this.meetingStart =
      this.now - total(this.items.slice(0, this.index)) * 60000;
    clearInterval(this.timer);
    this.timer = setInterval(this.tick, 250);
    this.remember();
  };
  startOver = () => {
    clearInterval(this.timer);
    this.meetingStart = 0;
    this.pausedAt = 0;
    this.go(0);
  };
  togglePause = () => {
    if (!this.started) return this.start();
    this.now = Date.now();
    if (this.pausedAt) {
      let gap = this.now - this.pausedAt;
      this.clockStart += gap;
      this.itemStart += gap;
      this.pausedAt = 0;
    } else {
      this.pausedAt = this.now;
    }
    this.remember();
  };
  go = (index: number, turn = 0) => {
    let sameItem = index === this.index;
    this.index = index;
    this.lastTurn = turn;
    this.turnId = this.people[turn]?.id;
    this.now = Date.now();
    this.clockStart = this.now;
    if (!sameItem) this.itemStart = this.now;
    if (this.pausedAt) {
      // moving on while paused must not count the pause as time spent
      if (sameItem) this.itemStart += this.now - this.pausedAt;
      this.pausedAt = this.now;
    }
    this.remember();
  };
  pick = (index: number) => this.go(index);
  next = () => {
    if (this.isRound && this.turn < this.people.length - 1) {
      this.go(this.index, this.turn + 1);
    } else if (this.index < this.items.length - 1) {
      this.go(this.index + 1);
    }
  };
  back = () => {
    if (this.turn > 0) this.go(this.index, this.turn - 1);
    else if (this.index > 0) this.go(this.index - 1);
  };

  <template>
    <article class='run'>
      <div class='layout'>
        <section class='stage' aria-label='Now'>
          {{#if this.item}}
            <p class='eyebrow'>
              <span>Item {{plus this.index}} of {{this.items.length}}</span>
              {{#if this.pace}}<span
                  class='pace'
                  data-test-pace
                >{{this.pace}}</span>{{/if}}
            </p>
            <h1>{{this.item.title}}</h1>

            {{#if this.person}}
              <div class='who' data-test-person>
                {{#if this.person.photo}}
                  <Portrait
                    class='photo'
                    @url={{this.person.photo}}
                    @frame={{this.person.frame}}
                  />
                {{/if}}
                <div>
                  <strong>{{this.person.name}}</strong>
                  <span>{{this.person.detail}}</span>
                  {{#if this.person.note}}
                    <span>{{this.person.note}}</span>
                  {{/if}}
                  <span>{{plus this.turn}} of {{this.people.length}}</span>
                </div>
              </div>
            {{else if this.item.lead}}
              <div class='who' data-test-lead>
                {{#if this.item.lead.photo.url}}
                  <Portrait
                    class='photo'
                    @url={{this.item.lead.photo.url}}
                    @frame={{this.item.lead.photoFrame}}
                  />
                {{/if}}
                <div>
                  <strong>{{this.item.lead.name}}</strong>
                  <span>{{this.item.leadRole}}</span>
                </div>
              </div>
            {{/if}}

            <p
              class='clock {{if this.over "over"}}'
              role='timer'
              data-test-clock
            >{{clock this.secondsLeft}}</p>

            <div class='controls'>
              <Button
                class='control'
                @kind='secondary'
                @disabled={{this.cantGoBack}}
                {{on 'click' this.back}}
              >Back</Button>
              <Button
                class='control'
                @kind='secondary'
                @disabled={{this.notReady}}
                {{on 'click' this.togglePause}}
              >{{#if this.running}}Pause{{else if
                  this.started
                }}Resume{{else}}Start{{/if}}</Button>
              <Button
                class='control'
                @kind='primary'
                @disabled={{this.cantGoNext}}
                {{on 'click' this.next}}
              >Next</Button>
              {{#if this.started}}
                <Button
                  class='control'
                  @kind='text-only'
                  @disabled={{this.notReady}}
                  {{on 'click' this.startOver}}
                >Start over</Button>
              {{/if}}
            </div>
            <p class='next' data-test-next>{{#if this.upNext}}Next:
                {{this.upNext}}{{else}}Last item{{/if}}</p>

            {{#if this.item.cue}}
              <p class='cue'>{{this.item.cue}}</p>
            {{/if}}
            {{#if this.panel.length}}
              <ul class='panel' data-test-panel>
                {{#each this.panel as |row|}}
                  <li><strong>{{row.name}}</strong><span
                    >{{row.detail}}</span></li>
                {{/each}}
              </ul>
            {{/if}}
            {{#if this.person.lookingFor.length}}
              <div class='cue'>
                <h2>Wants to meet</h2>
                <ul>
                  {{#each this.person.lookingFor as |line|}}
                    <li>{{line}}</li>
                  {{/each}}
                </ul>
              </div>
            {{/if}}

          {{else}}
            <h1>No agenda yet</h1>
            <p>Edit this card and add the first item.</p>
          {{/if}}
        </section>

        <nav class='agenda' aria-label='Agenda'>
          <h2>{{@model.cardTitle}}</h2>
          <p>{{@model.chapter.cardTitle}} · {{this.plannedTotal}} minutes</p>
          <ol>
            {{#each this.items as |item i|}}
              <li>
                <button
                  type='button'
                  disabled={{this.notReady}}
                  class='row {{if (eq i this.index) "on"}}'
                  aria-current={{if (eq i this.index) 'step'}}
                  {{on 'click' (fn this.pick i)}}
                >
                  <span>{{plus i}}</span>
                  <span>{{item.title}}</span>
                  <span>{{item.minutes}} min</span>
                </button>
              </li>
            {{/each}}
          </ol>
        </nav>
      </div>
    </article>
    <style scoped>
      .run {
        container: run / inline-size;
        min-height: 100%;
        background: var(--background, var(--boxel-light));
        color: var(--foreground, var(--boxel-dark));
        font-family: var(--font-sans, inherit);
      }
      .layout {
        display: grid;
        grid-template-columns: minmax(0, 1fr) 20rem;
        gap: var(--boxel-sp-xl);
        padding: var(--boxel-sp-xl);
      }
      h1,
      h2,
      p,
      ul,
      ol {
        margin: 0;
      }
      .stage {
        display: grid;
        align-content: start;
        justify-items: start;
        gap: var(--boxel-sp-lg);
      }
      .eyebrow {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-xs) var(--boxel-sp);
        color: var(--muted-foreground, var(--boxel-450));
      }
      .pace {
        font-weight: 700;
        color: var(--foreground, var(--boxel-dark));
      }
      h1 {
        font-size: clamp(1.75rem, 5cqi, 3rem);
        line-height: 1.1;
        text-wrap: balance;
      }
      .who {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp);
      }
      .who > div {
        display: grid;
        gap: var(--boxel-sp-5xs);
      }
      .who strong {
        font-size: var(--boxel-font-size-xl);
        line-height: 1.2;
      }
      .who span {
        color: var(--muted-foreground, var(--boxel-450));
      }
      .photo {
        width: 6rem;
      }
      .clock {
        font-size: clamp(5rem, 22cqi, 13rem);
        font-weight: 800;
        line-height: 0.9;
        font-variant-numeric: tabular-nums;
      }
      .clock.over {
        color: var(--destructive, var(--boxel-danger));
      }
      .cue {
        max-width: 60ch;
        font-size: var(--boxel-font-size-lg);
        line-height: 1.5;
      }
      p.cue {
        white-space: pre-line;
      }
      .cue ul {
        padding-left: var(--boxel-sp-lg);
      }
      .panel {
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(13rem, 1fr));
        gap: var(--boxel-sp) var(--boxel-sp-lg);
        width: 100%;
        padding: 0;
        list-style: none;
      }
      .panel li {
        display: grid;
        align-content: start;
      }
      .panel strong {
        font-size: var(--boxel-font-size-lg);
        line-height: 1.3;
      }
      .panel span {
        color: var(--muted-foreground, var(--boxel-450));
      }
      h2 {
        font-size: var(--boxel-font-size);
        font-weight: 700;
      }
      .controls {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-xs);
      }
      .control {
        min-width: 7rem;
        min-height: 3rem;
      }
      .next,
      .agenda p {
        color: var(--muted-foreground, var(--boxel-450));
      }
      .agenda ol {
        margin-top: var(--boxel-sp);
        padding: 0;
        list-style: none;
      }
      .row {
        display: grid;
        grid-template-columns: 1.5rem minmax(0, 1fr) auto;
        gap: var(--boxel-sp-xs);
        width: 100%;
        min-height: 2.75rem;
        align-items: center;
        padding: var(--boxel-sp-xs);
        border: 0;
        border-top: 1px solid var(--border, var(--boxel-border-color));
        background: transparent;
        color: inherit;
        font: inherit;
        font-size: var(--boxel-font-size-sm);
        text-align: left;
        cursor: pointer;
      }
      .row.on {
        background: var(--primary, var(--boxel-dark));
        color: var(--primary-foreground, var(--boxel-light));
      }
      .row:focus-visible {
        outline: 2px solid var(--ring, var(--boxel-highlight));
        outline-offset: 2px;
      }
      @container run (width < 48rem) {
        .layout {
          grid-template-columns: minmax(0, 1fr);
          padding: var(--boxel-sp);
        }
      }
    </style>
  </template>
}

// Runs one meeting from start to finish. The clock lives in the tab that runs
// it and nothing is saved on the card, so anyone who can read it can use it.
// ponytail: one screen only. Save the position on the card if two screens ever
// need to follow each other.
export class RunSheet extends CardDef {
  static displayName = 'Meeting Run Sheet';
  static icon = TimerIcon;
  static prefersWideFormat = true;

  // leave blank for a sheet reused every week
  @field meetingDate = contains(DateField);
  @field chapter = linksTo(() => Chapter);
  // members marked Absent here are not called up
  @field attendance = linksTo(() => AttendanceSheet);
  // who is visiting this week, in the order to call them
  @field visitors = linksToMany(() => Visitor);
  @field agenda = containsMany(AgendaItem);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: RunSheet) {
      if (this.cardInfo?.name) return this.cardInfo.name;
      return this.meetingDate
        ? `Run sheet · ${dateLabel(this.meetingDate)}`
        : 'Run the meeting';
    },
  });

  static isolated = RunScreen;

  static edit = class Edit extends Component<typeof RunSheet> {
    <template>
      <div class='form'>
        <FieldContainer @label='Meeting date'><@fields.meetingDate
          /></FieldContainer>
        <FieldContainer @label='Chapter'><@fields.chapter /></FieldContainer>
        <FieldContainer @label='Attendance'><@fields.attendance
          /></FieldContainer>
        <FieldContainer @label='Visitors' @vertical={{true}}><@fields.visitors
          /></FieldContainer>
        <FieldContainer @label='Agenda' @vertical={{true}}><@fields.agenda
          /></FieldContainer>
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

  static embedded = class Embedded extends Component<typeof RunSheet> {
    <template><RunLine @model={{@model}} /></template>
  };

  static fitted = class Fitted extends Component<typeof RunSheet> {
    <template><RunLine @model={{@model}} /></template>
  };
}

const RunLine: TemplateOnlyComponent<{
  Args: { model: { cardTitle?: string; agenda?: AgendaItem[] } };
}> = <template>
  <div class='line'>
    <strong>{{@model.cardTitle}}</strong>
    <span>{{lengthOf @model}} items · {{minutesOf @model}} minutes</span>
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
      background: var(--card, var(--boxel-light));
      color: var(--card-foreground, var(--boxel-dark));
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

function lengthOf(sheet: { agenda?: AgendaItem[] }) {
  return itemsOf(sheet).length;
}
function minutesOf(sheet: { agenda?: AgendaItem[] }) {
  return total(itemsOf(sheet));
}
