import {
  CardDef,
  FieldDef,
  Component,
  field,
  contains,
  containsMany,
  linksTo,
  linksToMany,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import TextAreaField from '@cardstack/base/text-area';
import DateTimeField from '@cardstack/base/datetime';
import enumField from '@cardstack/base/enum';
import FilmIcon from '@cardstack/boxel-icons/movie';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { cached, tracked } from '@glimmer/tracking';
import { FittedCard } from '@cardstack/boxel-ui/components';
import { eq } from '@cardstack/boxel-ui/helpers';
import { Button } from '@cardstack/pretui/components/button';
// @ts-expect-error the host serves this module; the catalog type check has no declarations for it
import { motion, to, tween } from 'glimmer-motion';
import { isLiveRender } from '@cardstack/base/render-context';
import UseAiAssistantCommand from '@cardstack/boxel-host/tools/ai-assistant';
import { FilmPlayer, type FilmData } from './components/film-player';
import { timecode } from './lib/reverie';
import { BoardImage } from './board-image';
import { MoodBoard } from './mood-board';
import { Move, settingsOf } from './move';

// A story is scene data the agent writes; it plays as a film.

export class Scene extends FieldDef {
  static displayName = 'Scene';
  @field order = contains(NumberField);
  @field caption = contains(StringField);
  @field images = linksToMany(() => BoardImage);
  @field move = linksTo(() => Move);
  @field duration = contains(NumberField);
  @field note = contains(StringField);
}

export function filmOf(story: Story): FilmData {
  let scenes = [...(story.scenes ?? [])].sort(
    (a, b) => (a.order ?? 0) - (b.order ?? 0),
  );
  return {
    title: story.title,
    subtitle: story.board?.title ? `${story.board.title}` : '',
    endLine: 'Reverie',
    scenes: scenes.map((sc) => ({
      caption: sc.caption,
      moveName: sc.move?.name ?? null,
      duration: sc.duration ?? 4,
      settings: settingsOf(sc.move),
      images: (sc.images ?? []).map((im) => ({
        url: im?.imageUrl || null,
        alt: im?.title || '',
      })),
    })),
  };
}

function totalOf(story: Story) {
  let body = (story.scenes ?? []).reduce(
    (n, s) => n + Math.max(2, s.duration ?? 4),
    0,
  );
  return body ? body + 2.8 + 2.4 : 0;
}

function posterOf(story: Story): string | null {
  let first = [...(story.scenes ?? [])].sort(
    (a, b) => (a.order ?? 0) - (b.order ?? 0),
  )[0];
  return first?.images?.find((im) => im?.imageUrl)?.imageUrl ?? null;
}

const entrance = tween({ duration: 0.55, ease: [0.22, 1, 0.36, 1] });

class StoryView extends Component<typeof Story> {
  @tracked asking = false;
  @tracked error: string | undefined;

  get s() {
    return this.args.model as Story;
  }
  @cached
  get film() {
    return filmOf(this.s);
  }
  get initial() {
    return isLiveRender() ? { opacity: 0, y: 14 } : false;
  }
  get sortedScenes() {
    return [...(this.s.scenes ?? [])].sort(
      (a, b) => (a.order ?? 0) - (b.order ?? 0),
    );
  }
  get runtime() {
    return timecode(totalOf(this.s));
  }
  get agentMoves() {
    let seen = new Set<string>();
    return this.sortedScenes
      .map((sc) => sc.move)
      .filter((m): m is Move => {
        if (!m || m.madeBy !== 'agent' || seen.has(m.id)) return false;
        seen.add(m.id);
        return true;
      });
  }
  sceneNo = (i: number) => String(i + 1).padStart(2, '0');

  open = (card: CardDef | undefined) => {
    if (card)
      this.args.viewCard?.(card, 'isolated', {
        openCardInRightMostStack: true,
      });
  };

  askAgent = async () => {
    let toolContext = this.args.context?.toolContext;
    if (!toolContext) return;
    this.asking = true;
    this.error = undefined;
    try {
      // @ts-expect-error import.meta runs in the realm; the catalog type check compiles to CommonJS
      let skillCardId = new URL('./Skill/reverie-storyteller', import.meta.url)
        .href;
      let attached: CardDef[] = [this.s];
      if (this.s.board) attached.push(this.s.board);
      await new UseAiAssistantCommand(toolContext as any).execute({
        roomId: 'new',
        roomName: `Reverie · ${this.s.title}`,
        openRoom: true,
        skillCardIds: [skillCardId],
        attachedCards: attached,
        llmMode: 'act',
      } as any);
    } catch (e: any) {
      this.error = `Could not open the agent: ${e?.message ?? e}`;
    } finally {
      this.asking = false;
    }
  };

  <template>
    <div class='cq'>
      <article class='story'>
        <header
          class='story__head'
          {{motion
            initial=this.initial
            animate=(to opacity=1 y=0)
            transition=entrance
          }}
        >
          <p class='eyebrow'>
            Film ·
            {{this.sortedScenes.length}}
            scenes ·
            {{this.runtime}}
            {{#if (eq this.s.status 'draft')}}<span
                class='draft'
              >Draft</span>{{/if}}
          </p>
          <h1 class='story__title'><@fields.title /></h1>
          {{#if this.s.board}}
            <p class='story__from'>
              From the board
              <Button
                class='inline-link'
                @appearance='link'
                @size='m'
                {{on 'click' (fn this.open this.s.board)}}
              >{{this.s.board.title}}</Button>
            </p>
          {{/if}}
        </header>

        <section class='story__film' aria-label='Film'>
          <FilmPlayer @film={{this.film}} @filmId={{this.s.id}} />
        </section>

        <aside class='story__asked'>
          <p class='eyebrow'>What the agent was asked</p>
          <blockquote>“{{this.s.instruction}}”</blockquote>
          {{#if this.s.summary}}<p
              class='story__summary'
            >{{this.s.summary}}</p>{{/if}}
          <Button
            class='ask'
            @variant='primary'
            @size='l'
            @busy={{this.asking}}
            @busyLabel='Opening the agent…'
            {{on 'click' this.askAgent}}
          >Ask the agent to change it</Button>
          {{#if this.error}}<p
              class='error'
              role='alert'
            >{{this.error}}</p>{{/if}}
        </aside>

        <section class='story__scenes'>
          <h2 class='section-title'>Scenes</h2>
          <ol class='scenes'>
            {{#each this.sortedScenes as |sc i|}}
              <li class='scene'>
                <span class='scene__no'>SC {{this.sceneNo i}}</span>
                <span class='scene__images'>
                  {{#each sc.images as |im|}}
                    {{#if im.imageUrl}}
                      <img src={{im.imageUrl}} alt={{im.title}} />
                    {{/if}}
                  {{/each}}
                </span>
                <span class='scene__text'>
                  <span class='scene__caption'>{{sc.caption}}</span>
                  <span class='scene__meta'>
                    {{#if sc.move}}{{sc.move.name}} · {{/if}}{{sc.duration}}
                    s
                  </span>
                </span>
              </li>
            {{/each}}
          </ol>
          {{#if this.agentMoves.length}}
            <div class='story__moves'>
              <p class='eyebrow'>Moves the agent made for this film</p>
              {{#each this.agentMoves as |m|}}
                <Button
                  class='move-link'
                  @appearance='outlined'
                  @size='m'
                  {{on 'click' (fn this.open m)}}
                >{{m.name}}</Button>
              {{/each}}
            </div>
          {{/if}}
        </section>
      </article>
    </div>
    <style scoped>
      .cq {
        container-type: inline-size;
      }
      .story {
        display: grid;
        grid-template-columns: minmax(0, 2.2fr) minmax(0, 1fr);
        grid-template-areas:
          'head head'
          'film asked'
          'scenes scenes';
        gap: 28px 40px;
        padding: 36px clamp(16px, 4vw, 48px) 56px;
      }
      .story__head {
        grid-area: head;
        display: grid;
        gap: 10px;
      }
      .story__film {
        grid-area: film;
      }
      .story__asked {
        grid-area: asked;
        display: grid;
        gap: 14px;
        align-content: start;
        border-top: 1px solid var(--border);
        padding-top: 14px;
      }
      .story__scenes {
        grid-area: scenes;
        display: grid;
        gap: 14px;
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
      .draft {
        padding: 2px 8px;
        border: 1px solid var(--muted-foreground);
        color: var(--foreground);
      }
      .story__title {
        font-size: clamp(2.75rem, 7vw, 5.5rem);
        font-style: italic;
      }
      .story__from {
        margin: 0;
        color: var(--muted-foreground);
        display: flex;
        gap: 6px;
        align-items: baseline;
        flex-wrap: wrap;
      }
      blockquote {
        margin: 0;
        font-family: var(--font-serif);
        font-style: italic;
        font-size: 1.625rem;
        line-height: 1.2;
      }
      .story__summary {
        margin: 0;
        color: var(--muted-foreground);
      }
      .ask {
        justify-self: start;
        min-height: 44px;
      }
      .error {
        margin: 0;
        color: var(--destructive);
      }
      .section-title {
        font-size: 1.75rem;
      }
      .scenes {
        list-style: none;
        margin: 0;
        padding: 0;
        display: grid;
      }
      .scene {
        display: grid;
        grid-template-columns: 4.5rem auto minmax(0, 1fr);
        gap: 16px;
        align-items: center;
        padding: 12px 0;
        border-top: 1px solid var(--border);
      }
      .scene__no {
        font-family: var(--font-mono);
        font-size: 12px;
        letter-spacing: 0.14em;
        color: var(--muted-foreground);
      }
      .scene__images {
        display: flex;
        gap: 4px;
      }
      .scene__images img {
        width: 56px;
        height: 56px;
        object-fit: cover;
        display: block;
      }
      .scene__text {
        display: grid;
        gap: 2px;
      }
      .scene__caption {
        font-size: 1.0625rem;
      }
      .scene__meta {
        font-family: var(--font-mono);
        font-size: 12px;
        letter-spacing: 0.06em;
        color: var(--muted-foreground);
      }
      .story__moves {
        display: flex;
        gap: 10px;
        align-items: center;
        flex-wrap: wrap;
      }
      @container (max-width: 800px) {
        .story {
          grid-template-columns: minmax(0, 1fr);
          grid-template-areas: 'head' 'film' 'asked' 'scenes';
        }
        .scene {
          grid-template-columns: 3.5rem minmax(0, 1fr);
        }
        .scene__images {
          grid-column: 2;
        }
        .scene__text {
          grid-column: 2;
        }
      }
    </style>
  </template>
}

class StoryEmbedded extends Component<typeof Story> {
  get s() {
    return this.args.model as Story;
  }
  get poster() {
    return posterOf(this.s);
  }
  get runtime() {
    return timecode(totalOf(this.s));
  }
  <template>
    <div class='st'>
      <span class='st__poster'>
        {{#if this.poster}}
          <img src={{this.poster}} alt='' />
        {{else}}
          <span class='st__empty'>No scenes yet</span>
        {{/if}}
        <span class='st__time'>{{this.runtime}}</span>
      </span>
      <span class='st__body'>
        <span class='st__eyebrow'>
          Film ·
          {{this.s.scenes.length}}
          scenes{{#if (eq this.s.status 'draft')}} · draft{{/if}}
        </span>
        <span class='st__title'>{{this.s.title}}</span>
        <span class='st__asked'>“{{this.s.instruction}}”</span>
      </span>
    </div>
    <style scoped>
      .st {
        display: grid;
        grid-template-columns: minmax(120px, 34%) minmax(0, 1fr);
        gap: 16px;
        padding: 10px;
        align-items: center;
      }
      .st__poster {
        position: relative;
        aspect-ratio: 16 / 9;
        background: var(--canvas);
        overflow: hidden;
      }
      .st__poster img {
        width: 100%;
        height: 100%;
        object-fit: cover;
        display: block;
      }
      .st__empty {
        display: grid;
        place-items: center;
        height: 100%;
        font-size: 12px;
        color: var(--muted-foreground);
      }
      .st__time {
        position: absolute;
        right: 6px;
        bottom: 6px;
        padding: 2px 6px;
        background: var(--background);
        font-family: var(--font-mono);
        font-size: 12px;
      }
      .st__body {
        display: grid;
        gap: 4px;
        min-width: 0;
      }
      .st__eyebrow {
        font-family: var(--font-mono);
        font-size: 12px;
        letter-spacing: 0.14em;
        text-transform: uppercase;
        color: var(--muted-foreground);
      }
      .st__title {
        font-family: var(--font-serif);
        font-style: italic;
        font-size: 1.75rem;
        line-height: 1.05;
      }
      .st__asked {
        font-size: 0.875rem;
        color: var(--muted-foreground);
        overflow: hidden;
        display: -webkit-box;
        -webkit-line-clamp: 2;
        -webkit-box-orient: vertical;
      }
    </style>
  </template>
}

class StoryFitted extends Component<typeof Story> {
  get s() {
    return this.args.model as Story;
  }
  get poster() {
    return posterOf(this.s);
  }
  get runtime() {
    return timecode(totalOf(this.s));
  }
  <template>
    <FittedCard
      class='stf'
      @imageUrl={{this.poster}}
      @imageAlt={{this.s.title}}
    >
      <:placeholder><FilmIcon width='24' height='24' /></:placeholder>
      <:eyebrow>Film{{#if (eq this.s.status 'draft')}} · draft{{/if}}</:eyebrow>
      <:title><span class='stf__title'>{{this.s.title}}</span></:title>
      <:subtitle>{{this.s.board.title}}</:subtitle>
      <:meta><span class='stf__time'>{{this.runtime}}</span></:meta>
      <:footer><span>{{this.s.scenes.length}} scenes</span></:footer>
    </FittedCard>
    <style scoped>
      .stf__title {
        font-family: var(--font-serif);
        font-style: italic;
      }
      .stf__time {
        font-family: var(--font-mono);
      }
    </style>
  </template>
}

export class Story extends CardDef {
  static displayName = 'Story';
  static icon = FilmIcon;
  static prefersWideFormat = true;

  @field title = contains(StringField);
  @field instruction = contains(TextAreaField);
  @field scenes = containsMany(Scene);
  @field status = contains(
    enumField(StringField, { options: ['draft', 'ready'] }),
  );
  @field createdAt = contains(DateTimeField);
  @field summary = contains(TextAreaField);
  @field board = linksTo(() => MoodBoard);

  @field totalLength = contains(NumberField, {
    computeVia: function (this: Story) {
      return totalOf(this);
    },
  });

  @field cardTitle = contains(StringField, {
    computeVia: function (this: Story) {
      return this.cardInfo?.name || this.title || 'Untitled Story';
    },
  });

  static isolated = StoryView;
  static embedded = StoryEmbedded;
  static fitted = StoryFitted;
}
