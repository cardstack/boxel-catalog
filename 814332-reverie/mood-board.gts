import {
  CardDef,
  Component,
  field,
  contains,
  containsMany,
  linksTo,
  linksToMany,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import UrlField from '@cardstack/base/url';
import TextAreaField from '@cardstack/base/text-area';
import DateTimeField from '@cardstack/base/datetime';
import { Skill } from '@cardstack/base/skill';
import {
  operation,
  operations,
  params,
  instance,
  type OperationDeclaration,
} from '@cardstack/base/operations';
import BoardIcon from '@cardstack/boxel-icons/layout-board';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { htmlSafe } from '@ember/template';
import { tracked } from '@glimmer/tracking';
import { modifier } from 'ember-modifier';
import { FittedCard } from '@cardstack/boxel-ui/components';
import type {
  KanbanColumnConfig,
  KanbanPlacement,
} from '@cardstack/boxel-ui/components';
import { eq } from '@cardstack/boxel-ui/helpers';
import { Board } from '@cardstack/pretui/components/board';
import { Button } from '@cardstack/pretui/components/button';
import { Input } from '@cardstack/pretui/components/input';
// @ts-expect-error the host serves this module; the catalog type check has no declarations for it
import { motion, to, tween } from 'glimmer-motion';
import { isLiveRender } from '@cardstack/base/render-context';
import UseAiAssistantCommand from '@cardstack/boxel-host/tools/ai-assistant';
import { BoardGroup } from './fields/board-group';
import { BoardImage, ColourBar } from './board-image';
import { Story } from './story';
import {
  BOARD_IMAGE_PAGE,
  groupNameOf,
  hueOrder,
  ruleLines,
  safeColour,
} from './lib/reverie';
import { moveImage, sortImage } from './lib/actions';

const NEW = '__new';
const entrance = tween({ duration: 0.55, ease: [0.22, 1, 0.36, 1] });

function spectrumOf(images: (BoardImage | undefined)[]) {
  // card data: only checked hex values reach the style attribute
  let colours = images
    .flatMap((im) => [...(im?.mainColours ?? [])].map(safeColour))
    .filter((c): c is string => Boolean(c))
    .sort((a, b) => hueOrder(a) - hueOrder(b));
  return htmlSafe(
    colours.length
      ? `background: linear-gradient(90deg, ${colours
          .map(
            (c, i) =>
              `${c} ${(i / colours.length) * 100}% ${((i + 1) / colours.length) * 100}%`,
          )
          .join(', ')})`
      : '',
  );
}

class BoardView extends Component<typeof MoodBoard> {
  @tracked link = '';
  @tracked attaching = false;
  @tracked uploading = false;
  @tracked drafting = false;
  @tracked status: string | undefined;
  @tracked error: string | undefined;
  @tracked sorting = new Set<string>();
  private tried = new Set<string>();

  get b() {
    return this.args.model as MoodBoard;
  }
  get initial() {
    return isLiveRender() ? { opacity: 0, y: 14 } : false;
  }
  get images(): BoardImage[] {
    return [...(this.b.images ?? [])]
      .filter((im): im is BoardImage => Boolean(im))
      .sort((a, b) => (a.position ?? 0) - (b.position ?? 0));
  }
  get groups() {
    return [...(this.b.groups ?? [])].sort(
      (a, b) => (a.order ?? 0) - (b.order ?? 0),
    );
  }
  /** The group an image is in now: by key, so a renamed group keeps it. */
  groupNameFor = (im: BoardImage) => groupNameOf(im, this.b.groups ?? []);
  get unplaced() {
    return this.images.filter((im) => !this.groupNameFor(im));
  }
  get columns(): KanbanColumnConfig[] {
    let cols: KanbanColumnConfig[] = this.groups.map((g, i) => ({
      key: g.name,
      label: g.name,
      // card data: only a checked hex value reaches the column's style
      color: safeColour(g.colour) ?? null,
      wipLimit: null,
      collapsed: false,
      sortOrder: i + 1,
    })) as any;
    if (this.unplaced.length) {
      cols.unshift({
        key: NEW,
        label: 'Just added',
        color: null,
        wipLimit: null,
        collapsed: false,
        sortOrder: 0,
      } as any);
    }
    return cols;
  }
  get placements(): KanbanPlacement[] {
    return this.images.map((im, index) => ({
      columnId: this.groupNameFor(im) || NEW,
      index,
      sortOrder: im.position ?? index,
    })) as any;
  }
  get spectrum() {
    return spectrumOf(this.images);
  }
  get latest() {
    let ai = this.images.filter((im) => im.placedBy === 'ai' && im.lastMovedAt);
    return ai.sort(
      (a, b) =>
        new Date(b.lastMovedAt as any).getTime() -
        new Date(a.lastMovedAt as any).getTime(),
    )[0];
  }
  get rules() {
    return ruleLines(this.b.preferencesSkill?.instructions);
  }
  get topRules() {
    return this.rules.slice(0, 3);
  }
  get sortingFirstLine() {
    let text = this.b.sortingSkill?.instructions ?? '';
    return text.split('\n').find((l) => l.trim() && !l.startsWith('#')) ?? '';
  }
  get hideAttach() {
    return this.args.context?.canInvoke?.('attachImage', this.b) === false;
  }
  get sortingCount() {
    return this.sorting.size;
  }
  imageAt = (index: number) => this.images[index];
  get latestGroup() {
    return this.latest ? this.groupNameFor(this.latest) : '';
  }
  isLatestGroup = (g: string) => g === this.latestGroup;

  open = (card: CardDef | undefined) => {
    if (card)
      this.args.viewCard?.(card, 'isolated', {
        openCardInRightMostStack: true,
      });
  };
  openAt = (index: number) => this.open(this.images[index]);

  setLink = (v: string) => (this.link = v);

  attach = async (withLink: boolean) => {
    this.error = undefined;
    this.status = undefined;
    let url = withLink ? this.link.trim() : '';
    if (withLink && !/^https?:\/\//.test(url)) {
      this.error = 'Paste a link to an image that starts with https://';
      return;
    }
    if (withLink) this.attaching = true;
    else this.uploading = true;
    try {
      let created: any = await (operations(this.b) as any).attachImage({
        url: url || null,
        addedAt: new Date().toISOString(),
      });
      this.link = '';
      if (created?.id) {
        this.status = withLink
          ? 'Attached. It is open on the right while Reverie places it.'
          : 'Add the file and a title in the panel on the right.';
        this.args.viewCard?.(
          new URL(created.id) as any,
          withLink ? 'isolated' : 'edit',
          {
            openCardInRightMostStack: true,
          },
        );
      }
    } catch (e: any) {
      this.error = `Could not attach it: ${e?.message ?? e}`;
    } finally {
      this.attaching = false;
      this.uploading = false;
    }
  };

  /** Any image with no group yet gets sorted, once per visit. */
  autoSort = modifier((_el: Element, [images]: [BoardImage[]]) => {
    let toolContext = this.args.context?.toolContext;
    if (!toolContext || !isLiveRender()) return;
    for (let im of images) {
      // an image whose group is gone (renamed before keys, or deleted)
      // counts as new and gets placed again
      if (this.groupNameFor(im) || !im.imageUrl || this.tried.has(im.id))
        continue;
      this.tried.add(im.id);
      this.sorting = new Set([...this.sorting, im.id]);
      sortImage(toolContext, im, this.b)
        .then(() => {
          this.status = `Reverie put “${im.title || 'the new image'}” in ${this.groupNameFor(im)}.`;
        })
        .catch((e: any) => {
          this.error = `Reverie could not place “${im.title || 'an image'}”: ${e?.message ?? e}`;
        })
        .finally(() => {
          let next = new Set(this.sorting);
          next.delete(im.id);
          this.sorting = next;
        });
    }
  });

  /** A drag between columns is a move by the user; within a column, a reorder. */
  rearrange = async (next: KanbanPlacement[]) => {
    let toolContext = this.args.context?.toolContext;
    let images = this.images;
    this.error = undefined;
    for (let p of next as any[]) {
      let im = images[p.index];
      if (!im) continue;
      let to = p.columnId === NEW ? '' : p.columnId;
      if (to && to !== this.groupNameFor(im)) {
        try {
          let rule = await moveImage(toolContext, im, this.b, to);
          this.status = rule
            ? `Moved “${im.title}” to ${to}. New rule: “${rule}”`
            : `Moved “${im.title}” to ${to}.`;
        } catch (e: any) {
          this.error = `Could not move it: ${e?.message ?? e}`;
        }
      }
      if ((im.position ?? -1) !== p.sortOrder) im.position = p.sortOrder;
    }
  };

  moveLatest = async (group: string) => {
    let im = this.latest;
    if (!im) return;
    try {
      let rule = await moveImage(
        this.args.context?.toolContext,
        im,
        this.b,
        group,
      );
      this.status = rule ? `Moved. New rule: “${rule}”` : `Moved to ${group}.`;
    } catch (e: any) {
      this.error = `Could not move it: ${e?.message ?? e}`;
    }
  };

  draftFilm = async () => {
    let toolContext = this.args.context?.toolContext;
    if (!toolContext) return;
    this.drafting = true;
    try {
      // @ts-expect-error import.meta runs in the realm; the catalog type check compiles to CommonJS
      let skillCardId = new URL('./Skill/reverie-storyteller', import.meta.url)
        .href;
      await new UseAiAssistantCommand(toolContext as any).execute({
        roomId: 'new',
        roomName: `Reverie · a film from ${this.b.title}`,
        openRoom: true,
        skillCardIds: [skillCardId],
        attachedCards: [this.b],
        llmMode: 'act',
      } as any);
    } catch (e: any) {
      this.error = `Could not open the agent: ${e?.message ?? e}`;
    } finally {
      this.drafting = false;
    }
  };

  <template>
    <div class='cq'>
      <article class='board' {{this.autoSort this.images}}>
        <header
          class='board__head'
          {{motion
            initial=this.initial
            animate=(to opacity=1 y=0)
            transition=entrance
          }}
        >
          <p class='eyebrow'>
            Board ·
            {{this.images.length}}
            images ·
            {{this.groups.length}}
            groups
            <span class='sample'>Sample</span>
          </p>
          <h1 class='board__title'><@fields.title /></h1>
          <p class='board__purpose'><@fields.purpose /></p>
          <div
            class='spectrum'
            style={{this.spectrum}}
            role='img'
            aria-label='Every colour on this board, by hue'
          ></div>
        </header>

        <section class='attach' aria-label='Attach an image'>
          {{#unless this.hideAttach}}
            <div class='attach__row'>
              <label
                class='eyebrow attach__label'
                for='link-{{this.b.id}}'
              >Attach an image</label>
              <Input
                class='attach__input'
                @controlId='link-{{this.b.id}}'
                @type='url'
                @value={{this.link}}
                @placeholder='Paste a link to an image'
                @onInput={{this.setLink}}
              />
              <Button
                class='attach__go'
                @variant='primary'
                @size='l'
                @busy={{this.attaching}}
                @busyLabel='Attaching…'
                {{on 'click' (fn this.attach true)}}
              >Attach</Button>
              <Button
                class='attach__file'
                @appearance='outlined'
                @size='l'
                @busy={{this.uploading}}
                @busyLabel='Opening…'
                {{on 'click' (fn this.attach false)}}
              >Upload a file</Button>
            </div>
          {{/unless}}
          <div class='attach__status' role='status'>
            {{#if this.sortingCount}}
              <span>Reverie is placing
                {{this.sortingCount}}
                new image{{if (eq this.sortingCount 1) '' 's'}}…</span>
            {{else if this.status}}
              <span>{{this.status}}</span>
            {{else if this.latest}}
              <span>
                Last placed: “{{this.latest.title}}” in
                <strong>{{this.latestGroup}}</strong>{{#if this.latest.reason}}
                  —
                  {{this.latest.reason}}{{/if}}.
              </span>
            {{/if}}
            {{#if this.error}}<span
                class='err'
                role='alert'
              >{{this.error}}</span>{{/if}}
          </div>
          {{#if this.latest}}
            <div class='fix' role='group' aria-label='Move the last image'>
              <span class='eyebrow'>Wrong group? Move it to</span>
              {{#each this.groups as |g|}}
                {{#unless (this.isLatestGroup g.name)}}
                  <Button
                    @appearance='outlined'
                    @size='m'
                    {{on 'click' (fn this.moveLatest g.name)}}
                  >{{g.name}}</Button>
                {{/unless}}
              {{/each}}
            </div>
          {{/if}}
        </section>

        <section class='wall' aria-label='The board'>
          {{#if this.images.length}}
            <Board
              class='plane'
              @boardLabel={{this.b.title}}
              @columns={{this.columns}}
              @placements={{this.placements}}
              @cardSize='large-tile'
              @hideEmpty={{true}}
              @onChange={{this.rearrange}}
              @onOpen={{this.openAt}}
            >
              <:card as |placement|>
                {{#let (this.imageAt placement.index) as |im|}}
                  {{#if im}}
                    <div class='tile'>
                      <span class='tile__photo'>
                        {{#if im.imageUrl}}
                          <img
                            src={{im.imageUrl}}
                            alt={{im.title}}
                            draggable='false'
                          />
                        {{/if}}
                      </span>
                      <ColourBar @colours={{im.mainColours}} />
                      <span class='tile__body'>
                        <span class='tile__title'>{{im.title}}</span>
                        <span class='tile__by'>{{if
                            (eq im.placedBy 'me')
                            'You'
                            'Reverie'
                          }}</span>
                      </span>
                    </div>
                  {{/if}}
                {{/let}}
              </:card>
              <:ghost as |i|>
                {{#let (this.imageAt i) as |im|}}
                  <div class='tile tile--ghost'>
                    {{#if im.imageUrl}}<img src={{im.imageUrl}} alt='' />{{/if}}
                  </div>
                {{/let}}
              </:ghost>
            </Board>
            <p class='hint'><span class='hint__phone'>Swipe sideways for every
                group.
              </span>Drag an image to another group, or double-click it to open
              its notes. Every move you make teaches Reverie a rule.</p>
          {{else}}
            <div class='empty'>
              <p class='empty__title'>Nothing on this board yet.</p>
              <p>Attach an image above. It will be sorted by colour until you
                teach Reverie otherwise.</p>
            </div>
          {{/if}}
        </section>

        <aside class='mind' aria-label='What Reverie follows'>
          <h2 class='section-title'>What Reverie follows</h2>
          <div class='mind__block'>
            <p class='eyebrow'>Sorting skill</p>
            <p class='mind__skill'>{{this.b.sortingSkill.cardTitle}}</p>
            <p class='mind__line'>{{this.sortingFirstLine}}</p>
            {{#if this.b.sortingSkill}}
              <Button
                @appearance='outlined'
                @size='m'
                {{on 'click' (fn this.open this.b.sortingSkill)}}
              >Open the sorting skill</Button>
            {{/if}}
          </div>
          <div class='mind__block'>
            <p class='eyebrow'>Learned from you ·
              {{this.rules.length}}
              rules</p>
            {{#if this.topRules.length}}
              <ol class='rules'>
                {{#each this.topRules as |r|}}
                  <li>
                    <span class='rules__rule'>{{r.rule}}</span>
                    <span class='rules__by'>{{r.date}}{{#if r.taughtBy}}
                        ·
                        {{r.taughtBy}}{{/if}}</span>
                  </li>
                {{/each}}
              </ol>
            {{else}}
              <p class='mind__line'>Nothing learned yet. Move an image or edit
                its notes, and the rule appears here.</p>
            {{/if}}
            {{#if this.b.preferencesSkill}}
              <Button
                @appearance='outlined'
                @size='m'
                {{on 'click' (fn this.open this.b.preferencesSkill)}}
              >Read and edit every rule</Button>
            {{/if}}
          </div>
        </aside>

        <section class='films' aria-label='Films from this board'>
          <div class='films__head'>
            <h2 class='section-title'>Films from this board</h2>
            <Button
              @appearance='outlined'
              @size='l'
              @busy={{this.drafting}}
              @busyLabel='Opening the agent…'
              {{on 'click' this.draftFilm}}
            >Draft a film with the agent</Button>
          </div>
          {{#if this.b.stories.length}}
            <div class='films__list'>
              {{#each @fields.stories as |Film|}}
                <Film class='film-item' @format='embedded' />
              {{/each}}
            </div>
          {{else}}
            <p class='mind__line'>No films yet. Tell the agent what the story is
              about, and it writes the scenes.</p>
          {{/if}}
        </section>
      </article>
    </div>
    <style scoped>
      .cq {
        container-type: inline-size;
      }
      .board {
        display: grid;
        grid-template-columns: minmax(0, 1fr) 20rem;
        grid-template-areas:
          'head head'
          'attach attach'
          'wall wall'
          'films mind';
        gap: 28px 32px;
        padding: 32px clamp(16px, 4vw, 48px) 56px;
      }
      .board__head {
        grid-area: head;
        display: grid;
        gap: 12px;
      }
      .eyebrow {
        margin: 0;
        display: flex;
        gap: 10px;
        align-items: center;
        flex-wrap: wrap;
        font-family: var(--font-mono);
        font-size: 12px;
        letter-spacing: 0.16em;
        text-transform: uppercase;
        color: var(--muted-foreground);
      }
      .sample {
        padding: 2px 8px;
        border: 1px solid var(--muted-foreground);
        letter-spacing: 0.12em;
      }
      .board__title {
        font-size: clamp(3rem, 7.5vw, 6rem);
        font-style: italic;
      }
      .board__purpose {
        margin: 0;
        font-size: 1.1875rem;
        max-width: 52ch;
      }
      .spectrum {
        height: 14px;
        margin-top: 6px;
        background: var(--muted);
      }
      .attach {
        grid-area: attach;
        display: grid;
        gap: 10px;
        padding: 16px 0;
        border-top: 1px solid var(--border);
        border-bottom: 1px solid var(--border);
      }
      .attach__row {
        display: grid;
        grid-template-columns: auto minmax(0, 1fr) auto auto;
        gap: 12px;
        align-items: center;
      }
      .attach__input {
        --control-h: 44px;
      }
      .attach__go,
      .attach__file {
        min-height: 44px;
      }
      .attach__status {
        display: flex;
        gap: 14px;
        flex-wrap: wrap;
        min-height: 1.5em;
        font-size: 0.9375rem;
        color: var(--muted-foreground);
      }
      .attach__status strong {
        color: var(--foreground);
        font-weight: 600;
      }
      .err {
        color: var(--destructive);
      }
      .fix {
        display: flex;
        gap: 8px;
        flex-wrap: wrap;
        align-items: center;
      }
      .wall {
        grid-area: wall;
        display: grid;
        gap: 10px;
        min-width: 0;
        overflow: hidden;
      }
      /* the wall: groups as strips of prints on the dark, not boxed kanban lanes */
      .plane {
        height: 660px;
        --inset: transparent;
        --border: transparent;
        overflow-x: auto;
        overflow-y: hidden;
      }
      .tile {
        display: grid;
        grid-template-rows: minmax(0, 1fr) auto auto;
        height: 100%;
        background: var(--background);
        cursor: grab;
      }
      .tile__photo {
        display: block;
        min-height: 0;
        overflow: hidden;
        background: var(--canvas);
      }
      .tile__photo img {
        width: 100%;
        height: 100%;
        object-fit: cover;
        display: block;
        transition: transform 0.3s ease;
      }
      .tile__body {
        display: grid;
        gap: 2px;
        padding: 8px 10px 10px;
      }
      .tile__title {
        font-size: 0.875rem;
        line-height: 1.25;
        font-weight: 500;
      }
      .tile__by {
        font-family: var(--font-mono);
        font-size: 12px;
        letter-spacing: 0.08em;
        color: var(--muted-foreground);
      }
      .tile--ghost img {
        width: 100%;
        height: 100%;
        object-fit: cover;
      }
      @media (hover: hover) {
        .tile:hover .tile__photo img {
          transform: scale(1.03);
        }
      }
      @media (prefers-reduced-motion: reduce) {
        .tile__photo img {
          transition: none;
        }
      }
      .hint {
        margin: 0;
        font-size: 0.875rem;
        color: var(--muted-foreground);
      }
      .hint__phone {
        display: none;
      }
      .empty {
        display: grid;
        gap: 6px;
        padding: 40px 24px;
        border: 1px dashed var(--muted-foreground);
      }
      .empty p {
        margin: 0;
      }
      .empty__title {
        font-family: var(--font-serif);
        font-size: 2rem;
        font-style: italic;
      }
      .mind {
        grid-area: mind;
        display: grid;
        gap: 22px;
        align-content: start;
      }
      .section-title {
        font-size: 1.75rem;
      }
      .mind__block {
        display: grid;
        gap: 10px;
        justify-items: start;
        padding-top: 12px;
        border-top: 1px solid var(--border);
      }
      .mind__skill {
        margin: 0;
        font-family: var(--font-serif);
        font-size: 1.5rem;
        font-style: italic;
      }
      .mind__line {
        margin: 0;
        color: var(--muted-foreground);
        font-size: 0.9375rem;
      }
      .rules {
        margin: 0;
        padding: 0;
        list-style: none;
        display: grid;
        gap: 10px;
      }
      .rules li {
        display: grid;
        gap: 3px;
      }
      .rules__rule {
        font-size: 1rem;
      }
      .rules__by {
        font-family: var(--font-mono);
        font-size: 12px;
        letter-spacing: 0.04em;
        color: var(--muted-foreground);
      }
      .films {
        grid-area: films;
        display: grid;
        gap: 14px;
      }
      .films__head {
        display: flex;
        justify-content: space-between;
        align-items: center;
        gap: 16px;
        flex-wrap: wrap;
      }
      .films__list {
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(min(100%, 26rem), 1fr));
        gap: 12px;
      }
      @container (max-width: 900px) {
        .board {
          grid-template-columns: minmax(0, 1fr);
          grid-template-areas: 'head' 'attach' 'wall' 'mind' 'films';
        }
        .attach__row {
          grid-template-columns: minmax(0, 1fr) auto;
        }
        .attach__label {
          grid-column: 1 / -1;
        }
        .attach__input {
          grid-column: 1 / -1;
        }
        .hint__phone {
          display: inline;
          color: var(--foreground);
        }
        .plane {
          height: 600px;
          mask-image: linear-gradient(to right, black 82%, transparent);
        }
      }
    </style>
  </template>
}

function mosaicOf(board: MoodBoard) {
  return [...(board.images ?? [])]
    .filter((im) => im?.imageUrl)
    .slice(0, 5)
    .map((im) => ({ url: im!.imageUrl, alt: im!.title ?? '' }));
}

class BoardEmbedded extends Component<typeof MoodBoard> {
  get b() {
    return this.args.model as MoodBoard;
  }
  get mosaic() {
    return mosaicOf(this.b);
  }
  get spectrum() {
    return spectrumOf(this.b.images ?? []);
  }
  get groupNames() {
    return [...(this.b.groups ?? [])]
      .sort((a, b) => (a.order ?? 0) - (b.order ?? 0))
      .map((g) => g.name)
      .join(' · ');
  }
  get rulesCount() {
    return ruleLines(this.b.preferencesSkill?.instructions).length;
  }
  <template>
    <div class='be-cq'><div class='be'>
        <span class='be__mosaic m{{this.mosaic.length}}'>
          {{#each this.mosaic as |m|}}
            <img src={{m.url}} alt={{m.alt}} />
          {{else}}
            <span class='be__empty'>No images yet</span>
          {{/each}}
        </span>
        <span class='be__body'>
          <span class='be__eyebrow'>
            {{this.b.images.length}}
            images ·
            {{this.b.groups.length}}
            groups ·
            {{this.rulesCount}}
            {{if (eq this.rulesCount 1) 'rule' 'rules'}}
            learned
          </span>
          <span class='be__title'>{{this.b.title}}</span>
          <span class='be__purpose'>{{this.b.purpose}}</span>
          <span class='be__spectrum' style={{this.spectrum}}></span>
          <span class='be__groups'>{{this.groupNames}}</span>
        </span>
      </div></div>
    <style scoped>
      .be-cq {
        container-type: inline-size;
      }
      .be {
        display: grid;
        grid-template-columns: minmax(0, 1.1fr) minmax(0, 1fr);
        gap: 24px;
        padding: 12px;
        align-items: center;
      }
      .be__mosaic {
        display: grid;
        grid-template-columns: 2fr 1fr 1fr;
        grid-template-rows: 1fr 1fr;
        gap: 4px;
        aspect-ratio: 16 / 10;
        background: var(--canvas);
      }
      .be__mosaic img {
        width: 100%;
        height: 100%;
        object-fit: cover;
        display: block;
        min-height: 0;
      }
      .be__mosaic img:first-child {
        grid-row: 1 / 3;
      }
      .be__mosaic.m1 img:first-child {
        grid-column: 1 / -1;
      }
      .be__mosaic.m2 {
        grid-template-columns: 1fr 1fr;
        grid-template-rows: 1fr;
      }
      .be__mosaic.m2 img:first-child {
        grid-row: auto;
      }
      .be__mosaic.m3 {
        grid-template-columns: 2fr 1fr;
      }
      .be__mosaic.m4 {
        grid-template-columns: 2fr 1fr 1fr;
      }
      .be__mosaic.m4 img:last-child {
        grid-column: 2 / 4;
      }
      .be__empty {
        grid-column: 1 / -1;
        grid-row: 1 / -1;
        display: grid;
        place-items: center;
        font-size: 12px;
        color: var(--muted-foreground);
      }
      .be__body {
        display: grid;
        gap: 8px;
        min-width: 0;
      }
      .be__eyebrow,
      .be__groups {
        font-family: var(--font-mono);
        font-size: 12px;
        letter-spacing: 0.12em;
        text-transform: uppercase;
        color: var(--muted-foreground);
      }
      .be__title {
        font-family: var(--font-serif);
        font-style: italic;
        font-size: clamp(2rem, 4.5vw, 3rem);
        line-height: 1;
      }
      .be__purpose {
        font-size: 1rem;
      }
      .be__spectrum {
        display: block;
        height: 8px;
        background: var(--muted);
      }
      @container (max-width: 560px) {
        .be {
          grid-template-columns: minmax(0, 1fr);
        }
      }
    </style>
  </template>
}

class BoardFitted extends Component<typeof MoodBoard> {
  get b() {
    return this.args.model as MoodBoard;
  }
  get cover() {
    return mosaicOf(this.b)[0]?.url ?? null;
  }
  <template>
    <FittedCard class='bf' @imageUrl={{this.cover}} @imageAlt={{this.b.title}}>
      <:placeholder><BoardIcon width='24' height='24' /></:placeholder>
      <:eyebrow>Board</:eyebrow>
      <:title><span class='bf__title'>{{this.b.title}}</span></:title>
      <:subtitle>{{this.b.purpose}}</:subtitle>
      <:footer><span>{{this.b.images.length}} images</span><span
        >{{this.b.groups.length}} groups</span></:footer>
    </FittedCard>
    <style scoped>
      .bf__title {
        font-family: var(--font-serif);
        font-style: italic;
      }
    </style>
  </template>
}

export class MoodBoard extends CardDef {
  static displayName = 'Mood Board';
  static icon = BoardIcon;
  static prefersWideFormat = true;

  @field title = contains(StringField);
  @field purpose = contains(TextAreaField);
  @field groups = containsMany(BoardGroup);
  @field createdAt = contains(DateTimeField);
  @field lastSortedAt = contains(DateTimeField);
  @field sortingSkill = linksTo(Skill);
  @field preferencesSkill = linksTo(Skill);
  @field images = linksToMany(() => BoardImage, {
    query: {
      filter: { eq: { 'board.id': '$this.id' } },
      page: { size: BOARD_IMAGE_PAGE },
    },
  });
  @field stories = linksToMany(() => Story, {
    query: { filter: { eq: { 'board.id': '$this.id' } } },
  });

  @field cardTitle = contains(StringField, {
    computeVia: function (this: MoodBoard) {
      return this.cardInfo?.name || this.title || 'Untitled Mood Board';
    },
  });

  // The app's main action: a new image on this board. The card it mints links
  // back here, so the board's image query picks it up and Reverie sorts it.
  @operation static attachImage = {
    base: 'create',
    of: () => BoardImage,
    params: { url: UrlField, addedAt: DateTimeField },
    fill: {
      board: instance('id'),
      image: { url: params('url'), sourceMode: 'url' },
      addedAt: params('addedAt'),
    },
  } satisfies OperationDeclaration;

  static isolated = BoardView;
  static embedded = BoardEmbedded;
  static fitted = BoardFitted;
}
