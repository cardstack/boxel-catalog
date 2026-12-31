import GlimmerComponent from '@glimmer/component';
import { cn, eq, not } from '@cardstack/pretui/helpers';
import type { ComponentLike } from '@glint/template';
import { type CardContext } from '@cardstack/base/card-api';
import {
  type AnyFilter,
  type SearchEntryWireQuery,
  type SearchResultsYield,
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
// Holds two digits and the slot's padding, so no chip changes width when its
// count arrives or follows a search.
const COUNT_SLOT = 4;
const SORT_FORMS = [
  { name: 'label', minWidth: 9 },
  { name: 'icon', minWidth: 2 },
];

const TYPE_OPTIONS: FilterChipOption[] = [
  { value: 'all', label: 'All' },
  ...PILL_TYPE_KEYS.map((key) => {
    let { plural, colorVar } = typeMetaForKey(key);
    return { value: key, label: plural, hue: `var(${colorVar})` };
  }),
];

interface WithCountsSignature {
  Args: {
    listingModule: string;
    showcaseExcludedTypes: readonly string[];
    searchFilter?: AnyFilter;
    realms: string[];
    context?: CardContext;
  };
  Blocks: { default: [FilterChipOption[]] };
}

// Yields the type options with their counts, all read from one search. It asks
// for names only, so its rows bring no tile HTML and no stylesheets. Such a
// search leaves out a listing that failed to index, which the grid still shows,
// so a count can be lower than its grid.
class WithCounts extends GlimmerComponent<WithCountsSignature> {
  get wireQuery(): SearchEntryWireQuery {
    return {
      ...searchEntryWireQueryFromQuery(
        {
          filter: {
            on: {
              // @ts-expect-error module href is a string; CodeRef typing is stricter
              module: this.args.listingModule,
              name: 'Listing',
            },
            every: this.args.searchFilter ? [this.args.searchFilter] : [],
          },
        },
        { fields: ['item.name'] },
      ),
      realms: this.args.realms,
    };
  }

  withCounts = (results: SearchResultsYield): FilterChipOption[] => {
    // The counts come from the rows, so they stay blank when the search failed
    // or returned only some of the listings (the server returns at most 500).
    if (
      results.isLoading ||
      results.errors ||
      results.entries.length < results.meta.page.total
    ) {
      return TYPE_OPTIONS;
    }
    let countOf = (key: string) => {
      let name = `${typeMetaForKey(key).label}Listing`;
      return results.entries.filter(({ item }) => {
        let type = item?.meta.adoptsFrom;
        return type && 'name' in type && type.name === name;
      }).length;
    };
    let showcaseTotal = this.args.showcaseExcludedTypes.reduce(
      (total, key) => total - countOf(key),
      results.meta.page.total,
    );
    return TYPE_OPTIONS.map(({ value, label, hue }) => {
      let count = value === 'all' ? showcaseTotal : countOf(value);
      let isDimmed = count === 0 && hue;
      return {
        value,
        label,
        count,
        hue: isDimmed ? `color-mix(in oklab, ${hue} 30%, transparent)` : hue,
      };
    });
  };

  <template>
    {{#if @context.searchResultsComponent}}
      <@context.searchResultsComponent @query={{this.wireQuery}} as |results|>
        {{yield (this.withCounts results)}}
      </@context.searchResultsComponent>
    {{else}}
      {{yield TYPE_OPTIONS}}
    {{/if}}
  </template>
}

interface GalleryToolbarSignature {
  Args: {
    listingModule: string;
    showcaseExcludedTypes: readonly string[]; // type keys the 'All' chip leaves out
    showTypes: boolean; // whether the type can be chosen
    searchFilter?: AnyFilter; // narrows the counts to what a search matches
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
  emptyTypes = (types: FilterChipOption[]) =>
    types
      .filter(({ count }) => count === 0)
      .map(({ value }) => value)
      .join(' ');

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
      @listingModule={{@listingModule}}
      @showcaseExcludedTypes={{@showcaseExcludedTypes}}
      @searchFilter={{@searchFilter}}
      @realms={{@realms}}
      @context={{@context}}
      as |types|
    >
      <LayoutControl
        @label='Filter and sort listings'
        @controlHeight='2rem'
        class={{cn 'toolbar' sort-only=(not @showTypes)}}
        ...attributes
        as |lc|
      >
        {{#if @showTypes}}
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
                @options={{types}}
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
                @options={{types}}
                @reserveCounts={{true}}
                @countDigits={{COUNT_SLOT}}
                @value={{@activeType}}
                @onValueChange={{@onSelectType}}
                data-empty-types={{this.emptyTypes types}}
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
        {{/if}}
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
      .toolbar.sort-only {
        justify-content: flex-end;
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
      /* Dims a type with no listings and leaves it in place. FilterChips has
         no state for one of its options, so this reaches its label. */
      .type-chips[data-empty-types~='all']
        :deep(label:has(input[value='all']:not(:checked))),
      .type-chips[data-empty-types~='app']
        :deep(label:has(input[value='app']:not(:checked))),
      .type-chips[data-empty-types~='card']
        :deep(label:has(input[value='card']:not(:checked))),
      .type-chips[data-empty-types~='component']
        :deep(label:has(input[value='component']:not(:checked))),
      .type-chips[data-empty-types~='field']
        :deep(label:has(input[value='field']:not(:checked))) {
        opacity: 0.8;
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
