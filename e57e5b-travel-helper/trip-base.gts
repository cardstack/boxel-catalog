// What a trip is, without its screens: the fields every card can name. The
// Trip card (trip.gts) adds the app on top. Pack Items, Snaps and Bags link
// to a trip through this class, so items.gts never imports trip.gts (which
// imports items.gts).
import {
  CardDef,
  FieldDef,
  field,
  contains,
  containsMany,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import TextAreaField from '@cardstack/base/text-area';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import DateField from '@cardstack/base/date';
import DateTimeField from '@cardstack/base/datetime';
import UrlField from '@cardstack/base/url';
import MarkdownField from '@cardstack/base/markdown';
import LuggageIcon from '@cardstack/boxel-icons/luggage';

// one day at one stop: a forecast, or last year's same day ("typical")
export class DayWeatherField extends FieldDef {
  static displayName = 'Day of weather';
  @field date = contains(DateField);
  @field place = contains(StringField);
  @field hi = contains(NumberField); // °C
  @field lo = contains(NumberField);
  @field rain = contains(NumberField); // mm
  @field snow = contains(NumberField); // cm
  @field code = contains(NumberField); // WMO weather code
  @field typical = contains(BooleanField);
}

// one sourced fact about the place, as of the day it was found
export class TripNoteField extends FieldDef {
  static displayName = 'Trip note';
  @field topic = contains(StringField);
  @field text = contains(TextAreaField);
  @field source = contains(UrlField);
  @field asOf = contains(DateField);
}

export class TripBase extends CardDef {
  static displayName = 'Trip';
  static icon = LuggageIcon;
  @field place = contains(StringField); // "Hokkaido, Japan"
  @field stops = contains(TextAreaField); // one place per line, for the weather; empty: the place
  @field startDate = contains(DateField);
  @field endDate = contains(DateField);
  @field home = contains(StringField); // home country, for plugs, rules and money
  @field travellers = contains(NumberField); // how many are going: the plan's counts follow it
  @field plans = contains(TextAreaField); // what they'll do, in their words
  @field allowanceKg = contains(NumberField); // baggage allowance, until a bag has its own
  @field weather = containsMany(DayWeatherField);
  @field notes = containsMany(TripNoteField);
  @field researchedAt = contains(DateTimeField);
  @field dossier = contains(MarkdownField); // the trip's living summary
  @field palette = contains(TextAreaField); // JSON: Palette, the place's colours in that month
  @field cardTitle = contains(StringField, {
    computeVia: function (this: TripBase) {
      return this.place ? `Trip: ${this.place}` : 'Trip';
    },
  });
}
