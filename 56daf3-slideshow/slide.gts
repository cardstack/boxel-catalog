import {
  CardDef,
  Component,
  FieldDef,
  contains,
  containsMany,
  field,
  linksTo,
  linksToMany,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import MarkdownField from '@cardstack/base/markdown';
import FileDef from '@cardstack/base/file-api';
import UrlField from '@cardstack/base/url';
import BooleanField from '@cardstack/base/boolean';
import PresentationIcon from '@cardstack/boxel-icons/presentation';
import enumField from '@cardstack/base/enum';
import GlobeIcon from '@cardstack/boxel-icons/globe';
import XIcon from '@cardstack/boxel-icons/brand-x';
import DiscordIcon from '@cardstack/boxel-icons/brand-discord';
import GithubIcon from '@cardstack/boxel-icons/brand-github';
import YoutubeIcon from '@cardstack/boxel-icons/brand-youtube';
import TerminalIcon from '@cardstack/boxel-icons/terminal';
import FileTextIcon from '@cardstack/boxel-icons/file-text';
import LayoutGridIcon from '@cardstack/boxel-icons/layout-grid';
import { SlideTile, SlideTiles } from './tiles';

const LINK_ICONS = {
  web: GlobeIcon,
  x: XIcon,
  discord: DiscordIcon,
  github: GithubIcon,
  youtube: YoutubeIcon,
  terminal: TerminalIcon,
  doc: FileTextIcon,
  catalog: LayoutGridIcon,
};

const IMAGE_RE = /\.(png|jpe?g|gif|webp|svg)$/i;
const VIDEO_RE = /\.(mp4|m4v|webm|mov)$/i;

export class SlideLink extends FieldDef {
  static displayName = 'Slide Link';
  @field label = contains(StringField);
  @field url = contains(UrlField);
  @field icon = contains(
    enumField(StringField, { options: Object.keys(LINK_ICONS) }),
  );
  // when set, the link shows as this round picture (an avatar) instead
  @field imageURL = contains(UrlField);
  // what the link is for, shown beside it on its own row
  @field detail = contains(StringField);

  static embedded = class Embedded extends Component<typeof SlideLink> {
    get Icon() {
      let name = this.args.model.icon as keyof typeof LINK_ICONS | undefined;
      return name ? LINK_ICONS[name] : undefined;
    }
    <template>
      <span class='slide-link {{if @model.detail "has-detail"}}'>
        {{#if @model.imageURL}}
          <a
            class='avatar'
            href={{@model.url}}
            target='_blank'
            rel='noopener noreferrer'
            title={{@model.label}}
          ><img src={{@model.imageURL}} alt={{@model.label}} /></a>
        {{else}}
          <a
            class='pill'
            href={{@model.url}}
            target='_blank'
            rel='noopener noreferrer'
          >
            {{#if this.Icon}}
              <this.Icon width='16' height='16' aria-hidden='true' />
            {{/if}}
            {{@model.label}}
            <span aria-hidden='true'>↗</span>
          </a>
        {{/if}}
        {{#if @model.detail}}
          <span class='detail'>{{@model.detail}}</span>
        {{/if}}
      </span>
      <style scoped>
        .slide-link {
          display: inline-flex;
          align-items: center;
          gap: var(--boxel-sp-sm);
        }
        /* a pill with a detail gets one width, so the details line up */
        .has-detail .pill {
          min-width: 11rem;
          box-sizing: border-box;
        }
        .detail {
          color: var(--muted-foreground, var(--boxel-450));
          line-height: 1.4;
        }
        .avatar {
          display: block;
          width: 3.5rem;
          height: 3.5rem;
          border-radius: 999px;
          border: 2px solid var(--border, var(--boxel-border-color));
          overflow: hidden;
        }
        .avatar img {
          display: block;
          width: 100%;
          height: 100%;
          object-fit: cover;
        }
        .avatar:focus-visible {
          outline: 2px solid var(--ring, var(--boxel-highlight));
          outline-offset: 2px;
        }
        .pill {
          display: inline-flex;
          align-items: center;
          gap: var(--boxel-sp-4xs);
          padding: var(--boxel-sp-4xs) var(--boxel-sp-sm);
          border: 1px solid var(--border, var(--boxel-border-color));
          border-radius: 999px;
          background: var(--secondary, var(--boxel-light));
          color: var(--secondary-foreground, var(--boxel-dark));
          font-weight: 600;
          text-decoration: none;
        }
        .pill:hover,
        .pill:focus-visible {
          background: var(--primary, var(--boxel-dark));
          color: var(--primary-foreground, var(--boxel-light));
        }
      </style>
    </template>
  };
}

// One slide of a SlideShow: words, optional links, and optionally one card
// shown live on the slide. A slide with only a title becomes a title slide.
export class Slide extends CardDef {
  static displayName = 'Slide';
  static icon = PresentationIcon;
  static prefersWideFormat = true;

  @field kicker = contains(StringField);
  // marks a slide whose content is still being made, so no one mistakes a
  // draft for the finished thing
  @field inProgress = contains(BooleanField);
  @field title = contains(StringField);
  // when set, the title itself is the link
  @field titleUrl = contains(UrlField);
  @field body = contains(MarkdownField);
  // a rounded bubble after the body, for the part to act on (options, an ask)
  @field callout = contains(MarkdownField);
  // the one line the audience should remember, shown as an accent callout
  @field highlight = contains(StringField);
  @field links = containsMany(SlideLink);
  @field card = linksTo(CardDef);
  // several cards side by side, each as a tile, e.g. options to compare
  @field cards = linksToMany(CardDef);
  // cards placed freely over the slide, each in its fitted view at the size it
  // was given; arranged from the deck's Arrange button
  @field tiles = containsMany(SlideTile);
  // a realm file (a PDF, an image) shown live on the slide, not linked out
  @field file = linksTo(FileDef);
  // what the presenter says, shown only in the deck's presenter view and
  // in the PowerPoint notes; never on the slide
  @field notes = contains(MarkdownField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: Slide) {
      return this.title || this.cardInfo?.name || 'Slide';
    },
  });

  static isolated = class Isolated extends Component<typeof Slide> {
    get isTitleOnly() {
      let m = this.args.model;
      return (
        !m.body &&
        !m.callout &&
        !m.highlight &&
        !m.card &&
        !m.cards?.length &&
        !m.tiles?.length &&
        !m.file &&
        !m.links?.length
      );
    }

    // a slide that is only an image file (e.g. an exported PowerPoint slide)
    // shows that image edge to edge instead of the file viewer
    get imageUrl() {
      let file = this.args.model.file;
      return file?.url ?? file?.sourceUrl ?? file?.id;
    }

    get isImage() {
      return IMAGE_RE.test(this.imageUrl ?? '');
    }

    get isVideo() {
      return VIDEO_RE.test(this.imageUrl ?? '');
    }

    get imageOnly() {
      let m = this.args.model;
      let url = this.imageUrl;
      return (
        url &&
        IMAGE_RE.test(url) &&
        !m.title &&
        !m.body &&
        !m.callout &&
        !m.highlight &&
        !m.card &&
        !m.cards?.length &&
        !m.tiles?.length &&
        !m.links?.length
      );
    }

    <template>
      {{#if this.imageOnly}}
        <img
          class='image-only'
          src={{this.imageUrl}}
          alt={{@model.cardTitle}}
        />
      {{else}}
        <section
          class='slide
            {{if this.isTitleOnly "title-only"}}
            {{if @model.tiles.length "has-tiles"}}'
        >
          <header class='words'>
            {{#if @model.inProgress}}
              <p class='wip'>Work in progress</p>
            {{/if}}
            {{#if @model.kicker}}
              <p class='kicker'>{{@model.kicker}}</p>
            {{/if}}
            <h1>
              {{#if @model.titleUrl}}
                <a
                  class='title-link'
                  href={{@model.titleUrl}}
                  target='_blank'
                  rel='noopener noreferrer'
                >{{@model.title}} <span aria-hidden='true'>↗</span></a>
              {{else}}
                {{@model.title}}
              {{/if}}
            </h1>
            {{#if @model.highlight}}
              <p class='highlight'>{{@model.highlight}}</p>
            {{/if}}
            {{#if @model.body}}
              <div class='body'><@fields.body /></div>
            {{/if}}
            {{#if @model.callout}}
              <div class='callout'><@fields.callout /></div>
            {{/if}}
            {{#if @model.links.length}}
              <div class='links'><@fields.links @format='embedded' /></div>
            {{/if}}
          </header>
          {{#if @model.card}}
            <div class='card {{if @model.inProgress "draft"}}'><@fields.card
                @format='isolated'
              /></div>
          {{/if}}
          {{#if @model.cards.length}}
            <div class='cards'><@fields.cards @format='fitted' /></div>
          {{/if}}
          {{! pictures and videos show as themselves, other files in the viewer }}
          {{#if this.isImage}}
            <img class='media' src={{this.imageUrl}} alt={{@model.cardTitle}} />
          {{else if this.isVideo}}
            {{! no captions field yet; add one before a slide plays a video with speech }}
            {{! template-lint-disable require-media-caption }}
            <video
              class='media'
              src={{this.imageUrl}}
              controls
              playsinline
              preload='metadata'
            ></video>
          {{else if @model.file}}
            <div class='card file'><@fields.file @format='isolated' /></div>
          {{/if}}
          {{#if @model.tiles.length}}
            <SlideTiles @tiles={{@model.tiles}} />
          {{/if}}
        </section>
      {{/if}}
      <style scoped>
        .image-only {
          display: block;
          width: 100%;
          height: 100%;
          max-height: 100vh;
          object-fit: contain;
          background: var(--background, var(--boxel-light));
        }
        .slide {
          position: relative;
          display: flex;
          flex-direction: column;
          gap: var(--boxel-sp-lg);
          /* a fixed height, not a minimum, so the card box below gets a
             definite size that full-height cards can fill and scroll inside */
          height: 100%;
          /* shown on its own (a page, a screenshot for PowerPoint) nothing
             sets a height, so the screen does; on stage the frame is shorter */
          max-height: 100vh;
          /* a short slide sits in the middle; safe keeps a tall one's top
             reachable instead of centring it off the top edge */
          justify-content: safe center;
          padding: var(--boxel-sp-2xl) var(--boxel-sp-3xl);
          box-sizing: border-box;
          background: var(--background, var(--boxel-light));
          color: var(--foreground, var(--boxel-dark));
        }
        /* the words keep to the top, clear of the tiles */
        .slide.has-tiles {
          justify-content: flex-start;
        }
        .title-link {
          color: inherit;
          text-decoration: underline;
          text-decoration-thickness: 0.06em;
          text-underline-offset: 0.12em;
        }
        .title-link:hover,
        .title-link:focus-visible {
          color: var(--primary, var(--boxel-highlight));
        }
        .cards > :deep(.linksToMany-field) {
          display: grid;
          grid-template-columns: repeat(auto-fit, minmax(14rem, 1fr));
          gap: var(--boxel-sp);
        }
        .cards :deep(.linksToMany-itemContainer) {
          height: 18rem;
          margin: 0;
        }
        .title-only {
          justify-content: center;
          text-align: center;
        }
        .wip {
          display: inline-flex;
          align-items: center;
          gap: var(--boxel-sp-xs);
          margin: 0 0 var(--boxel-sp-sm);
          padding: var(--boxel-sp-4xs) var(--boxel-sp-sm);
          border-radius: 999px;
          background: var(--boxel-yellow, #ffd800);
          color: var(--boxel-dark);
          font-size: var(--boxel-font-size-sm);
          font-weight: 700;
          letter-spacing: 0.08em;
          text-transform: uppercase;
        }
        .wip::before {
          content: '';
          width: 0.5rem;
          height: 0.5rem;
          border-radius: 50%;
          background: currentColor;
        }
        .card.draft {
          border: 3px dashed var(--boxel-yellow, #ffd800);
        }
        .kicker {
          margin: 0 0 var(--boxel-sp-xs);
          font-size: var(--boxel-font-size-sm);
          font-weight: 600;
          letter-spacing: 0.12em;
          text-transform: uppercase;
          color: var(
            --slide-kicker-color,
            var(--muted-foreground, var(--boxel-450))
          );
        }
        h1 {
          margin: 0;
          font-family: var(--boxel-heading-font-family, inherit);
          font-size: clamp(2rem, 4vw, 3.5rem);
          font-weight: 700;
          letter-spacing: -0.02em;
          line-height: 1.1;
        }
        .title-only h1 {
          font-size: clamp(3rem, 7vw, 6rem);
        }
        .highlight {
          max-width: 48rem;
          margin: var(--boxel-sp) 0 0;
          padding: var(--boxel-sp) var(--boxel-sp-lg);
          border-left: 6px solid var(--primary, var(--boxel-highlight));
          border-radius: var(--radius, var(--boxel-border-radius));
          background: var(--accent, var(--boxel-100));
          color: var(--accent-foreground, var(--boxel-dark));
          font-size: var(--boxel-font-size-xl);
          font-weight: 700;
          line-height: 1.3;
        }
        .body {
          max-width: 48rem;
          margin-top: var(--boxel-sp);
          font-size: var(--boxel-font-size-lg);
          line-height: 1.5;
        }
        .callout {
          max-width: 44rem;
          margin-top: var(--boxel-sp-lg);
          padding: var(--boxel-sp-lg) var(--boxel-sp-xl);
          border-radius: 1.75rem;
          background: color-mix(
            in srgb,
            var(--primary, var(--boxel-highlight)) 14%,
            var(--card, var(--boxel-light))
          );
          border: 2px solid var(--primary, var(--boxel-highlight));
          font-size: var(--boxel-font-size-lg);
          line-height: 1.5;
        }
        .callout :deep(p:first-child),
        .callout :deep(ol:first-child),
        .callout :deep(ul:first-child) {
          margin-top: 0;
        }
        .callout :deep(:last-child) {
          margin-bottom: 0;
        }
        .links {
          display: flex;
          flex-wrap: wrap;
          gap: var(--boxel-sp-xs);
          margin-top: var(--boxel-sp);
        }
        .links > :deep(.containsMany-field) {
          display: flex;
          flex-wrap: wrap;
          gap: var(--boxel-sp-xs);
        }
        /* a link with a detail takes its own row */
        .links :deep(.containsMany-field > *:has(.has-detail)) {
          flex-basis: 100%;
        }
        .file {
          min-height: 40rem;
        }
        .media {
          flex: 1;
          min-height: 0;
          width: 100%;
          object-fit: contain;
          border-radius: var(--radius, var(--boxel-border-radius));
        }
        .card {
          flex: 1;
          min-height: 24rem;
          /* a card taller than the slide scrolls here, not cut off */
          overflow-y: auto;
          border: 1px solid var(--border, var(--boxel-border-color));
          border-radius: var(--radius, var(--boxel-border-radius));
        }
        /* the host wraps the linked card in a box exactly this tall that
           hides its overflow; let that box scroll so nothing is cut off */
        .card > :deep(.boxel-card-container) {
          overflow-y: auto;
        }
      </style>
    </template>
  };

  static fitted = class Fitted extends Component<typeof Slide> {
    <template>
      <div class='tile'>
        {{#if @model.kicker}}<span
            class='kicker'
          >{{@model.kicker}}</span>{{/if}}
        <h3>{{@model.cardTitle}}</h3>
      </div>
      <style scoped>
        .tile {
          display: flex;
          flex-direction: column;
          justify-content: flex-end;
          height: 100%;
          padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
          box-sizing: border-box;
          overflow: hidden;
        }
        .kicker {
          font-size: var(--boxel-font-size-xs);
          color: var(--muted-foreground, var(--boxel-450));
        }
        h3 {
          margin: 0;
          font-size: var(--boxel-font-size);
          font-weight: 700;
          line-height: 1.2;
          overflow: hidden;
          text-overflow: ellipsis;
        }
      </style>
    </template>
  };
}
