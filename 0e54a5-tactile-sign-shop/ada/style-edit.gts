import { Component } from '@cardstack/base/card-api';
import type { TemplateOnlyComponent } from '@ember/component/template-only';
import { tracked } from '@glimmer/tracking';
import { registerDestructor } from '@ember/destroyable';
import { fn } from '@ember/helper';
import { on } from '@ember/modifier';
import { Field } from '@cardstack/pretui/components/field';
import { Input as TextInput } from '@cardstack/pretui/components/input';
import { Textarea as TextArea } from '@cardstack/pretui/components/textarea';
import { NumberInput } from '@cardstack/pretui/components/number-input';
import { Select } from '@cardstack/pretui/components/select';
import { Button } from '@cardstack/pretui/components/button';
import { Callout } from '@cardstack/pretui/components/callout';
import { Chip } from '@cardstack/pretui/components/chip';
import { Accordion } from '@cardstack/pretui/components/accordion';
import { eq } from '@cardstack/boxel-ui/helpers';
import { realmURL } from '@cardstack/runtime-common';
import { STRIPE_PRICES } from './stripe-prices';
import { estimatePrice, dollars } from './pricing';
import {
  variantSku,
  catalogFromCards,
  setSizeHidden,
  SIGN_DEFAULTS,
  VALUE_KEYS,
  PRESELECT_KEY,
  type SignGroup,
} from './templates';
import { signSvg, styleArt, svgUri } from './sign-art';
import { SUBMISSIONS_REALM } from './cart';
import { LIVE_REALM } from './routes';
import { SignSize, revisionOf } from '../ada-sign';

const PRICING_URL = `${SUBMISSIONS_REALM}office/StripeDesk/main`;
const GROUPS: SignGroup[] = [
  'Rooms',
  'Restrooms',
  'Exits & stairs',
  'Offices',
  'Notices',
];
const GROUP_OPTIONS = GROUPS.map((g) => ({ value: g, label: g }));
// the shop sells signs from 2 to 24 inches a side
const MIN_IN = 2;
const MAX_IN = 24;

// One size of the style: its picture, size (editable until it has a Stripe Price), SKU, price, state and shop toggle.
const SizeRow: TemplateOnlyComponent<{
  Args: { r: any; ed: StyleEdit };
}> = <template>
  <li class='size' data-locked={{if @r.locked 'true'}}>
    <span class='thumb'>{{#if @r.img}}<img
          src={{@r.img}}
          alt=''
        />{{/if}}</span>
    {{#if @r.locked}}
      <span class='dims'>{{@r.w}} × {{@r.h}} in</span>
    {{else}}
      <span class='dims edit'>
        <NumberInput
          class='dim'
          @value={{@r.w}}
          @min={{MIN_IN}}
          @max={{MAX_IN}}
          @onInput={{fn @ed.setSize @r.i 'widthIn'}}
          aria-label='Width in inches'
        />
        <span aria-hidden='true'>×</span>
        <NumberInput
          class='dim'
          @value={{@r.h}}
          @min={{MIN_IN}}
          @max={{MAX_IN}}
          @onInput={{fn @ed.setSize @r.i 'heightIn'}}
          aria-label='Height in inches'
        />
        <span>in</span>
      </span>
    {{/if}}
    <span class='mono sku'>{{@r.sku}}</span>
    <span class='mono price'>{{@r.price}}</span>
    <Chip
      @tone={{@r.tone}}
      @appearance='soft'
      @dot={{false}}
    >{{@r.status}}</Chip>
    <span class='act'>
      {{#if @r.locked}}
        <Button
          @size='sm'
          @appearance='outlined'
          aria-label='{{if @r.retired "Show" "Hide"}} {{@r.sku}} {{if
            @r.retired
            "in"
            "from"
          }} the shop'
          {{on 'click' (fn @ed.toggleHidden @r)}}
        >{{if @r.retired 'Show in shop' 'Hide from shop'}}</Button>
      {{else}}
        <Button
          @size='sm'
          @appearance='outlined'
          aria-label='Remove {{@r.w}} × {{@r.h}} in'
          {{on 'click' (fn @ed.removeSize @r.i)}}
        >Remove</Button>
      {{/if}}
    </span>
  </li>
  <style scoped>
    .size {
      display: grid;
      grid-template-columns:
        2.75rem minmax(9rem, auto) minmax(7rem, 1fr)
        minmax(4rem, auto) auto auto;
      align-items: center;
      gap: var(--boxel-sp-xs);
      padding: var(--boxel-sp-4xs) var(--boxel-sp-xs);
      border-radius: var(--boxel-border-radius-sm);
      box-shadow: 0 0 0 1px var(--border);
    }
    .size[data-locked] {
      background: var(--muted);
    }
    @container (width < 36rem) {
      .size {
        grid-template-columns: 2.75rem minmax(0, 1fr) auto;
      }
    }
    .thumb {
      display: grid;
      place-items: center;
      inline-size: 2.75rem;
      block-size: 2.75rem;
      border-radius: var(--boxel-border-radius-sm);
      background: var(--muted);
    }
    .thumb img {
      max-inline-size: 2.25rem;
      max-block-size: 2.25rem;
    }
    .mono {
      font-family: var(--font-mono);
      font-size: var(--boxel-font-size-xs);
      overflow-wrap: anywhere;
    }
    .dims {
      font-weight: 600;
      white-space: nowrap;
    }
    .dims.edit {
      display: inline-flex;
      align-items: center;
      gap: var(--boxel-sp-4xs);
      font-weight: 400;
    }
    .dim {
      inline-size: 5.5rem;
    }
    .price {
      color: var(--muted-foreground);
      white-space: nowrap;
    }
    .act {
      justify-self: end;
    }
  </style>
</template>;

// A catalog style's edit view. Each size is one SKU and one Stripe Price; a
// size that has its Price is locked (its width and height are the SKU), and
// it can only be hidden from the shop; its Price stays for past orders and
// open carts. The look (program, sliders, colours, logo) is edited in the
// designer, where saving adds a style revision and never touches a price.
// Opened from the Stripe desk for one SKU, it shows that size and folds the others away.
export class StyleEdit extends Component<any> {
  constructor(owner: any, args: any) {
    super(owner, args);
    try {
      // shortcut: the desk hands the SKU over in sessionStorage, as viewCard takes no query; replace if the stack gains one.
      let sku = globalThis.sessionStorage?.getItem(PRESELECT_KEY);
      if (sku && this.rows.some((r) => r.sku === sku)) {
        this.focusSku = sku;
        globalThis.sessionStorage?.removeItem(PRESELECT_KEY);
      }
    } catch {
      // no storage: every size shows
    }
    this.loadLive();
    // the shop is published from Pricing, so look again while a change waits for it
    let timer = setInterval(
      () => this.waiting.length && this.loadLive(),
      15000,
    );
    registerDestructor(this, () => clearInterval(timer));
  }

  // the AdaSign being edited, read and written by field name
  get model(): any {
    return this.args.model;
  }

  // what the published shop has for this style: each SKU it lists and whether it's hidden; null until read
  @tracked live: { retired: boolean; sizes: Map<string, boolean> } | null =
    null;
  loadLive = async () => {
    let id = String(this.model.id ?? '')
      .split('/')
      .pop();
    if (!id) return;
    try {
      let r = await fetch(`${LIVE_REALM}AdaSign/${id}`, {
        headers: { Accept: 'application/vnd.card+json' },
        cache: 'no-store',
      });
      if (!r.ok) return;
      let a = (await r.json()).data.attributes;
      let sizes = new Map<string, boolean>(
        ((a.sizes ?? []) as any[]).map((z) => [
          variantSku(
            a.skuCode ?? this.code,
            Number(z.widthIn),
            Number(z.heightIn),
          ),
          Boolean(z.retired),
        ]),
      );
      this.live = { retired: Boolean(a.retired), sizes };
    } catch {
      // the published shop can't be read: no waiting marks
    }
  };
  // sizes hidden or shown here that the published shop still shows the other way
  get waiting(): string[] {
    let live = this.live;
    if (!live) return [];
    return this.rows
      .filter(
        (r) =>
          r.sku && live.sizes.has(r.sku) && live.sizes.get(r.sku) !== r.retired,
      )
      .map((r) => r.sku);
  }
  get styleWaiting() {
    return (
      Boolean(this.live) && this.live!.retired !== Boolean(this.model.retired)
    );
  }
  get waitingCount() {
    return this.waiting.length + (this.styleWaiting ? 1 : 0);
  }

  @tracked focusSku = '';
  @tracked othersOpen = false;
  @tracked hideError = '';
  @tracked newWidth: number | null = null;
  @tracked newHeight: number | null = null;
  @tracked addError = '';

  carts = (this.args.context as any)?.getCards?.(
    this,
    () => ({
      filter: {
        type: {
          module: `${SUBMISSIONS_REALM}office/sign-cart`,
          name: 'SignCart',
        },
      },
    }),
    // the workspace, not APP_ROOT: an installed copy sits in a folder of it
    () => [this.model?.[realmURL]?.href ?? SUBMISSIONS_REALM],
    { isLive: true },
  );

  get code(): string {
    return String(this.model.skuCode ?? '');
  }
  get sizes(): any[] {
    return (this.model.sizes ?? []) as any[];
  }
  // the style as the shop draws it, with every size (hidden ones too) so each row has a picture
  get template() {
    let m = this.model;
    let plain: any = {
      id: m.id,
      role: 'style',
      skuCode: this.code || 'SIGN',
      productName: m.productName,
      productGroup: m.productGroup,
      sizes: this.sizes.map((z) => ({
        widthIn: z.widthIn,
        heightIn: z.heightIn,
      })),
    };
    for (let k of VALUE_KEYS) plain[k] = m[k];
    return catalogFromCards([plain], { withHidden: true })[0];
  }
  picture = (sku: string) => {
    let t = this.template;
    let variant = t?.variants.find((v) => v.sku === sku);
    if (!t || !variant) return '';
    let m = this.model;
    let colors = {
      backingColor: m.backingColor || SIGN_DEFAULTS.backingColor,
      raisedColor: m.raisedColor || SIGN_DEFAULTS.raisedColor,
      inlayColor: m.inlayColor || undefined,
    };
    return svgUri(
      signSvg(
        styleArt(t, colors, {
          variant,
          braille: m.brailleUnicode || undefined,
        }),
      ),
    );
  };
  // the big preview: the size opened for, else the first size the shop sells, else the first size
  get preview() {
    let row =
      this.focused ??
      this.rows.find((r) => r.sku && !r.retired) ??
      this.rows.find((r) => r.sku);
    return row ? { src: row.img, label: `${row.w} × ${row.h} in` } : undefined;
  }

  get rows() {
    let live = this.live;
    return this.sizes.map((z, i) => {
      let w = Number(z.widthIn);
      let h = Number(z.heightIn);
      let sku = this.code && w > 0 && h > 0 ? variantSku(this.code, w, h) : '';
      let price = sku ? STRIPE_PRICES[sku] : undefined;
      let waits = Boolean(
        live &&
        sku &&
        live.sizes.has(sku) &&
        live.sizes.get(sku) !== Boolean(z.retired),
      );
      return {
        i,
        z,
        img: sku ? this.picture(sku) : '',
        w,
        h,
        sku,
        locked: Boolean(price),
        retired: Boolean(z.retired),
        price: price
          ? dollars(price.amount)
          : w > 0 && h > 0
            ? `Formula ${dollars(estimatePrice(w, h).priceCents)}`
            : '',
        status: waits
          ? z.retired
            ? 'Hidden · waiting to publish'
            : 'Shown · waiting to publish'
          : z.retired
            ? 'Hidden from shop'
            : price
              ? 'In shop · locked'
              : 'No price yet',
        tone: waits
          ? 'warning'
          : z.retired
            ? 'neutral'
            : price
              ? 'success'
              : 'warning',
      };
    });
  }
  get focused() {
    return this.focusSku
      ? this.rows.find((r) => r.sku === this.focusSku)
      : undefined;
  }
  get others() {
    // by sku: rows is rebuilt on every read, so the focused row is never the same object
    return this.focusSku
      ? this.rows.filter((r) => r.sku !== this.focusSku)
      : this.rows;
  }
  toggleOthers = () => {
    this.othersOpen = !this.othersOpen;
  };

  // the SKU code is part of every priced SKU, so it stays once one exists
  get codeLocked() {
    return this.rows.some((r) => r.locked);
  }
  get openCarts() {
    let prefix = `TCT-${this.code}-`;
    return ((this.carts?.instances ?? []) as any[]).filter(
      (c) =>
        !c.stripeSession &&
        this.code &&
        String(c.itemsJson ?? '').includes(prefix),
    ).length;
  }
  get notice() {
    let n = this.openCarts;
    let carts = n
      ? `${n} open cart${n === 1 ? ' holds' : 's hold'} this style. `
      : '';
    return `${carts}A new size shows in the shop once it has a Stripe Price and the shop is published.`;
  }

  setText = (field: string, value: string) => {
    this.model[field] = value;
  };
  setOrder = (value: number | null) => {
    this.model.listOrder = value;
  };
  setSize = (
    i: number,
    field: 'widthIn' | 'heightIn',
    value: number | null,
  ) => {
    let z = this.sizes[i];
    if (
      !z ||
      STRIPE_PRICES[
        variantSku(this.code, Number(z.widthIn), Number(z.heightIn))
      ]
    )
      return;
    z[field] = value;
  };
  toggleHidden = (r: { sku: string; retired: boolean }) => {
    this.hideError = setSizeHidden(this.model, r.sku, !r.retired);
  };
  removeSize = (i: number) => {
    let z = this.sizes[i];
    if (
      !z ||
      STRIPE_PRICES[
        variantSku(this.code, Number(z.widthIn), Number(z.heightIn))
      ]
    )
      return;
    this.model.sizes = this.sizes.filter((_, j) => j !== i);
  };
  setNew = (field: 'newWidth' | 'newHeight', value: number | null) => {
    this[field] = value;
    this.addError = '';
  };
  addSize = () => {
    let w = Number(this.newWidth);
    let h = Number(this.newHeight);
    if (!(w >= MIN_IN && w <= MAX_IN && h >= MIN_IN && h <= MAX_IN)) {
      this.addError = `Enter a width and height from ${MIN_IN} to ${MAX_IN} inches.`;
      return;
    }
    if (
      this.sizes.some(
        (z) => Number(z.widthIn) === w && Number(z.heightIn) === h,
      )
    ) {
      this.addError = `This style already has ${w} × ${h} in.`;
      return;
    }
    this.model.sizes = [
      ...this.sizes,
      new SignSize({ widthIn: w, heightIn: h }),
    ];
    this.newWidth = null;
    this.newHeight = null;
    // a new size lands among the other sizes, so show them
    this.othersOpen = true;
  };
  // sizes the shop can't sell yet: no Stripe Price, and not hidden
  get unpriced() {
    return this.rows.filter((r) => r.sku && !r.locked && !r.retired).length;
  }
  // Prices are made on the back office's Pricing page, which holds the Stripe key.
  openPricing = (e: Event) => {
    let event = e as MouseEvent;
    let view = this.args.viewCard;
    if (
      !view ||
      event.metaKey ||
      event.ctrlKey ||
      event.shiftKey ||
      event.button !== 0
    )
      return;
    event.preventDefault();
    view(new URL(PRICING_URL), 'isolated');
  };
  toggleStyle = () => {
    this.model.retired = !this.model.retired;
  };
  openDesigner = (e: Event) => {
    let event = e as MouseEvent;
    let view = this.args.viewCard;
    if (
      !view ||
      event.metaKey ||
      event.ctrlKey ||
      event.shiftKey ||
      event.button !== 0
    )
      return;
    event.preventDefault();
    // the card itself, not its URL: the host then turns this stack item from edit to the designer in place
    view(this.model, 'isolated');
  };

  <template>
    <article class='style-edit'>
      <header class='head'>
        <h2 class='title'>{{if
            this.model.productName
            this.model.productName
            'Untitled style'
          }}</h2>
      </header>
      <Callout
        @tone='info'
        @title='Changes save as you type.'
      >{{this.notice}}</Callout>
      {{#if this.waitingCount}}
        <Callout
          @tone='warning'
          @title='{{this.waitingCount}} {{if
            (eq this.waitingCount 1)
            "change isn’t"
            "changes aren’t"
          }} in the shop yet'
        >
          Shoppers see the shop as it was last published. Publish it from the
          Pricing page.
          <div class='callout-act'><Button
              @size='sm'
              @appearance='outlined'
              @href={{PRICING_URL}}
              {{on 'click' this.openPricing}}
            >Open Pricing</Button></div>
        </Callout>
      {{/if}}
      {{#if this.model.retired}}
        <Callout
          @tone='warning'
          @title='This style is hidden from the shop.'
        >Shoppers can’t find it. Its Stripe Prices stay, so past orders and open
          carts still work.</Callout>
      {{/if}}
      <div class='cols'>
        <section class='panel' aria-labelledby='se-product'>
          <h3 id='se-product' class='eyebrow'>Product</h3>
          <p class='note'>These apply to every size of this style.</p>
          <Field @label='Name' as |id|>
            <TextInput
              @controlId={{id}}
              @value={{this.model.productName}}
              @onInput={{fn this.setText 'productName'}}
            />
          </Field>
          <Field @label='Group' as |id|>
            <Select
              @controlId={{id}}
              @options={{GROUP_OPTIONS}}
              @value={{this.model.productGroup}}
              @onValueChange={{fn this.setText 'productGroup'}}
            />
          </Field>
          <Field @label='Summary' as |id|>
            <TextArea
              @controlId={{id}}
              @value={{this.model.summary}}
              @onInput={{fn this.setText 'summary'}}
              rows='2'
            />
          </Field>
          <div class='pair'>
            <Field
              @label='Order in shop'
              @hint='Lower numbers show first in the shop.'
              as |id|
            >
              <NumberInput
                @controlId={{id}}
                @value={{this.model.listOrder}}
                @min={{1}}
                @onInput={{this.setOrder}}
              />
            </Field>
            <Field
              @label='SKU code'
              @hint={{if this.codeLocked 'Fixed: a size has its Stripe Price.'}}
              as |id|
            >
              <TextInput
                @controlId={{id}}
                @value={{this.model.skuCode}}
                @disabled={{this.codeLocked}}
                @onInput={{fn this.setText 'skuCode'}}
                class='mono'
              />
            </Field>
          </div>
          <div>
            <Button @appearance='outlined' {{on 'click' this.toggleStyle}}>{{if
                this.model.retired
                'Show this style in the shop'
                'Hide this style from the shop'
              }}</Button>
          </div>
        </section>

        <div class='right'>
          <section class='panel preview' aria-labelledby='se-preview'>
            <h3 id='se-preview' class='eyebrow'>Preview{{#if this.preview}}
                ·
                {{this.preview.label}}{{/if}}</h3>
            {{#if this.preview}}
              <div class='stage'><img
                  src={{this.preview.src}}
                  alt='{{this.model.productName}} sign, {{this.preview.label}}'
                /></div>
            {{else}}
              <p class='note'>Add a size to see the sign.</p>
            {{/if}}
          </section>
          <section class='panel' aria-labelledby='se-sizes'>
            <h3 id='se-sizes' class='eyebrow'>Sizes · each size is one SKU</h3>
            {{#if this.focused}}
              <ul class='sizes'><SizeRow
                  @r={{this.focused}}
                  @ed={{this}}
                /></ul>
              {{#if this.others.length}}
                <Accordion as |A|>
                  <A.Item
                    @id='se-other-sizes'
                    @isOpen={{this.othersOpen}}
                    @onClick={{this.toggleOthers}}
                  >
                    <:title>Other sizes ({{this.others.length}})</:title>
                    <:content>
                      <ul class='sizes'>
                        {{#each this.others key='i' as |r|}}<SizeRow
                            @r={{r}}
                            @ed={{this}}
                          />{{/each}}
                      </ul>
                    </:content>
                  </A.Item>
                </Accordion>
              {{/if}}
            {{else}}
              <ul class='sizes'>
                {{#each this.rows key='i' as |r|}}<SizeRow
                    @r={{r}}
                    @ed={{this}}
                  />{{/each}}
              </ul>
            {{/if}}
            {{#if this.hideError}}<p
                class='note'
                role='alert'
              >{{this.hideError}}</p>{{/if}}
            {{#if this.unpriced}}
              <Callout
                @tone='warning'
                @title='{{this.unpriced}} {{if
                  (eq this.unpriced 1)
                  "size has"
                  "sizes have"
                }} no price yet'
              >
                Shoppers can’t buy
                {{if (eq this.unpriced 1) 'it' 'them'}}
                until each has a Stripe Price. Press Create for it on the
                Pricing page, then publish the shop.
                <div class='callout-act'><Button
                    @size='sm'
                    @appearance='outlined'
                    @href={{PRICING_URL}}
                    {{on 'click' this.openPricing}}
                  >Open Pricing</Button></div>
              </Callout>
            {{/if}}
            <div class='add'>
              <Field
                @label='New size, inches'
                @error={{if this.addError this.addError}}
                as |id|
              >
                <span class='add-row'>
                  <span class='dims edit'>
                    <NumberInput
                      class='dim'
                      @controlId={{id}}
                      @value={{this.newWidth}}
                      @placeholder='Width'
                      @onInput={{fn this.setNew 'newWidth'}}
                    />
                    <span aria-hidden='true'>×</span>
                    <NumberInput
                      class='dim'
                      @value={{this.newHeight}}
                      @placeholder='Height'
                      @onInput={{fn this.setNew 'newHeight'}}
                      aria-label='New size height in inches'
                    />
                  </span>
                  <Button
                    class='add-btn'
                    @size='sm'
                    @appearance='outlined'
                    {{on 'click' this.addSize}}
                  >Add size</Button>
                </span>
              </Field>
            </div>
            <p class='note'>Locked: the size has a Stripe Price, so its width
              and height can’t change. Hide from shop takes it off the shop
              only; the Price stays, so past orders and open carts still work.</p>
          </section>

          <section class='panel' aria-labelledby='se-look'>
            <h3 id='se-look' class='eyebrow'>Appearance · revision
              {{revisionOf this.model.versions}}</h3>
            <p class='note'>Words, colours, symbol, logo and the sign’s program
              are edited in the designer. Saving there makes a new revision; it
              never changes a size or a price.</p>
            <div><Button
                @appearance='outlined'
                @href={{this.model.id}}
                {{on 'click' this.openDesigner}}
              >Open the designer</Button></div>
          </section>
        </div>
      </div>
    </article>
    <style scoped>
      .callout-act {
        margin-top: var(--boxel-sp-xs);
      }
      .style-edit {
        display: grid;
        gap: var(--boxel-sp-sm);
        padding: var(--boxel-sp);
        container-type: inline-size;
        color: var(--foreground);
        background: var(--background);
      }
      .head {
        display: grid;
        gap: var(--boxel-sp-5xs);
        min-width: 0;
      }
      .title {
        margin: 0;
        font-size: var(--boxel-font-size-lg);
        font-weight: 600;
      }
      .mono {
        font-family: var(--font-mono);
        font-size: var(--boxel-font-size-xs);
        overflow-wrap: anywhere;
      }
      .cols {
        display: grid;
        grid-template-columns: minmax(0, 1fr);
        gap: var(--boxel-sp-sm);
      }
      @container (width >= 48rem) {
        .cols {
          grid-template-columns: minmax(16rem, 20rem) minmax(0, 1fr);
        }
      }
      .right {
        display: grid;
        gap: var(--boxel-sp-sm);
        align-content: start;
        min-width: 0;
      }
      .panel {
        display: grid;
        gap: var(--boxel-sp-xs);
        align-content: start;
        min-width: 0;
        padding: var(--boxel-sp-sm);
        border-radius: var(--boxel-border-radius);
        background: var(--card);
        box-shadow: 0 0 0 1px var(--border);
      }
      .eyebrow {
        margin: 0;
        font-size: var(--boxel-font-size-xs);
        font-weight: 600;
        letter-spacing: var(--boxel-lsp-lg);
        text-transform: uppercase;
        color: var(--muted-foreground);
      }
      .pair {
        display: grid;
        grid-template-columns: repeat(2, minmax(0, 1fr));
        gap: var(--boxel-sp-xs);
      }
      .sizes {
        display: grid;
        gap: var(--boxel-sp-4xs);
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .stage {
        display: grid;
        place-items: center;
        min-block-size: 12rem;
        padding: var(--boxel-sp);
        border-radius: var(--boxel-border-radius-sm);
        background: var(--muted);
      }
      .stage img {
        max-inline-size: min(100%, 22rem);
        max-block-size: 16rem;
      }
      .dims.edit {
        display: inline-flex;
        align-items: center;
        gap: var(--boxel-sp-4xs);
        font-weight: 400;
      }
      .dim {
        inline-size: 5.5rem;
      }
      .add-row {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
      .add-btn {
        flex: none;
      }
      .note {
        margin: 0;
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
        text-wrap: pretty;
      }
    </style>
  </template>
}
