import { htmlSafe } from '@ember/template';
import {
  CardDef,
  Component,
  FieldDef,
  contains,
  containsMany,
  field,
  linksTo,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import DateField from '@cardstack/base/date';
import ImageDef from '@cardstack/base/image-file-def';
import PhotoIcon from '@cardstack/boxel-icons/image';
import FlagIcon from '@cardstack/boxel-icons/flag';
import ChartIcon from '@cardstack/boxel-icons/chart-column';

// The cards the product launch deck puts on its slides: a photo, one step of
// the plan, and the orders so far.

export class LaunchPhoto extends CardDef {
  static displayName = 'Launch Photo';
  static icon = PhotoIcon;

  @field photo = linksTo(() => ImageDef);
  // shown under the photo; without one the photo fills the tile
  @field caption = contains(StringField);

  static fitted = class Fitted extends Component<typeof LaunchPhoto> {
    get src() {
      let photo = this.args.model.photo;
      return photo?.url ?? photo?.sourceUrl ?? photo?.id;
    }
    <template>
      <figure class='launch-photo'>
        {{#if this.src}}
          <img src={{this.src}} alt={{@model.cardTitle}} />
        {{else}}
          <span class='empty'><PhotoIcon
              width='32'
              height='32'
              aria-hidden='true'
            /></span>
        {{/if}}
        {{#if @model.caption}}
          <figcaption><@fields.caption /></figcaption>
        {{/if}}
      </figure>
      <style scoped>
        .launch-photo {
          display: flex;
          flex-direction: column;
          height: 100%;
          margin: 0;
          overflow: hidden;
          background-color: var(--card);
          color: var(--card-foreground);
        }
        img,
        .empty {
          flex: 1;
          min-height: 0;
          width: 100%;
        }
        img {
          display: block;
          object-fit: cover;
        }
        .empty {
          display: grid;
          place-items: center;
          background-color: var(--muted);
        }
        figcaption {
          padding: var(--boxel-sp-sm) var(--boxel-sp);
          font-size: var(--boxel-font-size-lg);
          font-weight: 600;
          line-height: 1.3;
        }
        @container fitted-card (height < 150px) {
          figcaption {
            display: none;
          }
        }
      </style>
    </template>
  };
}

export class LaunchStep extends CardDef {
  static displayName = 'Launch Step';
  static icon = FlagIcon;

  @field date = contains(DateField);
  @field detail = contains(StringField);

  static fitted = class Fitted extends Component<typeof LaunchStep> {
    <template>
      <div class='launch-step'>
        <p class='date'><@fields.date /></p>
        <h3 class='name'><@fields.cardTitle /></h3>
        <p class='detail'><@fields.detail /></p>
      </div>
      <style scoped>
        .launch-step {
          display: flex;
          flex-direction: column;
          gap: var(--boxel-sp-xs);
          height: 100%;
          padding: var(--boxel-sp-lg);
          overflow: hidden;
          border-top: 6px solid var(--primary);
          background-color: var(--card);
          color: var(--card-foreground);
        }
        .date {
          color: var(--muted-foreground);
          font-size: var(--boxel-font-size);
          font-weight: 600;
        }
        .name {
          font-size: var(--boxel-font-size-xl);
          font-weight: 700;
          line-height: 1.2;
        }
        .detail {
          font-size: var(--boxel-font-size-lg);
          line-height: 1.4;
        }
        @container fitted-card (height < 150px) or (width < 240px) {
          .launch-step {
            gap: 0;
            padding: var(--boxel-sp-4xs) var(--boxel-sp-xs);
          }
          .name {
            font-size: var(--boxel-font-size);
          }
          .detail {
            display: none;
          }
        }
      </style>
    </template>
  };
}

export class OrderWeek extends FieldDef {
  static displayName = 'Order Week';
  @field week = contains(StringField);
  @field orders = contains(NumberField);

  static embedded = class Embedded extends Component<typeof OrderWeek> {
    <template><@fields.week />: <@fields.orders /></template>
  };
}

export class WeeklyOrders extends CardDef {
  static displayName = 'Weekly Orders';
  static icon = ChartIcon;

  @field weeks = containsMany(OrderWeek);

  static fitted = class Fitted extends Component<typeof WeeklyOrders> {
    // each bar's height is its share of the best week
    get bars() {
      let weeks = this.args.model.weeks ?? [];
      let best = Math.max(1, ...weeks.map((w) => w.orders ?? 0));
      return weeks.map((w) => ({
        week: w.week,
        orders: w.orders ?? 0,
        style: htmlSafe(`--_share: ${(w.orders ?? 0) / best}`),
      }));
    }
    get latest() {
      return this.bars[this.bars.length - 1];
    }
    <template>
      <div class='weekly-orders'>
        <h3 class='name'><@fields.cardTitle /></h3>
        {{#if this.latest}}
          <p class='latest'>{{this.latest.week}} · {{this.latest.orders}}</p>
        {{/if}}
        <ol class='bars'>
          {{#each this.bars as |bar|}}
            <li style={{bar.style}}>
              <strong class='orders'>{{bar.orders}}</strong>
              <span class='bar' aria-hidden='true'></span>
              <span class='week'>{{bar.week}}</span>
            </li>
          {{/each}}
        </ol>
      </div>
      <style scoped>
        .weekly-orders {
          display: flex;
          flex-direction: column;
          gap: var(--boxel-sp);
          height: 100%;
          padding: var(--boxel-sp-lg) var(--boxel-sp-xl);
          overflow: hidden;
          background-color: var(--card);
          color: var(--card-foreground);
        }
        .name {
          font-size: var(--boxel-font-size-lg);
          font-weight: 700;
        }
        .latest {
          display: none;
          font-size: var(--boxel-font-size);
          font-variant-numeric: tabular-nums;
        }
        .bars {
          flex: 1;
          display: flex;
          gap: var(--boxel-sp-lg);
          min-height: 0;
          margin: 0;
          padding: 0;
          list-style: none;
        }
        li {
          --_label: 2rem;
          flex: 1;
          display: flex;
          flex-direction: column;
          justify-content: flex-end;
          min-width: 0;
          text-align: center;
        }
        .orders,
        .week {
          flex: 0 0 var(--_label);
          line-height: var(--_label);
          white-space: nowrap;
        }
        .orders {
          font-size: var(--boxel-font-size-lg);
          font-variant-numeric: tabular-nums;
        }
        .week {
          color: var(--muted-foreground);
          font-size: var(--boxel-font-size);
        }
        .bar {
          height: calc((100% - 2 * var(--_label)) * var(--_share));
          border-radius: var(--boxel-border-radius-sm)
            var(--boxel-border-radius-sm) 0 0;
          background-color: color-mix(in srgb, var(--primary) 35%, var(--card));
        }
        li:last-child .bar {
          background-color: var(--primary);
        }
        /* too small for the bars: the latest week in words */
        @container fitted-card (height < 200px) or (width < 360px) {
          .weekly-orders {
            gap: var(--boxel-sp-4xs);
            padding: var(--boxel-sp-xs);
          }
          .bars {
            display: none;
          }
          .latest {
            display: block;
          }
        }
        /* more weeks need a wider tile: 5 to 8, then 9 to 12 */
        @container fitted-card (width < 700px) {
          .bars:has(li:nth-child(5)) {
            display: none;
          }
          .latest:has(+ .bars li:nth-child(5)) {
            display: block;
          }
        }
        @container fitted-card (width < 1060px) {
          .bars:has(li:nth-child(9)) {
            display: none;
          }
          .latest:has(+ .bars li:nth-child(9)) {
            display: block;
          }
        }
      </style>
    </template>
  };
}
