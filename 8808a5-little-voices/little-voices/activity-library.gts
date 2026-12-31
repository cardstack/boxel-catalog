import {
  CardDef,
  Component,
  field,
  contains,
  linksTo,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import ImageDef from '@cardstack/base/image-file-def';
import { tracked } from '@glimmer/tracking';
import { guidFor } from '@ember/object/internals';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { eq } from '@cardstack/boxel-ui/helpers';
import { Button } from '@cardstack/pretui/components/button';
import { FilterChips } from '@cardstack/pretui/components/filter-chips';
import { SearchInput } from '@cardstack/pretui/components/search-input';
import { SegmentedControl } from '@cardstack/pretui/components/segmented-control';
import {
  codeRef,
  realmURL,
  searchEntryWireQueryFromQuery,
  type Query,
  type RealmResourceIdentifier,
  type SearchEntryWireQuery,
} from '@cardstack/runtime-common';
import LibraryIcon from '@cardstack/boxel-icons/library';
import { MONTHS, CATEGORIES } from './aac-activity';
import { ARASAAC_CREDIT } from './aac-symbol';

// @ts-ignore import.meta is supported by the Boxel host
const here: string = import.meta.url;

const GROUPINGS = [
  { value: 'category', label: 'By category' },
  { value: 'month', label: 'By month' },
];

function currentMonth() {
  return String(new Date().getMonth() + 1).padStart(2, '0');
}

// Every activity in the workspace in one live grid, narrowed by category or
// month and a title search. A new activity appears under All on its own; it
// also needs a category or a month to show up under that filter. Categories
// come first because only seasonal songs have a month.
class LibraryIsolated extends Component<typeof ActivityLibrary> {
  @tracked groupBy = 'category';
  @tracked selected = '';
  @tracked search = '';

  // Prefix for the ids that let each tile's link take the tile's own text as
  // its name.
  uid = guidFor(this);
  tileId = (index: number) => `${this.uid}-${index}`;

  get activityRef() {
    return codeRef(here, './aac-activity', 'AacActivity');
  }

  get realms(): string[] {
    const url = this.args.model?.[realmURL];
    return url ? [url.href] : [];
  }

  get options() {
    return this.groupBy === 'month' ? MONTHS : CATEGORIES;
  }

  // The chips, with a dot on the month we are in.
  get chips() {
    const now = this.groupBy === 'month' ? currentMonth() : undefined;
    return [
      { value: '', label: 'All' },
      ...this.options.map((o) =>
        o.value === now ? { ...o, hue: 'var(--primary)' } : o,
      ),
    ];
  }

  get selectedLabel() {
    const option = this.options.find((o) => o.value === this.selected);
    if (option) return option.label;
    return this.groupBy === 'month' ? 'All months' : 'All categories';
  }

  get query(): SearchEntryWireQuery {
    const ref = this.activityRef;
    const every: NonNullable<Query['filter']>[] = [{ type: ref }];
    if (this.selected) {
      const key = this.groupBy === 'month' ? 'month' : 'categories';
      every.push({ on: ref, eq: { [key]: this.selected } });
    }
    const term = this.search.trim();
    if (term) {
      every.push({ on: ref, contains: { title: term } });
    }
    const q = searchEntryWireQueryFromQuery({
      filter: { every },
      sort: [
        { by: 'month', on: ref, direction: 'asc' },
        { by: 'title', on: ref, direction: 'asc' },
      ],
    });
    return {
      ...q,
      realms: this.realms,
      filter: {
        ...q.filter,
        eq: { ...q.filter?.eq, htmlQuery: { eq: { format: 'fitted' } } },
      },
    };
  }

  setGroupBy = (groupBy: string) => {
    this.groupBy = groupBy;
    this.selected = '';
  };

  select = (value: string) => {
    this.selected = value;
  };

  updateSearch = (value: string) => {
    this.search = value;
  };

  // In Boxel, open the activity in the card stack; on the published site
  // (and anywhere without a stack) the tile is a plain link to its page.
  openActivity = (id: string, event: Event) => {
    // On the published site the link opens the song as its own page.
    if (this.args.context?.mode === 'host') return;
    if (!this.args.viewCard) return;
    const { metaKey, ctrlKey, shiftKey } = event as MouseEvent;
    if (metaKey || ctrlKey || shiftKey) return;
    event.preventDefault();
    // The id may be a catalog address (@cardstack/catalog/…), not a full URL,
    // so it goes through as it is.
    this.args.viewCard(id as RealmResourceIdentifier, 'isolated');
  };

  clearFilters = () => {
    this.selected = '';
    this.search = '';
  };

  <template>
    <article class='library'>
      <header class='mast'>
        <div class='mast-text'>
          <p class='kicker'>Songs · stories · questions</p>
          <h1><@fields.cardTitle /></h1>
          {{#if @model.tagline}}
            <p class='tagline'><@fields.tagline /></p>
          {{/if}}
        </div>
        <div class='search'>
          <SearchInput
            @value={{this.search}}
            @placeholder='Find an activity'
            @onInput={{this.updateSearch}}
          />
        </div>
      </header>

      <nav class='filters' aria-label='Browse activities'>
        <SegmentedControl
          @options={{GROUPINGS}}
          @value={{this.groupBy}}
          @onValueChange={{this.setGroupBy}}
          @label='Browse by'
          class='switch'
        />
        <FilterChips
          @options={{this.chips}}
          @value={{this.selected}}
          @onValueChange={{this.select}}
          @label='Show'
          @appearance='outlined'
        />
      </nav>

      <@context.searchResultsComponent
        @query={{this.query}}
        @mode='none'
        @overlays={{false}}
        as |results|
      >
        <div class='results-head'>
          <h2>{{this.selectedLabel}}</h2>
          {{#unless results.isLoading}}
            <span class='count' role='status'>
              {{results.meta.page.total}}
              {{if (eq results.meta.page.total 1) 'activity' 'activities'}}
            </span>
          {{/unless}}
        </div>
        <ul class='grid'>
          {{#each results.entries key='id' as |entry i|}}
            <li class='cell'>
              {{! The tile names the link. The rule crashes on an aria-labelledby
                  that isn't a plain string. }}
              {{! template-lint-disable no-invalid-link-text }}
              <div class='tile' id={{this.tileId i}}>
                <entry.component />
              </div>
              <a
                class='open'
                href={{entry.id}}
                aria-labelledby={{this.tileId i}}
                {{on 'click' (fn this.openActivity entry.id)}}
              ></a>
            </li>
          {{else}}
            <li class='empty'>
              {{#if results.isLoading}}
                Loading activities…
              {{else}}
                <p>No activities here yet.</p>
                <Button
                  @tone='neutral'
                  @appearance='outlined'
                  {{on 'click' this.clearFilters}}
                >
                  Show all activities
                </Button>
              {{/if}}
            </li>
          {{/each}}
        </ul>
      </@context.searchResultsComponent>

      <footer><small class='credit'>{{ARASAAC_CREDIT}}</small></footer>
    </article>

    <style scoped>
      .library {
        min-height: 100%;
        padding: clamp(1rem, 3cqi, 2.5rem);
        background-color: var(--background);
        color: var(--foreground);
        display: grid;
        align-content: start;
        gap: var(--boxel-sp-lg);
        container-type: inline-size;
      }
      .mast {
        display: flex;
        flex-wrap: wrap;
        align-items: flex-end;
        justify-content: space-between;
        gap: var(--boxel-sp);
        padding: clamp(1rem, 3cqi, 1.75rem);
        border-radius: var(--boxel-border-radius-2xl);
        background-color: var(--muted);
      }
      .kicker {
        font-size: var(--boxel-font-size-xs);
        font-weight: 800;
        letter-spacing: 0.08em;
        text-transform: uppercase;
      }
      h1 {
        font-size: clamp(1.75rem, 5cqi, 2.75rem);
        line-height: 1.05;
      }
      .tagline {
        max-width: 36rem;
      }
      .search {
        flex: 0 1 18rem;
      }
      .filters {
        display: grid;
        gap: var(--boxel-sp-sm);
      }
      .switch {
        --pretui-seg-h: 2.75rem;
        --boxel-ui-label-font-size: var(--boxel-font-size);
        justify-self: start;
      }
      .results-head {
        display: flex;
        align-items: baseline;
        gap: var(--boxel-sp-sm);
      }
      h2 {
        font-weight: 700;
        font-size: var(--boxel-font-size-lg);
      }
      .count,
      .credit {
        color: var(--muted-foreground);
      }
      .grid {
        list-style: none;
        margin: var(--boxel-sp-sm) 0 0;
        padding: 0;
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(min(15rem, 100%), 1fr));
        gap: var(--boxel-sp);
      }
      .cell {
        position: relative;
        height: 15rem;
        border-radius: var(--boxel-border-radius);
        transition:
          transform 140ms ease,
          box-shadow 140ms ease;
      }
      .cell:hover {
        transform: translateY(-3px);
        box-shadow: var(--shadow-lg);
      }
      .tile {
        height: 100%;
      }
      .open {
        position: absolute;
        inset: 0;
        border-radius: var(--boxel-border-radius);
      }
      .open:focus-visible {
        outline: 3px solid var(--ring);
        outline-offset: 3px;
      }
      @media (prefers-reduced-motion: reduce) {
        .cell {
          transition: none;
        }
      }
      .empty {
        grid-column: 1 / -1;
        display: grid;
        justify-items: start;
        gap: var(--boxel-sp-xs);
        padding: var(--boxel-sp-lg);
        border: 2px dashed var(--border);
        border-radius: var(--boxel-border-radius);
        color: var(--muted-foreground);
      }
    </style>
  </template>
}

export class ActivityLibrary extends CardDef {
  static displayName = 'Activity Library';
  static icon = LibraryIcon;
  static prefersWideFormat = true;

  @field title = contains(StringField);
  @field tagline = contains(StringField);
  // The 1200×630 picture shown when the site's link is shared.
  @field shareImage = linksTo(() => ImageDef);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: ActivityLibrary) {
      return (
        this.cardInfo?.name?.trim() ||
        this.title?.trim() ||
        `Untitled ${ActivityLibrary.displayName}`
      );
    },
  });

  static isolated = LibraryIsolated;

  // Page title and share-preview (OpenGraph / Twitter) tags for the site.
  static head = class Head extends Component<typeof ActivityLibrary> {
    get pageURL() {
      return this.args.model?.[realmURL]?.href ?? '';
    }
    get description() {
      return (
        this.args.model?.cardDescription?.trim() ||
        this.args.model?.tagline?.trim() ||
        ''
      );
    }
    get image() {
      return this.args.model?.shareImage?.url;
    }
    get icon() {
      return this.args.model?.cardInfo?.cardThumbnail?.url;
    }
    <template>
      {{! template-lint-disable no-forbidden-elements }}
      <title>{{@model.cardTitle}}</title>
      <meta name='description' content={{this.description}} />
      <meta property='og:type' content='website' />
      <meta property='og:site_name' content={{@model.cardTitle}} />
      <meta property='og:title' content={{@model.cardTitle}} />
      <meta property='og:description' content={{this.description}} />
      {{#if this.pageURL}}
        <meta property='og:url' content={{this.pageURL}} />
      {{/if}}
      {{#if this.image}}
        <meta property='og:image' content={{this.image}} />
        <meta property='og:image:width' content='1200' />
        <meta property='og:image:height' content='630' />
        <meta property='og:image:alt' content={{@model.cardTitle}} />
        <meta name='twitter:image' content={{this.image}} />
        <meta name='twitter:card' content='summary_large_image' />
      {{else}}
        <meta name='twitter:card' content='summary' />
      {{/if}}
      <meta name='twitter:title' content={{@model.cardTitle}} />
      <meta name='twitter:description' content={{this.description}} />
      {{#if this.icon}}
        <link rel='icon' href={{this.icon}} />
        <link rel='apple-touch-icon' href={{this.icon}} />
      {{/if}}
    </template>
  };

  static embedded = class Embedded extends Component<typeof ActivityLibrary> {
    <template>
      <div class='row'>
        <LibraryIcon width='28' height='28' aria-hidden='true' />
        <div>
          <strong><@fields.cardTitle /></strong>
          {{#if @model.tagline}}<p><@fields.tagline /></p>{{/if}}
        </div>
      </div>
      <style scoped>
        .row {
          display: flex;
          align-items: center;
          gap: 0.75rem;
          padding: 0.75rem 1rem;
          background-color: var(--card);
          color: var(--card-foreground);
        }
        strong {
          font-size: 1.15rem;
        }
        p {
          color: var(--muted-foreground);
        }
      </style>
    </template>
  };

  static fitted = class Fitted extends Component<typeof ActivityLibrary> {
    <template>
      <div class='fit'>
        <LibraryIcon class='icon' aria-hidden='true' />
        <div class='name'><@fields.cardTitle /></div>
      </div>
      <style scoped>
        .fit {
          width: 100%;
          height: 100%;
          display: grid;
          grid-template-rows: minmax(0, 1fr) auto;
          justify-items: center;
          align-items: center;
          gap: 0.375rem;
          padding: 0.75rem;
          background-color: var(--card);
          color: var(--card-foreground);
          overflow: hidden;
        }
        .icon {
          width: min(3rem, 60%);
          height: min(3rem, 100%);
        }
        .name {
          font-weight: 800;
          text-align: center;
          overflow: hidden;
          text-overflow: ellipsis;
          white-space: nowrap;
          max-width: 100%;
        }
        @container fitted-card (aspect-ratio > 1.6) or (height <= 80px) {
          .fit {
            grid-template-rows: none;
            grid-template-columns: auto minmax(0, 1fr);
            justify-items: start;
            padding: 0.5rem 0.75rem;
          }
          .icon {
            width: 1.75rem;
            height: 1.75rem;
          }
        }
      </style>
    </template>
  };
}
