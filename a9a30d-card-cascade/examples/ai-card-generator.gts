// AI Card Generator: the pre-packaged AI step whose answer is cards, not words.
//   make: new cards of a type you pick (the dropdown lists this workspace's
//         types, or wire in an example card), as many as you ask for, from
//         instructions + whatever is wired in (words, a list, a picture).
//   edit: changes the fields of the cards wired in, following instructions,
//         and can look at a picture first (a Screenshot of the card, say).
// It reads the type's fields so the AI fills real ones. Links between cards
// and code (how a card looks) are out of reach: it writes field values only.
// Out come the cards it made or changed (for a For each frame, Card Action or
// a Screenshot), how many, their titles, and a report.
// Wave 2 of Card Cascade's commands.
import {
  CardDef,
  Component,
  field,
  contains,
  linksTo,
  linksToMany,
  realmURL,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import TextAreaField from '@cardstack/base/text-area';
import NumberField from '@cardstack/base/number';
import { FileDef } from '@cardstack/base/file-api';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { tracked } from '@glimmer/tracking';
import { eq } from '@cardstack/boxel-ui/helpers';
import SparklesIcon from '@cardstack/boxel-icons/sparkles';
import PatchFieldsCommand from '@cardstack/boxel-host/tools/patch-fields';
import SaveCardCommand from '@cardstack/boxel-host/tools/save-card';
import { toDataUrl } from '@cardstack/catalog/6a076d-ai-image-generator/helpers/image';
import { ask, LLM_MODELS, modelLabel } from './design-review';
import { listTypes, type TypeOption } from './search';
import {
  attributesSchema,
  currentValues,
  jsonOf,
  parseType,
  refOf,
  titleOf,
  typeText,
  writeCards,
  type Ref,
} from './card-shapes';

type Env = {
  commandContext: any;
  store: any;
  say?: (t: string) => void;
  usage?: (r: any) => void;
};
const DEFAULT_MODEL = 'google/gemini-4-hydrogen';
const MAX_CARDS = 20;
const isPicture = (f: any) =>
  /\.(png|jpe?g|webp|gif)$/i.test(String(f?.url ?? f?.id ?? ''));
const modeOf = (m: string | null | undefined) =>
  m === 'edit' ? 'edit' : 'make';

class AiCardGeneratorView extends Component<typeof AiCardGenerator> {
  @tracked busy = false;
  @tracked problem = '';
  @tracked types: TypeOption[] = [];
  models = LLM_MODELS;

  get mode() {
    return modeOf(this.args.model.mode);
  }
  get typeLabel() {
    return this.args.model.typeRef?.name ?? '';
  }
  get made() {
    return ((this.args.model.cards ?? []) as any[])
      .filter(Boolean)
      .map(titleOf)
      .slice(0, 10);
  }
  get here() {
    return (this.args.model as any)[realmURL]?.href ?? '';
  }
  setMode = (m: string) => {
    this.args.model.mode = m;
  };
  loadTypes = async () => {
    if (!this.here) return;
    try {
      this.types = await listTypes(this.here);
    } catch (e: any) {
      this.problem = `Couldn’t list the card types: ${e?.message ?? e}`;
    }
  };
  key = (t: TypeOption) => `${t.module}#${t.name}`;
  isPicked = (t: TypeOption) =>
    t.module === this.args.model.typeModule &&
    t.name === this.args.model.typeName;
  pickType = (ev: Event) => {
    const t = this.types.find(
      (o) => this.key(o) === (ev.target as HTMLSelectElement).value,
    );
    if (!t) return;
    this.args.model.typeModule = t.module;
    this.args.model.typeName = t.name;
  };
  pickModel = (ev: Event) => {
    this.args.model.model = (ev.target as HTMLSelectElement).value;
  };
  edit = (name: 'instructions', ev: Event) => {
    (this.args.model as any)[name] = (ev.target as HTMLTextAreaElement).value;
  };
  setHowMany = (ev: Event) => {
    const n = Number((ev.target as HTMLInputElement).value);
    this.args.model.howMany =
      Number.isFinite(n) && n > 0 ? Math.min(MAX_CARDS, n) : (null as any);
  };
  isModel = (id: string) => id === (this.args.model.model || DEFAULT_MODEL);
  goNow = async () => {
    this.busy = true;
    this.problem = '';
    try {
      const ctx = (this.args.context as any)?.commandContext;
      await this.args.model.cascadeRun({
        commandContext: ctx,
        store: (this.args.context as any)?.store,
      });
      if (ctx)
        await new SaveCardCommand(ctx).execute({
          card: this.args.model,
        } as any);
    } catch (e: any) {
      this.problem = e?.message ?? String(e);
    } finally {
      this.busy = false;
    }
  };

  <template>
    <article class='aic' data-ai-cards>
      <header>
        <span class='mark'>✦</span>
        <strong>AI Card Generator</strong>
        <span class='what'>{{if
            (eq this.mode 'make')
            (if this.typeLabel this.typeLabel 'pick a card type')
            'edits the cards wired in'
          }}</span>
      </header>
      <div class='seg' role='group' aria-label='What it does'>
        <button
          type='button'
          aria-pressed={{if (eq this.mode 'make') 'true' 'false'}}
          data-aic-make
          {{on 'click' (fn this.setMode 'make')}}
        >Make new cards</button>
        <button
          type='button'
          aria-pressed={{if (eq this.mode 'edit') 'true' 'false'}}
          data-aic-edit
          {{on 'click' (fn this.setMode 'edit')}}
        >Edit cards</button>
      </div>
      {{#if (eq this.mode 'make')}}
        <div class='row'>
          {{#if this.types.length}}
            <select
              aria-label='Card type'
              data-aic-type
              {{on 'change' this.pickType}}
            >
              <option value=''>Card type…</option>
              {{#each this.types as |t|}}
                <option
                  value={{this.key t}}
                  selected={{this.isPicked t}}
                >{{t.label}}</option>
              {{/each}}
            </select>
          {{else}}
            <button
              type='button'
              class='plain'
              data-aic-load-types
              {{on 'click' this.loadTypes}}
            >{{if
                this.typeLabel
                'Change card type…'
                'Choose a card type…'
              }}</button>
          {{/if}}
          <input
            class='n'
            type='number'
            min='1'
            max='20'
            aria-label='How many cards'
            placeholder='how many'
            value={{@model.howMany}}
            {{on 'input' this.setHowMany}}
          />
        </div>
      {{/if}}
      <textarea
        aria-label='Instructions'
        placeholder={{if
          (eq this.mode 'make')
          'What to make: 5 recipe cards for a rainy day, using the list wired in'
          'What to change: make the description friendlier, fix the problems in the picture'
        }}
        value={{@model.instructions}}
        data-aic-instructions
        {{on 'input' (fn this.edit 'instructions')}}
      ></textarea>
      <select
        class='model'
        aria-label='AI model'
        {{on 'change' this.pickModel}}
      >
        {{#each this.models as |m|}}
          <option
            value={{m.id}}
            selected={{this.isModel m.id}}
          >{{m.label}}</option>
        {{/each}}
      </select>
      <section class='out' aria-live='polite'>
        {{#if this.problem}}
          <p class='problem'>{{this.problem}}</p>
        {{else if this.busy}}
          <p class='wait'>{{if
              (eq this.mode 'make')
              'Making cards…'
              'Editing…'
            }}</p>
        {{else if this.made.length}}
          <ul>{{#each this.made as |t|}}<li>{{t}}</li>{{/each}}</ul>
          {{#if @model.report}}<pre>{{@model.report}}</pre>{{/if}}
        {{else}}
          <p class='wait'>The cards it makes or changes appear here after a run.</p>
        {{/if}}
      </section>
      <footer>
        <span class='by'>{{@model.by}}</span>
        <button
          type='button'
          class='go'
          disabled={{this.busy}}
          data-aic-now
          {{on 'click' this.goNow}}
        >{{if (eq this.mode 'make') 'Make now' 'Edit now'}}</button>
      </footer>
    </article>
    <style scoped>
      .aic {
        height: 100%;
        box-sizing: border-box;
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 12px;
        background: var(--cc-surface, #16181d);
        color: #f5ece3;
        font:
          13px/1.4 Inter,
          system-ui,
          sans-serif;
        overflow: hidden;
      }
      header {
        display: flex;
        align-items: baseline;
        gap: 8px;
      }
      .mark {
        color: #fdba74;
      }
      .what {
        color: #c4ac98;
        font-size: 12px;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .seg {
        display: flex;
        gap: 4px;
      }
      .seg button {
        flex: 1;
        background: var(--cc-well, #0d0f12);
        color: #c4ac98;
        border: 1px solid #45342a;
        border-radius: 6px;
        padding: 4px 8px;
        font: inherit;
        cursor: pointer;
      }
      .seg button[aria-pressed='true'] {
        background: #3a2a1f;
        color: #f5ece3;
        border-color: #fdba74;
      }
      .row {
        display: flex;
        gap: 6px;
      }
      .row > select,
      .row > .plain {
        flex: 1;
        min-width: 0;
      }
      .n {
        flex: 0 0 86px;
      }
      select,
      textarea,
      input,
      .plain {
        box-sizing: border-box;
        background: var(--cc-well, #0d0f12);
        color: #f5ece3;
        border: 1px solid #45342a;
        border-radius: 6px;
        padding: 5px 8px;
        font: inherit;
      }
      .plain {
        text-align: left;
        color: #c4ac98;
        cursor: pointer;
      }
      textarea {
        width: 100%;
        resize: none;
        min-height: 56px;
      }
      .model {
        font-size: 12px;
      }
      select:focus-visible,
      textarea:focus-visible,
      input:focus-visible,
      button:focus-visible {
        outline: 2px solid #fdba74;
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
      ul {
        margin: 0 0 6px;
        padding-left: 16px;
      }
      pre {
        margin: 0;
        white-space: pre-wrap;
        font:
          11px/1.4 ui-monospace,
          monospace;
        color: #c4ac98;
      }
      .wait {
        margin: 0;
        color: #96806e;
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
        color: #96806e;
        font-size: 11px;
      }
      .go {
        background: #fdba74;
        color: #1a1410;
        border: 0;
        border-radius: 6px;
        padding: 5px 12px;
        font-weight: 600;
        cursor: pointer;
      }
      .go[disabled] {
        opacity: 0.6;
        cursor: default;
      }
    </style>
  </template>
}

export class AiCardGenerator extends CardDef {
  static displayName = 'AI Card Generator';
  static icon = SparklesIcon;
  static cascadeKind = 'ai';
  static cascadeHide = ['typeModule', 'typeName', 'by'];
  static cascadeResults = ['cards', 'count', 'titles', 'report'];
  static cascadeLabels = {
    mode: 'make or edit',
    type: 'the type (from a Card Type)',
    example: 'make cards like this one',
    howMany: 'how many to make',
    instructions: 'instructions',
    input: 'about this (words, a list)',
    picture: 'a picture to look at',
    edit: 'the card to edit',
    editMany: 'cards to edit',
    cards: 'the cards it made or changed',
    count: 'how many',
    titles: 'their titles, one per line',
    report: 'what it did',
  };

  @field mode = contains(StringField);
  @field typeModule = contains(StringField);
  @field typeName = contains(StringField);
  // a type from a Card Type card ("<module>#<Name>")
  @field type = contains(StringField);
  @field example = linksTo(CardDef);
  @field howMany = contains(NumberField);
  @field instructions = contains(TextAreaField);
  @field input = contains(TextAreaField);
  @field picture = linksTo(FileDef);
  @field edit = linksTo(CardDef);
  @field editMany = linksToMany(CardDef);
  @field model = contains(StringField);
  // out
  @field cards = linksToMany(CardDef);
  @field count = contains(NumberField);
  @field titles = contains(TextAreaField);
  @field report = contains(TextAreaField);
  @field by = contains(StringField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: AiCardGenerator) {
      if (modeOf(this.mode) === 'edit') return 'AI edits cards';
      return this.typeName
        ? `AI makes ${this.typeName} cards`
        : 'AI Card Generator';
    },
  });

  get typeRef(): Ref | undefined {
    return (
      refOf(this.example) ??
      parseType(this.type) ??
      (this.typeModule && this.typeName
        ? { module: this.typeModule, name: this.typeName }
        : undefined)
    );
  }
  get modelId() {
    return this.model && LLM_MODELS.some((m: any) => m.id === this.model)
      ? this.model
      : DEFAULT_MODEL;
  }

  cascadeSummary() {
    if (typeof this.count !== 'number') return '';
    return `${modeOf(this.mode) === 'edit' ? 'changed' : 'made'} ${this.count}`;
  }

  async content(text: string) {
    const content: any[] = [{ type: 'text', text }];
    const pic: any = this.picture;
    if (pic && isPicture(pic))
      content.push({
        type: 'image_url',
        image_url: { url: await toDataUrl(String(pic.url ?? pic.id)) },
      });
    return content;
  }

  async cascadeRun(env: Env) {
    const ctx = env.commandContext;
    if (!ctx)
      throw new Error(
        'this view can’t reach the AI; run it from its workspace',
      );
    const what = (this.instructions ?? '').trim();
    const input = (this.input ?? '').trim();
    if (!what && !input)
      throw new Error(
        'write what to make or change, or wire words into “about this”',
      );
    return modeOf(this.mode) === 'edit'
      ? this.editCards(env, what, input)
      : this.makeCards(env, what, input);
  }

  async makeCards(env: Env, what: string, input: string) {
    const ctx = env.commandContext;
    const ref = this.typeRef;
    if (!ref)
      throw new Error('pick a card type to make (or wire in an example card)');
    const realm = (this as any)[realmURL]?.href;
    if (!realm) throw new Error('save the card in a workspace first');
    const n = Math.max(1, Math.min(MAX_CARDS, Number(this.howMany) || 1));
    const schema = await attributesSchema(ctx, ref);
    if (!Object.keys(schema.properties ?? {}).length)
      throw new Error(`${ref.name} has no fields the AI can fill`);
    const system = [
      what || 'Make useful cards from the material given.',
      `Make exactly ${n} ${ref.name} card${n === 1 ? '' : 's'}. Return JSON only: {"cards": [ {...}, ... ]}, each item an object of field values that follows this JSON schema (leave out fields you have nothing good for; never invent links or file URLs):`,
      JSON.stringify(schema),
    ].join('\n\n');
    const meta: { model?: string } = {};
    const text = await ask(
      env as any,
      this.modelId,
      system,
      await this.content(input || what),
      { json: true, maxTokens: 8000, meta },
    );
    let list: any[] = jsonOf(text)?.cards;
    if (!Array.isArray(list) || !list.length)
      throw new Error('the AI made no cards');
    list = list.filter((x) => x && typeof x === 'object').slice(0, n);
    const { made, lines } = await writeCards(env, realm, ref, list, { schema });
    this.cards = made as any;
    this.count = made.length;
    this.titles = made.map(titleOf).join('\n');
    this.report = lines.join('\n');
    this.by = modelLabel(meta.model ?? this.modelId);
    env.say?.(
      `Made ${made.length} ${ref.name} card${made.length === 1 ? '' : 's'}`,
    );
    if (!made.length)
      throw new Error(lines[0]?.replace(/^✗ /, '') ?? 'no cards were made');
  }

  async editCards(env: Env, what: string, input: string) {
    const ctx = env.commandContext;
    const targets = [this.edit, ...((this.editMany ?? []) as any[])]
      .filter((c: any) => c?.id)
      .filter(
        (c: any, i: number, a: any[]) =>
          a.findIndex((d) => d.id === c.id) === i,
      );
    if (!targets.length) throw new Error('wire in the card(s) to edit');
    const meta: { model?: string } = {};
    const lines: string[] = [];
    const changed: any[] = [];
    for (const c of targets as any[]) {
      try {
        const ref = refOf(c);
        if (!ref) throw new Error('its type couldn’t be read');
        const schema = await attributesSchema(ctx, ref);
        const now = currentValues(c, schema);
        const system = [
          what || 'Improve this card.',
          'You are editing one card. Return JSON only: {"changes": {field: newValue, ...}, "why": "one short line"}, with only the fields you change, following this JSON schema. Return {"changes": {}} if nothing should change.',
          JSON.stringify(schema),
        ].join('\n\n');
        const text = await ask(
          env as any,
          this.modelId,
          system,
          await this.content(
            `${input ? `${input}\n\n` : ''}The card now:\n${JSON.stringify(now, null, 2)}`,
          ),
          { json: true, maxTokens: 6000, meta },
        );
        const out = jsonOf(text);
        const updates =
          out?.changes && typeof out.changes === 'object' ? out.changes : {};
        for (const k of Object.keys(updates))
          if (!(k in (schema.properties ?? {}))) delete updates[k];
        if (!Object.keys(updates).length) {
          lines.push(
            `· ${titleOf(c)}: no change${out?.why ? ` (${out.why})` : ''}`,
          );
          continue;
        }
        const r: any = await new PatchFieldsCommand(ctx).execute({
          cardId: c.id,
          fieldUpdates: updates,
        } as any);
        const done: string[] = [...(r?.updatedFields ?? [])];
        const errs = Object.entries(
          (r?.errors ?? {}) as Record<string, string>,
        );
        if (done.length) changed.push(c);
        lines.push(
          `${done.length ? '✓' : '✗'} ${titleOf(c)}: ${done.length ? done.join(', ') : 'nothing changed'}${out?.why ? ` (${out.why})` : ''}${errs.length ? `\n  ${errs.map(([k, v]) => `${k}: ${v}`).join('\n  ')}` : ''}`,
        );
      } catch (e: any) {
        lines.push(`✗ ${titleOf(c)}: ${e?.message ?? e}`);
      }
    }
    this.cards = changed as any;
    this.count = changed.length;
    this.titles = changed.map(titleOf).join('\n');
    this.report = lines.join('\n');
    this.by = modelLabel(meta.model ?? this.modelId);
    env.say?.(`Changed ${changed.length} of ${targets.length}`);
    if (lines.every((l) => l.startsWith('✗')))
      throw new Error(lines[0].replace(/^✗ /, ''));
  }

  static isolated = AiCardGeneratorView;
  static embedded = AiCardGeneratorView;
  static fitted = AiCardGeneratorView;
}
