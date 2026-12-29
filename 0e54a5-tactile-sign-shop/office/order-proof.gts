import Component from '@glimmer/component';
import { DrawerHead } from '../ada/drawer-head';
import type { TemplateOnlyComponent } from '@ember/component/template-only';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { operations } from '@cardstack/base/operations';
import { realmURL } from '@cardstack/runtime-common';
import { guidFor } from '@ember/object/internals';
import { schedule } from '@ember/runloop';
import { Alert } from '@cardstack/pretui/components/alert';
import { Button } from '@cardstack/pretui/components/button';
import { Drawer } from '@cardstack/pretui/components/drawer';
import { Field } from '@cardstack/pretui/components/field';
import { Input as TextInput } from '@cardstack/pretui/components/input';
import { Item } from '@cardstack/pretui/components/item';
import { KeyValue } from '@cardstack/pretui/components/key-value';
import { Menu } from '@cardstack/pretui/components/menu';
import { Popover } from '@cardstack/pretui/components/popover';
import { StepList } from '@cardstack/pretui/components/step-list';
import { Textarea as NoteInput } from '@cardstack/pretui/components/textarea';
import { Eyebrow, SignStage, Status, type StatusTone } from './office-ui';
import { orderSteps, proofRule, statusIdFor } from '../ada/order-status';
import WriteTextFileCommand from '@cardstack/boxel-host/commands/write-text-file';
import { LIVE_REALM, orderHref } from '../ada/routes';
import { pngOf } from './order-email';
import { designPicture } from '../ada/sign-art';
import { PALETTES, colorName } from '../ada/templates';
import { PaletteGrid } from '../ada/palette-grid';
import { MAX_LINES, WordLines } from '../ada/word-lines';
import { changeSummary, reviseSign, type RevisedFields } from '../ada/revise';
import { APP_ROOT, appPath } from '../ada/realm-root';

// One order's steps, who it waits on, the one action for the step it is at,
// and its signs with the customer's answers: the one screen staff act on.

// the public OrderStatus step each staff operation leaves the order at
const STEP_AFTER: Record<string, string> = {
  markProofReady: 'proof ready',
  approve: 'approved',
  releaseToPrint: 'printing',
  markPrinting: 'printing',
  markShipped: 'shipped',
};

// Runs one of the Order's steps and, in the same batch, moves its public
// OrderStatus to match, so the customer's pages never disagree with it.
export async function runStep(
  card: any,
  name: string,
  payload: Record<string, unknown> = {},
  status: any = card.orderStatus,
) {
  await operations(card).atomic((b: any) => {
    b[name](payload);
    if (status && STEP_AFTER[name])
      b.on(status).mirrorStatus({
        status: STEP_AFTER[name],
        deliveryBy: payload.deliveryBy ?? card.deliveryBy ?? '',
      });
  });
}

// the design values the shop's picture function draws a sign from
const ART_FIELDS = [
  'sku',
  'paramValues',
  'widthIn',
  'heightIn',
  'backingColor',
  'raisedColor',
  'inlayColor',
  'pictogram',
  'tactileText',
  'visualText',
  'braille',
  'logoSvg',
];

// Makes the order's public OrderStatus (what the customer's pages read) at an
// address worked out from the order key, so the customer's account finds it
// without a link, then links it to the order.
export async function makeStatus(o: any, commandContext: any) {
  if (!commandContext)
    throw new Error(
      'open this order in the workspace to make its customer page',
    );
  let lines = [];
  for (let l of (o.lines ?? []) as any[]) {
    let art: Record<string, unknown> = {};
    // an order copied from its cart carries the sign itself; older ones read the design
    if (l.widthIn) {
      for (let k of ART_FIELDS) art[k] = l[k] ?? null;
    }
    lines.push({
      ...art,
      sku: art.sku ?? l.sku ?? null,
      lineId: l.lineId,
      sign: l.sign,
      qty: l.qty,
      verdict: l.verdict ?? '',
      comment: l.comment ?? '',
      staffNote: l.staffNote ?? '',
    });
  }
  let realm = (o as any)[realmURL]?.href;
  let id = await statusIdFor(o.orderKey || globalThis.crypto.randomUUID());
  let doc = {
    data: {
      type: 'card',
      attributes: {
        orderNumber: o.orderNumber,
        status: o.status || 'paid',
        createdAt: o.createdAt,
        orderId: o.id,
        proofOverride: o.proofOverride ?? '',
        lines,
      },
      meta: {
        adoptsFrom: { module: '../office/order-status', name: 'OrderStatus' },
      },
    },
  };
  await new WriteTextFileCommand(commandContext).execute({
    realm,
    path: `${appPath(realm)}OrderStatus/${id}.json`,
    content: JSON.stringify(doc, null, 2),
    overwrite: true,
  } as any);
  try {
    await (operations(o) as any).linkStatus({
      orderStatus: `${APP_ROOT}OrderStatus/${id}`,
    });
  } catch {
    // the link is a convenience: every page finds the status by the order it names
  }
}

// a saved time (ISO text, or the record's last change in seconds) as "Nov 25, 4:32 PM"
export const timeOf = (v: string | number | null | undefined) => {
  if (!v) return '';
  let d = new Date(typeof v === 'number' && v < 1e12 ? v * 1000 : v);
  return Number.isNaN(d.getTime())
    ? ''
    : d.toLocaleString('en-US', {
        month: 'short',
        day: 'numeric',
        hour: 'numeric',
        minute: '2-digit',
      });
};

const STEP_ORDER = ['paid', 'proof ready', 'approved', 'printing', 'shipped'];
const STAFF = 'Tactile staff, for the customer';
// orders whose OrderStatus is being made, shared by every open copy of an order
const making = new Set<string>();
// orders whose public status this page has already caught up, once per load
const caughtUp = new Set<string>();

const MIRRORED_VERDICTS = ['looks right', 'change'];

// What the public OrderStatus lacks that the Order holds: the shopper's answers
// (the Order takes them first) and the step. Staff opening the order copies
// them across, the only way the public record catches up: a shopper's own
// operation can't write a second card. Answers first: a verdict is copied only
// while the status is still "proof ready".
export function statusLag(order: any, status: any) {
  let verdicts: { lineId: string; verdict: string; comment: string }[] = [];
  if (status.status === 'proof ready') {
    let shown = new Map(
      ((status.lines ?? []) as any[]).map((l) => [l.lineId, l]),
    );
    for (let l of (order.lines ?? []) as any[]) {
      let pub = shown.get(l.lineId);
      if (!pub || !MIRRORED_VERDICTS.includes(l.verdict)) continue;
      if (
        pub.verdict !== l.verdict ||
        (pub.comment ?? '') !== (l.comment ?? '')
      )
        verdicts.push({
          lineId: l.lineId,
          verdict: l.verdict,
          comment: l.comment ?? '',
        });
    }
  }
  let step = order.status && order.status !== status.status ? order.status : '';
  return { verdicts, step };
}

interface Step {
  tone: StatusTone;
  who: string;
  text: string;
  label?: string;
  run?: () => void;
}

// Two different things: the link staff send to the customer, and a look at
// the customer's page that can answer nothing. The link itself is never shown.
const ShareBody: TemplateOnlyComponent<{
  Args: {
    previewHref: string;
    copied: string;
    onCopy: () => void;
    onDone: () => void;
    canEmail?: boolean;
    emailing?: boolean;
    onEmail?: () => void;
  };
}> = <template>
  <div class='share-body'>
    <p class='muted'>The customer also finds this order in their account. The
      link opens their page with the order’s key: send it to the customer only.
      Marking the proof ready also emails it to them.</p>
    <div class='share-row'>
      <Button
        @size='sm'
        @tone='primary'
        @appearance='accent'
        data-proof-copy
        {{on 'click' @onCopy}}
      >Copy link for the customer</Button>
      {{#if @canEmail}}
        <Button
          @size='sm'
          @appearance='outlined'
          @busy={{@emailing}}
          @busyLabel='Sending'
          {{on 'click' @onEmail}}
        >Email the link again</Button>
      {{/if}}
      <Button
        @size='sm'
        @appearance='outlined'
        @href={{@previewHref}}
        target='_blank'
        rel='noopener'
      >Preview as customer</Button>
      <Button
        @size='sm'
        @appearance='outlined'
        {{on 'click' @onDone}}
      >Done</Button>
    </div>
    <p class='muted' role='status'>{{@copied}}</p>
  </div>
  <style scoped>
    .share-body {
      display: grid;
      gap: var(--boxel-sp-3xs);
    }
    .share-row {
      display: flex;
      flex-wrap: wrap;
      align-items: center;
      gap: var(--boxel-sp-3xs);
    }
    .muted {
      color: var(--muted-foreground);
      font-size: var(--boxel-font-size-xs);
    }
  </style>
</template>;

const NOTE_MAX = 300;

// Staff's note to the customer about one sign. The customer sees it above
// that sign on their proof and order pages. onSave answers with an error, or ''.
class StaffNote extends Component<{
  Args: {
    line: any;
    onSave: (lineId: string, note: string) => Promise<string>;
  };
}> {
  // what is typed, for the sign it was typed on, so another sign starts from its own note
  @tracked typed = { id: '', text: '', said: '', error: '' };
  @tracked saving = false;
  get mine() {
    return this.typed.id === this.args.line.lineId ? this.typed : undefined;
  }
  get value() {
    return this.mine ? this.mine.text : (this.args.line.staffNote ?? '');
  }
  get savedBy() {
    let l = this.args.line;
    return l.staffNoteAt
      ? `Last saved ${timeOf(l.staffNoteAt)} by ${l.staffNoteBy || 'staff'}.`
      : '';
  }
  setText = (text: string) => {
    this.typed = { id: this.args.line.lineId, text, said: '', error: '' };
  };
  save = async () => {
    if (this.saving) return;
    let id = this.args.line.lineId;
    let note = this.value.trim();
    if (note.length > NOTE_MAX) {
      this.typed = {
        id,
        text: this.value,
        said: '',
        error: `Keep the note to ${NOTE_MAX} characters. It has ${note.length}.`,
      };
      return;
    }
    this.saving = true;
    let error = await this.args.onSave(id, note);
    this.saving = false;
    this.typed = {
      id,
      text: error ? this.value : note,
      said: error
        ? ''
        : note
          ? 'Note saved. The customer’s pages show it within 20 seconds.'
          : 'Note removed.',
      error,
    };
  };
  <template>
    <div class='staff-note'>
      <Field
        @label='Note to the customer'
        @hint='The customer sees this above the sign on their proof and order pages, so leave out private details. Up to 300 characters.'
        @error={{this.mine.error}}
        @status={{this.mine.said}}
        @statusTone='success'
        as |id|
      >
        <NoteInput
          @controlId={{id}}
          @value={{this.value}}
          @onInput={{this.setText}}
        />
      </Field>
      <div class='note-row'>
        <Button
          @size='sm'
          @appearance='outlined'
          @busy={{this.saving}}
          @busyLabel='Saving'
          {{on 'click' this.save}}
        >Save note</Button>
        {{#if this.savedBy}}<span class='muted'>{{this.savedBy}}</span>{{/if}}
      </div>
    </div>
    <style scoped>
      .staff-note {
        display: grid;
        gap: var(--boxel-sp-3xs);
      }
      .note-row {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-3xs) var(--boxel-sp-xs);
      }
      .muted {
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-xs);
      }
    </style>
  </template>
}

// a sign's words as its lines, at least one (blank) to type in
const linesOf = (text: unknown) => {
  let lines = String(text ?? '').split('\n');
  return lines.length ? lines : [''];
};
const same = (a: unknown, b: unknown) =>
  String(a ?? '').toLowerCase() === String(b ?? '').toLowerCase();

// Staff changing one paid sign's words or colors, never its size,
// style, logo or price. Every change makes the Braille again, checks the sign
// again and draws it again; a sign that fails a check can't be saved.
class SignEditor extends Component<{
  Args: {
    line: any;
    onSave: (
      lineId: string,
      fields: RevisedFields,
      note: string,
    ) => Promise<string>;
    onDone: () => void;
  };
}> {
  // one field per line, as Make your own shows them, with room to add one
  @tracked raised = linesOf(this.args.line.tactileText);
  @tracked printed = linesOf(this.args.line.visualText);
  @tracked colors = {
    backingColor: this.args.line.backingColor ?? '',
    raisedColor: this.args.line.raisedColor ?? '',
    inlayColor: this.args.line.inlayColor ?? '',
  };
  @tracked checked: Awaited<ReturnType<typeof reviseSign>> | null = null;
  @tracked checking = false;
  @tracked saving = false;
  @tracked error = '';
  run = 0;

  constructor(owner: unknown, args: any) {
    super(owner as any, args);
    this.check();
  }
  get palettes() {
    let c = this.colors;
    return PALETTES.map((p) => ({
      ...p,
      active:
        same(p.backingColor, c.backingColor) &&
        same(p.raisedColor, c.raisedColor),
    }));
  }
  get note() {
    return this.checked
      ? changeSummary(this.args.line, this.checked.fields, colorName)
      : '';
  }
  get canSave() {
    return Boolean(
      this.checked &&
      !this.checking &&
      !this.checked.problems.length &&
      this.note,
    );
  }
  // the latest edit's check wins; an older one finishing late is dropped
  check = async () => {
    let mine = ++this.run;
    this.checking = true;
    let result = await reviseSign(this.args.line, {
      tactileText: this.raised.join('\n'),
      visualText: this.printed.join('\n'),
      ...this.colors,
    });
    if (mine !== this.run) return;
    this.checked = result;
    this.checking = false;
  };
  setRaised = (lines: string[]) => {
    this.raised = lines;
    this.check();
  };
  setPrinted = (lines: string[]) => {
    this.printed = lines;
    this.check();
  };
  pickPalette = (id: string) => {
    let p = PALETTES.find((x) => x.id === id);
    if (!p) return;
    this.colors = {
      backingColor: p.backingColor,
      raisedColor: p.raisedColor,
      inlayColor: p.inlayColor,
    };
    this.check();
  };
  save = async () => {
    if (!this.canSave || this.saving) return;
    this.saving = true;
    this.error = await this.args.onSave(
      this.args.line.lineId,
      this.checked!.fields,
      this.note,
    );
    this.saving = false;
    if (!this.error) this.args.onDone();
  };
  <template>
    <section class='editor' aria-label='Change this sign'>
      {{#if this.checked}}
        <SignStage
          @src={{this.checked.picture}}
          @alt='The sign after this change'
        />
      {{/if}}
      <p class='muted' role='status'>{{#if this.checking}}Checking the sign…{{else if
          this.note
        }}{{this.note}}{{else}}Words and colors only. Size, style, logo and
          price stay as paid.{{/if}}</p>
      {{#if this.checked.problems.length}}
        <Alert @tone='danger' @title='Fix this before saving'>
          <ul class='problems'>{{#each this.checked.problems as |p|}}<li
              >{{p}}</li>{{/each}}</ul>
        </Alert>
      {{/if}}
      <fieldset class='group'>
        <legend class='legend'>Raised words</legend>
        <WordLines
          @lines={{this.raised}}
          @onChange={{this.setRaised}}
          @max={{MAX_LINES}}
        />
        <p class='muted'>The Braille is made again from these words.</p>
      </fieldset>
      {{#if @line.visualText}}
        <fieldset class='group'>
          <legend class='legend'>Printed words</legend>
          <WordLines
            @lines={{this.printed}}
            @onChange={{this.setPrinted}}
            @max={{MAX_LINES}}
          />
        </fieldset>
      {{/if}}
      <fieldset class='colors'>
        <legend class='legend'>Sign colors</legend>
        <PaletteGrid
          @palettes={{this.palettes}}
          @onPick={{this.pickPalette}}
          @label='Sign colors'
        />
      </fieldset>
      {{#if this.error}}<Alert
          @tone='danger'
          @title='That did not go through'
        >{{this.error}}</Alert>{{/if}}
      <div class='acts'>
        <Button
          @size='sm'
          @tone='primary'
          @appearance='accent'
          @disabled={{if this.canSave false true}}
          @busy={{this.saving}}
          @busyLabel='Saving'
          {{on 'click' this.save}}
        >Save and ask the customer again</Button>
        <Button
          @size='sm'
          @appearance='outlined'
          {{on 'click' @onDone}}
        >Cancel</Button>
      </div>
    </section>
    <style scoped>
      .editor {
        display: grid;
        gap: var(--boxel-sp-xs);
      }
      .group,
      .colors {
        display: grid;
        gap: var(--boxel-sp-xs);
        min-width: 0;
        margin: 0;
        padding: 0;
        border: 0;
      }
      .legend {
        padding: 0;
        font-size: var(--boxel-font-size-sm);
        font-weight: 600;
      }
      .problems {
        margin: 0;
        padding-inline-start: var(--boxel-sp);
      }
      /* stays in view at the bottom of the drawer while the colors scroll */
      .acts {
        position: sticky;
        bottom: 0;
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-3xs);
        padding-block: var(--boxel-sp-xs);
        border-top: 1px solid var(--border);
        background-color: var(--background);
      }
      .muted {
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-xs);
      }
    </style>
  </template>
}

// One sign, large, with what the customer said about it and the shop's note.
const SignDetail: TemplateOnlyComponent<{
  Args: {
    sign: any;
    facts: { key: string; value: string }[];
    canSettle: boolean;
    canRevise: boolean;
    editing: boolean;
    onEdit: () => void;
    onDoneEdit: () => void;
    onSaveNote: (lineId: string, note: string) => Promise<string>;
    onRevise: (
      lineId: string,
      fields: RevisedFields,
      note: string,
    ) => Promise<string>;
  };
}> = <template>
  <div class='detail'>
    {{#if @editing}}
      <SignEditor
        @line={{@sign.line}}
        @onSave={{@onRevise}}
        @onDone={{@onDoneEdit}}
      />
    {{else}}
      <SignStage @src={{@sign.picture}} @alt='Proof of {{@sign.name}}' />
      {{#if @canRevise}}
        <div><Button
            @size='sm'
            @appearance={{if @sign.change 'accent' 'outlined'}}
            @tone={{if @sign.change 'primary'}}
            {{on 'click' @onEdit}}
          >Change words or colors</Button></div>
      {{/if}}
      <KeyValue @items={{@facts}} @layout='stacked' />
      <StaffNote @line={{@sign.line}} @onSave={{@onSaveNote}} />
      <p class='muted mono'>{{@sign.small}}</p>
      {{#if @canSettle}}
        <p class='muted'>Settled the change with the customer another way?
          Record their answer for them.</p>
      {{/if}}
    {{/if}}
  </div>
  <style scoped>
    .detail {
      display: grid;
      gap: var(--boxel-sp-sm);
    }
    .muted {
      color: var(--muted-foreground);
      font-size: var(--boxel-font-size-xs);
    }
    .mono {
      font-family: var(--font-mono);
      font-variant-numeric: tabular-nums;
    }
  </style>
</template>;

const SignActions: TemplateOnlyComponent<{
  Args: {
    canSettle: boolean;
    busy: boolean;
    onSettle: () => void;
    onClose?: () => void;
  };
}> = <template>
  <div class='sign-acts'>
    {{#if @canSettle}}
      <Button
        @size='sm'
        @tone='primary'
        @appearance='accent'
        @busy={{@busy}}
        @busyLabel='Working'
        {{on 'click' @onSettle}}
      >Record “Looks right” for the customer</Button>
    {{/if}}
    {{#if @onClose}}<Button
        @size='sm'
        @appearance='outlined'
        {{on 'click' @onClose}}
      >Close</Button>{{/if}}
  </div>
  <style scoped>
    .sign-acts {
      display: flex;
      flex-wrap: wrap;
      align-items: center;
      gap: var(--boxel-sp-3xs);
    }
  </style>
</template>;

export class ProofDesk extends Component<{
  // inDrawer: this panel is already inside a drawer, so it opens no overlay of
  // its own (a sign and the customer link show in place).
  Args: { order: any; context?: any; inDrawer?: boolean };
}> {
  deskId = guidFor(this);
  @tracked shareOpen = false;
  @tracked busy = false;
  @tracked error = '';
  @tracked result = '';
  @tracked openId = '';
  // the drawer keeps its last sign while it closes
  @tracked drawerOpen = false;

  get o() {
    return this.args.order;
  }
  // The step an action just moved the order to, shown at once: the order's own
  // record can take a while to read back, and the old step must not look current.
  @tracked moved = '';
  get status(): string {
    let recorded = this.o.status || 'paid';
    return this.moved &&
      STEP_ORDER.indexOf(recorded) < STEP_ORDER.indexOf(this.moved)
      ? this.moved
      : recorded;
  }
  get realm(): string {
    return (this.o as any)[realmURL]?.href ?? APP_ROOT;
  }
  // the order's public OrderStatus, found by the order it names, so a link
  // that is still loading is never mistaken for a missing one
  statusSearch = this.args.context?.getCards?.(
    this,
    () => ({
      filter: {
        type: { module: `${APP_ROOT}office/order-status`, name: 'OrderStatus' },
      },
    }),
    () => [this.realm],
    { isLive: true },
  );
  get statusCard() {
    let found = ((this.statusSearch?.instances ?? []) as any[]).find(
      (st) => st.orderId === this.o.id,
    );
    if (!found) this.ensureStatus();
    else this.catchUpStatus(found);
    return found;
  }
  // Only a live page with a signed-in session writes, once per order per load.
  catchUpStatus(status: any) {
    let id = this.o.id;
    if (!id || !this.args.context?.canInvoke || caughtUp.has(id)) return;
    caughtUp.add(id);
    let { verdicts, step } = statusLag(this.o, status);
    if (!verdicts.length && !step) return;
    queueMicrotask(async () => {
      try {
        await operations(status).atomic((b: any) => {
          for (let v of verdicts) b.mirrorVerdict(v);
          if (step)
            b.mirrorStatus({
              status: step,
              deliveryBy: this.o.deliveryBy ?? '',
            });
        });
      } catch (e: any) {
        // opening the order again (after a reload) tries again; nothing here depends on it
        console.warn(
          `Order ${this.o.orderNumber}: the customer's page could not be caught up: ${String(e?.message ?? e)}`,
        );
      }
    });
  }
  // Only a live page with a signed-in session makes one, never a prerender.
  ensureStatus() {
    let id = this.o.id;
    if (!id || !this.args.context?.canInvoke || making.has(id)) return;
    if (!this.statusSearch || this.statusSearch.isLoading) return;
    making.add(id);
    queueMicrotask(async () => {
      try {
        await makeStatus(this.o, this.args.context?.commandContext);
      } catch (e: any) {
        making.delete(id);
        this.error = `The customer link could not be made: ${String(e?.message ?? e)}`;
      }
    });
  }
  // does this order need a proof, and why: the one rule both sides read
  get rule() {
    return proofRule(
      (this.o.lines ?? []) as any[],
      this.o.proofOverride,
      this.o.proofReason,
    );
  }
  get rail() {
    return orderSteps(this.status, this.rule.needed);
  }
  get proofOut() {
    return this.status === 'proof ready';
  }

  get signs() {
    // an order that prints without a proof has nothing for the customer to answer
    let waiting = this.proofOut
      ? 'Not reviewed yet'
      : this.rule.needed && this.status === 'paid'
        ? 'Proof not sent yet'
        : 'No proof needed';
    return ((this.o.lines ?? []) as any[]).map((l) => {
      let ok = l.verdict === 'looks right';
      let change = l.verdict === 'change';
      return {
        line: l,
        // the shop's own drawing, from the sign as it was paid for; an older order keeps its saved picture
        picture: l.widthIn ? designPicture(l) : l.picture || '',
        id: l.lineId as string,
        name: l.sign || 'Sign',
        ok,
        change,
        tone: (ok ? 'ok' : change ? 'bad' : 'off') as StatusTone,
        answer: ok ? 'Looks right' : change ? 'Change asked' : waiting,
        said:
          change && l.comment
            ? `Change asked: ${l.comment}`
            : ok
              ? 'Looks right'
              : waiting,
        small: [
          l.sku,
          l.designRevision ? `revision ${l.designRevision}` : '',
          `quantity ${Number(l.qty) || 1}`,
        ]
          .filter(Boolean)
          .join(' · '),
      };
    });
  }
  get changes() {
    return this.signs.filter((s) => s.change);
  }
  get allRight() {
    return this.signs.length > 0 && this.signs.every((s) => s.ok);
  }

  // where the order is, who it waits on, and the one thing to do now
  get step(): Step {
    let n = this.signs.length;
    switch (this.status) {
      case 'proof ready': {
        let first = this.changes[0];
        if (first) {
          let names = this.changes.map((s) => s.name).join(', ');
          return {
            tone: 'warn',
            who: 'Waiting on you',
            text: `The customer asked for a change on ${names}.`,
            label: `Open ${first.name}`,
            run: () => this.openSign(first.id),
          };
        }
        if (this.allRight)
          return {
            tone: 'off',
            who: 'Waiting on the customer',
            text: 'Every sign looks right. They still have to approve the order.',
          };
        return {
          tone: 'off',
          who: 'Waiting on the customer',
          text: `${this.signs.filter((s) => s.ok).length} of ${n} signs reviewed.`,
        };
      }
      case 'approved':
        return {
          tone: 'warn',
          who: 'Waiting on you',
          text: 'Every sign is approved. Release the order to print.',
          label: 'Release to print',
          run: this.release,
        };
      case 'printing':
        return {
          tone: 'warn',
          who: 'Waiting on you',
          text: 'On the printers. Mark it out for delivery when the signs leave.',
          label: 'Mark out for delivery',
          run: this.ship,
        };
      case 'shipped':
        return {
          tone: 'ok',
          who: 'Done',
          text: 'Out for delivery. Nothing left to do.',
        };
      default:
        if (!this.rule.needed)
          return {
            tone: 'warn',
            who: 'Waiting on you',
            text: `${this.rule.staff} Release it to print.`,
            label: 'Release to print',
            run: this.printNow,
          };
        return {
          tone: 'warn',
          who: 'Waiting on you',
          text: `${this.rule.staff} Check each sign below, then send the proof.`,
          label: 'Send the proof',
          run: this.proofReady,
        };
    }
  }

  // when the order reached this step, from what the record keeps
  get since() {
    let o = this.o;
    let answered = ((o.lines ?? []) as any[])
      .map((l) => l.approvedAt || '')
      .sort()
      .pop();
    let t =
      this.status === 'paid'
        ? o.createdAt
        : this.status === 'approved'
          ? o.approvedAt
          : this.proofOut
            ? answered
            : '';
    return timeOf(t || o.lastModified);
  }

  // The customer's proof link: the OrderStatus's own id and the order key.
  get link(): string {
    let id = String(this.statusCard?.id ?? '')
      .split('/')
      .pop();
    return id && this.o.orderKey
      ? orderHref(LIVE_REALM, 'proof', id, this.o.orderKey)
      : '';
  }
  // the customer's page as a look only: no key in it, and it can answer nothing
  get previewHref(): string {
    let id = String(this.statusCard?.id ?? '')
      .split('/')
      .pop();
    return id ? `${orderHref(LIVE_REALM, 'proof', id)}&preview=1` : '';
  }
  @tracked copied = '';
  copyLink = async () => {
    try {
      await navigator.clipboard.writeText(this.link);
      this.copied = 'Link copied. Send it to the customer only.';
    } catch {
      this.copied = 'The link could not be copied from this browser.';
    }
  };
  // who approved, in plain words
  get approvedLine() {
    let o = this.o;
    if (!o.approvedAt) return '';
    let who = String(o.approvedBy ?? '').startsWith('Tactile staff')
      ? 'staff, for the customer'
      : 'the customer';
    return `Approved by ${who} · ${timeOf(o.approvedAt)}.`;
  }
  // approving for the customer is asked twice: it is recorded as staff's
  @tracked confirming = false;
  askApprove = () => {
    this.confirming = true;
    this.focusOn('[data-proof-confirm]');
  };
  cancelApprove = () => {
    this.confirming = false;
  };
  get sees() {
    return this.statusCard
      ? ''
      : ' This order has no customer page yet, so the customer sees no change.';
  }

  get menu() {
    let items: { label: string; onSelect: () => void }[] = [];
    if (this.proofOut && this.allRight)
      items.push({
        label: 'Approve for the customer',
        onSelect: this.askApprove,
      });
    if (this.status === 'paid')
      items.push({ label: this.overrideLabel, onSelect: this.startOverride });
    return items;
  }

  get opened() {
    return this.signs.find((s) => s.id === this.openId);
  }
  get openedFacts() {
    let s = this.opened;
    if (!s) return [];
    let l = s.line;
    return [
      { key: 'Size', value: l.sizeLabel || '—' },
      { key: 'Mounting', value: l.mounting || '—' },
      { key: 'Quantity', value: String(Number(l.qty) || 1) },
      ...(l.location ? [{ key: 'Where it goes', value: l.location }] : []),
      ...(l.tactileText
        ? [
            {
              key: 'Raised text',
              value: String(l.tactileText).split('\n').join(' / '),
            },
          ]
        : []),
      ...(l.visualText
        ? [
            {
              key: 'Printed text',
              value: String(l.visualText).split('\n').join(' / '),
            },
          ]
        : []),
      // filament names, also for older designs that saved a brand's own code
      {
        key: 'Filaments',
        value:
          [l.backingColor, l.raisedColor, l.inlayColor]
            .filter(Boolean)
            .map((c) => colorName(String(c)))
            .join(' · ') || '—',
      },
      { key: 'Customer’s answer', value: s.answer },
      ...(l.comment ? [{ key: 'Customer’s note', value: l.comment }] : []),
      ...(l.approvedAt
        ? [
            {
              key: 'Answered',
              value: `${timeOf(l.approvedAt)} · ${l.approvedBy || 'the customer'}`,
            },
          ]
        : []),
    ];
  }
  // a paid sign's words and colors can change until the customer approves
  // (an older order without the sign's own values can't be drawn again)
  get canRevise() {
    return (
      Boolean(this.opened?.line.widthIn) &&
      (this.status === 'paid' || this.proofOut)
    );
  }
  // the open sign's change panel; the drawer's own actions step aside for it
  @tracked editingId = '';
  get editing() {
    return this.canRevise && this.editingId === this.openId;
  }
  startEdit = () => {
    this.editingId = this.openId;
  };
  stopEdit = () => {
    this.editingId = '';
  };
  // a change can be settled here only while the proof is out
  get canSettle() {
    return Boolean(this.opened?.change) && this.proofOut && !this.editing;
  }

  // the sign shown in place of the order, when this panel sits in a drawer
  get inPlace() {
    return this.args.inDrawer && this.drawerOpen ? this.opened : undefined;
  }
  private focusOn(selector: string) {
    // eslint-disable-next-line ember/no-runloop -- focus moves once the re-render lands
    schedule('afterRender', () =>
      document
        .querySelector<HTMLElement>(
          `[data-proof-desk="${this.deskId}"] ${selector}`,
        )
        ?.focus(),
    );
  }
  openSign = (id: string) => {
    this.openId = id;
    this.drawerOpen = true;
    if (this.args.inDrawer) this.focusOn('[data-proof-back]');
  };
  closeSign = () => {
    this.drawerOpen = false;
    this.editingId = '';
    if (this.args.inDrawer) this.focusOn(`[data-proof-sign="${this.openId}"]`);
  };
  toggleShare = () => {
    this.shareOpen = !this.shareOpen;
    this.focusLink(this.shareOpen);
  };

  act = async (
    work: () => Promise<void>,
    done: string | (() => string),
    movesTo = '',
  ) => {
    if (this.busy) return;
    this.busy = true;
    this.error = '';
    this.result = '';
    try {
      await work();
      this.moved = movesTo;
      this.result = (typeof done === 'function' ? done() : done) + this.sees;
    } catch (e: any) {
      this.error = String(e?.message ?? e);
    } finally {
      this.busy = false;
    }
  };

  // Emails the customer their proof link. Answers what to tell staff; a
  // failed email never undoes the step.
  private async emailProof(): Promise<string> {
    if (!this.o.buyerEmail)
      return ' This order has no customer email, so share the link with them.';
    try {
      let bucket = operations(this.o) as unknown as Record<
        string,
        (p: Record<string, unknown>) => Promise<any>
      >;
      let answer = await bucket.emailProofReady({});
      let status = (answer?.callApi ?? answer)?.status;
      if (status !== 200)
        throw new Error(`Resend answered ${status ?? 'nothing'}`);
      return ` We emailed the customer their link at ${this.o.buyerEmail}.`;
    } catch (e) {
      console.warn('proof email not sent', e);
      return ' The email to the customer didn’t go, so share the link with them.';
    }
  }
  // the proof email again, while the customer can still answer it
  get canEmail() {
    return this.status === 'proof ready' && !!this.o.buyerEmail;
  }
  @tracked emailing = false;
  emailAgain = async () => {
    if (this.emailing) return;
    this.emailing = true;
    this.copied = (await this.emailProof()).trim();
    this.emailing = false;
  };
  proofReady = () => {
    let mailed = '';
    return this.act(
      async () => {
        await runStep(this.o, 'markProofReady', {}, this.statusCard);
        mailed = await this.emailProof();
      },
      () =>
        `Proof sent. The customer’s account and order page now ask them to check each sign.${mailed}`,
      'proof ready',
    );
  };
  printNow = () =>
    this.act(
      () => runStep(this.o, 'markPrinting', {}, this.statusCard),
      'Released to print with no proof. The customer’s order page now shows Printing.',
      'printing',
    );
  release = () =>
    this.act(
      () => runStep(this.o, 'releaseToPrint', {}, this.statusCard),
      'Released to print. The customer’s order page now shows Printing.',
      'printing',
    );
  // optional: the day staff expect to deliver, sent with Mark shipped and in the email
  // starts at the day the customer said they need it on site (asked at checkout); staff can change it
  @tracked typedDelivery: string | null = null;
  get deliveryBy() {
    return this.typedDelivery ?? String(this.o.neededBy ?? '');
  }
  get deliveryHint() {
    return this.o.neededBy
      ? 'The day the customer needs it on site, from checkout. Change it if you deliver on another day.'
      : undefined;
  }
  get shipping() {
    return this.status === 'printing';
  }
  setDeliveryBy = (v: string) => (this.typedDelivery = v);
  // Emails the customer that the order is on its way; a failed email never undoes the step.
  private async emailShipped(): Promise<string> {
    if (!this.o.buyerEmail)
      return ' This order has no customer email, so let them know yourself.';
    try {
      let bucket = operations(this.o) as unknown as Record<
        string,
        (p: Record<string, unknown>) => Promise<any>
      >;
      let answer = await bucket.emailShipped({});
      let status = (answer?.callApi ?? answer)?.status;
      if (status !== 200)
        throw new Error(`Resend answered ${status ?? 'nothing'}`);
      return ` We emailed the customer at ${this.o.buyerEmail}.`;
    } catch (e) {
      console.warn('shipped email not sent', e);
      return ' The email to the customer didn’t go, so let them know yourself.';
    }
  }
  ship = () => {
    let mailed = '';
    return this.act(
      async () => {
        await runStep(
          this.o,
          'markShipped',
          { deliveryBy: this.deliveryBy },
          this.statusCard,
        );
        mailed = await this.emailShipped();
      },
      () =>
        `Marked out for delivery. The customer’s order page now shows Out for delivery.${mailed}`,
      'shipped',
    );
  };
  // Staff hold the order key (they read the whole order), so the customer's
  // own operations record an answer on the customer's behalf.
  approveForCustomer = () => {
    this.confirming = false;
    return this.act(
      () =>
        runStep(
          this.o,
          'approve',
          {
            orderKey: this.o.orderKey,
            approvedBy: STAFF,
            approvedAt: new Date().toISOString(),
          },
          this.statusCard,
        ),
      'Approved for the customer, recorded as approved by staff. Their order page now shows Approved.',
      'approved',
    );
  };
  settle = () => {
    let s = this.opened;
    if (!s) return;
    let status = this.statusCard;
    this.drawerOpen = false;
    return this.act(
      () =>
        operations(this.o).atomic((b: any) => {
          b.setVerdict({
            orderKey: this.o.orderKey,
            lineId: s!.id,
            verdict: 'looks right',
            comment: '',
            approvedBy: STAFF,
            approvedAt: new Date().toISOString(),
          });
          if (status)
            b.on(status).mirrorVerdict({
              lineId: s!.id,
              verdict: 'looks right',
              comment: '',
            });
        }) as Promise<void>,
      `“Looks right” recorded for ${s.name} on the customer’s behalf. Their proof page now shows it as looking right.`,
    );
  };
  // The changed sign, the note saying what changed, and the customer's copy of
  // both, in one batch; the customer is asked about that sign again.
  revise = async (
    lineId: string,
    fields: RevisedFields,
    note: string,
  ): Promise<string> => {
    let status = this.statusCard;
    if (!status)
      return 'This order has no customer page yet. Try again in a moment.';
    // the emails show the changed sign, so its picture is drawn again
    let line = (this.o.lines ?? []).find((l: any) => l.lineId === lineId);
    let picturePng = line?.widthIn
      ? await pngOf(designPicture({ ...line, ...fields } as any))
      : (line?.picturePng ?? '');
    try {
      await operations(this.o).atomic((b: any) => {
        b.reviseLine({ lineId, ...fields, picturePng });
        b.setStaffNote({ lineId, note, noteAt: new Date().toISOString() });
        b.on(status).mirrorRevise({ lineId, ...fields });
        b.on(status).mirrorNote({ lineId, note });
      });
      this.error = '';
      this.result = this.proofOut
        ? 'Sign changed. The customer’s proof page shows the new sign with your note and asks them to check it again.'
        : 'Sign changed. Send the proof when every sign is ready.';
      return '';
    } catch (e: any) {
      return `${String(e?.message ?? e)} Nothing was changed.`;
    }
  };
  // Staff's note on one sign, and the same note on the customer's copy, in one batch.
  saveNote = async (lineId: string, note: string): Promise<string> => {
    let status = this.statusCard;
    if (!status)
      return 'This order has no customer page yet, so the customer can’t see a note. Try again in a moment.';
    try {
      await operations(this.o).atomic((b: any) => {
        b.setStaffNote({ lineId, note, noteAt: new Date().toISOString() });
        b.on(status).mirrorNote({ lineId, note });
      });
      return '';
    } catch (e: any) {
      return `${String(e?.message ?? e)} Nothing was changed.`;
    }
  };
  // Staff's own choice about the proof, with the reason they give. A plain
  // field write by staff: the order and its public copy save themselves.
  @tracked overriding = false;
  @tracked reason = '';
  @tracked reasonError = '';
  get overrideLabel() {
    return this.rule.needed
      ? 'Skip the proof'
      : 'Ask the customer to approve a proof';
  }
  startOverride = () => {
    this.overriding = true;
    this.reason = '';
    this.reasonError = '';
    this.focusOn('[data-proof-reason]');
  };
  cancelOverride = () => {
    this.overriding = false;
  };
  setReason = (value: string) => {
    this.reason = value;
  };
  saveOverride = () => {
    let reason = this.reason.trim();
    if (!reason) {
      this.reasonError = 'Say why, so the next person understands.';
      return;
    }
    let choice = this.rule.needed ? 'skip' : 'ask';
    this.o.proofOverride = choice;
    this.o.proofReason = reason;
    if (this.statusCard) this.statusCard.proofOverride = choice;
    this.overriding = false;
    this.error = '';
    // the reason as a sentence: no second full stop when staff typed one
    let said = /[.!?]$/.test(reason) ? reason : `${reason}.`;
    this.result =
      choice === 'skip'
        ? `This order now prints without a proof: ${said} The customer’s order page says no final preview is needed.`
        : `This order now needs a proof: ${said} The customer’s order page says a final preview is coming.`;
  };

  // Pret UI's Popover returns focus on close but does not move it in on open,
  // so the link field takes it here.
  focusLink = (open: boolean) => {
    this.copied = '';
    if (open) this.focusOn('[data-proof-copy]');
  };

  <template>
    <section
      class='proof-desk'
      data-proof-desk={{this.deskId}}
      aria-label='Order steps and what to do now'
    >
      {{#if this.inPlace}}
        <div class='acts'><Button
            @size='sm'
            @appearance='outlined'
            data-proof-back
            {{on 'click' this.closeSign}}
          >Back to the order</Button></div>
        <h3 class='sign-name'>{{this.inPlace.name}}</h3>
        <SignDetail
          @sign={{this.inPlace}}
          @facts={{this.openedFacts}}
          @canSettle={{this.canSettle}}
          @canRevise={{this.canRevise}}
          @editing={{this.editing}}
          @onEdit={{this.startEdit}}
          @onDoneEdit={{this.stopEdit}}
          @onSaveNote={{this.saveNote}}
          @onRevise={{this.revise}}
        />
        <SignActions
          @canSettle={{this.canSettle}}
          @busy={{this.busy}}
          @onSettle={{this.settle}}
        />
      {{else}}
        <StepList
          class='rail'
          @steps={{this.rail.steps}}
          @current={{this.rail.current}}
          @label='Order steps'
        />

        <div class='now'>
          <p class='who'>
            <Status @tone={{this.step.tone}}>{{this.step.who}}</Status>
            <span>{{this.step.text}}</span>
            {{#if this.since}}<span class='muted'>Since
                {{this.since}}.</span>{{/if}}
            {{#if this.approvedLine}}<span
                class='muted'
              >{{this.approvedLine}}</span>{{/if}}
          </p>
          <div class='acts'>
            {{#if this.shipping}}
              <Field
                @label='Expected delivery (optional)'
                @hint={{this.deliveryHint}}
                as |id|
              >
                <TextInput
                  @controlId={{id}}
                  @type='date'
                  @value={{this.deliveryBy}}
                  @onInput={{this.setDeliveryBy}}
                />
              </Field>
            {{/if}}
            {{#if this.step.run}}
              <Button
                @size='sm'
                @tone='primary'
                @appearance='accent'
                @busy={{this.busy}}
                @busyLabel='Working'
                {{on 'click' this.step.run}}
              >{{this.step.label}}</Button>
            {{/if}}
            {{#if this.link}}
              {{#if @inDrawer}}
                <Button
                  @size='sm'
                  @appearance='outlined'
                  aria-expanded={{if this.shareOpen 'true' 'false'}}
                  {{on 'click' this.toggleShare}}
                >Share with customer</Button>
              {{else}}
                <Popover
                  @label='Share with customer'
                  @placement='bottom-start'
                  @onOpenChange={{this.focusLink}}
                >
                  <:trigger as |open toggle|>
                    <Button
                      @size='sm'
                      @appearance='outlined'
                      aria-haspopup='dialog'
                      aria-expanded={{if open 'true' 'false'}}
                      {{on 'click' toggle}}
                    >Share with customer</Button>
                  </:trigger>
                  <:default as |close|>
                    <ShareBody
                      @previewHref={{this.previewHref}}
                      @copied={{this.copied}}
                      @onCopy={{this.copyLink}}
                      @onDone={{close}}
                      @canEmail={{this.canEmail}}
                      @emailing={{this.emailing}}
                      @onEmail={{this.emailAgain}}
                    />
                  </:default>
                </Popover>
              {{/if}}
            {{else}}
              <span class='muted' role='status'>Making the customer link…</span>
            {{/if}}
            {{#if this.menu.length}}
              {{#if @inDrawer}}
                {{#each this.menu key='label' as |m|}}
                  <Button
                    @size='sm'
                    @appearance='outlined'
                    {{on 'click' m.onSelect}}
                  >{{m.label}}</Button>
                {{/each}}
              {{else}}
                <Menu
                  @items={{this.menu}}
                  @label='More for order {{this.o.orderNumber}}'
                  @align='end'
                >
                  <:trigger as |_open toggle|>
                    <Button
                      @size='sm'
                      @appearance='outlined'
                      {{on 'click' toggle}}
                    >More</Button>
                  </:trigger>
                </Menu>
              {{/if}}
            {{/if}}
          </div>
        </div>
        {{#if this.confirming}}
          <div class='override'>
            <p class='confirm'>Approve this order for the customer? It is
              recorded as approved by staff, and it can’t be undone.</p>
            <div class='acts'>
              <Button
                @size='sm'
                @tone='primary'
                @appearance='accent'
                data-proof-confirm
                @busy={{this.busy}}
                @busyLabel='Working'
                {{on 'click' this.approveForCustomer}}
              >Approve for the customer</Button>
              <Button
                @size='sm'
                @appearance='outlined'
                {{on 'click' this.cancelApprove}}
              >Cancel</Button>
            </div>
          </div>
        {{/if}}
        {{#if this.overriding}}
          <div class='override'>
            <Field
              @label='{{this.overrideLabel}}: why?'
              @error={{this.reasonError}}
              as |id|
            >
              <TextInput
                @controlId={{id}}
                data-proof-reason
                @value={{this.reason}}
                @onInput={{this.setReason}}
              />
            </Field>
            <div class='acts'>
              <Button
                @size='sm'
                @tone='primary'
                @appearance='accent'
                {{on 'click' this.saveOverride}}
              >{{this.overrideLabel}}</Button>
              <Button
                @size='sm'
                @appearance='outlined'
                {{on 'click' this.cancelOverride}}
              >Cancel</Button>
            </div>
          </div>
        {{/if}}
        {{#if @inDrawer}}{{#if this.shareOpen}}<ShareBody
              @previewHref={{this.previewHref}}
              @copied={{this.copied}}
              @onCopy={{this.copyLink}}
              @onDone={{this.toggleShare}}
              @canEmail={{this.canEmail}}
              @emailing={{this.emailing}}
              @onEmail={{this.emailAgain}}
            />{{/if}}{{/if}}

        {{#if this.error}}
          <Alert @tone='danger' @title='That did not go through'>{{this.error}}
            Nothing was changed.</Alert>
        {{/if}}
        {{#if this.result}}
          <Alert @tone='success' @title='Done'>{{this.result}}</Alert>
        {{/if}}

        <h3 class='sub'><Eyebrow>Signs · {{this.signs.length}}</Eyebrow></h3>
        <ul class='signs'>
          {{#each this.signs key='id' as |s|}}
            <li class='sign'>
              <Item @wrap={{true}}>
                <:leading><span class='thumb'>{{#if s.picture}}<img
                        class='thumb-img'
                        src={{s.picture}}
                        alt=''
                      />{{/if}}</span></:leading>
                <:title><strong>{{s.name}}</strong></:title>
                <:description><span class='sign-desc'><Status
                      @tone={{s.tone}}
                    >{{s.said}}</Status><span
                      class='muted mono sign-small'
                    >{{s.small}}</span></span></:description>
                <:actions><Button
                    @size='sm'
                    @appearance='outlined'
                    data-proof-sign={{s.id}}
                    aria-label='Open {{s.name}}'
                    {{on 'click' (fn this.openSign s.id)}}
                  >Open</Button></:actions>
              </Item>
            </li>
          {{else}}
            <li class='sign muted'>This order has no signs.</li>
          {{/each}}
        </ul>

        {{#unless @inDrawer}}
          <Drawer
            class='sign-drawer'
            @open={{this.drawerOpen}}
            @onClose={{this.closeSign}}
            @label='Sign {{this.opened.name}}'
            @placement='end'
          >
            <:title><DrawerHead
                @title={{this.opened.name}}
                @onClose={{this.closeSign}}
              /></:title>
            <:default>
              {{#if this.opened}}<SignDetail
                  @sign={{this.opened}}
                  @facts={{this.openedFacts}}
                  @canSettle={{this.canSettle}}
                  @canRevise={{this.canRevise}}
                  @editing={{this.editing}}
                  @onEdit={{this.startEdit}}
                  @onDoneEdit={{this.stopEdit}}
                  @onSaveNote={{this.saveNote}}
                  @onRevise={{this.revise}}
                />{{/if}}
            </:default>
            <:footer>
              {{#if this.opened}}
                <SignActions
                  @canSettle={{this.canSettle}}
                  @busy={{this.busy}}
                  @onSettle={{this.settle}}
                  @onClose={{this.closeSign}}
                />
              {{/if}}
            </:footer>
          </Drawer>
        {{/unless}}
      {{/if}}
    </section>
    <style scoped>
      .proof-desk {
        display: grid;
        gap: var(--boxel-sp-xs);
        min-width: 0;
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
      }
      .now {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        justify-content: space-between;
        gap: var(--boxel-sp-2xs) var(--boxel-sp-sm);
      }
      .who {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-4xs) var(--boxel-sp-xs);
        min-width: 0;
        margin: 0;
      }
      .acts {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-3xs);
      }
      .muted {
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-xs);
      }
      .mono {
        font-family: var(--font-mono);
        font-variant-numeric: tabular-nums;
      }
      .sub {
        padding-top: var(--boxel-sp-2xs);
        border-top: 1px solid var(--border);
      }
      .signs {
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .sign {
        container-type: inline-size;
        padding-block: var(--boxel-sp-3xs);
      }
      /* status, then the sku line under it: the name keeps the row's width */
      .sign-desc {
        display: grid;
        gap: var(--boxel-sp-5xs);
        justify-items: start;
      }
      .sign-small {
        overflow-wrap: anywhere;
      }
      .sign + .sign {
        border-top: 1px solid var(--border);
      }
      .thumb {
        display: grid;
        place-items: center;
        width: 3.25rem;
        height: 3.25rem;
        border-radius: var(--boxel-border-radius-sm);
        background-color: var(--muted);
      }
      .thumb-img {
        max-width: 2.75rem;
        max-height: 2.75rem;
      }
      .override {
        display: grid;
        gap: var(--boxel-sp-3xs);
        max-width: 32rem;
      }
      .sign-name {
        font-size: var(--boxel-font-size);
        font-weight: 800;
      }
      .sign-drawer {
        --pretui-drawer-size: 26rem;
      }
    </style>
  </template>
}
