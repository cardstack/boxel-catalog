import { markDefinition } from '@cardstack/base/mark-definition';
import {
  CardDef,
  Component,
  FieldDef,
  StringField,
  contains,
  containsMany,
  field,
  linksTo,
  linksToMany,
  realmInfo,
  realmURL,
} from '@cardstack/base/card-api';
import BooleanField from '@cardstack/base/boolean';
import DateField from '@cardstack/base/date';
import DateTimeField from '@cardstack/base/datetime';
import NumberField from '@cardstack/base/number';
import enumField from '@cardstack/base/enum';
import {
  operation,
  type OperationDeclaration,
} from '@cardstack/base/operations';
// @ts-ignore the base realm's own country list has no declared types
import { countries } from '@cardstack/base/helpers/country';
import { concat, fn } from '@ember/helper';
import { on } from '@ember/modifier';
import { cached, tracked } from '@glimmer/tracking';
import { identifyCard, type Query } from '@cardstack/runtime-common';
import ExecuteAtomicOperationsCommand from '@cardstack/boxel-host/commands/execute-atomic-operations';
import GetCardCommand from '@cardstack/boxel-host/commands/get-card';
import SaveCardCommand from '@cardstack/boxel-host/commands/save-card';
import WriteTextFileCommand from '@cardstack/boxel-host/commands/write-text-file';
import CalendarDaysIcon from '@cardstack/boxel-icons/calendar-days';
import CalendarPlusIcon from '@cardstack/boxel-icons/calendar-plus';
import CalendarSyncIcon from '@cardstack/boxel-icons/calendar-sync';
import DownloadIcon from '@cardstack/boxel-icons/download';
import RssIcon from '@cardstack/boxel-icons/rss';
import { Button } from '@cardstack/pretui/components/button';
import { Callout } from '@cardstack/pretui/components/callout';
import { CheckboxCard } from '@cardstack/pretui/components/checkbox-card';
import { CopyButton } from '@cardstack/pretui/components/copy-button';
import { DatePicker } from '@cardstack/pretui/components/date-picker';
import { EmptyState } from '@cardstack/pretui/components/empty-state';
import { Field } from '@cardstack/pretui/components/field';
import { Popover } from '@cardstack/pretui/components/popover';
import {
  ReadinessPanel,
  type ReadinessGate,
} from '@cardstack/pretui/components/readiness-panel';
import { SegmentedControl } from '@cardstack/pretui/components/segmented-control';
import { Select } from '@cardstack/pretui/components/select';
import { Stat } from '@cardstack/pretui/components/stat';
import { StatusChip } from '@cardstack/pretui/components/status-chip';
import { Table } from '@cardstack/pretui/components/table';
import { YearCalendar, type YearMark } from '../../components/year-calendar';

import { LegalEntity } from '../legal/legal-entity';
import { Detail, Metric, RichFittedCard } from '../shared/rich-fitted-card';
import {
  feedPathOf,
  hasEveryCard,
  planCalendar,
  slugOf,
  workWeekOf,
} from './calendar-plan';
import { Gazette, GazettedHoliday } from './gazetted-holiday';
import { HolidayRegion, WeekdayField } from './holiday-region';
import { feedAt, toIcs, type FeedState } from './ics';
import {
  WEEKDAYS,
  dateOfIso,
  explain,
  isReplacement,
  isoDayOf,
  longDay,
  sameDays,
  type DayReason,
  type ObservedDay,
} from './observed-days';
import {
  firstDayIn,
  loadWorld,
  statesIn,
  weekIn,
  worldHolidays,
  worldSource,
  type WorldHolidays,
} from './world-holidays';

export const CalendarStatusField = markDefinition(
  enumField(StringField, {
    displayName: 'Calendar Status',
    options: [
      { value: 'draft', label: 'Draft' },
      { value: 'published', label: 'Published' },
    ],
  }),
);

export const DayReasonField = markDefinition(
  enumField(StringField, {
    displayName: 'Day Reason',
    options: [
      { value: 'rest-day', label: 'Moved off a rest day' },
      { value: 'clash', label: 'Moved off another holiday' },
      { value: 'off-day', label: 'On a day off' },
      { value: 'moved', label: 'Moved by the government' },
      { value: 'replaced', label: 'Replaced by the company' },
      { value: 'own', label: 'Given by the company' },
    ],
  }),
);

/** A day the company gives that no gazette names. */
export class OwnDayField extends FieldDef {
  static displayName = 'Company Day';
  static icon = CalendarPlusIcon;

  @field name = contains(StringField);
  @field date = contains(DateField);

  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <span><@fields.name /> · <@fields.date /></span>
    </template>
  };
}

/**
 * A day the company gives in place of a gazetted holiday. The ones the law
 * moves by itself, off a rest day or another holiday, are worked out and need
 * no entry; one here is a day the company and its staff agreed on.
 */
export class ReplacementHolidayField extends FieldDef {
  static displayName = 'Replacement Holiday';
  static icon = CalendarSyncIcon;

  @field holiday = linksTo(() => GazettedHoliday);
  @field date = contains(DateField);

  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <span><@fields.date /> · {{@model.holiday.cardTitle}}</span>
    </template>
  };
}

/** One day as staff were told it, kept as it was when it was published. */
export class PublishedDayField extends FieldDef {
  static displayName = 'Published Day';
  static icon = CalendarDaysIcon;

  @field key = contains(StringField);
  @field name = contains(StringField);
  @field gazettedOn = contains(DateField);
  @field observedOn = contains(DateField);
  @field reason = contains(DayReasonField);
  @field tentative = contains(BooleanField);

  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <span><@fields.observedOn /> · <@fields.name /></span>
    </template>
  };
}

export function toPublished(day: ObservedDay): PublishedDayField {
  return new PublishedDayField({
    key: day.key,
    name: day.name,
    gazettedOn: dateOfIso(day.gazettedOn),
    observedOn: dateOfIso(day.observedOn),
    reason: day.reason ?? null,
    tentative: day.tentative,
  });
}

export function fromPublished(
  days: PublishedDayField[] | undefined,
): ObservedDay[] {
  return (days ?? []).map((day) => ({
    key: day.key ?? '',
    name: day.name ?? 'Holiday',
    gazettedOn: isoDayOf(day.gazettedOn),
    observedOn: isoDayOf(day.observedOn),
    reason: (day.reason || undefined) as DayReason | undefined,
    tentative: day.tentative ?? false,
  }));
}

function flagOf(code: string): string {
  return /^[A-Z]{2}$/.test(code)
    ? String.fromCodePoint(...[...code].map((c) => 127397 + c.charCodeAt(0)))
    : '';
}

function download(filename: string, text: string) {
  let url = URL.createObjectURL(new Blob([text], { type: 'text/calendar' }));
  let link = document.createElement('a');
  link.href = url;
  link.download = filename;
  document.body.appendChild(link);
  link.click();
  link.remove();
  URL.revokeObjectURL(url);
}

const COUNTRIES = (
  Object.values(countries) as {
    ISO2_CODE: string;
    LIST_OF_NAME: { ENG: string[] };
  }[]
)
  .map((c) => ({
    value: c.ISO2_CODE,
    label: c.LIST_OF_NAME.ENG[0] ?? c.ISO2_CODE,
    glyph: flagOf(c.ISO2_CODE),
  }))
  .sort((a, b) => a.label.localeCompare(b.label));

const VIEWS = [
  { value: 'taken', label: 'Days off' },
  { value: 'gazetted', label: 'As gazetted' },
  { value: 'list', label: 'List' },
];

const FEED_NOTES: Record<FeedState, string> = {
  live: 'A subscribed calendar picks up later changes by itself. Google can take a day to notice.',
  site: "A subscribed calendar picks up later changes once this workspace's site is published again. Google can take a day to notice.",
  'old-site':
    "The published site doesn't have these days yet. Publish the site again, then reload this page.",
  'old-file':
    'The calendar file still has the days from before. Write it again.',
  private:
    "Calendar apps can't sign in to a private workspace. Publish this workspace as a site to get an address people can subscribe to. Until then, share the .ics file.",
  none: 'No calendar file has been written in this workspace yet, so there is no address to subscribe to. Download the .ics file instead.',
};

// For staff who can't write the file or publish the site.
const READER_FEED_NOTE =
  'There is no up-to-date address to subscribe to yet. Download the .ics file instead.';

class CalendarPage extends Component<typeof CompanyCalendar> {
  views = VIEWS;
  @tracked view = 'taken';
  @tracked pickedCountry: string | undefined;
  /** a place picked that no card here describes yet */
  @tracked pickedPlace: string | undefined;
  @tracked world: WorldHolidays | undefined;
  @tracked adding = false;
  @tracked addError: string | undefined;
  @tracked placesError: string | undefined;
  @tracked openedPlaces = false;
  @tracked publishing = false;
  @tracked rewriting = false;
  @tracked publishError: string | undefined;
  @tracked fileError: string | undefined;

  regionSearch = this.args.context?.getCards(
    this,
    () => (this.canEdit ? this.regionQuery : undefined),
    () => this.realms,
    { isLive: true },
  );

  // Staff see what was published, so only an editor needs the gazette.
  holidaySearch = this.args.context?.getCards(
    this,
    () => (this.canEdit ? this.holidayQuery : undefined),
    () => this.realms,
    { isLive: true },
  );

  // The same company and state in other years: one feed carries them all, so
  // whether it's current depends on all of them, for a reader too. The feed is
  // written in this workspace, so only the calendars here belong in it.
  yearSearch = this.args.context?.getCards(
    this,
    () => this.yearQuery,
    () => this.realms.slice(0, 1),
    { isLive: true },
  );

  get canEdit(): boolean {
    return this.args.canEdit ?? false;
  }

  // This workspace first. The gazette can live in a realm of its own that
  // several companies read.
  get realms(): string[] {
    let own = this.args.model[realmURL]?.href;
    let region = this.args.model.region?.[realmURL]?.href;
    return [...new Set([own, region].filter(Boolean))] as string[];
  }

  get regionQuery(): Query | undefined {
    let type = identifyCard(HolidayRegion);
    return type ? { filter: { type } } : undefined;
  }

  get holidayQuery(): Query | undefined {
    let on = identifyCard(GazettedHoliday);
    let region = this.args.model.region?.id;
    let year = this.args.model.year;
    if (!on || !region || !year) {
      return undefined;
    }
    return {
      filter: {
        every: [
          { on, eq: { 'regions.id': region } },
          {
            on,
            range: { dayOff: { gte: `${year}-01-01`, lte: `${year}-12-31` } },
          },
        ],
      },
      sort: [{ on, by: 'dayOff', direction: 'asc' }],
    } as Query;
  }

  get yearQuery(): Query | undefined {
    let on = identifyCard(CompanyCalendar);
    let company = this.args.model.company?.id;
    let region = this.args.model.region?.id;
    return on && company && region
      ? {
          filter: {
            on,
            eq: {
              'company.id': company,
              'region.id': region,
              status: 'published',
            },
          },
        }
      : undefined;
  }

  get otherYears(): CompanyCalendar[] {
    return ((this.yearSearch?.instances ?? []) as CompanyCalendar[]).filter(
      (c) => c && c.id !== this.args.model.id,
    );
  }

  get regions(): HolidayRegion[] {
    return ((this.regionSearch?.instances ?? []) as HolidayRegion[])
      .filter(Boolean)
      .sort((a, b) => (a.cardTitle ?? '').localeCompare(b.cardTitle ?? ''));
  }

  get holidays(): GazettedHoliday[] {
    // A search with nothing left to look for keeps the cards it last found.
    if (!this.holidayQuery) {
      return [];
    }
    return ((this.holidaySearch?.instances ?? []) as GazettedHoliday[]).filter(
      Boolean,
    );
  }

  // Cards already open elsewhere arrive before the rest, and one that fails to
  // load is left out. Judging the law on part of the list would say holidays
  // are missing that are only on their way. The total is 0 until the search
  // first answers.
  get isPartial(): boolean {
    let total = this.holidaySearch?.meta?.page?.total;
    return total
      ? this.holidays.length < total
      : this.holidays.length > 0 || (this.holidaySearch?.isLoading ?? false);
  }

  get isLoading(): boolean {
    return Boolean(
      this.holidayQuery && (this.holidaySearch?.isLoading || this.isPartial),
    );
  }

  // Publishing without a year that hasn't loaded would drop it from the feed.
  get isMissingYears(): boolean {
    return !hasEveryCard(this.yearSearch);
  }

  get yearsFailed(): boolean {
    return Boolean(this.canEdit && this.yearSearch?.meta?.incomplete);
  }

  @cached
  get plan() {
    return planCalendar(
      this.args.model as CompanyCalendar,
      this.holidays,
      this.otherYears.map((c) => ({
        year: c.year,
        days: fromPublished(c.publishedDays),
      })),
    );
  }

  @cached
  get published(): ObservedDay[] {
    return fromPublished(this.args.model.publishedDays as PublishedDayField[]);
  }

  get isPublished(): boolean {
    return this.args.model.status === 'published';
  }

  /** The gazette's days are here to plan with. */
  get hasPlan(): boolean {
    return this.canEdit && this.holidays.length > 0 && !this.isPartial;
  }

  get days(): ObservedDay[] {
    return this.hasPlan ? this.plan.days : this.published;
  }

  get changedSincePublished(): boolean {
    return (
      this.isPublished &&
      this.hasPlan &&
      !this.isLoading &&
      !sameDays(this.plan.days, this.published)
    );
  }

  /** Every holiday behind a published calendar was deleted or moved away. */
  get gazetteIsGone(): boolean {
    return Boolean(
      this.canEdit &&
      this.isPublished &&
      this.holidayQuery &&
      hasEveryCard(this.holidaySearch) &&
      !this.holidays.length &&
      this.published.some((day) => day.reason !== 'own'),
    );
  }

  get year(): number {
    return this.args.model.year ?? new Date().getFullYear();
  }

  get showsGazetted(): boolean {
    return this.view === 'gazetted';
  }

  get showsList(): boolean {
    return this.view === 'list';
  }

  @cached
  get marks(): YearMark[] {
    return this.days.flatMap((day) => {
      // One gazetted in another year has no day of its own in this one.
      let isElsewhere =
        this.showsGazetted && !day.gazettedOn.startsWith(`${this.year}-`);
      let mark: YearMark = {
        id: day.key,
        date:
          this.showsGazetted && !isElsewhere ? day.gazettedOn : day.observedOn,
        label: `${day.name}${this.statusOf(day)}${
          isElsewhere ? `, gazetted for ${longDay(day.gazettedOn)}` : ''
        }`,
        tone:
          day.reason === 'own'
            ? 'secondary'
            : day.tentative
              ? 'accent'
              : 'primary',
      };
      return !this.showsGazetted && isReplacement(day)
        ? [
            {
              id: `${day.key}-gazetted`,
              date: day.gazettedOn,
              label: `${day.name}, replaced by another day`,
              ghost: true,
            },
            mark,
          ]
        : [mark];
    });
  }

  private statusOf(day: ObservedDay): string {
    return day.reason === 'own'
      ? ', given by the company'
      : day.tentative
        ? ', date may change'
        : '';
  }

  get offDays(): number[] {
    let { restDay, offDays } = workWeekOf(this.args.model as CompanyCalendar);
    return [restDay, ...offDays].map((day) => WEEKDAYS.indexOf(day));
  }

  get weekStartsOn(): number {
    return firstDayIn(this.args.model.region?.country?.code);
  }

  get offWords(): string {
    let { restDay, offDays } = workWeekOf(this.args.model as CompanyCalendar);
    return [...offDays, restDay]
      .map((day) => day[0]!.toUpperCase() + day.slice(1))
      .join(' and ');
  }

  get hasMoved(): boolean {
    return this.days.some(isReplacement);
  }

  get hasTentative(): boolean {
    return this.days.some((day) => day.tentative && day.reason !== 'own');
  }

  get hasOwn(): boolean {
    return this.days.some((day) => day.reason === 'own');
  }

  dayOf = (mark: YearMark): ObservedDay | undefined =>
    this.days.find((day) => day.key === mark.id.replace(/-gazetted$/, ''));

  // ── picking the place and the year ──

  countryOptions = COUNTRIES;

  get country(): string | undefined {
    return this.pickedCountry ?? this.args.model.region?.country?.code;
  }

  get countryName(): string {
    return COUNTRIES.find((c) => c.value === this.country)?.label ?? '';
  }

  get regionsHere(): HolidayRegion[] {
    return this.regions.filter((r) => r.country?.code === this.country);
  }

  @cached
  get states() {
    let { country, world } = this;
    return country && world
      ? statesIn(world, country).map((s) => ({ value: s.code, label: s.name }))
      : [];
  }

  /** The states with cards here, then the ones the data set knows. */
  @cached
  get placeOptions() {
    let { country, states } = this;
    let here = this.regionsHere.map((r) => ({
      value: r.code ?? r.id,
      label: r.cardTitle ?? 'Unnamed',
    }));
    let known = new Set(here.map((o) => o.value));
    let whole =
      country && states.length
        ? [{ value: country, label: 'The whole country' }]
        : [];
    return [
      ...whole.filter((o) => !known.has(o.value)),
      ...[...here, ...states.filter((o) => !known.has(o.value))].sort((a, b) =>
        a.label.localeCompare(b.label),
      ),
    ];
  }

  /**
   * Also shown while nobody knows yet whether the country has states, and when
   * the only place there is hasn't been picked.
   */
  get showsPlaces(): boolean {
    return (
      this.placeOptions.length > 1 ||
      this.openedPlaces ||
      (this.place ? !this.world : this.placeOptions.length > 0)
    );
  }

  get place(): string | undefined {
    let region = this.args.model.region;
    return (
      this.pickedPlace ??
      (region && region.country?.code === this.country
        ? (region.code ?? region.id)
        : undefined)
    );
  }

  get placeName(): string {
    let { place, countryName } = this;
    return place === this.country
      ? countryName
      : (this.placeOptions.find((o) => o.value === place)?.label ??
          countryName);
  }

  /** A place and year are picked, and no card here has their holidays. */
  get canAddHolidays(): boolean {
    let year = String(this.args.model.year ?? '');
    return Boolean(
      this.canEdit &&
      this.place &&
      year &&
      (this.pickedPlace ||
        (!this.isLoading &&
          !this.holidays.length &&
          !this.published.some((day) => day.observedOn.startsWith(year)))),
    );
  }

  get addTitle(): string {
    return `No ${this.args.model.year} holidays for ${this.placeName} yet`;
  }

  get yearOptions() {
    let now = new Date().getFullYear();
    let years = new Set([now, now + 1, now + 2]);
    if (this.args.model.year) {
      years.add(this.args.model.year);
    }
    return [...years]
      .sort()
      .map((year) => ({ value: String(year), label: String(year) }));
  }

  get yearValue(): string | undefined {
    return this.args.model.year ? String(this.args.model.year) : undefined;
  }

  loadPlaces = async () => {
    this.placesError = undefined;
    try {
      this.world ??= await loadWorld();
    } catch {
      this.placesError =
        'The full list of states could not be loaded. Open this list to try again.';
    }
  };

  // The states come from outside this workspace, so they wait until someone
  // reaches for them. A calendar whose holidays are all here never asks.
  openPlaces = () => {
    this.openedPlaces = true;
    if (!this.world) {
      this.loadPlaces();
    }
  };

  pickCountry = async (code: string) => {
    this.pickedCountry = code;
    this.pickedPlace = undefined;
    this.openedPlaces = false;
    this.addError = undefined;
    let [only, ...others] = this.regionsHere;
    if (only && !others.length && only.code === code) {
      this.args.model.region = only;
    } else if (only) {
      this.args.model.region = undefined;
    } else {
      this.pickPlace(code);
    }
    if (!others.length) {
      await this.loadPlaces();
    }
  };

  pickPlace = (code: string) => {
    let region = this.regionsHere.find((r) => (r.code ?? r.id) === code);
    this.addError = undefined;
    this.pickedPlace = region ? undefined : code;
    this.args.model.region = region;
  };

  // Writes the place, a gazette and its holidays in one request, so a failure
  // leaves nothing half done, then gives all of them: with no holiday law on
  // file, which ones to drop is the company's decision.
  addHolidays = async () => {
    let model = this.args.model as CompanyCalendar;
    let commandContext = this.args.context?.commandContext;
    let realm = model[realmURL]?.href;
    // Everything about the place is read now, before anything is waited for.
    let { place, country, countryName, placeName } = this;
    let { year } = model;
    let regionId: string | undefined = model.region?.id;
    // A law on file decides which holidays are compulsory and where they
    // move, for the company's own week. Without one, the government's own
    // substitute days stand.
    let law = this.pickedPlace ? undefined : model.region?.law;
    let isStillPicked = () =>
      this.place === place &&
      model.region?.id === regionId &&
      model.year === year;
    if (!commandContext || !realm || !place || !country || !year) {
      return;
    }
    this.adding = true;
    this.addError = undefined;
    try {
      this.world ??= await loadWorld();
      if (!isStillPicked()) {
        return;
      }
      let holidays = worldHolidays(this.world, place, year, !law);
      if (!holidays.length) {
        throw new Error(
          `There is no public list of holidays for ${placeName}. Add them as Gazetted Holiday cards.`,
        );
      }
      let allNamed =
        law?.compulsoryDays && law.compulsoryDays >= (law.minimumDays ?? 0);
      let slug = place.toLowerCase();
      let countryValue = { name: countryName, code: country };
      let region = regionId;
      let operations: object[] = [];
      let add = (
        type: typeof CardDef,
        path: string,
        attributes: object,
        links: Record<string, string> = {},
      ) => {
        operations.push({
          op: 'add',
          href: `${realm}${path}.json`,
          data: {
            type: 'card',
            attributes,
            relationships: Object.fromEntries(
              Object.entries(links).map(([name, self]) => [
                name,
                { links: { self } },
              ]),
            ),
            meta: { adoptsFrom: identifyCard(type) },
          },
        });
        return `${realm}${path}`;
      };
      region ??= add(HolidayRegion, `HolidayRegion/${slug}`, {
        name: placeName,
        code: place,
        country: countryValue,
        ...weekIn(country),
      });
      let gazette = add(Gazette, `Gazette/${slug}-${year}`, {
        name: `${placeName} public holidays ${year}`,
        authority: 'date-holidays, a public data set (CC BY-SA 4.0)',
        country: countryValue,
        year,
        source: worldSource,
        isCalculated: true,
      });
      let ids = holidays.map((h) =>
        add(
          GazettedHoliday,
          `GazettedHoliday/${slug}-${year}-${h.slug}`,
          {
            name: h.name,
            date: h.date,
            movedTo: h.movedTo ?? null,
            standing: allNamed ? 'compulsory' : 'choice',
            tentative: h.tentative,
          },
          { gazette, 'regions.0': region! },
        ),
      );
      await new ExecuteAtomicOperationsCommand(commandContext).execute({
        realmIdentifier: realm,
        operations,
      } as any);
      let get = (cardId: string) =>
        new GetCardCommand(commandContext).execute({ cardId } as any);
      let [regionCard, ...chosen] = await Promise.all(
        [region, ...ids].map(get),
      );
      // The cards are here for next time either way.
      if (!isStillPicked()) {
        return;
      }
      model.region = regionCard as HolidayRegion;
      model.chosen = allNamed ? [] : (chosen as GazettedHoliday[]);
      this.pickedPlace = undefined;
    } catch (e: any) {
      this.addError = e?.message ?? String(e);
    } finally {
      this.adding = false;
    }
  };

  pickYear = (year: string) => {
    this.args.model.year = Number(year);
  };

  // ── choosing the holidays the law leaves open ──

  get choiceOptions() {
    return this.plan.optional.map((holiday) => {
      return {
        value: holiday.id ?? '',
        title: holiday.cardTitle ?? 'Holiday',
        description: longDay(isoDayOf(holiday.date)),
      };
    });
  }

  get chosenIds(): string[] {
    return (this.args.model.chosen ?? []).flatMap((h) => (h?.id ? [h.id] : []));
  }

  get canChooseAll(): boolean {
    let chosen = new Set(this.chosenIds);
    return this.plan.optional.some((h) => !chosen.has(h.id ?? ''));
  }

  chooseAll = () => this.choose(this.plan.optional.map((h) => h.id ?? ''));

  choose = (ids: string[]) => {
    this.args.model.chosen = this.holidays.filter((h) => ids.includes(h.id));
  };

  // ── replacement holidays ──

  /** Every day that stands in for another, or still could. */
  @cached
  get replacementRows() {
    let entered = new Set(
      (this.args.model.replacements ?? []).map((r) => slugOf(r?.holiday?.id)),
    );
    return this.plan.days
      .filter(
        (day) =>
          isReplacement(day) ||
          day.reason === 'off-day' ||
          entered.has(day.key),
      )
      .sort((a, b) => a.gazettedOn.localeCompare(b.gazettedOn))
      .map((day) => {
        let holiday = this.plan.replaceable.find(
          (h) => slugOf(h.id) === day.key,
        );
        return {
          key: day.key,
          name: day.name,
          from: `${isReplacement(day) ? 'Replaces ' : ''}${longDay(day.gazettedOn)}`,
          pickerLabel: `Replacement day for ${day.name}`,
          to: isReplacement(day) ? longDay(day.observedOn) : undefined,
          note: day.reason === 'off-day' ? explain(day) : undefined,
          // Empty, not undefined: the picker would keep the day it last picked.
          date: isReplacement(day) ? day.observedOn : '',
          holiday: holiday as GazettedHoliday | undefined,
          isEntered: entered.has(day.key),
        };
      });
  }

  get replaceOptions() {
    let listed = new Set(this.replacementRows.map((row) => row.key));
    return this.plan.replaceable
      .filter((h) => !listed.has(slugOf(h.id)))
      .map((h) => ({ value: h.id ?? '', label: h.cardTitle ?? 'Holiday' }));
  }

  startReplacing = (id: string) => {
    let holiday = this.holidays.find((h) => h.id === id);
    if (holiday) {
      this.replace(holiday, '');
    }
  };

  replace = (holiday: GazettedHoliday, iso: string) => {
    this.args.model.replacements = [
      ...this.withoutReplacement(holiday),
      new ReplacementHolidayField({
        holiday,
        date: iso ? dateOfIso(iso) : null,
      }),
    ];
  };

  undoReplacement = (holiday: GazettedHoliday) => {
    this.args.model.replacements = this.withoutReplacement(holiday);
  };

  private withoutReplacement(holiday: GazettedHoliday) {
    return (this.args.model.replacements ?? []).filter(
      (r) => r?.holiday?.id !== holiday.id,
    );
  }

  get isCalculated(): boolean {
    return this.holidays.some((h) => h.gazette?.isCalculated);
  }

  get showsDateCheck(): boolean {
    return this.needsPublishing && this.isCalculated;
  }

  /** A data set can list a holiday and its replacement day as two. */
  get extraWarning(): string {
    let { compulsory, namedByLaw } = this.plan;
    return this.args.model.region?.law &&
      !this.plan.optional.length &&
      compulsory.length > namedByLaw
      ? `The list has ${compulsory.length} holidays and the law names ${namedByLaw}, so look for one listed twice and delete the extra.`
      : '';
  }

  /** With nothing chosen yet, an editor still needs the list to choose from. */
  get showsYear(): boolean {
    return this.days.length > 0 || this.hasPlan;
  }

  get lawHint(): string {
    if (!this.args.model.region?.law) {
      return 'No holiday law on file for this place, so the number is not checked';
    }
    return `The law asks for ${this.plan.minimum} and names ${this.plan.namedByLaw}`;
  }

  // ── publishing ──

  get hasTwin(): boolean {
    return this.otherYears.some((c) => c.year === this.args.model.year);
  }

  get yearStarted(): boolean {
    return isoDayOf(new Date()) >= `${this.args.model.year}-01-01`;
  }

  get gates(): ReadinessGate[] {
    let { plan } = this;
    let named = plan.compulsory.filter((h) => h.standing === 'compulsory');
    let gates: ReadinessGate[] = [
      {
        id: 'company',
        name: 'A company to publish for',
        state: this.args.model.company ? 'pass' : 'fail',
        caption: this.args.model.company
          ? undefined
          : 'Edit this card to pick one.',
      },
    ];
    if (this.args.model.region?.law) {
      gates.push(
        {
          id: 'named',
          name: 'Holidays the law names',
          state: named.length >= plan.namedByLaw ? 'pass' : 'fail',
          value: `${named.length} / ${plan.namedByLaw}`,
        },
        {
          id: 'minimum',
          name: 'Paid holidays in the year',
          state: plan.given >= plan.minimum ? 'pass' : 'fail',
          value: `${plan.given} / ${plan.minimum}`,
        },
      );
    }
    if (this.hasTwin) {
      gates.push({
        id: 'twin',
        name: 'One calendar per company, state and year',
        state: 'fail',
        caption: 'Another calendar is already published for this year.',
      });
    }
    if (this.args.model.region?.law?.noticeBeforeYear && this.yearStarted) {
      gates.push({
        id: 'notice',
        name: 'Told before the year starts',
        state: 'skipped',
        caption: 'The year has started, so this notice is late.',
      });
    }
    return gates;
  }

  get canPublish(): boolean {
    return Boolean(
      this.args.model.company &&
      !this.hasTwin &&
      this.plan.problems.length === 0,
    );
  }

  get publishBlocked(): boolean {
    return (
      !this.canPublish ||
      this.isLoading ||
      this.isMissingYears ||
      this.rewriting
    );
  }

  get publishVerdict() {
    return this.canPublish ? 'ready' : 'blocked';
  }

  get needsPublishing(): boolean {
    // The panel stays, busy, until the card and the file are both written.
    return (
      this.hasPlan &&
      (!this.isPublished || this.changedSincePublished || this.publishing)
    );
  }

  /** What staff were told for the other years this feed carries. */
  get otherYearDays(): ObservedDay[] {
    return this.otherYears.flatMap((c) => fromPublished(c.publishedDays));
  }

  private async save() {
    await new SaveCardCommand(this.args.context!.commandContext!).execute({
      card: this.args.model,
    } as any);
  }

  // Keeps a copy of the days on screen, then writes the file calendar apps
  // subscribe to from that copy. The card goes first: if it can't be saved, the
  // file still matches what staff were told. If the file then fails, the times
  // saved here say it's behind, also after a reload, until it's written again.
  publish = async () => {
    let model = this.args.model as CompanyCalendar;
    if (
      !this.args.context?.commandContext ||
      this.publishing ||
      this.publishBlocked
    ) {
      return;
    }
    let { publishedAt, status } = model;
    let publishedDays = [...(model.publishedDays ?? [])];
    let others = this.otherYearDays;
    this.publishing = true;
    this.publishError = undefined;
    try {
      model.publishedDays = this.plan.days.map(toPublished);
      model.publishedAt = new Date();
      model.status = 'published';
      await this.save();
    } catch (e: any) {
      Object.assign(model, { publishedDays, publishedAt, status });
      this.publishError = e?.message ?? String(e);
      this.publishing = false;
      return;
    }
    await this.writeFile(others);
    this.publishing = false;
  };

  /** Only what was published goes in the file, never a change still pending. */
  rewriteFile = async () => {
    if (this.rewriting || this.rewriteBlocked) {
      return;
    }
    this.rewriting = true;
    await this.writeFile(this.otherYearDays);
    this.rewriting = false;
  };

  get rewriteBlocked(): boolean {
    return this.hasTwin || this.isMissingYears || this.publishing;
  }

  // ponytail: the last write wins. Two people publishing different years at the
  // same moment can leave one year's old days in the file until it's written
  // again. The file would need a conditional write to rule that out.
  private async writeFile(others: ObservedDay[]) {
    let model = this.args.model as CompanyCalendar;
    let commandContext = this.args.context?.commandContext;
    let realm = model[realmURL]?.href;
    let path = this.feedPath;
    if (!commandContext || !realm || !path) {
      return;
    }
    this.fileError = undefined;
    try {
      await new WriteTextFileCommand(commandContext).execute({
        realm,
        path,
        overwrite: true,
        content: this.fileOf([...others, ...this.published], new Date()),
      } as any);
    } catch (e: any) {
      this.fileError = e?.message ?? String(e);
      return;
    }
    let { feedWrittenAt } = model;
    try {
      model.feedWrittenAt = new Date();
      await this.save();
    } catch (e: any) {
      // Without the time, a reload would say there is no current file.
      model.feedWrittenAt = feedWrittenAt;
      this.fileError = `The file was written, but this card could not save that it was. ${e?.message ?? e}`;
    }
  }

  // ── the calendar file and its address ──

  get canShare(): boolean {
    return this.isPublished && this.published.length > 0;
  }

  private fileOf(days: ObservedDay[], publishedAt: Date): string {
    let { model } = this.args;
    return toIcs({
      name: model.feedName ?? 'Company holidays',
      source: `${model[realmURL]?.href ?? 'boxel/'}${this.feedPath ?? ''}`,
      publishedAt,
      days,
    });
  }

  downloadFile = () => {
    let { model } = this.args;
    download(
      `${(model.cardTitle ?? 'holidays').replace(/[^\w-]+/g, '-').toLowerCase()}.ics`,
      this.fileOf(this.published, model.publishedAt ?? new Date()),
    );
  };

  get feedPath(): string | undefined {
    let { model } = this.args;
    return feedPathOf(model, model[realmURL]?.href);
  }

  get feed() {
    let { model } = this.args;
    return feedAt({
      path: this.feedPath,
      realm: model[realmURL]?.href,
      info: model[realmInfo],
      years: [model, ...this.otherYears],
    });
  }

  // Until every year is here, a newer one could make this address out of date.
  get feedUrl(): string | undefined {
    return this.isMissingYears ? undefined : this.feed.url;
  }

  get feedNote(): string {
    if (this.isMissingYears) {
      return this.yearSearch?.meta?.incomplete
        ? 'The address could not be checked. Reload the page to try again, or download the .ics file.'
        : 'Checking the address.';
    }
    let { state } = this.feed;
    return this.canEdit || ['live', 'site', 'none'].includes(state)
      ? FEED_NOTES[state]
      : READER_FEED_NOTE;
  }

  /** Subscribers have older days than staff were told. */
  get feedIsBehind(): boolean {
    return (
      this.canEdit &&
      this.canShare &&
      !this.isMissingYears &&
      !this.publishing &&
      !this.rewriting &&
      ['old-file', 'old-site'].includes(this.feed.state)
    );
  }

  get webcalUrl(): string {
    return (this.feedUrl ?? '').replace(/^https?:/, 'webcal:');
  }

  get googleUrl(): string {
    return `https://calendar.google.com/calendar/r?cid=${encodeURIComponent(this.webcalUrl)}`;
  }

  setView = (view: string) => (this.view = view);

  <template>
    <article class='page'>
      <header class='head'>
        <div class='titles'>
          <p class='company'>{{#if
              @model.company
            }}{{@model.company.legalName}}{{else}}No company yet{{/if}}</p>
          <h1>Company holidays {{@model.year}}</h1>
          <p class='place'>
            <StatusChip
              @value={{if this.isPublished 'Published' 'Draft'}}
              @tone={{if this.isPublished 'success' 'neutral'}}
            />
            {{#if @model.region}}<span>{{@model.region.cardTitle}}</span>{{/if}}
          </p>
        </div>
        {{#if this.canShare}}
          <div class='share'>
            <Button
              @tone='neutral'
              @appearance='outlined'
              @icon={{DownloadIcon}}
              {{on 'click' this.downloadFile}}
              data-test-download-ics
            >Download .ics</Button>
            <Popover
              @label='Subscribe to this calendar'
              @placement='bottom-end'
            >
              <:trigger as |_open toggle|>
                <Button
                  @tone='primary'
                  @icon={{RssIcon}}
                  {{on 'click' toggle}}
                  data-test-subscribe
                >Subscribe</Button>
              </:trigger>
              <:default>
                <div class='subscribe'>
                  <p data-test-feed-note>{{this.feedNote}}</p>
                  {{#if this.feedUrl}}
                    <div class='apps'>
                      <Button
                        @size='s'
                        @tone='neutral'
                        @appearance='outlined'
                        @href={{this.webcalUrl}}
                      >Apple or Outlook</Button>
                      <Button
                        @size='s'
                        @tone='neutral'
                        @appearance='outlined'
                        @href={{this.googleUrl}}
                        target='_blank'
                        rel='noopener noreferrer'
                      >Google Calendar</Button>
                    </div>
                    <div class='address'>
                      <code data-test-feed-url>{{this.feedUrl}}</code>
                      <CopyButton
                        @text={{this.feedUrl}}
                        @label='Copy the calendar address'
                      />
                    </div>
                  {{/if}}
                  {{#if this.canEdit}}
                    <Button
                      @size='s'
                      @tone='neutral'
                      @appearance='plain'
                      @busy={{this.rewriting}}
                      @disabled={{this.rewriteBlocked}}
                      {{on 'click' this.rewriteFile}}
                      data-test-rewrite
                    >{{if
                        @model.feedWrittenAt
                        'Write the calendar file again'
                        'Write the calendar file'
                      }}</Button>
                  {{/if}}
                </div>
              </:default>
            </Popover>
          </div>
        {{/if}}
      </header>

      {{#if this.changedSincePublished}}
        <Callout @tone='warning' @title='This is not what staff were told'>
          <:default>The gazette or your choices changed after you published.
            Staff and subscribed calendars keep the old days until you publish
            again.</:default>
        </Callout>
      {{/if}}

      {{#if this.gazetteIsGone}}
        <Callout
          @tone='warning'
          @title='The holidays behind this calendar are gone'
          data-test-gazette-gone
        >No gazetted holidays are left here for this place and year. Staff and
          subscribed calendars keep the days you published. To change them,
          first add Gazetted Holiday cards for this place and year.</Callout>
      {{/if}}

      {{#if this.yearsFailed}}
        <Callout
          @tone='warning'
          @title='The other years could not be loaded'
          data-test-years-failed
        >Publishing and writing the calendar file wait until they are, so that
          no year is dropped from the file. Reload the page to try again.</Callout>
      {{/if}}

      {{#if this.fileError}}
        <Callout
          @tone='danger'
          @title='Staff can see these days, but the calendar file needs writing again'
        >Choose Subscribe, then write the calendar file again.
          {{this.fileError}}</Callout>
      {{else if this.feedIsBehind}}
        <Callout
          @tone='warning'
          @title='Subscribed calendars have older days'
          data-test-feed-behind
        >{{this.feedNote}}</Callout>
      {{/if}}

      <div class='controls'>
        {{#if this.canEdit}}
          {{! The subscription's address names the state, so it stays put once
            people have subscribed. }}
          {{#unless this.isPublished}}
            <Field @label='Country' @reserveMessage={{false}} class='control'>
              <Select
                @label='Country'
                @options={{this.countryOptions}}
                @value={{this.country}}
                @placeholder='Pick a country'
                @searchEnabled={{true}}
                @disabled={{this.adding}}
                @onValueChange={{this.pickCountry}}
              />
            </Field>
            {{#if this.showsPlaces}}
              <Field
                @label='State or region'
                @error={{this.placesError}}
                @reserveMessage={{false}}
                class='control'
                {{on 'focusin' this.openPlaces}}
              >
                <Select
                  @label='State or region'
                  @options={{this.placeOptions}}
                  @value={{this.place}}
                  @placeholder='Pick a state or region'
                  @searchEnabled={{true}}
                  @disabled={{this.adding}}
                  @onValueChange={{this.pickPlace}}
                />
              </Field>
            {{/if}}
            <Field @label='Year' @reserveMessage={{false}} class='control year'>
              <Select
                @label='Year'
                @options={{this.yearOptions}}
                @value={{this.yearValue}}
                @placeholder='Pick a year'
                @disabled={{this.adding}}
                @onValueChange={{this.pickYear}}
              />
            </Field>
          {{/unless}}
        {{/if}}
        {{#if this.days.length}}
          <SegmentedControl
            class='views'
            @label='Show'
            @options={{this.views}}
            @value={{this.view}}
            @onValueChange={{this.setView}}
          />
        {{/if}}
      </div>

      {{#if this.showsDateCheck}}
        <Callout @tone='info' @title='Check these dates before you publish'>
          <:default>They were worked out by a public data set, not read from the
            official notice. Compare them with the government's own list, and
            open a holiday to correct its date.
            {{this.extraWarning}}</:default>
        </Callout>
      {{/if}}

      {{#if this.canAddHolidays}}
        <EmptyState
          @title={{this.addTitle}}
          @message='Start from a public data set, then check the dates against the official list.'
        >
          <:action>
            <Button
              @tone='primary'
              @icon={{CalendarPlusIcon}}
              @busy={{this.adding}}
              @busyLabel='Adding the holidays'
              {{on 'click' this.addHolidays}}
              data-test-add-holidays
            >Add the holidays</Button>
          </:action>
        </EmptyState>
        {{#if this.addError}}
          <Callout
            @tone='danger'
            @title='No holidays added'
          >{{this.addError}}</Callout>
        {{/if}}
      {{else if this.showsYear}}
        <div class='body {{if this.hasPlan "with-plan"}}'>
          <section class='calendar' aria-label='The year'>
            {{#if this.showsList}}
              <Table @label='Company holidays'>
                <:head><tr><th>Day off</th><th>Holiday</th><th class='why'>Why
                      this day</th></tr></:head>
                <:body>
                  {{#each this.days key='key' as |day|}}
                    <tr>
                      <td class='when'>{{longDay day.observedOn}}</td>
                      <td><span class='name'>{{day.name}}</span>
                        {{#if (isReplacement day)}}<StatusChip
                            @value='Replacement'
                            @tone='info'
                          />{{/if}}
                        {{#if day.tentative}}<StatusChip
                            @value='May change'
                            @tone='warning'
                          />{{/if}}</td>
                      <td class='why'>{{explain day}}</td>
                    </tr>
                  {{/each}}
                </:body>
              </Table>
            {{else}}
              <ul class='legend'>
                <li data-key='primary'>Public holiday</li>
                {{#if this.hasTentative}}<li data-key='accent'>Date may change</li>{{/if}}
                {{#if this.hasOwn}}<li data-key='secondary'>Given by the company</li>{{/if}}
                {{#if this.hasMoved}}{{#unless this.showsGazetted}}<li
                      data-key='ghost'
                    >Replaced by another day</li>{{/unless}}{{/if}}
                <li data-key='off'>{{this.offWords}}</li>
              </ul>
              <YearCalendar
                @id={{concat @model.id '-year'}}
                @year={{this.year}}
                @marks={{this.marks}}
                @weekStartsOn={{this.weekStartsOn}}
                @offDays={{this.offDays}}
              >
                <:day as |marks|>
                  <ul class='day-details'>
                    {{#each marks key='id' as |mark|}}
                      {{#let (this.dayOf mark) as |day|}}
                        {{#if day}}
                          <li>
                            <strong>{{day.name}}</strong>
                            <span>{{longDay day.observedOn}}</span>
                            <span class='quiet'>{{explain day}}</span>
                            {{#if day.tentative}}<span class='quiet'>The gazette
                                says this date may still change.</span>{{/if}}
                          </li>
                        {{/if}}
                      {{/let}}
                    {{/each}}
                  </ul>
                </:day>
              </YearCalendar>
            {{/if}}
          </section>

          {{#if this.hasPlan}}
            <aside class='plan'>
              {{#if this.needsPublishing}}
                <ReadinessPanel
                  @title={{if
                    this.isPublished
                    'Publish the changes'
                    'Publish to staff'
                  }}
                  @gates={{this.gates}}
                  @reasons={{this.plan.problems}}
                  @verdict={{this.publishVerdict}}
                >
                  <:actions>
                    <Button
                      @tone='primary'
                      @busy={{this.publishing}}
                      @disabled={{this.publishBlocked}}
                      {{on 'click' this.publish}}
                      data-test-publish
                    >Publish</Button>
                  </:actions>
                </ReadinessPanel>
              {{/if}}
              {{#if this.publishError}}
                <Callout
                  @tone='danger'
                  @title='Not published'
                >{{this.publishError}}</Callout>
              {{/if}}
              {{#if this.choiceOptions.length}}
                <section class='choices'>
                  <Stat
                    @label='Paid holidays given'
                    @value={{this.plan.given}}
                    @hint={{this.lawHint}}
                  />
                  <div class='heading'>
                    <h2>{{if
                        this.plan.compulsory.length
                        'Choose the rest'
                        'Choose the holidays'
                      }}</h2>
                    {{#if this.canChooseAll}}
                      <Button
                        @size='s'
                        @tone='neutral'
                        @appearance='plain'
                        {{on 'click' this.chooseAll}}
                      >Choose all</Button>
                    {{/if}}
                  </div>
                  <CheckboxCard
                    @label='Holidays you can choose'
                    @options={{this.choiceOptions}}
                    @value={{this.chosenIds}}
                    @onValueChange={{this.choose}}
                    data-test-choices
                  />
                </section>
              {{/if}}
              <section class='replacements'>
                <h2>Replacement holidays</h2>
                {{#if this.replacementRows.length}}
                  <ul class='swaps'>
                    {{#each this.replacementRows key='key' as |row|}}
                      <li data-test-replacement={{row.key}}>
                        <strong>{{row.name}}</strong>
                        <span class='quiet'>{{row.from}}</span>
                        {{#if row.note}}<span
                            class='quiet'
                          >{{row.note}}</span>{{/if}}
                        {{#if row.holiday}}
                          <div
                            class='swap'
                            role='group'
                            aria-label={{row.pickerLabel}}
                          >
                            <DatePicker
                              @value={{row.date}}
                              @min={{concat this.year '-01-01'}}
                              @max={{concat this.year '-12-31'}}
                              @onValueChange={{fn this.replace row.holiday}}
                            />
                            {{#if row.isEntered}}
                              <Button
                                @size='s'
                                @tone='neutral'
                                @appearance='plain'
                                {{on
                                  'click'
                                  (fn this.undoReplacement row.holiday)
                                }}
                              >Undo</Button>
                            {{/if}}
                          </div>
                        {{else}}
                          <span>Given on {{row.to}}</span>
                        {{/if}}
                      </li>
                    {{/each}}
                  </ul>
                {{else}}
                  <p class='quiet'>Every holiday is given on its own day.</p>
                {{/if}}
                {{#if this.replaceOptions.length}}
                  <Select
                    @label='Replace another holiday'
                    @placeholder='Replace another holiday'
                    @options={{this.replaceOptions}}
                    @value=''
                    @onValueChange={{this.startReplacing}}
                  />
                {{/if}}
              </section>
            </aside>
          {{/if}}
        </div>
      {{else if this.canEdit}}
        <EmptyState
          @title={{if
            this.isLoading
            'Looking up the gazette'
            'No holidays yet'
          }}
          @message={{if
            this.isLoading
            'One moment.'
            (if
              this.showsPlaces
              'Pick a state or region.'
              'Pick a country and a year. Any country will do.'
            )
          }}
        />
      {{else}}
        <EmptyState
          @title='Not published yet'
          @message='The holidays show here once the company publishes them.'
        />
      {{/if}}
    </article>
    <style scoped>
      .page {
        container: holiday-page / inline-size;
        display: grid;
        gap: var(--boxel-sp-lg);
        align-content: start;
        min-height: 100%;
        padding: var(--boxel-sp-xl);
        background-color: var(--background);
        color: var(--foreground);
        font-size: var(--boxel-font-size-sm);
      }
      .head {
        display: flex;
        flex-wrap: wrap;
        align-items: end;
        justify-content: space-between;
        gap: var(--boxel-sp);
      }
      .titles {
        display: grid;
        gap: var(--boxel-sp-4xs);
        min-width: 0;
      }
      .company {
        color: var(--muted-foreground);
        font-weight: 600;
      }
      h1 {
        font-size: var(--boxel-heading-font-size);
        font-weight: 700;
        line-height: 1.15;
        text-wrap: balance;
      }
      .place,
      .share,
      .apps {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
      .controls {
        display: flex;
        flex-wrap: wrap;
        align-items: end;
        gap: var(--boxel-sp);
      }
      .control {
        align-self: start;
        flex: 0 1 14rem;
        min-width: 10rem;
      }
      .year {
        flex-basis: 8rem;
        min-width: 7rem;
      }
      .views {
        margin-inline-start: auto;
      }
      .body {
        display: grid;
        gap: var(--boxel-sp-xl);
        align-items: start;
      }
      .calendar,
      .plan,
      .choices,
      .replacements,
      .swaps {
        display: grid;
        gap: var(--boxel-sp);
        min-width: 0;
      }
      .swaps {
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .swaps li {
        display: grid;
        gap: var(--boxel-sp-4xs);
      }
      .swap {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
      .heading {
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: var(--boxel-sp-xs);
      }
      .legend {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-4xs) var(--boxel-sp);
        margin: 0;
        padding: 0;
        list-style: none;
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-xs);
      }
      .legend li {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-3xs);
      }
      .legend li::before {
        content: '';
        box-sizing: border-box;
        width: 0.75rem;
        height: 0.75rem;
        border: 1px solid transparent;
        border-radius: 50%;
      }
      .legend [data-key='primary']::before {
        background-color: var(--primary);
      }
      .legend [data-key='accent']::before {
        background-color: var(--accent);
        border-color: var(--muted-foreground);
      }
      .legend [data-key='secondary']::before {
        border-radius: 0;
        background-color: var(--secondary);
        border-color: var(--muted-foreground);
      }
      .legend [data-key='ghost']::before {
        border: 1px dashed var(--muted-foreground);
      }
      .legend [data-key='off']::before {
        border-radius: 0;
        background-color: var(--muted);
        border-color: var(--border);
      }
      h2 {
        font-size: var(--boxel-font-size);
        font-weight: 600;
      }
      .name {
        margin-inline-end: var(--boxel-sp-3xs);
      }
      .when {
        white-space: nowrap;
        font-variant-numeric: tabular-nums;
      }
      .day-details {
        display: grid;
        gap: var(--boxel-sp-sm);
        margin: 0;
        padding: 0;
        list-style: none;
        text-align: start;
        font-size: var(--boxel-font-size-sm);
        font-weight: 400;
      }
      .day-details li {
        display: grid;
        gap: var(--boxel-sp-5xs);
      }
      .quiet {
        color: var(--muted-foreground);
      }
      /* One width, so the panel stays in place when the address arrives. */
      .subscribe {
        display: grid;
        inline-size: 18rem;
        max-inline-size: 100%;
        gap: var(--boxel-sp-sm);
        font-size: var(--boxel-font-size-sm);
      }
      .address {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
      .address code {
        min-width: 0;
        overflow-wrap: anywhere;
        font-family: var(--font-mono);
        font-size: var(--boxel-font-size-xs);
      }
      @container holiday-page (inline-size > 60rem) {
        .with-plan {
          grid-template-columns: minmax(0, 1fr) 20rem;
        }
      }
      @container holiday-page (inline-size <= 36rem) {
        .views {
          margin-inline-start: 0;
        }
        .why {
          display: none;
        }
        .when {
          white-space: normal;
        }
      }
    </style>
  </template>
}

class CalendarEdit extends Component<typeof CompanyCalendar> {
  // The subscription's address names the company and the place.
  get isFixed(): boolean {
    return this.args.model.status === 'published';
  }

  <template>
    <div class='edit'>
      {{#if this.isFixed}}
        <Field @label='Company' @labelTag='span'><@fields.company
            @format='atom'
          /></Field>
        <Field @label='Country or state' @labelTag='span'><@fields.region
            @format='atom'
          /></Field>
        <Field
          @label='Year'
          @hint='Fixed since this calendar was published. Create another one for a different company, place or year.'
          @labelTag='span'
        ><@fields.year @format='atom' /></Field>
      {{else}}
        <Field @label='Company' @labelTag='span'><@fields.company /></Field>
        <Field @label='Country or state' @labelTag='span'><@fields.region
          /></Field>
        <Field @label='Year' @labelTag='span'><@fields.year /></Field>
      {{/if}}
      <Field
        @label='Weekly rest day'
        @hint="Leave empty to use the state's usual week."
        @labelTag='span'
      ><@fields.restDay /></Field>
      <Field
        @label='Other days off'
        @hint='Read only when you set a rest day.'
        @labelTag='span'
      ><@fields.offDays /></Field>
      <Field
        @label='Days the company adds'
        @hint='Such as a year-end shutdown.'
        @labelTag='span'
      ><@fields.ownDays /></Field>
    </div>
    <style scoped>
      .edit {
        display: grid;
        gap: var(--boxel-sp);
        padding: var(--boxel-sp-lg);
      }
    </style>
  </template>
}

/** The holidays one company gives in one state and year. */
export class CompanyCalendar extends CardDef {
  static displayName = 'Company Calendar';
  static icon = CalendarDaysIcon;
  static prefersWideFormat = true;

  @field company = linksTo(() => LegalEntity);
  @field region = linksTo(() => HolidayRegion);
  @field year = contains(NumberField);
  @field restDay = contains(WeekdayField, {
    description:
      "The company's weekly rest day, when it differs from the state",
  });
  @field offDays = containsMany(WeekdayField, {
    description: 'Other days the company is closed; read only with a rest day',
  });
  @field chosen = linksToMany(() => GazettedHoliday, {
    description: 'Holidays picked from the ones the law leaves to the employer',
  });
  @field ownDays = containsMany(OwnDayField);
  @field replacements = containsMany(ReplacementHolidayField, {
    description: 'Days the company gives in place of a gazetted holiday',
  });
  @field status = contains(CalendarStatusField);
  @field publishedAt = contains(DateTimeField);
  @field publishedDays = containsMany(PublishedDayField, {
    description: 'What staff were told, unchanged until the next publish',
  });

  @field feedWrittenAt = contains(DateTimeField, {
    description:
      'When the calendar file in this workspace last got these days. An installed calendar starts without one',
  });

  /** The name a calendar app shows for the subscription. */
  @field feedName = contains(StringField, {
    computeVia: function (this: CompanyCalendar) {
      return [this.company?.legalName, 'holidays', this.region?.cardTitle]
        .filter(Boolean)
        .join(' ');
    },
  });

  @field cardTitle = contains(StringField, {
    computeVia: function (this: CompanyCalendar) {
      return (
        this.cardInfo?.name?.trim() ||
        [this.company?.legalName, this.region?.cardTitle, this.year]
          .filter(Boolean)
          .join(' · ') ||
        'Untitled Company Calendar'
      );
    },
  });

  // A read names the company card and never carries it, so staff who may read
  // only this card get its days off and not the company's tax number.
  @operation static read = {
    base: 'read',
    links: 'ids',
  } satisfies OperationDeclaration;

  static isolated = CalendarPage;
  static edit = CalendarEdit;

  static embedded = class Embedded extends Component<typeof this> {
    get isPublished() {
      return this.args.model.status === 'published';
    }
    get days() {
      return fromPublished(
        this.args.model.publishedDays as PublishedDayField[],
      );
    }
    <template>
      <div class='summary'>
        <div class='row'>
          <strong><@fields.cardTitle /></strong>
          <StatusChip
            @value={{if this.isPublished 'Published' 'Draft'}}
            @tone={{if this.isPublished 'success' 'neutral'}}
          />
        </div>
        {{#if this.days.length}}
          <ul>
            {{#each this.days key='key' as |day|}}
              <li><span>{{day.name}}</span><span class='quiet'>{{longDay
                    day.observedOn
                  }}</span></li>
            {{/each}}
          </ul>
        {{/if}}
      </div>
      <style scoped>
        .summary {
          display: grid;
          gap: var(--boxel-sp-sm);
          padding: var(--boxel-sp);
          font-size: var(--boxel-font-size-sm);
        }
        .row,
        li {
          display: flex;
          flex-wrap: wrap;
          justify-content: space-between;
          gap: var(--boxel-sp-5xs) var(--boxel-sp);
        }
        ul {
          display: grid;
          gap: var(--boxel-sp-3xs);
          margin: 0;
          padding: 0;
          list-style: none;
        }
        .quiet {
          color: var(--muted-foreground);
        }
      </style>
    </template>
  };

  static fitted = class Fitted extends Component<typeof this> {
    get isPublished() {
      return this.args.model.status === 'published';
    }
    get count() {
      return String(this.args.model.publishedDays?.length ?? 0);
    }
    <template>
      <RichFittedCard>
        <:title><@fields.cardTitle /></:title>
        <:status><StatusChip
            @value={{if this.isPublished 'Published' 'Draft'}}
            @tone={{if this.isPublished 'success' 'neutral'}}
          /></:status>
        <:subtitle>{{@model.region.cardTitle}}</:subtitle>
        <:metric>{{#if this.isPublished}}<Metric
              @value={{this.count}}
              @label='days off'
            />{{/if}}</:metric>
        <:details>
          <Detail @label='Year' @value='{{@model.year}}' />
          <Detail @label='Company' @value={{@model.company.legalName}} />
        </:details>
      </RichFittedCard>
    </template>
  };
}
