// New Card: makes cards. The end of a line, like a Save step.
// Give it a type (wire in a Card Type, or pick one here) and values: a JSON
// object, a JSON list of objects (one card each, e.g. an AI Action's answer
// in fields mode with "how many"), or "field: value" lines. Fields the type
// doesn't have are left out and named in the report.
// Out come the first card (for simple boards that want one), all of them
// (for a For each frame, Screenshot, Card Action), how many, and titles.
//
// Or it writes a new KIND of card ("Write the code (AI)"): an AI writes the
// card's code from what you ask for, with any skills wired in, and makes an
// example card on it. Wire in a card to start from and it writes a new
// version of that card's code instead (its values carry over). In a loop,
// round 1 hands on the card as it is, and each round after writes a new
// version from the feedback. A card's code only comes from an AI step;
// values alone never make one.
import {
  CardDef,
  Component,
  field,
  contains,
  linksTo,
  linksToMany,
  realmURL,
} from '@cardstack/base/card-api';
import enumField from '@cardstack/base/enum';
import WriteTextFileCommand from '@cardstack/boxel-host/tools/write-text-file';
import { eq } from '@cardstack/boxel-ui/helpers';
import {
  ask,
  codeIn,
  homeOf,
  LLM_MODELS,
  llmOf,
  loadCard,
  modelLabel,
  NEW_CARD_RULES,
  realmOf,
  sameModel,
  SkillSection,
  skillsText,
  slug,
  sourceOf,
  whyNot,
} from './design-review';
import StringField from '@cardstack/base/string';
import LLMModelField from '@cardstack/base/llm-model';
import TextAreaField from '@cardstack/base/text-area';
import NumberField from '@cardstack/base/number';
import { on } from '@ember/modifier';
import { fn, concat } from '@ember/helper';
import { tracked } from '@glimmer/tracking';
import FilePlusIcon from '@cardstack/boxel-icons/file-plus';
import SaveCardCommand from '@cardstack/boxel-host/tools/save-card';
import { listTypes, type TypeOption } from './search';
import {
  attributesSchema,
  parseType,
  refOf,
  titleOf,
  typeText,
  valueSets,
  writeCards,
} from './card-shapes';

type Env = {
  commandContext: any;
  store: any;
  round?: number;
  rounds?: number;
  say?: (t: string) => void;
};
const MAX_CARDS = 50;
// '' = make cards from values; 'code' = an AI writes a new kind of card
export const NEW_CARD_MODES = ['', 'code'];
const CODE_MODEL = 'anthropic/claude-sonnet-5.6';

const FRESH_CARD_RULES = `You write a new Boxel card: one .gts file that defines a CardDef.
Import from '@cardstack/base/card-api' (CardDef, Component, field, contains, containsMany, linksTo) and base fields ('@cardstack/base/string', '@cardstack/base/number', '@cardstack/base/boolean', '@cardstack/base/text-area', '@cardstack/base/date', '@cardstack/base/image-file-def'). No relative imports.
Export exactly one card class: export class Name extends CardDef, with static displayName, and isolated, embedded and fitted templates, each with <style scoped>. Give it a computed cardTitle.
Answer in exactly this shape and nothing else:
NOTES: one sentence on what you made
\`\`\`gts
...the whole file...
\`\`\``;

class NewCardView extends Component<typeof NewCard> {
  @tracked types: TypeOption[] = [];
  @tracked problem = '';
  @tracked busy = false;

  get picked() {
    return this.args.model.typeRef?.name ?? '';
  }
  get coding() {
    return this.args.model.mode === 'code';
  }
  get models() {
    return LLM_MODELS;
  }
  get modelId() {
    return this.args.model.llm || CODE_MODEL;
  }
  setMode = (m: string) => {
    this.args.model.mode = m;
  };
  setModel = (ev: Event) => {
    this.args.model.llm = (ev.target as HTMLSelectElement).value;
  };
  editAsk = (ev: Event) => {
    this.args.model.feedback = (ev.target as HTMLTextAreaElement).value;
  };
  get made() {
    return ((this.args.model.cards ?? []) as any[])
      .filter(Boolean)
      .map(titleOf)
      .slice(0, 10);
  }
  key = (t: TypeOption) => typeText(t);
  isPicked = (t: TypeOption) => typeText(t) === this.args.model.type;
  loadTypes = async () => {
    const here = (this.args.model as any)[realmURL]?.href;
    if (!here) return;
    try {
      this.types = await listTypes(here);
    } catch (e: any) {
      this.problem = `Couldn’t list the card types: ${e?.message ?? e}`;
    }
  };
  pick = (ev: Event) => {
    const v = (ev.target as HTMLSelectElement).value;
    if (v) this.args.model.type = v;
  };
  edit = (name: 'values' | 'folder' | 'nameBy', ev: Event) => {
    (this.args.model as any)[name] = (ev.target as HTMLInputElement).value;
  };
  makeNow = async () => {
    this.busy = true;
    this.problem = '';
    try {
      const ctx = (this.args.context as any)?.commandContext;
      await this.args.model.cascadeRun!({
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
    <article class='nc' data-new-card>
      <header><span class='mark'>＋</span><strong>New Card</strong>
        {{#if this.coding}}
          <span class='what'>{{@model.versionText}}{{#if @model.by}}
              · by
              {{@model.by}}{{/if}}</span>
        {{else}}
          <span class='what'>{{if
              this.picked
              this.picked
              'wire in a Card Type'
            }}</span>
        {{/if}}
      </header>
      <div class='seg' role='group' aria-label='What it makes'>
        <button
          type='button'
          aria-pressed={{if this.coding 'false' 'true'}}
          data-nc-mode='values'
          {{on 'click' (fn this.setMode '')}}
        >From values</button>
        <button
          type='button'
          aria-pressed={{if this.coding 'true' 'false'}}
          data-nc-mode='code'
          {{on 'click' (fn this.setMode 'code')}}
        >Write the code (AI)</button>
      </div>
      {{#if this.coding}}
        <select aria-label='Which AI writes it' {{on 'change' this.setModel}}>
          {{#each this.models as |m|}}
            <option
              value={{m.id}}
              selected={{eq m.id this.modelId}}
            >{{m.label}}</option>
          {{/each}}
        </select>
        <textarea
          aria-label='What to make or change'
          placeholder='What to make, or what to change in the card wired in'
          value={{@model.feedback}}
          data-nc-ask
          {{on 'input' this.editAsk}}
        ></textarea>
        <section class='out' aria-live='polite'>
          {{#if @model.error}}<p class='problem'>{{@model.error}}</p>{{/if}}
          {{#if @model.card}}
            <div class='made-card'><@fields.card @format='fitted' /></div>
          {{else}}
            <p class='wait'>The new card appears here after a run.</p>
          {{/if}}
          {{#if @model.notes}}<p class='notes'>{{@model.notes}}</p>{{/if}}
          {{#if @model.code}}
            <details><summary>See the code</summary><pre
              >{{@model.code}}</pre></details>
          {{/if}}
        </section>
      {{else}}
        {{#if this.types.length}}
          <select aria-label='Card type' data-nc-type {{on 'change' this.pick}}>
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
            data-nc-load
            {{on 'click' this.loadTypes}}
          >{{if this.picked 'Change card type…' 'Choose a card type…'}}</button>
        {{/if}}
        <textarea
          aria-label='Values'
          placeholder='Values: a JSON object, a JSON list (one card each), or field: value lines'
          value={{@model.values}}
          data-nc-values
          {{on 'input' (fn this.edit 'values')}}
        ></textarea>
        <div class='row'>
          <input
            aria-label='Folder'
            placeholder='folder (the type’s name)'
            value={{@model.folder}}
            {{on 'input' (fn this.edit 'folder')}}
          />
          <input
            aria-label='Name files by field'
            placeholder='name files by (field)'
            value={{@model.nameBy}}
            {{on 'input' (fn this.edit 'nameBy')}}
          />
        </div>
        <section class='out' aria-live='polite'>
          {{#if this.problem}}
            <p class='problem'>{{this.problem}}</p>
          {{else if this.busy}}
            <p class='wait'>Making…</p>
          {{else if this.made.length}}
            <ul>{{#each this.made as |t|}}<li>{{t}}</li>{{/each}}</ul>
            {{#if @model.report}}<pre>{{@model.report}}</pre>{{/if}}
          {{else}}
            <p class='wait'>The new cards appear here after a run.</p>
          {{/if}}
        </section>
        <footer>
          <span class='by'>{{if
              @model.count
              (concat @model.count ' made')
              ''
            }}</span>
          <button
            type='button'
            class='go'
            disabled={{this.busy}}
            data-nc-now
            {{on 'click' this.makeNow}}
          >Make now</button>
        </footer>
      {{/if}}
    </article>
    <style scoped>
      .nc {
        height: 100%;
        box-sizing: border-box;
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 12px;
        background: var(--cc-surface, #16181d);
        color: #f1eaf2;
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
        color: #f0abfc;
      }
      .what {
        color: #b9a6bd;
        font-size: 12px;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      select,
      textarea,
      input,
      .plain {
        box-sizing: border-box;
        background: var(--cc-well, #0d0f12);
        color: #f1eaf2;
        border: 1px solid #3e3242;
        border-radius: 6px;
        padding: 5px 8px;
        font: inherit;
      }
      select,
      .plain,
      textarea {
        width: 100%;
      }
      .plain {
        text-align: left;
        color: #b9a6bd;
        cursor: pointer;
      }
      textarea {
        resize: none;
        min-height: 64px;
        font-family: ui-monospace, monospace;
        font-size: 12px;
      }
      .row {
        display: flex;
        gap: 6px;
      }
      .seg {
        display: flex;
        gap: 4px;
      }
      .seg button {
        flex: 1;
        background: var(--cc-well, #0d0f12);
        color: #b9a6bd;
        border: 1px solid #3e3242;
        border-radius: 6px;
        padding: 4px 8px;
        font: inherit;
        font-size: 12px;
        cursor: pointer;
      }
      .seg button[aria-pressed='true'] {
        background: #3b2a40;
        color: #f1eaf2;
        border-color: #f0abfc;
      }
      .made-card {
        height: 150px;
        overflow: hidden;
        border-radius: 6px;
        container-type: size;
      }
      .made-card > :deep(*) {
        height: 100%;
      }
      .notes {
        margin: 6px 0 0;
        color: #d9cddc;
      }
      summary {
        cursor: pointer;
        color: #b9a6bd;
        margin-top: 6px;
      }
      details pre {
        max-height: 200px;
        overflow: auto;
        margin-top: 4px;
      }
      .row input {
        flex: 1;
        min-width: 0;
        font-size: 12px;
      }
      select:focus-visible,
      textarea:focus-visible,
      input:focus-visible,
      button:focus-visible {
        outline: 2px solid #f0abfc;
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
        color: #b9a6bd;
      }
      .wait {
        margin: 0;
        color: #8f7f93;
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
        color: #8f7f93;
        font-size: 11px;
      }
      .go {
        background: #f0abfc;
        color: #19161a;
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

export class NewCard extends CardDef {
  static displayName = 'New Card';
  static icon = FilePlusIcon;
  static cascadeKind = 'out';
  // what round 2 on goes on from in code mode (in a "for each" frame, kept
  // per thing)
  static cascadeCarries = ['card', 'cards', 'code', 'version'];
  // what a copy without results keeps (its settings); the rest is what a run made
  static cascadeInputs = [
    'type',
    'example',
    'values',
    'folder',
    'nameBy',
    'mode',
    'source',
    'feedback',
    'llm',
    'skills',
  ];
  static cascadeMakes = [
    'the cards it makes; in code mode, each version’s code and an example card in versions/',
  ];
  static cascadeLabels = {
    type: 'the type (from a Card Type)',
    example: 'make cards like this one',
    values: 'values (JSON, a JSON list, or field: value lines)',
    folder: 'folder',
    nameBy: 'name files by (field)',
    card: 'the first card made',
    cards: 'all the cards made',
    count: 'how many',
    titles: 'their titles, one per line',
    report: 'what it did',
    source: 'a card to start from',
    feedback: 'what to make or change',
    llm: 'model',
    skills: 'skills',
    code: 'its code',
    notes: 'what changed',
    version: 'version',
  };
  // each mode shows only its own ports
  cascadePorts() {
    if (this.mode === 'code')
      return {
        ins: ['source', 'feedback', 'llm', 'skills', 'values', 'folder'],
        outs: ['card', 'code', 'notes', 'version', 'by', 'error'],
      };
    return {
      ins: ['type', 'example', 'values', 'folder', 'nameBy'],
      outs: ['card', 'cards', 'count', 'titles', 'report'],
    };
  }

  @field type = contains(StringField);
  @field example = linksTo(CardDef);
  @field values = contains(TextAreaField);
  @field folder = contains(StringField);
  @field nameBy = contains(StringField);
  @field mode = contains(enumField(StringField, { options: NEW_CARD_MODES }));
  // code mode: the card to start from (never changed itself), what to make or
  // change (a loop brings the feedback back), the model and skills
  @field source = linksTo(CardDef);
  @field feedback = contains(TextAreaField);
  @field llm = contains(LLMModelField);
  @field skills = linksToMany(SkillSection);
  // out
  @field card = linksTo(CardDef);
  @field cards = linksToMany(CardDef);
  @field count = contains(NumberField);
  @field titles = contains(TextAreaField);
  @field report = contains(TextAreaField);
  // code mode out: the newest version's code, what changed, its number, who wrote it
  @field code = contains(TextAreaField);
  @field notes = contains(StringField);
  @field version = contains(NumberField);
  @field by = contains(StringField);
  @field error = contains(StringField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: NewCard) {
      if (this.mode === 'code') return 'New Card';
      const r = this.typeRef;
      return r ? `New ${r.name}` : 'New Card';
    },
  });

  get typeRef() {
    return parseType(this.type) ?? refOf(this.example);
  }

  get versionText() {
    return this.version
      ? `version ${this.version}`
      : this.card
        ? 'the original'
        : 'writes a card';
  }
  get modelId() {
    return llmOf(this.llm, CODE_MODEL);
  }

  cascadeSummary() {
    if (this.mode === 'code')
      return this.card
        ? `${this.versionText}${this.by ? ` by ${this.by}` : ''}`
        : '';
    return typeof this.count === 'number' ? `made ${this.count}` : '';
  }

  async cascadeRun(env: Env) {
    if (this.mode === 'code') return this.writeCode(env);
    const ctx = env.commandContext;
    if (!ctx)
      throw new Error('this view can’t make cards; run it from its workspace');
    const ref = this.typeRef;
    if (!ref)
      throw new Error('give it a type: wire in a Card Type, or pick one');
    const realm = (this as any)[realmURL]?.href;
    if (!realm) throw new Error('save the card in a workspace first');
    let sets: Record<string, unknown>[];
    try {
      sets = valueSets(this.values);
    } catch {
      throw new Error(
        'the values aren’t readable: use JSON, a JSON list, or field: value lines',
      );
    }
    if (!sets.length)
      throw new Error('there are no values to make a card from');
    if (sets.length > MAX_CARDS) sets = sets.slice(0, MAX_CARDS);
    const schema = await attributesSchema(ctx, ref);
    const { made, lines } = await writeCards(env, realm, ref, sets, {
      folder: this.folder ?? '',
      nameBy: this.nameBy ?? '',
      schema,
    });
    this.card = (made[0] ?? null) as any;
    this.cards = made as any;
    this.count = made.length;
    this.titles = made.map(titleOf).join('\n');
    this.report = lines.join('\n');
    env.say?.(
      `Made ${made.length} ${ref.name} card${made.length === 1 ? '' : 's'}`,
    );
    if (!made.length)
      throw new Error(lines[0]?.replace(/^✗ /, '') ?? 'no cards were made');
  }

  // code mode: an AI writes the card's code; the new card is an example on it
  private async writeCode(env: Env) {
    const round = env.round ?? 1;
    const source = this.source as CardDef | undefined;
    const ask_ = String(this.feedback ?? '').trim();
    // in a loop, round 1 hands on the card as it is (the review looks at it first)
    if (source && round === 1 && (env.rounds ?? 1) > 1) {
      this.card = source;
      this.cards = [source] as any;
      this.version = 0;
      this.notes = 'Round 1 hands on the card as it is.';
      this.by = '';
      this.error = '';
      this.code = (await sourceOf(source)).code;
      return;
    }
    if (!ask_)
      throw new Error(
        source
          ? 'say what to change (or loop feedback into it)'
          : 'say what card to make',
      );
    const realm = realmOf(this);
    if (!realm || !env.commandContext)
      throw new Error('run it from its workspace');
    const model = this.modelId;
    const skills = await skillsText(this.skills);
    const meta: { model?: string } = {};
    // in a loop, each round builds on the last round's version; otherwise it
    // starts from the card wired in (or from nothing)
    const looping = (env.rounds ?? 1) > 1;
    const current =
      (looping && round > 1 && (this.card as CardDef | undefined)) || source;
    const src = current ? await sourceOf(current) : undefined;
    const system = `${src ? NEW_CARD_RULES : FRESH_CARD_RULES}\n\n${skills}`;
    const prompt = src
      ? `WHAT TO CHANGE:\n${ask_}\n\nTHE CARD'S CURRENT FILE (class ${src.className}):\n\`\`\`gts\n${src.code}\n\`\`\``
      : `THE CARD TO MAKE:\n${ask_}`;
    let answer = await ask(
      env as any,
      model,
      system,
      [{ type: 'text', text: prompt }],
      { maxTokens: 32000, meta },
    );
    const n = looping ? Math.max(1, round - 1) : 1;
    const stamp = Date.now().toString(36).slice(-4);
    const folder = this.folder?.trim()
      ? `${this.folder.trim().replace(/^\/+|\/+$/g, '')}/`
      : `${homeOf(this)}versions/`;
    let made: CardDef | undefined;
    let code = '';
    let className = src?.className ?? '';
    const tries = 3;
    for (let attempt = 0; attempt < tries && !made; attempt++) {
      code = codeIn(answer);
      if (!src)
        className =
          code.match(/export class (\w+) extends CardDef\b/)?.[1] ?? '';
      let problem = '';
      if (!code)
        problem = `the answer had no code block (it began: “${answer.replace(/\s+/g, ' ').slice(0, 90)}”)`;
      else if (!className)
        problem = 'the file must export a class that extends CardDef';
      else if (src && !new RegExp(`export class ${className}\\b`).test(code))
        problem = `the file must still export class ${className}`;
      else if (/from\s+['"]\.{1,2}\//.test(code))
        problem = 'the file must not use relative imports';
      if (!problem) {
        const base = `${slug(String((source as any)?.cardTitle ?? className))}-v${n}-${stamp}`;
        const file = attempt ? `${base}-fix${attempt}` : base;
        await new WriteTextFileCommand(env.commandContext).execute({
          realm,
          path: `${folder}${file}.gts`,
          content: code,
          overwrite: true,
        } as any);
        // the example card: the current card's values on the new code, or
        // the values given (or none) for a brand-new kind
        let data: any;
        if (src) {
          data = JSON.parse(JSON.stringify(src.doc.data ?? {}));
          delete data.id;
          delete data.lid;
          for (const v of Object.values<any>(data.relationships ?? {})) {
            if (
              typeof v?.links?.self === 'string' &&
              v.links.self.startsWith('.')
            )
              v.links.self = new URL(v.links.self, src.id).href;
            if (v?.data) delete v.data;
          }
        } else {
          let attrs: Record<string, unknown> = {};
          try {
            attrs = valueSets(this.values)[0] ?? {};
          } catch {
            /* no example values */
          }
          data = { type: 'card', attributes: attrs };
        }
        data.meta = { adoptsFrom: { module: `../${file}`, name: className } };
        const path = `${folder}${className}/${file}.json`;
        await new WriteTextFileCommand(env.commandContext).execute({
          realm,
          path,
          content: JSON.stringify({ data }, null, 2),
          overwrite: true,
        } as any);
        env.say?.('Waiting for the new card to load…');
        const got = await loadCard(
          env as any,
          new URL(path.replace(/\.json$/, ''), realm).href,
        );
        if (got.card) made = got.card;
        else
          problem = `the new file doesn’t load: ${await whyNot(new URL(`${folder}${file}`, realm).href, got.error, code)}`;
      }
      if (!made) {
        this.error = problem.slice(0, 300);
        if (attempt === tries - 1) break;
        env.say?.(`${problem.slice(0, 140)}; asking for a fix.`);
        answer = await ask(
          env as any,
          model,
          system,
          [
            {
              type: 'text',
              text: `${prompt}\n\nYOUR LAST ANSWER FAILED: ${problem}\n\nYOUR LAST FILE:\n\`\`\`gts\n${code}\n\`\`\`\nFix it and return the whole file again in the same shape.`,
            },
          ],
          { maxTokens: 32000, meta },
        );
      }
    }
    if (!made) {
      // a version that never loads doesn't end the run: the last good one stays
      this.notes =
        `Version ${n} didn’t load after ${tries - 1} fixes, so ${this.versionText} stays. ${this.error}`.slice(
          0,
          300,
        );
      env.say?.(`Version ${n} didn’t load; keeping ${this.versionText}.`);
      if (!this.card) throw new Error(this.error || 'the new card didn’t load');
      return;
    }
    this.card = made;
    this.cards = [made] as any;
    this.count = 1;
    this.titles = titleOf(made);
    this.code = code;
    this.version = n;
    this.error = '';
    this.notes = (answer.match(/NOTES:\s*(.+)/)?.[1] ?? '')
      .trim()
      .slice(0, 300);
    this.by = modelLabel(meta.model ?? model);
    if (meta.model && !sameModel(meta.model, model))
      env.say?.(
        `${modelLabel(model)} didn’t answer, so ${modelLabel(meta.model)} stood in.`,
      );
  }

  static isolated = NewCardView;
  static embedded = NewCardView;
  static fitted = NewCardView;
}
