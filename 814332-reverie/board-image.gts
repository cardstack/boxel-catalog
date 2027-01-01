import {
  CardDef,
  Component,
  field,
  contains,
  containsMany,
  linksTo,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import TextAreaField from '@cardstack/base/text-area';
import DateField from '@cardstack/base/date';
import DateTimeField from '@cardstack/base/datetime';
import ColorField from '@cardstack/base/color';
import enumField from '@cardstack/base/enum';
import ImageSourceField from '@cardstack/catalog/fields/image-source/image-source';
import PhotoIcon from '@cardstack/boxel-icons/photo';
import { on } from '@ember/modifier';
import { fn, get } from '@ember/helper';
import { htmlSafe } from '@ember/template';
import { tracked } from '@glimmer/tracking';
import GlimmerComponent from '@glimmer/component';
import { FittedCard } from '@cardstack/boxel-ui/components';
import { eq } from '@cardstack/boxel-ui/helpers';
import { Button } from '@cardstack/pretui/components/button';
import { Textarea } from '@cardstack/pretui/components/textarea';
import { motion, to, tween } from 'glimmer-motion';
import { isLiveRender } from '@cardstack/base/render-context';
import {
  colourName,
  formatDay,
  groupNameOf,
  hexToHsl,
  safeColour,
} from './lib/reverie';
import { draftAfterSave, moveImage, saveNotes, sortImage } from './lib/actions';
import { modifier } from 'ember-modifier';
import { MoodBoard } from './mood-board';

const entrance = tween({ duration: 0.55, ease: [0.22, 1, 0.36, 1] });

/** The image's colour bar: its main colours, the one mark every print carries. */
export class ColourBar extends GlimmerComponent<{
  Args: {
    colours: string[] | readonly string[] | undefined | null;
    labelled?: boolean;
  };
}> {
  get items() {
    return [...(this.args.colours ?? [])].map((hex: string) => ({
      hex,
      name: colourName(hex),
      style: htmlSafeBg(hex),
    }));
  }
  // a screen reader hears the colours by name, once, on the whole strip
  get label() {
    let names = this.items.map((c) => c.name).filter((n) => n !== 'unknown');
    return names.length ? `Main colours: ${names.join(', ')}` : 'Main colours';
  }
  <template>
    <span
      class='bar {{if @labelled "bar--labelled"}}'
      role='img'
      aria-label={{this.label}}
    >
      {{#each this.items as |c|}}
        <span class='bar__c' style={{c.style}}>
          {{#if @labelled}}
            <span class='bar__name'>{{c.name}}</span>
            <span class='bar__hex'>{{c.hex}}</span>
          {{/if}}
        </span>
      {{/each}}
    </span>
    <style scoped>
      .bar {
        display: flex;
        height: 6px;
        width: 100%;
      }
      .bar__c {
        flex: 1;
        background: var(--c);
      }
      .bar--labelled {
        height: auto;
        gap: 2px;
      }
      .bar--labelled .bar__c {
        display: grid;
        gap: 2px;
        padding: 34px 10px 8px;
        font-family: var(--font-mono);
        font-size: 12px;
        letter-spacing: 0.06em;
        color: var(--c-ink);
      }
    </style>
  </template>
}

function htmlSafeBg(hex: string) {
  // the swatch is card data, so only a checked hex value reaches the style;
  // anything else shows the theme's muted well instead
  let safe = safeColour(hex);
  let light = safe && safe.length === 7 ? hexToHsl(safe)[2] > 0.55 : false;
  return htmlSafe(
    `--c:${safe ?? 'var(--muted)'};--c-ink:${light ? 'var(--background)' : 'var(--foreground)'}`,
  );
}

class ImageView extends Component<typeof BoardImage> {
  @tracked draft: string | undefined;
  @tracked saving = false;
  @tracked moving: string | undefined;
  @tracked message: string | undefined;
  @tracked error: string | undefined;

  get im() {
    return this.args.model as BoardImage;
  }
  get initial() {
    return isLiveRender() ? { opacity: 0, y: 14 } : false;
  }
  get notesValue() {
    return this.draft ?? this.im.notes ?? '';
  }
  get notesChanged() {
    return this.draft !== undefined && this.draft !== (this.im.notes ?? '');
  }
  get groups() {
    return (this.im.board?.groups ?? []).map((g) => g.name).filter(Boolean);
  }
  get placedByMe() {
    return this.im.placedBy === 'me';
  }
  get details() {
    let rows: [string, string][] = [];
    if (this.im.takenOn)
      rows.push(['Taken', formatDay(this.im.takenOn as any)]);
    if (this.im.place) rows.push(['Place', this.im.place]);
    if (this.im.people?.length)
      rows.push(['People', this.im.people.join(', ')]);
    if (this.im.tags?.length) rows.push(['Tags', this.im.tags.join(' · ')]);
    if (this.im.addedAt)
      rows.push(['Added', formatDay(this.im.addedAt as any)]);
    return rows;
  }
  get canWrite() {
    return Boolean(this.args.context?.toolContext);
  }
  /** The group it is in now: found by key, so a rename doesn't lose it. */
  get groupName() {
    return groupNameOf(this.im, this.im.board?.groups);
  }
  isHere = (g: string) => g === this.groupName;

  /** The board's films that use this image in any scene. */
  get stories() {
    let id = this.im.id;
    return [...(this.im.board?.stories ?? [])].filter((st: any) =>
      (st?.scenes ?? []).some((sc: any) =>
        (sc?.images ?? []).some((i: any) => i?.id === id),
      ),
    );
  }
  openCard = (card: any) => {
    if (card)
      this.args.viewCard?.(card, 'isolated', {
        openCardInRightMostStack: true,
      });
  };

  @tracked placing = false;
  private tried = false;

  /** A new image opened beside its board places itself, once. */
  autoSort = modifier(() => {
    let toolContext = this.args.context?.toolContext;
    let im = this.im;
    if (this.tried || !toolContext || !isLiveRender()) return;
    if (this.groupName || !im.imageUrl || !im.board) return;
    this.tried = true;
    this.placing = true;
    sortImage(toolContext, im, im.board)
      .then((placed) => {
        if (placed)
          this.message = `Reverie put it in ${this.groupName}${im.reason ? `: ${im.reason}` : '.'}`;
      })
      .catch(
        (e: any) =>
          (this.error = `Reverie could not place it: ${e?.message ?? e}`),
      )
      .finally(() => (this.placing = false));
  });

  setDraft = (v: string) => (this.draft = v);

  save = async () => {
    let toolContext = this.args.context?.toolContext;
    this.saving = true;
    this.error = undefined;
    this.message = undefined;
    // what was typed after pressing save stays in the box, to save next
    let submitted = this.notesValue;
    try {
      let out = await saveNotes(toolContext, this.im, this.im.board, submitted);
      this.draft = draftAfterSave(this.draft, submitted);
      this.message = [
        out.moved
          ? `Reverie moved it to ${this.groupName}.`
          : 'Saved. Reverie read the note.',
        out.rule ? `New rule: “${out.rule}”` : '',
      ]
        .filter(Boolean)
        .join(' ');
    } catch (e: any) {
      this.error = `Could not save: ${e?.message ?? e}`;
    } finally {
      this.saving = false;
    }
  };

  moveTo = async (group: string) => {
    let toolContext = this.args.context?.toolContext;
    this.moving = group;
    this.error = undefined;
    this.message = undefined;
    try {
      let rule = await moveImage(toolContext, this.im, this.im.board, group);
      this.message = rule ? `Moved. New rule: “${rule}”` : `Moved to ${group}.`;
    } catch (e: any) {
      this.error = `Could not move it: ${e?.message ?? e}`;
    } finally {
      this.moving = undefined;
    }
  };

  openBoard = () => {
    let b = this.im.board;
    if (b)
      this.args.viewCard?.(b, 'isolated', { openCardInRightMostStack: true });
  };

  <template>
    <div class='cq'>
      <article class='img' {{this.autoSort}}>
        <figure class='img__print'>
          {{#if this.im.imageUrl}}
            <img src={{this.im.imageUrl}} alt={{this.im.title}} />
          {{else}}
            <span class='img__empty'>
              No image yet. Edit this card to paste a link or upload a file.
            </span>
          {{/if}}
          <ColourBar @colours={{this.im.mainColours}} @labelled={{true}} />
        </figure>

        <section
          class='img__side'
          {{motion
            initial=this.initial
            animate=(to opacity=1 y=0)
            transition=entrance
          }}
        >
          <p class='eyebrow'>
            Image
            {{#if this.im.board}}
              · on
              <Button
                class='inline-link'
                @appearance='link'
                @size='s'
                {{on 'click' this.openBoard}}
              >{{this.im.board.title}}</Button>
            {{/if}}
          </p>
          <h1 class='img__title'><@fields.title /></h1>

          <div class='img__where'>
            {{#if this.groupName}}
              <p class='where'>
                In
                <strong>{{this.groupName}}</strong>
                <span class='where__why'>
                  {{#if this.placedByMe}}
                    You put it here.
                  {{else if this.im.reason}}
                    Reverie:
                    {{this.im.reason}}
                  {{/if}}
                </span>
              </p>
            {{else if this.placing}}
              <p class='where' role='status'>Reverie is placing it…</p>
            {{else}}
              <p class='where'>Not placed yet. Reverie places it once it has an
                image.</p>
            {{/if}}
            {{#if this.groups.length}}
              <div class='moves' role='group' aria-label='Move to a group'>
                <span class='eyebrow'>Move to</span>
                {{#each this.groups as |g|}}
                  <Button
                    class='chip {{if (this.isHere g) "is-here"}}'
                    @appearance={{if (this.isHere g) 'filled' 'outlined'}}
                    @size='m'
                    @disabled={{this.isHere g}}
                    @busy={{eq this.moving g}}
                    @busyLabel='Moving…'
                    {{on 'click' (fn this.moveTo g)}}
                  >{{g}}</Button>
                {{/each}}
              </div>
            {{/if}}
          </div>

          <div class='notes'>
            <label class='eyebrow' for='notes-{{this.im.id}}'>
              Notes · what Reverie can’t see in the picture
            </label>
            <Textarea
              class='notes__box'
              @controlId='notes-{{this.im.id}}'
              @value={{this.notesValue}}
              @placeholder='When, where, who, why it matters. “From my birthday party in 2025.”'
              @onInput={{this.setDraft}}
            />
            <div class='notes__row'>
              <Button
                class='save'
                @variant='primary'
                @size='l'
                @busy={{this.saving}}
                @busyLabel='Reverie is reading…'
                @disabled={{if this.notesChanged false true}}
                {{on 'click' this.save}}
              >Save notes</Button>
              {{#if this.message}}<p
                  class='msg'
                  role='status'
                >{{this.message}}</p>{{/if}}
              {{#if this.error}}<p
                  class='err'
                  role='alert'
                >{{this.error}}</p>{{/if}}
            </div>
          </div>

          <div class='in-films'>
            <p class='eyebrow'>In films</p>
            {{#if this.stories.length}}
              <div class='in-films__list'>
                {{#each this.stories as |st|}}
                  <Button
                    @appearance='outlined'
                    @size='m'
                    {{on 'click' (fn this.openCard st)}}
                  >{{st.title}}</Button>
                {{/each}}
              </div>
            {{else}}
              <p class='where__why'>Not in a film yet. Ask the agent for one
                from the board.</p>
            {{/if}}
          </div>

          {{#if this.details.length}}
            <dl class='details'>
              {{#each this.details as |row|}}
                <div class='row'><dt>{{get row 0}}</dt><dd>{{get
                      row
                      1
                    }}</dd></div>
              {{/each}}
            </dl>
          {{/if}}
        </section>
      </article>
    </div>
    <style scoped>
      .cq {
        container-type: inline-size;
      }
      .img {
        display: grid;
        grid-template-columns: minmax(0, 1.25fr) minmax(0, 1fr);
        gap: 40px;
        padding: 32px clamp(16px, 4vw, 48px) 56px;
        align-items: start;
      }
      .img__print {
        margin: 0;
        display: grid;
        gap: 0;
        background: var(--canvas);
      }
      .img__print img {
        width: 100%;
        max-height: 76vh;
        object-fit: contain;
        display: block;
        background: var(--canvas);
      }
      .img__empty {
        display: grid;
        place-items: center;
        aspect-ratio: 4 / 3;
        padding: 24px;
        text-align: center;
        border: 1px dashed var(--muted-foreground);
        color: var(--muted-foreground);
      }
      .img__side {
        display: grid;
        gap: 22px;
        align-content: start;
      }
      .eyebrow {
        margin: 0;
        display: flex;
        flex-wrap: wrap;
        gap: 6px;
        align-items: baseline;
        font-family: var(--font-mono);
        font-size: 12px;
        letter-spacing: 0.16em;
        text-transform: uppercase;
        color: var(--muted-foreground);
      }
      .img__title {
        font-size: clamp(2.5rem, 5.5vw, 4.25rem);
        font-style: italic;
      }
      .img__where {
        display: grid;
        gap: 12px;
        padding-top: 14px;
        border-top: 1px solid var(--border);
      }
      .where {
        margin: 0;
        font-size: 1.125rem;
        display: flex;
        gap: 10px;
        flex-wrap: wrap;
        align-items: baseline;
      }
      .where strong {
        font-family: var(--font-serif);
        font-size: 1.75rem;
        font-weight: 400;
        font-style: italic;
      }
      .where__why {
        color: var(--muted-foreground);
        font-size: 0.9375rem;
      }
      .moves {
        display: flex;
        flex-wrap: wrap;
        gap: 8px;
        align-items: center;
      }
      .chip {
        min-height: 36px;
      }
      .notes {
        display: grid;
        gap: 10px;
      }
      /* the textarea reads its face from the theme's --field and --input */
      .notes__box {
        --field: var(--inset);
        --input: var(--border);
        min-height: 9rem;
      }
      .notes__row {
        display: flex;
        gap: 14px;
        align-items: center;
        flex-wrap: wrap;
      }
      .save {
        min-height: 44px;
      }
      .msg,
      .err {
        margin: 0;
        font-size: 0.9375rem;
      }
      .msg {
        color: var(--foreground);
      }
      .err {
        color: var(--destructive);
      }
      .details {
        margin: 0;
        display: grid;
      }
      .in-films {
        display: grid;
        gap: 8px;
      }
      .in-films__list {
        display: flex;
        flex-wrap: wrap;
        gap: 8px;
      }
      .row {
        display: grid;
        grid-template-columns: 6rem minmax(0, 1fr);
        gap: 12px;
        padding: 9px 0;
        border-top: 1px solid var(--border);
      }
      dt {
        font-family: var(--font-mono);
        font-size: 12px;
        letter-spacing: 0.1em;
        text-transform: uppercase;
        color: var(--muted-foreground);
        padding-top: 3px;
      }
      dd {
        margin: 0;
      }
      @container (max-width: 760px) {
        .img {
          grid-template-columns: minmax(0, 1fr);
          gap: 24px;
        }
      }
    </style>
  </template>
}

class ImageEmbedded extends Component<typeof BoardImage> {
  get im() {
    return this.args.model as BoardImage;
  }
  get groupName() {
    return groupNameOf(this.im, this.im.board?.groups);
  }
  <template>
    <div class='ie'>
      <span class='ie__photo'>
        {{#if this.im.imageUrl}}
          <img src={{this.im.imageUrl}} alt={{this.im.title}} />
        {{else}}
          <span class='ie__empty'>No image yet</span>
        {{/if}}
        <ColourBar @colours={{this.im.mainColours}} />
      </span>
      <span class='ie__body'>
        <span class='ie__title'>{{this.im.title}}</span>
        <span class='ie__where'>
          {{#if this.groupName}}{{this.groupName}}
            ·
            {{if
              (eq this.im.placedBy 'me')
              'placed by you'
              'placed by Reverie'
            }}{{else}}Not placed yet{{/if}}
        </span>
        {{#if this.im.notes}}<span
            class='ie__notes'
          >{{this.im.notes}}</span>{{/if}}
      </span>
    </div>
    <style scoped>
      .ie {
        display: grid;
        grid-template-columns: 112px minmax(0, 1fr);
        gap: 14px;
        padding: 10px;
        align-items: start;
      }
      .ie__photo {
        display: grid;
        background: var(--canvas);
      }
      .ie__photo img {
        width: 100%;
        aspect-ratio: 1;
        object-fit: cover;
        display: block;
      }
      .ie__empty {
        aspect-ratio: 1;
        display: grid;
        place-items: center;
        font-size: 12px;
        color: var(--muted-foreground);
        border: 1px dashed var(--muted-foreground);
      }
      .ie__body {
        display: grid;
        gap: 4px;
        min-width: 0;
      }
      .ie__title {
        font-family: var(--font-serif);
        font-style: italic;
        font-size: 1.5rem;
        line-height: 1.1;
      }
      .ie__where {
        font-family: var(--font-mono);
        font-size: 12px;
        letter-spacing: 0.06em;
        color: var(--muted-foreground);
      }
      .ie__notes {
        font-size: 0.875rem;
        overflow: hidden;
        display: -webkit-box;
        -webkit-line-clamp: 3;
        -webkit-box-orient: vertical;
      }
    </style>
  </template>
}

class ImageFitted extends Component<typeof BoardImage> {
  get im() {
    return this.args.model as BoardImage;
  }
  get groupName() {
    return groupNameOf(this.im, this.im.board?.groups);
  }
  <template>
    <FittedCard
      class='imf'
      @imageUrl={{this.im.imageUrl}}
      @imageAlt={{this.im.title}}
    >
      <:placeholder><PhotoIcon width='24' height='24' /></:placeholder>
      <:eyebrow>{{if this.groupName this.groupName 'Not placed yet'}}</:eyebrow>
      <:title><span class='imf__title'>{{this.im.title}}</span></:title>
      <:subtitle>{{this.im.notes}}</:subtitle>
      <:footer><span class='imf__bar'><ColourBar
            @colours={{this.im.mainColours}}
          /></span></:footer>
    </FittedCard>
    <style scoped>
      .imf__title {
        font-family: var(--font-serif);
        font-style: italic;
      }
      .imf__bar {
        display: block;
        width: 100%;
      }
    </style>
  </template>
}

export class BoardImage extends CardDef {
  static displayName = 'Image';
  static icon = PhotoIcon;
  static prefersWideFormat = true;

  @field title = contains(StringField);
  @field image = contains(ImageSourceField);
  @field notes = contains(TextAreaField);
  @field takenOn = contains(DateField);
  @field place = contains(StringField);
  @field people = containsMany(StringField);
  @field tags = containsMany(StringField);
  @field mainColours = containsMany(ColorField);
  @field group = contains(StringField);
  // the key of the group it is in: survives the group being renamed
  @field groupKey = contains(StringField);
  @field position = contains(NumberField);
  @field placedBy = contains(enumField(StringField, { options: ['ai', 'me'] }));
  @field aiGroup = contains(StringField);
  @field reason = contains(StringField);
  @field lessonFor = contains(StringField);
  @field addedAt = contains(DateTimeField);
  @field lastMovedAt = contains(DateTimeField);
  @field board = linksTo(() => MoodBoard);

  @field imageUrl = contains(StringField, {
    computeVia: function (this: BoardImage) {
      return this.image?.resolvedUrl || '';
    },
  });

  @field cardTitle = contains(StringField, {
    computeVia: function (this: BoardImage) {
      return this.cardInfo?.name || this.title || 'Untitled Image';
    },
  });

  static isolated = ImageView;
  static embedded = ImageEmbedded;
  static fitted = ImageFitted;
}
