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
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn, concat } from '@ember/helper';
import { eq } from '@cardstack/boxel-ui/helpers';
import { Alert } from '@cardstack/pretui/components/alert';
import { Button } from '@cardstack/pretui/components/button';
import { IconButton } from '@cardstack/pretui/components/icon-button';
import { Input } from '@cardstack/pretui/components/input';
import { Switch } from '@cardstack/pretui/components/switch';
import GiftIcon from '@cardstack/boxel-icons/gift';
import XIcon from '@cardstack/boxel-icons/x';
import SaveCardCommand from '@cardstack/boxel-host/tools/save-card';
import {
  draw,
  duplicateName,
  isCurrent,
  nameKey,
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

// One chart colour per household, in the order households were added.
const HOUSEHOLD_COLOURS = 7;

function named(people: Person[] | undefined): Person[] {
  return (people ?? []).filter((p) => p?.name?.trim());
}

// The group: add people, then draw. Nobody's match is shown here; the pass-around card does that.
class Isolated extends Component<typeof SecretSanta> {
  @tracked newName = '';
  @tracked newHousehold = '';
  @tracked nameError = '';
  @tracked namingHousehold = false;
  // a person picked to move into a household (someone added on their own)
  @tracked moving: Person | null = null;
  @tracked passing = false;
  @tracked passError = '';

  get people(): Person[] {
    return named(this.args.model.people);
  }
  get households() {
    // "The Tans" and "the tans" are one household, shown as first typed
    let names = new Map<string, string>();
    for (let p of this.people) {
      let name = p.household?.trim();
      if (name && !names.has(nameKey(name))) names.set(nameKey(name), name);
    }
    return [...names].map(([key, name], i) => ({
      name,
      dot: `dot hh-${i % HOUSEHOLD_COLOURS}`,
      members: this.people.filter((p) => nameKey(p.household) === key),
    }));
  }
  get unhoused() {
    return this.people.filter((p) => !p.household?.trim());
  }
  get loose() {
    return Boolean(this.args.model.allowFamilyMatches);
  }
  // one household is more than half the group, so no fair draw exists
  get tooMany() {
    return this.people.length >= 2 && peopleShort(this.people as any) > 0;
  }
  get duplicate() {
    return duplicateName(this.people as any);
  }
  get drawn() {
    return isCurrent(
      this.people as any,
      (this.args.model.pairs ?? []) as any,
      this.loose,
    );
  }
  get canDraw() {
    return (
      this.people.length >= 2 &&
      !this.duplicate &&
      (!this.tooMany || this.loose)
    );
  }
  get blockedMessage() {
    if (this.duplicate) {
      return `Two people are called ${this.duplicate}. Remove one and add them again with a surname or an initial.`;
    }
    if (!this.tooMany || this.loose) return '';
    let short = peopleShort(this.people as any);
    let big = biggestHousehold(this.people as any);
    let more = short === 1 ? '1 more person' : `${short} more people`;
    return `Too many from ${big.name}: more than half the group. Add ${more} from another household.`;
  }
  get looseMessage() {
    if (!this.tooMany || !this.loose) return '';
    let n = familyMatchesNeeded(this.people as any);
    let who = n === 1 ? '1 person draws' : `${n} people draw`;
    return `${who} someone from their own household.`;
  }

  setName = (value: string) => {
    this.newName = value;
    this.nameError = '';
  };
  setHousehold = (value: string) => (this.newHousehold = value);
  nameKey = (e: Event) => {
    if ((e as KeyboardEvent).key === 'Enter') this.add('');
  };
  householdKey = (e: Event) => {
    if ((e as KeyboardEvent).key === 'Enter') this.addToNew();
  };

  // With someone picked to move, a household button moves them; otherwise it adds the typed name.
  // An empty household adds the person on their own.
  add = (household: string) => {
    household = household.trim();
    if (this.moving) {
      if (!household) return;
      this.moving.household = household;
      this.args.model.people = [...(this.args.model.people ?? [])];
      this.moving = null;
    } else {
      let name = this.newName.trim();
      if (!name) return;
      if (duplicateName([...this.people, { name, household }] as any)) {
        this.nameError = `There's already a ${name}. Add a surname or an initial.`;
        return;
      }
      this.args.model.people = [
        ...(this.args.model.people ?? []),
        new Person({ name, household }),
      ];
    }
    this.newName = '';
    this.newHousehold = '';
    this.namingHousehold = false;
  };
  addAlone = () => this.add('');
  addToNew = () => this.add(this.newHousehold);
  nameHousehold = () => (this.namingHousehold = true);
  pickToMove = (person: Person) => {
    this.moving = this.moving === person ? null : person;
  };
  remove = (person: Person) => {
    if (this.moving === person) this.moving = null;
    this.args.model.people = (this.args.model.people ?? []).filter(
      (p) => p !== person,
    );
  };
  setLoose = (checked: boolean) => {
    this.args.model.allowFamilyMatches = checked;
  };
  runDraw = () => {
    let pairs = draw(this.people as any, Math.random, { loose: this.loose });
    if (!pairs) return;
    this.args.model.pairs = pairs.map((p) => new Pair(p));
    // a new draw starts the pass-around again from the first person
    if (this.args.model.passCard) this.args.model.passCard.seen = [];
  };

  // Opens this group's pass-around card (made once, reused) at the first person.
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
      pass.seen = [];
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
        <GiftIcon width='32' height='32' aria-hidden='true' />
        <h1>{{@model.cardTitle}}</h1>
      </header>

      <section class='households' data-santa-households>
        {{#each this.households as |h|}}
          <div data-santa-household={{h.name}}>
            <h2><span class={{h.dot}} aria-hidden='true'></span>{{h.name}}</h2>
            <ul>
              {{#each h.members as |m|}}
                <li data-santa-person={{m.name}}>
                  {{m.name}}
                  <IconButton
                    @label={{concat 'Remove ' m.name}}
                    @icon={{XIcon}}
                    @appearance='plain'
                    @shape='pill'
                    @size='xs'
                    {{on 'click' (fn this.remove m)}}
                  />
                </li>
              {{/each}}
            </ul>
          </div>
        {{/each}}

        {{#if this.unhoused.length}}
          <div data-santa-household=''>
            <h2><span class='dot' aria-hidden='true'></span>On their own</h2>
            <ul>
              {{#each this.unhoused as |m|}}
                <li data-santa-person={{m.name}}>
                  <Button
                    @appearance={{if (eq this.moving m) 'filled' 'plain'}}
                    @shape='pill'
                    @size='s'
                    aria-label={{concat 'Move ' m.name ' into a household'}}
                    aria-pressed={{if (eq this.moving m) 'true' 'false'}}
                    data-santa-move={{m.name}}
                    {{on 'click' (fn this.pickToMove m)}}
                  >{{m.name}}</Button>
                  <IconButton
                    @label={{concat 'Remove ' m.name}}
                    @icon={{XIcon}}
                    @appearance='plain'
                    @shape='pill'
                    @size='xs'
                    {{on 'click' (fn this.remove m)}}
                  />
                </li>
              {{/each}}
            </ul>
          </div>
        {{/if}}
      </section>

      <section class='add'>
        {{#if this.moving}}
          <p data-santa-moving>Move <strong>{{this.moving.name}}</strong> to</p>
        {{else}}
          <div class='row'>
            <div class='grow'>
              <Input
                @value={{this.newName}}
                @placeholder='Add a name'
                @onInput={{this.setName}}
                @invalid={{if this.nameError true false}}
                @errorMessage={{this.nameError}}
                aria-label='Name'
                data-santa-new-name
                {{on 'keydown' this.nameKey}}
              />
            </div>
            <Button
              @appearance='outlined'
              data-santa-add-without
              {{on 'click' this.addAlone}}
            >Add</Button>
          </div>
        {{/if}}
        <div class='row'>
          {{#each this.households as |h|}}
            <Button
              @appearance='outlined'
              @shape='pill'
              @size='s'
              aria-label={{concat (if this.moving 'Move to ' 'Add to ') h.name}}
              data-santa-add-to={{h.name}}
              {{on 'click' (fn this.add h.name)}}
            >{{h.name}}</Button>
          {{/each}}
          {{#if this.namingHousehold}}
            <div class='grow'>
              <Input
                @value={{this.newHousehold}}
                @placeholder='Household name'
                @onInput={{this.setHousehold}}
                aria-label='New household name'
                data-santa-new-household
                {{on 'keydown' this.householdKey}}
              />
            </div>
            <Button
              @appearance='outlined'
              @size='s'
              data-santa-add-new
              {{on 'click' this.addToNew}}
            >Add</Button>
          {{else}}
            <Button
              @appearance='plain'
              @shape='pill'
              @size='s'
              data-santa-name-household
              {{on 'click' this.nameHousehold}}
            >New household</Button>
          {{/if}}
        </div>
      </section>

      <section class='draw'>
        {{#if this.blockedMessage}}
          <Alert
            @tone='danger'
            data-santa-blocked
          >{{this.blockedMessage}}</Alert>
        {{/if}}
        {{#if this.looseMessage}}
          <Alert
            @tone='warning'
            data-santa-loose-note
          >{{this.looseMessage}}</Alert>
        {{/if}}
        {{#if this.passError}}
          <Alert @tone='danger'>{{this.passError}}</Alert>
        {{/if}}
        {{#if this.tooMany}}
          <label class='toggle'>
            <Switch
              @checked={{this.loose}}
              @onCheckedChange={{this.setLoose}}
              data-santa-loose
            />
            Allow matches inside a household
          </label>
        {{/if}}
        {{#if this.drawn}}
          <p data-santa-drawn>Names are drawn.</p>
          <div class='row'>
            <Button
              @tone='primary'
              @appearance='accent'
              @size='l'
              @busy={{this.passing}}
              data-santa-pass-phone
              {{on 'click' this.passPhone}}
            >Pass the phone</Button>
            <Button
              @appearance='plain'
              @size='l'
              data-santa-draw
              {{on 'click' this.runDraw}}
            >Draw again</Button>
          </div>
        {{else if this.canDraw}}
          <Button
            @tone='primary'
            @appearance='accent'
            @size='l'
            data-santa-draw
            {{on 'click' this.runDraw}}
          >Draw names</Button>
        {{/if}}
      </section>
    </article>

    <style scoped>
      .santa {
        container-type: inline-size;
        display: grid;
        align-content: start;
        gap: var(--boxel-sp-lg);
        height: 100%;
        overflow-y: auto;
        padding: var(--boxel-sp-lg);
      }
      .head,
      h2,
      li,
      .row,
      .toggle {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
      .households,
      .add,
      .draw {
        display: grid;
        gap: var(--boxel-sp-sm);
        justify-items: start;
      }
      .add {
        justify-items: stretch;
      }
      /* the name field grows an error line; the buttons stay level with the field */
      .add .row {
        align-items: flex-start;
      }
      h2 {
        margin-bottom: var(--boxel-sp-xxs);
      }
      .dot {
        width: 0.625rem;
        height: 0.625rem;
        flex-shrink: 0;
        border-radius: 50%;
        background: var(--muted-foreground);
      }
      .hh-0 {
        background: var(--chart-1);
      }
      .hh-1 {
        background: var(--chart-2);
      }
      .hh-2 {
        background: var(--chart-3);
      }
      .hh-3 {
        background: var(--chart-4);
      }
      .hh-4 {
        background: var(--chart-5);
      }
      .hh-5 {
        background: var(--chart-6);
      }
      .hh-6 {
        background: var(--chart-7);
      }
      ul,
      .row {
        flex-wrap: wrap;
      }
      ul {
        display: flex;
        gap: var(--boxel-sp-xxs);
        margin: 0;
        padding: 0;
        list-style: none;
      }
      li {
        gap: 0;
        padding-inline-start: var(--boxel-sp-xs);
        border: 1px solid var(--border);
        border-radius: var(--boxel-border-radius-xxl);
        font-size: var(--boxel-font-size-sm);
      }
      li:has([data-santa-move]) {
        padding-inline-start: 0;
      }
      .grow {
        flex: 1;
        min-width: 8rem;
      }
      .toggle {
        font-size: var(--boxel-font-size-sm);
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
  // the pass-around card for this group: one phone, one person at a time
  @field passCard = linksTo(() => SantaPass);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: SecretSanta) {
      return this.title ?? 'Secret Santa';
    },
  });
  @field cardDescription = contains(StringField, {
    computeVia: function (this: SecretSanta) {
      return `${named(this.people).length} people`;
    },
  });

  static isolated = Isolated;

  // Wishlists are set here. The draw is left out, so nobody adding one sees who got whom.
  static edit = class Edit extends Component<typeof SecretSanta> {
    <template>
      <div class='edit'>
        <h2>Title</h2>
        <@fields.title />
        <h2>People</h2>
        <@fields.people />
      </div>
      <style scoped>
        .edit {
          display: grid;
          gap: var(--boxel-sp-sm);
          padding: var(--boxel-sp-lg);
        }
      </style>
    </template>
  };
}

// Pass the phone: one phone goes round the table and shows one person at a time, in order.
// "Pass the phone to Justin" -> Justin taps "I'm Justin" and sees his match -> "Hide and pass to <next>".
// Only who has looked is saved, so a locked phone picks up where it was.
class PassIsolated extends Component<typeof SantaPass> {
  @tracked shown = false;

  get people() {
    return named(this.args.model.group?.people);
  }
  get pairs() {
    return this.args.model.group?.pairs ?? [];
  }
  // a draw made before the group was edited counts as not drawn
  get order() {
    let loose = Boolean(this.args.model.group?.allowFamilyMatches);
    return isCurrent(this.people as any, this.pairs as any, loose)
      ? this.people.map((p) => p.name)
      : [];
  }
  // People who have looked are saved by name, so reordering the group skips nobody.
  get waiting() {
    let seen = new Set((this.args.model.seen ?? []).map(nameKey));
    return this.order.filter((name) => !seen.has(nameKey(name)));
  }
  get doneCount() {
    return this.order.length - this.waiting.length;
  }
  get current() {
    return this.waiting[0] ?? null;
  }
  get next() {
    return this.waiting[1] ?? null;
  }
  get done() {
    return this.order.length > 0 && !this.current;
  }
  get match() {
    let pair = this.pairs.find(
      (p) => nameKey(p.giver) === nameKey(this.current ?? ''),
    );
    let receiver = this.people.find(
      (p) => nameKey(p.name) === nameKey(pair?.receiver ?? ''),
    );
    return { name: receiver?.name, wishlist: receiver?.wishlist };
  }

  take = () => (this.shown = true);
  passOn = () => {
    if (!this.current) return;
    this.args.model.seen = [...(this.args.model.seen ?? []), this.current];
    this.shown = false;
  };

  <template>
    <article class='pass'>
      {{#if this.done}}
        <h1>Everyone has their match.</h1>
      {{else if this.current}}
        <p class='quiet'>{{this.doneCount}} of {{this.order.length}} done</p>
        {{#if this.shown}}
          <p class='lead'>{{this.current}}, you're buying for</p>
          <div class='match' data-santa-match>
            <h1>{{this.match.name}}</h1>
            {{#if this.match.wishlist}}
              <p class='quiet'>Wishlist: {{this.match.wishlist}}</p>
            {{/if}}
          </div>
          <Button
            @appearance='outlined'
            @size='l'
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
          <p class='lead'>Pass the phone to</p>
          <h1 data-santa-turn={{this.current}}>{{this.current}}</h1>
          <Button
            @tone='primary'
            @appearance='accent'
            @size='l'
            data-santa-take
            {{on 'click' this.take}}
          >I'm {{this.current}}</Button>
        {{/if}}
      {{else}}
        <h1>Names haven't been drawn yet.</h1>
        <p class='lead'>Draw names in
          {{if @model.group.title @model.group.title 'the group'}}
          first.</p>
      {{/if}}
    </article>
    <style scoped>
      .pass {
        display: grid;
        place-content: center;
        justify-items: center;
        gap: var(--boxel-sp-sm);
        height: 100%;
        overflow-y: auto;
        padding: var(--boxel-sp-xl) var(--boxel-sp-lg);
        text-align: center;
      }
      .lead {
        font-size: var(--boxel-font-size-lg);
      }
      .quiet {
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-sm);
      }
      .match {
        display: grid;
        gap: var(--boxel-sp-xxs);
        padding: var(--boxel-sp-lg) var(--boxel-sp-xl);
        border: 1px solid var(--border);
        border-radius: var(--boxel-border-radius-lg);
        background: var(--card);
        color: var(--card-foreground);
      }
    </style>
  </template>
}

export class SantaPass extends CardDef {
  static displayName = 'Secret Santa: pass the phone';
  static icon = GiftIcon;
  @field group = linksTo(() => SecretSanta);
  // the names of the people who have looked at their match
  @field seen = containsMany(StringField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: SantaPass) {
      return `Pass the phone: ${this.group?.title ?? 'Secret Santa'}`;
    },
  });

  static isolated = PassIsolated;
}
