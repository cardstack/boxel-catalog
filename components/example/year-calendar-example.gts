import {
  CardDef,
  Component,
  FieldDef,
  contains,
  containsMany,
  field,
} from '@cardstack/base/card-api';
import DateField from '@cardstack/base/date';
import NumberField from '@cardstack/base/number';
import StringField from '@cardstack/base/string';
import { concat } from '@ember/helper';
import CalendarDaysIcon from '@cardstack/boxel-icons/calendar-days';

import { YearCalendar, type YearMark } from '../year-calendar';

export class YearCalendarExampleMark extends FieldDef {
  static displayName = 'Year Calendar Example Mark';

  @field label = contains(StringField);
  @field date = contains(DateField);
  @field tone = contains(StringField);

  static embedded = class Embedded extends Component<typeof this> {
    <template><@fields.date /> · <@fields.label /></template>
  };
}

const TONES = ['primary', 'accent', 'secondary'] as const;

function isoDay(date: Date): string {
  let month = String(date.getMonth() + 1).padStart(2, '0');
  return `${date.getFullYear()}-${month}-${String(date.getDate()).padStart(2, '0')}`;
}

class ExampleView extends Component<typeof YearCalendarExample> {
  weekend = [0, 6];

  get year(): number {
    return this.args.model.year ?? new Date().getFullYear();
  }

  get marks(): YearMark[] {
    let used = new Map<string, number>();
    return (this.args.model.marks ?? []).flatMap((mark) => {
      if (!mark.date) {
        return [];
      }
      // By label, not position, so removing one mark doesn't move the others.
      let label = mark.label ?? '';
      let count = (used.get(label) ?? 0) + 1;
      used.set(label, count);
      return [
        {
          id: `${label}-${count}`,
          date: isoDay(mark.date),
          label,
          tone: TONES.find((tone) => tone === mark.tone) ?? 'primary',
        },
      ];
    });
  }

  <template>
    <div class='example'>
      <h2><@fields.cardTitle /></h2>
      <YearCalendar
        @id={{concat @model.id '-year'}}
        @year={{this.year}}
        @marks={{this.marks}}
        @weekStartsOn={{1}}
        @offDays={{this.weekend}}
      >
        <:day as |marks|>
          {{#each marks key='id' as |mark|}}<p>{{mark.label}}</p>{{/each}}
        </:day>
      </YearCalendar>
    </div>
    <style scoped>
      .example {
        display: grid;
        gap: var(--boxel-sp-lg);
        padding: var(--boxel-sp-lg);
      }
    </style>
  </template>
}

export class YearCalendarExample extends CardDef {
  static displayName = 'Year Calendar Example';
  static icon = CalendarDaysIcon;
  static prefersWideFormat = true;

  @field year = contains(NumberField);
  @field marks = containsMany(YearCalendarExampleMark);

  static isolated = ExampleView;
  static embedded = ExampleView;
}
