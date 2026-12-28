import {
  CardDef,
  FieldDef,
  Component,
  field,
  contains,
  containsMany,
  linksTo,
  realmURL,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import BooleanField from '@cardstack/base/boolean';
import NumberField from '@cardstack/base/number';
import { tracked } from '@glimmer/tracking';
import { htmlSafe } from '@ember/template';
import { on } from '@ember/modifier';
import { fn, concat } from '@ember/helper';
import { eq } from '@cardstack/boxel-ui/helpers';
import { Button } from '@cardstack/pretui/components/button';
import GiftIcon from '@cardstack/boxel-icons/gift';
import SaveCardCommand from '@cardstack/boxel-host/tools/save-card';
import {
  draw,
  peopleShort,
  biggestHousehold,
  familyMatchesNeeded,
} from './draw';

export class Person extends FieldDef {
  static displayName = 'Person';
  @field name = contains(StringField);
  // People with the same household never draw each other: a couple, a family.
  @field household = contains(StringField);
  @field wishlist = contains(StringField);
}

export class Pair extends FieldDef {
  static displayName = 'Pair';
  @field giver = contains(StringField);
  @field receiver = contains(StringField);
}

// Household colours are data colours (one per household), not theme colours.
const HOUSEHOLD_COLOURS = 6;
const RING_R = 150;
const SIZE = 420;
const C = SIZE / 2;
// room either side for long names
const VIEW_W = SIZE + 120;

function householdsOf(people: Person[]): string[] {
  let seen: string[] = [];
  for (let p of people)
    if (p.household && !seen.includes(p.household)) seen.push(p.household);
  return seen;
}

function at(i: number, n: number, r = RING_R) {
  let a = (i / n) * Math.PI * 2 - Math.PI / 2;
  return { x: C + r * Math.cos(a), y: C + r * Math.sin(a) };
}

class Isolated extends Component<typeof SecretSanta> {
  @tracked newName = '';
  @tracked newHousehold = '';
  @tracked revealed: string | null = null;
  // a person picked to move into a household (e.g. someone added without one)
  @tracked moving: Person | null = null;
  @tracked drawCount = 0;

  get people(): Person[] {
    return (this.args.model.people ?? []).filter((p) => p?.name);
  }
  get households() {
    let names = householdsOf(this.people);
    return names.map((name, i) => ({
      name,
      colour: `hh-${i % HOUSEHOLD_COLOURS}`,
      members: this.people.filter((p) => p.household === name),
    }));
  }
  get unhoused() {
    return this.people.filter((p) => !p.household?.trim());
  }
  colourOf(household: string | undefined) {
    let i = householdsOf(this.people).indexOf(household ?? '');
    return i < 0 ? 'hh-none' : `hh-${i % HOUSEHOLD_COLOURS}`;
  }
  get short() {
    return peopleShort(this.people as any);
  }
  get loose() {
    return Boolean(this.args.model.allowFamilyMatches);
  }
  // blocked = no fair draw and the toggle is off
  get blocked() {
    return this.short > 0 && !(this.loose && this.people.length >= 2);
  }
  get looseMessage() {
    let big = biggestHousehold(this.people as any);
    let n = familyMatchesNeeded(this.people as any);
    let who = n === 1 ? '1 person draws' : `${n} people draw`;
    return `No fair draw for ${big.name}, so ${who} someone from their own household.`;
  }
  toggleLoose = (e: Event) => {
    this.args.model.allowFamilyMatches = (e.target as HTMLInputElement).checked;
  };
  get blockedMessage() {
    if (this.people.length < 2) return 'Add at least two people.';
    let big = biggestHousehold(this.people as any);
    let more = this.short === 1 ? '1 more person' : `${this.short} more people`;
    return `Too many from ${big.name}: more than half the group. Add ${more} from another household.`;
  }
  get ring() {
    let n = this.people.length;
    return this.people.map((p, i) => {
      let pos = at(i, n);
      let label = at(i, n, RING_R + 34);
      return {
        name: p.name,
        x: pos.x,
        y: pos.y,
        lx: label.x,
        ly: label.y,
        anchor: label.x < C - 8 ? 'end' : label.x > C + 8 ? 'start' : 'middle',
        colour: this.colourOf(p.household),
      };
    });
  }
  get arrows() {
    let pairs = this.args.model.pairs ?? [];
    let index = new Map(this.people.map((p, i) => [p.name, i]));
    let n = this.people.length;
    return pairs
      .filter((p) => index.has(p.giver) && index.has(p.receiver))
      .map((p, k) => {
        let a = at(index.get(p.giver)!, n, RING_R - 14);
        let b = at(index.get(p.receiver)!, n, RING_R - 14);
        // bend each arrow toward the centre so crossing arrows stay readable
        let mx = (a.x + b.x) / 2;
        let my = (a.y + b.y) / 2;
        let cx = mx + (C - mx) * 0.55;
        let cy = my + (C - my) * 0.55;
        let giver = this.people.find((x) => x.name === p.giver);
        let receiver = this.people.find((x) => x.name === p.receiver);
        return {
          same: Boolean(
            giver?.household && giver.household === receiver?.household,
          ),
          key: `${this.drawCount}:${p.giver}>${p.receiver}`,
          giver: p.giver,
          d: `M${a.x.toFixed(1)},${a.y.toFixed(1)} Q${cx.toFixed(1)},${cy.toFixed(1)} ${b.x.toFixed(1)},${b.y.toFixed(1)}`,
          colour: this.colourOf(giver?.household),
          delay: htmlSafe(`animation-delay: ${(0.55 + k * 0.09).toFixed(2)}s`),
          dim: this.revealed != null && this.revealed !== p.giver,
        };
      });
  }
  // a fresh object per draw re-renders the names, which replays the spin
  get spinKeys() {
    return [{ n: this.drawCount }];
  }
  get hasDraw() {
    return (this.args.model.pairs ?? []).length > 0;
  }
  get reveal() {
    if (!this.revealed) return null;
    let pair = (this.args.model.pairs ?? []).find(
      (p) => p.giver === this.revealed,
    );
    if (!pair) return null;
    let receiver = this.people.find((p) => p.name === pair!.receiver);
    let giver = this.people.find((p) => p.name === pair!.giver);
    return {
      same: Boolean(
        giver?.household && giver.household === receiver?.household,
      ),
      giver: pair.giver,
      receiver: pair.receiver,
      wishlist: receiver?.wishlist,
      colour: this.colourOf(receiver?.household),
    };
  }

  setName = (e: Event) => (this.newName = (e.target as HTMLInputElement).value);
  setHousehold = (e: Event) =>
    (this.newHousehold = (e.target as HTMLInputElement).value);

  // Changing who's in the group makes the old draw wrong, so it is cleared.
  // With someone picked to move, the household buttons move them; otherwise they add the typed name.
  // An empty household adds the person with no household yet.
  addTo = (household: string) => {
    household = household.trim();
    if (this.moving) {
      if (!household) return;
      this.moving.household = household;
      this.args.model.people = [...(this.args.model.people ?? [])];
      this.moving = null;
    } else {
      let name = this.newName.trim();
      if (!name) return;
      this.args.model.people = [
        ...(this.args.model.people ?? []),
        new Person({ name, household }),
      ];
    }
    this.args.model.pairs = [];
    this.revealed = null;
    this.newName = '';
    this.newHousehold = '';
  };
  addToNew = () => this.addTo(this.newHousehold);
  addWithout = () => this.addTo('');
  pickToMove = (person: Person) => {
    this.moving = this.moving === person ? null : person;
  };
  remove = (person: Person) => {
    if (this.moving === person) this.moving = null;
    this.args.model.people = (this.args.model.people ?? []).filter(
      (p) => p !== person,
    );
    this.args.model.pairs = [];
    this.revealed = null;
  };
  runDraw = () => {
    let pairs = draw(this.people as any, Math.random, { loose: this.loose });
    if (!pairs) return;
    this.revealed = null;
    this.drawCount++;
    this.args.model.pairs = pairs.map((p) => new Pair(p));
  };
  toggleReveal = (name: string) => {
    this.revealed = this.revealed === name ? null : name;
  };

  // Pass the phone: opens this group's pass-around card (made once, reused) from the first person.
  @tracked passing = false;
  @tracked passError = '';
  passPhone = async () => {
    let cx = this.args.context?.commandContext;
    let realm = (this.args.model as any)?.[realmURL]?.href;
    if (!cx || !realm) {
      this.passError = 'Open this card in Boxel to pass the phone.';
      return;
    }
    this.passing = true;
    this.passError = '';
    try {
      let pass =
        this.args.model.passCard ?? new SantaPass({ group: this.args.model });
      pass.turn = 0;
      let saved = (await new SaveCardCommand(cx).execute({
        card: pass,
        realm,
      } as any)) as SantaPass;
      this.args.model.passCard = saved;
      this.args.viewCard?.(saved, 'isolated');
    } catch (e: any) {
      this.passError = `Couldn't open the pass-around card: ${e?.message ?? e}`;
    } finally {
      this.passing = false;
    }
  };

  <template>
    <article class='santa'>
      <header class='head'>
        <GiftIcon class='icon' />
        <div>
          <h1>{{if @model.title @model.title 'Secret Santa'}}</h1>
          <p class='sub'>{{this.people.length}}
            people ·
            {{this.households.length}}
            households · nobody draws their own household</p>
        </div>
      </header>

      <div class='body'>
        <section class='households' data-santa-households>
          {{#each this.households as |h|}}
            <div class='household {{h.colour}}' data-santa-household={{h.name}}>
              <h2><span class='dot'></span>{{h.name}}</h2>
              <ul>
                {{#each h.members as |m|}}
                  <li data-santa-person={{m.name}}>
                    {{m.name}}
                    <button
                      class='x'
                      type='button'
                      aria-label='Remove {{m.name}}'
                      {{on 'click' (fn this.remove m)}}
                    >×</button>
                  </li>
                {{/each}}
              </ul>
            </div>
          {{/each}}

          {{#if this.unhoused.length}}
            <div class='household hh-none' data-santa-household=''>
              <h2><span class='dot'></span>No household yet</h2>
              <ul>
                {{#each this.unhoused as |m|}}
                  <li
                    data-santa-person={{m.name}}
                    class={{if (eq this.moving m) 'picked'}}
                  >
                    <button
                      class='pick'
                      type='button'
                      aria-pressed={{if (eq this.moving m) 'true' 'false'}}
                      data-santa-move={{m.name}}
                      {{on 'click' (fn this.pickToMove m)}}
                    >{{m.name}}</button>
                    <button
                      class='x'
                      type='button'
                      aria-label='Remove {{m.name}}'
                      {{on 'click' (fn this.remove m)}}
                    >×</button>
                  </li>
                {{/each}}
              </ul>
            </div>
          {{/if}}

          <div class='add'>
            {{#if this.moving}}
              <p class='moving' data-santa-moving>Move
                <strong>{{this.moving.name}}</strong>
                into a household</p>
            {{else}}
              <label class='field'>
                <span>Add someone</span>
                <input
                  data-santa-new-name
                  placeholder='Name'
                  value={{this.newName}}
                  {{on 'input' this.setName}}
                />
              </label>
            {{/if}}
            <div class='to'>
              <span class='to-label'>to</span>
              {{#each this.households as |h|}}
                <button
                  type='button'
                  class='chip {{h.colour}}'
                  data-santa-add-to={{h.name}}
                  {{on 'click' (fn this.addTo h.name)}}
                >{{h.name}}</button>
              {{/each}}
              {{#unless this.moving}}
                <button
                  type='button'
                  class='chip hh-none'
                  data-santa-add-without
                  {{on 'click' this.addWithout}}
                >No household yet</button>
              {{/unless}}
            </div>
            <div class='new-hh'>
              <input
                data-santa-new-household
                aria-label='New household name'
                placeholder='or a new household'
                value={{this.newHousehold}}
                {{on 'input' this.setHousehold}}
              />
              <button
                type='button'
                class='chip plain'
                data-santa-add-new
                {{on 'click' this.addToNew}}
              >Add</button>
            </div>
          </div>
        </section>

        <section class='draw-panel'>
          <svg
            class='ring {{if this.drawCount "spin"}}'
            viewBox='-60 0 {{VIEW_W}} {{SIZE}}'
            role='img'
            aria-label='Who gives to whom'
          >
            <defs>
              <marker
                id='santa-head'
                viewBox='0 0 10 10'
                refX='8'
                refY='5'
                markerWidth='7'
                markerHeight='7'
                orient='auto-start-reverse'
              >
                <path d='M0,0 L10,5 L0,10 z' fill='context-stroke' />
              </marker>
            </defs>
            <g class='arrows'>
              {{#each this.arrows key='key' as |a|}}
                <path
                  class='arrow
                    {{a.colour}}
                    {{if a.dim "dim"}}
                    {{if a.same "same"}}'
                  d={{a.d}}
                  style={{a.delay}}
                  pathLength='1'
                  marker-end='url(#santa-head)'
                />
              {{/each}}
            </g>
            {{#each this.spinKeys key='@identity' as |_k|}}
              <g class='names'>
                {{#each this.ring as |p|}}
                  <g
                    class='name
                      {{p.colour}}
                      {{if (eq this.revealed p.name) "on"}}'
                    data-santa-ring={{p.name}}
                    role='button'
                    aria-label='Show who {{p.name}} is buying for'
                    {{on 'click' (fn this.toggleReveal p.name)}}
                  >
                    <circle role='presentation' cx={{p.x}} cy={{p.y}} r='13' />
                    <text
                      role='presentation'
                      x={{p.lx}}
                      y={{p.ly}}
                      text-anchor={{p.anchor}}
                      dominant-baseline='middle'
                    >{{p.name}}</text>
                  </g>
                {{/each}}
              </g>
            {{/each}}
          </svg>

          {{#if this.blocked}}
            <p class='blocked' data-santa-blocked>{{this.blockedMessage}}</p>
          {{else if this.reveal}}
            <p class='reveal' data-santa-reveal>
              <strong>{{this.reveal.giver}}</strong>
              is buying for
              <strong
                class='{{this.reveal.colour}}'
              >{{this.reveal.receiver}}</strong>
              {{#if this.reveal.same}}<span class='wish'>Same household: the
                  group was too small to avoid it.</span>{{/if}}
              {{#if this.reveal.wishlist}}<span class='wish'>Wishlist:
                  {{this.reveal.wishlist}}</span>{{/if}}
            </p>
          {{else if this.short}}
            <p
              class='loose-note'
              data-santa-loose-note
            >{{this.looseMessage}}</p>
          {{else if this.hasDraw}}
            <p class='hint'>Everyone is matched. Tap a name to see who they're
              buying for.</p>
          {{else}}
            <p class='hint'>Ready to draw.</p>
          {{/if}}

          <div class='actions'>
            <Button
              @variant='primary'
              @disabled={{this.blocked}}
              data-santa-draw
              {{on 'click' this.runDraw}}
            >
              {{if this.hasDraw 'Draw again' 'Draw names'}}
            </Button>
            {{#if this.hasDraw}}
              <Button
                @variant='secondary'
                @disabled={{this.passing}}
                data-santa-pass-phone
                {{on 'click' this.passPhone}}
              >Pass the phone</Button>
            {{/if}}
          </div>

          <label class='toggle'>
            <input
              type='checkbox'
              data-santa-loose
              checked={{this.loose}}
              {{on 'change' this.toggleLoose}}
            />
            <span>Allow matches inside a household when there's no other way</span>
          </label>
          {{#if this.passError}}<p class='blocked'>{{this.passError}}</p>{{/if}}
        </section>
      </div>
    </article>

    <style scoped>
      .santa {
        --hh-0: oklch(0.58 0.19 25);
        --hh-1: oklch(0.55 0.13 150);
        --hh-2: oklch(0.62 0.14 75);
        --hh-3: oklch(0.55 0.14 250);
        --hh-4: oklch(0.55 0.16 320);
        --hh-5: oklch(0.55 0.1 200);
        container-type: inline-size;
        min-height: 100%;
        padding: var(--boxel-sp-lg);
        background: var(--background);
        color: var(--foreground);
        font-family: var(--boxel-font-family, inherit);
      }
      .hh-0 {
        --hh: var(--hh-0);
      }
      .hh-1 {
        --hh: var(--hh-1);
      }
      .hh-2 {
        --hh: var(--hh-2);
      }
      .hh-3 {
        --hh: var(--hh-3);
      }
      .hh-4 {
        --hh: var(--hh-4);
      }
      .hh-5 {
        --hh: var(--hh-5);
      }
      .hh-none {
        --hh: var(--muted-foreground);
      }
      .head {
        display: flex;
        gap: var(--boxel-sp-sm);
        align-items: center;
        margin-bottom: var(--boxel-sp-lg);
      }
      .icon {
        width: 2.5rem;
        height: 2.5rem;
        color: var(--hh-0);
        flex-shrink: 0;
      }
      h1 {
        margin: 0;
        font-size: var(--boxel-font-size-xl);
        line-height: var(--boxel-line-height-xl);
      }
      .sub {
        margin: 0;
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-sm);
      }
      .body {
        display: grid;
        grid-template-columns: minmax(16rem, 1fr) minmax(20rem, 1.3fr);
        gap: var(--boxel-sp-lg);
        align-items: start;
      }
      @container (max-width: 44rem) {
        .body {
          grid-template-columns: 1fr;
        }
      }
      .households {
        display: grid;
        gap: var(--boxel-sp-sm);
      }
      .household {
        border: 1px solid var(--border);
        border-left: 4px solid var(--hh);
        border-radius: var(--boxel-border-radius);
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
        background: var(--card);
        color: var(--card-foreground);
        animation: pop 0.3s ease-out;
      }
      h2 {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-xxs);
        margin: 0 0 var(--boxel-sp-xxs);
        font-size: var(--boxel-font-size);
      }
      .dot {
        width: 0.625rem;
        height: 0.625rem;
        border-radius: 50%;
        background: var(--hh);
      }
      ul {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-xxs);
        margin: 0;
        padding: 0;
        list-style: none;
      }
      li {
        display: inline-flex;
        align-items: center;
        gap: var(--boxel-sp-5xs, 0.125rem);
        padding: var(--boxel-sp-5xs, 0.125rem) var(--boxel-sp-xs);
        border-radius: 999px;
        background: color-mix(in oklch, var(--hh) 14%, transparent);
        font-size: var(--boxel-font-size-sm);
        animation: pop 0.3s ease-out;
      }
      .x {
        border: 0;
        background: none;
        color: var(--muted-foreground);
        cursor: pointer;
        padding: 0 0.125rem;
        font-size: var(--boxel-font-size-sm);
      }
      .pick {
        font: inherit;
        color: inherit;
        border: 0;
        background: none;
        padding: 0;
        cursor: pointer;
      }
      li.picked {
        outline: 2px solid var(--ring);
        outline-offset: 1px;
      }
      .moving {
        margin: 0;
        font-size: var(--boxel-font-size-sm);
      }
      .add {
        display: grid;
        gap: var(--boxel-sp-xs);
        padding: var(--boxel-sp-sm);
        border: 1px dashed var(--border);
        border-radius: var(--boxel-border-radius);
      }
      .field {
        display: grid;
        gap: var(--boxel-sp-5xs, 0.125rem);
        font-size: var(--boxel-font-size-sm);
        color: var(--muted-foreground);
      }
      input {
        font: inherit;
        color: var(--foreground);
        background: var(--background);
        border: 1px solid var(--border);
        border-radius: var(--boxel-border-radius-sm);
        padding: var(--boxel-sp-xxs) var(--boxel-sp-xs);
        min-width: 0;
      }
      input:focus-visible {
        outline: 2px solid var(--ring);
        outline-offset: 1px;
      }
      .to,
      .new-hh {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-xxs);
        align-items: center;
      }
      .new-hh input {
        flex: 1;
      }
      .to-label {
        font-size: var(--boxel-font-size-sm);
        color: var(--muted-foreground);
      }
      .chip {
        font: inherit;
        font-size: var(--boxel-font-size-sm);
        cursor: pointer;
        border-radius: 999px;
        padding: var(--boxel-sp-5xs, 0.125rem) var(--boxel-sp-xs);
        border: 1px solid var(--hh);
        color: var(--hh);
        background: var(--card);
        transition: background var(--boxel-transition, 0.15s);
      }
      .chip:hover {
        background: color-mix(in oklch, var(--hh) 14%, var(--card));
      }
      .chip.plain {
        --hh: var(--foreground);
      }
      .draw-panel {
        display: grid;
        gap: var(--boxel-sp-sm);
        justify-items: center;
        padding: var(--boxel-sp);
        border: 1px solid var(--border);
        border-radius: var(
          --boxel-border-radius-lg,
          var(--boxel-border-radius)
        );
        background: var(--card);
        color: var(--card-foreground);
      }
      .ring {
        width: 100%;
        max-width: 28rem;
        overflow: visible;
      }
      .ring.spin .names {
        animation: spin 0.7s cubic-bezier(0.3, 0.7, 0.2, 1);
        transform-origin: 50% 50%;
        transform-box: view-box;
      }
      .name {
        cursor: pointer;
      }
      .name circle {
        fill: var(--hh);
        stroke: var(--card);
        stroke-width: 3px;
        transition: r 0.2s;
      }
      .name.on circle {
        r: 17;
      }
      .name text {
        fill: var(--card-foreground);
        font-size: 0.875rem;
        font-weight: 600;
      }
      .arrow {
        fill: none;
        stroke: var(--hh);
        stroke-width: 2.5px;
        stroke-linecap: round;
        stroke-dasharray: 1;
        stroke-dashoffset: 1;
        animation: draw-on 0.5s ease-out forwards;
        transition: opacity 0.2s;
      }
      .arrow.dim {
        opacity: 0.12;
      }
      .arrow.same {
        stroke-width: 3.5px;
      }
      .loose-note {
        margin: 0;
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
        border-radius: var(--boxel-border-radius);
        background: var(--muted);
        color: var(--muted-foreground);
        text-align: center;
        animation: pop 0.3s ease-out;
      }
      .actions {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-xs);
        justify-content: center;
      }
      .toggle {
        display: flex;
        gap: var(--boxel-sp-xs);
        align-items: center;
        font-size: var(--boxel-font-size-sm);
        color: var(--muted-foreground);
        cursor: pointer;
      }
      .toggle input {
        width: 1rem;
        height: 1rem;
        accent-color: var(--primary);
      }
      .blocked {
        margin: 0;
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
        border-radius: var(--boxel-border-radius);
        background: color-mix(in oklch, var(--destructive) 12%, var(--card));
        color: var(--destructive);
        font-weight: 600;
        text-align: center;
        animation: pop 0.3s ease-out;
      }
      .hint,
      .reveal {
        margin: 0;
        text-align: center;
        color: var(--muted-foreground);
      }
      .reveal {
        color: var(--card-foreground);
        font-size: var(--boxel-font-size-lg);
        display: grid;
        gap: var(--boxel-sp-5xs, 0.125rem);
        animation: pop 0.3s ease-out;
      }
      .reveal strong[class^='hh-'] {
        color: var(--hh);
      }
      .wish {
        font-size: var(--boxel-font-size-sm);
        color: var(--muted-foreground);
      }
      @keyframes draw-on {
        to {
          stroke-dashoffset: 0;
        }
      }
      @keyframes spin {
        from {
          transform: rotate(-200deg);
        }
        to {
          transform: rotate(0deg);
        }
      }
      @keyframes pop {
        from {
          opacity: 0;
          transform: scale(0.94);
        }
        to {
          opacity: 1;
          transform: scale(1);
        }
      }
      @media (prefers-reduced-motion: reduce) {
        .arrow,
        .ring.spin .names,
        .household,
        li,
        .blocked,
        .reveal {
          animation: none;
        }
        .arrow {
          stroke-dashoffset: 0;
        }
      }
    </style>
  </template>
}

export class SecretSanta extends CardDef {
  static displayName = 'Secret Santa';
  static icon = GiftIcon;
  @field title = contains(StringField);
  @field people = containsMany(Person);
  @field pairs = containsMany(Pair);
  // off: no draw until every match can be outside its household; on: draw anyway, with the fewest matches inside one
  @field allowFamilyMatches = contains(BooleanField);
  // the per-person reveal cards made for this group
  // the pass-around card for this group: one phone, one person at a time
  @field passCard = linksTo(() => SantaPass);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: SecretSanta) {
      return this.title ?? 'Secret Santa';
    },
  });

  static isolated = Isolated;

  static fitted = class Fitted extends Component<typeof this> {
    get count() {
      return (this.args.model.people ?? []).length;
    }
    <template>
      <div class='fit'>
        <GiftIcon class='icon' />
        <div class='txt'>
          <strong>{{if @model.title @model.title 'Secret Santa'}}</strong>
          <span>{{this.count}} people</span>
        </div>
      </div>
      <style scoped>
        .fit {
          display: flex;
          gap: var(--boxel-sp-xs);
          align-items: center;
          height: 100%;
          padding: var(--boxel-sp-xs);
          overflow: hidden;
        }
        .icon {
          width: 1.75rem;
          height: 1.75rem;
          flex-shrink: 0;
          color: oklch(0.58 0.19 25);
        }
        .txt {
          display: grid;
          min-width: 0;
        }
        strong,
        span {
          overflow: hidden;
          text-overflow: ellipsis;
          white-space: nowrap;
        }
        span {
          font-size: var(--boxel-font-size-sm);
          color: var(--muted-foreground);
        }
      </style>
    </template>
  };
}

// Pass the phone: one phone goes round the table and shows one person at a time, in order.
// "Pass the phone to Justin" -> Justin taps "I'm Justin" -> "Justin, you're Secret Santa for..." ->
// Reveal -> Hide and pass on. Only `turn` is saved, so a locked phone picks up where it was.
class PassIsolated extends Component<typeof SantaPass> {
  // handover: waiting for the named person to take the phone; ready: theirs, not revealed; shown
  @tracked stage: 'handover' | 'ready' | 'shown' = 'handover';

  get order() {
    let group = this.args.model.group;
    let pairs = group?.pairs ?? [];
    return (group?.people ?? [])
      .filter((p) => p?.name && pairs.some((x) => x.giver === p.name))
      .map((p) => p.name);
  }
  get turn() {
    return Math.max(0, this.args.model.turn ?? 0);
  }
  get current() {
    return this.order[this.turn] ?? null;
  }
  get next() {
    return this.order[this.turn + 1] ?? null;
  }
  get done() {
    return this.order.length > 0 && this.turn >= this.order.length;
  }
  get match() {
    let group = this.args.model.group;
    let pair = (group?.pairs ?? []).find((p) => p.giver === this.current);
    if (!pair) return null;
    let receiver = (group?.people ?? []).find((p) => p.name === pair!.receiver);
    return { name: pair.receiver, wishlist: receiver?.wishlist };
  }
  // the side checklist: everyone in turn order, done / now / waiting (names only, never matches)
  get checklist() {
    return this.order.map((name, i) => ({
      name,
      state: i < this.turn ? 'done' : i === this.turn ? 'now' : 'waiting',
    }));
  }
  get doneCount() {
    return Math.min(this.turn, this.order.length);
  }
  get barStyle() {
    let pct = this.order.length
      ? (this.doneCount / this.order.length) * 100
      : 0;
    return htmlSafe(`width: ${pct.toFixed(1)}%`);
  }
  get progress() {
    return `${Math.min(this.turn + 1, this.order.length)} of ${this.order.length}`;
  }

  takePhone = () => (this.stage = 'ready');
  reveal = () => (this.stage = 'shown');
  passOn = () => {
    this.args.model.turn = this.turn + 1;
    this.stage = 'handover';
  };
  startOver = () => {
    this.args.model.turn = 0;
    this.stage = 'handover';
  };

  <template>
    <div class='frame'>
      <div class='layout'>
        {{#if this.order.length}}
          <aside
            class='checklist'
            data-santa-checklist
            aria-label='Who has looked'
          >
            <p class='done-count'>{{this.doneCount}}
              of
              {{this.order.length}}
              done</p>
            <div
              class='bar'
              role='progressbar'
              aria-valuemin='0'
              aria-valuemax={{this.order.length}}
              aria-valuenow={{this.doneCount}}
            >
              <span class='fill' style={{this.barStyle}}></span>
            </div>
            <ol>
              {{#each this.checklist as |row|}}
                <li
                  class='row {{row.state}}'
                  data-santa-check={{row.name}}
                  data-state={{row.state}}
                >
                  <span class='mark' aria-hidden='true'>{{if
                      (eq row.state 'done')
                      '✓'
                      ''
                    }}</span>
                  <span class='who-name'>{{row.name}}</span>
                  <span class='sr-only'>{{if
                      (eq row.state 'done')
                      'done'
                      (if (eq row.state 'now') 'their turn' 'waiting')
                    }}</span>
                </li>
              {{/each}}
            </ol>
          </aside>
        {{/if}}
        <article class='pass'>
          <GiftIcon class='icon' />
          {{#if this.done}}
            <h1 class='big'>Everyone has their match.</h1>
            <p class='lead'>Happy shopping. Keep it secret.</p>
            <Button
              @variant='ghost'
              data-santa-start-over
              {{on 'click' this.startOver}}
            >Start again from the first person</Button>
          {{else if this.current}}
            <p class='progress'>{{this.progress}}</p>
            {{#if (eq this.stage 'handover')}}
              <p class='lead'>Pass the phone to</p>
              <h1
                class='big'
                data-santa-turn={{this.current}}
              >{{this.current}}</h1>
              <Button
                @variant='primary'
                data-santa-take
                {{on 'click' this.takePhone}}
              >I'm {{this.current}}</Button>
            {{else}}
              <h1 class='big'>{{this.current}},</h1>
              <p class='lead'>you're Secret Santa for…</p>
              {{#if (eq this.stage 'shown')}}
                <div class='match' data-santa-match>
                  <strong class='who'>{{this.match.name}}</strong>
                  {{#if this.match.wishlist}}<span class='wish'>Wishlist:
                      {{this.match.wishlist}}</span>{{/if}}
                </div>
                <Button
                  @variant='secondary'
                  data-santa-pass-on
                  {{on 'click' this.passOn}}
                >
                  {{if
                    this.next
                    (concat 'Hide and pass to ' this.next)
                    'Hide, that was everyone'
                  }}
                </Button>
              {{else}}
                <div class='match hidden' aria-hidden='true'>?</div>
                <Button
                  @variant='primary'
                  data-santa-reveal
                  {{on 'click' this.reveal}}
                >Reveal</Button>
              {{/if}}
            {{/if}}
          {{else}}
            <h1 class='big'>Names haven't been drawn yet.</h1>
            <p class='lead'>Draw names in
              {{if @model.group.title @model.group.title 'the group'}}
              first.</p>
          {{/if}}
        </article>
      </div>
    </div>
    <style scoped>
      .frame {
        container-type: inline-size;
        display: grid;
        min-height: 100%;
      }
      .layout {
        display: grid;
        grid-template-columns: minmax(11rem, 14rem) 1fr;
        background: var(--background);
      }
      .layout:not(:has(.checklist)) {
        grid-template-columns: 1fr;
      }
      .checklist {
        display: grid;
        align-content: start;
        gap: var(--boxel-sp-xs);
        padding: var(--boxel-sp-lg) var(--boxel-sp);
        border-right: 1px solid var(--border);
        background: var(--muted);
        color: var(--foreground);
      }
      .done-count {
        margin: 0;
        font-size: var(--boxel-font-size-sm);
        font-weight: 600;
      }
      .bar {
        height: 0.5rem;
        border-radius: 999px;
        background: var(--border);
        overflow: hidden;
      }
      .fill {
        display: block;
        height: 100%;
        border-radius: inherit;
        background: var(--primary);
        transition: width 0.4s ease-out;
      }
      ol {
        display: grid;
        gap: var(--boxel-sp-5xs, 0.125rem);
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .row {
        display: flex;
        gap: var(--boxel-sp-xs);
        align-items: center;
        padding: var(--boxel-sp-xxs) var(--boxel-sp-xs);
        border-radius: var(--boxel-border-radius-sm);
        font-size: var(--boxel-font-size-sm);
      }
      .mark {
        display: grid;
        place-items: center;
        width: 1.125rem;
        height: 1.125rem;
        flex-shrink: 0;
        border: 1px solid var(--border);
        border-radius: 50%;
        font-size: 0.6875rem;
        background: var(--card);
      }
      .row.done {
        color: var(--muted-foreground);
      }
      .row.done .who-name {
        text-decoration: line-through;
      }
      .row.done .mark {
        border-color: var(--primary);
        background: var(--primary);
        color: var(--primary-foreground);
      }
      .row.now {
        background: var(--card);
        font-weight: 600;
        box-shadow: inset 3px 0 0 var(--primary);
      }
      .row.now .mark {
        border-color: var(--primary);
      }
      .sr-only {
        position: absolute;
        width: 1px;
        height: 1px;
        overflow: hidden;
        clip-path: inset(50%);
        white-space: nowrap;
      }
      /* phone-narrow: the checklist becomes a strip across the top */
      @container (max-width: 34rem) {
        .layout {
          grid-template-columns: 1fr;
          grid-template-rows: auto 1fr;
        }
        .checklist {
          border-right: 0;
          border-bottom: 1px solid var(--border);
          padding: var(--boxel-sp-sm);
        }
        ol {
          display: flex;
          flex-wrap: wrap;
          gap: var(--boxel-sp-xxs);
        }
        .row {
          padding: var(--boxel-sp-5xs, 0.125rem) var(--boxel-sp-xs);
        }
      }
      .pass {
        display: grid;
        gap: var(--boxel-sp-sm);
        justify-items: center;
        align-content: center;
        min-height: 100%;
        padding: var(--boxel-sp-xl) var(--boxel-sp-lg);
        background: var(--background);
        color: var(--foreground);
        text-align: center;
      }
      .icon {
        width: 3.5rem;
        height: 3.5rem;
        color: oklch(0.58 0.19 25);
      }
      .progress {
        margin: 0;
        font-size: var(--boxel-font-size-sm);
        color: var(--muted-foreground);
      }
      .big {
        margin: 0;
        font-size: var(--boxel-font-size-2xl, 2rem);
        line-height: 1.15;
        animation: rise 0.3s ease-out;
      }
      .lead {
        margin: 0;
        font-size: var(--boxel-font-size-lg);
        color: var(--muted-foreground);
      }
      .match {
        display: grid;
        gap: var(--boxel-sp-xxs);
        place-content: center;
        min-width: 16rem;
        min-height: 8rem;
        padding: var(--boxel-sp-lg);
        border-radius: var(
          --boxel-border-radius-lg,
          var(--boxel-border-radius)
        );
        border: 2px solid var(--primary);
        background: color-mix(in oklch, var(--primary) 10%, var(--card));
        color: var(--card-foreground);
        animation: flip 0.45s cubic-bezier(0.2, 0.8, 0.2, 1);
      }
      .match.hidden {
        border-style: dashed;
        border-color: var(--border);
        background: var(--muted);
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-2xl, 2rem);
        font-weight: 700;
        animation: none;
      }
      .who {
        font-size: var(--boxel-font-size-2xl, 2rem);
      }
      .wish {
        font-size: var(--boxel-font-size-sm);
        color: var(--muted-foreground);
      }
      @keyframes flip {
        from {
          opacity: 0;
          transform: perspective(40rem) rotateX(-75deg);
        }
        to {
          opacity: 1;
          transform: perspective(40rem) rotateX(0);
        }
      }
      @keyframes rise {
        from {
          opacity: 0;
          transform: translateY(0.5rem);
        }
        to {
          opacity: 1;
          transform: none;
        }
      }
      @media (prefers-reduced-motion: reduce) {
        .match,
        .big {
          animation: none;
        }
      }
    </style>
  </template>
}

export class SantaPass extends CardDef {
  static displayName = 'Secret Santa: pass the phone';
  static icon = GiftIcon;
  @field group = linksTo(() => SecretSanta);
  // whose turn it is: an index into the group's people who have a match
  @field turn = contains(NumberField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: SantaPass) {
      return `Pass the phone: ${this.group?.title ?? 'Secret Santa'}`;
    },
  });

  static isolated = PassIsolated;

  static fitted = class Fitted extends Component<typeof this> {
    <template>
      <div class='tile'>
        <GiftIcon class='icon' />
        <div class='txt'>
          <strong>Pass the phone</strong>
          <span>{{if
              @model.group.title
              @model.group.title
              'Secret Santa'
            }}</span>
        </div>
      </div>
      <style scoped>
        .tile {
          display: flex;
          gap: var(--boxel-sp-xs);
          align-items: center;
          height: 100%;
          padding: var(--boxel-sp-xs);
          overflow: hidden;
        }
        .icon {
          width: 1.5rem;
          height: 1.5rem;
          flex-shrink: 0;
          color: oklch(0.58 0.19 25);
        }
        .txt {
          display: grid;
          min-width: 0;
        }
        strong,
        span {
          overflow: hidden;
          text-overflow: ellipsis;
          white-space: nowrap;
        }
        span {
          font-size: var(--boxel-font-size-sm);
          color: var(--muted-foreground);
        }
      </style>
    </template>
  };
}
