import GlimmerComponent from '@glimmer/component';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { htmlSafe } from '@ember/template';
import { type CardContext } from '@cardstack/base/card-api';
import {
  type SearchEntryWireQuery,
  type SearchResultsYield,
  searchEntryWireQueryFromQuery,
} from '@cardstack/runtime-common';

import { BoxelButton } from '@cardstack/boxel-ui/components';
import { cn } from '@cardstack/boxel-ui/helpers';
import { PILL_TYPE_KEYS, typeMetaForKey } from '../listing/listing-type-meta';

interface PillModel {
  key: string; // 'all' | type key
  label: string;
  colorVar: string;
}

const PILLS: PillModel[] = [
  { key: 'all', label: 'All', colorVar: '--foreground' },
  ...PILL_TYPE_KEYS.map((key) => {
    let { label, colorVar } = typeMetaForKey(key);
    return { key, label, colorVar };
  }),
];

interface PillRowSignature {
  Args: {
    showcaseExcludedKeys: readonly string[];
    hiddenKeys: readonly string[];
    activeKey: string;
    onSelect: (key: string) => void;
    results?: SearchResultsYield;
  };
}

class PillRow extends GlimmerComponent<PillRowSignature> {
  get pills(): PillModel[] {
    return PILLS.filter(({ key }) => !this.args.hiddenKeys.includes(key));
  }

  // A string, so that a count of 0 still renders.
  private countFor = ({ key, label }: PillModel): string | undefined => {
    let { results } = this.args;
    if (!results || results.isLoading) {
      return undefined;
    }
    // ponytail: counts the rows on the page, which the server caps at 500.
    // Past that many listings the pills need a server-side count.
    let countOf = (typeLabel: string) =>
      results.entries.filter(({ item }) => {
        let type = item?.meta.adoptsFrom;
        return type && 'name' in type && type.name === `${typeLabel}Listing`;
      }).length;
    if (key === 'all') {
      return String(
        this.args.showcaseExcludedKeys.reduce(
          (total, excluded) => total - countOf(typeMetaForKey(excluded).label),
          results.meta.page.total,
        ),
      );
    }
    return String(countOf(label));
  };

  private dotStyle = (colorVar: string) =>
    htmlSafe(`background: var(${colorVar}, #16161c);`);

  private isActive = (key: string) => key === this.args.activeKey;

  <template>
    {{#each this.pills key='key' as |pill|}}
      <BoxelButton
        @kind='text-only'
        @size='auto'
        class={{cn 'pill' is-active=(this.isActive pill.key)}}
        data-test-type-pill={{pill.key}}
        {{on 'click' (fn @onSelect pill.key)}}
      >
        <span class='pill-dot' style={{this.dotStyle pill.colorVar}}></span>
        {{pill.label}}
        {{#let (this.countFor pill) as |count|}}
          {{#if count}}
            <span class='count' data-test-type-pill-count>{{count}}</span>
          {{/if}}
        {{/let}}
      </BoxelButton>
    {{/each}}

    <style scoped>
      .count {
        opacity: 0.55;
        font-variant-numeric: tabular-nums;
      }
      .pill {
        display: inline-flex;
        align-items: center;
        gap: 0.5rem;
        padding: 0.5625rem 0.9375rem;
        border-radius: 999px;
        cursor: pointer;
        font: 600 0.78rem/1 var(--font-sans, 'IBM Plex Sans', sans-serif);
        transition: all 130ms ease;
        border: 1px solid var(--border, #ddd8cb);
        background: var(--card, #fff);
        color: var(--foreground, #46433c);
      }
      .pill.is-active {
        border-color: var(--foreground, #16161c);
        background: var(--foreground, #16161c);
        color: var(--background, #fff);
      }
      .pill-dot {
        width: 0.4375rem;
        height: 0.4375rem;
        border-radius: 50%;
      }
    </style>
  </template>
}

interface PillsSignature {
  Args: {
    listingModule: string;
    showcaseExcludedKeys: readonly string[]; // type keys the 'All' pill leaves out
    hiddenKeys: readonly string[]; // type keys that get no pill
    activeKey: string; // 'all' or a type key
    onSelect: (key: string) => void;
    realms: string[];
    context?: CardContext;
  };
  Element: HTMLElement;
}

export default class TypeFilterPills extends GlimmerComponent<PillsSignature> {
  // One search counts every type. It asks for names only, so its rows bring no
  // tile HTML and no stylesheets.
  get countQuery(): SearchEntryWireQuery {
    return {
      ...searchEntryWireQueryFromQuery(
        {
          filter: {
            on: {
              // @ts-expect-error module href is a string; CodeRef typing is stricter
              module: this.args.listingModule,
              name: 'Listing',
            },
          },
        },
        { fields: ['item.name'] },
      ),
      realms: this.args.realms,
    };
  }

  <template>
    <div class='type-pills' data-test-type-pills ...attributes>
      {{#if @context.searchResultsComponent}}
        <@context.searchResultsComponent
          @query={{this.countQuery}}
          as |results|
        >
          <PillRow
            @showcaseExcludedKeys={{@showcaseExcludedKeys}}
            @hiddenKeys={{@hiddenKeys}}
            @activeKey={{@activeKey}}
            @onSelect={{@onSelect}}
            @results={{results}}
          />
        </@context.searchResultsComponent>
      {{else}}
        <PillRow
          @showcaseExcludedKeys={{@showcaseExcludedKeys}}
          @hiddenKeys={{@hiddenKeys}}
          @activeKey={{@activeKey}}
          @onSelect={{@onSelect}}
        />
      {{/if}}
    </div>

    <style scoped>
      .type-pills {
        display: flex;
        flex-wrap: wrap;
        gap: 0.5rem;
      }
    </style>
  </template>
}
