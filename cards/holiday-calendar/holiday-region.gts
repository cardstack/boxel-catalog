import { markDefinition } from '@cardstack/base/mark-definition';
import {
  CardDef,
  Component,
  StringField,
  contains,
  containsMany,
  field,
  linksTo,
} from '@cardstack/base/card-api';
import BooleanField from '@cardstack/base/boolean';
import CountryField from '@cardstack/base/country';
import NumberField from '@cardstack/base/number';
import TextAreaField from '@cardstack/base/text-area';
import UrlField from '@cardstack/base/url';
import enumField from '@cardstack/base/enum';
import MapPinnedIcon from '@cardstack/boxel-icons/map-pinned';
import ScaleIcon from '@cardstack/boxel-icons/scale';
import { EntityDisplay } from '@cardstack/pretui/components/entity-display';

import { Detail, Metric, RichFittedCard } from '../shared/rich-fitted-card';
import { WEEKDAYS } from './observed-days';

export const WeekdayField = markDefinition(
  enumField(StringField, {
    displayName: 'Weekday',
    options: WEEKDAYS.map((value) => ({
      value,
      label: value[0]!.toUpperCase() + value.slice(1),
    })),
  }),
);

export const HolidayMoveField = markDefinition(
  enumField(StringField, {
    displayName: 'Holiday Move',
    options: [
      { value: 'none', label: "Doesn't move" },
      { value: 'rest-day', label: 'Off the rest day, to the next working day' },
      { value: 'day-off', label: 'Off any day off, to the next working day' },
      {
        value: 'nearest',
        label: 'Off any day off, to the nearest working day',
      },
    ],
  }),
);

/**
 * What an employer must give under one place's employment law. Several states
 * can share a law, and one country can have more than one.
 */
export class HolidayLaw extends CardDef {
  static displayName = 'Holiday Law';
  static icon = ScaleIcon;

  @field name = contains(StringField);
  @field section = contains(StringField, {
    description: 'The section that sets the holidays, such as s.60D',
  });
  @field source = contains(UrlField);
  @field minimumDays = contains(NumberField, {
    description: 'Paid holidays an employer must give in a year',
  });
  @field compulsoryDays = contains(NumberField, {
    description: 'How many of those the law names; the employer picks the rest',
  });
  @field moves = contains(HolidayMoveField, {
    description: "Where a holiday goes when it falls on a day staff don't work",
  });
  @field offDayOwed = contains(BooleanField, {
    description:
      "Something is owed for a holiday on a day off that isn't the rest day",
  });
  @field compulsoryReplaceable = contains(BooleanField, {
    description:
      'A holiday the law names can also be replaced by another day the company and its staff agree on',
  });
  @field noticeBeforeYear = contains(BooleanField, {
    description:
      'Staff must be told the chosen holidays before the year starts',
  });
  @field notes = contains(TextAreaField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: HolidayLaw) {
      return this.cardInfo?.name?.trim() || this.name || 'Untitled Holiday Law';
    },
  });

  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <div class='law'>
        <EntityDisplay @title={{@model.cardTitle}} @subtitle={{@model.section}}>
          <:visual><ScaleIcon
              width='1rem'
              height='1rem'
              aria-hidden='true'
            /></:visual>
        </EntityDisplay>
        {{#if @model.notes}}<p>{{@model.notes}}</p>{{/if}}
      </div>
      <style scoped>
        .law {
          display: grid;
          gap: var(--boxel-sp-xs);
          padding: var(--boxel-sp-sm);
        }
        p {
          color: var(--muted-foreground);
          font-size: var(--boxel-font-size-sm);
        }
      </style>
    </template>
  };

  static fitted = class Fitted extends Component<typeof this> {
    <template>
      <RichFittedCard>
        <:title><@fields.cardTitle /></:title>
        <:subtitle>{{@model.section}}</:subtitle>
        <:metric><Metric
            @value='{{@model.minimumDays}}'
            @label='paid holidays a year'
          /></:metric>
        <:details>
          <Detail @label='Named by law' @value='{{@model.compulsoryDays}}' />
        </:details>
      </RichFittedCard>
    </template>
  };
}

/** A state, or a whole country that has no states with their own holidays. */
export class HolidayRegion extends CardDef {
  static displayName = 'Holiday Region';
  static icon = MapPinnedIcon;

  @field name = contains(StringField);
  @field country = contains(CountryField);
  @field code = contains(StringField, {
    description: 'ISO 3166 code, such as MY-14 or SG',
  });
  @field law = linksTo(() => HolidayLaw);
  @field restDay = contains(WeekdayField, {
    description: 'The usual weekly rest day; a company can set its own',
  });
  @field offDays = containsMany(WeekdayField, {
    description: 'The other usual day off',
  });

  @field cardTitle = contains(StringField, {
    computeVia: function (this: HolidayRegion) {
      return (
        this.cardInfo?.name?.trim() || this.name || 'Untitled Holiday Region'
      );
    },
  });

  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <div class='region'>
        <EntityDisplay
          @title={{@model.cardTitle}}
          @subtitle={{@model.country.name}}
        >
          <:visual><MapPinnedIcon
              width='1rem'
              height='1rem'
              aria-hidden='true'
            /></:visual>
        </EntityDisplay>
      </div>
      <style scoped>
        .region {
          padding: var(--boxel-sp-sm);
        }
      </style>
    </template>
  };

  static fitted = class Fitted extends Component<typeof this> {
    <template>
      <RichFittedCard>
        <:title><@fields.cardTitle /></:title>
        <:subtitle>{{@model.country.name}}</:subtitle>
        <:details>
          <Detail @label='Rest day'><@fields.restDay @format='atom' /></Detail>
          <Detail @label='Law' @value={{@model.law.cardTitle}} />
        </:details>
      </RichFittedCard>
    </template>
  };
}
