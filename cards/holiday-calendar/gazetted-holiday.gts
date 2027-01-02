import { markDefinition } from '@cardstack/base/mark-definition';
import {
  CardDef,
  Component,
  StringField,
  contains,
  field,
  linksTo,
  linksToMany,
} from '@cardstack/base/card-api';
import BooleanField from '@cardstack/base/boolean';
import CountryField from '@cardstack/base/country';
import DateField from '@cardstack/base/date';
import NumberField from '@cardstack/base/number';
import UrlField from '@cardstack/base/url';
import enumField from '@cardstack/base/enum';
import CalendarHeartIcon from '@cardstack/boxel-icons/calendar-heart';
import ScrollTextIcon from '@cardstack/boxel-icons/scroll-text';
import { EntityDisplay } from '@cardstack/pretui/components/entity-display';
import { FormatDate } from '@cardstack/pretui/components/format-date';
import { StatusChip } from '@cardstack/pretui/components/status-chip';

import { Detail, RichFittedCard } from '../shared/rich-fitted-card';
import { HolidayRegion } from './holiday-region';

export const HolidayStandingField = markDefinition(
  enumField(StringField, {
    displayName: 'Holiday Standing',
    options: [
      { value: 'compulsory', label: 'Compulsory' },
      { value: 'choice', label: "Employer's choice" },
      { value: 'appointed', label: 'Specially appointed' },
    ],
  }),
);

/** The official notice the holidays of one country and year come from. */
export class Gazette extends CardDef {
  static displayName = 'Gazette';
  static icon = ScrollTextIcon;

  @field name = contains(StringField);
  @field authority = contains(StringField);
  @field country = contains(CountryField);
  @field year = contains(NumberField);
  @field source = contains(UrlField);
  @field isCalculated = contains(BooleanField, {
    description:
      'The dates were worked out by a public data set and not read from the notice',
  });

  @field cardTitle = contains(StringField, {
    computeVia: function (this: Gazette) {
      return this.cardInfo?.name?.trim() || this.name || 'Untitled Gazette';
    },
  });

  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <div class='gazette'>
        <EntityDisplay
          @title={{@model.cardTitle}}
          @subtitle={{@model.authority}}
        >
          <:visual><ScrollTextIcon
              width='1rem'
              height='1rem'
              aria-hidden='true'
            /></:visual>
        </EntityDisplay>
      </div>
      <style scoped>
        .gazette {
          padding: var(--boxel-sp-sm);
        }
      </style>
    </template>
  };

  static fitted = class Fitted extends Component<typeof this> {
    <template>
      <RichFittedCard>
        <:title><@fields.cardTitle /></:title>
        <:subtitle>{{@model.authority}}</:subtitle>
        <:details>
          <Detail @label='Country' @value={{@model.country.name}} />
        </:details>
      </RichFittedCard>
    </template>
  };
}

/**
 * One holiday on one date, in every region that keeps it. Correct a date here
 * and each calendar that gives the holiday offers to publish the change.
 */
export class GazettedHoliday extends CardDef {
  static displayName = 'Gazetted Holiday';
  static icon = CalendarHeartIcon;

  @field name = contains(StringField);
  @field date = contains(DateField);
  @field movedTo = contains(DateField, {
    description: 'The day the gazette gives in its place, when it names one',
  });
  /** What a year is searched by: New Year's Day can be given in December. */
  @field dayOff = contains(DateField, {
    computeVia: function (this: GazettedHoliday) {
      return this.movedTo ?? this.date;
    },
  });
  @field standing = contains(HolidayStandingField);
  @field tentative = contains(BooleanField, {
    description: 'The gazette says this date may still change',
  });
  @field gazette = linksTo(() => Gazette);
  @field regions = linksToMany(() => HolidayRegion);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: GazettedHoliday) {
      return (
        this.cardInfo?.name?.trim() || this.name || 'Untitled Gazetted Holiday'
      );
    },
  });

  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <div class='holiday'>
        <EntityDisplay @title={{@model.cardTitle}}>
          <:visual><CalendarHeartIcon
              width='1rem'
              height='1rem'
              aria-hidden='true'
            /></:visual>
          <:meta>
            {{#if @model.date}}<FormatDate
                @date={{@model.date}}
                @dateStyle='full'
              />{{/if}}
          </:meta>
        </EntityDisplay>
        {{#if @model.tentative}}
          <StatusChip @value='May change' @tone='warning' />
        {{/if}}
      </div>
      <style scoped>
        .holiday {
          display: flex;
          flex-wrap: wrap;
          align-items: center;
          justify-content: space-between;
          gap: var(--boxel-sp-xs);
          padding: var(--boxel-sp-sm);
        }
      </style>
    </template>
  };

  static fitted = class Fitted extends Component<typeof this> {
    <template>
      <RichFittedCard>
        <:title><@fields.cardTitle /></:title>
        <:status>{{#if @model.tentative}}<StatusChip
              @value='May change'
              @tone='warning'
            />{{/if}}</:status>
        <:subtitle>{{#if @model.date}}<FormatDate
              @date={{@model.date}}
              @dateStyle='full'
            />{{/if}}</:subtitle>
        <:details>
          <Detail @label='Standing'><@fields.standing @format='atom' /></Detail>
          <Detail @label='Gazette' @value={{@model.gazette.cardTitle}} />
        </:details>
      </RichFittedCard>
    </template>
  };
}
