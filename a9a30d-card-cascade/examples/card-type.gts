// Card Type: names a kind of card once, for the rest of the board.
// Pick it from this workspace's types (or wire in an example card). Out come
// the type itself (into New Card or AI Card Generator) and its fields, written as a
// JSON schema (into an AI Action's "shape", so the AI answers with exactly
// those fields), plus their names one per line.
import {
  CardDef,
  Component,
  field,
  contains,
  linksTo,
  realmURL,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import TextAreaField from '@cardstack/base/text-area';
import { on } from '@ember/modifier';
import { tracked } from '@glimmer/tracking';
import ShapesIcon from '@cardstack/boxel-icons/shapes';
import { listTypes, type TypeOption } from './search';
import { attributesSchema, parseType, refOf, typeText } from './card-shapes';

type Env = { commandContext: any; store: any; say?: (t: string) => void };

class CardTypeView extends Component<typeof CardType> {
  @tracked types: TypeOption[] = [];
  @tracked problem = '';
  @tracked busy = false;

  get picked() {
    return this.args.model.typeRef?.name ?? '';
  }
  get names() {
    return (this.args.model.fieldNames ?? '').split('\n').filter(Boolean);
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
  pick = async (ev: Event) => {
    const v = (ev.target as HTMLSelectElement).value;
    if (!v) return;
    this.args.model.type = v;
    this.busy = true;
    this.problem = '';
    try {
      await this.args.model.cascadeRun!({
        commandContext: (this.args.context as any)?.commandContext,
        store: null,
      });
    } catch (e: any) {
      this.problem = e?.message ?? String(e);
    } finally {
      this.busy = false;
    }
  };

  <template>
    <article class='ct' data-card-type>
      <header><span class='mark'>▣</span><strong>Card Type</strong><span
          class='what'
        >{{this.picked}}</span></header>
      {{#if this.types.length}}
        <select aria-label='Card type' data-ct-type {{on 'change' this.pick}}>
          <option value=''>Card type…</option>
          {{#each this.types as |t|}}
            <option
              value={{this.key t}}
              selected={{this.isPicked t}}
            >{{t.label}} ({{t.count}})</option>
          {{/each}}
        </select>
      {{else}}
        <button
          type='button'
          class='plain'
          data-ct-load
          {{on 'click' this.loadTypes}}
        >{{if this.picked 'Change card type…' 'Choose a card type…'}}</button>
      {{/if}}
      <section class='out' aria-live='polite'>
        {{#if this.problem}}
          <p class='problem'>{{this.problem}}</p>
        {{else if this.busy}}
          <p class='wait'>Reading its fields…</p>
        {{else if this.names.length}}
          <p class='label'>Its fields</p>
          <ul>{{#each this.names as |n|}}<li>{{n}}</li>{{/each}}</ul>
        {{else}}
          <p class='wait'>Pick a type to see its fields.</p>
        {{/if}}
      </section>
    </article>
    <style scoped>
      .ct {
        height: 100%;
        box-sizing: border-box;
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 12px;
        background: var(--cc-surface, #16181d);
        color: #e5f2ea;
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
        color: #86efac;
      }
      .what {
        color: #9dbfa9;
        font-size: 12px;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      select,
      .plain {
        box-sizing: border-box;
        width: 100%;
        background: var(--cc-well, #0d0f12);
        color: #e5f2ea;
        border: 1px solid #27412f;
        border-radius: 6px;
        padding: 5px 8px;
        font: inherit;
      }
      .plain {
        text-align: left;
        color: #9dbfa9;
        cursor: pointer;
      }
      select:focus-visible,
      .plain:focus-visible {
        outline: 2px solid #86efac;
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
      .label {
        margin: 0 0 4px;
        color: #7c9d87;
        font-size: 11px;
        text-transform: uppercase;
        letter-spacing: 0.05em;
      }
      ul {
        margin: 0;
        padding-left: 16px;
        font-family: ui-monospace, monospace;
        font-size: 12px;
      }
      .wait {
        margin: 0;
        color: #7c9d87;
      }
      .problem {
        margin: 0;
        color: #fca5a5;
      }
    </style>
  </template>
}

export class CardType extends CardDef {
  static displayName = 'Card Type';
  static icon = ShapesIcon;
  static cascadeKind = 'in';
  // what a copy without results keeps (its settings); the rest is what a run made
  static cascadeInputs = ['type', 'example'];
  static cascadeLabels = {
    type: 'the type',
    example: 'a card of that type',
    fields: 'its fields (JSON schema, for an AI Action’s shape)',
    fieldNames: 'its field names, one per line',
  };

  @field type = contains(StringField);
  @field example = linksTo(CardDef);
  @field fields = contains(TextAreaField);
  @field fieldNames = contains(TextAreaField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: CardType) {
      const r = this.typeRef;
      return r ? `${r.name} (type)` : 'Card Type';
    },
  });

  get typeRef() {
    return refOf(this.example) ?? parseType(this.type);
  }

  cascadeSummary() {
    const n = (this.fieldNames ?? '').split('\n').filter(Boolean).length;
    return n ? `${n} fields` : '';
  }

  async cascadeRun(env: Env) {
    const ref = this.typeRef;
    if (!ref)
      throw new Error('pick a card type (or wire in a card of that type)');
    if (!env.commandContext)
      throw new Error(
        'this view can’t read card types; open it in its workspace',
      );
    const schema = await attributesSchema(env.commandContext, ref);
    this.type = typeText(ref);
    this.fields = JSON.stringify(schema, null, 2);
    this.fieldNames = Object.keys(schema.properties ?? {}).join('\n');
  }

  static isolated = CardTypeView;
  static embedded = CardTypeView;
  static fitted = CardTypeView;
}
