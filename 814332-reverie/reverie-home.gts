import {
  CardDef,
  Component,
  field,
  contains,
  linksTo,
  linksToMany,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import HomeIcon from '@cardstack/boxel-icons/home';
import { FittedCard } from '@cardstack/boxel-ui/components';
// @ts-expect-error the host serves this module; the catalog type check has no declarations for it
import { motion, to, tween } from 'glimmer-motion';
import { isLiveRender } from '@cardstack/base/render-context';
import { MoodBoard } from './mood-board';
import { Story } from './story';
import { Move } from './move';
import { Tutorial } from './components/tutorial';

const entrance = tween({ duration: 0.6, ease: [0.22, 1, 0.36, 1] });

class HomeView extends Component<typeof ReverieHome> {
  get h() {
    return this.args.model as ReverieHome;
  }
  get initial() {
    return isLiveRender() ? { opacity: 0, y: 16 } : false;
  }
  get agentMoves() {
    return (this.h.moves ?? []).filter((m) => m?.madeBy === 'agent').length;
  }

  <template>
    <div class='cq'>
      <article class='home'>
        <header
          class='mast'
          {{motion
            initial=this.initial
            animate=(to opacity=1 y=0)
            transition=entrance
          }}
        >
          <p class='eyebrow'>A mood board that learns where things belong
            <span class='sample'>Sample</span></p>
          <h1 class='mast__word'>{{if this.h.title this.h.title 'Reverie'}}</h1>
          <p class='mast__tag'><@fields.tagline /></p>
        </header>

        <section class='how' aria-label='Watch how it works'>
          <div class='section-head'>
            <h2 class='section-title'>Watch how it works</h2>
            <p class='section-note'>A short tutorial in six chapters, played on
              the
              {{this.h.tutorialFilm.board.title}}
              board, ending on the film the agent made from it.</p>
          </div>
          <Tutorial @story={{this.h.tutorialFilm}} @cardId={{this.h.id}} />
        </section>

        <section class='boards' aria-label='Boards'>
          <div class='section-head'>
            <h2 class='section-title'>Boards</h2>
            <p class='section-note'>Open one to attach images. Reverie sorts
              them by colour until you show it otherwise.</p>
          </div>
          {{#if this.h.boards.length}}
            <div class='boards__list'>
              {{#each @fields.boards as |Board|}}
                <Board class='item' @format='embedded' />
              {{/each}}
            </div>
          {{else}}
            <p class='section-note'>No boards yet. Start one and attach your
              first image.</p>
          {{/if}}
        </section>

        <section class='films' aria-label='Films'>
          <div class='section-head'>
            <h2 class='section-title'>Films</h2>
            <p class='section-note'>Stories the agent drafted from a board’s
              images and notes. Open one to play it.</p>
          </div>
          <div class='films__list'>
            {{#each @fields.stories as |Film|}}
              <Film class='item' @format='embedded' />
            {{/each}}
          </div>
        </section>

        <section class='moves' aria-label='Moves'>
          <div class='section-head'>
            <h2 class='section-title'>Moves</h2>
            <p class='section-note'>
              How images travel in a film.
              {{this.agentMoves}}
              of them the agent made when asked for something new.
            </p>
          </div>
          <div class='moves__grid'>
            {{#each @fields.moves as |M|}}
              <M class='item' @format='fitted' />
            {{/each}}
          </div>
        </section>
      </article>
    </div>
    <style scoped>
      .cq {
        container-type: inline-size;
      }
      .home {
        display: grid;
        gap: 36px;
        padding: 32px clamp(16px, 5vw, 64px) 64px;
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
      }
      .mast {
        display: grid;
        gap: 10px;
        padding-bottom: 28px;
        border-bottom: 1px solid var(--border);
      }
      .mast__word {
        font-size: clamp(3.5rem, 9vw, 7rem);
        font-style: italic;
        line-height: 0.85;
        letter-spacing: -0.02em;
      }
      .mast__tag {
        margin: 0;
        max-width: 46ch;
        font-size: 1.25rem;
        color: var(--muted-foreground);
      }
      .section-head {
        display: grid;
        grid-template-columns: minmax(0, 14rem) minmax(0, 1fr);
        gap: 24px;
        align-items: baseline;
        margin-bottom: 16px;
      }
      .section-title {
        font-size: 2.25rem;
      }
      .section-note {
        margin: 0;
        color: var(--muted-foreground);
        max-width: 60ch;
      }
      .boards__list {
        display: grid;
        gap: 14px;
      }
      .films__list {
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(min(100%, 28rem), 1fr));
        gap: 14px;
      }
      .moves__grid {
        display: grid;
        grid-template-columns: repeat(auto-fill, 250px);
        grid-auto-rows: 275px;
        gap: 14px;
      }
      /* list items arrive one after another, once; the resting state is the final one */
      .item {
        animation: rise 0.5s cubic-bezier(0.22, 1, 0.36, 1) both;
      }
      .item:nth-child(2) {
        animation-delay: 0.06s;
      }
      .item:nth-child(3) {
        animation-delay: 0.12s;
      }
      .item:nth-child(4) {
        animation-delay: 0.18s;
      }
      .item:nth-child(n + 5) {
        animation-delay: 0.24s;
      }
      @keyframes rise {
        from {
          opacity: 0;
          transform: translateY(12px);
        }
      }
      @media (prefers-reduced-motion: reduce) {
        .item {
          animation: none;
        }
      }
      @container (max-width: 640px) {
        .section-head {
          grid-template-columns: minmax(0, 1fr);
          gap: 6px;
        }
        .moves__grid {
          grid-template-columns: repeat(auto-fill, minmax(150px, 1fr));
          grid-auto-rows: 250px;
        }
      }
    </style>
  </template>
}

class HomeEmbedded extends Component<typeof ReverieHome> {
  <template>
    <div class='he'>
      <span class='he__word'>Reverie</span>
      <span class='he__tag'>{{@model.tagline}}</span>
    </div>
    <style scoped>
      .he {
        display: grid;
        gap: 4px;
        padding: 16px;
      }
      .he__word {
        font-family: var(--font-serif);
        font-style: italic;
        font-size: 2.5rem;
        line-height: 1;
      }
      .he__tag {
        color: var(--muted-foreground);
      }
    </style>
  </template>
}

class HomeFitted extends Component<typeof ReverieHome> {
  get cover() {
    let b = (this.args.model as ReverieHome).boards?.[0];
    return b?.images?.find((im) => im?.imageUrl)?.imageUrl ?? null;
  }
  <template>
    <FittedCard @imageUrl={{this.cover}} @imageAlt='Reverie'>
      <:placeholder><HomeIcon width='24' height='24' /></:placeholder>
      <:eyebrow>App</:eyebrow>
      <:title><span class='hf'>Reverie</span></:title>
      <:subtitle>{{@model.tagline}}</:subtitle>
      <:footer><span>{{@model.boards.length}} boards</span></:footer>
    </FittedCard>
    <style scoped>
      .hf {
        font-family: var(--font-serif);
        font-style: italic;
      }
    </style>
  </template>
}

export class ReverieHome extends CardDef {
  static displayName = 'Reverie';
  static icon = HomeIcon;
  static prefersWideFormat = true;

  @field title = contains(StringField);
  @field tagline = contains(StringField);
  // Query-backed with no filter: every card of the type in this realm, live.
  @field boards = linksToMany(() => MoodBoard, { query: {} });
  @field stories = linksToMany(() => Story, { query: {} });
  @field moves = linksToMany(() => Move, { query: {} });
  // the film the 'Watch how it works' tutorial is staged around: it must be
  // the sample Glasshouse Wedding film (Story/our-day), whose images the
  // staged chapters are choreographed with
  @field tutorialFilm = linksTo(() => Story);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: ReverieHome) {
      return this.cardInfo?.name || this.title || 'Reverie';
    },
  });

  static isolated = HomeView;
  static embedded = HomeEmbedded;
  static fitted = HomeFitted;
}
