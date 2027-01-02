// Channels: where we can post about Boxel (self-promo allowed) and where we only engage.
import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { SearchInput } from '@cardstack/pretui/components/search-input';
import { FilterChips } from '@cardstack/pretui/components/filter-chips';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import {
  CHANNEL_SHOW,
  filterChannels,
  type ChannelShow,
  type PromoChannel,
} from '../channels';
import type { SectionSignature } from './context';

const NO_REGION = 'No region set';

export class ChannelsSection extends Component<SectionSignature> {
  @tracked filter: ChannelShow = 'all';
  @tracked q = '';

  get shown() {
    return filterChannels(this.args.fw.channels, this.filter, this.q);
  }
  /** Every match, under the region its card names. */
  get groups() {
    let byRegion = new Map<string, PromoChannel[]>();
    for (let c of this.shown) {
      let region = c.region?.trim() || NO_REGION;
      byRegion.set(region, [...(byRegion.get(region) ?? []), c]);
    }
    return [...byRegion]
      .map(([region, rows]) => ({ region, rows }))
      .sort(
        (a, b) =>
          Number(a.region === NO_REGION) - Number(b.region === NO_REGION) ||
          a.region.localeCompare(b.region),
      );
  }
  get promoCount() {
    return this.args.fw.channels.filter((c) => c.allowSelfPromotion).length;
  }
  setFilter = (f: string) => (this.filter = f as ChannelShow);
  search = (v: string) => (this.q = v);
  filterOptions = CHANNEL_SHOW;

  <template>
    <section class='head'>
      <h1>Channels</h1>
      <p class='lede'>
        Where to post and where to engage.
        {{this.promoCount}}
        of
        {{@fw.channels.length}}
        allow self-promotion; everywhere else, answer questions and share build
        stories, and mention Boxel only when it's the answer. Rules change: read
        the sidebar before posting.
      </p>
      <div class='search'><SearchInput
          @placeholder='Search channels: reddit, discord, malaysia, claude, weekly thread…'
          @value={{this.q}}
          @onInput={{this.search}}
          aria-label='Search channels'
          data-test-channel-search
        /></div>
      <FilterChips
        @options={{this.filterOptions}}
        @value={{this.filter}}
        @onValueChange={{this.setFilter}}
        @label='Filter channels'
      />
    </section>

    {{#each this.groups as |g|}}
      <section
        class='group'
        aria-label={{g.region}}
        data-test-channel-group={{g.region}}
      >
        <h2>{{g.region}} · {{g.rows.length}}</h2>
        <div class='list'>
          {{#each g.rows key='id' as |c|}}
            <button
              type='button'
              class='row'
              data-test-channel={{c.name}}
              {{on 'click' (fn @fw.open c)}}
            >
              {{#let (@fw.cmp c) as |C|}}<C
                  @format='embedded'
                  @displayContainer={{false}}
                />{{/let}}
            </button>
          {{/each}}
        </div>
      </section>
    {{else}}
      <p class='quiet'>No channel matches.</p>
    {{/each}}

    <style scoped>
      .head {
        display: grid;
        gap: 10px;
        margin-bottom: 18px;
      }
      h1 {
        margin: 0;
        font: 500 36px/1.1 var(--fw-display, sans-serif);
        letter-spacing: -0.025em;
      }
      h2 {
        margin: 0 0 8px;
        font: 500 20px/1.2 var(--fw-display, sans-serif);
      }
      .lede {
        margin: 0;
        max-width: 72ch;
        font-size: 16px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .search {
        max-width: 35rem;
      }
      .row:focus-visible {
        outline: 2px solid var(--fw-ring, #131416);
        outline-offset: 2px;
      }
      .group {
        margin-bottom: 20px;
      }
      .list {
        display: grid;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 14px;
        background: var(--fw-panel, #fff);
        overflow: hidden;
      }
      .row {
        all: unset;
        box-sizing: border-box;
        width: 100%;
        cursor: pointer;
        border-top: 1px solid var(--fw-line-soft, #eae9e4);
      }
      .row:first-child {
        border-top: 0;
      }
      .row:hover {
        background: var(--fw-sunk, #fafaf8);
      }
      .quiet {
        margin: 0;
        color: var(--fw-muted, #5f5d57);
        font-size: 14px;
      }
    </style>
  </template>
}
