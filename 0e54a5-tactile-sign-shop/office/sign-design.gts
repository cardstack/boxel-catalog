import {
  CardDef,
  Component,
  contains,
  containsMany,
  field,
} from '@cardstack/base/card-api';
import { DrawerHead } from '../ada/drawer-head';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import TextAreaField from '@cardstack/base/text-area';
import {
  bxl,
  instance,
  operation,
  realmConfig,
  type OperationDeclaration,
} from '@cardstack/base/operations';
import PaletteIcon from '@cardstack/boxel-icons/palette';
import {
  OfficePage,
  PageHead,
  StatusLine,
  Status,
  StatGrid,
  Split,
  Panel,
  Facts,
  SignStage,
  type Fact,
  type OfficeStat,
} from './office-ui';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { realmURL } from '@cardstack/runtime-common';
import { Button } from '@cardstack/pretui/components/button';
import { Drawer } from '@cardstack/pretui/components/drawer';
import { PriceQueue } from './price-queue';
import { designPicture } from '../ada/sign-art';
import { estimatePrice, dollars } from '../ada/pricing';
import { LIVE_REALM, pageHref, liveHref } from '../ada/routes';
import {
  emailHtml,
  emailText,
  EmailImage,
  type OrderEmail,
} from './order-email';
import { shopPriceCents, designPriceKey } from '../ada/design-prices';

// One customer's sign ("Customer signs" in the back office), whether they
// changed the style or added it as it comes: made from a catalog style at one style
// revision and sold as one variant SKU. Its own identity (D-…), never a
// version of the style. The shopper's browser creates it when the design
// goes in their cart, and saves each new revision with the design's secret
// token; only the shop's own people read it.

interface Change {
  rev?: string | number;
  at?: string;
  note?: string;
}

const when = (iso?: string | null) => {
  if (!iso) return '';
  let d = new Date(iso);
  return Number.isNaN(d.getTime())
    ? iso
    : d.toLocaleString('en-US', {
        month: 'short',
        day: 'numeric',
        hour: 'numeric',
        minute: '2-digit',
      });
};

// The back office's view of one design, in Site Studio's dense Pret UI look
// (CS-14601): mono caps labels over bigger content, one rounded box per
// section with hairline rows inside, colors only from the theme.
class DesignView extends Component<typeof SignDesign> {
  // Set the price opens the price queue's own row for this design
  @tracked pricing = false;
  openPricing = () => (this.pricing = true);
  closePricing = () => (this.pricing = false);
  get realm() {
    return (this.args.model as any)[realmURL]?.href ?? '';
  }
  get waiting() {
    return this.price?.tone === 'warn';
  }
  get modelId() {
    return String(this.args.model.id ?? '');
  }
  get lines() {
    return (this.args.model.tactileText ?? '')
      .split('\n')
      .map((l: string) => l.trim())
      .filter(Boolean);
  }
  get visual() {
    return (this.args.model.visualText ?? '')
      .split('\n')
      .map((l: string) => l.trim())
      .filter(Boolean);
  }
  get history() {
    let list: Change[] = [];
    try {
      let parsed = JSON.parse(this.args.model.historyJson ?? '[]');
      if (Array.isArray(parsed)) list = parsed;
    } catch {
      // no history
    }
    return list
      .slice()
      .reverse()
      .map((c) => ({
        rev: String(c.rev ?? ''),
        note: c.note ?? '',
        at: when(c.at),
        major:
          /\.0$/.test(String(c.rev ?? '')) ||
          !String(c.rev ?? '').includes('.'),
      }));
  }
  // the shop's own drawing of this design: the picture every other page shows
  get picture() {
    return designPicture(this.args.model as any);
  }
  // the record's rows, in the layout every back-office record shares
  get signFacts(): Fact[] {
    let m = this.args.model;
    let colors = [m.backingColor, m.raisedColor, m.inlayColor].filter(
      (c): c is string => /^#[0-9a-f]{3,8}$/i.test(c ?? ''),
    );
    return [
      { key: 'Raised', value: this.lines.join(' / ') || '—' },
      { key: 'Printed', value: this.visual.join(' / ') || '—' },
      { key: 'Braille', value: m.braille || '—', mono: true },
      { key: 'Symbol', value: m.pictogram || 'None', mono: true },
      {
        key: 'Colors',
        value: colors.join(' · ') || '—',
        swatches: colors.length ? colors : undefined,
      },
    ];
  }
  get identityFacts(): Fact[] {
    let m = this.args.model;
    return [
      {
        key: 'Design',
        value: m.designId || '—',
        mono: true,
        note: `since ${this.createdAt}`,
      },
      { key: 'Design SKU', value: m.designSku || '—', mono: true },
      {
        key: 'Variant',
        value: m.variantSku || '—',
        mono: true,
        note: this.size,
      },
      {
        key: 'From style',
        value: `${m.sku ?? ''}@${m.skuRevision ?? ''}`,
        mono: true,
      },
    ];
  }
  get productionFacts(): Fact[] {
    let m = this.args.model;
    let price = this.price;
    return [
      {
        key: 'Build',
        value: m.buildHash || '—',
        mono: true,
        note: m.buildHash ? 'Same build, same file' : 'Rebuild to fingerprint',
        tone: m.buildHash ? 'ok' : 'off',
      },
      {
        key: 'Logo',
        value: this.hasLogo
          ? `${m.logoMode ?? ''} · ${m.logoSize ?? ''}`
          : 'None',
      },
      ...(price
        ? [
            {
              key: 'Price',
              value: price.note || '—',
              note: price.text,
              tone: price.tone as Fact['tone'],
            },
          ]
        : []),
      ...(this.stripeKey
        ? [
            {
              key: 'Stripe key',
              value: this.stripeKey,
              mono: true,
              note: this.stripeKeyNote,
            },
          ]
        : []),
    ];
  }
  // the lookup key Stripe knows this sign's price by: a shop style's variant SKU,
  // or a custom design's key for the revision staff priced (one Price per revision)
  get stripeKey() {
    let m = this.args.model;
    if (shopPriceCents(m.variantSku) !== null) return m.variantSku;
    return m.priceRevision && m.designId
      ? designPriceKey(m.designId, m.priceRevision)
      : '';
  }
  get stripeKeyNote() {
    let m = this.args.model;
    if (shopPriceCents(m.variantSku) !== null)
      return 'The style’s Price, the same for every shopper';
    return m.priceRevision === m.revision
      ? `This revision’s Price (revision ${m.priceRevision})`
      : `For revision ${m.priceRevision}; the design is now at revision ${m.revision}`;
  }
  get stats(): OfficeStat[] {
    let m = this.args.model;
    return [
      {
        label: 'Revision',
        tone: 'info',
        value: m.revision ?? 0,
        roll: false,
        hint: this.savedAt,
      },
      {
        label: 'Size',
        tone: 'neutral',
        value: this.size,
        roll: false,
        hint: m.variantSku ?? '',
      },
      {
        label: 'Style revision',
        tone: 'neutral',
        value: m.skuRevision ?? 0,
        roll: false,
        hint: m.sku ?? '',
      },
      {
        label: 'Checks',
        tone: m.adaReady ? 'success' : 'warning',
        value: m.adaReady ? 'Pass' : 'Fail',
        roll: false,
        hint: 'ADA and print',
      },
    ];
  }
  get size() {
    let m = this.args.model;
    return m.widthIn && m.heightIn ? `${m.widthIn} × ${m.heightIn} in` : '—';
  }
  get savedAt() {
    return when(this.args.model.savedAt);
  }
  get createdAt() {
    return when(this.args.model.createdAt);
  }
  get isCustom() {
    return String(this.args.model.variantSku ?? '').endsWith('-CUSTOM');
  }
  get hasLogo() {
    return Boolean(this.args.model.logoSvg);
  }
  // the custom price, read against the design's current revision
  get price() {
    let m = this.args.model;
    let money = (c: number) => `$${(c / 100).toFixed(c % 100 ? 2 : 0)}`;
    // a shop style sells at its variant's Stripe Price
    let shop = shopPriceCents(m.variantSku);
    if (shop !== null)
      return {
        tone: 'ok',
        text: `${money(shop)} · Stripe Price for ${m.variantSku}`,
        note: '',
      };
    if (m.priceRevision && m.priceRevision === m.revision && m.priceCents) {
      // beside the formula price, so staff see why the price is what it is
      let formula = estimatePrice(
        m.widthIn || 1,
        m.heightIn || 1,
        m.logoSvg ? 3 : 2,
      ).priceCents;
      let against =
        m.priceCents === formula
          ? 'the formula price'
          : `formula price ${money(formula)}`;
      return {
        tone: 'ok',
        text: `${money(m.priceCents)} for revision ${m.priceRevision} · ${against}`,
        note: m.priceReason ?? '',
      };
    }
    if (m.priceRequestedRevision && m.priceRequestedRevision === m.revision)
      return {
        tone: 'warn',
        text: `Waiting for a price for revision ${m.revision}`,
        note: '',
      };
    if (m.priceRevision)
      return {
        tone: 'off',
        text: `Priced for revision ${m.priceRevision}; the design changed since`,
        note: '',
      };
    return null;
  }
  <template>
    <OfficePage>
      <PageHead
        @eyebrow='Back office · Design · {{@model.sku}}'
        @title={{if @model.title @model.title 'Design'}}
      >{{@model.designSku}}</PageHead>
      {{#if this.waiting}}
        <div class='cta'>
          <span>{{this.price.text}}</span>
          <Button
            @appearance='accent'
            @size='sm'
            {{on 'click' this.openPricing}}
          >Set the price</Button>
        </div>
        <Drawer
          @open={{this.pricing}}
          @onClose={{this.closePricing}}
          @label='Set the price'
          @placement='end'
        >
          <:title><DrawerHead
              @title='Price this design'
              @onClose={{this.closePricing}}
            /></:title>
          <:default><PriceQueue
              @realm={{this.realm}}
              @context={{@context}}
              @only={{this.modelId}}
            /></:default>
        </Drawer>
      {{/if}}

      <StatusLine @label='Ready to make'>
        <Status @tone={{if @model.adaReady 'ok' 'bad'}}>{{if
            @model.adaReady
            'Checks passed'
            'Checks failing'
          }}</Status>
        <Status @tone={{if this.isCustom 'warn' 'ok'}}>{{if
            this.isCustom
            'Custom size'
            'Catalog size'
          }}</Status>
        <Status @tone={{if @model.buildHash 'ok' 'off'}}>Print file
          {{if @model.buildHash 'reproducible' 'not fingerprinted'}}</Status>
        {{#if this.hasLogo}}<Status @tone='off'>Customer logo</Status>{{/if}}
      </StatusLine>

      <StatGrid @stats={{this.stats}} />

      <Split>
        <Panel @title='The sign' @meta='revision {{@model.revision}}'>
          <SignStage
            @src={{this.picture}}
            @alt='{{@model.title}}, as the shop draws it'
          />
          <Facts @items={{this.signFacts}} />
        </Panel>

        <div class='stack'>
          <Panel @title='Identity' @meta='one design, its revisions inside'>
            <Facts @items={{this.identityFacts}} />
          </Panel>

          <Panel @title='Production' @meta='what the print shop makes'>
            <Facts @items={{this.productionFacts}} />
          </Panel>

          <Panel @title='History' @meta='{{this.history.length}} changes'>
            {{#each this.history as |c|}}
              <div class='row hist'>
                <span class='ell {{if c.major "major"}}'>{{c.note}}</span>
                <span class='mono muted'>{{c.rev}}{{#if c.at}}
                    ·
                    {{c.at}}{{/if}}</span>
              </div>
            {{else}}
              <div class='row one'><span class='muted'>No changes recorded.</span></div>
            {{/each}}
          </Panel>
        </div>
      </Split>
    </OfficePage>
    <style scoped>
      .cta {
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: var(--boxel-sp-sm);
        flex-wrap: wrap;
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
        border: 1px solid var(--border);
        border-radius: var(--boxel-border-radius);
        background: var(--card);
        font-size: var(--boxel-font-size-sm);
        font-weight: 600;
      }
      .mono {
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
      .major {
        font-weight: 700;
      }
      .stack {
        display: grid;
        gap: var(--boxel-sp-xs);
      }
      .row {
        display: grid;
        align-items: center;
        column-gap: var(--boxel-sp-sm);
        min-height: 1.875rem;
        padding: var(--boxel-sp-4xs) var(--boxel-sp-sm);
        border-top: 1px solid var(--border);
      }
      .row.one {
        grid-template-columns: minmax(0, 1fr);
      }
      .hist {
        grid-template-columns: minmax(0, 1fr) auto;
      }
    </style>
  </template>
}

// A row in a list of designs: the sign, its title and SKU.
class DesignRow extends Component<typeof SignDesign> {
  // the shop's own drawing, the same one the record's page shows
  get picture() {
    return designPicture(this.args.model as any);
  }
  <template>
    <div class='row'>
      <span class='mini'><img
          class='mini-img'
          src={{this.picture}}
          alt=''
        /></span>
      <span class='what'>
        <strong>{{@model.title}}</strong>
        <span class='mono'>{{@model.designSku}} · rev {{@model.revision}}</span>
      </span>
      <Status @tone={{if @model.adaReady 'ok' 'bad'}}>{{if
          @model.adaReady
          'Pass'
          'Fail'
        }}</Status>
    </div>
    <style scoped>
      .row {
        display: grid;
        grid-template-columns: 3.5rem minmax(0, 1fr) auto;
        gap: 0.75rem;
        align-items: center;
        padding: 0.5rem 0.75rem;
        font-family: var(
          --font-sans,
          'Plus Jakarta Sans',
          system-ui,
          sans-serif
        );
        font-size: 0.8125rem;
      }
      .mini {
        display: grid;
        place-items: center;
        height: 2.5rem;
        border-radius: var(--boxel-border-radius-sm);
        background-color: var(--muted);
      }
      .mini-img {
        max-width: 3rem;
        max-height: 2rem;
      }
      .what {
        display: grid;
        min-width: 0;
      }
      .what strong,
      .mono {
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .mono {
        font-family: var(--font-mono, 'IBM Plex Mono', ui-monospace, monospace);
        font-size: 0.6875rem;
        color: var(--muted-foreground);
      }
    </style>
  </template>
}

export class SignDesign extends CardDef {
  static displayName = 'Sign Design';
  static prefersWideFormat = true;
  static icon = PaletteIcon;

  // identity
  @field designId = contains(StringField);
  @field designToken = contains(StringField);
  @field sku = contains(StringField);
  @field skuRevision = contains(NumberField);
  @field variantSku = contains(StringField);
  @field revision = contains(NumberField);
  // how revisions are counted: 'size, style and program' (cart.ts PRICE_RULE); older records have
  // 'size, style, program and logo' or none
  @field priceRule = contains(StringField);
  // the design at this revision
  @field title = contains(StringField);
  @field tactileText = contains(TextAreaField);
  @field visualText = contains(TextAreaField);
  @field pictogram = contains(StringField);
  @field widthIn = contains(NumberField);
  @field heightIn = contains(NumberField);
  @field backingColor = contains(StringField);
  @field raisedColor = contains(StringField);
  @field inlayColor = contains(StringField);
  @field braille = contains(StringField);
  @field adaReady = contains(BooleanField);
  @field source = contains(TextAreaField);
  @field paramValues = contains(TextAreaField);
  @field logoSvg = contains(TextAreaField);
  @field logoMode = contains(StringField);
  @field logoSize = contains(StringField);
  @field logoColor = contains(StringField);
  // what production makes: one fingerprint per buildable sign (program,
  // choices, size, colors, logo). Same fingerprint, same print file.
  @field buildHash = contains(StringField);
  @field historyJson = contains(TextAreaField);
  @field createdAt = contains(StringField);
  @field savedAt = contains(StringField);
  // the shopper account it was saved under, if any; set when the record is made
  @field accountKey = contains(StringField);
  // the shopper's trash: when it was removed from their lists (empty = not removed),
  // and the mark that asks the cleanup rule to delete it on its next run. Nothing here deletes.
  @field removedAt = contains(StringField);
  @field deleteNow = contains(StringField);
  // A custom design's price: the shopper asks for one revision (requestPrice);
  // staff price it (setPrice), one Stripe Price per revision. A price applies
  // only while priceRevision is the design's revision. Visitors can't create a
  // design with any of these set (the realm's policy) or change them.
  @field priceRequestedRevision = contains(NumberField);
  @field priceRequestedAt = contains(StringField);
  @field priceRevision = contains(NumberField);
  @field priceCents = contains(NumberField);
  @field priceId = contains(StringField);
  @field priceReason = contains(StringField);
  @field pricedBy = contains(StringField);
  @field pricedAt = contains(StringField);
  // The email the shopper gave when asking for a price (setContactEmail), and
  // the revision the "we got your request" emails went out for, so they go at
  // most once per revision (markPriceAskEmailed; the policy reads it).
  @field contactEmail = contains(StringField);
  @field priceAskEmailedRevision = contains(NumberField);
  // The sign's picture as a base64 PNG (pngOf), drawn by the shopper's browser
  // when they ask and again by staff when they price, for the price emails.
  @field picturePng = contains(TextAreaField);
  // the picture as Resend's inline attachment; the emails show it as cid:sign
  @field emailImages = containsMany(EmailImage, {
    computeVia: function (this: SignDesign) {
      return this.picturePng
        ? [
            new EmailImage({
              content: this.picturePng,
              filename: 'sign.png',
              content_id: PICTURE_ID,
            }),
          ]
        : [];
    },
  });

  // The shopper's save. The revision is the shop's, never the caller's: it
  // moves on when what sets the price changes (the size and style, the
  // program), so a price staff saved for one revision stops applying then.
  // Words, colors and the logo keep the revision and its price: the plate is
  // nearly all the filament. A record with no rule moves once and takes the
  // rule's name; one counted by the older, stricter rule (which also moved on
  // a logo) keeps its revision. The shop's browser counts revisions the same
  // way (cart.ts saveDesignRecord, PRICE_RULE).
  @operation static saveDesign = {
    base: 'transform',
    params: {
      designToken: StringField,
      variantSku: StringField,
      title: StringField,
      tactileText: StringField,
      visualText: StringField,
      pictogram: StringField,
      widthIn: NumberField,
      heightIn: NumberField,
      backingColor: StringField,
      raisedColor: StringField,
      inlayColor: StringField,
      braille: StringField,
      adaReady: BooleanField,
      source: StringField,
      paramValues: StringField,
      logoSvg: StringField,
      logoMode: StringField,
      logoSize: StringField,
      logoColor: StringField,
      historyJson: StringField,
      buildHash: StringField,
      savedAt: StringField,
    },
    transformations: bxl`
      assert(AND(.designToken != null; .designToken != ""; .designToken == params("designToken")); "This design belongs to another browser");
      .revision = IF(
        OR(
          .revision == null;
          AND(.priceRule != "size, style and program"; .priceRule != "size, style, program and logo");
          .variantSku != params("variantSku");
          .widthIn != params("widthIn");
          .heightIn != params("heightIn");
          .source != params("source")
        );
        IF(.revision == null; 1; .revision + 1);
        .revision
      );
      .priceRule = "size, style and program";
      .variantSku = params("variantSku");
      .title = params("title");
      .tactileText = params("tactileText");
      .visualText = params("visualText");
      .pictogram = params("pictogram");
      .widthIn = params("widthIn");
      .heightIn = params("heightIn");
      .backingColor = params("backingColor");
      .raisedColor = params("raisedColor");
      .inlayColor = params("inlayColor");
      .braille = params("braille");
      .adaReady = params("adaReady");
      .source = params("source");
      .paramValues = params("paramValues");
      .logoSvg = params("logoSvg");
      .logoMode = params("logoMode");
      .logoSize = params("logoSize");
      .logoColor = params("logoColor");
      .historyJson = params("historyJson");
      .buildHash = params("buildHash");
      .savedAt = params("savedAt");
    `,
  } satisfies OperationDeclaration;

  // "Get a price": the shopper asks staff to price the revision they saved.
  // Only the browser holding the design's token can; it sends no amount.
  @operation static requestPrice = {
    base: 'transform',
    label: 'Ask the shop to price this design',
    params: {
      designToken: StringField,
      revision: NumberField,
      requestedAt: StringField,
    },
    transformations: bxl`
      assert(.designToken == params("designToken"); "This design belongs to another browser");
      assert(.revision == params("revision"); "This design changed since it was saved. Save it, then ask again.");
      .priceRequestedRevision = params("revision");
      .priceRequestedAt = params("requestedAt");
    `,
  } satisfies OperationDeclaration;

  // Staff only (no policy grant, and never grantable): saves the Stripe Price
  // staff created for this revision, with who priced it and when. Refused
  // once the design has moved to a newer revision, or this one is priced.
  @operation static setPrice = {
    base: 'transform',
    label: 'Save the Stripe Price for this design revision',
    nonGrantable: true,
    params: {
      revision: NumberField,
      priceId: StringField,
      priceCents: NumberField,
      priceReason: StringField,
      pricedAt: StringField,
    },
    transformations: bxl`
      assert(.revision == params("revision"); "This design changed since the request. Price the newest revision.");
      assert(OR(.priceRevision == null; .priceRevision != params("revision")); "This revision already has a price.");
      .priceRevision = params("revision");
      .priceId = params("priceId");
      .priceCents = params("priceCents");
      .priceReason = params("priceReason");
      .pricedBy = actor();
      .pricedAt = params("pricedAt");
    `,
  } satisfies OperationDeclaration;

  // The shopper's email for this design's price, sent in the same batch as
  // requestPrice. Only the browser holding the design's token can set it.
  @operation static setContactEmail = {
    base: 'transform',
    label: 'Save the email we tell about this design’s price',
    params: { designToken: StringField, contactEmail: StringField },
    transformations: bxl`
      assert(.designToken == params("designToken"); "This design belongs to another browser");
      assert(AND(params("contactEmail") != null; params("contactEmail") != ""); "Give an email so we can tell you the price.");
      .contactEmail = params("contactEmail");
    `,
  } satisfies OperationDeclaration;

  // The picture the price emails show, from the browser holding the design's
  // token, sent on its own so a refused picture never fails the ask. Only a
  // PNG (base64 of the PNG signature) under 200,000 characters is kept.
  @operation static setPicture = {
    base: 'transform',
    label: 'Save the sign picture the price emails show',
    params: { designToken: StringField, picturePng: StringField },
    transformations: bxl`
      assert(.designToken == params("designToken"); "This design belongs to another browser");
      assert((params("picturePng") | type) == "string"; "The picture must be a PNG.");
      assert((params("picturePng") | startswith("iVBORw0KGgo")); "The picture must be a PNG.");
      assert((params("picturePng") | length) <= 200000; "The picture is too big.");
      .picturePng = params("picturePng");
    `,
  } satisfies OperationDeclaration;

  // Records that the request emails went out for this revision; the policy
  // then refuses emailPriceAsked and emailPriceAlert until the revision moves.
  @operation static markPriceAskEmailed = {
    base: 'transform',
    label: 'Note that the price request emails went out',
    params: { designToken: StringField },
    transformations: bxl`
      assert(.designToken == params("designToken"); "This design belongs to another browser");
      assert(.priceRequestedRevision == .revision; "Ask for this revision’s price first.");
      assert(OR(.priceAskEmailedRevision == null; .priceAskEmailedRevision != .revision); "We already emailed about this revision.");
      .priceAskEmailedRevision = .revision;
    `,
  } satisfies OperationDeclaration;

  // Shopper: "we got your price request", to the email they gave, on the
  // Resend key shared into this realm. A callApi can't check the design's
  // token, so the policy grant allows it only on a design asked about at its
  // current revision, with an email, not yet emailed for that revision.
  @operation static emailPriceAsked = {
    base: 'callApi',
    label: 'Email the shopper that we got their price request',
    params: {},
    method: 'POST',
    url: 'https://api.resend.com/emails',
    headers: { authorization: 'Bearer {{apiKey}}' },
    json: {
      from: realmConfig('senderEmail'),
      to: instance('contactEmail'),
      subject: instance('priceAskedEmailSubject'),
      text: instance('priceAskedEmailText'),
      html: instance('priceAskedEmailHtml'),
      attachments: instance('emailImages'),
    },
  } satisfies OperationDeclaration;

  // Shopper: tells the shop, at the realm's staffAlertEmail setting, that a
  // design waits for a price. Same policy limits as emailPriceAsked.
  @operation static emailPriceAlert = {
    base: 'callApi',
    label: 'Email the shop that a design waits for a price',
    params: {},
    method: 'POST',
    url: 'https://api.resend.com/emails',
    headers: { authorization: 'Bearer {{apiKey}}' },
    json: {
      from: realmConfig('senderEmail'),
      to: realmConfig('staffAlertEmail'),
      subject: instance('priceAlertEmailSubject'),
      text: instance('priceAlertEmailText'),
      html: instance('priceAlertEmailHtml'),
      attachments: instance('emailImages'),
    },
  } satisfies OperationDeclaration;

  // Staff only (no policy grant): "your price is ready", with the price saved
  // for this revision, sent from the price queue once the shop's copy is out.
  @operation static emailPriceReady = {
    base: 'callApi',
    label: 'Email the shopper that their price is ready',
    params: {},
    method: 'POST',
    url: 'https://api.resend.com/emails',
    headers: { authorization: 'Bearer {{apiKey}}' },
    json: {
      from: realmConfig('senderEmail'),
      to: instance('contactEmail'),
      subject: instance('priceReadyEmailSubject'),
      text: instance('priceReadyEmailText'),
      html: instance('priceReadyEmailHtml'),
      attachments: instance('emailImages'),
    },
  } satisfies OperationDeclaration;

  // Ties a design saved before the shopper had an account to that account.
  // Only the browser holding the design's token can.
  @operation static claim = {
    base: 'transform',
    params: { designToken: StringField, accountKey: StringField },
    transformations: bxl`
      assert(.designToken == params("designToken"); "This design belongs to another browser");
      .accountKey = params("accountKey");
    `,
  } satisfies OperationDeclaration;

  // Remove, Restore and Delete forever on the shopper's My account; only the
  // browser or account holding the design's token can.
  @operation static remove = {
    base: 'transform',
    params: { designToken: StringField, removedAt: StringField },
    transformations: bxl`
      assert(.designToken == params("designToken"); "This design belongs to another browser");
      .removedAt = params("removedAt");
    `,
  } satisfies OperationDeclaration;

  @operation static restore = {
    base: 'transform',
    params: { designToken: StringField },
    transformations: bxl`
      assert(.designToken == params("designToken"); "This design belongs to another browser");
      .removedAt = null;
    `,
  } satisfies OperationDeclaration;

  @operation static deleteForever = {
    base: 'transform',
    params: { designToken: StringField, deleteNow: StringField },
    transformations: bxl`
      assert(.designToken == params("designToken"); "This design belongs to another browser");
      .deleteNow = params("deleteNow");
    `,
  } satisfies OperationDeclaration;

  // the design's own SKU: its variant plus the design, e.g.
  // TCT-RR-WMN-0609-D7F3K9Q. Revisions live inside it; only the revision a
  // customer pays for is frozen on the order.
  @field designSku = contains(StringField, {
    computeVia: function (this: SignDesign) {
      let id = String(this.designId ?? '')
        .replace(/^d-/i, '')
        .replace(/[^a-z0-9]/gi, '')
        .toUpperCase();
      return this.variantSku && id ? `${this.variantSku}-D${id}` : null;
    },
  });

  @field cardTitle = contains(StringField, {
    computeVia: function (this: SignDesign) {
      return `${this.designId ?? 'Design'} · ${this.title ?? this.sku ?? 'sign'}`;
    },
  });

  @field priceAskedEmailSubject = contains(StringField, {
    computeVia: function (this: SignDesign) {
      return `We got your price request for ${signName(this)}`;
    },
  });
  @field priceAskedEmailText = contains(TextAreaField, {
    computeVia: function (this: SignDesign) {
      return emailText(priceAskedEmail(this));
    },
  });
  @field priceAskedEmailHtml = contains(TextAreaField, {
    computeVia: function (this: SignDesign) {
      return emailHtml(priceAskedEmail(this));
    },
  });
  @field priceAlertEmailSubject = contains(StringField, {
    computeVia: function (this: SignDesign) {
      return `New price request: ${signName(this)}, revision ${this.revision ?? ''}`;
    },
  });
  @field priceAlertEmailText = contains(TextAreaField, {
    computeVia: function (this: SignDesign) {
      return emailText(priceAlertEmail(this));
    },
  });
  @field priceAlertEmailHtml = contains(TextAreaField, {
    computeVia: function (this: SignDesign) {
      return emailHtml(priceAlertEmail(this));
    },
  });
  @field priceReadyEmailSubject = contains(StringField, {
    computeVia: function (this: SignDesign) {
      return `Your price is ready: ${dollars(this.priceCents ?? 0)}`;
    },
  });
  @field priceReadyEmailText = contains(TextAreaField, {
    computeVia: function (this: SignDesign) {
      return emailText(priceReadyEmail(this));
    },
  });
  @field priceReadyEmailHtml = contains(TextAreaField, {
    computeVia: function (this: SignDesign) {
      return emailHtml(priceReadyEmail(this));
    },
  });

  static isolated = DesignView;
  static embedded = DesignRow;
  static fitted = DesignRow;
}

// The content of each price email; SignDesign's …EmailText and …EmailHtml fields render it.
const signName = (d: SignDesign) => `${d.title || 'Custom'} sign`;
const textLines = (t?: string | null) =>
  (t ?? '')
    .split('\n')
    .map((l) => l.trim())
    .filter(Boolean);
const PICTURE_ID = 'sign';
// what the shopper asked about, in the order emails' summary panel: the sign's
// picture (when the browser drew one) and name, then its facts
const designSummary = (d: SignDesign): NonNullable<OrderEmail['summary']> => {
  let words = [...textLines(d.tactileText), ...textLines(d.visualText)].join(
    ' / ',
  );
  let rows: [string, string][] = [];
  if (d.widthIn && d.heightIn)
    rows.push(['Size', `${d.widthIn} × ${d.heightIn} in`]);
  if (words) rows.push(['Words', words]);
  if (d.logoSvg) rows.push(['Logo', 'Yes, yours']);
  rows.push(['Revision', String(d.revision ?? '')]);
  return {
    order: '',
    label: `Design ${d.designSku || d.designId || ''}`,
    items: [
      { text: signName(d), image: d.picturePng ? PICTURE_ID : undefined },
    ],
    rows,
  };
};
// the shopper's design on the live shop: its record's address (rec) and key open it on any device
const designHref = (d: SignDesign) => {
  let rec = d.id?.split('/').pop() ?? '';
  if (!d.designId || d.sku !== 'make-your-own' || !d.designToken || !rec)
    return liveHref('account');
  let url = new URL(pageHref(LIVE_REALM, 'make'));
  url.searchParams.set('design', d.designId);
  url.searchParams.set('rec', rec);
  url.searchParams.set('key', d.designToken);
  return url.href;
};
const linkNote =
  'Keep this email: its link opens your design. Anyone with the link can open it.';
const reachDesign = (d: SignDesign) =>
  `Quote design ${d.designSku || d.designId || ''} if you need to reach us.`;

function priceAskedEmail(d: SignDesign): OrderEmail {
  return {
    preview: 'We confirm the price, usually within one working day.',
    headline: 'We got your price request',
    paras: [
      `Thanks for asking us to price your ${signName(d)}. We check the design and confirm its price, usually within one working day, and email you when it is ready.`,
    ],
    summary: designSummary(d),
    button: { label: 'Open your design', href: designHref(d) },
    note: linkNote,
    footer: reachDesign(d),
  };
}

function priceAlertEmail(d: SignDesign): OrderEmail {
  return {
    preview: `${signName(d)} waits for a price.`,
    headline: 'New price request',
    paras: [
      `${d.contactEmail || 'A shopper'} asked us to price ${signName(d)}, revision ${d.revision ?? ''}. Price it from the design's page or the price queue in the back office.`,
    ],
    summary: designSummary(d),
    button: d.id ? { label: 'Open the design', href: d.id } : undefined,
    footer: 'Sent to the shop by the Tactile site.',
  };
}

function priceReadyEmail(d: SignDesign): OrderEmail {
  let amount = dollars(d.priceCents ?? 0);
  return {
    preview: `${amount} for your ${signName(d)}. Add it to your cart when you are ready.`,
    headline: `Your price is ready: ${amount}`,
    paras: [
      `We priced your ${signName(d)}: ${amount} a sign. Open your design to add it to your cart.`,
      ...(d.priceReason ? [d.priceReason] : []),
    ],
    summary: designSummary(d),
    button: { label: 'Add it to your cart', href: designHref(d) },
    note: linkNote,
    footer: reachDesign(d),
  };
}
