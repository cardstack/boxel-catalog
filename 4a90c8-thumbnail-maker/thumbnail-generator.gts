import {
  CardDef,
  Component,
  field,
  contains,
  containsMany,
  linksTo,
  linksToMany,
  realmURL,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import enumField from '@cardstack/base/enum';
import ImageDef from '@cardstack/base/image-file-def';
import { Button } from '@cardstack/pretui/components/button';
import { Switch } from '@cardstack/pretui/components/switch';
import NotebookPenIcon from '@cardstack/boxel-icons/notebook-pen';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { eq } from '@cardstack/boxel-ui/helpers';
import GenerateThumbnailCommand, {
  sizeOf,
} from './commands/generate-thumbnail';
import HtmlToThumbnailCommand from './commands/html-to-thumbnail';
import { ThumbnailEditor, composeThumbnail } from './thumbnail-editor';
import GenerateThumbnailForCardCommand from './commands/generate-thumbnail-for-card';
import PatchCardInstanceCommand from '@cardstack/boxel-host/tools/patch-card-instance';

/* @ts-expect-error import.meta is valid ESM */
const here: string = import.meta.url;

const EXPERIMENT = {
  module: new URL('./thumbnail-experiment', here).href,
  name: 'ThumbnailExperiment',
};

const FormatField = enumField(StringField, {
  options: [
    { value: 'youtube', label: 'YouTube 16:9' },
    { value: 'poster', label: 'Poster 2:3' },
    { value: 'tile', label: 'Tile 1:1' },
  ],
});

type Verdict = 'kept' | 'cut';

// Verdict ids are relative in a catalog copy of this card; compare them as full ids.
const fullId = (id: string, base?: string) => {
  try {
    return new URL(id, base).href;
  } catch {
    return id;
  }
};

// OpenRouter ids the one-shot LLM request accepts; the first is the default.
const MODELS = [
  { id: 'anthropic/claude-sonnet-4.6', label: 'Sonnet 4.6' },
  { id: 'anthropic/claude-opus-5.5', label: 'Opus 5.5' },
];

class Isolated extends Component<typeof ThumbnailGenerator> {
  @tracked safeZone = true;
  @tracked showCut = false;
  @tracked busy = ''; // what the brief is doing now, shown beside the buttons
  @tracked error = '';
  @tracked note = ''; // how the last Generate went
  @tracked llmModel = MODELS[0].id;

  get ctx() {
    let c: any = this.args.context;
    return c?.toolContext ?? c?.commandContext;
  }
  get canRun() {
    return this.canEdit && !!this.ctx && !this.busy;
  }

  generate = async () => {
    this.busy = 'Generating 6 variants…';
    this.error = '';
    this.note = '';
    try {
      let r: any = await new GenerateThumbnailCommand(this.ctx).execute({
        brief: this.args.model,
        count: 6,
        llmModel: this.llmModel,
      } as any);
      this.note = `Made ${r?.made ?? 0} of 6 with ${this.llmModel}.${r?.failed ? ` Missing: ${r.failed}` : ''}`;
    } catch (e: any) {
      this.error = e?.message ?? String(e);
    } finally {
      this.busy = '';
    }
  };

  // Re-brief from the source card (title, summary, the card(s) to show as screens), then generate 6.
  fromCard = async () => {
    let m = this.args.model;
    this.busy = 'Briefing from the source card, then generating 6…';
    this.error = '';
    this.note = '';
    try {
      let r: any = await new GenerateThumbnailForCardCommand(this.ctx).execute({
        card: m.source,
        brief: m,
        format: m.format,
        llmModel: this.llmModel,
      } as any);
      this.note = `Briefed from the card. Made ${r?.made ?? 0} of 6 with ${this.llmModel}.${r?.failed ? ` Missing: ${r.failed}` : ''}`;
    } catch (e: any) {
      this.error = e?.message ?? String(e);
    } finally {
      this.busy = '';
    }
  };

  // Set as thumbnail: compose the Editor with the source as target, which writes
  // the PNG beside the source and patches only its cardInfo.cardThumbnail.
  setThumbnail = async () => {
    let m: any = this.args.model;
    if (!m.source?.id || !m.studio?.id) return;
    this.busy = 'Setting the thumbnail…';
    this.error = '';
    try {
      await composeThumbnail(m.studio, this.ctx, {
        link: true,
        target: m.source,
      });
      this.note = `Thumbnail set on ${m.source.cardTitle ?? m.source.id}.`;
    } catch (e: any) {
      this.error = e?.message ?? String(e);
    } finally {
      this.busy = '';
    }
  };
  get canSetThumbnail() {
    let m: any = this.args.model;
    return this.canRun && !!m.source?.id && !!m.studio?.id;
  }
  get canFromCard() {
    return this.canRun && !!this.args.model.source?.id;
  }
  setModel = (e: Event) =>
    (this.llmModel = (e.target as HTMLSelectElement).value);

  // Keep also imports the variant into Thumbnail Editor and links it as this brief's studio.
  keep = async (row: { id: string; isKept: boolean; variant: any }) => {
    this.mark(row.id, 'kept');
    if (row.isKept || !row.variant?.html) return;
    this.busy = 'Opening in Thumbnail Editor…';
    this.error = '';
    try {
      let size = sizeOf(this.args.model.format);
      // An installed variant's HTML names its images relative to the variant's own file
      let html = String(row.variant.html).replace(
        /(["'(])(\.\.?\/[^"')]+)/g,
        (_m: string, open: string, path: string) =>
          open + new URL(path, row.id).href,
      );
      let r: any = await new HtmlToThumbnailCommand(this.ctx).execute({
        html,
        realm: this.realm,
        width: size.w,
        height: size.h,
        format: size.studio,
        name: row.id.split('/').pop(),
      } as any);
      // linksTo from an id alone: patch the relationship (the host reloads the brief)
      await new PatchCardInstanceCommand(this.ctx, {
        cardType: CardDef,
      } as any).execute({
        cardId: this.args.model.id,
        patch: { relationships: { studio: { links: { self: r.cardId } } } },
      } as any);
      let view: any = (this.args as any).viewCard;
      view?.(new URL(r.cardId), 'isolated');
    } catch (e: any) {
      this.error = e?.message ?? String(e);
    } finally {
      this.busy = '';
    }
  };

  get canEdit() {
    return this.args.canEdit !== false;
  }
  // The workspace this card is saved in: its variants are written and searched here.
  get realm(): string | undefined {
    return (this.args.model as any)[realmURL]?.href;
  }
  // Every experiment whose `brief` links here, searched live from the app.
  // Not a query-backed field: the server resolves those cross-realm on every
  // load, and that search times out (408) after 30s, holding the sheet empty.
  live = (this.args.context as any)?.getCards?.(
    this,
    () => ({
      filter: { on: EXPERIMENT, eq: { 'brief.id': this.args.model.id } },
      sort: [{ on: EXPERIMENT, by: 'title', direction: 'asc' }],
      page: { size: 60 },
    }),
    () => (this.realm ? [this.realm] : []),
    { isLive: true },
  );
  get variants(): any[] {
    return this.live?.instances ?? [];
  }
  get total() {
    return this.variants.length;
  }
  get cutCount() {
    return this.args.model.cut?.length ?? 0;
  }
  // One row per variant: its id, its verdict, and the true 160px box for its shape.
  get rows() {
    let m = this.args.model;
    let kept = new Set((m.kept ?? []).map((x) => fullId(x, m.id)));
    let cut = new Set((m.cut ?? []).map((x) => fullId(x, m.id)));
    return this.variants.map((v: any, i: number) => {
      let id = v?.id ?? '';
      let tall = v?.style === 'poster';
      // a tile brief's variants are 1:1 (stored with style 'youtube')
      let shape = tall ? 'tall' : m.format === 'tile' ? 'square' : 'wide';
      return {
        i,
        id,
        variant: v,
        Card: v?.constructor?.getComponent?.(v),
        tall,
        shape,
        isKept: kept.has(id),
        isCut: cut.has(id),
        hidden: cut.has(id) && !this.showCut,
      };
    });
  }

  // Writes the verdict straight onto the model: the sheet redraws at once and
  // the card autosaves behind it.
  mark = (id: string, verdict: Verdict) => {
    let m = this.args.model;
    let other: Verdict = verdict === 'kept' ? 'cut' : 'kept';
    let ids = (v: Verdict) => (m[v] ?? []).map((x) => fullId(x, m.id));
    let list = ids(verdict);
    m[verdict] = list.includes(id)
      ? list.filter((x) => x !== id)
      : [...list, id];
    m[other] = ids(other).filter((x) => x !== id);
  };
  setSafeZone = (v: boolean) => (this.safeZone = v);
  setShowCut = (v: boolean) => (this.showCut = v);

  <template>
    <article class='brief'>
      <header class='head'>
        <span class='kicker'>Thumbnail generator ·
          {{if @model.format @model.format 'youtube'}}</span>
        <h1>{{if @model.headline @model.headline 'Untitled thumbnail'}}</h1>
        {{#if @model.kicker}}<p class='kick'>{{@model.kicker}}</p>{{/if}}
        {{#if @model.subject}}<p class='subject'>{{@model.subject}}</p>{{/if}}
      </header>

      <section class='facts'>
        <div class='fact'>
          <h2>For</h2>
          {{#if @model.source}}
            <div class='source'><@fields.source @format='atom' /></div>
          {{else}}
            <p class='empty'>No source card.</p>
          {{/if}}
        </div>
        <div class='fact'>
          <h2>Moves</h2>
          {{#if @model.moves.length}}
            <ul class='moves'>
              {{#each @model.moves as |move|}}<li>{{move}}</li>{{/each}}
            </ul>
          {{else}}
            <p class='empty'>No moves yet.</p>
          {{/if}}
        </div>
        {{#if @model.photos.length}}
          <div class='fact'>
            <h2>Photos</h2>
            <div class='strip'><@fields.photos @format='atom' /></div>
          </div>
        {{/if}}
        {{#if @model.screens.length}}
          <div class='fact'>
            <h2>Screens</h2>
            <div class='strip'><@fields.screens @format='atom' /></div>
          </div>
        {{/if}}
      </section>

      <section class='sheet'>
        <div class='sheet-head'>
          <h2>Contact sheet · 160px
            <span class='count'>{{this.total}}</span></h2>
          <label class='toggle'>
            Model
            <select class='model' {{on 'change' this.setModel}}>
              {{#each MODELS as |opt|}}
                <option
                  value={{opt.id}}
                  selected={{if (eq opt.id this.llmModel) true false}}
                >{{opt.label}}</option>
              {{/each}}
            </select>
          </label>
          <Button
            @size='s'
            @disabled={{if this.canFromCard false true}}
            title='Re-brief from the source card, then generate 6'
            {{on 'click' this.fromCard}}
          >From card</Button>
          <Button
            @size='s'
            @disabled={{if this.canRun false true}}
            {{on 'click' this.generate}}
          >Generate 6</Button>
          <label class='toggle'>
            <Switch
              aria-label='Show the YouTube timestamp safe zone'
              @checked={{this.safeZone}}
              @onCheckedChange={{this.setSafeZone}}
            />
            Timestamp zone
          </label>
          <label class='toggle'>
            <Switch
              aria-label='Show cut variants'
              @checked={{this.showCut}}
              @onCheckedChange={{this.setShowCut}}
            />
            Show cut ({{this.cutCount}})
          </label>
        </div>
        {{#if this.busy}}<p
            class='status'
            role='status'
          >{{this.busy}}</p>{{/if}}
        {{#if this.note}}<p
            class='status'
            role='status'
          >{{this.note}}</p>{{/if}}
        {{#if this.error}}<p
            class='status error'
            role='alert'
          >{{this.error}}</p>{{/if}}
        {{#if @model.studio}}
          <div class='studio'>
            <span>Editor</span><@fields.studio @format='atom' />
            {{#if @model.source}}
              <Button
                @size='s'
                @disabled={{if this.canSetThumbnail false true}}
                {{on 'click' this.setThumbnail}}
              >Set as thumbnail</Button>
            {{/if}}
          </div>
        {{/if}}

        {{#if this.variants.length}}
          <ul class='tiles'>
            {{#each this.rows as |row|}}
              {{#let row.Card as |Variant|}}
                {{#unless row.hidden}}
                  <li
                    class='tile
                      {{if row.isCut "is-cut"}}
                      {{if row.isKept "is-kept"}}'
                  >
                    <div class='frame {{row.shape}}'>
                      <Variant @format='fitted' />
                      {{#if this.safeZone}}
                        {{#if (eq row.shape 'wide')}}
                          <span class='stamp' aria-hidden='true'>12:34</span>
                        {{/if}}
                      {{/if}}
                    </div>
                    <div class='verdict'>
                      <Button
                        @size='s'
                        @appearance={{if row.isKept 'filled' 'outlined'}}
                        @disabled={{if this.canEdit false true}}
                        aria-pressed={{if row.isKept 'true' 'false'}}
                        {{on 'click' (fn this.keep row)}}
                      >Keep</Button>
                      <Button
                        @size='s'
                        @appearance={{if row.isCut 'filled' 'plain'}}
                        @disabled={{if this.canEdit false true}}
                        aria-pressed={{if row.isCut 'true' 'false'}}
                        {{on 'click' (fn this.mark row.id 'cut')}}
                      >Cut</Button>
                    </div>
                  </li>
                {{/unless}}
              {{/let}}
            {{/each}}
          </ul>
        {{else}}
          {{#if this.live.isLoading}}
            <p class='empty'>Loading variants…</p>
          {{else}}
            <p class='empty'>No variants yet. A ThumbnailExperiment whose brief
              links here shows up on this sheet.</p>
          {{/if}}
        {{/if}}
      </section>
    </article>
    <style scoped>
      .brief {
        display: grid;
        gap: var(--boxel-sp-xl);
        max-width: 72rem;
        margin: 0 auto;
        padding: var(--boxel-sp-xl);
        color: var(--foreground);
        background-color: var(--background);
        min-height: 100%;
      }
      .kicker {
        font-family: var(--font-mono, var(--boxel-monospace-font-family));
        font-size: var(--boxel-font-size-xs);
        letter-spacing: var(--boxel-lsp-lg);
        text-transform: uppercase;
        color: var(--muted-foreground);
      }
      h1 {
        margin: var(--boxel-sp-4xs) 0 0;
        font-size: var(--boxel-font-size-2xl);
        line-height: 1.1;
      }
      .kick {
        margin: var(--boxel-sp-4xs) 0 0;
        font-weight: 600;
      }
      .subject {
        margin: var(--boxel-sp-4xs) 0 0;
        color: var(--muted-foreground);
      }
      h2 {
        margin: 0 0 var(--boxel-sp-xs);
        font-size: var(--boxel-font-size-sm);
        font-weight: 600;
        letter-spacing: var(--boxel-lsp-sm);
        text-transform: uppercase;
        color: var(--muted-foreground);
      }
      .facts {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(16rem, 1fr));
        gap: var(--boxel-sp-lg);
      }
      .moves {
        margin: 0;
        padding-left: var(--boxel-sp);
        display: grid;
        gap: var(--boxel-sp-4xs);
      }
      .strip {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-xxs);
        min-width: 0;
      }
      /* the field's own wrapper sits inside .strip: let it wrap, and keep long card titles in the column */
      .strip > :deep(*) {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-xxs);
        min-width: 0;
        max-width: 100%;
      }
      .strip > :deep(*) > * {
        min-width: 0;
        max-width: 100%;
      }
      .strip :deep(.atom-format) {
        max-width: 100%;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .empty {
        margin: 0;
        color: var(--muted-foreground);
      }
      .sheet-head {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-lg);
        margin-bottom: var(--boxel-sp);
      }
      .sheet-head h2 {
        margin: 0;
        margin-right: auto;
      }
      .count {
        color: var(--foreground);
        font-variant-numeric: tabular-nums;
      }
      .toggle {
        display: inline-flex;
        align-items: center;
        gap: var(--boxel-sp-xs);
        font-size: var(--boxel-font-size-sm);
      }
      .tiles {
        list-style: none;
        margin: 0;
        padding: 0;
        display: flex;
        flex-wrap: wrap;
        align-items: flex-end;
        gap: var(--boxel-sp-lg);
      }
      .tile {
        display: grid;
        gap: var(--boxel-sp-xxs);
        justify-items: start;
        transition: opacity 0.15s ease;
      }
      .tile.is-cut {
        opacity: 0.3;
      }
      /* True size: 160px is the YouTube sidebar width, so it stays px on purpose. */
      .frame {
        position: relative;
        overflow: hidden;
        container-type: size;
        border-radius: var(--boxel-border-radius-xs, 4px);
        outline: 2px solid transparent;
        outline-offset: 2px;
      }
      .frame.wide {
        width: 160px;
        height: 90px;
      }
      .frame.square {
        width: 120px;
        height: 120px;
      }
      .frame.tall {
        width: 107px;
        height: 160px;
      }
      .is-kept .frame {
        outline-color: var(--primary);
      }
      /* YouTube's duration badge at 160px: bottom-right, about 30×14. */
      .stamp {
        position: absolute;
        right: 4px;
        bottom: 4px;
        padding: 0 3px;
        border-radius: 2px;
        background-color: rgb(0 0 0 / 80%);
        color: #fff;
        font: 500 10px / 14px var(--boxel-font-family);
        pointer-events: none;
      }
      .status {
        margin: 0 0 var(--boxel-sp);
        font-size: var(--boxel-font-size-sm);
        color: var(--muted-foreground);
      }
      .status.error {
        color: var(--destructive, var(--boxel-danger));
      }
      .studio {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-xs);
        margin-bottom: var(--boxel-sp);
        font-size: var(--boxel-font-size-sm);
        color: var(--muted-foreground);
      }
      .model {
        font: inherit;
        padding: var(--boxel-sp-5xs) var(--boxel-sp-xs);
        border: 1px solid var(--border, var(--boxel-border-color));
        border-radius: var(--boxel-border-radius-sm, 0.25rem);
        background-color: var(--background);
        color: var(--foreground);
      }
      .verdict {
        display: flex;
        gap: var(--boxel-sp-4xs);
      }
    </style>
  </template>
}

// The kept thumbnail once there is one, else the brief's first photo, else its words.
class Fitted extends Component<typeof ThumbnailGenerator> {
  get image(): string | undefined {
    let m: any = this.args.model;
    return m.studio?.output?.url ?? m.photos?.[0]?.url;
  }
  <template>
    <div class='tile {{if this.image "has-image"}}'>
      {{#if this.image}}
        <img src={{this.image}} alt='' />
      {{/if}}
      <div class='meta'>
        <span class='name'>{{@model.cardTitle}}</span>
        <span class='kind'>Thumbnail Generator</span>
      </div>
    </div>
    <style scoped>
      .tile {
        display: flex;
        flex-direction: column;
        width: 100%;
        height: 100%;
        overflow: hidden;
        background-color: var(--card);
        color: var(--card-foreground);
      }
      img {
        flex: 1;
        min-width: 0;
        min-height: 0;
        width: 100%;
        object-fit: cover;
      }
      .meta {
        flex: none;
        display: grid;
        gap: var(--boxel-sp-5xs);
        min-width: 0;
        padding: var(--boxel-sp-xs);
      }
      .tile:not(.has-image) .meta {
        margin: auto 0;
      }
      .name {
        display: -webkit-box;
        -webkit-line-clamp: 2;
        -webkit-box-orient: vertical;
        overflow: hidden;
        font-size: var(--boxel-font-size-sm);
        font-weight: 600;
        line-height: 1.2;
        overflow-wrap: break-word;
      }
      .kind {
        overflow: hidden;
        font-size: var(--boxel-font-size-2xs);
        color: var(--muted-foreground);
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      /* short wide tiles: the picture on the left, the words on the right */
      @container fitted-card (max-height: 169px) and (min-width: 226px) {
        .tile {
          flex-direction: row;
          align-items: center;
        }
        img {
          flex: 0 0 40%;
          width: 40%;
          height: 100%;
        }
        .meta {
          flex: 1;
        }
      }
      /* too small for both: the words win */
      @container fitted-card (max-height: 169px) and (max-width: 225px) {
        img {
          display: none;
        }
        .meta {
          margin: auto 0;
        }
      }
      @container fitted-card (max-height: 64px) {
        .meta {
          padding-block: 0;
        }
        .name {
          -webkit-line-clamp: 1;
        }
        .kind {
          display: none;
        }
      }
    </style>
  </template>
}

export class ThumbnailGenerator extends CardDef {
  static displayName = 'Thumbnail Generator';
  static icon = NotebookPenIcon;

  @field source = linksTo(CardDef); // the card the thumbnail is for
  @field subject = contains(StringField);
  @field format = contains(FormatField); // youtube | poster | tile
  @field headline = contains(StringField);
  @field kicker = contains(StringField);
  @field photos = linksToMany(ImageDef); // real photos only
  @field screens = linksToMany(CardDef); // the cards to show; Generate captures each one's live render
  @field moves = containsMany(StringField);
  // Ids of variants the user kept or cut; the brief owns the verdict.
  @field kept = containsMany(StringField);
  @field cut = containsMany(StringField);
  // The Thumbnail Editor card made from the last kept variant.
  @field studio = linksTo(() => ThumbnailEditor);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: ThumbnailGenerator) {
      return this.headline || this.subject || 'Untitled thumbnail';
    },
  });

  static isolated = Isolated;
  static fitted = Fitted;
}
