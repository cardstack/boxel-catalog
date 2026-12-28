import GlimmerComponent from '@glimmer/component';
import { eq } from '@cardstack/boxel-ui/helpers';
import type { ComponentLike } from '@glint/template';
import { type CardContext } from '@cardstack/base/card-api';
import {
  type Query,
  type SearchEntryWireQuery,
  searchEntryWireQueryFromQuery,
} from '@cardstack/runtime-common';

import { Divider } from '@cardstack/pretui/components/divider';
import {
  FilterChips,
  type FilterChipOption,
} from '@cardstack/pretui/components/filter-chips';
import { LayoutControl } from '@cardstack/pretui/components/layout-control';
import ArrowDownAZIcon from '@cardstack/boxel-icons/arrow-down-a-z';
import ArrowDownZAIcon from '@cardstack/boxel-icons/arrow-down-z-a';
import CalendarArrowDownIcon from '@cardstack/boxel-icons/calendar-arrow-down';
import FilterIcon from '@cardstack/boxel-icons/filter';

import {
  sortByCardTitleAsc,
  sortByCardTitleDesc,
  type SortOption,
} from '../../components/sort';
import { PILL_TYPE_KEYS, typeMetaForKey } from '../listing/listing-type-meta';
import PickMenu from './pick-menu';

interface GallerySortOption extends SortOption {
  icon: ComponentLike<{ Element: SVGSVGElement }>;
}

// The first option is the gallery's default order.
export const GALLERY_SORT_OPTIONS: GallerySortOption[] = [
  {
    id: 'newest',
    displayName: 'Newest first',
    icon: CalendarArrowDownIcon,
    sort: [{ by: 'createdAt', direction: 'desc' }],
  },
  {
    id: 'title-asc',
    displayName: 'A-Z',
    icon: ArrowDownAZIcon,
    sort: sortByCardTitleAsc,
  },
  {
    id: 'title-desc',
    displayName: 'Z-A',
    icon: ArrowDownZAIcon,
    sort: sortByCardTitleDesc,
  },
];

const SORT_CHOICES = GALLERY_SORT_OPTIONS.map(({ id, displayName }) => ({
  value: id,
  label: displayName,
}));

// LayoutControl forms, richest first; minWidth in rem.
const FILTER_FORMS = [
  { name: 'chips', minWidth: 36 },
  { name: 'few', minWidth: 13 },
  { name: 'dropdown', minWidth: 6 },
];
const SORT_FORMS = [
  { name: 'label', minWidth: 9 },
  { name: 'icon', minWidth: 2 },
];

interface CountedOption extends FilterChipOption {
  query: Query;
}

interface WithCountsSignature {
  Args: {
    pending: CountedOption[];
    counted?: FilterChipOption[];
    realms: string[];
    context?: CardContext;
  };
  Blocks: { default: [FilterChipOption[]] };
}

// Yields the options with each one's whole-set total, read from the search
// response's meta so no card is loaded for a count. Each level counts one
// option and nests the next, because a search yields only inside its block.
class WithCounts extends GlimmerComponent<WithCountsSignature> {
  get counted() {
    return this.args.counted ?? [];
  }

  get next() {
    return this.args.pending[0];
  }

  get rest() {
    return this.args.pending.slice(1);
  }

  get uncounted() {
    return [...this.counted, ...this.args.pending];
  }

  get wireQuery(): SearchEntryWireQuery {
    return {
      ...searchEntryWireQueryFromQuery(this.next.query),
      realms: this.args.realms,
      page: { size: 1 },
    };
  }

  addCount = (isLoading: boolean, total: number | undefined) => [
    ...this.counted,
    { ...this.next, count: isLoading ? undefined : total },
  ];

  <template>
    {{#if this.next}}
      {{#if @context.searchResultsComponent}}
        <@context.searchResultsComponent @query={{this.wireQuery}} as |results|>
          <WithCounts
            @pending={{this.rest}}
            @counted={{this.addCount results.isLoading results.meta.page.total}}
            @realms={{@realms}}
            @context={{@context}}
            as |options|
          >
            {{yield options}}
          </WithCounts>
        </@context.searchResultsComponent>
      {{else}}
        {{yield this.uncounted}}
      {{/if}}
    {{else}}
      {{yield this.counted}}
    {{/if}}
  </template>
}

interface GalleryToolbarSignature {
  Args: {
    listingModule: string;
    allQuery: Query; // what the 'All' chip counts
    hiddenTypes: readonly string[]; // type keys that get no chip
    activeType: string; // 'all' or a type key
    onSelectType: (key: string) => void;
    activeSort: GallerySortOption;
    onSelectSort: (option: GallerySortOption) => void;
    realms: string[];
    context?: CardContext;
  };
  Element: HTMLDivElement;
}

export default class GalleryToolbar extends GlimmerComponent<GalleryToolbarSignature> {
  private queryForName(name: string): Query {
    return {
      filter: {
        on: {
          // @ts-expect-error module href is a string; CodeRef typing is stricter
          module: this.args.listingModule,
          name,
        },
      },
    };
  }

  get typeOptions(): CountedOption[] {
    return [
      { value: 'all', label: 'All', query: this.args.allQuery },
      ...PILL_TYPE_KEYS.map((key) => {
        let { label, colorVar } = typeMetaForKey(key);
        return {
          value: key,
          label,
          hue: `var(${colorVar})`,
          query: this.queryForName(`${label}Listing`),
        };
      }),
    ];
  }

  // Hidden types are still counted: a different number of counts would nest the
  // toolbar at a different depth and rebuild it, dropping keyboard focus.
  shownTypes = (types: FilterChipOption[]) =>
    types.filter(({ value }) => !this.args.hiddenTypes.includes(value));

  selectSort = (id: string) => {
    let option = GALLERY_SORT_OPTIONS.find((o) => o.id === id);
    if (option) {
      this.args.onSelectSort(option);
    }
  };

  <template>
    {{! The counts wrap the bar, not a slot: a search renders a boxless element
        around its block, which LayoutControl would measure as empty. }}
    <WithCounts
      @pending={{this.typeOptions}}
      @realms={{@realms}}
      @context={{@context}}
      as |types|
    >
      <LayoutControl
        @label='Filter and sort listings'
        @controlHeight='2rem'
        class='toolbar'
        ...attributes
        as |lc|
      >
        <lc.Slot
          @id='type'
          @label='Type'
          @priority={{1}}
          @forms={{FILTER_FORMS}}
          as |form|
        >
          {{#if (eq form 'dropdown')}}
            <PickMenu
              @label='Type'
              @options={{this.shownTypes types}}
              @value={{@activeType}}
              @onSelect={{@onSelectType}}
              @icon={{FilterIcon}}
              data-test-type-menu
            />
          {{else}}
            <FilterChips
              class='type-chips'
              @label='Type'
              @appearance='outlined'
              @display={{if (eq form 'few') 'few' 'all'}}
              @visibleCount={{2}}
              @moreLabel='more types'
              @options={{this.shownTypes types}}
              @reserveCounts={{true}}
              @value={{@activeType}}
              @onValueChange={{@onSelectType}}
              data-test-type-pills
            />
          {{/if}}
          {{#if (eq form 'chips')}}
            <Divider
              @orientation='vertical'
              class='toolbar-divider'
              aria-hidden='true'
              data-test-toolbar-divider
            />
          {{/if}}
        </lc.Slot>
        <lc.Slot
          @id='sort'
          @label='Sort by'
          @priority={{0}}
          @forms={{SORT_FORMS}}
          as |form|
        >
          <PickMenu
            class={{if (eq form 'label') 'sort-with-label'}}
            @label='Sort by'
            @options={{SORT_CHOICES}}
            @value={{@activeSort.id}}
            @onSelect={{this.selectSort}}
            @icon={{@activeSort.icon}}
            @display={{if (eq form 'icon') 'icon' 'label'}}
            data-test-catalog-sort
          />
        </lc.Slot>
      </LayoutControl>
    </WithCounts>

    <style scoped>
      /* Shares the spare room equally, so the divider sits midway between the
         chips and the sort. */
      .toolbar {
        justify-content: space-between;
      }
      /* FilterChips reads these two tokens for an unselected chip's label and
         count. The theme's own values are too faint on the page background. */
      .type-chips {
        --muted-foreground: color-mix(
          in oklab,
          var(--foreground) 75%,
          var(--background)
        );
        --ink-3: var(--muted-foreground);
      }
      /* The row's own gap spaces the divider. */
      .toolbar-divider {
        --pretui-divider-spacing: 0;
      }
      /* Fits the longest label, so the row holds still when the sort changes. */
      .sort-with-label {
        --pretui-button-min-w: 8.5rem;
      }
    </style>
  </template>
}
