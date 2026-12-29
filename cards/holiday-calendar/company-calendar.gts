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
import { concat, fn } from '@ember/helper';
import { on } from '@ember/modifier';
import { cached, tracked } from '@glimmer/tracking';
import { identifyCard, type Query } from '@cardstack/runtime-common';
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
import { feedPathOf, planCalendar, slugOf, workWeekOf } from './calendar-plan';
import { GazettedHoliday } from './gazetted-holiday';
import { HolidayRegion, WeekdayField } from './holiday-region';
import { toIcs } from './ics';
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

const VIEWS = [
  { value: 'taken', label: 'Days off' },
  { value: 'gazetted', label: 'As gazetted' },
  { value: 'list', label: 'List' },
];

class CalendarPage extends Component<typeof CompanyCalendar> {
  views = VIEWS;
  @tracked view = 'taken';
  @tracked pickedCountry: string | undefined;
  @tracked publishing = false;
  @tracked publishError: string | undefined;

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

  // The same company and state in other years: one feed carries them all.
  yearSearch = this.args.context?.getCards(
    this,
    () => (this.canEdit ? this.yearQuery : undefined),
    () => this.realms,
    { isLive: true },
  );

  get canEdit(): boolean {
    return this.args.canEdit ?? false;
  }

  // The gazette can live in a realm of its own that several companies read.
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
            range: { date: { gte: `${year}-01-01`, lte: `${year}-12-31` } },
          },
        ],
      },
      sort: [{ on, by: 'date', direction: 'asc' }],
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
    return (this.holidaySearch?.isLoading ?? false) || this.isPartial;
  }

  // Publishing without a year that hasn't loaded would drop it from the feed.
  get isLoadingYears(): boolean {
    let loaded = (this.yearSearch?.instances ?? []).filter(Boolean).length;
    return (
      (this.yearSearch?.isLoading ?? false) ||
      loaded < (this.yearSearch?.meta?.page?.total ?? 0)
    );
  }

  @cached
  get plan() {
    return planCalendar(this.args.model as CompanyCalendar, this.holidays);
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
      let mark: YearMark = {
        id: day.key,
        date: this.showsGazetted ? day.gazettedOn : day.observedOn,
        label: day.name,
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

  get offDays(): number[] {
    let { restDay, offDays } = workWeekOf(this.args.model as CompanyCalendar);
    return [restDay, ...offDays].map((day) => WEEKDAYS.indexOf(day));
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

  get countryOptions() {
    let names = new Map<string, string>();
    for (let { country } of this.regions) {
      if (country?.code) {
        names.set(country.code, country.name ?? country.code);
      }
    }
    return [...names].map(([value, label]) => ({
      value,
      label,
      glyph: flagOf(value),
    }));
  }

  get country(): string | undefined {
    return this.pickedCountry ?? this.args.model.region?.country?.code;
  }

  get regionsHere(): HolidayRegion[] {
    return this.regions.filter((r) => r.country?.code === this.country);
  }

  get stateOptions() {
    return this.regionsHere.map((r) => ({
      value: r.id,
      label: r.cardTitle ?? 'Unnamed',
    }));
  }

  get showsStates(): boolean {
    return this.regionsHere.length > 1;
  }

  get regionId(): string | undefined {
    return this.regionsHere.some((r) => r.id === this.args.model.region?.id)
      ? this.args.model.region?.id
      : undefined;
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

  pickCountry = (code: string) => {
    this.pickedCountry = code;
    if (this.regionsHere.length === 1) {
      this.args.model.region = this.regionsHere[0];
    }
  };

  pickRegion = (id: string) => {
    let region = this.regions.find((r) => r.id === id);
    if (region) {
      this.args.model.region = region;
    }
  };

  pickYear = (year: string) => {
    this.args.model.year = Number(year);
  };

  // ── choosing the holidays the law leaves open ──

  get choiceOptions() {
    return this.plan.optional.map((holiday) => {
      let day = isoDayOf(holiday.date);
      return {
        value: holiday.id ?? '',
        title: holiday.cardTitle ?? 'Holiday',
        description: day ? longDay(day) : 'No date yet',
      };
    });
  }

  get chosenIds(): string[] {
    return (this.args.model.chosen ?? []).flatMap((h) => (h?.id ? [h.id] : []));
  }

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

  get lawHint(): string {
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
    ];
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
    return !this.canPublish || this.isLoading || this.isLoadingYears;
  }

  get publishVerdict() {
    return this.canPublish ? 'ready' : 'blocked';
  }

  get needsPublishing(): boolean {
    return this.hasPlan && (!this.isPublished || this.changedSincePublished);
  }

  // Publishes the days on screen: keeps a copy of them on the calendar, and
  // writes the .ics file calendar apps subscribe to.
  publish = async () => {
    let model = this.args.model as CompanyCalendar;
    let commandContext = this.args.context?.commandContext;
    let realm = model[realmURL]?.href;
    let path = feedPathOf(model);
    if (!commandContext || !realm || !path || this.publishBlocked) {
      return;
    }
    let days = this.plan.days;
    let publishedAt = new Date();
    this.publishing = true;
    this.publishError = undefined;
    try {
      // The file goes first: if it fails, the calendar isn't marked published,
      // and publishing again writes the same file.
      await new WriteTextFileCommand(commandContext).execute({
        realm,
        path,
        overwrite: true,
        content: toIcs({
          name: model.feedName,
          source: realm,
          publishedAt,
          days: [
            ...this.otherYears.flatMap((c) => fromPublished(c.publishedDays)),
            ...days,
          ],
        }),
      } as any);
      model.publishedDays = days.map(toPublished);
      model.publishedAt = publishedAt;
      model.status = 'published';
      model.feedWritten = true;
      await new SaveCardCommand(commandContext).execute({ card: model } as any);
    } catch (e: any) {
      this.publishError = e?.message ?? String(e);
    } finally {
      this.publishing = false;
    }
  };

  // ── the calendar file and its address ──

  get canShare(): boolean {
    return this.isPublished && this.published.length > 0;
  }

  downloadFile = () => {
    let { model } = this.args;
    download(
      `${(model.cardTitle ?? 'holidays').replace(/[^\w-]+/g, '-').toLowerCase()}.ics`,
      toIcs({
        name: model.feedName ?? 'Company holidays',
        source: model[realmURL]?.href ?? 'boxel',
        publishedAt: model.publishedAt ?? new Date(),
        days: this.published,
      }),
    );
  };

  /** Where a calendar app, which can't sign in, can read the feed. */
  get feedUrl(): string | undefined {
    let { model } = this.args;
    let path = feedPathOf(model);
    let realm = model[realmURL]?.href;
    if (!path || !realm || !model.feedWritten) {
      return undefined;
    }
    let info = model[realmInfo];
    let sites = info?.lastPublishedAt;
    let site =
      sites && typeof sites === 'object' ? Object.keys(sites)[0] : undefined;
    // A published site is itself a realm, and lists no further addresses.
    let host = site ?? (info?.visibility === 'public' ? realm : undefined);
    return host ? new URL(path, host).href : undefined;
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
                  {{#if this.feedUrl}}
                    <p>A subscribed calendar picks up later changes by itself.
                      Google can take a day to notice.</p>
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
                  {{else if @model.feedWritten}}
                    <p>Calendar apps can't sign in to a private workspace.
                      Publish this workspace as a site to get an address people
                      can subscribe to. Until then, share the .ics file.</p>
                  {{else}}
                    <p>This calendar came from another workspace, so it has no
                      address to subscribe to yet. Download the .ics file
                      instead.</p>
                  {{/if}}
                  {{#if this.hasPlan}}
                    <Button
                      @size='s'
                      @tone='neutral'
                      @appearance='plain'
                      @busy={{this.publishing}}
                      @disabled={{this.publishBlocked}}
                      {{on 'click' this.publish}}
                    >{{if
                        @model.feedWritten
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
                @onValueChange={{this.pickCountry}}
              />
            </Field>
            {{#if this.showsStates}}
              <Field @label='State' @reserveMessage={{false}} class='control'>
                <Select
                  @label='State'
                  @options={{this.stateOptions}}
                  @value={{this.regionId}}
                  @placeholder='Pick a state'
                  @searchEnabled={{true}}
                  @onValueChange={{this.pickRegion}}
                />
              </Field>
            {{/if}}
            <Field @label='Year' @reserveMessage={{false}} class='control year'>
              <Select
                @label='Year'
                @options={{this.yearOptions}}
                @value={{this.yearValue}}
                @placeholder='Pick a year'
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

      {{#if this.days.length}}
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
                @weekStartsOn={{1}}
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
                  <h2 id='choose-{{@model.id}}'>Choose the rest</h2>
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
            'Pick a country, a state and a year that has gazetted holidays.'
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
        border-color: var(--primary);
      }
      .legend [data-key='secondary']::before {
        background-color: var(--secondary);
        border-color: var(--border-strong);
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
      .subscribe {
        display: grid;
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
        overflow-wrap: break-word;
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
  <template>
    <div class='edit'>
      <Field @label='Company' @labelTag='span'><@fields.company /></Field>
      <Field @label='Country or state' @labelTag='span'><@fields.region
        /></Field>
      <Field @label='Year' @labelTag='span'><@fields.year /></Field>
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

  @field feedWritten = contains(BooleanField, {
    description:
      'Set by publishing: the calendar file is in this workspace. An installed or copied calendar starts without one',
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
