import Component from '@glimmer/component';
import type { Format } from '@cardstack/base/card-api';
import type { TemplateOnlyComponent } from '@ember/component/template-only';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { operations } from '@cardstack/base/operations';
import { Button } from '@cardstack/pretui/components/button';
import { Field } from '@cardstack/pretui/components/field';
import { NumberInput } from '@cardstack/pretui/components/number-input';
import { SwatchChip } from '@cardstack/pretui/components/swatch-chip';
import { Skeleton } from '@cardstack/pretui/components/skeleton';
import {
  KeyValue,
  type KeyValueItem,
} from '@cardstack/pretui/components/key-value';
import WriteTextFileCommand from '@cardstack/boxel-host/commands/write-text-file';
import { Panel, Status, openCard } from './office-ui';
import { designPicture } from '../ada/sign-art';
import { pngOf } from './order-email';
import {
  estimatePrice,
  dollars,
  FILAMENT_PER_KG,
  MARKUP,
  PURGE_GRAMS_PER_EXTRA_COLOR,
  type SignPrice,
} from '../ada/pricing';
import { Textarea as TextArea } from '@cardstack/pretui/components/textarea';
import {
  readSuggestion,
  MAX_SUGGESTION_FACTOR,
  SHOPPER_REASON_MAX,
  type Suggestion,
} from './price-suggestion';
import { designPriceKey } from '../ada/design-prices';
import { APP_ROOT, appPath } from '../ada/realm-root';

// how many placeholder rows show while the list loads
const SKELETON_ROWS = [1, 2];

// Designs waiting for a price: a shopper pressed "Ask us to confirm the price"
// on a custom design (SignDesign.requestPrice). Staff press "Suggest with AI": the AI
// estimates the price, then a Stripe Price is made for that design revision,
// saved on the design (setPrice, staff only) and published as the copy the
// shop's checkout reads (DesignPrice/<lookup key>). "Create at this price"
// does the same at the amount staff typed, with no AI. Staff only: the calls
// run on the Stripe desk record, with the keys shared into this realm.

// Custom prices sell under the catalog's sign Product.
const SIGN_PRODUCT = { id: 'tct-sign', name: 'Tactile sign' };
const LIVE_MODE = 'Stripe answered in live mode, so nothing was saved.';
const MIN_CENTS = 100;
const MAX_CENTS = 100_000;
// how much of an answer that couldn't be used is shown to staff
const AI_ANSWER_SHOWN = 200;
const DESK_NOT_LOADED =
  'The Stripe desk isn’t loaded yet. Try again in a moment.';

type Call = (name: string, payload: Record<string, unknown>) => Promise<any>;

interface Signature {
  // hideEmpty: no section at all when nothing waits. bare: the form alone,
  // no section, for one design in a drawer. onPriced: told each design priced
  // or sent, with the line that says how.
  Args: {
    realm: string;
    context: any;
    desk?: any;
    only?: string;
    hideEmpty?: boolean;
    bare?: boolean;
    onPriced?: (
      id: string,
      text: string,
      saved: { key: string; id: string; cents: number },
    ) => void;
    viewCard?: (card: URL, format: Format) => void;
  };
}

const lines = (text?: string | null) =>
  (text ?? '')
    .split('\n')
    .map((l) => l.trim())
    .filter(Boolean);
// A Make your own round plate is a circle, so its size reads "8 in round", not "8 × 8 in".
export function sizeText(d: any) {
  let shape = '';
  try {
    shape =
      d.sku === 'make-your-own'
        ? (JSON.parse(d.paramValues || '{}') ?? {}).shape
        : '';
  } catch {
    // unreadable editor state: the plain width × height
  }
  return shape === 'round'
    ? `${d.widthIn} in round`
    : `${d.widthIn} × ${d.heightIn} in`;
}
// Priced at the revision it is at now, with the shop's copy (DesignPrice) missing: the shopper still waits.
export const priceUnsent = (d: any, published: Set<string>) =>
  Boolean(
    d.priceRevision === d.revision &&
    d.priceId &&
    !d.removedAt &&
    !published.has(designPriceKey(d.designId, d.revision)),
  );
// Waits for a price: asked at the revision it is at now and not priced at it,
// or priced with the shop's copy never sent. The Pricing section and the
// sidebar count both use this. `published` is null until the copies load.
export const waitsForPrice = (d: any, published: Set<string> | null) =>
  !d.removedAt &&
  ((published !== null && priceUnsent(d, published)) ||
    Boolean(
      d.priceRequestedRevision &&
      d.priceRequestedRevision === d.revision &&
      d.priceRevision !== d.revision,
    ));
const swatch = (c?: string | null) =>
  /^#[0-9a-f]{3,8}$/i.test(c ?? '') ? (c as string) : 'transparent';
// KeyValue yields plain KeyValueItems; a sign's facts also carry these
type Fact = KeyValueItem & {
  mono?: boolean;
  colors?: { role: string; hex: string; chip: string }[];
};
const asFact = (item: KeyValueItem) => item as Fact;

// Everything staff type and everything the AI says about a row is for one
// revision of the design at one formula price: a design saved again, or one
// whose formula price moved, starts clean.
// the role names ada-sign gives its three colour fields
const COLOR_ROLES = [
  ['Backing', 'backingColor'],
  ['Raised', 'raisedColor'],
  ['Inlay', 'inlayColor'],
] as const;
const rowKey = (d: any) => `${d.id}#${d.revision}#${formulaFor(d).priceCents}`;

// A sentence as the tail of another: no capital to start, no full stop to end.
const asClause = (text: string) => {
  let t = text.trim().replace(/[.!]+$/, '');
  return t ? t[0].toLowerCase() + t.slice(1) : '';
};

// The formula price beside the AI's, and why they differ, in plain words:
// "Formula price: $7. The AI suggests $9, because the logo adds a third color."
export function priceComparisonText(formulaCents: number, s: Suggestion) {
  let formula = `Formula price: ${dollars(formulaCents)}.`;
  if (s.cents === formulaCents) return `${formula} The AI suggests the same.`;
  let why = asClause(s.shopperReason || s.reason);
  return `${formula} The AI suggests ${dollars(s.cents)}${why ? `, because ${why}` : ', and gave no reason'}.`;
}
// what the AI added, each with its amount: "Adds: logo +$2, long text +$1."
const adjustmentsText = (s: Suggestion) =>
  s.adjustments.length
    ? `Adds: ${s.adjustments.map((a) => `${a.what} ${a.cents < 0 ? '−' : '+'}${dollars(Math.abs(a.cents))}`).join(', ')}.`
    : '';

export const formulaFor = (d: any) =>
  estimatePrice(d.widthIn || 1, d.heightIn || 1, d.logoSvg ? 3 : 2);

// The words the LLM reads: only the design, never the shopper. The formula
// price is the base; the model may only add named extra work on top.
function promptFor(d: any, f: SignPrice) {
  return [
    'You suggest prices for custom 3D-printed ADA tactile signs (PLA, raised letters and Braille) for one small shop.',
    `How the shop prices: filament grams for the plate at this size, plus ${PURGE_GRAMS_PER_EXTRA_COLOR} g purge per extra colour; filament costs $${FILAMENT_PER_KG} a kilogram; cost times ${MARKUP}, rounded up to the next dollar. Raised letters and Braille are standard and already in that price.`,
    `This design: ${d.widthIn} x ${d.heightIn} in, ${f.colors} colours, about ${f.grams} g, material $${f.materialCost.toFixed(2)}, so the formula price is ${f.priceCents} cents.`,
    `Colours: ${[d.backingColor, d.raisedColor, d.inlayColor].filter(Boolean).join(', ')}. Raised text: ${lines(d.tactileText).join(' / ') || 'none'}. Printed text: ${lines(d.visualText).join(' / ') || 'none'}. Symbol: ${d.pictogram || 'none'}. Logo: ${d.logoSvg ? 'yes' : 'no'}.`,
    `The formula price is the base, and a standard sign sells at exactly that. Add only for named extra work visible in this design (a logo, a third colour, an unusual shape, very long text), each a small step of a few dollars. Never go above ${MAX_SUGGESTION_FACTOR} times the formula price.`,
    `Answer at once with one line of JSON and nothing else, keys in this order: {"cents": <whole US cents>, "adjustments": [{"what": "<extra work>", "cents": <whole cents>}], "shopperReason": "<one plain sentence for the shopper naming the extra work, for example: The logo adds a third colour and extra print time.>", "reason": "<a few words for staff>"}. The adjustments add up to cents minus ${f.priceCents}. With nothing extra, answer exactly {"cents": ${f.priceCents}, "adjustments": [], "shopperReason": "", "reason": "Formula price."}.`,
  ].join('\n');
}

// Why there's no suggestion, from the operation's refusal code where there is one.
function failureText(e: any) {
  if (e?.code === 'credential-rejected')
    return 'Not priced: the AI service turned down the key. Ask the owner to check it, or press “Create at this price”.';
  if (e?.code === 'binding-not-approved')
    return 'Not priced: no AI key is approved for this workspace yet. Press “Create at this price”.';
  if (e?.unusable)
    return 'Not priced: the AI’s answer wasn’t usable. Press “Suggest with AI” again, or “Create at this price”.';
  return 'Not priced: the AI service didn’t answer. Press “Suggest with AI” again, or “Create at this price”.';
}

// The waiting designs as a list: in the Waiting for a price section, or bare
// (one design) in the Pricing page's drawer. All state lives on the queue.
const QueueList: TemplateOnlyComponent<{ Args: { q: any; bare?: boolean } }> =
  <template>
    {{#if @q.loading}}
      {{! the list's own shape while it loads, so nothing moves when it arrives }}
      <p class='visually-hidden' role='status'>Loading designs</p>
      <ul class='list' aria-hidden='true'>
        {{#each SKELETON_ROWS}}
          <li class='item'>
            <Skeleton @width='100%' @height='3rem' />
            <span class='what'><Skeleton @width='40%' @height='1rem' /><Skeleton
                @width='60%'
              /><Skeleton @width='30%' /></span>
            <span class='act'><Skeleton @width='8rem' @height='2rem' /></span>
          </li>
        {{/each}}
      </ul>
    {{else}}
      <ul class='list {{if @bare "bare"}}'>
        {{#each @q.rows key='id' as |r|}}
          {{#if r.done}}
            <li class='item done'>
              <a
                class='thumb'
                href={{r.id}}
                {{on 'click' (fn @q.open r.card)}}
                aria-label='Open {{r.title}}'
              ><img class='thumb-img' src={{r.img}} alt='' /></a>
              <div class='what'>
                <strong class='ell'>{{r.title}}</strong>
                <span class='mono muted ell'>{{r.sku}}</span>
                <span class='priced' role='status'><Status
                    @tone='ok'
                  >Priced</Status><span>{{r.done}}</span></span>
              </div>
            </li>
          {{else if r.unsent}}
            <li class='item' aria-busy={{if r.busy 'true'}}>
              <a
                class='thumb'
                href={{r.id}}
                {{on 'click' (fn @q.open r.card)}}
                aria-label='Open {{r.title}}'
              ><img class='thumb-img' src={{r.img}} alt='' /></a>
              <div class='what'>
                <strong class='ell'>{{r.title}}</strong>
                <span class='mono muted ell'>{{r.sku}}</span>
                <span class='priced'><Status @tone='warn'>Priced, not sent to
                    the shop</Status><span>{{r.unsent}}</span></span>
              </div>
              <div class='act'>
                <Button
                  @appearance='accent'
                  @size='sm'
                  @busy={{r.busy}}
                  @busyLabel='Sending'
                  {{on 'click' (fn @q.sendPrice r)}}
                >Send price to the shop</Button>
              </div>
              {{#if r.note}}<p class='note' role='status'>{{r.note}}</p>{{/if}}
            </li>
          {{else}}
            <li class='item' aria-busy={{if r.busy 'true'}}>
              <a
                class='thumb'
                href={{r.id}}
                {{on 'click' (fn @q.open r.card)}}
                aria-label='Open {{r.title}}'
              ><img class='thumb-img' src={{r.img}} alt='' /></a>
              <div class='what'>
                <strong class='ell title'>{{r.title}}</strong>
                <KeyValue
                  class='sign-facts'
                  @items={{r.facts}}
                  @labelStyle='eyebrow'
                >
                  <:value as |item|>
                    {{#let (asFact item) as |f|}}
                      {{#if f.colors}}
                        <span class='roles'>
                          {{#each f.colors as |c|}}
                            <span class='role' title={{c.hex}}><SwatchChip
                                @color={{c.chip}}
                                @shape='square'
                              /><span>{{c.role}}</span><span
                                class='visually-hidden'
                              >{{c.hex}}</span></span>
                          {{/each}}
                        </span>
                      {{else}}
                        <span class={{if f.mono 'mono'}}>{{f.value}}</span>
                      {{/if}}
                    {{/let}}
                  </:value>
                </KeyValue>
                {{#if r.logo}}<Status @tone='off'>{{r.logo}}</Status>{{/if}}
                <span class='suggest' role='status'>
                  {{#if r.suggestion}}
                    <span>{{r.suggestionText}}</span>
                    {{#if r.adjustmentsText}}<span
                        class='muted'
                      >{{r.adjustmentsText}}</span>{{/if}}
                    {{#if r.rangeText}}<span
                        class='muted'
                      >{{r.rangeText}}</span>{{/if}}
                  {{else if r.suggestionNote}}
                    <span class='muted'>{{r.suggestionNote}}</span>
                  {{/if}}
                </span>
              </div>
              <div class='act'>
                <Field @label='Price (USD)' @hint={{r.formulaHint}} as |id|>
                  <NumberInput
                    @controlId={{id}}
                    @value={{r.dollarsValue}}
                    @min={{1}}
                    @max={{1000}}
                    @step={{1}}
                    @onInput={{fn @q.editAmount r.key}}
                  />
                </Field>
                {{#if r.differs}}
                  <Field
                    @label='Why this price (the shopper reads it)'
                    @hint='One or two short sentences, up to 160 characters.'
                    @error={{r.reasonError}}
                    as |id|
                  >
                    <TextArea
                      @controlId={{id}}
                      @value={{r.reason}}
                      @required={{true}}
                      @placeholder='The logo adds a third colour and extra print time.'
                      @onInput={{fn @q.setReason r.key}}
                    />
                  </Field>
                {{/if}}
                <span class='buttons'>
                  <Button
                    @appearance={{if r.typed 'outlined' 'accent'}}
                    @size='sm'
                    @busy={{r.pricing}}
                    {{on 'click' (fn @q.priceIt r)}}
                  >Suggest with AI</Button>
                  <Button
                    @appearance={{if r.typed 'accent' 'outlined'}}
                    @size='sm'
                    @busy={{r.busy}}
                    aria-disabled={{if r.needsReason 'true'}}
                    aria-describedby={{if r.needsReason r.blockedId}}
                    {{on 'click' (fn @q.createPrice r)}}
                  >{{r.createLabel}}</Button>
                </span>
                {{#if r.blockedText}}<span
                    class='muted blocked'
                    id={{r.blockedId}}
                  >{{r.blockedText}}</span>{{/if}}
              </div>
              {{#if r.note}}<p class='note' role='status'>{{r.note}}</p>{{/if}}
            </li>
          {{/if}}
        {{else}}
          <li class='row one muted'>No designs waiting. A shopper’s “Ask us to
            confirm the price” shows up here.</li>
        {{/each}}
      </ul>
    {{/if}}
    <style scoped>
      .list {
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .item {
        display: grid;
        grid-template-columns: 4.5rem minmax(0, 1fr) auto;
        gap: var(--boxel-sp-sm);
        align-items: start;
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
        border-top: 1px solid var(--border);
      }
      .thumb {
        display: block;
        border-radius: var(--boxel-border-radius-sm);
        background: var(--muted);
      }
      .thumb-img {
        display: block;
        width: 100%;
        height: auto;
      }
      .what {
        display: grid;
        gap: var(--boxel-sp-5xs);
        min-width: 0;
        font-size: var(--boxel-font-size-sm);
      }
      .suggest {
        display: grid;
        gap: var(--boxel-sp-5xs);
        justify-items: start;
      }
      .act {
        display: grid;
        gap: var(--boxel-sp-xs);
        justify-items: end;
        width: 16rem;
      }
      .blocked {
        text-align: end;
      }
      .buttons {
        display: flex;
        flex-wrap: wrap;
        justify-content: flex-end;
        gap: var(--boxel-sp-xs);
      }
      .note {
        grid-column: 2 / -1;
        font-size: var(--boxel-font-size-sm);
      }
      /* the empty message is the list's only row, so no rule above it */
      .row.one {
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
      }
      .done {
        align-items: center;
      }
      .priced {
        display: flex;
        flex-wrap: wrap;
        align-items: baseline;
        gap: var(--boxel-sp-4xs) var(--boxel-sp-xs);
      }
      .visually-hidden {
        position: absolute;
        width: 1px;
        height: 1px;
        overflow: hidden;
        clip-path: inset(50%);
        white-space: nowrap;
      }
      .mono {
        overflow-wrap: anywhere;
        font-family: var(--font-mono);
        font-size: var(--boxel-font-size-xs);
        font-variant-numeric: tabular-nums;
      }
      .muted {
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-xs);
      }
      .ell {
        min-width: 0;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      /* one design in a drawer: picture beside its facts, the price form under both */
      /* the picture gives way on a phone-width drawer so the facts keep room for a long SKU */
      .bare .item {
        grid-template-columns: min(8rem, 28%) minmax(0, 1fr);
        align-items: start;
        padding-inline: 0;
        border-top: 0;
      }
      .bare .thumb {
        max-width: 8rem;
      }
      /* the accordion header above already names the sign; the facts under the picture stay small and quiet */
      .bare .title {
        display: none;
      }
      .bare .what {
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      /* KeyValue has no density knob; it reads these two spacing tokens for its row and column gaps, so they are re-bound here for a denser grid */
      .sign-facts {
        --boxel-sp-2xs: var(--boxel-sp-4xs);
        --boxel-sp-lg: var(--boxel-sp-sm);
      }
      .roles {
        display: inline-flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
      .role {
        display: inline-flex;
        align-items: center;
        gap: var(--boxel-sp-4xs);
      }
      .bare .act {
        grid-column: 1 / -1;
        justify-items: stretch;
        width: auto;
      }
      .bare .buttons {
        justify-content: flex-start;
      }
      .bare .blocked {
        text-align: start;
      }
      .bare .note {
        grid-column: 1 / -1;
      }
      @container (width < 40rem) {
        .item {
          grid-template-columns: 3.5rem minmax(0, 1fr);
        }
        .act {
          grid-column: 1 / -1;
          justify-items: start;
          width: auto;
        }
        .blocked {
          text-align: start;
        }
      }
    </style>
  </template>;

export class PriceQueue extends Component<Signature> {
  @tracked amounts: Record<string, number | null> = {};
  @tracked suggestions: Record<string, Suggestion | string> = {};
  @tracked notes: Record<string, string> = {};
  // the reason the shopper reads when the price isn't the formula price
  @tracked reasons: Record<string, string> = {};
  // rows where staff pressed "Create at this price" without a reason it needs
  @tracked tried: Record<string, boolean> = {};
  // rows whose amount staff changed by hand; an untouched field is never "typed"
  @tracked edited: Record<string, boolean> = {};
  @tracked busy = '';
  // designs priced on this page, by id, with what was priced: their rows stay
  // where they were, folded to the result, instead of leaving the list at once
  @tracked priced: Record<string, string> = {};

  designSearch = this.args.context?.getCards?.(
    this,
    () => ({
      filter: {
        type: { module: `${APP_ROOT}office/sign-design`, name: 'SignDesign' },
      },
    }),
    () => [this.args.realm],
    { isLive: true },
  );

  // The copies the shop reads. A price saved on a design whose copy is
  // missing (the publish step failed, or setPrice ran on its own) stays on
  // this list until it is sent, since the shopper keeps waiting until then.
  // shortcut: reads every DesignPrice like designSearch reads every design; narrow to the priced designs' keys if the list grows past the search's page
  priceSearch = this.args.context?.getCards?.(
    this,
    () => ({
      filter: {
        type: { module: `${APP_ROOT}office/design-price`, name: 'DesignPrice' },
      },
    }),
    () => [this.args.realm],
    { isLive: true },
  );
  // null until the copies have loaded, so nothing shows as unsent too early
  get publishedKeys(): Set<string> | null {
    let s = this.priceSearch;
    if (!s || (s.isLoading && !(s.instances ?? []).length)) return null;
    return new Set(
      ((s.instances ?? []) as any[]).map((p) => String(p.lookupKey)),
    );
  }
  private unsent(d: any) {
    let keys = this.publishedKeys;
    return Boolean(keys && priceUnsent(d, keys));
  }

  // a page without the desk to hand (one design's own page) finds it itself
  deskSearch = this.args.desk
    ? undefined
    : this.args.context?.getCards?.(
        this,
        () => ({
          filter: {
            type: {
              module: `${APP_ROOT}office/stripe-desk`,
              name: 'StripeDesk',
            },
          },
        }),
        () => [this.args.realm],
        { isLive: true },
      );
  get stripeDesk() {
    return this.args.desk ?? ((this.deskSearch?.instances ?? []) as any[])[0];
  }

  // the rows still waiting, not the ones priced on this page
  get waiting() {
    return this.rows.filter((r) => !r.done).length;
  }

  get shown() {
    return !(this.args.hideEmpty && !this.loading && this.rows.length === 0);
  }

  get loading() {
    let s = this.designSearch;
    return !s || (s.isLoading && !(s.instances ?? []).length);
  }

  // Asked for the revision the design is at now, and not priced at it yet;
  // or priced at it with the shop's copy never sent.
  get rows() {
    let list = ((this.designSearch?.instances ?? []) as any[]).filter(
      (d) =>
        (!this.args.only || String(d.id) === this.args.only) &&
        (this.priced[String(d.id)] || waitsForPrice(d, this.publishedKeys)),
    );
    return list
      .sort((a, b) =>
        String(a.priceRequestedAt ?? '').localeCompare(
          String(b.priceRequestedAt ?? ''),
        ),
      )
      .map((d) => {
        let id = String(d.id);
        let key = rowKey(d);
        let formula = formulaFor(d).priceCents;
        let s = this.suggestions[key];
        let suggestion = typeof s === 'object' ? s : null;
        let cents =
          this.amounts[key] !== undefined
            ? Math.round((this.amounts[key] ?? 0) * 100)
            : formula;
        let reason = this.reasons[key] ?? '';
        let differs = cents !== formula;
        let needsReason = differs && !reason.trim();
        return {
          card: d,
          id,
          key,
          done: this.priced[id] ?? '',
          unsent:
            !this.priced[id] && this.unsent(d)
              ? `${dollars(d.priceCents)} saved for this revision. The shopper still sees “Waiting for our price”.`
              : '',
          img: designPicture(d),
          title: d.title || 'Custom sign',
          sku: `${d.designSku ?? d.designId} · revision ${d.revision}`,
          facts: [
            {
              key: 'SKU',
              value: String(d.designSku ?? d.designId ?? ''),
              mono: true,
            },
            { key: 'Revision', value: String(d.revision ?? '') },
            {
              key: 'Wording',
              value:
                [...lines(d.tactileText), ...lines(d.visualText)].join(' / ') ||
                'No words',
            },
            { key: 'Size', value: sizeText(d) },
            // one swatch per role; the hex is only its title and spoken name, two white roles would print the same code twice
            {
              key: 'Colours',
              value: '',
              colors: COLOR_ROLES.filter(([, field]) => d[field]).map(
                ([role, field]) => ({
                  role,
                  hex: d[field],
                  chip: swatch(d[field]),
                }),
              ),
            },
          ],
          logo: d.logoSvg ? 'With logo' : '',
          // the formula is the input's hint, so the drawer never prints the same amount twice
          formulaHint: `Formula ${dollars(formula)}`,
          suggestion,
          suggestionText: suggestion
            ? priceComparisonText(formula, suggestion)
            : '',
          adjustmentsText: suggestion ? adjustmentsText(suggestion) : '',
          rangeText: suggestion?.outOfRange
            ? `The AI answered ${dollars(suggestion.askedCents)}, outside the allowed range of ${dollars(formula)} to ${dollars(formula * MAX_SUGGESTION_FACTOR)}, so this shows ${dollars(suggestion.cents)}.`
            : '',
          suggestionNote: typeof s === 'string' ? s : '',
          dollarsValue: cents / 100,
          cents,
          note: this.notes[key] ?? '',
          differs,
          // staff changed the amount themselves, to something neither the formula nor the AI gives
          typed:
            Boolean(this.edited[key]) && differs && cents !== suggestion?.cents,
          reason,
          needsReason,
          reasonError:
            needsReason && this.tried[key]
              ? `Write why the price isn’t the formula ${dollars(formula)}. The shopper reads this.`
              : '',
          blockedText: needsReason
            ? `Add the reason for the shopper first: ${dollars(cents)} isn’t the formula price.`
            : '',
          createLabel: 'Create at this price',
          blockedId: `blocked-${id}`,
          busy: this.busy === id,
          pricing: this.busy === `it:${id}`,
        };
      });
  }

  private get call(): Call {
    return async (name, payload) => {
      let bucket = operations(this.stripeDesk) as unknown as Record<
        string,
        (p: Record<string, unknown>) => Promise<any>
      >;
      let answer = await bucket[name](payload);
      return answer?.callApi ?? answer;
    };
  }

  // drops what was typed and suggested for one row
  private forget(key: string) {
    let without = (all: Record<string, any>) =>
      Object.fromEntries(Object.entries(all).filter(([k]) => k !== key));
    this.amounts = without(this.amounts);
    this.reasons = without(this.reasons);
    this.notes = without(this.notes);
    this.tried = without(this.tried);
    this.edited = without(this.edited);
    this.suggestions = without(this.suggestions);
  }
  private note(id: string, text: string) {
    this.notes = { ...this.notes, [id]: text };
  }

  // the amount staff type in the field
  editAmount = (key: string, value: number | null) => {
    this.edited = { ...this.edited, [key]: true };
    this.setAmount(key, value);
  };
  setAmount = (id: string, value: number | null) => {
    this.amounts = { ...this.amounts, [id]: value };
  };

  open = (card: any, event: MouseEvent) =>
    openCard(this.args.viewCard, card.id, event);

  // The AI's price and reasons for one design, kept on the row. null when
  // there is none; the row then says why. Until the key is approved the call
  // is refused.
  private async ask(row: {
    id: string;
    card: any;
  }): Promise<Suggestion | null> {
    try {
      let formula = formulaFor(row.card);
      let response = await this.call('estimateSignPrice', {
        prompt: promptFor(row.card, formula),
      });
      if (response?.status === 401 || response?.status === 403)
        throw { code: 'credential-rejected' };
      if (response?.status !== 200) throw new Error();
      let suggestion = readSuggestion(
        String(response.body?.choices?.[0]?.message?.content ?? ''),
        formula.priceCents,
      );
      if (!suggestion)
        throw {
          unusable: true,
          raw: String(response.body?.choices?.[0]?.message?.content ?? ''),
        };
      this.suggestions = {
        ...this.suggestions,
        [rowKey(row.card)]: suggestion,
      };
      return suggestion;
    } catch (e: any) {
      // what the AI did say stays on the row, so staff can decide from it
      let said = String(e?.raw ?? '')
        .replace(/\s+/g, ' ')
        .trim()
        .slice(0, AI_ANSWER_SHOWN);
      this.suggestions = {
        ...this.suggestions,
        [rowKey(row.card)]:
          `${failureText(e)}${said ? ` The AI answered: “${said}”` : ''}`,
      };
      return null;
    }
  }

  setReason = (id: string, value: string) => {
    this.reasons = {
      ...this.reasons,
      [id]: value.slice(0, SHOPPER_REASON_MAX),
    };
  };

  // One press: the AI's estimate, then the Stripe Price at that amount. An
  // estimate already on the row is used again, so a second press never pays
  // for a second answer. It stops, and creates nothing, when there is no
  // usable answer, when the answer was outside the allowed range, or when the
  // price isn't the formula price and the AI gave the shopper no reason;
  // staff then decide with "Create at this price".
  priceIt = async (row: {
    id: string;
    key: string;
    card: any;
    cents: number;
    typed: boolean;
  }) => {
    if (this.busy) return;
    if (!this.stripeDesk) return this.note(row.key, DESK_NOT_LOADED);
    // an amount staff typed is theirs to use: the AI's must not replace it unseen
    if (row.typed) {
      let formula = dollars(formulaFor(row.card).priceCents);
      return this.note(
        row.key,
        `Not priced: you typed ${dollars(row.cents)}. Press “Create at this price” to use it, or set the price back to ${formula} and press “Suggest with AI” for the AI’s estimate.`,
      );
    }
    this.busy = `it:${row.id}`;
    this.note(row.key, '');
    try {
      let known = this.suggestions[rowKey(row.card)];
      let s = typeof known === 'object' ? known : await this.ask(row);
      if (!s) return;
      let differs = s.cents !== formulaFor(row.card).priceCents;
      // the fields show what the AI answered, whether or not it is created
      this.setAmount(row.key, s.cents / 100);
      if (s.shopperReason) this.setReason(row.key, s.shopperReason);
      if (s.outOfRange)
        return this.note(
          row.key,
          'Not priced: the AI’s answer was outside the allowed range. Check the amount, then press “Create at this price”.',
        );
      if (differs && !s.shopperReason)
        return this.note(
          row.key,
          'Not priced: the AI gave no reason for the shopper. Write one, then press “Create at this price”.',
        );
      await this.create(
        row.card,
        row.key,
        s.cents,
        differs ? s.shopperReason : '',
        'the AI’s estimate',
        `${priceComparisonText(formulaFor(row.card).priceCents, s)} ${adjustmentsText(s)}`.trim(),
      );
    } finally {
      this.busy = '';
    }
  };

  // The manual path: the amount and reason staff typed, with no AI.
  createPrice = async (row: {
    id: string;
    key: string;
    card: any;
    cents: number;
    differs: boolean;
    reason: string;
    needsReason: boolean;
  }) => {
    if (this.busy) return;
    if (row.needsReason) {
      this.tried = { ...this.tried, [row.key]: true };
      return;
    }
    if (!this.stripeDesk) return this.note(row.key, DESK_NOT_LOADED);
    this.busy = row.id;
    this.note(row.key, '');
    try {
      await this.create(
        row.card,
        row.key,
        row.cents,
        row.differs ? row.reason : '',
        row.differs ? 'the amount you typed' : 'the formula price',
      );
    } finally {
      this.busy = '';
    }
  };

  // One Stripe Price per design revision: a revision that already has one
  // answers with it and creates nothing. A failure is written on the row.
  private async create(
    d: any,
    rowId: string,
    cents: number,
    reason: string,
    source: string,
    why = '',
  ) {
    if (!(cents >= MIN_CENTS && cents <= MAX_CENTS))
      return this.note(
        rowId,
        `Enter an amount from ${dollars(MIN_CENTS)} to ${dollars(MAX_CENTS)}.`,
      );
    let key = designPriceKey(d.designId, d.revision);
    try {
      let saved =
        d.priceRevision === d.revision && d.priceId
          ? { id: d.priceId, cents: d.priceCents, reason: d.priceReason ?? '' }
          : null;
      if (saved) source = 'the price already saved for this revision';
      if (!saved) {
        let product = await this.call('createProduct', SIGN_PRODUCT);
        if (
          product?.status !== 200 &&
          product?.body?.error?.code !== 'resource_already_exists'
        ) {
          throw new Error(
            product?.body?.error?.message ??
              `Stripe answered ${product?.status}`,
          );
        }
        let price = await this.call('createPrice', {
          lookupKey: key,
          unitAmount: String(cents),
          product: SIGN_PRODUCT.id,
          nickname: `${d.title ?? 'Custom sign'}, ${sizeText(d)}, revision ${d.revision}`,
        });
        if (price?.status !== 200)
          throw new Error(
            price?.body?.error?.message ?? `Stripe answered ${price?.status}`,
          );
        if (price.body.livemode !== false) throw new Error(LIVE_MODE);
        let id = String(price.body.id ?? '');
        if (!id.startsWith('price_') || id.includes('[REDACTED]'))
          throw new Error(
            'Stripe’s Price id came back masked, so nothing was saved.',
          );
        saved = {
          id,
          cents: Number(price.body.unit_amount),
          reason: reason.trim().slice(0, SHOPPER_REASON_MAX),
        };
        let fields = {
          revision: d.revision,
          priceId: saved.id,
          priceCents: saved.cents,
          priceReason: saved.reason,
          pricedAt: new Date().toISOString(),
        };
        await operations(d).setPrice(fields);
      }
      await this.publish(d, key, saved);
      // the row leaves the list once priced, so the line that stays says why the price is what it is
      let formula = formulaFor(d).priceCents;
      // priced: nothing typed or suggested for this revision is needed again
      this.forget(rowId);
      let mail = await this.emailReady(d);
      this.done(
        d,
        `${dollars(saved.cents)}, ${source}. ${why || `Formula price: ${dollars(formula)}.`} The shopper sees it on their design now. ${mail}`,
        { key, id: saved.id, cents: saved.cents },
      );
    } catch (e: any) {
      this.note(rowId, `Not priced: ${String(e?.detail ?? e?.message ?? e)}`);
    }
  }

  // Sends the shop the price already saved on the design: no new Stripe Price.
  sendPrice = async (row: { id: string; key: string; card: any }) => {
    if (this.busy) return;
    let d = row.card;
    this.busy = row.id;
    this.note(row.key, '');
    try {
      await this.publish(d, designPriceKey(d.designId, d.revision), {
        id: d.priceId,
        cents: d.priceCents,
        reason: d.priceReason ?? '',
      });
      let mail = await this.emailReady(d);
      this.done(
        d,
        `${dollars(d.priceCents)}, the price already saved for this revision. The shopper sees it on their design now. ${mail}`,
        {
          key: designPriceKey(d.designId, d.revision),
          id: d.priceId,
          cents: d.priceCents,
        },
      );
    } catch (e: any) {
      this.note(row.key, `Not sent: ${String(e?.detail ?? e?.message ?? e)}`);
    } finally {
      this.busy = '';
    }
  };

  // "Your price is ready" to the email the shopper gave (SignDesign.emailPriceReady,
  // staff only), once the shop's copy is out. Answers the line staff read; a
  // failed email never undoes the price.
  private async emailReady(d: any): Promise<string> {
    if (!d.contactEmail) return 'The shopper gave no email, so none was sent.';
    try {
      // the picture of the design as it is now; without one the email goes without it
      let picturePng = await pngOf(designPicture(d)).catch(() => '');
      if (picturePng)
        await (operations(d) as any)
          .setPicture({ designToken: d.designToken, picturePng })
          .catch(() => undefined);
      let answer: any = await (operations(d) as any).emailPriceReady({});
      let status = Number((answer?.callApi ?? answer)?.status);
      if (status >= 200 && status < 300) return `We emailed ${d.contactEmail}.`;
      return `The email to ${d.contactEmail} didn’t go (Resend answered ${status || 'nothing'}).`;
    } catch (e: any) {
      return `The email to ${d.contactEmail} didn’t go: ${String(e?.detail ?? e?.message ?? e)}`;
    }
  }

  private done(
    d: any,
    text: string,
    saved: { key: string; id: string; cents: number },
  ) {
    this.priced = { ...this.priced, [String(d.id)]: text };
    this.args.onPriced?.(String(d.id), text, saved);
  }

  // The public copy the shop's checkout reads; written again on a retry.
  private async publish(
    d: any,
    key: string,
    saved: { id: string; cents: number; reason: string },
  ) {
    let commandContext = this.args.context?.commandContext;
    if (!commandContext)
      throw new Error(
        'the shop can’t see the price from here. Open this page in the workspace and press again.',
      );
    let doc = {
      data: {
        type: 'card',
        attributes: {
          lookupKey: key,
          designId: d.designId,
          revision: d.revision,
          priceId: saved.id,
          amountCents: saved.cents,
          reason: saved.reason,
          pricedAt: new Date().toISOString(),
        },
        meta: {
          adoptsFrom: { module: '../office/design-price', name: 'DesignPrice' },
        },
      },
    };
    await new WriteTextFileCommand(commandContext).execute({
      realm: this.args.realm,
      path: `${appPath(this.args.realm)}DesignPrice/${key}.json`,
      content: JSON.stringify(doc, null, 2),
      overwrite: true,
    } as any);
  }

  <template>
    {{#if @bare}}
      <QueueList @q={{this}} @bare={{true}} />
    {{else if this.shown}}
      <Panel
        @title='Waiting for a price'
        @meta='{{this.waiting}} · mounting is priced at checkout'
      >
        <QueueList @q={{this}} />
      </Panel>
    {{/if}}
  </template>
}
