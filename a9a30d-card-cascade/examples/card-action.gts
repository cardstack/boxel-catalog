// Card Action: writes into other cards in the middle of a board.
// Wire in the card (or several) to change, then either
//   set fields – field names and values: JSON ({"status": "done"}) or one per
//                line ("status: done"). An AI Action in fields mode feeds it
//                directly: the AI decides, this writes it down.
//   run action – one of the card's own actions (the @operation declarations
//                its author wrote: "addComment", "archive"…), listed for you,
//                with what it needs as JSON.
// Wave 2 of Card Cascade's commands (patch-fields, invoke-card-operation).
import {
  CardDef,
  Component,
  field,
  contains,
  linksTo,
  linksToMany,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import TextAreaField from '@cardstack/base/text-area';
import { getDeclaredOperations } from '@cardstack/base/operations';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { tracked } from '@glimmer/tracking';
import { eq } from '@cardstack/boxel-ui/helpers';
import PencilIcon from '@cardstack/boxel-icons/pencil';
import PatchFieldsCommand from '@cardstack/boxel-host/tools/patch-fields';
import InvokeCardOperationCommand from '@cardstack/boxel-host/tools/invoke-card-operation';
import OpenSecureWindowTool from '@cardstack/boxel-host/tools/open-secure-window';

type Env = {
  commandContext: any;
  store: any;
  say?: (t: string) => void;
};

export const CHANGE_MODES = [
  { id: 'set', label: 'Set fields', hint: 'Write values into its fields' },
  {
    id: 'action',
    label: 'Run an action',
    hint: 'One of the card’s own actions',
  },
] as const;
const modeOf = (m: string | null | undefined) =>
  m === 'action' ? 'action' : 'set';

// an action that calls an outside service with the person's key, before
// they've approved a key for it
const NEEDS_KEY =
  /binding not approved|binding-not-approved|own key|needs-approval|credential rejected/i;
const BAD_KEY = /credential rejected/i;

const titleOf = (c: any) =>
  String(c?.cardTitle ?? c?.title ?? c?.id?.split('/').pop() ?? 'a card');

// a value as written: numbers, true/false, null, lists and objects are read
// as JSON; anything else stays words
function valueOf(raw: string) {
  const t = raw.trim();
  if (/^(-?\d+(\.\d+)?|true|false|null)$/.test(t) || /^[[{"]/.test(t)) {
    try {
      return JSON.parse(t);
    } catch {
      /* words */
    }
  }
  return t;
}

// {"a": 1} or "a: 1" lines → { a: 1 }
export function parseChanges(
  text: string | null | undefined,
): Record<string, unknown> {
  const t = String(text ?? '').trim();
  if (!t) return {};
  if (t.startsWith('{')) {
    try {
      const o = JSON.parse(t);
      if (o && typeof o === 'object' && !Array.isArray(o)) return o;
    } catch {
      throw new Error('the changes look like JSON but aren’t readable');
    }
  }
  const out: Record<string, unknown> = {};
  for (const line of t.split('\n')) {
    const i = line.indexOf(':');
    if (i <= 0) continue;
    const name = line.slice(0, i).trim();
    if (name) out[name] = valueOf(line.slice(i + 1));
  }
  return out;
}

// the actions a card's author declared, by name
export function actionsOf(card: any): string[] {
  if (!card) return [];
  try {
    return Object.keys(getDeclaredOperations(card)).sort();
  } catch {
    return [];
  }
}

class ChangeView extends Component<typeof CardAction> {
  @tracked busy = false;
  @tracked problem = '';
  modes = CHANGE_MODES;

  get mode() {
    return modeOf(this.args.model.mode);
  }
  get isAction() {
    return this.mode === 'action';
  }
  get targets() {
    return this.args.model.targets ?? [];
  }
  get targetNames() {
    const t = this.targets;
    if (!t.length) return '';
    const names = t.slice(0, 3).map(titleOf).join(', ');
    return t.length > 3 ? `${names} and ${t.length - 3} more` : names;
  }
  get actions() {
    return actionsOf(this.targets[0]);
  }
  get noActions() {
    return (
      this.isAction && this.targets.length > 0 && this.actions.length === 0
    );
  }
  setMode = (id: string) => {
    this.args.model.mode = id;
  };
  setAction = (ev: Event) => {
    this.args.model.action = (ev.target as HTMLSelectElement).value;
  };
  edit = (name: 'changes' | 'payload', ev: Event) => {
    (this.args.model as any)[name] = (ev.target as HTMLTextAreaElement).value;
  };
  // opens Boxel's secure window, where the person adds or picks a key and
  // approves it for this action; the key never passes through the board
  approveKey = async () => {
    const ctx = (this.args.context as any)?.commandContext;
    const target = this.targets[0] as any;
    const action = (this.args.model.action ?? '').trim();
    if (!ctx || !target?.id || !action) {
      this.problem = 'Open the board in its workspace to approve a key.';
      return;
    }
    try {
      const r: any = await new OpenSecureWindowTool(ctx).execute({
        mode:
          this.args.model.keyNeeded === 'replace' ? 'replace-key' : 'enter-key',
        cardId: target.id,
        operation: action,
        reason: `The board runs ${action} on ${titleOf(target)}`,
      } as any);
      if (r?.status === 'blocked')
        this.problem =
          'Your browser blocked the popup: press “Open the popup” in the dialog.';
      else this.args.model.keyNeeded = '';
    } catch (e: any) {
      this.problem = e?.message ?? String(e);
    }
  };
  changeNow = async () => {
    this.busy = true;
    this.problem = '';
    try {
      await this.args.model.cascadeRun!({
        commandContext: (this.args.context as any)?.commandContext,
        store: (this.args.context as any)?.store,
      });
    } catch (e: any) {
      this.problem = e?.message ?? String(e);
    } finally {
      this.busy = false;
    }
  };

  <template>
    <article class='change' data-change-cards>
      <header>
        <span class='mark'>✎</span>
        <strong>Card Action</strong>
      </header>
      <p class='who'>
        {{#if this.targetNames}}
          <b>Changes:</b>
          {{this.targetNames}}
        {{else}}
          Wire in the card to change (or several).
        {{/if}}
      </p>
      <div class='modes' role='group' aria-label='What to do'>
        {{#each this.modes as |m|}}
          <button
            type='button'
            class='mode {{if (eq m.id this.mode) "on"}}'
            title={{m.hint}}
            data-change-mode={{m.id}}
            {{on 'click' (fn this.setMode m.id)}}
          >{{m.label}}</button>
        {{/each}}
      </div>
      {{#if this.isAction}}
        {{#if this.noActions}}
          <p class='hint'>This card has no actions of its own. Use Set fields.</p>
        {{else}}
          <select
            aria-label='Action'
            data-change-action
            {{on 'change' this.setAction}}
          >
            <option value='' selected={{eq '' @model.action}}>Pick an action…</option>
            {{#each this.actions as |a|}}
              <option value={{a}} selected={{eq a @model.action}}>{{a}}</option>
            {{/each}}
          </select>
          <textarea
            class='code'
            aria-label='What the action needs'
            placeholder='What it needs, as JSON: {"comment": "Looks good"}'
            value={{@model.payload}}
            data-change-payload
            {{on 'input' (fn this.edit 'payload')}}
          ></textarea>
        {{/if}}
      {{else}}
        <textarea
          class='code'
          aria-label='The changes'
          placeholder='One per line, field: value (status: done), or JSON'
          value={{@model.changes}}
          data-change-changes
          {{on 'input' (fn this.edit 'changes')}}
        ></textarea>
      {{/if}}
      {{#if @model.keyNeeded}}
        <button
          type='button'
          class='key'
          data-change-approve-key
          {{on 'click' this.approveKey}}
        >🔑
          {{if
            (eq @model.keyNeeded 'replace')
            'Replace the key'
            'Add or approve a key'
          }}
          for
          {{@model.action}}</button>
      {{/if}}
      <section class='out' aria-live='polite'>
        {{#if this.problem}}
          <p class='problem'>{{this.problem}}</p>
        {{else if this.busy}}
          <p class='wait'>Changing…</p>
        {{else if @model.result}}
          <pre>{{@model.result}}</pre>
        {{else}}
          <p class='wait'>What changed appears here after a run.</p>
        {{/if}}
      </section>
      <footer>
        <span class='by'>{{@model.changed}}</span>
        <button
          type='button'
          class='go'
          disabled={{this.busy}}
          data-change-now
          {{on 'click' this.changeNow}}
        >{{if this.busy 'Changing…' 'Change now'}}</button>
      </footer>
    </article>
    <style scoped>
      .change {
        height: 100%;
        box-sizing: border-box;
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 12px;
        background: var(--cc-surface, #16181d);
        color: #f3ede2;
        font:
          13px/1.4 Inter,
          system-ui,
          sans-serif;
        overflow: hidden;
      }
      header {
        display: flex;
        align-items: center;
        gap: 8px;
      }
      .mark {
        color: #fbbf24;
      }
      header strong {
        font-size: 14px;
      }
      .who,
      .hint {
        margin: 0;
        color: #c8bea9;
        font-size: 12px;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .hint {
        white-space: normal;
      }
      .who b {
        color: #f3ede2;
        font-weight: 600;
      }
      .modes {
        display: grid;
        grid-template-columns: 1fr 1fr;
        gap: 4px;
      }
      .mode {
        background: #2a2418;
        color: #c8bea9;
        border: 1px solid #4a3f2a;
        border-radius: 6px;
        padding: 4px 0;
        font-size: 12px;
        cursor: pointer;
      }
      .mode.on {
        background: #fbbf24;
        color: #1a160f;
        border-color: #fbbf24;
        font-weight: 600;
      }
      select,
      textarea {
        width: 100%;
        box-sizing: border-box;
        background: var(--cc-well, #0d0f12);
        color: #f3ede2;
        border: 1px solid #4a3f2a;
        border-radius: 6px;
        padding: 6px 9px;
        font: inherit;
      }
      textarea {
        resize: none;
        min-height: 64px;
      }
      .code {
        font-family: ui-monospace, monospace;
        font-size: 12px;
      }
      textarea:focus-visible,
      select:focus-visible,
      button:focus-visible {
        outline: 2px solid #fbbf24;
        outline-offset: 1px;
      }
      .out {
        flex: 1;
        min-height: 0;
        overflow: auto;
        background: var(--cc-well, #0d0f12);
        border-radius: 6px;
        padding: 8px 10px;
      }
      pre {
        margin: 0;
        white-space: pre-wrap;
        font:
          12px/1.4 ui-monospace,
          monospace;
      }
      .wait {
        margin: 0;
        color: #8f8574;
      }
      .problem {
        margin: 0;
        color: #fca5a5;
      }
      footer {
        display: flex;
        align-items: center;
        gap: 8px;
      }
      .by {
        flex: 1;
        color: #8f8574;
        font-size: 11px;
      }
      .go {
        background: #fbbf24;
        color: #1a160f;
        border: 0;
        border-radius: 6px;
        padding: 5px 12px;
        font-weight: 600;
        cursor: pointer;
      }
      .key {
        background: #2a2418;
        color: #fbbf24;
        border: 1px dashed #fbbf24;
        border-radius: 6px;
        padding: 6px 10px;
        font: inherit;
        font-weight: 600;
        cursor: pointer;
        text-align: left;
      }
      .go[disabled] {
        opacity: 0.6;
        cursor: default;
      }
    </style>
  </template>
}

export class CardAction extends CardDef {
  static displayName = 'Card Action';
  static icon = PencilIcon;
  static cascadeKind = 'step';
  // what a copy without results keeps (its settings); the rest is what a run made
  static cascadeInputs = [
    'card',
    'cards',
    'mode',
    'changes',
    'action',
    'payload',
  ];
  static cascadeHide = ['keyNeeded'];
  static cascadeLabels = {
    card: 'the card to change',
    cards: 'or several cards',
    mode: 'what to do (set, action)',
    changes: 'the changes (field: value, or JSON)',
    action: 'the action to run',
    payload: 'what the action needs (JSON)',
    changed: 'what changed',
    result: 'the details',
  };

  @field card = linksTo(CardDef);
  @field cards = linksToMany(CardDef);
  @field mode = contains(StringField);
  @field changes = contains(TextAreaField);
  @field action = contains(StringField);
  @field payload = contains(TextAreaField);
  // out
  @field changed = contains(StringField);
  @field result = contains(TextAreaField);
  // set when an action needs the person to approve a key for it first
  @field keyNeeded = contains(StringField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: CardAction) {
      return modeOf(this.mode) === 'action' && this.action
        ? `Run ${this.action}`
        : 'Card Action';
    },
  });

  // the card and the list, each card once
  get targets(): CardDef[] {
    const all = [this.card, ...((this.cards ?? []) as CardDef[])].filter(
      Boolean,
    ) as CardDef[];
    return all.filter(
      (c, i) => all.findIndex((d) => (d.id ?? d) === (c.id ?? c)) === i,
    );
  }

  cascadeSummary() {
    return this.changed ?? '';
  }

  async cascadeRun(env: Env) {
    const ctx = env.commandContext;
    if (!ctx)
      throw new Error(
        'this view can’t change cards; run it from its workspace',
      );
    const targets = this.targets.filter((c) => c.id);
    if (!targets.length)
      throw new Error(
        'there is no card to change: wire one into “the card to change”',
      );
    const n = targets.length;
    const many = `${n} card${n === 1 ? '' : 's'}`;

    if (modeOf(this.mode) === 'action') {
      const action = (this.action ?? '').trim();
      if (!action) throw new Error('pick the action to run');
      let payload: unknown = undefined;
      const raw = (this.payload ?? '').trim();
      if (raw) {
        try {
          payload = raw.startsWith('{') ? JSON.parse(raw) : parseChanges(raw);
        } catch {
          throw new Error('what the action needs isn’t readable JSON');
        }
      }
      const lines: string[] = [];
      let ok = 0;
      let needsKey = '';
      for (const c of targets) {
        try {
          const r: any = await new InvokeCardOperationCommand(ctx).execute({
            cardId: c.id,
            operation: action,
            ...(payload !== undefined ? { payload } : {}),
          } as any);
          ok++;
          lines.push(
            `✓ ${titleOf(c)}${r?.version ? ` (version ${String(r.version).slice(0, 8)})` : ''}`,
          );
        } catch (e: any) {
          const msg = String(e?.message ?? e);
          if (NEEDS_KEY.test(msg) || NEEDS_KEY.test(String(e?.code ?? '')))
            needsKey = BAD_KEY.test(msg) ? 'replace' : 'add';
          lines.push(`✗ ${titleOf(c)}: ${msg}`);
        }
      }
      this.result = lines.join('\n');
      this.changed = `ran ${action} on ${ok} of ${many}`;
      this.keyNeeded = needsKey;
      if (needsKey && !ok)
        throw new Error(
          `${action} calls an outside service with your key: press the 🔑 button on the Card Action card, then run again`,
        );
      if (!ok)
        throw new Error(lines[0]?.replace(/^✗ /, '') ?? 'the action failed');
      return;
    }

    const updates = parseChanges(this.changes);
    const names = Object.keys(updates);
    if (!names.length)
      throw new Error(
        'there are no changes: write field: value lines, or wire them in',
      );
    const lines: string[] = [];
    let ok = 0;
    for (const c of targets) {
      try {
        const r: any = await new PatchFieldsCommand(ctx).execute({
          cardId: c.id,
          fieldUpdates: updates,
        } as any);
        const done: string[] = [...(r?.updatedFields ?? [])];
        const errs = Object.entries(
          (r?.errors ?? {}) as Record<string, string>,
        );
        if (done.length) ok++;
        lines.push(
          `${done.length ? '✓' : '✗'} ${titleOf(c)}: ${done.length ? done.join(', ') : 'nothing changed'}${errs.length ? `\n  ${errs.map(([k, v]) => `${k}: ${v}`).join('\n  ')}` : ''}`,
        );
      } catch (e: any) {
        lines.push(`✗ ${titleOf(c)}: ${e?.message ?? e}`);
      }
    }
    this.result = lines.join('\n');
    this.changed = `changed ${ok} of ${many}`;
    if (!ok) throw new Error(lines[0]?.replace(/^✗ /, '') ?? 'nothing changed');
  }

  static isolated = ChangeView;
  static embedded = ChangeView;
  static fitted = ChangeView;
}
