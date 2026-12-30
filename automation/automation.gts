import { concat, fn } from '@ember/helper';
import { on } from '@ember/modifier';
import { htmlSafe } from '@ember/template';
import GlimmerComponent from '@glimmer/component';
import type Owner from '@ember/owner';
import { cached, tracked } from '@glimmer/tracking';
import { modifier } from 'ember-modifier';
import { registerDestructor } from '@ember/destroyable';
import { consume, provide } from 'ember-provide-consume-context';
import { resource, use } from 'ember-resources';
import { TrackedMap, TrackedObject, TrackedSet } from 'tracked-built-ins';
import { markDefinition } from '@cardstack/base/mark-definition';
import { now, nowDate } from '@cardstack/base/helpers/clock';
import {
  CardDef,
  Component,
  FieldDef,
  contains,
  containsMany,
  field,
  instanceRealmId,
  linksTo,
  type CardContext,
  type CardCrudFunctions,
  type GetMenuItemParams,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import DateField from '@cardstack/base/date';
import CodeRefField from '@cardstack/base/code-ref';
import enumField from '@cardstack/base/enum';
import { FileDef } from '@cardstack/base/file-api';
import {
  getDeclaredOperations,
  operation,
  type OperationDeclaration,
} from '@cardstack/base/operations';
import {
  baseCardRef,
  CardCrudFunctionsContextName,
  chooseCard,
  isAbsoluteIdentifier,
  chooseFile,
  getMenuItems,
  identifyCard,
  realmURL,
  RealmPaths,
  ri,
  rri,
  subscribeToRealm,
  type ResolvedCodeRef,
} from '@cardstack/runtime-common';
import type { MenuItemOptions } from '@cardstack/boxel-ui/helpers';
import AuthedFetchTool from '@cardstack/boxel-host/tools/authed-fetch';
import GetAllRealmMetasTool from '@cardstack/boxel-host/tools/get-all-realm-metas';
import OpenSecureWindowTool from '@cardstack/boxel-host/tools/open-secure-window';
import AutomationRequestTool from '@cardstack/boxel-host/tools/automation-request';
import ListWaitingAutomationApprovalsTool from '@cardstack/boxel-host/tools/list-waiting-automation-approvals';
import ReadAutomationRunTool from '@cardstack/boxel-host/tools/read-automation-run';
import ReadSourceTool from '@cardstack/boxel-host/tools/read-source';
import ShowFileTool from '@cardstack/boxel-host/tools/show-file';
import CanReadRealmTool from '@cardstack/boxel-host/tools/can-read-realm';
import WriteTextFileTool from '@cardstack/boxel-host/tools/write-text-file';
import { Button } from '@cardstack/pretui/components/button';
import { Indicator } from '@cardstack/pretui/components/indicator';
import { IconButton } from '@cardstack/pretui/components/icon-button';
import { List } from '@cardstack/pretui/components/list';
import { LoadingState } from '@cardstack/pretui/components/loading-state';
import { Pagination } from '@cardstack/pretui/components/pagination';
import { BrokenLink } from '@cardstack/pretui/components/broken-link';
import { Callout } from '@cardstack/pretui/components/callout';
import { CodeBlock } from '@cardstack/pretui/components/code-block';
import { Image } from '@cardstack/pretui/components/image';
import { ProgressBar } from '@cardstack/pretui/components/progress-bar';
import { RelativeTime } from '@cardstack/pretui/components/relative-time';
import {
  StepList,
  type StepItem,
  type StepState,
} from '@cardstack/pretui/components/step-list';
import { Chip } from '@cardstack/pretui/components/chip';
import { AlertDialog } from '@cardstack/pretui/components/alert-dialog';
import { Dialog } from '@cardstack/pretui/components/dialog';
import { VisuallyHidden } from '@cardstack/pretui/components/visually-hidden';
import { Combobox } from '@cardstack/pretui/components/combobox';
import { DatePicker } from '@cardstack/pretui/components/date-picker';
import { Descriptions } from '@cardstack/pretui/components/descriptions';
import { EmptyState } from '@cardstack/pretui/components/empty-state';
import { Field } from '@cardstack/pretui/components/field';
import { FieldError } from '@cardstack/pretui/components/field-error';
import { RadioGroup } from '@cardstack/pretui/components/radio-group';
import { Fieldset } from '@cardstack/pretui/components/fieldset';
import { FormSection } from '@cardstack/pretui/components/form-section';
import { FormatBytes } from '@cardstack/pretui/components/format-bytes';
import { FormatDate } from '@cardstack/pretui/components/format-date';
import { Input } from '@cardstack/pretui/components/input';
import { Item } from '@cardstack/pretui/components/item';
import { KeyValue } from '@cardstack/pretui/components/key-value';
import { NumberInput } from '@cardstack/pretui/components/number-input';
import { PanelSection } from '@cardstack/pretui/components/panel-section';
import { SegmentedControl } from '@cardstack/pretui/components/segmented-control';
import { Select } from '@cardstack/pretui/components/select';
import { Switch } from '@cardstack/pretui/components/switch';
import { Sparkline } from '@cardstack/pretui/components/sparkline';
import { Stack } from '@cardstack/pretui/components/stack';
import {
  Timeline,
  type TimelineEvent,
} from '@cardstack/pretui/components/timeline';
import {
  StatementTable,
  type StatementColumn,
  type StatementRow,
} from '@cardstack/pretui/components/statement-table';
import { Table } from '@cardstack/pretui/components/table';
import { Tabs } from '@cardstack/pretui/components/tabs';
import { TimeInput } from '@cardstack/pretui/components/time-input';
import { Token } from '@cardstack/pretui/components/token';
import { and, bool, eq, gt, not, or } from '@cardstack/pretui/helpers';
import AlertTriangleIcon from '@cardstack/boxel-icons/alert-triangle';
import CalendarCheckIcon from '@cardstack/boxel-icons/calendar-check';
import CalendarClockIcon from '@cardstack/boxel-icons/calendar-clock';
import CircleCheckIcon from '@cardstack/boxel-icons/circle-check';
import CircleDashedIcon from '@cardstack/boxel-icons/circle-dashed';
import CirclePauseIcon from '@cardstack/boxel-icons/circle-pause';
import CircleXIcon from '@cardstack/boxel-icons/circle-x';
import CircleStopIcon from '@cardstack/boxel-icons/circle-stop';
import DownloadIcon from '@cardstack/boxel-icons/download';
import EyeIcon from '@cardstack/boxel-icons/eye';
import PencilIcon from '@cardstack/boxel-icons/pencil';
import PlayIcon from '@cardstack/boxel-icons/player-play';
import PowerIcon from '@cardstack/boxel-icons/power';
import HourglassIcon from '@cardstack/boxel-icons/hourglass';
import OctagonAlertIcon from '@cardstack/boxel-icons/octagon-alert';
import PlugIcon from '@cardstack/boxel-icons/plug';
import PlusIcon from '@cardstack/boxel-icons/plus';
import RepeatIcon from '@cardstack/boxel-icons/repeat';
import TrashIcon from '@cardstack/boxel-icons/trash-2';
import ZapIcon from '@cardstack/boxel-icons/zap';
import LayoutListIcon from '@cardstack/boxel-icons/layout-list';
import {
  AutomationsConsoleContextName,
  automationNoticeText,
  automationPausedReason,
  showAutomationInConsole,
} from '@cardstack/base/realm-automations';
import {
  describeCron,
  describeSchedule,
  viewerClock,
  wallTime,
  zoneWords,
} from '@cardstack/catalog/automation/describe-cron';
import { cronTriggerProblem } from '@cardstack/runtime-common/automation-cron-rule';
import { CodeEdit, CodeView } from '@cardstack/catalog/fields/code/code';

// An automation's definition: the Realm Runner script it runs, when it runs,
// and what each run may do and spend. The server reads these fields from the
// index as data and never runs this module to learn them, so every field the
// server reads is a stored value, never a computed. Who pays for an
// automation and whether it is switched on are server state, not fields here.

const TRIGGER_KINDS = [
  { value: 'cron', label: 'Schedule' },
  { value: 'once', label: 'Once' },
  { value: 'webhook', label: 'Webhook' },
];

export const AutomationTriggerKind = markDefinition(
  enumField(StringField, {
    displayName: 'Trigger Kind',
    options: TRIGGER_KINDS,
  }),
);

type TimeZoneOption = { value: string; label: string };
function timeZoneOption(zone: string): TimeZoneOption {
  return { value: zone, label: zone.replaceAll('_', ' ') };
}
// Every zone this runtime knows. Some engines leave UTC out of
// `supportedValuesOf`, though they accept it, so it's added here.
let timeZoneOptions: TimeZoneOption[] | undefined;
function timeZones(): TimeZoneOption[] {
  if (!timeZoneOptions) {
    let zones = Intl.supportedValuesOf('timeZone');
    timeZoneOptions = (zones.includes('UTC') ? zones : ['UTC', ...zones]).map(
      timeZoneOption,
    );
  }
  return timeZoneOptions;
}

// A problem with a list as a whole, in Pret UI's issue shape.
function listIssue(targetPath: string, message: string) {
  return { targetPath, severity: 'error' as const, message };
}
// Params need a name each, and no two may share one.
function paramsIssue(
  params: { name?: string | null }[] | undefined,
  targetPath: string,
) {
  let names = (params ?? []).map((p) => (p.name ?? '').trim());
  if (names.some((name) => !name)) {
    return listIssue(targetPath, 'Every param needs a name');
  }
  let repeated = names.find((name, i) => names.indexOf(name) !== i);
  return repeated
    ? listIssue(targetPath, `Two params share the name “${repeated}”`)
    : undefined;
}

// DateField holds a local Date; the date controls speak `yyyy-mm-dd`.
function isoDate(date: Date | null | undefined): string | undefined {
  if (!(date instanceof Date) || Number.isNaN(date.getTime())) {
    return undefined;
  }
  let pad = (n: number) => String(n).padStart(2, '0');
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`;
}
// Whether this runtime knows the time zone by that IANA name. Each answer
// is kept, since asking builds a formatter.
const KNOWN_ZONES = new Map<string, boolean>();
function isTimeZone(name: string): boolean {
  let known = KNOWN_ZONES.get(name);
  if (known === undefined) {
    try {
      new Intl.DateTimeFormat('en-US', { timeZone: name });
      known = true;
    } catch {
      known = false;
    }
    KNOWN_ZONES.set(name, known);
  }
  return known;
}
// Whether the viewer reads a 12-hour clock, for a time pinned to the card's
// English wording that still follows the viewer's own clock.
function viewerHour12(): boolean {
  return viewerClock() === '12';
}
// The time zone of whoever is looking, as an IANA name.
function localTimeZone(): string {
  return Intl.DateTimeFormat().resolvedOptions().timeZone;
}
// One formatter for each set of options, since each formatter holds native
// memory the engine never frees.
const ZONE_FORMATS = new Map<string, Intl.DateTimeFormat>();
function zoneFormat(options: Intl.DateTimeFormatOptions): Intl.DateTimeFormat {
  let key = JSON.stringify(options);
  let format = ZONE_FORMATS.get(key);
  if (!format) {
    format = new Intl.DateTimeFormat('en-US', options);
    ZONE_FORMATS.set(key, format);
  }
  return format;
}
// The short name a zone goes by at a moment: "MST" in a Denver winter,
// "MDT" in a Denver summer, "GMT+5:30" for a zone with no letters of its own.
function zoneAbbreviation(timeZone: string, at: Date = nowDate()): string {
  let part = zoneFormat({ timeZone, timeZoneName: 'short' })
    .formatToParts(at)
    .find((p) => p.type === 'timeZoneName');
  return part?.value ?? timeZone;
}
// The moment a wall clock in a zone reads a date and an "HH:MM" time.
function zonedMoment(
  date: Date | null | undefined,
  time: string | null | undefined,
  timeZone: string,
): Date | undefined {
  let match = /^(\d{1,2}):(\d{2})$/.exec(time?.trim() ?? '');
  if (!isoDate(date) || !match) {
    return undefined;
  }
  let d = date as Date;
  let asUTC = Date.UTC(
    d.getFullYear(),
    d.getMonth(),
    d.getDate(),
    Number(match[1]),
    Number(match[2]),
  );
  let wall = wallTime(new Date(asUTC).toISOString(), timeZone);
  if (!wall) {
    return undefined;
  }
  let offset =
    Date.UTC(wall.year, wall.month - 1, wall.day, wall.hour, wall.minute) -
    asUTC;
  return new Date(asUTC - offset);
}
// A zone by name for a sentence ("Denver time") and by abbreviation for a
// tight space ("MST").
interface ZoneLabel {
  long: string;
  short: string;
}
function zoneLabel(timeZone: string, at?: Date): ZoneLabel {
  return { long: zoneWords(timeZone), short: zoneAbbreviation(timeZone, at) };
}
// How one zone's wall clock reads a moment that a view shows on another
// zone's clock: "9:30 AM", with the day when the two clocks' days differ:
// "Dec 3, 1:30 AM". Undefined when both wall clocks read the moment alike.
function secondReading(
  iso: string | null | undefined,
  readZone: string | undefined,
  shownZone: string | undefined,
): string | undefined {
  if (!iso || !readZone || !shownZone || readZone === shownZone) {
    return undefined;
  }
  let read = wallTime(iso, readZone);
  let shown = wallTime(iso, shownZone);
  if (!read || !shown) {
    return undefined;
  }
  let sameDay =
    read.year === shown.year &&
    read.month === shown.month &&
    read.day === shown.day;
  if (sameDay && read.hour === shown.hour && read.minute === shown.minute) {
    return undefined;
  }
  return zoneFormat({
    timeZone: readZone,
    hour: 'numeric',
    minute: '2-digit',
    hourCycle: viewerClock() === '24' ? 'h23' : 'h12',
    ...(sameDay ? {} : { month: 'short', day: 'numeric' }),
  }).format(new Date(iso));
}
// How the viewer's own clock reads a moment that a view shows in another
// zone: "9:30 AM your time", with the day when the viewer's day differs:
// "Dec 3, 1:30 AM your time". Undefined when the viewer's wall clock reads
// the moment the same as the zone's.
function viewerReading(
  iso: string | null | undefined,
  timeZone: string | undefined,
): string | undefined {
  let time = secondReading(iso, localTimeZone(), timeZone);
  return time ? `${time} your time` : undefined;
}
// How a zone's own clock reads a moment that a view shows on the viewer's
// clock: "7:30 AM Denver time", with the day when the zone's day differs
// from the viewer's: "Dec 8, 7:30 AM Shanghai time". Undefined when the
// zone's wall clock reads the moment the same as the viewer's.
function zoneReading(
  iso: string | null | undefined,
  timeZone: string | undefined,
): string | undefined {
  let time = secondReading(iso, timeZone, localTimeZone());
  return time && timeZone ? `${time} ${zoneWords(timeZone)}` : undefined;
}
// The zone a trigger's times read in: the trigger's own, or the viewer's
// for a trigger that names no zone this runtime knows.
function triggerZone(trigger: { timeZone?: string | null }): string {
  let zone = trigger.timeZone;
  return zone && isTimeZone(zone) ? zone : localTimeZone();
}
// The triggers whose times depend on a zone: schedules and one-time runs.
// A webhook fires whenever a delivery arrives.
function clockTriggers<T extends { kind?: string | null }>(
  triggers: T[] | null | undefined,
): T[] {
  return (triggers ?? []).filter((t) => t.kind === 'cron' || t.kind === 'once');
}
// The zone an automation's own times read in, such as the last run: the
// zone every schedule and one-time run shares, or the viewer's own when the
// triggers name different zones or none.
function automationZone(
  triggers: { kind?: string | null; timeZone?: string | null }[] | undefined,
): string {
  let zones = new Set(clockTriggers(triggers).map(triggerZone));
  return zones.size === 1 ? [...zones][0] : localTimeZone();
}
// The zone the automation's next run reads in: the zone of the trigger the
// server says fires that run, otherwise the automation's own.
function nextRunZone(
  triggers:
    | {
        kind?: string | null;
        label?: string | null;
        timeZone?: string | null;
      }[]
    | undefined,
  status: ServerStatus | undefined,
): string {
  if (status?.switchedOn && status.nextRun) {
    let at = Date.parse(status.nextRun);
    let firing = status.triggers.find(
      (t) => t.nextRun && Date.parse(t.nextRun) === at,
    );
    let trigger = firing
      ? (triggers ?? []).find((t) => t.label === firing.label)
      : undefined;
    if (trigger) {
      return triggerZone(trigger);
    }
  }
  return automationZone(triggers);
}
// The context a trigger's view reads its status from: a lookup by label that
// the automation's isolated view provides.
const TriggerStatusContextName = 'automation-trigger-status';
function lowerFirst(text: string): string {
  return text.charAt(0).toLowerCase() + text.slice(1);
}
// "Dec 31, 2026", for sentences.
function readableDate(date: Date | null | undefined): string | undefined {
  return isoDate(date)
    ? (date as Date).toLocaleDateString('en-US', {
        month: 'short',
        day: 'numeric',
        year: 'numeric',
      })
    : undefined;
}
// "17:30" as "5:30 PM".
function readableTime(time: string): string {
  let match = /^(\d{1,2}):(\d{2})$/.exec(time.trim());
  if (!match) {
    return time;
  }
  let hour = Number(match[1]);
  let h = hour % 12 === 0 ? 12 : hour % 12;
  return `${h}:${match[2]} ${hour < 12 ? 'AM' : 'PM'}`;
}
function localDate(iso: string): Date | null {
  if (!iso) {
    return null;
  }
  let [y, m, d] = iso.split('-').map(Number);
  return new Date(y, m - 1, d);
}

function duration(seconds: number | null | undefined): string {
  if (typeof seconds !== 'number') {
    return '—';
  }
  let minutes = Math.floor(seconds / 60);
  let rest = seconds % 60;
  if (minutes === 0) {
    return `${rest} s`;
  }
  return rest === 0 ? `${minutes} min` : `${minutes} min ${rest} s`;
}

// A wait in minutes as people say it: "1 hour", "1 hour 30 minutes".
function waitLength(minutes: number): string {
  let hours = Math.floor(minutes / 60);
  let rest = minutes % 60;
  let h = hours === 1 ? '1 hour' : `${hours} hours`;
  let m = rest === 1 ? '1 minute' : `${rest} minutes`;
  return hours === 0 ? m : rest === 0 ? h : `${h} ${m}`;
}
const DEFAULT_BATCH_DEADLINE_MINUTES = 60;

// Whether the limits let a run make any AI request at all: it needs at least
// one AI request and some credits to spend on them.
function allowsAIRequests(model: {
  caps?: { resolveCalls?: number | null; aiCredits?: number | null } | null;
}) {
  return (
    (model.caps?.resolveCalls ?? 0) > 0 && (model.caps?.aiCredits ?? 0) > 0
  );
}

function count(value: number | null | undefined): string {
  return typeof value === 'number' ? value.toLocaleString('en-US') : '—';
}
// The limits a new automation starts with: enough for a typical automation
// to work, with AI on, spending a small share of the 2,000 credits a user
// gets each day (1,000 credits to the dollar).
const CAP_DEFAULTS: Record<string, number> = {
  callApiCalls: 10,
  responseBytes: 5_000_000,
  resolveCalls: 5,
  aiCredits: 300,
  writes: 50,
  seconds: 1200,
  dailyCredits: 500,
  monthlyCredits: 10_000,
};
const REQUIRED_LIMIT = 'Required: enter a number, or 0 to forbid this';
const NOT_SET_HINT =
  'Required: Boxel won’t run this automation until this limit is set';
const NO_CREDIT_LIMIT = 'Set a daily or a monthly limit, or both';

// A cap of 0 forbids the thing outright, which reads better as a word.
function capValue(value: number | null | undefined): string {
  return value === 0 ? 'None' : count(value);
}

// A name and a value handed to the script. Values are text; the script parses
// what it needs.
export class AutomationParam extends FieldDef {
  static displayName = 'Param';

  @field name = contains(StringField);
  @field value = contains(StringField);

  static embedded = class Embedded extends Component<typeof AutomationParam> {
    get items() {
      return [
        { key: this.args.model.name ?? '', value: this.args.model.value ?? '' },
      ];
    }
    <template><KeyValue @items={{this.items}} @layout='inline' /></template>
  };

  static edit = class Edit extends Component<typeof AutomationParam> {
    setName = (value: string) => (this.args.model.name = value);
    setValue = (value: string) => (this.args.model.value = value);
    <template>
      <div class='automation-pair'>
        <Field @label='Name' @reserveMessage={{false}} as |id|>
          <Input
            @controlId={{id}}
            @value={{@model.name}}
            @onInput={{this.setName}}
          />
        </Field>
        <Field @label='Value' @reserveMessage={{false}} as |id|>
          <Input
            @controlId={{id}}
            @value={{@model.value}}
            @onInput={{this.setValue}}
          />
        </Field>
      </div>
      <style scoped>
        .automation-pair {
          display: grid;
          grid-template-columns: minmax(0, 1fr) minmax(0, 2fr);
          gap: var(--boxel-sp-sm);
        }
      </style>
    </template>
  };
}

// What the runs may do in another workspace: read its cards and files, or
// read them and save cards and files there too.
export type RealmAccess = 'read' | 'write';

// A workspace entry's access, `read` when the entry names none.
export function realmAccessOf(access: string | null | undefined): RealmAccess {
  return access === 'write' ? 'write' : 'read';
}

const REALM_ACCESS_OPTIONS = [
  { value: 'read', label: 'Read' },
  { value: 'write', label: 'Read and write' },
];

// What the runs do in a workspace with that access, as a list row says it.
function realmAccessText(access: string | null | undefined): string {
  return realmAccessOf(access) === 'write' ? 'Reads and writes' : 'Reads';
}

// The same, as the middle of a sentence says it.
function realmAccessLower(access: string | null | undefined): string {
  return realmAccessOf(access) === 'write' ? 'reads and writes' : 'reads';
}

// Whether the runs save cards and files in any of the other workspaces.
function writesAnyRealm(
  realms: { access?: string | null }[] | null | undefined,
): boolean {
  return (realms ?? []).some(
    (entry) => realmAccessOf(entry.access) === 'write',
  );
}

// Another workspace the automation's runs reach, by the workspace's URL, and
// what the runs do there: read its cards and files, or read them and save
// cards and files there too. The payer must be a realm administrator of the
// workspace either way.
export class AutomationRealm extends FieldDef {
  static displayName = 'Workspace';

  @field realm = contains(StringField);
  // `read` or `write`. A workspace with no access set is read only.
  @field access = contains(StringField);

  static embedded = class Embedded extends Component<typeof AutomationRealm> {
    get writes() {
      return realmAccessOf(this.args.model.access) === 'write';
    }
    get accessText() {
      return realmAccessText(this.args.model.access);
    }
    <template>
      <Item
        @title={{@model.realm}}
        @description={{this.accessText}}
        @wrap={{true}}
        data-test-automation-read-realm
        data-test-automation-read-realm-access={{if this.writes 'write' 'read'}}
      >
        <:leading>{{#if this.writes}}<PencilIcon
              width='16'
              height='16'
            />{{else}}<EyeIcon width='16' height='16' />{{/if}}</:leading>
      </Item>
    </template>
  };
}

// How to write a cron expression: the five fields, the symbols, and common
// schedules a person can pick from, each with its plain reading.
const CRON_EXAMPLES = [
  '0 7 * * MON',
  '30 8 * * 1-5',
  '0 9,17 * * *',
  '0 */4 * * *',
  '*/15 * * * *',
  '0 9 1 * *',
  '@daily',
];
const CRON_FIELDS = [
  { position: '1st', name: 'Minute', values: '0–59', sample: '30' },
  {
    position: '2nd',
    name: 'Hour',
    values: '0–23, on a 24-hour clock',
    sample: '8',
  },
  { position: '3rd', name: 'Day of the month', values: '1–31', sample: '*' },
  { position: '4th', name: 'Month', values: '1–12, or JAN–DEC', sample: '*' },
  {
    position: '5th',
    name: 'Day of the week',
    values: '0–6 from Sunday, or SUN–SAT',
    sample: '1-5',
  },
];
const CRON_SYMBOLS = [
  { symbol: '*', meaning: 'Every value' },
  { symbol: ',', meaning: 'A list: 9,17 is 9 and 17' },
  { symbol: '-', meaning: 'A range: 1-5 is Monday through Friday' },
  {
    symbol: '*/n',
    meaning: 'Every nth: */15 in the minute field is every 15 minutes',
  },
];

class CronHelp extends GlimmerComponent<{
  Args: { onPick: (expression: string) => void };
}> {
  @tracked open = false;
  examples = CRON_EXAMPLES.map((expression) => ({
    expression,
    reading: describeCron(expression, viewerClock())?.summary ?? '',
  }));
  fields = CRON_FIELDS;
  symbols = CRON_SYMBOLS;
  show = () => (this.open = true);
  close = () => (this.open = false);
  pick = (expression: string) => {
    this.args.onPick(expression);
    this.open = false;
  };
  <template>
    <Button
      @appearance='link'
      @size='s'
      class='cron-help__open'
      {{on 'click' this.show}}
    >How to write a schedule</Button>
    <Dialog
      @open={{this.open}}
      @onClose={{this.close}}
      @size='m'
      @label='How to write a schedule'
    >
      <:title>How to write a schedule</:title>
      <:default>
        <div class='cron-help'>
          <p class='cron-help__lead'>
            A schedule is a cron expression: five values separated by spaces.
            Each value’s position says what it sets: the first is the minute,
            the second the hour, then the day of the month, the month and the
            day of the week. Times are in the trigger’s time zone, and a
            schedule can run at most once every 5 minutes.
          </p>
          <figure class='cron-help__anatomy'>
            <div class='cron-help__parts'>
              {{#each this.fields as |field|}}
                <div class='cron-help__part'>
                  <code class='cron-help__value'>{{field.sample}}</code>
                  <span class='cron-help__label'>{{field.name}}</span>
                </div>
              {{/each}}
            </div>
            <figcaption>
              <Token @value='30 8 * * 1-5' />
              runs at 8:30 AM, Monday through Friday.
            </figcaption>
          </figure>
          <Table @label='What each position sets'>
            <:head>
              <tr>
                <th scope='col'>Position</th>
                <th scope='col'>Sets</th>
                <th scope='col'>Values</th>
              </tr>
            </:head>
            <:body>
              {{#each this.fields as |field|}}
                <tr>
                  <td>{{field.position}}</td>
                  <td>{{field.name}}</td>
                  <td>{{field.values}}</td>
                </tr>
              {{/each}}
            </:body>
          </Table>
          <Table @label='What each symbol means'>
            <:head>
              <tr><th scope='col'>Symbol</th><th scope='col'>Means</th></tr>
            </:head>
            <:body>
              {{#each this.symbols as |row|}}
                <tr>
                  <td><Token @value={{row.symbol}} /></td>
                  <td>{{row.meaning}}</td>
                </tr>
              {{/each}}
            </:body>
          </Table>
          <h3 class='cron-help__heading'>Common schedules</h3>
          <ul class='cron-help__examples'>
            {{#each this.examples as |example|}}
              <li class='cron-help__example'>
                <Token @value={{example.expression}} />
                <span>{{example.reading}}</span>
                <Button
                  @appearance='outlined'
                  @size='xs'
                  {{on 'click' (fn this.pick example.expression)}}
                >Use this</Button>
              </li>
            {{/each}}
          </ul>
        </div>
      </:default>
      <:footer>
        <Button @appearance='outlined' {{on 'click' this.close}}>Close</Button>
      </:footer>
    </Dialog>
    <style scoped>
      .cron-help__open {
        justify-self: start;
      }
      .cron-help {
        display: grid;
        gap: var(--boxel-sp);
      }
      .cron-help__anatomy {
        display: grid;
        gap: var(--boxel-sp-sm);
        margin: 0;
        padding: var(--boxel-sp);
        border: 1px solid var(--border);
        border-radius: var(--boxel-border-radius);
        font-size: var(--boxel-font-size-sm);
      }
      .cron-help__parts {
        display: grid;
        grid-template-columns: repeat(5, minmax(0, 1fr));
        gap: var(--boxel-sp-xs);
      }
      .cron-help__part {
        display: grid;
        justify-items: center;
        align-content: start;
        gap: var(--boxel-sp-4xs);
        text-align: center;
      }
      .cron-help__value {
        width: 100%;
        padding: var(--boxel-sp-4xs) 0;
        border-bottom: 2px solid var(--primary-ink);
        font-family: var(--font-mono);
        font-size: var(--boxel-font-size-lg);
        font-weight: 600;
      }
      .cron-help__label {
        color: var(--muted-foreground);
      }
      .cron-help__heading {
        margin: var(--boxel-sp-xs) 0 0;
      }
      .cron-help__examples {
        display: grid;
        gap: var(--boxel-sp-xs);
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .cron-help__example {
        display: grid;
        grid-template-columns: 9rem minmax(0, 1fr) auto;
        gap: var(--boxel-sp-sm);
        align-items: center;
        font-size: var(--boxel-font-size-sm);
      }
    </style>
  </template>
}

// A cron trigger's plain reading, as the trigger's view reads it: one
// sentence, then the times or days it names as bulleted lists when the
// sentence only counts them. Shown only for an expression the editor accepts.
class CronReading extends GlimmerComponent<{
  Args: {
    expression?: string | null;
    valid: boolean;
    timeZone?: string | null;
    count?: number | null;
    untilDate?: Date | null;
    untilTime?: string | null;
  };
  Element: HTMLDivElement;
}> {
  get reading() {
    let { expression, valid, timeZone, count, untilDate, untilTime } =
      this.args;
    if (!valid || !expression?.trim()) {
      return undefined;
    }
    let schedule = describeSchedule(expression, {
      timeZone: timeZone && isTimeZone(timeZone) ? timeZone : undefined,
      count,
      untilDate: isoDate(untilDate),
      untilTime,
    });
    return { summary: `${schedule.sentence}.`, groups: schedule.groups };
  }
  <template>
    {{#if this.reading}}
      <div class='cron-reading' ...attributes>
        <p class='cron-reading__summary'>{{this.reading.summary}}</p>
        {{#each this.reading.groups as |group|}}
          <div class='cron-reading__group'>
            <span class='cron-reading__label'>{{group.label}}</span>
            <ul class='cron-reading__list'>
              {{#each group.items as |item|}}
                <li>{{item}}</li>
              {{/each}}
            </ul>
          </div>
        {{/each}}
      </div>
    {{/if}}
    <style scoped>
      .cron-reading {
        display: grid;
        gap: var(--boxel-sp-2xs);
      }
      .cron-reading__summary {
        font-weight: 600;
      }
      .cron-reading__group {
        display: grid;
        gap: var(--boxel-sp-5xs);
      }
      .cron-reading__label {
        font-size: var(--boxel-font-size-xs);
        font-weight: 600;
        color: var(--muted-foreground);
      }
      .cron-reading__list {
        margin: 0;
        padding-inline-start: var(--boxel-sp);
      }
    </style>
  </template>
}

// A trigger in words: its kind, its name, and when it fires.
class TriggerEmbedded extends Component<typeof AutomationTrigger> {
  // What the server says of each trigger, by label, when the automation's
  // isolated view has read it: the runs left and the next run, so the
  // sentence can list the last few runs.
  @consume(TriggerStatusContextName) declare triggerStatus:
    | ((label: string | null | undefined) => TriggerStatus | undefined)
    | undefined;
  get kindLabel() {
    return (
      TRIGGER_KINDS.find((k) => k.value === this.args.model.kind)?.label ??
      'Unknown'
    );
  }
  // When a schedule fires, as one sentence: the times in the trigger's
  // zone, and how the trigger ends.
  get schedule() {
    let { expression, timeZone, count, untilDate, untilTime, label } =
      this.args.model;
    let status = this.triggerStatus?.(label);
    let schedule = describeSchedule(expression, {
      timeZone: timeZone && isTimeZone(timeZone) ? timeZone : undefined,
      count,
      untilDate: isoDate(untilDate),
      untilTime,
      runsLeft: status?.runsLeft,
      nextRun: status?.nextRun,
      now: nowDate().toISOString(),
    });
    // Each list leads in with its label: "At these times:", then "And on
    // these days:".
    let groups = schedule.groups.map((group, index) => ({
      lead:
        index === 0
          ? `${group.label.charAt(0).toUpperCase()}${group.label.slice(1)}:`
          : `And ${group.label}:`,
      items: group.items,
    }));
    return { sentence: `${schedule.sentence}.`, groups };
  }
  get summary() {
    let { kind } = this.args.model;
    if (kind === 'cron') {
      return 'On a schedule';
    }
    if (kind === 'once') {
      return 'Once';
    }
    return 'When a delivery arrives at';
  }
  // A one-time run, as a sentence.
  get once() {
    let { date, time, timeZone } = this.args.model;
    let when = [
      time ? `at ${readableTime(time)}` : undefined,
      `on ${readableDate(date) ?? 'a date not yet set'}`,
    ]
      .filter(Boolean)
      .join(' ');
    return `This trigger fires once, ${when}, in ${timeZone} time.`;
  }
  <template>
    <Item
      @size='s'
      @wrap={{true}}
      @alignStart={{true}}
      class='automation-trigger'
    >
      <:leading>
        <span class='automation-trigger__icon' title={{this.kindLabel}}>
          {{#if (eq @model.kind 'cron')}}
            <RepeatIcon width='18' height='18' aria-hidden='true' />
          {{else if (eq @model.kind 'once')}}
            <CalendarCheckIcon width='18' height='18' aria-hidden='true' />
          {{else}}
            <ZapIcon width='18' height='18' aria-hidden='true' />
          {{/if}}
          <VisuallyHidden>{{this.kindLabel}}</VisuallyHidden>
        </span>
      </:leading>
      <:title>{{@model.label}}</:title>
      <:description>
        {{this.summary}}
        {{#if (eq @model.kind 'webhook')}}
          <Token @value={{@model.webhookPath}} />
        {{/if}}
      </:description>
      <:default>
        {{#if (eq @model.kind 'webhook')}}
          {{! A delivery carries no time of its own. }}
        {{else}}
          <div class='automation-trigger__detail'>
            {{#if (eq @model.kind 'cron')}}
              <p
                class='automation-trigger__sentence'
                data-test-automation-trigger-schedule
              >{{this.schedule.sentence}}</p>
              {{#each this.schedule.groups as |group|}}
                <p class='automation-trigger__sentence'>{{group.lead}}</p>
                <ul class='automation-trigger__list'>
                  {{#each group.items as |item|}}
                    <li>{{item}}</li>
                  {{/each}}
                </ul>
              {{/each}}
              <p class='automation-trigger__cron'>
                Written as cron
                <Token @value={{@model.expression}} />
              </p>
            {{else}}
              <p class='automation-trigger__sentence'>{{this.once}}</p>
            {{/if}}
          </div>
        {{/if}}
      </:default>
    </Item>
    <style scoped>
      .automation-trigger {
        container-type: inline-size;
      }
      .automation-trigger__icon {
        display: grid;
        place-items: center;
        width: 2rem;
        height: 2rem;
        border-radius: var(--radius);
        background-color: var(--muted);
        color: var(--muted-foreground);
      }
      .automation-trigger__detail {
        display: grid;
        justify-items: start;
        gap: var(--boxel-sp-4xs);
        margin-top: var(--boxel-sp-2xs);
        font-size: var(--boxel-font-size-sm);
      }
      .automation-trigger__list {
        margin: 0 0 var(--boxel-sp-4xs);
        padding-inline-start: var(--boxel-sp-lg);
      }
      .automation-trigger__cron {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-2xs);
        margin: var(--boxel-sp-4xs) 0 0;
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
    </style>
  </template>
}

// When the automation runs. Which fields apply depends on `kind`:
//
// - `cron`: `expression` (five fields, or a macro such as `@daily`) in
//   `timeZone`, firing at most once every 5 minutes. It stops after `count`
//   runs, or after `untilDate` (at `untilTime`, else the end of that day, in
//   `timeZone`), whichever comes first.
// - `once`: `date` at `time` in `timeZone`.
// - `webhook`: a delivery to the incoming webhook at `webhookPath`, one the
//   realm can use: a webhook a direct writer of the realm made. The editor
//   picks it from the realm's `_automation-webhooks` list, and the server
//   refuses any other webhook when someone turns the automation on.
//
// Times are wall-clock `HH:MM`. `label` names the trigger within its
// automation. The server counts a trigger's runs by its label, so editing the
// trigger's schedule keeps its count and renaming it starts a new one.
export class AutomationTrigger extends FieldDef {
  static displayName = 'Trigger';

  @field kind = contains(AutomationTriggerKind);
  @field label = contains(StringField);
  @field expression = contains(StringField);
  @field timeZone = contains(StringField);
  @field untilDate = contains(DateField);
  @field untilTime = contains(StringField);
  @field count = contains(NumberField);
  @field date = contains(DateField);
  @field time = contains(StringField);
  @field webhookPath = contains(StringField);

  static embedded = TriggerEmbedded;

  static edit = class Edit extends Component<typeof AutomationTrigger> {
    constructor(owner: Owner, args: Edit['args']) {
      super(owner, args);
      // A new trigger is a schedule, as the editor shows it, and a schedule
      // or one-time run with no time zone yet starts in the editor's own, the
      // one its author most likely means. Filled after this render rather
      // than during it.
      Promise.resolve().then(() => {
        let model = this.args.model;
        if (this.isDestroying) {
          return;
        }
        if (!model.kind) {
          model.kind = 'cron';
        }
        if (!model.timeZone && model.kind !== 'webhook') {
          model.timeZone = localTimeZone();
        }
      });
    }
    // The trigger's own zone is always among the options, so the picker
    // shows it even when this runtime doesn't list it.
    get timeZones() {
      let zone = this.args.model.timeZone;
      let all = timeZones();
      return zone && !all.some((option) => option.value === zone)
        ? [timeZoneOption(zone), ...all]
        : all;
    }
    // What's wrong with each field, shown under it as the author types. The
    // expression is checked in the trigger's time zone with the rule the
    // server reads the declaration with, so an expression accepted here is
    // one the server accepts. The server checks more of the card when someone
    // turns the automation on; the rest of these catch the common slips early.
    get problems() {
      let m = this.args.model;
      let today = isoDate(new Date())!;
      let untilDate = isoDate(m.untilDate);
      let date = isoDate(m.date);
      let blank = (value: string | null | undefined) => !value?.trim();
      return {
        label: blank(m.label)
          ? 'Required: give this trigger a name'
          : undefined,
        expression: blank(m.expression)
          ? 'Required: enter when it runs, such as 0 7 * * MON'
          : cronTriggerProblem(m.expression!, m.timeZone ?? undefined)?.message,
        timeZone: blank(m.timeZone)
          ? 'Required: pick a time zone'
          : isTimeZone(m.timeZone!)
            ? undefined
            : 'Not a time zone; pick one from the list',
        webhookPath: blank(m.webhookPath)
          ? !this.webhooks.list
            ? 'Required: enter one of this workspace’s incoming webhooks'
            : this.webhooks.list.length
              ? 'Required: pick one of this workspace’s incoming webhooks'
              : undefined
          : this.webhooks.list &&
              !this.webhooks.list.some(
                (webhook) => webhook.webhookPath === m.webhookPath,
              )
            ? 'Pick one of this workspace’s incoming webhooks: Boxel turns the automation on only with a webhook that a realm administrator made'
            : undefined,
        time: blank(m.time) ? 'Required: enter a time' : undefined,
        untilDate:
          untilDate && untilDate < today
            ? 'That day has already passed'
            : undefined,
        untilTime:
          m.untilTime && !untilDate ? 'Pick the last day too' : undefined,
        date: !date
          ? 'Required: pick a day'
          : date < today
            ? 'That day has already passed'
            : undefined,
      };
    }
    get kind() {
      return this.args.model.kind ?? 'cron';
    }
    // The incoming webhooks the trigger may name, read only while the trigger
    // is a webhook trigger.
    private webhookList = automationWebhooks(this, () => ({
      wanted: this.kind === 'webhook',
      realmId: instanceRealmId(this.args.model as unknown as CardDef),
      tools: toolsOf(this.args.context),
    }));
    get webhooks(): WebhooksState {
      return this.webhookList.current;
    }
    // Whether the route answered, so the editor picks from its list. An
    // empty list counts: the editor then says the workspace has no webhook.
    get hasWebhookList() {
      return this.webhooks.list !== undefined;
    }
    // Each webhook as a choice. A path the card already holds that the list
    // lacks stays a choice too, so the picker shows the current value and
    // the problem under the field says why it can't stay.
    get webhookOptions() {
      let list = this.webhooks.list ?? [];
      let options = list.map((webhook) => ({
        value: webhook.webhookPath,
        label: webhook.webhookPath,
        meta: `${webhook.owner} made this webhook`,
      }));
      let current = this.args.model.webhookPath;
      if (current && !list.some((webhook) => webhook.webhookPath === current)) {
        options.unshift({
          value: current,
          label: current,
          meta: 'Not one of this workspace’s webhooks',
        });
      }
      return options;
    }
    get untilDate() {
      return isoDate(this.args.model.untilDate);
    }
    get date() {
      return isoDate(this.args.model.date);
    }
    assign = (name: string, value: unknown) => {
      (this.args.model as Record<string, unknown>)[name] = value;
    };
    // Switching to a schedule or a one-time run brings a time zone along.
    setKind = (kind: string) => {
      this.assign('kind', kind);
      if (kind !== 'webhook' && !this.args.model.timeZone) {
        this.assign('timeZone', localTimeZone());
      }
    };
    setText = (name: string, value: string) =>
      this.assign(name, value === '' ? null : value);
    setDate = (name: string, value: string) =>
      this.assign(name, localDate(value));
    <template>
      <div class='automation-trigger-edit'>
        <div class='automation-trigger-edit__row'>
          <Field @label='Runs on' @labelTag='span' as |_id _msg labelId|>
            <SegmentedControl
              @options={{TRIGGER_KINDS}}
              @value={{this.kind}}
              @onValueChange={{this.setKind}}
              aria-labelledby={{labelId}}
            />
          </Field>
          <Field
            @label='Label'
            @hint='Boxel counts this trigger’s runs under this name'
            @error={{this.problems.label}}
            @required={{true}}
            as |id msgId|
          >
            <Input
              @controlId={{id}}
              @required={{true}}
              @invalid={{if this.problems.label true false}}
              @describedBy={{msgId}}
              @value={{@model.label}}
              @onInput={{fn this.setText 'label'}}
            />
          </Field>
        </div>
        {{#if (eq this.kind 'cron')}}
          <div class='automation-trigger-edit__cron'>
            <div class='automation-trigger-edit__row'>
              <Field
                @label='Cron expression'
                @hint='Five fields, such as 0 7 * * MON, or a macro like @daily'
                @error={{this.problems.expression}}
                @required={{true}}
                as |id msgId|
              >
                <div class='automation-trigger-edit__mono'>
                  <Input
                    @controlId={{id}}
                    @required={{true}}
                    @invalid={{if this.problems.expression true false}}
                    @describedBy={{msgId}}
                    @value={{@model.expression}}
                    @placeholder='0 7 * * MON'
                    @onInput={{fn this.setText 'expression'}}
                  />
                </div>
              </Field>
              <Field
                @label='Time zone'
                @labelTag='span'
                @error={{this.problems.timeZone}}
                @required={{true}}
                as |_id _msg labelId|
              >
                <Combobox
                  @label='Time zone'
                  @invalid={{if this.problems.timeZone true false}}
                  @options={{this.timeZones}}
                  @value={{@model.timeZone}}
                  @placeholder='America/Chicago'
                  @onValueChange={{fn this.setText 'timeZone'}}
                  aria-labelledby={{labelId}}
                />
              </Field>
            </div>
            <CronHelp @onPick={{fn this.setText 'expression'}} />
          </div>
          <CronReading
            @expression={{@model.expression}}
            @valid={{if this.problems.expression false true}}
            @timeZone={{@model.timeZone}}
            @count={{@model.count}}
            @untilDate={{@model.untilDate}}
            @untilTime={{@model.untilTime}}
            class='automation-trigger-edit__reading'
          />
          <Fieldset
            @legend='When this trigger stops'
            @description='Set a number of runs, a last day, or both: this trigger stops at whichever comes first. Leave both empty to keep this trigger running.'
            class='automation-trigger-edit__stops'
          >
            <div
              class='automation-trigger-edit__row automation-trigger-edit__row--3'
            >
              <Field
                @label='Number of runs'
                @hint='A count, such as 52 for a year of weekly runs'
                as |id|
              >
                <NumberInput
                  @controlId={{id}}
                  @value={{@model.count}}
                  @min={{1}}
                  @precision={{0}}
                  @placeholder='No limit'
                  @onInput={{fn this.assign 'count'}}
                />
              </Field>
              <Field
                @label='Last day'
                @labelTag='span'
                @error={{this.problems.untilDate}}
              >
                <DatePicker
                  @value={{this.untilDate}}
                  @onValueChange={{fn this.setDate 'untilDate'}}
                />
              </Field>
              <Field
                @label='Time on the last day'
                @labelTag='span'
                @hint='Runs through the end of the day when empty'
                @error={{this.problems.untilTime}}
              >
                <TimeInput
                  @value={{@model.untilTime}}
                  @label='Time on the last day'
                  @onValueChange={{fn this.setText 'untilTime'}}
                />
              </Field>
            </div>
          </Fieldset>
        {{else if (eq this.kind 'once')}}
          <div
            class='automation-trigger-edit__row automation-trigger-edit__row--3'
          >
            <Field
              @label='Date'
              @labelTag='span'
              @error={{this.problems.date}}
              @required={{true}}
              @reserveMessage={{false}}
            >
              <DatePicker
                @value={{this.date}}
                @onValueChange={{fn this.setDate 'date'}}
              />
            </Field>
            <Field
              @label='Time'
              @labelTag='span'
              @error={{this.problems.time}}
              @required={{true}}
              @reserveMessage={{false}}
            >
              <TimeInput
                @value={{@model.time}}
                @label='Time'
                @onValueChange={{fn this.setText 'time'}}
              />
            </Field>
            <Field
              @label='Time zone'
              @labelTag='span'
              @error={{this.problems.timeZone}}
              @required={{true}}
              @reserveMessage={{false}}
              as |_id _msg labelId|
            >
              <Combobox
                @label='Time zone'
                @invalid={{if this.problems.timeZone true false}}
                @options={{this.timeZones}}
                @value={{@model.timeZone}}
                @placeholder='America/Chicago'
                @onValueChange={{fn this.setText 'timeZone'}}
                aria-labelledby={{labelId}}
              />
            </Field>
          </div>
        {{else if this.hasWebhookList}}
          <Field
            @label='Webhook'
            @hint='Each delivery to this webhook starts a run. The list shows every webhook that a realm administrator made.'
            @error={{this.problems.webhookPath}}
            @required={{true}}
            as |id|
          >
            {{#if this.webhookOptions.length}}
              <Select
                @controlId={{id}}
                @options={{this.webhookOptions}}
                @value={{@model.webhookPath}}
                @placeholder='Pick a webhook'
                @searchEnabled={{true}}
                @onValueChange={{fn this.setText 'webhookPath'}}
                data-test-automation-webhook-picker
              />
            {{else}}
              <EmptyState
                @size='s'
                @texture={{false}}
                @title='No incoming webhooks'
                @message='No realm administrator has made an incoming webhook. Once a realm administrator makes a webhook, reopen the editor to pick the webhook.'
                data-test-automation-webhook-picker-empty
              />
            {{/if}}
          </Field>
        {{else if this.webhooks.loading}}
          <LoadingState
            @label='Reading this workspace’s incoming webhooks'
            data-test-automation-webhook-picker-loading
          />
        {{else}}
          {{! Without the list (no way to ask, a failed request, or a viewer
              who isn't a direct writer), the path is typed; the server
              still checks the path on switch-on. }}
          <Field
            @label='Webhook path'
            @hint='One of this workspace’s incoming webhooks'
            @error={{this.problems.webhookPath}}
            @required={{true}}
            as |id msgId|
          >
            <div class='automation-trigger-edit__mono'>
              <Input
                @controlId={{id}}
                @required={{true}}
                @invalid={{if this.problems.webhookPath true false}}
                @describedBy={{msgId}}
                @value={{@model.webhookPath}}
                @onInput={{fn this.setText 'webhookPath'}}
              />
            </div>
          </Field>
        {{/if}}
      </div>
      <style scoped>
        .automation-trigger-edit {
          display: grid;
          gap: var(--boxel-sp);
          container-type: inline-size;
        }
        /* Pret UI's Field starts its control at the left, at its own width;
           a picker fills its column like the inputs beside it. */
        .automation-trigger-edit :deep(.pretui-combobox) {
          justify-self: stretch;
        }
        /* Each fieldset is a section of its own, with room above its title. */
        .automation-trigger-edit :deep(fieldset) {
          margin-top: var(--boxel-sp-xs);
        }
        .automation-trigger-edit__row {
          display: grid;
          grid-template-columns: repeat(2, minmax(0, 1fr));
          gap: var(--boxel-sp);
        }
        .automation-trigger-edit__row--3 {
          grid-template-columns: repeat(3, minmax(0, 1fr));
        }
        /* The schedule help belongs to the cron field, so it sits close. */
        .automation-trigger-edit__cron {
          display: grid;
          gap: var(--boxel-sp-2xs);
        }
        /* Date and time pickers size to their text; in a row they fill their
           column, like the inputs beside them. */
        .automation-trigger-edit__row :deep(.pretui-datepicker),
        .automation-trigger-edit__row :deep(.pretui-datepicker .pretui-popover),
        .automation-trigger-edit__row
          :deep(.pretui-datepicker .pretui-popup-anchor) {
          display: block;
          width: 100%;
        }
        .automation-trigger-edit__row :deep(.pretui-time) {
          display: flex;
          box-sizing: border-box;
          width: 100%;
        }
        .automation-trigger-edit__reading {
          padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
          border: 1px solid var(--border);
          border-radius: var(--radius);
          background-color: var(--background);
          font-size: var(--boxel-font-size-sm);
        }
        .automation-trigger-edit__stops :deep(.pretui-time) {
          width: 100%;
        }
        /* Pret UI's Input inherits its font, so a wrapper sets it. */
        .automation-trigger-edit__mono {
          justify-self: stretch;
          font-family: var(
            --font-mono,
            var(--boxel-monospace-font-family, monospace)
          );
        }
        @container (inline-size < 36rem) {
          .automation-trigger-edit__row,
          .automation-trigger-edit__row--3 {
            grid-template-columns: minmax(0, 1fr);
          }
        }
      </style>
    </template>
  };
}

// An outside service as it reads: its call, and the card type it is on.
// `openIssues` reads as "Open issues".
function operationTitle(name: string | null | undefined): string {
  let words = (name ?? '').replace(/([a-z0-9])([A-Z])/g, '$1 $2').toLowerCase();
  return words.charAt(0).toUpperCase() + words.slice(1);
}

class OperationView extends Component<typeof AutomationOperation> {
  // Both halves are set by Add an outside service; a row missing either
  // came from somewhere else and can't be called.
  get complete() {
    return Boolean(
      this.args.model.operation && this.args.model.targetType?.name,
    );
  }
  get title() {
    return operationTitle(this.args.model.operation);
  }
  <template>
    <Item @size='s' @wrap={{true}}>
      <:leading>
        <span class='automation-operation__icon' aria-hidden='true'>
          <PlugIcon width='18' height='18' />
        </span>
      </:leading>
      <:title>{{if this.complete this.title 'Not chosen'}}</:title>
      <:description>
        {{#if this.complete}}
          <Token @value={{@model.operation}} />
          on
          <Token @value={{@model.targetType.name}} />
        {{else}}
          Remove this, and add the outside service again.
        {{/if}}
      </:description>
    </Item>
    <style scoped>
      .automation-operation__icon {
        display: grid;
        place-items: center;
        width: 2rem;
        height: 2rem;
        border-radius: var(--radius);
        background-color: var(--muted);
        color: var(--muted-foreground);
      }
    </style>
  </template>
}

// A `callApi` operation the script may call: the card type that declares it
// and the operation's name.
export class AutomationOperation extends FieldDef {
  static displayName = 'Outside Service';

  @field targetType = contains(CodeRefField);
  @field operation = contains(StringField);

  static embedded = OperationView;

  // Chosen with Add an outside service, not typed: shown as it reads.
  static edit = OperationView;
}

// The limits, in the words the card shows them in: what each run may use, and
// what the automation may spend in a month.
const RUN_LIMITS = [
  {
    key: 'callApiCalls',
    label: 'Outside calls',
    hint: 'Requests to services outside this workspace',
    noneHint: 'No calls to services outside this workspace',
  },
  {
    key: 'responseBytes',
    label: 'Data received',
    hint: 'The total size of what those services send back',
    editLabel: 'Data received, in MB',
    editHint: 'The total size of what those services send back',
    // Saved in bytes, edited in megabytes.
    scale: 1_000_000,
    precision: 1,
    noneHint: 'Nothing may come back from outside services',
  },
  {
    key: 'writes',
    label: 'Saves',
    hint: 'Files and cards a run may create or change',
    noneHint: 'A run may not create or change any file or card',
    editHint: 'Files and cards a run may create or change, up to 10,000',
    max: 10_000,
  },
  {
    key: 'resolveCalls',
    label: 'AI requests',
    hint: 'Requests to an AI model',
    noneHint: 'No AI requests',
  },
  {
    key: 'aiCredits',
    label: 'AI spending',
    hint: 'Credits a run’s AI requests may cost',
    editLabel: 'AI spending, in credits',
    editHint:
      'Boxel counts each AI request at the request’s highest possible cost',
    noneHint: 'No credits for AI requests',
  },
  {
    key: 'seconds',
    label: 'Run time',
    hint: 'How long a run’s script may run, up to 20 minutes, not counting a wait for batched AI',
    noneHint:
      'How long a run’s script may run, up to 20 minutes, not counting a wait for batched AI',
    editLabel: 'Run time, in minutes',
    editHint: 'Up to 20 minutes',
    // Saved in seconds, edited in minutes.
    scale: 60,
    max: 20,
    precision: 1,
  },
] as const;

// What the automation may spend, counting every charge: runs, AI, storage and
// file traffic.
const CREDIT_LIMITS = [
  {
    key: 'dailyCredits',
    label: 'Credits a day',
    hint: 'The most this automation may spend in a day, counting every charge',
  },
  {
    key: 'monthlyCredits',
    label: 'Credits a month',
    hint: 'The most this automation may spend in a calendar month, counting every charge',
  },
] as const;

// What one run may do, and what the automation may spend in a calendar month.
// Each is a ceiling: Boxel stops a run that tries to go past one, and 0
// means the run may not do that at all.
export class AutomationCaps extends FieldDef {
  static displayName = 'Automation Caps';

  @field callApiCalls = contains(NumberField);
  @field responseBytes = contains(NumberField);
  @field resolveCalls = contains(NumberField);
  // Credits a run's AI requests may cost in all. Boxel refuses an AI request
  // whose most possible cost would take the run past it.
  @field aiCredits = contains(NumberField);
  // At most 10,000.
  @field writes = contains(NumberField);
  // At most 1200 (20 minutes).
  @field seconds = contains(NumberField);
  // At most `monthlyCredits`.
  @field dailyCredits = contains(NumberField);
  @field monthlyCredits = contains(NumberField);

  static embedded = class Embedded extends Component<typeof AutomationCaps> {
    get runItems() {
      let caps = this.args.model as unknown as Record<
        string,
        number | undefined
      >;
      return RUN_LIMITS.map((limit) => ({
        key: limit.key,
        label: limit.label,
        value:
          caps[limit.key] == null
            ? 'Not set'
            : limit.key === 'seconds'
              ? duration(caps.seconds)
              : limit.key === 'aiCredits' && caps.aiCredits !== 0
                ? `${count(caps.aiCredits)} credits`
                : capValue(caps[limit.key]),
      }));
    }
    // The line under each limit's value: what it covers, or what 0 forbids.
    hintFor = (key: string | undefined) => {
      let limit = RUN_LIMITS.find((l) => l.key === key);
      let caps = this.args.model as unknown as Record<
        string,
        number | undefined
      >;
      if (!limit || !key) {
        return '';
      }
      if (caps[key] == null) {
        return NOT_SET_HINT;
      }
      if (caps[key] === 0) {
        return limit.noneHint;
      }
      // Either AI limit at 0 forbids AI requests, so the other AI limit
      // names the one that stops it.
      if (key === 'resolveCalls' && caps.aiCredits === 0) {
        return 'Unused while AI spending is 0';
      }
      if (key === 'aiCredits' && caps.resolveCalls === 0) {
        return 'Unused while AI requests is 0';
      }
      return limit.hint;
    };
    get dayCredits() {
      return count(this.args.model.dailyCredits);
    }
    get monthCredits() {
      return count(this.args.model.monthlyCredits);
    }
    get hasBoth() {
      return this.hasDay && this.hasMonth;
    }
    get hasDay() {
      return this.args.model.dailyCredits != null;
    }
    get hasMonth() {
      return this.args.model.monthlyCredits != null;
    }
    get spendsNothing() {
      return (
        this.args.model.dailyCredits === 0 ||
        this.args.model.monthlyCredits === 0
      );
    }
    <template>
      <div class='automation-limits'>
        <Descriptions
          @items={{this.runItems}}
          @columns={{3}}
          @layout='vertical'
          @bordered={{true}}
        >
          <:value as |item|>
            <span class='automation-limits__value'>
              {{#if (eq item.value 'None')}}
                None
              {{else if (eq item.value 'Not set')}}
                Not set
              {{else if (eq item.key 'responseBytes')}}
                <FormatBytes @value={{@model.responseBytes}} @base='decimal' />
              {{else}}
                {{item.value}}
              {{/if}}
            </span>
            <span class='automation-limits__hint'>{{this.hintFor
                item.key
              }}</span>
          </:value>
        </Descriptions>
        <p class='automation-limits__month'>
          {{#if this.spendsNothing}}
            This automation may not spend any credits.
          {{else if this.hasBoth}}
            This automation may spend at most
            <strong>{{this.dayCredits}}</strong>
            credits a day and
            <strong>{{this.monthCredits}}</strong>
            credits a calendar month, counting every charge: runs, AI, storage
            and file traffic.
          {{else if this.hasDay}}
            This automation may spend at most
            <strong>{{this.dayCredits}}</strong>
            credits a day, counting every charge: runs, AI, storage and file
            traffic.
          {{else if this.hasMonth}}
            This automation may spend at most
            <strong>{{this.monthCredits}}</strong>
            credits a calendar month, counting every charge: runs, AI, storage
            and file traffic.
          {{else}}
            No credit limit is set. Boxel won’t run this automation until a
            daily or a monthly limit is.
          {{/if}}
        </p>
      </div>
      <style scoped>
        .automation-limits {
          display: grid;
          gap: var(--boxel-sp);
        }
        .automation-limits__value {
          display: block;
          font-size: var(--boxel-font-size-md);
          font-weight: 600;
          font-variant-numeric: tabular-nums;
        }
        .automation-limits__hint {
          display: block;
          font-size: var(--boxel-font-size-xs);
          color: var(--muted-foreground);
        }
      </style>
    </template>
  };

  static edit = class Edit extends Component<typeof AutomationCaps> {
    runLimits = RUN_LIMITS;
    // Run time is edited in minutes and data in megabytes, and saved as the
    // seconds and bytes the server reads.
    editLabel = (limit: (typeof RUN_LIMITS)[number]) =>
      'editLabel' in limit ? limit.editLabel : limit.label;
    scaleOf = (limit: (typeof RUN_LIMITS)[number]) =>
      'scale' in limit ? limit.scale : 1;
    maxOf = (limit: (typeof RUN_LIMITS)[number]) =>
      'max' in limit ? limit.max : undefined;
    precisionOf = (limit: (typeof RUN_LIMITS)[number]) =>
      'precision' in limit ? limit.precision : 0;
    shown = (limit: (typeof RUN_LIMITS)[number]) => {
      let value = this.value(limit.key);
      return value == null ? undefined : value / this.scaleOf(limit);
    };
    assignScaled = (limit: (typeof RUN_LIMITS)[number], value: number | null) =>
      this.assign(
        limit.key,
        value == null ? null : Math.round(value * this.scaleOf(limit)),
      );
    // An empty run limit is an error: every one must be set.
    runProblem = (key: string) =>
      this.value(key) == null ? REQUIRED_LIMIT : undefined;
    editHint = (limit: (typeof RUN_LIMITS)[number]) =>
      'editHint' in limit ? limit.editHint : limit.hint;
    // Either credit limit is enough; with one empty, the other governs.
    creditHint = (limit: (typeof CREDIT_LIMITS)[number]) => {
      if (this.value(limit.key) != null) {
        return limit.hint;
      }
      return limit.key === 'dailyCredits'
        ? 'No daily limit: only the monthly limit applies'
        : 'No monthly limit: only the daily limit applies';
    };
    creditLimits = CREDIT_LIMITS;
    // The daily cap is a share of the monthly one, never more.
    creditProblem = (key: string) => {
      let { dailyCredits, monthlyCredits } = this.args.model;
      if (dailyCredits == null && monthlyCredits == null) {
        return NO_CREDIT_LIMIT;
      }
      return key === 'dailyCredits' &&
        typeof dailyCredits === 'number' &&
        typeof monthlyCredits === 'number' &&
        dailyCredits > monthlyCredits
        ? 'Can’t be more than the credits a month.'
        : undefined;
    };
    assign = (name: string, value: number | null) => {
      (this.args.model as Record<string, unknown>)[name] = value;
    };
    value = (name: string) =>
      (this.args.model as Record<string, unknown>)[name] as number | undefined;
    <template>
      <div class='automation-caps-edit'>
        {{#each this.runLimits as |limit|}}
          <Field
            class={{if
              (eq limit.key 'aiCredits')
              'automation-caps-edit__footnoted'
            }}
            @label={{this.editLabel limit}}
            @hint={{this.editHint limit}}
            @error={{this.runProblem limit.key}}
            @required={{true}}
            as |id|
          >
            <NumberInput
              @controlId={{id}}
              @required={{true}}
              @invalid={{if (this.runProblem limit.key) true false}}
              @value={{this.shown limit}}
              @min={{0}}
              @max={{this.maxOf limit}}
              @precision={{this.precisionOf limit}}
              @onInput={{fn this.assignScaled limit}}
            />
          </Field>
        {{/each}}
      </div>
      <div class='automation-caps-edit automation-caps-edit--credits'>
        {{#each this.creditLimits as |limit|}}
          <Field
            @label={{limit.label}}
            @hint={{this.creditHint limit}}
            @error={{this.creditProblem limit.key}}
            as |id|
          >
            <NumberInput
              @controlId={{id}}
              @invalid={{if (this.creditProblem limit.key) true false}}
              @value={{this.value limit.key}}
              @min={{0}}
              @precision={{0}}
              @onInput={{fn this.assign limit.key}}
            />
          </Field>
        {{/each}}
      </div>
      <p class='automation-caps-edit__footnote'><sup
          class='automation-caps-edit__mark'
        >†</sup>
        Boxel charges the actual amount once the AI provider reports the amount.</p>
      <style scoped>
        .automation-caps-edit {
          display: grid;
          grid-template-columns: repeat(auto-fill, minmax(14rem, 1fr));
          gap: var(--boxel-sp-xs) var(--boxel-sp);
        }
        /* The AI spending hint points at the footnote below. Field's hint
           is plain text, so the mark goes on after it here, on the hint
           only: an error in its place gets none. */
        .automation-caps-edit__footnoted
          :deep(.pretui-cue[data-kind='description'] .pretui-cue-text::after) {
          content: '†';
          margin-left: 0.1em;
          font-size: 0.9em;
          font-weight: 600;
          line-height: 0;
          vertical-align: super;
        }
        .automation-caps-edit__mark {
          font-size: 0.9em;
          font-weight: 600;
          line-height: 0;
        }
        .automation-caps-edit__footnote {
          margin: var(--boxel-sp) 0 0;
          font-size: var(--boxel-font-size-xs);
          color: var(--muted-foreground);
        }
        /* Spending gets a row of its own: a day and a month side by side. */
        .automation-caps-edit--credits {
          margin-top: var(--boxel-sp-xs);
        }
      </style>
    </template>
  };
}

type Tools = NonNullable<CardContext['toolContext']>;

type ScriptState = {
  text: string | undefined;
  failure: string | undefined;
  loading: boolean;
};

// The text of the script an automation links, read through the host's file
// tool and read again whenever the workspace reports the file changed. With
// no tools (a prerendered view) it stays unloaded.
function scriptText(
  owner: object,
  args: () => {
    url: string | undefined;
    realm: string | undefined;
    realmId: string | undefined;
    tools: Tools | undefined;
  },
) {
  // The resource runs again whenever an argument it reads changes, such as
  // the card context after a save. The state lives across those runs while
  // the script is the same file, so a run never blanks text already read,
  // which would empty the editor and make it read-only until the read ends.
  let kept: { url: string | undefined; state: ScriptState } | undefined;
  return use(
    owner,
    resource(({ on }) => {
      let { url, realm, realmId, tools } = args();
      if (!kept || kept.url !== url) {
        kept = {
          url,
          state: new TrackedObject<ScriptState>({
            text: undefined,
            failure: undefined,
            loading: false,
          }),
        };
      }
      let state = kept.state;
      if (!url || !tools) {
        return state;
      }
      let ended = false;
      let latest = 0;
      let read = async () => {
        let asked = ++latest;
        // Not while the resource runs: the page may have read `loading`
        // already in this render.
        await Promise.resolve();
        if (ended || asked !== latest) {
          return;
        }
        state.loading = true;
        try {
          let file = await new ReadSourceTool(tools).execute({ path: url });
          if (!ended && asked === latest) {
            state.text = file.content ?? '';
            state.failure = undefined;
          }
        } catch (e) {
          if (!ended && asked === latest) {
            state.failure = e instanceof Error ? e.message : String(e);
          }
        } finally {
          if (!ended && asked === latest) {
            state.loading = false;
          }
        }
      };
      read();
      // The realm reports changed files by URL; the link may be a URL or a
      // prefix-form identifier, so the two meet at the path in the realm.
      let path = realmId ? pathInRealm(url, realmId) : undefined;
      let unsubscribe =
        realm && path
          ? subscribeToRealm(realm, (event) => {
              if (
                event.eventName === 'index' &&
                'invalidations' in event &&
                event.invalidations.includes(realm + path)
              ) {
                read();
              }
            })
          : undefined;
      on.cleanup(() => {
        ended = true;
        unsubscribe?.();
      });
      return state;
    }),
  );
}

// A file's path within its realm, or undefined when it's in another realm.
// `realmId` is the realm in the same form as the card's ids (see
// `instanceRealmId`), so the two compare without the realm mappings.
function pathInRealm(id: string, realmId: string): string | undefined {
  let paths = new RealmPaths(ri(realmId));
  let file = rri(id);
  return paths.inRealm(file) ? paths.local(file) : undefined;
}

function toolsOf(context: CardContext | undefined): Tools | undefined {
  return context?.toolContext ?? context?.commandContext;
}

function fileName(url: string | undefined): string | undefined {
  return url?.split('/').pop();
}

// What the server knows about an automation: whether someone switched the
// automation on, its state, who pays, and how far each trigger has got. The
// realm's `_automation-status` route shows this only to the realm's direct
// writers. Any other viewer the realm admits is told they aren't a direct
// writer (`meta.directWriter: false`): a viewer the realm's permissions let
// read, and a viewer the realm hands to its policy, whom a grant may admit to
// the card but never to the server's state. Then `visible` stays false and the
// views show the card's own fields alone, as they do when the route can't be
// asked or the request fails.
type AutomationState =
  | 'active'
  | 'paused'
  | 'waiting-for-credits'
  | 'waiting-for-key-approval'
  | 'done';
type PauseReason =
  | 'requested'
  | 'realm-archived'
  | 'payer-lost-access'
  | 'caps-raised'
  | 'batched-ai-enabled'
  | 'webhook-changed'
  | 'webhook-owner-lost-access'
  | 'realms-changed'
  | 'realm-access-lost'
  | 'read-realm-archived'
  | 'read-realm-deleted'
  | 'repeated-failures'
  | 'too-many-files'
  | 'invalid-declaration';
// One thing the server found wrong when the server read the card as an
// automation: a `path` into the card (`triggers.0.expression`, `caps.writes`)
// and a message for a person.
interface DeclarationProblem {
  code: string;
  path: string;
  message: string;
  // The workspace a problem with one of the card's other workspaces names.
  realm?: string;
}
interface TriggerStatus {
  label: string;
  runs: number;
  runsLeft?: number;
  runsLeftAtLeast?: boolean;
  until?: string;
  nextRun?: string;
  spent?: boolean;
}
// The automation's last run that started and has ended, with the milestones
// its script reported: the script declares them with
// `realm.progress.plan([...])` and marks each with
// `realm.progress.milestone(name)`, so they come from the run, never from a
// field on the card.
interface RunMilestone {
  name: string;
  planned: boolean;
  startedAt: string;
  endedAt: string | null;
  ms: number;
  // The notable tasks the script reported inside the milestone with
  // `realm.progress.task(text)`, in order.
  tasks?: RunTask[];
}
interface RunTask {
  text: string;
  at: string;
}
interface LastRun {
  runId: string;
  // A running run names the milestone it is in.
  current?: string | null;
  // The run reached its commit, so its script is over: the run is in no
  // milestone and its last milestone has ended. It stays set once the run
  // ends, so a run whose commit failed says so.
  commitStarted?: boolean;
  state: RunState;
  startedAt: string | null;
  finishedAt: string | null;
  plan: string[];
  milestones: RunMilestone[];
  ahead: string[];
  failedIn: string | null;
  dropped: number;
  // Tasks the script reported that the run didn't record: past the most a
  // run records, or inside a milestone the run didn't record.
  tasksDropped?: number;
}
interface RunFailure {
  runId: string;
  reason: string | null;
  message: string | null;
  finishedAt: string;
}
// What the automation's last run used of each per-run limit. `seconds` is
// the time the run's time limit counted, which leaves out a wait for batched
// AI between passes, from a server that reports it; an older server reports
// the run's time from start to finish, wait included.
type RunUsage = {
  callApiCalls: number;
  responseBytes: number;
  resolveCalls: number;
  aiCredits: number;
  writes: number;
  seconds: number | null;
};
// The per-run limits a run was held to: the card's limits as the run's
// admission read them, lowered to what the payer agreed to. The server
// records them when it admits a run.
type RunLimits = {
  callApiCalls: number;
  responseBytes: number;
  resolveCalls: number;
  aiCredits: number;
  writes: number;
  seconds: number;
};
type ServerStatus =
  | {
      switchedOn: false;
      // The last run that started and has ended.
      lastRun?: LastRun | null;
      // The run in progress: running, waiting for batched AI between
      // passes, or pending with its next pass queued after batched AI. A
      // server that reads only a running run as in progress leaves the
      // others out.
      currentRun?: LastRun | null;
      lastRunUsage?: RunUsage | null;
      // Absent from a server that doesn't report them. Null without a last
      // run, for a run no attempt admitted, for a run the server has no
      // limits recorded for, and when the recorded limits aren't six
      // numbers.
      lastRunLimits?: RunLimits | null;
    }
  | {
      switchedOn: true;
      lastRun?: LastRun | null;
      currentRun?: LastRun | null;
      state: AutomationState;
      pauseReason: PauseReason | null;
      // What the server found wrong with the card, when the pause reason is
      // `invalid-declaration`, or the workspaces the runs can't read, each
      // in `realm`, for a pause about them.
      pauseProblems?: DeclarationProblem[] | null;
      payer: string | null;
      viewerIsPayer: boolean;
      nextRun: string | null;
      lastResult: 'complete' | 'error' | 'canceled' | null;
      lastFinishedAt: string | null;
      // The automation's failure streak: how many of its scheduled runs
      // failed in a row since its last complete one, counting from its
      // switch-on or latest resume, and the latest of them. Either may be
      // absent.
      failuresInARow?: number;
      lastFailure?: RunFailure | null;
      // The monthly credit cap the payer agreed to, or null when there is
      // none, and what the automation was charged this UTC month. Absent
      // from a server that doesn't report them.
      monthlyCredits?: number | null;
      spentThisMonth?: number;
      // The daily credit cap the payer agreed to, or null when there is none,
      // and what the automation was charged this UTC day.
      dailyCredits?: number | null;
      spentToday?: number;
      lastRunUsage?: RunUsage | null;
      lastRunLimits?: RunLimits | null;
      triggers: TriggerStatus[];
      // Each declared operation's key approvals, read only by a view that
      // asks for them (`keyApprovals=true`). Absent when the realm can't
      // check them.
      keyApprovals?: KeyApprovalStatus;
      // What tells the realm's direct writers the automation stopped doing
      // its job, and what fixes it. Absent from a server that doesn't report
      // notices.
      notice?: AutomationNotice | null;
      // The automation's batches of AI requests that a run waits on, earliest
      // deadline first, and how many there are in all. A pause holds each
      // run waiting on a batch until a resume, and a remove cancels each
      // such run, while Boxel still bills the batch. Absent from a server
      // that doesn't report open batches.
      openBatches?: OpenBatch[];
      openBatchCount?: number;
    };
// One of the automation's open batches of AI requests: when the batch is due
// back, how many requests the batch holds, and whether the run waiting on
// the batch waits on more than the batch: a pause or a key approval holds
// the run, or Boxel retries reading a completed batch.
interface OpenBatch {
  batchId: string;
  deadline: string;
  requestCount: number;
  held: boolean;
  // The run that waits on the batch, when OpenRouter accepted the batch,
  // OpenRouter's status for the batch, and what Boxel charged for the batch.
  // Absent from a server that doesn't report them.
  runId?: string;
  submittedAt?: string;
  state?: string;
  cost?: BatchCharge;
}
// What Boxel charged for a batch of AI requests: pending until the AI
// provider reports what the batch cost, then the credits Boxel charged, and
// whether Boxel charged the batch's estimate because the AI provider
// reported no cost.
type BatchCharge =
  | { kind: 'pending' }
  | { kind: 'settled'; credits: number; estimated: boolean };
// A batch of AI requests as an opened run shows the batch: a wait inside the
// run whose pass sent the batch.
interface RunBatch {
  batchId: string;
  // The run that sent the batch, and waits on the batch.
  runId: string;
  // The run milestone the run was in when the run's pass sent the batch.
  milestone: string | null;
  requestCount: number;
  submittedAt: string;
  deadline: string;
  finalizedAt: string | null;
  // OpenRouter's status for the batch as last read, and when.
  state: string;
  stateReadAt: string;
  // How the batch stands for the run: still waiting, completed (a pass read
  // the batch's results), deadline reached (a pass sent the requests at the
  // normal price), ended by the AI provider before any results (the same
  // fallback), or the run ending before any pass read the batch.
  outcome:
    | 'waiting'
    | 'completed'
    | 'deadline-reached'
    | 'provider-ended'
    | 'run-ended';
  // Why the run waits on more than the batch: the automation is paused or
  // waiting for a key approval, or Boxel retries reading a completed batch.
  // Null when nothing holds the run, or no pass waits on the batch any more.
  hold?: 'paused' | 'waiting-for-key-approval' | 'retrying' | null;
  cost: BatchCharge;
}
// Where one credential slot of an operation stands: its key's owner
// approved the automation's use of the key (`approved`), hasn't yet
// (`waiting`), or the slot can't be served at all for now: no share in the
// realm (`no-share`), a request changed since its owner approved the request
// (`needs-reapproval`), a suspended share (`share-suspended`), or a key the
// service refused (`key-rejected`).
type SlotApprovalState =
  | 'approved'
  | 'waiting'
  | 'no-share'
  | 'needs-reapproval'
  | 'share-suspended'
  | 'key-rejected';
// The secure window page that fixes a slot, when the viewer can fix it.
type SlotApprovalFix =
  | 'approve'
  | 'review-changes'
  | 'replace-key'
  | 'swap-key'
  | 'share-key';
interface SlotApproval {
  slot: string;
  kind: 'userKey' | 'apiKey';
  state: SlotApprovalState;
  // The share the slot sends. A suspended share says why: a realm
  // administrator suspended the share (`suspended-by-writer`, with who in
  // `suspendedBy` when the viewer may see them, or `suspendedByViewer`), the
  // key's owner is no longer a realm administrator (`owner-lost-write`), or
  // the key's owner deleted the key (`key-deleted`).
  share?: {
    id: string;
    label: string;
    suspensionReason?: string;
    suspendedBy?: string | null;
    suspendedByViewer?: boolean;
  };
  // The personal key the slot sends, named only to the key's owner.
  key?: { name: string };
  viewerIsKeyOwner: boolean;
  // The key owner's Matrix id, only when ADR 011 lets the viewer see them;
  // null otherwise.
  keyOwner: string | null;
  approvedAt?: string;
  fix?: SlotApprovalFix;
  // Set when the viewer can't fix the slot: the key's owner fixes it.
  actor?: 'key-owner';
}
interface OperationApproval {
  operation: string;
  targetType: { module: string; name: string };
  state: 'approved' | 'missing' | 'unavailable';
  refusal?: { code: string; detail: string };
  slots: SlotApproval[];
}
interface KeyApprovalStatus {
  approved: boolean;
  operations: OperationApproval[];
}
// What tells the realm's direct writers the automation stopped doing its job,
// as the status route reports it: why (a pause reason, a wait, or the code a
// refused run ended with), whom the notice is for and whether the viewer is
// one of them, the run it is about, the operation a refused run named, the
// suspended share a refused run named, and what fixes a rejected credential.
interface AutomationNotice {
  reason:
    | 'repeated-failures'
    | 'payer-lost-access'
    | 'caps-raised'
    | 'batched-ai-enabled'
    | 'webhook-changed'
    | 'webhook-owner-lost-access'
    | 'invalid-declaration'
    | 'waiting-for-key-approval'
    | 'binding-not-approved'
    | 'binding-needs-reapproval'
    | 'share-suspended'
    | 'key-approval-ended'
    | 'waiting-for-credits'
    | 'credential-rejected';
  audience: 'payer' | 'direct-writers' | 'client-owner';
  forViewer: boolean;
  run: {
    runId: string;
    reason: string | null;
    message: string | null;
    finishedAt: string | null;
  } | null;
  operation: { name: string; module: string; typeName: string } | null;
  // The suspended share a `share-suspended` notice names, and null on every
  // other notice. Typed as always present, like the realm server's own
  // notice the card hands on, though a realm server that doesn't name the
  // share leaves it out, so a check reads it for truthiness, not `!== null`.
  shareId: string | null;
  credential:
    | { kind: 'reconnect'; keyId: string }
    | { kind: 'connect-again'; keyId: string }
    | { kind: 'fix-client'; clientKeyId: string }
    | { kind: 'fix-share'; shareId: string }
    | null;
}
// A limit the automation is near or at.
interface LimitNear {
  name: string;
  // The limit in a word or two, for a chip.
  short: string;
  reached: boolean;
  share: number;
  text: string;
}
// The share of a limit from which the card says the automation is near it.
const LIMIT_NEAR_SHARE = 0.8;
// A byte count as people read it: "4.6 MB".
const oneDecimal = new Intl.NumberFormat('en-US', { maximumFractionDigits: 1 });
function bytes(n: number): string {
  if (n >= 1_000_000) {
    return `${oneDecimal.format(n / 1_000_000)} MB`;
  }
  if (n >= 1_000) {
    return `${oneDecimal.format(n / 1_000)} KB`;
  }
  return `${tally(n)} bytes`;
}
type StatusState = {
  // Whether the view knows what to show: the route answered, or the view
  // has no way to ask (no tools, as in a prerender).
  known: boolean;
  visible: boolean;
  status: ServerStatus | undefined;
  // When the status was read, in epoch milliseconds: a running milestone's
  // time is the server's figure as of this read.
  readAt: number;
};

const STATUS_PATH = '_automation-status';

// An incoming webhook an automation may name, as the realm's
// `_automation-webhooks` route lists it: one that a direct writer of the
// realm made. The route lists webhooks only to the realm's direct writers.
// Any other viewer the realm admits, whether the realm's permissions let them
// read or the realm hands them to its policy, is told they aren't a direct
// writer (`meta.directWriter: false`). Then the editor takes a typed path, as
// it does when the route can't be asked or the request fails.
interface AutomationWebhook {
  webhookPath: string;
  owner: string;
}
type WebhooksState = {
  loading: boolean;
  // Undefined until the route answers, and when the route can't be asked,
  // fails, or says the viewer isn't a direct writer: the editor then takes a
  // typed path.
  list: AutomationWebhook[] | undefined;
};
const WEBHOOKS_PATH = '_automation-webhooks';

function automationWebhooks(
  owner: object,
  args: () => {
    // Whether the trigger is a webhook trigger: the list is read only then.
    wanted: boolean;
    realmId: string | undefined;
    tools: Tools | undefined;
  },
) {
  // The resource runs again on every edit to the trigger, since the trigger
  // is one tracked field of its card. The list is read once per realm and
  // kept across those runs, so an edit never asks the route again, and a
  // list already read stays while the author edits.
  let kept:
    | { realmId: string | undefined; state: WebhooksState; asked: boolean }
    | undefined;
  return use(
    owner,
    resource(({ on }) => {
      let { wanted, realmId, tools } = args();
      if (!kept || kept.realmId !== realmId) {
        kept = {
          realmId,
          asked: false,
          state: new TrackedObject<WebhooksState>({
            loading: false,
            list: undefined,
          }),
        };
      }
      let current = kept;
      let state = current.state;
      if (!wanted || !realmId || !tools || current.asked) {
        return state;
      }
      current.asked = true;
      let ended = false;
      on.cleanup(() => {
        ended = true;
      });
      (async () => {
        // Not while the resource runs: the page may have read `loading`
        // already in this render.
        await Promise.resolve();
        state.loading = true;
        try {
          // The realm identifier may be in prefix form; the tool resolves it
          // to the realm's URL.
          let result = await new AuthedFetchTool(tools).execute({
            url: `${realmId}${WEBHOOKS_PATH}`,
            acceptHeader: 'application/json',
          });
          if (result.ok && result.body?.meta?.directWriter !== false) {
            state.list = (
              (result.body?.data ?? []) as { attributes: AutomationWebhook }[]
            ).map(({ attributes }) => attributes);
          }
        } catch {
          // The editor takes a typed path while there is no list.
        } finally {
          state.loading = false;
          if (ended && !state.list) {
            // Torn down before the answer: a later run may ask again.
            current.asked = false;
          }
        }
      })();
      return state;
    }),
  );
}

function automationStatus(
  owner: object,
  args: () => {
    id: string | undefined;
    realm: string | undefined;
    realmId: string | undefined;
    tools: Tools | undefined;
    // Ask for the automation's key approvals too. Checking them looks up
    // each declared operation, so only the isolated view, which shows them,
    // asks.
    keyApprovals?: boolean;
  },
) {
  let kept: { url: string | undefined; state: StatusState } | undefined;
  return use(
    owner,
    resource(({ on }) => {
      let { id, realm, realmId, tools, keyApprovals } = args();
      let path = id && realmId ? pathInRealm(id, realmId) : undefined;
      let url =
        realm && path !== undefined
          ? `${realm}${STATUS_PATH}?automation=${encodeURIComponent(
              realm + path,
            )}`
          : undefined;
      // The answer lives across the resource's runs while the card is the
      // same, so a run never swaps the status back to the reader's callout
      // while it asks again.
      if (!kept || kept.url !== url) {
        kept = {
          url,
          state: new TrackedObject<StatusState>({
            known: false,
            visible: false,
            status: undefined,
            readAt: now(),
          }),
        };
      }
      let state = kept.state;
      if (!realm || path === undefined || !url || !tools) {
        state.known = true;
        return state;
      }
      let ended = false;
      let latest = 0;
      // A run moving (a `job` event) changes no key approval, so that read
      // skips the check, which looks up every declared operation, and keeps
      // the approvals the last read answered. A run that ends checks again:
      // a service refusing the run's key marks the key rejected. Reads are
      // latest-wins, so a check one read asked for stays owed (`keysOwed`)
      // until a read that made the check lands: a later read, even a run's,
      // makes the check for it rather than dropping it.
      let keysOwed = false;
      let read = async ({ checkKeys = true }: { checkKeys?: boolean } = {}) => {
        keysOwed ||= checkKeys;
        let asked = ++latest;
        await Promise.resolve();
        if (ended || asked !== latest) {
          return;
        }
        let checking = keysOwed;
        try {
          let result = await new AuthedFetchTool(tools).execute({
            url: keyApprovals && checking ? `${url}&keyApprovals=true` : url,
            acceptHeader: 'application/json',
          });
          if (ended || asked !== latest) {
            return;
          }
          let status =
            result.ok && result.body?.meta?.directWriter !== false
              ? (result.body?.data?.attributes as ServerStatus | undefined)
              : undefined;
          let shownKeys = state.status?.switchedOn && state.status.keyApprovals;
          if (
            keyApprovals &&
            !checking &&
            shownKeys &&
            status?.switchedOn &&
            !status.keyApprovals
          ) {
            status = { ...status, keyApprovals: shownKeys };
          }
          state.status = status;
          state.readAt = now();
          state.visible = Boolean(status);
          state.known = true;
          if (checking) {
            keysOwed = false;
          }
        } catch {
          if (!ended && asked === latest) {
            state.status = undefined;
            state.visible = false;
            state.known = true;
          }
        }
      };
      read();
      // An edit to the card changes its triggers, so their runs left change
      // too. A run of the automation that moves (it starts, reaches a
      // milestone, commits or ends, or a pause cancels it), and a change to
      // the automation's own state (such as switching it on, pausing,
      // resuming or removing it), change its row and not the card. The
      // realm tells its direct writers, the viewers this route shows the row
      // to, with a `job` event for a run and an `automation` event for the
      // automation, each naming the automation by its identifier, spelled as
      // the card's id is.
      let unsubscribe = subscribeToRealm(realm, (event) => {
        if (
          (event.eventName === 'index' &&
            'invalidations' in event &&
            event.invalidations.some(
              (u) => u === realm + path || u === `${realm}${path}.json`,
            )) ||
          (event.eventName === 'automation' && event.automation === id)
        ) {
          read();
        } else if (event.eventName === 'job' && event.automation === id) {
          read({
            checkKeys: event.state === 'complete' || event.state === 'error',
          });
        }
      });
      on.cleanup(() => {
        ended = true;
        unsubscribe?.();
      });
      return state;
    }),
  );
}

// An automation's runs, newest first, as the realm's `_automation-runs` route
// lists them to the realm's direct writers: what started each run, where the
// run is, how the run ended and why, and the trigger's later slots that
// joined a run while the run waited (the slots Boxel skipped). Any other
// viewer is told the viewer isn't a direct writer, and the card shows no runs.
// A `waiting` run's pass sent the run's AI requests as a batch, and the run
// waits for the run's next pass: the run hasn't ended.
type RunState =
  | 'pending'
  | 'running'
  | 'waiting'
  | 'complete'
  | 'error'
  | 'canceled';
// Whether a run hasn't ended: the run waits to start, runs, or waits on a
// batch of AI requests.
function runUnended(state: RunState | undefined): boolean {
  return state === 'pending' || state === 'running' || state === 'waiting';
}
interface JoinedSlot {
  trigger: string;
  slot: string;
  at: string;
}
interface ListedRun {
  id: string;
  startedBy: 'trigger' | 'preview' | 'run-now';
  trigger: string | null;
  slot: string | null;
  state: RunState;
  // The step the run is in, or the step an ended run got to: an error at
  // `admission` means Boxel never started the script.
  step: 'admission' | 'script' | 'commit' | null;
  errorReason: string | null;
  errorMessage: string | null;
  scriptLine: number | null;
  // The cap a `hit-a-cap` run reached, by the caps' own names.
  cap: string | null;
  canceledBy: string | null;
  canceledByAPerson: boolean;
  viewerCanceled: boolean;
  // Who the run acts as and charges, when the viewer may see who, and
  // whether that person is the viewer.
  actsAs: string | null;
  viewerIsActsAs: boolean;
  createdAt: string;
  startedAt: string | null;
  finishedAt: string | null;
  joined: JoinedSlot[];
  // The milestones the script planned and the run reached, in the shape the
  // status route gives the last run's.
  milestones: LastRun | null;
  // For a run still waiting for its first attempt, what the run waits for:
  // the automation's run ahead of it in the queue, or a Boxel worker.
  waitingFor:
    | {
        kind: 'run';
        runId: string;
        startedBy: ListedRun['startedBy'];
        trigger: string | null;
        slot: string | null;
        state: 'pending' | 'running';
      }
    | { kind: 'worker' }
    | null;
}
type RunsState = {
  // Whether the route answered that the viewer is a direct writer.
  visible: boolean;
  loading: boolean;
  runs: ListedRun[];
  // The page shown, counting from 1, how many pages the runs fill, and how
  // many runs there are in all.
  page: number;
  pages: number;
  total: number;
  failed: boolean;
  // A page the viewer asked for is still loading.
  paging: boolean;
  // When the shown page was read, which the rows' relative times count from.
  readAt: Date;
};

const RUNS_PATH = '_automation-runs';
// Where the realm serves each run as an AutomationRun card, read-only, for
// its direct writers: `<realm>_automation-runs/<run id>`.
function runCardURL(realm: string, runId: string): URL {
  return new URL(`${RUNS_PATH}/${encodeURIComponent(runId)}`, realm);
}
// The trigger label of a follow-up run: a run Boxel started to pick up a
// batch's results, with the batch's id as its slot.
const FOLLOW_UP_RUN_TRIGGER = 'batch';
// The runs one page holds.
const RUNS_PAGE = 20;

interface RunsPage {
  visible: boolean;
  runs: ListedRun[];
  page: number;
  pages: number;
  total: number;
}

async function readRunsPage(
  tools: Tools,
  url: string,
  page: number,
  // A run whose page to read in place of `page`.
  run?: string,
): Promise<RunsPage | undefined> {
  let result = await new AuthedFetchTool(tools).execute({
    url: `${url}&limit=${RUNS_PAGE}&${
      run ? `run=${encodeURIComponent(run)}` : `page=${page}`
    }`,
    acceptHeader: 'application/json',
  });
  if (!result.ok) {
    return undefined;
  }
  let meta = result.body?.meta;
  if (meta?.directWriter === false) {
    return { visible: false, runs: [], page: 1, pages: 1, total: 0 };
  }
  let data = (result.body?.data ?? []) as {
    id: string;
    attributes: Omit<ListedRun, 'id'>;
  }[];
  return {
    visible: true,
    runs: data.map(({ id, attributes }) => ({ id, ...attributes })),
    page: Number(meta?.page ?? page),
    pages: Number(meta?.pages ?? 1),
    total: Number(meta?.total ?? data.length),
  };
}

// The automation's runs, a page at a time, kept live: a `job` realm event
// naming the automation (a run is made, starts, reaches a milestone,
// commits or ends) and an `automation` event (a pause or remove cancels the
// automation's runs) read the page shown again.
function automationRuns(
  owner: object,
  args: () => {
    id: string | undefined;
    realm: string | undefined;
    realmId: string | undefined;
    tools: Tools | undefined;
    // A run whose page every read asks for, wherever newer runs push it:
    // what a run's own card reads.
    run?: string;
  },
) {
  let kept:
    | {
        url: string | undefined;
        state: RunsState;
        // The page the reads ask for: kept out of tracked state, since the
        // resource's first read runs while the resource sets up, and a
        // tracked read there would run the resource again on every answer.
        page: number;
        showPage: (page: number) => void;
      }
    | undefined;
  return use(
    owner,
    resource(({ on }) => {
      let { id, realm, realmId, tools, run: pinnedRun } = args();
      let path = id && realmId ? pathInRealm(id, realmId) : undefined;
      let url =
        realm && path !== undefined
          ? `${realm}${RUNS_PATH}?automation=${encodeURIComponent(
              realm + path,
            )}`
          : undefined;
      if (!kept || kept.url !== url) {
        kept = {
          url,
          state: new TrackedObject<RunsState>({
            visible: false,
            loading: true,
            runs: [],
            page: 1,
            pages: 1,
            total: 0,
            failed: false,
            paging: false,
            readAt: nowDate(),
          }),
          page: 1,
          showPage: () => undefined,
        };
      }
      let current = kept;
      let state = current.state;
      if (!url || !tools) {
        state.loading = false;
        return current;
      }
      let ended = false;
      let latest = 0;
      let read = async (page: number) => {
        let asked = ++latest;
        await Promise.resolve();
        if (ended || asked !== latest) {
          return;
        }
        try {
          let answer = await readRunsPage(tools, url, page, pinnedRun);
          if (ended || asked !== latest) {
            return;
          }
          if (answer) {
            current.page = answer.page;
            state.visible = answer.visible;
            state.runs = answer.runs;
            state.readAt = nowDate();
            state.page = answer.page;
            state.pages = answer.pages;
            state.total = answer.total;
            state.failed = false;
          } else {
            state.failed = state.visible;
          }
        } catch {
          if (!ended && asked === latest) {
            state.failed = state.visible;
          }
        } finally {
          if (!ended && asked === latest) {
            state.loading = false;
            state.paging = false;
          }
        }
      };
      current.showPage = (page: number) => {
        current.page = page;
        state.paging = true;
        read(page);
      };
      read(current.page);
      let unsubscribe = subscribeToRealm(realm!, (event) => {
        if (
          (event.eventName === 'job' || event.eventName === 'automation') &&
          event.automation === id
        ) {
          read(current.page);
        }
      });
      on.cleanup(() => {
        ended = true;
        unsubscribe?.();
      });
      return current;
    }),
  );
}

type RunTone = 'neutral' | 'info' | 'success' | 'warning' | 'danger';

// The credit-limit refusals, in a sentence that names the limit. The
// server's explanation under it says what counts toward the limit and what
// lets runs start again.
//
// A refusal recorded in the server's log-line wording ("The automation was
// charged …") explains neither, so it keeps the full sentence in
// `NOT_STARTED` with the message as a code-box detail.
const LOG_LINE_CAP_REFUSAL = 'The automation was charged ';
const CREDIT_LIMIT_REACHED: Record<string, string> = {
  'daily-credit-cap-reached':
    'Boxel didn’t start the run because the automation reached the daily credit limit.',
  'monthly-credit-cap-reached':
    'Boxel didn’t start the run because the automation reached the monthly credit limit.',
};

// The admission refusals that mean Boxel never started the run, in plain
// words: each says why, and who does what so the next run starts.
const NOT_STARTED: Record<string, string> = {
  'insufficient-credits':
    'Boxel didn’t start the run because the payer’s available credits were below the run’s minimum balance. Available credits are the payer’s balance less what the payer’s automation runs in flight, unsettled batched AI and uncharged file traffic hold. Boxel checks the payer’s available credits again each minute, and the automation runs again once they cover a run.',
  'daily-credit-cap-reached':
    'Boxel didn’t start the run because the automation reached the daily credit limit. Boxel starts runs again the next day, or once a realm administrator raises the limit and resumes the automation.',
  'monthly-credit-cap-reached':
    'Boxel didn’t start the run because the automation reached the monthly credit limit. Boxel starts runs again the next month, or once a realm administrator raises the limit and resumes the automation.',
  'pricing-unavailable':
    'Boxel didn’t start the run because Boxel couldn’t read the current prices. Boxel starts the next run once Boxel can read the prices again.',
  'not-a-direct-writer':
    'Boxel didn’t start the run because the person the run acts as is no longer a realm administrator. A realm administrator resumes the automation and becomes the payer.',
  'session-revoked':
    'Boxel didn’t start the run because the person the run acts as signed out of every session. That person signs in again, and a realm administrator resumes the automation.',
  'account-deactivated':
    'Boxel didn’t start the run because someone deactivated the account of the person the run acts as. A realm administrator resumes the automation and becomes the payer.',
  'account-unverifiable':
    'Boxel didn’t start the run because Boxel couldn’t check the account of the person the run acts as. Boxel checks again at the next run.',
  'payer-changed':
    'Boxel didn’t start the run because someone else became the payer after Boxel queued the run. The next run acts as the new payer.',
  'automation-paused':
    'Boxel didn’t start the run because a realm administrator paused the automation after Boxel queued the run. Boxel starts runs again once a realm administrator resumes the automation.',
  'not-switched-on':
    'Boxel didn’t start the run because nobody has the automation turned on. Boxel starts runs once a realm administrator turns the automation on.',
  'missing-script':
    'Boxel didn’t start the run because Boxel couldn’t read the script. Someone fixes the script link in the edit view.',
  'not-an-automation':
    'Boxel didn’t start the run because the card no longer reads as an automation. Someone fixes the automation’s settings in the edit view.',
  'binding-not-approved':
    'Boxel didn’t start the run because nobody approved an outside service the automation calls. The person the run acts as approves the service in the Key approvals section.',
  'binding-needs-reapproval':
    'Boxel didn’t start the run because an outside service the automation calls changed since someone approved the service. The person the run acts as approves the service again in the Key approvals section.',
  'share-suspended':
    'Boxel didn’t start the run because someone suspended the shared key an outside service uses. A realm administrator resumes the shared key, or replaces the shared key with another key.',
  'credential-rejected':
    'Boxel didn’t start the run because the outside service refused the key or connection the automation uses. The person the run acts as reconnects or replaces the key.',
  'waiting-for-key-approval':
    'Boxel didn’t start the run because the automation is waiting for key approval. Boxel starts runs again once someone approves the automation’s use of each key.',
  'key-approval-ended':
    'Boxel didn’t start the run because an approval of the automation’s use of a key ended, or someone changed the automation after the approval. Boxel starts runs again once someone approves the automation’s use of each key again.',
  'run-admission-failed':
    'Boxel didn’t start the run because Boxel couldn’t ask the workspace whether the run may start. Boxel asks again at the next run.',
  'run-admission-unavailable':
    'Boxel didn’t start the run because a published workspace doesn’t run automations.',
  'realm-not-administered':
    'Boxel didn’t start the run because the person the run acts as isn’t a realm administrator of every workspace the automation reads or writes. A realm administrator of each workspace the automation reads or writes can start the run, or someone who edits the automation can remove the workspace from the automation.',
  'read-realm-archived':
    'Boxel didn’t start the run because someone archived a workspace the automation reads or writes. A realm administrator of that workspace can restore the workspace, or someone who edits the automation can remove the workspace from the automation.',
  'read-realm-deleted':
    'Boxel didn’t start the run because someone deleted a workspace the automation reads or writes. Someone who edits the automation can remove the workspace from the automation.',
};

// Why Boxel stopped the automation, for a run a pause canceled when no
// person asked for the pause, or that the wait for key approval canceled.
const PAUSE_CANCELED: Record<string, string> = {
  'caps-raised':
    'Boxel canceled the run because someone raised a limit above what the payer agreed to pay for.',
  'batched-ai-enabled':
    'Boxel canceled the run because someone turned on batched AI after the payer agreed to the limits.',
  'webhook-changed':
    'Boxel canceled the run because a realm administrator pointed a trigger at a webhook the payer didn’t agree to.',
  'webhook-owner-lost-access':
    'Boxel canceled the run because the person who made a trigger’s incoming webhook is no longer a realm administrator.',
  'payer-lost-access':
    'Boxel canceled the run because the payer’s account can no longer pay for runs.',
  'realms-changed':
    'Boxel canceled the run because someone added a workspace to the automation, or set a workspace to Read and write, without the payer’s agreement.',
  'realm-access-lost':
    'Boxel canceled the run because the payer is no longer a realm administrator of a workspace the automation reads or writes.',
  'read-realm-archived':
    'Boxel canceled the run because someone archived a workspace the automation reads or writes.',
  'read-realm-deleted':
    'Boxel canceled the run because someone deleted a workspace the automation reads or writes.',
  'realm-archived':
    'Boxel canceled the run because someone archived this workspace.',
  'repeated-failures':
    'Boxel canceled the run because the automation’s runs kept failing.',
  'too-many-files':
    'Boxel canceled the run because the automation’s runs created too many files.',
  'invalid-declaration':
    'Boxel canceled the run because the automation’s settings have problems.',
  'waiting-for-key-approval':
    'Boxel canceled the run because the automation is waiting for key approval. Boxel starts runs again once someone approves the automation’s use of each key.',
};

// A run's per-run limit in words, by the cap's name in a capped run's `cap`.
const CAP_WORDS: Record<string, string> = {
  callApiCalls: 'outside calls',
  responseBytes: 'outside response size',
  resolveCalls: 'AI requests',
  aiCredits: 'AI spending',
  writes: 'saves',
  seconds: 'time',
};

interface RunReason {
  // A sentence on why the run ended as the run did.
  text: string;
  // The server's own detail, when the sentence doesn't already carry it.
  detail?: string;
  // The server's explanation in plain words, which reads as prose rather
  // than as a log line.
  explanation?: string;
  // The script line a script's error points at.
  line?: number;
}

function runReason(run: ListedRun): RunReason | undefined {
  if (run.state === 'canceled') {
    if (run.canceledByAPerson) {
      let who = run.viewerCanceled
        ? 'You'
        : (run.canceledBy ?? 'A person who shares no workspace with you');
      // A person's pause cancels the runs that hadn't ended, and records the
      // pause as the reason.
      return {
        text:
          run.errorReason === 'requested'
            ? `${who} paused the automation, which canceled the run.`
            : `${who} canceled the run.`,
      };
    }
    return {
      text:
        (run.errorReason && PAUSE_CANCELED[run.errorReason]) ??
        'Boxel canceled the run.',
    };
  }
  if (run.state !== 'error') {
    return undefined;
  }
  let reason = run.errorReason ?? '';
  let message = run.errorMessage ?? undefined;
  switch (reason) {
    case 'script-error':
      return run.step === 'admission'
        ? {
            text: 'Boxel didn’t start the run because the script is empty, too long, or doesn’t parse. Someone fixes the script in the edit view.',
            detail: message,
          }
        : {
            text:
              run.scriptLine !== null
                ? 'The script threw an error on line'
                : 'The script threw an error.',
            detail: message,
            line: run.scriptLine ?? undefined,
          };
    case 'call-failed':
      return {
        text: 'A call the script made failed, and the script didn’t catch the error.',
        detail: message,
      };
    // Boxel decided to save the run's cards and files in every workspace and
    // hasn't reached every workspace yet; the run completes once Boxel has.
    case 'commit-pending':
      return {
        text: 'Boxel is saving the run’s cards and files in every workspace, and the run completes once every workspace has the cards and files. The Writes tab names the workspaces Boxel is still saving.',
      };
    case 'timed-out':
      return {
        text: 'Boxel stopped the run when the run reached the time limit. A realm administrator raises the limit in the edit view and resumes the automation.',
      };
    case 'hit-a-cap': {
      let words = run.cap ? CAP_WORDS[run.cap] : undefined;
      return {
        text: `${
          words
            ? `Boxel stopped the run when the run reached the limit on ${words}.`
            : 'Boxel stopped the run when the run reached one of the run’s limits.'
        } A realm administrator raises the limit in the edit view and resumes the automation.`,
      };
    }
  }
  // A credit limit's refusal says, in the server's words, what the
  // automation spent, what holds credits against the limit, and what lets
  // runs start again, so the card's sentence only names the limit.
  let capReached = CREDIT_LIMIT_REACHED[reason];
  if (capReached && message && !message.startsWith(LOG_LINE_CAP_REFUSAL)) {
    return { text: capReached, explanation: message };
  }
  // A Preview or a Run now is charged to whoever started it, not the payer,
  // and nothing starts it again, so its refusal names that person and no
  // retry.
  if (reason === 'insufficient-credits' && run.startedBy !== 'trigger') {
    return {
      text: 'Boxel didn’t start the run because the available credits of the person who started it were below the run’s minimum balance. Available credits are a person’s balance less what their automation runs in flight, unsettled batched AI and uncharged file traffic hold.',
      detail: message,
    };
  }
  let notStarted = NOT_STARTED[reason];
  if (notStarted) {
    return { text: notStarted, detail: message };
  }
  if (run.step === 'admission') {
    return {
      text: 'Boxel didn’t start the run because Boxel couldn’t use an outside service the automation calls. Someone fixes the service in the automation’s settings.',
      detail: message,
    };
  }
  return {
    text: 'Boxel couldn’t finish the run.',
    detail: message ?? (reason || undefined),
  };
}

function runLook(run: ListedRun): { label: string; tone: RunTone } {
  switch (run.state) {
    case 'pending':
      return continuesAfterBatchedAI(run)
        ? { label: 'Resuming', tone: 'info' }
        : { label: 'Waiting', tone: 'neutral' };
    case 'running':
      return { label: 'Running', tone: 'info' };
    case 'waiting':
      return { label: 'Waiting for batched AI', tone: 'neutral' };
    case 'complete':
      return { label: 'Complete', tone: 'success' };
    case 'canceled':
      return { label: 'Canceled', tone: 'warning' };
    case 'error':
      if (run.errorReason === 'commit-pending') {
        return { label: 'Saving', tone: 'info' };
      }
      return run.step === 'admission'
        ? { label: 'Didn’t start', tone: 'warning' }
        : { label: 'Failed', tone: 'danger' };
  }
}

// How far a run got through the script's milestones, in a line: the
// milestone a running run is in with the last task the script reported in
// it, the one a run waits for batched AI in or continues in after batched
// AI, how many a run past its script reached while Boxel saves the script's
// changes, the one a failed run failed in, or how many a run that ended
// reached. Undefined when the script reported none.
function runProgress(run: ListedRun): string | undefined {
  let m = run.milestones;
  if (!m || (m.milestones.length === 0 && m.plan.length === 0)) {
    return undefined;
  }
  let reached = m.milestones.length;
  let total = reached + m.ahead.length;
  let last = m.milestones.at(-1);
  if (run.state === 'waiting') {
    return last
      ? `Waiting for batched AI in milestone ${tally(reached)} of ${tally(total)}: ${last.name}`
      : 'Waiting for batched AI';
  }
  if (continuesAfterBatchedAI(run)) {
    return last
      ? `Resuming in milestone ${tally(reached)} of ${tally(total)}: ${last.name}`
      : 'Resuming';
  }
  // The run's step says it reached its commit even when the milestones
  // don't, so this line agrees with the run's timeline.
  let pastScript = run.step === 'commit' || Boolean(m.commitStarted);
  if (run.state === 'running' && pastScript) {
    let reachedPart =
      reached === 0
        ? 'The run reached no milestone'
        : `The run reached ${tally(reached)} of ${tally(total)} ${milestoneWord(total)}`;
    return `${reachedPart}; Boxel is saving the script’s changes.`;
  }
  if (run.state === 'running') {
    let task = last?.tasks?.at(-1)?.text;
    return m.current
      ? `Milestone ${tally(reached)} of ${tally(total)}: ${m.current}${task ? ` — ${task}` : ''}`
      : `The run has reached no milestone yet; the script plans ${tally(total)}.`;
  }
  if (run.state === 'error' && m.failedIn && !pastScript) {
    return `Failed in milestone ${tally(reached)} of ${tally(total)}: ${m.failedIn}`;
  }
  if (run.state === 'canceled' && last) {
    return `Stopped in milestone ${tally(reached)} of ${tally(total)}: ${last.name}`;
  }
  return reached === 0
    ? 'The run reached no milestone.'
    : `Reached ${tally(reached)} of ${tally(total)} ${
        total === 1 ? 'milestone' : 'milestones'
      }`;
}

// A time in a row's accessible name, as the row shows the time: "Nov 20,
// 10:00 AM EST" in the viewer's own zone, named. One formatter serves every
// row, since each formatter holds native memory the engine never frees.
const ROW_TIME = new Intl.DateTimeFormat('en-US', {
  month: 'short',
  day: 'numeric',
  hour: 'numeric',
  minute: '2-digit',
  timeZoneName: 'short',
});
function rowTime(iso: string): string {
  let date = new Date(iso);
  return Number.isNaN(date.getTime()) ? iso : ROW_TIME.format(date);
}

// One row of the run list: a run, or a later slot that joined a run.
// `skipped` is the joined slot on a skipped slot's row, absent on a run's.
interface RunRow {
  key: string;
  run: ListedRun;
  skipped?: JoinedSlot;
}

function runRows(runs: ListedRun[]): RunRow[] {
  let rows: RunRow[] = [];
  for (let run of runs) {
    // A slot joins a run after the run was made, so the slots come first,
    // newest first, like the runs.
    for (let slot of [...run.joined].reverse()) {
      rows.push({ key: `${run.id}:${slot.slot}`, run, skipped: slot });
    }
    rows.push({ key: run.id, run });
  }
  return rows;
}

// When a scheduled slot fires, as an ISO time; undefined for a webhook
// delivery's id.
function slotTime(slot: string | null): string | undefined {
  return slot && !Number.isNaN(Date.parse(slot)) ? slot : undefined;
}

type Tone = 'neutral' | 'success' | 'warning' | 'info';
interface StateLook {
  label: string;
  tone: Tone;
}

function stateLook(status: ServerStatus | undefined): StateLook | undefined {
  if (!status) {
    return undefined;
  }
  if (!status.switchedOn) {
    return { label: 'Off', tone: 'neutral' };
  }
  switch (status.state) {
    case 'active':
      return { label: 'On', tone: 'success' };
    case 'paused':
      return { label: 'Paused', tone: 'warning' };
    case 'waiting-for-credits':
      return { label: 'Waiting for credits', tone: 'warning' };
    case 'waiting-for-key-approval':
      return { label: 'Waiting for key approval', tone: 'warning' };
    case 'done':
      return { label: 'Done', tone: 'info' };
  }
}

// The ways a realm administrator can fix what paused the automation, when
// there is a choice, with the sentence that introduces them. The isolated
// view shows these in place of the state sentence, which stands alone in the
// views that have no room for a list.
function stateSteps(
  status: ServerStatus,
): { lead: string; steps: string[] } | undefined {
  if (
    status.switchedOn &&
    status.state === 'paused' &&
    status.pauseReason === 'webhook-owner-lost-access'
  ) {
    return {
      lead: 'The person who made a trigger’s incoming webhook is no longer a realm administrator, so Boxel paused the automation. Boxel runs nothing until a realm administrator does one of these two things and then resumes the automation:',
      steps: [
        'Edit the automation, and in the trigger’s Webhook field pick one of this workspace’s webhooks, or',
        'Make the person who made the webhook a realm administrator again.',
      ],
    };
  }
  return undefined;
}

// What the state means for the next run, as a sentence.
function stateSentence(status: ServerStatus): string {
  if (!status.switchedOn) {
    return 'The automation is off, so Boxel runs nothing. A realm administrator can turn the automation on, and that person then pays for every run.';
  }
  switch (status.state) {
    case 'active':
      return 'Boxel runs this automation each time a trigger fires and charges the payer for every run.';
    case 'waiting-for-credits':
      return 'A run didn’t start because the payer’s available credits were below one run’s minimum balance. Available credits are the payer’s balance less what the payer’s automation runs in flight, unsettled batched AI and uncharged file traffic hold. Boxel checks them again each minute, and the automation runs again once they cover a run.';
    case 'waiting-for-key-approval':
      return 'Boxel has paused every run until someone approves the automation’s use of each key.';
    case 'done':
      return 'The automation has no runs left on any trigger, so Boxel runs nothing more. Boxel runs the automation again when a realm administrator adds a trigger.';
    case 'paused':
      switch (status.pauseReason) {
        case 'realm-archived':
          return 'Someone archived this workspace, so Boxel paused the automation. Boxel runs nothing until a realm administrator restores the workspace and resumes the automation.';
        case 'payer-lost-access':
          return 'The payer’s account can no longer pay for runs, so Boxel paused the automation. Boxel runs nothing until a realm administrator resumes the automation and becomes the new payer.';
        case 'caps-raised':
          return 'Someone raised a limit above what the payer agreed to pay for, so Boxel paused the automation. Boxel runs nothing until a realm administrator resumes the automation and agrees to the new limits.';
        case 'batched-ai-enabled':
          return 'Someone turned on batched AI after the payer agreed to the limits, so Boxel paused the automation. Boxel runs nothing until a realm administrator resumes the automation and agrees to batched AI.';
        case 'webhook-changed':
          return 'A realm administrator pointed a trigger at an incoming webhook the payer didn’t agree to, so Boxel paused the automation. Boxel runs nothing until a realm administrator resumes the automation and agrees to the new webhook.';
        case 'webhook-owner-lost-access':
          return 'The person who made a trigger’s incoming webhook is no longer a realm administrator, so Boxel paused the automation. Boxel runs nothing until a realm administrator fixes the trigger’s webhook and resumes the automation.';
        case 'realms-changed':
          return 'Someone added a workspace to the automation, or set a workspace to Read and write, without the payer’s agreement, so Boxel paused the automation. Boxel runs nothing until a realm administrator resumes the automation and agrees to the workspaces the automation reads or writes.';
        case 'realm-access-lost': {
          let named = pausedWorkspaces(status);
          return `The payer is no longer a realm administrator of ${named}, so Boxel paused the automation. A realm administrator of ${named} can make the payer a realm administrator again, or someone who edits the automation can remove ${named} from the automation. Then someone who administers this workspace and each workspace the automation reads or writes can resume the automation.`;
        }
        case 'read-realm-archived': {
          let named = pausedWorkspaces(status);
          return `Someone archived ${named}, which the automation reads or writes, so Boxel paused the automation. A realm administrator of ${named} can restore ${named}, or someone who edits the automation can remove ${named} from the automation. Then someone who administers this workspace and each workspace the automation reads or writes can resume the automation.`;
        }
        case 'read-realm-deleted': {
          let named = pausedWorkspaces(status);
          return `Someone deleted ${named}, which the automation reads or writes, so Boxel paused the automation. Someone who edits the automation can remove ${named} from the automation. Then someone who administers this workspace and each workspace the automation reads or writes can resume the automation.`;
        }
        case 'repeated-failures':
          return repeatedFailuresSentence(status);
        case 'too-many-files':
          return 'Boxel paused the automation because the automation’s runs created too many files. An automation can keep up to 10,000 files in one folder, and 25,000 files in all. A realm administrator can resume the automation after deleting enough of the files the automation created to bring the automation under both limits. Changing the automation so that the automation creates fewer files keeps the automation from pausing again.';
        case 'invalid-declaration':
          return 'Boxel paused the automation because the automation’s settings have problems. Boxel will resume the automation once a realm administrator fixes each problem below.';
        default:
          return 'A realm administrator paused the automation, so Boxel runs nothing until a realm administrator resumes the automation.';
      }
  }
}

// Names in a sentence: “A”, “A and B”, “A, B and C”.
function listed(names: string[]): string {
  return names.length <= 1
    ? (names[0] ?? '')
    : `${names.slice(0, -1).join(', ')} and ${names[names.length - 1]}`;
}

// The workspaces the automation reads or writes that a pause names, as the
// pause recorded them, in a sentence: “A”, “A and B”, “A, B and C”.
function pausedWorkspaces(
  status: Extract<ServerStatus, { switchedOn: true }>,
): string {
  let realms = [
    ...new Set(
      (status.pauseProblems ?? []).flatMap(({ realm }) =>
        realm ? [realm] : [],
      ),
    ),
  ];
  if (realms.length === 0) {
    return 'a workspace the automation reads or writes';
  }
  return listed(realms);
}

// Why the automation paused itself after its runs kept failing. The last
// run's error shows on its own, under _Last error_ (see `statusItems`).
function repeatedFailuresSentence(
  status: Extract<ServerStatus, { switchedOn: true }>,
): string {
  let count = status.failuresInARow;
  let runs =
    count === 1
      ? 'a run'
      : `${count && count > 1 ? tally(count) : 'several'} runs in a row`;
  return `Boxel paused the automation after ${runs} failed. Boxel runs nothing until a realm administrator fixes what the runs fail on and resumes the automation.`;
}

// Each problem the server found, with where on the card the problem is: a
// trigger by its label, or the section of the card.
interface PauseProblemRow {
  place: string;
  message: string;
}

const PROBLEM_SECTIONS: Record<string, string> = {
  script: 'Script',
  operations: 'Outside services',
  caps: 'Limits',
  params: 'Params',
  realms: 'Other workspaces',
  batchedAI: 'Batched AI',
  batchDeadlineMinutes: 'Batched AI',
};

function pauseProblemRows(
  status: ServerStatus | undefined,
  triggerLabels: (string | null | undefined)[],
): PauseProblemRow[] {
  if (
    !status?.switchedOn ||
    status.state !== 'paused' ||
    status.pauseReason !== 'invalid-declaration'
  ) {
    return [];
  }
  return (status.pauseProblems ?? []).map(({ path, message }) => {
    let [section, index] = path.split('.');
    let place = PROBLEM_SECTIONS[section] ?? 'Automation';
    if (section === 'triggers' && index !== undefined) {
      let label = triggerLabels[Number(index)]?.trim();
      place = label ? `Trigger “${label}”` : `Trigger ${Number(index) + 1}`;
    }
    return { place, message };
  });
}

function payerText(status: ServerStatus): string {
  if (!status.switchedOn) {
    return 'Nobody yet';
  }
  if (status.viewerIsPayer) {
    return 'You';
  }
  return status.payer ?? 'A person who shares no workspace with you';
}

function lastRunText(status: ServerStatus): string | undefined {
  if (!status.switchedOn || !status.lastResult) {
    return undefined;
  }
  return status.lastResult === 'complete'
    ? 'Completed'
    : status.lastResult === 'error'
      ? 'Failed'
      : 'Stopped';
}

function tally(n: number): string {
  return n.toLocaleString('en-US');
}

// "26", "At least 10,000", "None", or undefined for a trigger with no bound.
function runsLeftText(trigger: TriggerStatus): string | undefined {
  if (trigger.runsLeft === undefined) {
    return undefined;
  }
  if (trigger.runsLeft === 0) {
    return 'None';
  }
  let left = tally(trigger.runsLeft);
  return trigger.runsLeftAtLeast ? `At least ${left}` : left;
}

interface StatusItem {
  label: string;
  value?: string;
  date?: string;
  // The zone a `date` reads in; the viewer's own when absent.
  timeZone?: string;
  // How the viewer's own clock reads a `date` shown in another zone.
  aside?: string;
  look?: StateLook;
}

// The automation's times read in the zone of its triggers: the next run in
// the zone of the trigger that fires the run, the last run in the zone the
// triggers share.
function statusItems(
  status: ServerStatus,
  triggers: AutomationTrigger[] | undefined,
): StatusItem[] {
  let items: StatusItem[] = [
    { label: 'State', look: stateLook(status) },
    { label: 'Payer', value: payerText(status) },
  ];
  if (status.switchedOn) {
    items.push(
      status.state === 'paused'
        ? { label: 'Next run', value: 'None while paused' }
        : status.state === 'waiting-for-key-approval'
          ? { label: 'Next run', value: 'None while waiting for key approval' }
          : status.nextRun
            ? zonedItem(
                'Next run',
                status.nextRun,
                nextRunZone(triggers, status),
              )
            : { label: 'Next run', value: 'None' },
    );
    let last = lastRunText(status);
    items.push(
      last && status.lastFinishedAt
        ? zonedItem(
            `Last run: ${last}`,
            status.lastFinishedAt,
            automationZone(triggers),
          )
        : { label: 'Last run', value: 'No runs yet' },
    );
    let error = status.lastFailure?.message || status.lastFailure?.reason;
    if (error && status.failuresInARow) {
      items.push({ label: 'Last error', value: error });
    }
  }
  return items;
}

function zonedItem(label: string, date: string, timeZone: string): StatusItem {
  let aside = viewerReading(date, timeZone);
  return { label, date, timeZone, ...(aside ? { aside } : {}) };
}

// The milestones a script declares with `realm.progress.plan([...])`: the
// names of the first such call whose array holds only string literals.
// Undefined when the script declares none that way, such as a plan built at
// run time; then the milestones show once a run reports them.
const PLAN_CALL = /realm\s*\.\s*progress\s*\.\s*plan\s*\(\s*\[([^\]]*)\]\s*\)/;
const STRING_LITERAL =
  /'((?:[^'\\\n]|\\.)*)'|"((?:[^"\\\n]|\\.)*)"|`((?:[^`\\$]|\\.)*)`/g;

function declaredMilestones(script: string): string[] | undefined {
  let call = PLAN_CALL.exec(script);
  if (!call) {
    return undefined;
  }
  let body = call[1];
  let names: string[] = [];
  for (let match of body.matchAll(STRING_LITERAL)) {
    let raw = match[1] ?? match[2] ?? match[3] ?? '';
    names.push(raw.replace(/\\(.)/g, '$1').trim());
  }
  let rest = body.replace(STRING_LITERAL, '').replace(/[\s,]/g, '');
  if (rest !== '' || names.length === 0 || names.some((name) => !name)) {
    return undefined;
  }
  return names;
}

// "under a second", "4 s", "2 min 5 s", "1 h 3 min".
function durationText(ms: number): string {
  let seconds = Math.round(ms / 1000);
  if (seconds < 1) {
    return 'under a second';
  }
  if (seconds < 60) {
    return `${seconds} s`;
  }
  let minutes = Math.floor(seconds / 60);
  if (minutes < 60) {
    let rest = seconds % 60;
    return rest ? `${minutes} min ${rest} s` : `${minutes} min`;
  }
  let hours = Math.floor(minutes / 60);
  let rest = minutes % 60;
  return rest ? `${hours} h ${rest} min` : `${hours} h`;
}

// Whether the run is in a milestone whose time still counts: the run is
// running its script, waiting on a batch, or resuming after one, inside a
// milestone that hasn't ended.
function inOpenMilestone(run: LastRun | null | undefined): boolean {
  return Boolean(
    run && inScript(run) && run.milestones.at(-1)?.endedAt === null,
  );
}

// Whether the run's script is still going: the run is running and hasn't
// reached its commit, or is between passes. A run in progress that is
// pending has waited on a batch, and its next pass is queued for a Boxel
// worker.
function inScript(run: LastRun): boolean {
  return (
    (run.state === 'running' && !run.commitStarted) || betweenPasses(run.state)
  );
}

// Whether a run in progress is between passes on batched AI: waiting for the
// batched AI, or resuming with the run's next pass queued.
function betweenPasses(state: RunState): boolean {
  return state === 'waiting' || state === 'pending';
}

// How often a view showing a running milestone reads the clock again, so the
// milestone's time counts up a second at a time.
const LIVE_CLOCK_MS = 1000;

// The clock a view counts a running milestone's time on: one per view,
// shared by all of the view's rows. It reads `now()` once a second while
// `active` holds and the element `watch` marks is on screen, and keeps no
// timer otherwise, so a view with nothing running, or out of sight, doesn't
// redraw.
function liveClock(owner: object, active: () => boolean) {
  let state = new TrackedObject({ now: now(), onScreen: true });
  let ticking = use(
    owner,
    resource(({ on }) => {
      if (!active() || !state.onScreen) {
        return state;
      }
      // The tick also stops itself once the clock has nothing to count: a
      // view that stops reading the clock then doesn't run the resource
      // again, which is what would otherwise clear the timer.
      let timer = setInterval(() => {
        if (!active()) {
          clearInterval(timer);
          return;
        }
        state.now = now();
      }, LIVE_CLOCK_MS);
      on.cleanup(() => clearInterval(timer));
      return state;
    }),
  );
  return {
    // How long ago an answer read at `readAt` was read, as of this clock.
    since(readAt: number) {
      return Math.max(0, ticking.current.now - readAt);
    },
    // Marks the element whose being on screen keeps the clock going. Where
    // there is no IntersectionObserver, such as a prerender, the element
    // counts as on screen.
    watch: modifier((element: Element) => {
      if (typeof IntersectionObserver === 'undefined') {
        return;
      }
      let observer = new IntersectionObserver((entries) => {
        let entry = entries.at(-1);
        if (entry) {
          state.onScreen = entry.isIntersecting;
        }
      });
      observer.observe(element);
      return () => {
        observer.disconnect();
      };
    }),
  };
}

// Where a run stands at one milestone: reached and done, running now, where
// the run ended with an error, where Boxel stopped the run, or not reached.
type MilestoneState =
  | 'reached'
  | 'running'
  | 'failed'
  | 'stopped'
  | 'not-started';

interface MilestoneRow {
  id: string;
  // Tells one run's milestone from another's at the same place, so a list of
  // tasks opened on one run stays closed on the next.
  key: string;
  name: string;
  state: MilestoneState;
  badge: string;
  tone: 'neutral' | 'info' | 'success' | 'warning' | 'danger';
  detail?: string;
  // The notable tasks the script reported inside the milestone, in order.
  tasks: string[];
  // The batch of AI requests the run's pass sent inside the milestone.
  batch?: RunBatch;
  // Whether the run no longer waits on the batch: the run's next pass is
  // queued, though the batch stays open until that pass reads the results.
  batchWaitOver?: boolean;
}

// How long the milestone of each name took on an earlier run: the first
// time that run reached the milestone, as a run's plan names each milestone
// once.
function milestoneTimes(run: LastRun | undefined): Map<string, number> {
  let times = new Map<string, number>();
  for (let milestone of run?.milestones ?? []) {
    if (!times.has(milestone.name)) {
      times.set(milestone.name, milestone.ms);
    }
  }
  return times;
}

// One row per milestone the run reached, in the order reached, then one per
// milestone of the plan the run hasn't reached. With `previous`, the run
// before this one, each row also says how long the milestone took on that
// run, so a running run's current milestone and the ones ahead read against
// the last run's pace. `sinceRead` is how long ago the run was read: the
// server gives the time of the milestone the run is in as of that read, so
// the time shown counts on from there.
function runMilestoneRows(
  run: LastRun,
  previous?: LastRun,
  sinceRead = 0,
): MilestoneRow[] {
  let lastIndex = run.milestones.length - 1;
  let before = milestoneTimes(previous);
  let lastRunPart = (name: string) => {
    let ms = before.get(name);
    return ms === undefined ? undefined : `Last run took ${durationText(ms)}`;
  };
  let rows: MilestoneRow[] = run.milestones.map((milestone, index) => {
    let last = index === lastIndex;
    // A run waiting on a batch is still in its last milestone. A run
    // committing is past its script, so its last milestone is done.
    let state: MilestoneState =
      last && inScript(run)
        ? 'running'
        : last && run.failedIn !== null
          ? 'failed'
          : last && run.state === 'canceled'
            ? 'stopped'
            : 'reached';
    let time = durationText(
      state === 'running' && milestone.endedAt === null
        ? milestone.ms + sinceRead
        : milestone.ms,
    );
    let parts = [
      // The run's time between passes counts toward its last milestone too.
      state === 'running' && betweenPasses(run.state)
        ? `In this milestone for ${time}`
        : state === 'running'
          ? `Running for ${time}`
          : state === 'reached'
            ? `Took ${time}`
            : `Ran for ${time}`,
      lastRunPart(milestone.name),
      !milestone.planned && run.plan.length > 0 ? 'Not in the plan' : undefined,
    ].filter((part): part is string => Boolean(part));
    // The milestone a run waits for batched AI in reads as waiting, the way
    // the run's timeline marks the milestone the run's batch belongs to, and
    // the milestone the run continues in once its next pass is queued reads
    // as resuming.
    let look =
      state === 'running' && run.state === 'waiting'
        ? BATCH_OUTCOME_LOOKS.waiting
        : state === 'running' && run.state === 'pending'
          ? CONTINUING_LOOK
          : MILESTONE_LOOKS[state];
    return {
      id: `${index}`,
      key: `${run.runId}:${index}`,
      name: milestone.name,
      state,
      badge: look.badge,
      tone: look.tone,
      detail: parts.join(' · '),
      tasks: (milestone.tasks ?? []).map(({ text }) => text),
    };
  });
  return [
    ...rows,
    ...run.ahead.map((name, index) => ({
      id: `ahead-${index}`,
      key: `${run.runId}:ahead-${index}`,
      name,
      state: 'not-started' as const,
      badge: 'Not started',
      tone: 'neutral' as const,
      detail: lastRunPart(name),
      tasks: [],
    })),
  ];
}

// The milestones a script declares, before a run has reached any of them.
function declaredMilestoneRows(names: string[]): MilestoneRow[] {
  return names.map((name, index) => ({
    id: `${index}`,
    key: `declared-${index}`,
    name,
    state: 'not-started',
    badge: 'Not started',
    tone: 'neutral',
    tasks: [],
  }));
}

const MILESTONE_LOOKS: Record<
  MilestoneState,
  { badge: string; tone: MilestoneRow['tone'] }
> = {
  reached: { badge: 'Done', tone: 'success' },
  running: { badge: 'Running', tone: 'info' },
  failed: { badge: 'Failed here', tone: 'danger' },
  stopped: { badge: 'Stopped here', tone: 'neutral' },
  'not-started': { badge: 'Not started', tone: 'neutral' },
};

// The milestone a run continues in after batched AI, with the run's next
// pass queued for a Boxel worker.
const CONTINUING_LOOK: { badge: string; tone: MilestoneRow['tone'] } = {
  badge: 'Resuming',
  tone: 'info',
};

function runLead(run: LastRun): string {
  let lead: string;
  if (run.state === 'running') {
    lead = run.commitStarted
      ? 'The milestones the script reported on the run in progress. The script has ended, and Boxel is saving the script’s changes.'
      : 'The milestones the script has reported on the run in progress.';
  } else if (run.state === 'waiting') {
    lead =
      'The milestones the script has reported on the run in progress. The run is waiting for batched AI.';
  } else if (run.state === 'pending') {
    lead =
      'The milestones the script has reported on the run in progress. The run picks up where it left off once a Boxel worker is free.';
  } else {
    let ended =
      run.state === 'complete'
        ? 'completed'
        : run.state === 'error'
          ? 'ended with an error'
          : 'Boxel stopped';
    lead = `The milestones the script reported on the last run, which ${ended}.`;
  }
  if (run.dropped > 0) {
    lead += ` The script marked ${tally(run.dropped)} more ${
      run.dropped === 1 ? 'milestone' : 'milestones'
    } past the ${tally(MAX_RUN_MILESTONES)} a run records, so the last milestone shown also holds the time of the unrecorded milestones.`;
  }
  let tasksDropped = run.tasksDropped ?? 0;
  if (tasksDropped > 0) {
    lead += ` Boxel didn’t record ${tally(tasksDropped)} more ${
      tasksDropped === 1 ? 'task' : 'tasks'
    } the script reported: a run records at most ${tally(MAX_RUN_TASKS)} tasks, and none inside a milestone Boxel didn’t record.`;
  }
  return lead;
}

// OpenRouter's status for a batch, in a person's words.
const BATCH_STATES: Record<string, string> = {
  validating: 'Checking the requests',
  in_progress: 'In progress',
  finalizing: 'Finishing',
  completed: 'Completed',
  failed: 'Failed',
  expired: 'Expired',
  cancelled: 'Canceled',
};

function batchStateText(state: string): string {
  return BATCH_STATES[state] ?? state.replace(/_/g, ' ');
}

// What Boxel charged for a batch: pending, or the credits.
function batchCostText(cost: BatchCharge | undefined): string {
  if (!cost || cost.kind === 'pending') {
    return 'Pending';
  }
  return creditsPhrase(cost.credits);
}

// How a batch reads on the milestone the run's pass sent the batch in:
// waiting for the batched AI requests, completed, deadline reached or ended
// by the AI provider with the requests sent at the normal price, or the run
// ending before any pass read the batch.
const BATCH_OUTCOME_LOOKS: Record<
  RunBatch['outcome'],
  { badge: string; tone: MilestoneRow['tone'] }
> = {
  waiting: { badge: 'Waiting for batched AI', tone: 'info' },
  completed: { badge: 'Batched AI completed', tone: 'success' },
  'deadline-reached': { badge: 'Deadline reached', tone: 'warning' },
  'provider-ended': { badge: 'Batched AI failed', tone: 'warning' },
  'run-ended': { badge: 'Run ended first', tone: 'neutral' },
};

// A batch's look, naming how the AI provider ended a batch that ended
// without results.
function batchLook(batch: RunBatch): {
  badge: string;
  tone: MilestoneRow['tone'];
} {
  let look = BATCH_OUTCOME_LOOKS[batch.outcome];
  if (batch.outcome === 'provider-ended') {
    return {
      ...look,
      badge: `Batched AI ${batchStateText(batch.state).toLowerCase()}`,
    };
  }
  return look;
}

// The run's timeline rows with each batch of AI requests the run's passes
// sent on the milestone the batch names: the milestone reads as waiting for
// batched AI until a pass reads the batch, then as how the batch ended. While
// the run's next pass is queued (`resuming`), the milestone of a batch no
// pass has read yet reads as resuming, the way Run milestones reads the
// run. A batch whose milestone isn't on the timeline gets a row of its own
// before the commit.
function rowsWithBatches(
  rows: MilestoneRow[],
  report: RunReport | undefined,
  resuming = false,
): MilestoneRow[] {
  let result = [...rows];
  for (let batch of report?.batches ?? []) {
    let index = -1;
    if (batch.milestone !== null) {
      result.forEach((row, at) => {
        if (
          row.name === batch.milestone &&
          !row.batch &&
          row.state !== 'not-started'
        ) {
          index = at;
        }
      });
      if (index < 0) {
        index = result.findIndex(
          (row) => row.name === batch.milestone && !row.batch,
        );
      }
    }
    let waitOver = resuming && batch.outcome === 'waiting';
    let look = waitOver ? CONTINUING_LOOK : batchLook(batch);
    if (index < 0) {
      let commit = result.findIndex((row) => row.id === 'commit');
      let row: MilestoneRow = {
        id: `batch-${batch.batchId}`,
        key: `batch-${batch.batchId}`,
        name: batch.milestone ?? 'Batched AI',
        state: batch.outcome === 'waiting' ? 'running' : 'reached',
        badge: look.badge,
        tone: look.tone,
        tasks: [],
        batch,
        batchWaitOver: waitOver,
      };
      result.splice(commit < 0 ? result.length : commit, 0, row);
      continue;
    }
    let row = result[index];
    // The milestone reads as the batch does, unless the run failed or
    // stopped in the milestone, or the run is in the milestone with the
    // batch answered.
    result[index] =
      row.state === 'reached' ||
      (row.state === 'running' && batch.outcome === 'waiting')
        ? {
            ...row,
            state: batch.outcome === 'waiting' ? 'running' : 'reached',
            badge: look.badge,
            tone: look.tone,
            batch,
            batchWaitOver: waitOver,
          }
        : { ...row, batch, batchWaitOver: waitOver };
  }
  return result;
}

// A batch of AI requests on the milestone the batch belongs to: how many
// requests the batch holds, when the run's pass sent the batch, the deadline
// and the time left, OpenRouter's status for the batch, and what Boxel
// charged for the batch.
class BatchFacts extends GlimmerComponent<{
  Args: {
    batch: RunBatch;
    // Whether the run no longer waits on the batch, with the run's next pass
    // queued: there's no time left to show.
    waitOver?: boolean;
    // The instant the time left counts from: when the run was read, moved
    // on by the view's clock while the batch waits, so the time left counts
    // down a minute at a time.
    now?: Date;
  };
}> {
  get facts(): { key: string; value: string; kind?: string }[] {
    let { batch } = this.args;
    return [
      {
        key: 'Requests',
        value: tally(batch.requestCount),
      },
      { key: 'Submitted', value: runClock(batch.submittedAt) },
      { key: 'Deadline', value: runClock(batch.deadline) },
      ...(batch.outcome === 'waiting' && !this.args.waitOver && this.due
        ? [{ key: 'Time left', value: '', kind: 'left' }]
        : []),
      { key: 'AI provider status', value: batchStateText(batch.state) },
      { key: 'Cost', value: batchCostText(batch.cost), kind: 'cost' },
    ];
  }
  get now() {
    return this.args.now ?? nowDate();
  }
  // Whether the batch's deadline is still ahead. A waiting batch can stay
  // waiting past its deadline until the run reads it (a hold, a retry, or
  // the next tick), and then there's no time left to show.
  get due() {
    return Date.parse(this.args.batch.deadline) > this.now.getTime();
  }
  get pending() {
    return this.args.batch.cost.kind === 'pending';
  }
  get sentence(): string {
    let { batch } = this.args;
    switch (batch.outcome) {
      case 'waiting':
        if (this.args.waitOver) {
          return 'The run no longer waits on the batch, and picks up where it left off once a Boxel worker is free.';
        }
        switch (batch.hold) {
          case 'paused':
            return 'Boxel holds the run while the automation is paused. The run goes on once a realm administrator resumes the automation.';
          case 'waiting-for-key-approval':
            return 'Boxel holds the run while the automation waits for key approval. The run goes on once each key owner approves the automation.';
          case 'retrying':
            return 'Boxel couldn’t read the batch’s results yet, so Boxel tries again in a few minutes.';
        }
        return this.due
          ? 'The run continues as soon as the AI provider returns the results, or at the deadline, whichever comes first.'
          : 'The deadline has passed, so the run continues shortly.';
      case 'completed':
        return 'The AI provider returned the batch’s results, and the run used the results.';
      case 'deadline-reached':
        return 'The AI provider hadn’t returned the batch’s results by the deadline, so the run sent the requests again at the normal price.';
      case 'provider-ended':
        return 'The AI provider ended the batch without results, so the run sent the requests again at the normal price.';
      case 'run-ended':
        return 'The run ended before reading the batch’s results.';
    }
  }
  get costSentence(): string | undefined {
    let { cost } = this.args.batch;
    if (cost.kind === 'pending') {
      return 'Boxel charges for the batch once the AI provider reports what the batch cost.';
    }
    return cost.estimated
      ? 'The AI provider reported no cost for the batch, so Boxel charged the batch’s estimate.'
      : undefined;
  }
  <template>
    <div
      class='batch'
      data-test-automation-run-batch={{@batch.batchId}}
      data-test-automation-run-batch-outcome={{@batch.outcome}}
    >
      <KeyValue @items={{this.facts}} @layout='inline'>
        <:value as |item|>
          {{#if (eq item.kind 'cost')}}
            {{#if this.pending}}
              <Chip
                @label='Pending'
                @tone='neutral'
                data-test-automation-run-batch-cost='pending'
              />
            {{else}}
              <span
                data-test-automation-run-batch-cost='settled'
              >{{item.value}}</span>
            {{/if}}
          {{else if (eq item.kind 'left')}}
            <RelativeTime
              @date={{@batch.deadline}}
              @now={{this.now}}
              data-test-automation-run-batch-left
            />
          {{else}}
            {{item.value}}
          {{/if}}
        </:value>
      </KeyValue>
      <p class='batch__text' data-test-automation-run-batch-sentence>
        {{this.sentence}}
        {{#if this.costSentence}}
          {{this.costSentence}}
        {{/if}}
      </p>
    </div>
    <style scoped>
      .batch {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-4xs);
        margin-block-start: var(--boxel-sp-4xs);
      }
      .batch__text {
        color: var(--muted-foreground);
      }
    </style>
  </template>
}

// The most tasks a milestone lists before a button shows the rest: the
// latest ones, since the latest says what the run did last.
const SHOWN_TASKS = 5;

// The milestones as a timeline, one row each, joined by the timeline's rail
// so they read as a progression. Each marker is shaded in its state's color:
// gray before the milestone runs, blue while it runs, green once it is
// done, red where the run ended with an error. Under each milestone, the
// notable tasks the script reported inside the milestone, in order.
class MilestoneTimeline extends GlimmerComponent<{
  Args: {
    rows: MilestoneRow[];
    label: string;
    // The instant a batch's time left counts from.
    now?: Date;
  };
}> {
  // The milestones whose every task shows, by row key.
  private allTasksShown = new TrackedSet<string>();
  // Each milestone's state chip sits on the milestone's title line, in the
  // state's own tone.
  get events(): TimelineEvent[] {
    return this.args.rows.map((row) => ({
      id: row.id,
      title: row.name,
      status: row.badge,
      statusTone: row.tone,
    }));
  }
  rowOf = (event: TimelineEvent): MilestoneRow =>
    this.args.rows.find((row) => row.id === event.id)!;
  // The tasks a milestone shows, and the earlier ones the toggle shows or
  // hides. The toggle stays where it is either way, so focus stays on it.
  shownTasks = (
    row: MilestoneRow,
  ): { tasks: string[]; earlier: number; expanded: boolean } => {
    let earlier = Math.max(row.tasks.length - SHOWN_TASKS, 0);
    let expanded = this.allTasksShown.has(row.key);
    return {
      tasks: expanded ? row.tasks : row.tasks.slice(-SHOWN_TASKS),
      earlier,
      expanded,
    };
  };
  earlierTasksLabel = (earlier: number, expanded: boolean): string =>
    `${expanded ? 'Hide' : 'Show'} ${tally(earlier)} earlier ${
      earlier === 1 ? 'task' : 'tasks'
    }`;
  toggleEarlierTasks = (row: MilestoneRow) => {
    if (this.allTasksShown.has(row.key)) {
      this.allTasksShown.delete(row.key);
    } else {
      this.allTasksShown.add(row.key);
    }
  };
  <template>
    <Timeline
      @events={{this.events}}
      @label={{@label}}
      class='milestones'
      data-test-automation-milestone-list
    >
      <:marker as |event|>
        {{#let (this.rowOf event) as |row|}}
          <span
            class='milestones__mark'
            data-milestone-state={{row.state}}
            data-test-milestone-state={{row.state}}
          >
            {{#if (eq row.state 'reached')}}
              <CircleCheckIcon width='14' height='14' />
            {{else if (eq row.state 'running')}}
              <HourglassIcon width='13' height='13' />
            {{else if (eq row.state 'failed')}}
              <CircleXIcon width='14' height='14' />
            {{else if (eq row.state 'stopped')}}
              <CirclePauseIcon width='14' height='14' />
            {{else}}
              <CircleDashedIcon width='14' height='14' />
            {{/if}}
          </span>
        {{/let}}
      </:marker>
      <:default as |event|>
        {{#let (this.rowOf event) as |row|}}
          {{#if row.detail}}
            <span class='milestones__text'>{{row.detail}}</span>
          {{/if}}
          {{#if row.tasks.length}}
            {{#let (this.shownTasks row) as |shown|}}
              {{#if shown.earlier}}
                <Button
                  @appearance='link'
                  @size='s'
                  class='milestones__earlier'
                  aria-expanded={{if shown.expanded 'true' 'false'}}
                  data-test-automation-milestone-earlier-tasks
                  {{on 'click' (fn this.toggleEarlierTasks row)}}
                >{{this.earlierTasksLabel
                    shown.earlier
                    shown.expanded
                  }}</Button>
              {{/if}}
              <ul
                class='milestones__tasks'
                aria-label='Tasks in {{row.name}}'
                data-test-automation-milestone-tasks
              >
                {{#each shown.tasks as |task|}}
                  <li
                    class='milestones__task'
                    data-test-automation-milestone-task
                  >{{task}}</li>
                {{/each}}
              </ul>
            {{/let}}
          {{/if}}
          {{#if row.batch}}
            <BatchFacts
              @batch={{row.batch}}
              @waitOver={{row.batchWaitOver}}
              @now={{@now}}
            />
          {{/if}}
        {{/let}}
      </:default>
    </Timeline>
    <style scoped>
      .milestones {
        max-inline-size: 34rem;
      }
      /* Fills the timeline's marker with a light tint of the state's color,
         the glyph in the color's ink, which keeps the glyph legible on the
         tint in both light and dark themes. */
      .milestones__mark {
        --milestone-color: var(--muted-foreground);
        --milestone-ink: var(--milestone-color);
        display: inline-flex;
        align-items: center;
        justify-content: center;
        inline-size: 100%;
        block-size: 100%;
        border-radius: 50%;
        color: var(--milestone-ink);
        background: color-mix(
          in oklab,
          var(--milestone-color) 14%,
          var(--card, #fff)
        );
      }
      .milestones__mark[data-milestone-state='reached'] {
        --milestone-color: var(--success);
        --milestone-ink: var(--success-ink);
      }
      .milestones__mark[data-milestone-state='running'] {
        --milestone-color: var(--info);
        --milestone-ink: var(--info-ink);
      }
      .milestones__mark[data-milestone-state='failed'] {
        --milestone-color: var(--destructive);
        --milestone-ink: var(--destructive-ink);
      }
      .milestones__mark[data-milestone-state='not-started'] {
        background: var(--card, #fff);
      }
      .milestones__text {
        color: var(--muted-foreground);
        font-variant-numeric: tabular-nums;
      }
      .milestones__earlier {
        margin-block-start: var(--boxel-sp-4xs);
      }
      .milestones__tasks {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-5xs);
        margin: var(--boxel-sp-4xs) 0 0;
        /* Wide enough that each bullet sits under the milestone's name, not
           out over the timeline's rail. */
        padding-inline-start: var(--boxel-sp-lg);
        list-style: disc;
        overflow-wrap: break-word;
      }
      .milestones__task::marker {
        color: var(--muted-foreground);
      }
    </style>
  </template>
}

// The milestones a fitted view lists: the isolated view's timeline, compact,
// with each milestone's state marked as the isolated view marks it and its
// name, and its time, last task or where Boxel stopped the run beside it.
class FittedMilestones extends GlimmerComponent<{
  // `details` adds each milestone's time and last task under its name, for a
  // view tall enough for two lines a milestone.
  // `earlier` and `later` say how many milestones the list leaves out
  // before and after it; the list marks each by running its rail on past
  // the marker and
  // tells assistive technology the count.
  Args: {
    steps: StepItem[];
    details?: boolean;
    earlier?: string;
    later?: string;
  };
}> {
  get events(): TimelineEvent[] {
    return this.args.steps.map((step, index) => ({
      id: String(index),
      title: step.label,
    }));
  }
  stepOf = (event: TimelineEvent): StepItem =>
    this.args.steps[Number(event.id)];
  // The list's first milestone is the plan's first when nothing comes before
  // it, so no rail runs up from its marker.
  startsRail = (event: TimelineEvent): boolean =>
    event.id === '0' && !this.args.earlier;
  <template>
    {{#if @earlier}}
      <span
        class='fm__more'
        data-side='earlier'
        data-test-automation-fitted-milestones-earlier
      >
        <VisuallyHidden>{{@earlier}}</VisuallyHidden>
      </span>
    {{/if}}
    <Timeline
      @events={{this.events}}
      @density='compact'
      @label='Milestones'
      class='fm'
      data-test-automation-fitted-milestone-list
    >
      <:marker as |event|>
        {{#let (this.stepOf event) as |step|}}
          <span
            class='fm__mark'
            data-step-state={{step.state}}
            data-rail-start={{if (this.startsRail event) 'true'}}
          >
            {{#if (eq step.state 'complete')}}
              <CircleCheckIcon width='16' height='16' />
            {{else if (eq step.state 'in-progress')}}
              <HourglassIcon width='16' height='16' />
            {{else if (eq step.state 'error')}}
              <CircleXIcon width='16' height='16' />
            {{else if (eq step.state 'blocked')}}
              <CirclePauseIcon width='16' height='16' />
            {{else}}
              <CircleDashedIcon width='16' height='16' />
            {{/if}}
          </span>
        {{/let}}
      </:marker>
      <:default as |event|>
        {{#let (this.stepOf event) as |step|}}
          {{#if (and @details step.detail)}}
            <span
              class='fm__detail'
              data-milestone-detail
            >{{step.detail}}</span>
          {{/if}}
        {{/let}}
      </:default>
    </Timeline>
    {{#if @later}}
      <span
        class='fm__more'
        data-side='later'
        data-test-automation-fitted-milestones-later
      >
        <VisuallyHidden>{{@later}}</VisuallyHidden>
      </span>
    {{/if}}
    <style scoped>
      /* The rail runs on past the first milestone's marker when milestones
         come before the ones listed, and past the last one's when more come
         after; where the list starts or ends the plan, the rail stops at
         the marker. Below the list the stretch starts at the last marker,
         since the rail itself stops there. */
      .fm__more {
        position: relative;
        display: block;
        inline-size: 1rem;
        block-size: 0.375rem;
      }
      .fm__more::after {
        content: '';
        position: absolute;
        top: 0;
        bottom: 0;
        /* Pret UI's rail starts at the marker's middle, so this one does. */
        left: 50%;
        width: 1px;
        background: var(--border);
      }
      .fm__more[data-side='later']::after {
        top: -0.75rem;
      }
      .fm {
        font-size: var(--boxel-font-size-xs);
      }
      /* Pret UI's marker is a square that hides the rail behind it; the
         glyph's circle sits inside that square, which left a gap between
         the rail and the circle. The marker is clear instead, and a disc
         the size of the glyph's circle hides the rail, so the rail runs
         right up to the circle. */
      .fm :deep(.pretui-timeline-marker) {
        background: transparent;
      }
      /* Pret UI draws no rail on the last row, and the row is taller than
         its marker, so the rail from the row above stops short of the last
         marker. The last row's rail runs down to its marker's middle. */
      .fm :deep(.pretui-timeline-event:last-child::before) {
        display: block;
        bottom: 50%;
      }
      .fm__mark {
        background: radial-gradient(
          circle 7px at center,
          var(--card, var(--background)) 100%,
          transparent 100%
        );
        --milestone-color: var(--muted-foreground);
        position: relative;
        display: inline-flex;
        align-items: center;
        justify-content: center;
        inline-size: 100%;
        block-size: 100%;
        color: var(--milestone-color);
      }
      /* The row is taller than the marker, so the rail shows above the first
         marker; a list with nothing before it covers that stub. */
      .fm__mark[data-rail-start='true']::before {
        content: '';
        position: absolute;
        bottom: 100%;
        left: calc(50% - 1px);
        inline-size: 2px;
        block-size: 0.5rem;
        background: var(--card, var(--background));
      }
      .fm__mark[data-step-state='complete'] {
        --milestone-color: var(--success-ink);
      }
      .fm__mark[data-step-state='in-progress'] {
        --milestone-color: var(--info-ink);
      }
      .fm__mark[data-step-state='error'] {
        --milestone-color: var(--destructive-ink);
      }
      .fm__detail {
        display: block;
        overflow: hidden;
        color: var(--muted-foreground);
        font-variant-numeric: tabular-nums;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
    </style>
  </template>
}

// The most milestones and the most tasks the server records for one run.
const MAX_RUN_MILESTONES = 200;
const MAX_RUN_TASKS = 200;

// A trigger's times read in the trigger's own zone, as the trigger's
// sentences do.
function triggerItems(
  trigger: TriggerStatus,
  timeZone: string | null | undefined,
): StatusItem[] {
  let zone = triggerZone({ timeZone });
  let items: StatusItem[] = [
    { label: 'Runs so far', value: tally(trigger.runs) },
  ];
  let left = runsLeftText(trigger);
  if (left) {
    items.push({ label: 'Runs left', value: left });
  }
  if (trigger.until) {
    items.push(zonedItem('Ends no later than', trigger.until, zone));
  }
  if (trigger.nextRun) {
    items.push(zonedItem('Next run', trigger.nextRun, zone));
  }
  return items;
}

function itemAt(items: StatusItem[], index: number): StatusItem | undefined {
  return items[index];
}

// A grid of status facts: plain values, times with their zone named (the
// status reads in the viewer's zone and each trigger in the trigger's own),
// and the state as a chip.
class StatusFacts extends GlimmerComponent<{
  Args: { items: StatusItem[]; columns?: number; size?: 's' | 'm' };
}> {
  <template>
    <Descriptions
      @items={{@items}}
      @columns={{if @columns @columns 4}}
      @layout='vertical'
      @size={{if @size @size 'm'}}
    >
      <:value as |_item index|>
        {{#let (itemAt @items index) as |fact|}}
          {{#if fact.look}}
            <Chip
              @label={{fact.look.label}}
              @tone={{fact.look.tone}}
              data-test-automation-state={{fact.look.label}}
            />
          {{else if fact.date}}
            <FormatDate
              @date={{fact.date}}
              @month='short'
              @day='numeric'
              @year='numeric'
              @hour='numeric'
              @minute='2-digit'
              @locale='en-US'
              @hour12={{(viewerHour12)}}
              @timeZoneName='short'
              @timeZone={{fact.timeZone}}
            />{{#if fact.aside}}
              <span
                class='status-facts__aside'
                data-test-automation-status-local
              >({{fact.aside}})</span>
            {{/if}}
          {{else}}
            {{fact.value}}
          {{/if}}
        {{/let}}
      </:value>
    </Descriptions>
    <style scoped>
      .status-facts__aside {
        color: var(--muted-foreground);
      }
    </style>
  </template>
}

// The status of one trigger, by its label, for a direct writer.
function statusOfTrigger(
  status: ServerStatus | undefined,
  label: string | null | undefined,
): TriggerStatus | undefined {
  if (!status?.switchedOn || !label) {
    return undefined;
  }
  let trigger = status.triggers.find((t) => t.label === label);
  // A paused automation, or one waiting for key approval, runs nothing,
  // whatever its schedule says.
  return trigger &&
    (status.state === 'paused' || status.state === 'waiting-for-key-approval')
    ? { ...trigger, nextRun: undefined }
    : trigger;
}

// The linked script, read-only, from the text the isolated view read.
class ScriptView extends GlimmerComponent<{
  Args: {
    url: string | undefined;
    state: ScriptState;
  };
}> {
  get state() {
    return this.args.state;
  }
  get empty() {
    return this.state.text === '';
  }
  <template>
    {{#if this.state.failure}}
      <Callout @tone='warning' @title='The script can’t be shown'>
        {{this.state.failure}}
      </Callout>
    {{else if this.empty}}
      <EmptyState
        @size='s'
        @texture={{false}}
        @title='This script is empty'
        @message='Write the script in the edit view.'
        data-test-automation-script-empty
      />
    {{else if this.state.text}}
      <CodeView
        @code={{this.state.text}}
        @language='javascript'
        @filename={{fileName @url}}
      />
    {{else if this.state.loading}}
      <LoadingState @label='Loading the script' />
    {{/if}}
  </template>
}

// The linked script, edited in place and saved back to its file. Changes the
// file gets from elsewhere (code mode, another editor) replace the text here
// unless it has edits of its own that aren't saved yet.
class ScriptEditor extends GlimmerComponent<{
  Args: {
    url: string | undefined;
    realm: string | undefined;
    realmId: string | undefined;
    context: CardContext | undefined;
  };
}> {
  @tracked private draft: string | undefined;
  @tracked private saving = false;
  @tracked private saveFailure: string | undefined;
  private script = scriptText(this, () => ({
    url: this.args.url,
    realm: this.args.realm,
    realmId: this.args.realmId,
    tools: toolsOf(this.args.context),
  }));
  get state() {
    return this.script.current;
  }
  // The file has been read. Until then, or after a read that failed, the
  // editor is read-only and Save is off, so typing can't replace a script
  // nobody has seen.
  get loaded() {
    return this.state.text !== undefined;
  }
  get text() {
    return this.draft ?? this.state.text ?? '';
  }
  get dirty() {
    return (
      this.loaded && this.draft !== undefined && this.draft !== this.state.text
    );
  }
  setDraft = (code: string) => {
    this.draft = code;
  };
  save = async () => {
    let tools = toolsOf(this.args.context);
    if (!this.args.url || !tools || !this.loaded || !this.dirty) {
      return;
    }
    this.saving = true;
    this.saveFailure = undefined;
    let content = this.draft;
    try {
      await new WriteTextFileTool(tools).execute({
        path: this.args.url,
        content,
        overwrite: true,
      });
      // The file now holds what was saved; the realm's index event re-reads
      // the same text. Anything typed while the save was in flight stays a
      // draft on top of it.
      this.state.text = content;
      if (this.draft === content) {
        this.draft = undefined;
      }
    } catch (e) {
      this.saveFailure = e instanceof Error ? e.message : String(e);
    } finally {
      this.saving = false;
    }
  };
  revert = () => {
    this.draft = undefined;
  };
  <template>
    {{#if @url}}
      <div class='script-editor'>
        {{#if this.state.failure}}
          <Callout
            @tone='warning'
            @title='The script can’t be shown'
            data-test-automation-script-read-failure
          >
            {{this.state.failure}}
          </Callout>
        {{else if this.state.loading}}
          {{#unless this.loaded}}
            <LoadingState @label='Loading the script' />
          {{/unless}}
        {{/if}}
        <CodeEdit
          @code={{this.text}}
          @language='javascript'
          @label={{fileName @url}}
          @readOnly={{if this.loaded false true}}
          @onInput={{this.setDraft}}
          data-test-automation-script-editor
        />
        <div class='script-editor__actions'>
          {{#if this.dirty}}
            <Chip
              @label='Unsaved changes'
              @tone='warning'
              data-test-automation-script-unsaved
            />
            <Button
              @tone='neutral'
              @appearance='plain'
              @size='s'
              {{on 'click' this.revert}}
              data-test-automation-script-discard
            >Discard</Button>
          {{/if}}
          <Button
            @size='s'
            @busy={{this.saving}}
            @disabled={{if this.dirty false true}}
            {{on 'click' this.save}}
            data-test-automation-script-save
          >Save script</Button>
        </div>
        {{#if this.saveFailure}}
          <Callout @tone='danger' @title='The script wasn’t saved'>
            {{this.saveFailure}}
          </Callout>
        {{/if}}
      </div>
    {{/if}}
    <style scoped>
      .script-editor {
        display: grid;
        gap: var(--boxel-sp-xs);
      }
      .script-editor__actions {
        display: flex;
        align-items: center;
        justify-content: end;
        gap: var(--boxel-sp-xs);
      }
    </style>
  </template>
}

// One run as the automations console shows the run when its row opens, read
// from the realm server's `_automation-run-report` route through the host's
// `read-automation-run` tool, for the realm's direct writers.
type RunLogLevel = 'log' | 'info' | 'warn' | 'error';
interface RunCallApiCall {
  seq: number;
  at: string;
  operation: string;
  method?: string;
  // The request's destination, with query values masked.
  destination?: string;
  // The vendor's status; absent when Boxel refused the call or the call
  // failed, and `code` then says which.
  status?: number;
  code?: string;
  ms?: number;
  bytes?: number;
}
// An AI request. The report carries no cost for it: an end user sees what AI
// cost only as the credits Boxel charged (boxel ADR 049 §1.4), on the Cost
// tab.
interface RunResolveCall {
  seq: number;
  at: string;
  model?: string;
  status?: number;
  ms?: number;
  // The tokens the request read and wrote, as the provider reported them.
  inputTokens?: number;
  outputTokens?: number;
}
interface RunReport {
  dryRun: boolean;
  state: RunState;
  timings: {
    createdAt: string;
    startedAt: string | null;
    commitStartedAt: string | null;
    committedAt: string | null;
    finishedAt: string | null;
    queuedMs: number | null;
    // From the first start to the finish, waits for batched AI included.
    runMs: number | null;
    commitMs: number | null;
    // The time the run's time limit counted, which leaves out a wait for
    // batched AI between passes and the commit. While a pass's script runs,
    // `countedMs` covers the passes before it, and the pass counts from
    // `countingSince` on; `countingSince` is null otherwise. A server that
    // doesn't report them leaves both out.
    countedMs?: number;
    countingSince?: string | null;
  };
  log: {
    lines: number;
    dropped: number;
    byLevel: Partial<Record<RunLogLevel, number>>;
  };
  callApiCalls: RunCallApiCall[];
  resolveCalls: RunResolveCall[];
  // Every batch of AI requests the run's passes sent, oldest first. Absent
  // from a server that doesn't report batches.
  batches?: RunBatch[];
  writes: {
    count: number;
    // A complete Preview's staged files, unless a later Preview replaced
    // the batch (`stagedReplacedBy`). `realm` is the URL another workspace
    // the automation writes is served at, and the file's `path` is local to
    // that workspace; a file with no `realm` is in the automation's own
    // workspace.
    staged?: StagedReportFile[];
    stagedReplacedBy?: string;
    // Boxel keeps a Preview's files for a few days, or until the automation
    // is turned off: when Boxel dropped them and why, or, while they are
    // kept, when Boxel drops them.
    stagedDropped?: { at: string; reason: 'expired' | 'turned-off' };
    stagedKeptUntil?: string;
    // The realm-local paths a landed commit saved in the automation's own
    // workspace.
    committed?: string[];
    // The other workspaces whose files the run's commit saved, each by the
    // URL the workspace is served at, in the order Boxel saved them, with the
    // paths saved there. Present also for a run that is still saving the
    // remaining workspaces (`pendingRealms`).
    committedRealms?: { realm: string; paths: string[] }[];
    // The workspaces of a run's commit that Boxel decided to save and hasn't
    // saved yet, each by the URL the workspace is served at, ending in a
    // slash. Unlike `committedRealms`, the list can name the automation's
    // own workspace. Boxel keeps saving them until every workspace has the
    // changes.
    pendingRealms?: string[];
  };
  cost: {
    credits: number;
    creditsByKind: Record<string, number>;
    callApiCalls: number;
    callApiResponseBytes: number;
    resolveCalls: number;
    writes: number;
    aiCreditsSpent: number;
    aiCreditsReserved: number;
  };
  // The per-run limits the run was held to, which `cost` is measured
  // against. Absent from a server that doesn't report them, and null for a
  // run that has none recorded.
  heldCaps?: RunLimits | null;
}
interface ReadRunAnswer {
  ok: boolean;
  status: number;
  body: {
    data?: { id: string; attributes: Record<string, unknown> };
  };
}

async function readRun(
  tools: Tools,
  input: Record<string, unknown>,
): Promise<ReadRunAnswer | undefined> {
  let result = await new ReadAutomationRunTool(tools).execute({
    json: input,
  });
  return result?.json as ReadRunAnswer | undefined;
}

// Why a read of a run came back empty: the realm server refused the viewer
// (a 4xx: only the realm's direct writers read a run), or the read failed
// on the way and the console tries again.
type RunReadFailure = 'refused' | 'unreachable';

type RunReportState = {
  loading: boolean;
  failure: RunReadFailure | undefined;
  report: RunReport | undefined;
};

// How often the console asks for new lines while the run is pending or
// running and no `job` event wakes the console sooner, and how long the
// console waits before reading again after a read fails on the way. A run
// waiting on a batch of AI requests writes no lines until the run's next
// pass, so the console reads the run's log again only on a `job` event.
const RUN_LOG_FOLLOW_MS = 2000;
// The most lines one page of the log holds.
const RUN_LOG_PAGE = 500;

function refused(answer: ReadRunAnswer | undefined): boolean {
  return Boolean(answer && answer.status >= 400 && answer.status < 500);
}

// A run's report, read again on each `job` realm event naming the run (the
// run started, reached a milestone, reported a task, committed or ended),
// and whenever `reread` is called: the run's log reads a new page, since a
// call, an AI request or a console line sends no `job` event, and Boxel
// writes the run's charges after the run's last event. While the report has
// a batch that can still move on (`batchMovesOn`), a `job` event for any run
// of the automation reads the report again too, since Boxel charges for a
// batch once the AI provider reports its cost, which sends no event of its
// own. A read that fails on the way is tried again after
// `RUN_LOG_FOLLOW_MS`; a refusal ends the reads. The state is kept for as long as the run is the same, so a change
// to the card (a save) keeps what the tabs show.
function automationRunReport(
  owner: object,
  args: () => {
    realm: string | undefined;
    // The automation the run belongs to, whose other runs' events can move
    // the run's batches on.
    automation: string | undefined;
    runId: string;
    tools: Tools | undefined;
  },
) {
  let kept:
    | { key: string; state: RunReportState; reread: () => void }
    | undefined;
  return use(
    owner,
    resource(({ on }) => {
      let { realm, automation, runId, tools } = args();
      let key = `${realm}|${runId}`;
      if (!kept || kept.key !== key) {
        kept = {
          key,
          state: new TrackedObject<RunReportState>({
            loading: true,
            failure: undefined,
            report: undefined,
          }),
          reread: () => undefined,
        };
      }
      let current = kept;
      let state = current.state;
      if (!realm || !tools) {
        state.loading = false;
        return current;
      }
      let ended = false;
      let latest = 0;
      let retry: ReturnType<typeof setTimeout> | undefined;
      let read = async () => {
        let asked = ++latest;
        clearTimeout(retry);
        await Promise.resolve();
        if (ended || asked !== latest || state.failure === 'refused') {
          return;
        }
        let answer: ReadRunAnswer | undefined;
        try {
          answer = await readRun(tools, {
            realm,
            run: runId,
            read: 'report',
          });
        } catch {
          answer = undefined;
        }
        if (ended || asked !== latest) {
          return;
        }
        state.loading = false;
        let attributes = answer?.ok ? answer.body.data?.attributes : undefined;
        if (attributes) {
          state.report = attributes as unknown as RunReport;
          state.failure = undefined;
        } else if (refused(answer)) {
          state.failure = 'refused';
        } else {
          state.failure = 'unreachable';
          retry = setTimeout(() => read(), RUN_LOG_FOLLOW_MS);
        }
      };
      current.reread = () => {
        read();
      };
      read();
      let unsubscribe = subscribeToRealm(realm, (event) => {
        if (event.eventName !== 'job') {
          return;
        }
        if (
          event.runId === runId ||
          (automation !== undefined &&
            event.automation === automation &&
            batchMovesOn(state.report))
        ) {
          read();
        }
      });
      on.cleanup(() => {
        ended = true;
        clearTimeout(retry);
        unsubscribe?.();
      });
      return current;
    }),
  );
}

// Whether a run's report has a batch that can still move on: one waiting for
// the run to use it, or one the settle job hasn't charged yet. The settle job
// sends no event, so a pending cost reads anew on the next event for the
// automation.
function batchMovesOn(report: RunReport | undefined): boolean {
  return (report?.batches ?? []).some(
    (batch) => batch.outcome === 'waiting' || batch.cost.kind === 'pending',
  );
}

// The storage an automation's runs keep, as the realm server's
// `_automation-storage` route answers it: each file a run created that still
// exists, with its size on disk and in the index, what one day of that
// storage costs in credits at today's prices (null while the server has no
// prices), and the storage charges of the last twelve calendar months, newest
// first.
interface AutomationStorage {
  switchedOn: boolean;
  payer: string | null;
  viewerIsPayer: boolean;
  files: {
    path: string;
    run: string;
    createdAt: string;
    fileBytes: number;
    indexBytes: number;
    // How many of the automation's runs the run list puts ahead of the run
    // that created the file, so the view can open the page that holds the
    // run; null when the run no longer exists.
    runsAhead?: number | null;
  }[];
  fileBytes: number;
  indexBytes: number;
  dailyCredits: number | null;
  // The data the automation's own runs (not Previews or Run nows) read from
  // and wrote to files this UTC month, and what it costs, charged so far or
  // not. Absent from a server that doesn't charge for it.
  trafficThisMonth?: {
    readBytes: number;
    writtenBytes: number;
    credits: number;
  };
  charges?: StorageCharge[];
  // Whether the automation has charges older than the ones listed.
  moreCharges?: boolean;
}
// One storage charge: `day` is the charge's last day and `firstDay` its
// first, both YYYY-MM-DD in UTC; `days` is how many days in between Boxel
// billed (a day the daily job never measured isn't billed); and
// `fileBytes` and `indexBytes` are the bytes measured on those days,
// averaged. A server that lists only `day` and `credits` reads as a charge for
// that day alone.
interface StorageCharge {
  day: string;
  firstDay?: string;
  days?: number;
  fileBytes?: number;
  indexBytes?: number;
  credits: number;
}
type AutomationReadState<T> = {
  value: T | undefined;
  failure: RunReadFailure | undefined;
};
type AutomationReadArgs = () => {
  realm: string | undefined;
  automation: string | undefined;
  tools: Tools | undefined;
  refresh?: string;
};

// How often a shown cost reads again on its own. Some charges land with no
// change to the automation's last run or state: a run's indexing charge
// once the index jobs its commit caused finish, after the run has ended, and
// the daily storage charge. The UTC day can also roll over while the cost
// shows.
const COST_REREAD_MS = 5 * 60_000;

// The automation's storage, read when a run opens or the isolated view's
// Storage section shows, and again whenever `reread` is called or `refresh`
// takes a new value: the run's log reads a new page, or the automation's last
// run or state moves on, so a commit that saved files shows in the storage
// too.
function automationStorage(owner: object, args: AutomationReadArgs) {
  return automationRead<AutomationStorage>(owner, 'storage', args);
}

// What the automation cost by day and by month, read when the isolated
// view's Cost section or the embedded view's spark shows, again whenever
// `refresh` takes a new value (the automation's last run or state moves on,
// which brings the run's own charges), and every `COST_REREAD_MS` while it
// shows, which brings the charges that land later. With `span: 'days'` it
// reads the last 30 days alone, all a spark draws.
function automationCost(
  owner: object,
  args: AutomationReadArgs,
  span?: 'days',
) {
  return automationRead<AutomationCost>(owner, 'cost', args, {
    every: COST_REREAD_MS,
    span,
  });
}

// One of the automation's reads from the realm server, read once the realm,
// the automation and the tools are known, and again whenever `reread` is
// called or `refresh` takes a new value. The resource also runs again
// whenever anything `args` reads changes, such as each status read; a run
// that changes neither the realm, the automation nor `refresh` reads
// nothing. A read that fails on the way is tried again after
// `RUN_LOG_FOLLOW_MS`; a refusal ends the reads. With `every`, the answer is
// also read again that often, for as long as the owner lives.
function automationRead<T>(
  owner: object,
  read: 'storage' | 'cost',
  args: AutomationReadArgs,
  { every, span }: { every?: number; span?: 'days' } = {},
) {
  // What lasts across the resource's runs for one realm and automation: the
  // answer, the `refresh` last read for, and the read in flight and its
  // retry, which a run that reads nothing leaves going.
  type Kept = {
    key: string;
    state: AutomationReadState<T>;
    reread: () => void;
    refresh: string | undefined;
    latest: number;
    retry: ReturnType<typeof setTimeout> | undefined;
  };
  let kept: Kept | undefined;
  let destroyed = false;
  let timer =
    every === undefined ? undefined : setInterval(() => kept?.reread(), every);
  registerDestructor(owner, () => {
    destroyed = true;
    clearTimeout(kept?.retry);
    clearInterval(timer);
  });
  return use(
    owner,
    resource(() => {
      let { realm, automation, tools, refresh = '' } = args();
      let key = `${realm}|${automation}`;
      if (!kept || kept.key !== key) {
        clearTimeout(kept?.retry);
        kept = {
          key,
          state: new TrackedObject<AutomationReadState<T>>({
            value: undefined,
            failure: undefined,
          }),
          reread: () => undefined,
          refresh: undefined,
          latest: 0,
          retry: undefined,
        };
      }
      let current = kept;
      let state = current.state;
      if (!realm || !automation || !tools) {
        return current;
      }
      let gone = () => destroyed || kept !== current;
      let load = async () => {
        let asked = ++current.latest;
        clearTimeout(current.retry);
        await Promise.resolve();
        if (gone() || asked !== current.latest || state.failure === 'refused') {
          return;
        }
        let answer: ReadRunAnswer | undefined;
        try {
          answer = await readRun(tools, {
            realm,
            automation,
            read,
            ...(span ? { span } : {}),
          });
        } catch {
          answer = undefined;
        }
        if (gone() || asked !== current.latest) {
          return;
        }
        let attributes = answer?.ok ? answer.body.data?.attributes : undefined;
        if (attributes) {
          state.value = attributes as unknown as T;
          state.failure = undefined;
        } else if (refused(answer)) {
          state.failure = 'refused';
        } else {
          state.failure = 'unreachable';
          current.retry = setTimeout(() => load(), RUN_LOG_FOLLOW_MS);
        }
      };
      current.reread = () => {
        load();
      };
      if (current.refresh !== refresh) {
        current.refresh = refresh;
        load();
      }
      return current;
    }),
  );
}

interface RunLogLine {
  seq: number;
  // ms since the epoch
  at: number;
  source: 'script' | 'platform';
  kind: string;
  level?: RunLogLevel;
  message: string;
  scriptLine?: number;
}
type RunLogState = {
  loading: boolean;
  failure: RunReadFailure | undefined;
  // The run's state as the last page read the run.
  runState: RunState | undefined;
  lines: RunLogLine[];
  // The lines Boxel refused past the log's cap.
  dropped: number;
};

// A run's log, kept only to the levels asked for, followed while the run
// goes. This follows the rules of the platform's `followAutomationRunLog`
// (`runtime-common/automation-run-log-follow.ts`), which reads through a
// fetch a card doesn't have, so a change to one belongs in both: the console
// reads page after page, reads on at once while a page says the log holds
// more, and otherwise asks again every `RUN_LOG_FOLLOW_MS` while the run is
// pending or running. While the run waits on a batch of AI requests, the
// console asks again only on a `job` event, since the run writes no lines
// until the run's next pass starts. A `job` event naming the run reads at
// once, and one that comes while a read is in flight ends the next wait at
// once. Boxel writes the run's last line just after the run ends, so once a
// page finds the run ended with nothing more, the console reads once more
// an interval later, which a wake doesn't shorten, and then stops. A refusal
// stops the reads; any other failure is tried again at the next interval,
// or at once on a wake. `onProgress` hears of each page that brings lines
// or a new state. The state and the place in the log are kept for as long
// as the run and the levels are the same, so a change to the card (a save)
// picks the log up where the log was.
function automationRunLog(
  owner: object,
  args: () => {
    realm: string | undefined;
    runId: string;
    tools: Tools | undefined;
    levels: RunLogLevel[];
    onProgress: () => void;
  },
) {
  let kept:
    | {
        key: string;
        state: RunLogState;
        after: number;
        endedReads: number;
        done: boolean;
      }
    | undefined;
  return use(
    owner,
    resource(({ on }) => {
      let { realm, runId, tools, levels, onProgress } = args();
      let key = `${realm}|${runId}|${levels.join(',')}`;
      if (!kept || kept.key !== key) {
        kept = {
          key,
          state: new TrackedObject<RunLogState>({
            loading: true,
            failure: undefined,
            runState: undefined,
            lines: [],
            dropped: 0,
          }),
          after: -1,
          endedReads: 0,
          done: false,
        };
      }
      let current = kept;
      let state = current.state;
      if (!realm || !tools || levels.length === 0 || current.done) {
        state.loading = false;
        return state;
      }
      let stopped = false;
      let woken = false;
      let timer: ReturnType<typeof setTimeout> | undefined;
      let wakeUp: (() => void) | undefined;
      // Waits an interval, or, with `untilWoken`, until a wake alone.
      let wait = (wakeable: boolean, untilWoken = false) =>
        new Promise<void>((settle) => {
          if (wakeable && woken) {
            woken = false;
            settle();
            return;
          }
          let done = () => {
            clearTimeout(timer);
            wakeUp = undefined;
            settle();
          };
          if (!untilWoken) {
            timer = setTimeout(done, RUN_LOG_FOLLOW_MS);
          }
          if (wakeable) {
            wakeUp = done;
          }
        });
      let follow = async () => {
        await Promise.resolve();
        while (!stopped) {
          woken = false;
          let answer: ReadRunAnswer | undefined;
          try {
            answer = await readRun(tools, {
              realm,
              run: runId,
              read: 'log',
              after: current.after,
              limit: RUN_LOG_PAGE,
              levels,
            });
          } catch {
            answer = undefined;
          }
          if (stopped) {
            return;
          }
          state.loading = false;
          let page = answer?.ok
            ? (answer.body.data?.attributes as
                | {
                    state: RunState;
                    lines: RunLogLine[];
                    next: number;
                    more: boolean;
                    dropped: number;
                  }
                | undefined)
            : undefined;
          if (!page) {
            if (refused(answer)) {
              state.failure = 'refused';
              current.done = true;
              return;
            }
            state.failure = 'unreachable';
            await wait(true);
            continue;
          }
          state.failure = undefined;
          let moved = page.lines.length > 0 || page.state !== state.runState;
          if (page.lines.length > 0) {
            state.lines = [...state.lines, ...page.lines];
          }
          state.dropped = page.dropped;
          state.runState = page.state;
          current.after = page.next;
          if (moved) {
            onProgress();
          }
          if (page.more) {
            continue;
          }
          if (page.state === 'pending' || page.state === 'running') {
            await wait(true);
            continue;
          }
          if (page.state === 'waiting') {
            await wait(true, true);
            continue;
          }
          if (current.endedReads > 0) {
            // The trailing read: the run's charges land after the run's
            // last event, so the report reads once more too.
            onProgress();
            current.done = true;
            return;
          }
          current.endedReads++;
          await wait(false);
        }
      };
      follow();
      let unsubscribe = subscribeToRealm(realm, (event) => {
        if (event.eventName === 'job' && event.runId === runId) {
          if (wakeUp) {
            wakeUp();
          } else {
            woken = true;
          }
        }
      });
      on.cleanup(() => {
        stopped = true;
        clearTimeout(timer);
        // Ends a wait for a wake, so the follow loop sees the stop.
        wakeUp?.();
        unsubscribe?.();
      });
      return state;
    }),
  );
}

// The log's levels, most severe first. The filter shows a level and every
// level more severe than it, as log filters do: Warnings shows warnings and
// errors, and All shows every line.
const LOG_LEVELS: { value: RunLogLevel; label: string }[] = [
  { value: 'error', label: 'Errors' },
  { value: 'warn', label: 'Warnings' },
  { value: 'info', label: 'Info' },
  { value: 'log', label: 'All' },
];
function levelsFrom(least: RunLogLevel): RunLogLevel[] {
  let index = LOG_LEVELS.findIndex(({ value }) => value === least);
  return LOG_LEVELS.slice(0, index + 1).map(({ value }) => value);
}
const LEVEL_LOOKS: Record<RunLogLevel, { label: string; tone: RunTone }> = {
  error: { label: 'Error', tone: 'danger' },
  warn: { label: 'Warning', tone: 'warning' },
  info: { label: 'Info', tone: 'info' },
  log: { label: 'Log', tone: 'neutral' },
};
// The most log lines the console lists at first: the latest ones, since the
// latest say what the run did last. A button lists earlier lines a batch at
// a time, so a long log never renders whole at once.
const SHOWN_LOG_LINES = 200;
const EARLIER_LOG_LINES = 500;

// A time of a run, to the second, in the viewer's own time zone, which one
// line at the top of an opened run names.
const RUN_CLOCK = new Intl.DateTimeFormat('en-US', {
  hour: 'numeric',
  minute: '2-digit',
  second: '2-digit',
});
function runClock(at: string | number): string {
  return RUN_CLOCK.format(new Date(at));
}
function msBetween(from: string | null, to: string | null): number | undefined {
  return from && to ? Date.parse(to) - Date.parse(from) : undefined;
}

// The run's steps, in order: Boxel admits the run, the script runs, and
// Boxel commits the files the script staged. The script's step holds the
// run milestones. A step another part of a run needs, such as the batches
// of AI requests a batched run waits on, goes into `RUN_STEPS` between the
// script and the commit.
const RUN_STEPS: {
  step: NonNullable<ListedRun['step']>;
  name: string;
}[] = [
  { step: 'admission', name: 'Admission' },
  { step: 'script', name: 'Script' },
  { step: 'commit', name: 'Commit' },
];

// Whether a listed run is pending for a pass after its first: the run has
// waited on a batch, and its next pass is queued. A run pending for its
// first pass hasn't started.
function continuesAfterBatchedAI(run: ListedRun): boolean {
  return run.state === 'pending' && run.startedAt !== null;
}

function runStepRows(
  run: ListedRun,
  report: RunReport | undefined,
): MilestoneRow[] {
  let reached = RUN_STEPS.findIndex(({ step }) => step === run.step);
  let timings = report?.timings;
  // A run canceled while waiting, or one Boxel ended because the run's job
  // was lost, ended before any attempt started the run: the run stopped at
  // admission.
  let endedUnstarted =
    reached < 0 && (run.state === 'error' || run.state === 'canceled');
  if (endedUnstarted) {
    reached = 0;
  }
  return RUN_STEPS.map(({ step, name }, index) => {
    let state: MilestoneState =
      reached < 0 || index > reached
        ? 'not-started'
        : index < reached
          ? 'reached'
          : run.state === 'running' ||
              run.state === 'waiting' ||
              continuesAfterBatchedAI(run)
            ? 'running'
            : run.state === 'error'
              ? 'failed'
              : run.state === 'canceled'
                ? 'stopped'
                : 'reached';
    let look = MILESTONE_LOOKS[state];
    let badge = look.badge;
    let detail: string | undefined;
    if (step === 'admission') {
      if (endedUnstarted) {
        detail = 'The run ended before Boxel started the run.';
      } else if (run.state === 'pending' && !run.startedAt) {
        detail = 'Waiting to start';
      } else if (run.startedAt) {
        let waited = msBetween(run.createdAt, run.startedAt);
        detail = `Started ${runClock(run.startedAt)}${
          waited === undefined ? '' : ` · Waited ${durationText(waited)}`
        }`;
      }
    } else if (step === 'script') {
      if (state !== 'not-started' && !run.milestones?.milestones.length) {
        detail = 'The script reported no milestones on the run.';
      }
    } else if (run.startedBy === 'preview' && run.state === 'complete') {
      badge = 'Skipped';
      detail = 'A Preview saves nothing, so Boxel skipped the commit.';
    } else if (timings?.commitMs != null) {
      detail = `Took ${durationText(timings.commitMs)}`;
    }
    return {
      id: step,
      key: `${run.id}:${step}`,
      name,
      state,
      badge,
      tone: look.tone,
      detail,
      tasks: [],
    };
  });
}

const CREDIT_KINDS: { kind: string; label: string }[] = [
  { kind: 'run', label: 'Compute and network' },
  { kind: 'ai', label: 'AI requests' },
  { kind: 'batched_ai', label: 'Batched AI requests' },
  { kind: 'run_indexing', label: 'Indexing the saved files' },
];

// A charge or hold in whole credits, with its unit: "1 credit", "3,828
// credits". A charge of a fraction of a credit reads as less than 1 credit
// rather than as 0. `roundUp` is for a most-it-can-cost figure.
function creditsPhrase(
  n: number,
  { roundUp = false }: { roundUp?: boolean } = {},
): string {
  if (n > 0 && n < (roundUp ? 0 : 0.5)) {
    return 'less than 1 credit';
  }
  let whole = (roundUp ? Math.ceil(n) : Math.round(n)) || 0;
  return `${tally(whole)} ${whole === 1 ? 'credit' : 'credits'}`;
}

// Credits spent toward a limit, rounded down, so a figure under the limit
// never reads as reaching it: "4 of 5", never "5 of 5" for 4.6. Under one
// credit reads as less than 1.
function spentCredits(n: number): string {
  if (n > 0 && n < 1) {
    return 'less than 1';
  }
  return tally(Math.floor(n) || 0);
}

// Whole credits for figures that are shown together with their sum: each
// rounded, then the ones rounding moved furthest nudged by a credit, so the
// rounded figures add up to the rounded sum.
function wholeShares(values: number[]): number[] {
  let rounded = values.map((value) => Math.round(value));
  let off =
    Math.round(values.reduce((sum, value) => sum + value, 0)) -
    rounded.reduce((sum, value) => sum + value, 0);
  let order = values
    .map((value, i) => ({ i, error: value - rounded[i]! }))
    .sort((a, b) => (off > 0 ? b.error - a.error : a.error - b.error));
  for (let k = 0; k < Math.abs(off) && k < order.length; k++) {
    rounded[order[k]!.i]! += Math.sign(off);
  }
  return rounded;
}

// One opened run: the run's steps, with the script's milestones inside the
// script's step, then the run's log, calls, writes, and cost, a tab each.
// Everything reads live while the run goes.
// The realm server's route for one file a complete Preview staged.
const PREVIEW_FILE_ROUTE = '_automation-preview-file';

// One file a complete Preview staged, as the run's report lists it.
interface StagedReportFile {
  path: string;
  size: number;
  realm?: string;
}

// A Preview's staged files in one workspace: `realm` is undefined for the
// automation's own workspace.
interface StagedRealmGroup {
  realm: string | undefined;
  files: (StagedReportFile & { key: string })[];
}

// The files grouped by workspace: the automation's own workspace first, then
// each other workspace in the order the report first names the workspace.
function stagedByRealm(files: StagedReportFile[]): StagedRealmGroup[] {
  let groups = new Map<string, StagedRealmGroup>();
  groups.set('', { realm: undefined, files: [] });
  for (let file of files) {
    let id = file.realm ?? '';
    let group = groups.get(id);
    if (!group) {
      group = { realm: file.realm, files: [] };
      groups.set(id, group);
    }
    group.files.push({ ...file, key: `${id}|${file.path}` });
  }
  return [...groups.values()].filter((group) => group.files.length > 0);
}

// Image types a browser shows, by extension, with the media type the bytes
// are shown as.
const IMAGE_TYPES: Record<string, string> = {
  png: 'image/png',
  jpg: 'image/jpeg',
  jpeg: 'image/jpeg',
  gif: 'image/gif',
  webp: 'image/webp',
  avif: 'image/avif',
  svg: 'image/svg+xml',
  bmp: 'image/bmp',
  ico: 'image/x-icon',
};

function extensionOf(path: string): string {
  let name = path.split('/').pop() ?? '';
  let dot = name.lastIndexOf('.');
  return dot > 0 ? name.slice(dot + 1).toLowerCase() : '';
}

function bytesOf(base64: string): Uint8Array<ArrayBuffer> {
  let binary = atob(base64);
  let bytes = new Uint8Array(new ArrayBuffer(binary.length));
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

// The bytes as text, or undefined when they aren't UTF-8 text.
function textOf(bytes: Uint8Array): string | undefined {
  try {
    let text = new TextDecoder('utf-8', { fatal: true }).decode(bytes);
    return text.includes('\u0000') ? undefined : text;
  } catch {
    return undefined;
  }
}

type StagedContent =
  | { kind: 'loading' }
  | { kind: 'text'; text: string }
  | { kind: 'image'; url: string }
  | { kind: 'binary'; url: string }
  | { kind: 'failed'; message: string };

// One file a complete Preview staged, read from the realm server when the
// file's row opens: text in a code view, an image as the image, and any
// other file as a download, never as raw bytes.
class StagedFile extends GlimmerComponent<{
  Args: {
    path: string;
    runId: string;
    realm: string | undefined;
    // The other workspace the file was staged in, or undefined for a file
    // in the automation's own workspace.
    stagedRealm?: string;
    tools: Tools | undefined;
  };
}> {
  @tracked content: StagedContent = { kind: 'loading' };
  private objectURL: string | undefined;

  constructor(owner: Owner, args: StagedFile['args']) {
    super(owner, args);
    this.read();
  }

  willDestroy() {
    super.willDestroy();
    if (this.objectURL) {
      URL.revokeObjectURL(this.objectURL);
    }
  }

  get fileName() {
    return this.args.path.split('/').pop() ?? this.args.path;
  }
  get text() {
    return this.content.kind === 'text' ? this.content.text : '';
  }
  get url() {
    let content = this.content;
    return content.kind === 'image' || content.kind === 'binary'
      ? content.url
      : undefined;
  }
  get failureMessage() {
    return this.content.kind === 'failed' ? this.content.message : '';
  }

  private async read() {
    let { tools, realm, runId, path, stagedRealm } = this.args;
    if (!tools || !realm) {
      this.content = {
        kind: 'failed',
        message: 'Boxel can’t read the file here.',
      };
      return;
    }
    try {
      let result = await new AutomationRequestTool(tools).execute({
        route: PREVIEW_FILE_ROUTE,
        method: 'GET',
        realm,
        run: runId,
        filePath: path,
        // A file staged in another workspace is named by that workspace too.
        ...(stagedRealm ? ({ stagedRealm } as Record<string, string>) : {}),
      });
      if (this.isDestroying || this.isDestroyed) {
        return;
      }
      if (!result.ok || !result.bytesBase64) {
        this.content = {
          kind: 'failed',
          message: result.ok
            ? 'Boxel found no contents for the file.'
            : refusalOf(result),
        };
        return;
      }
      let bytes = bytesOf(result.bytesBase64);
      let imageType = IMAGE_TYPES[extensionOf(path)];
      if (imageType) {
        this.objectURL = URL.createObjectURL(
          new Blob([bytes], { type: imageType }),
        );
        this.content = { kind: 'image', url: this.objectURL };
        return;
      }
      let text = textOf(bytes);
      if (text !== undefined) {
        this.content = { kind: 'text', text };
        return;
      }
      this.objectURL = URL.createObjectURL(
        new Blob([bytes], { type: 'application/octet-stream' }),
      );
      this.content = { kind: 'binary', url: this.objectURL };
    } catch (e) {
      if (!this.isDestroying && !this.isDestroyed) {
        this.content = {
          kind: 'failed',
          message: e instanceof Error ? e.message : String(e),
        };
      }
    }
  }

  <template>
    <div class='staged-file' data-test-automation-staged-content={{@path}}>
      {{#if (eq this.content.kind 'loading')}}
        <LoadingState @label='Reading the file' />
      {{else if (eq this.content.kind 'text')}}
        <CodeBlock
          @code={{this.text}}
          @filename={{@path}}
          @lineNumbers={{true}}
          @maxLines={{30}}
          data-test-automation-staged-text
        />
      {{else if (eq this.content.kind 'image')}}
        <div class='staged-file__image'>
          <Image
            @src={{this.url}}
            @alt={{@path}}
            @fit='contain'
            @ratio='16 / 9'
            @bordered={{true}}
            data-test-automation-staged-image
          />
        </div>
      {{else if (eq this.content.kind 'binary')}}
        <p class='staged-file__note' data-test-automation-staged-binary>
          The file isn’t text or an image, so the Preview shows the file as a
          download.
        </p>
        <Button
          @appearance='outlined'
          @size='s'
          @href={{this.url}}
          download={{this.fileName}}
        ><DownloadIcon width='14' height='14' aria-hidden='true' />Download
          {{this.fileName}}</Button>
      {{else if (eq this.content.kind 'failed')}}
        <Callout
          @tone='warning'
          @title='Boxel couldn’t read the file'
          data-test-automation-staged-failure
        >{{this.failureMessage}}</Callout>
      {{/if}}
    </div>
    <style scoped>
      .staged-file {
        display: grid;
        gap: var(--boxel-sp-xs);
        padding-block: var(--boxel-sp-xs);
      }
      .staged-file__image {
        max-inline-size: 32rem;
      }
      .staged-file__note {
        margin: 0;
      }
    </style>
  </template>
}

// Who a run acts as and charges, as the viewer may see who: the viewer, the
// person's Matrix id, or, when the viewer may not see the id, a person who
// shares no workspace with the viewer.
function runPayer(run: ListedRun): string {
  if (run.viewerIsActsAs) {
    return 'You';
  }
  return run.actsAs ?? 'A person who shares no workspace with you';
}

// What a Preview saves and what a Preview doesn't: a Preview saves none of
// the files the script writes, and Boxel sends the script's outside calls and
// AI requests as in any run, charged to `@payer`, the person who started the
// Preview as the sentence names the person. With `@batchedAI` (the card
// turns on batched AI), the callout adds that a Preview submits no batch and
// sends each batched AI request at once, at the normal price. Shown wherever
// a Preview is started or shown.
class PreviewOutsideCalls extends GlimmerComponent<{
  Args: { tone: 'info' | 'warning'; payer: string; batchedAI?: boolean };
  Element: HTMLElement;
}> {
  <template>
    <Callout
      @tone={{@tone}}
      @title='A Preview still calls outside services and costs credits'
      data-test-automation-preview-outside-calls
      ...attributes
    >
      A Preview saves none of the files the script writes to the workspace.
      Boxel still sends each call to an outside service and each AI request, as
      in any run, and charges
      {{@payer}}
      for the calls and the AI requests.
      {{#if @batchedAI}}
        <span data-test-automation-preview-batched-ai>A Preview sends each
          Batched AI request right away, at the normal price.</span>
      {{/if}}
    </Callout>
  </template>
}

// What a saved file is now, as the viewer may read the file: a file the
// workspace has, a file no longer in the workspace, or a file the workspace
// refuses to the viewer. `unknown` covers a file the row can't ask about,
// and an answer Boxel can't read.
type SavedFileState = 'checking' | 'found' | 'gone' | 'unreadable' | 'unknown';

const SOURCE_MIME_TYPE = 'application/vnd.card+source';
const CARD_MIME_TYPE = 'application/vnd.card+json';

// What a status from the workspace says about a saved file the viewer
// asked for, when the status says anything.
function savedFileStateOf(status: number): SavedFileState | undefined {
  if (status === 404) {
    return 'gone';
  }
  if (status === 401 || status === 403) {
    return 'unreadable';
  }
  return undefined;
}

// One file a run saved, as a row of the Writes tab. The row asks the
// workspace whether the file is still there: a file the workspace has opens,
// a file no longer in the workspace says so, and a file the workspace
// refuses to the viewer says that. A file the row can't ask about shows only
// the file's path.
//
// The answers live in `@states`, which outlives the row, so a row that
// mounts again (the report re-read, the viewer coming back to the tab)
// reads the answer it already has instead of asking again.
class SavedFileRow extends GlimmerComponent<{
  Args: {
    path: string;
    // The URL of the workspace the run saved the file in, ending in a slash.
    realmURL: string | undefined;
    tools: Tools | undefined;
    states: TrackedMap<string, SavedFileState>;
  };
}> {
  @consume(CardCrudFunctionsContextName)
  declare cardCrudFunctions: CardCrudFunctions | undefined;

  @tracked opening = false;
  @tracked openFailed = false;

  constructor(owner: Owner, args: SavedFileRow['args']) {
    super(owner, args);
    if (!this.args.states.has(this.key)) {
      this.check();
    }
  }

  get key() {
    return `${this.args.realmURL ?? ''}|${this.args.path}`;
  }

  get state(): SavedFileState {
    return this.args.states.get(this.key) ?? 'checking';
  }

  get paths(): RealmPaths | undefined {
    let { realmURL } = this.args;
    return realmURL ? new RealmPaths(ri(realmURL)) : undefined;
  }

  get url(): string | undefined {
    try {
      return this.paths?.fileURL(this.args.path).href;
    } catch {
      return undefined;
    }
  }

  // The card a `.json` file holds answers at the file's path without the
  // extension.
  get cardURL(): URL | undefined {
    let { path } = this.args;
    if (!path.endsWith('.json')) {
      return undefined;
    }
    try {
      return this.paths?.fileURL(path.slice(0, -'.json'.length));
    } catch {
      return undefined;
    }
  }

  get opens() {
    return this.state === 'found';
  }

  // The answer goes in `@states` even when the row unmounts before the
  // answer comes, so the next row for the same file reads it.
  private async check() {
    let { tools, realmURL, states } = this.args;
    let key = this.key;
    let url = this.url;
    // The row reads `@states` while rendering, so the first write waits for
    // the render to finish; a row for the same file that mounted meanwhile
    // has already started asking.
    await Promise.resolve();
    if (states.has(key)) {
      return;
    }
    if (!tools || !url || !realmURL) {
      states.set(key, 'unknown');
      return;
    }
    states.set(key, 'checking');
    try {
      // The host answers from the workspaces the session already knows,
      // without a request: a 401 or 403 through `authedFetch` sends the
      // host's auth-error event, which fails the loads in flight wherever a
      // guard listens for the event. `false` also covers a workspace the
      // session hasn't loaded yet, or one that admits the viewer only through
      // its policy, so the row only shows the path then rather than claiming
      // the viewer can't read the workspace.
      let { canRead } = await new CanReadRealmTool(tools).execute({
        realmIdentifier: realmURL,
      });
      if (!canRead) {
        states.set(key, 'unknown');
        return;
      }
      // A `HEAD` answers whether the file is there without sending the
      // file's contents.
      let source = await new AuthedFetchTool(tools).execute({
        url,
        method: 'HEAD',
        acceptHeader: SOURCE_MIME_TYPE,
      });
      states.set(
        key,
        source.ok ? 'found' : (savedFileStateOf(source.status) ?? 'unknown'),
      );
    } catch {
      states.set(key, 'unknown');
    }
  }

  // Whether a `.json` file holds a card instance, which answers as a card at
  // the card's URL; a JSON file that holds no card instance doesn't. Asked
  // only when the viewer opens the file, since reading a card costs the
  // workspace more than the `HEAD` the row checks with.
  private async holdsCard(tools: Tools, cardURL: URL) {
    try {
      let card = await new AuthedFetchTool(tools).execute({
        url: cardURL.href,
        acceptHeader: CARD_MIME_TYPE,
      });
      return card.ok;
    } catch {
      return false;
    }
  }

  // A card instance opens as the card, through the host's own way of
  // showing a card, so the card opens where the viewer is: on the stack in
  // interact mode, or in code mode's preview. Any other file opens in code
  // mode at the file.
  open = async () => {
    let url = this.url;
    let tools = this.args.tools;
    if (!url || !tools || this.opening) {
      return;
    }
    this.opening = true;
    this.openFailed = false;
    try {
      let viewCard = this.cardCrudFunctions?.viewCard;
      let cardURL = this.cardURL;
      if (viewCard && cardURL && (await this.holdsCard(tools, cardURL))) {
        viewCard(cardURL, 'isolated');
        return;
      }
      await new ShowFileTool(tools).execute({ fileIdentifier: url });
    } catch (error) {
      console.error('The Writes tab could not open a saved file', error);
      if (!this.isDestroying && !this.isDestroyed) {
        this.openFailed = true;
      }
    } finally {
      if (!this.isDestroying && !this.isDestroyed) {
        this.opening = false;
      }
    }
  };

  <template>
    <tr
      data-test-automation-run-saved={{@path}}
      data-test-automation-run-saved-state={{this.state}}
    >
      <td class='saved-file__path'>
        {{#if (eq this.state 'gone')}}
          <BrokenLink @label={{@path}} data-test-automation-run-saved-gone />
        {{else}}
          <Token @value={{@path}} @wrap={{true}} />
        {{/if}}
      </td>
      <td class='saved-file__action'>
        {{#if this.opens}}
          <Button
            @appearance='plain'
            @size='s'
            @busy={{this.opening}}
            aria-label={{concat 'Open ' @path}}
            {{on 'click' this.open}}
            data-test-automation-run-saved-open={{@path}}
          >Open</Button>
          {{#if this.openFailed}}
            <span
              class='saved-file__note'
              role='status'
              data-test-automation-run-saved-open-failed
            >Code mode couldn’t open the file.</span>
          {{/if}}
        {{else if (eq this.state 'gone')}}
          <span class='saved-file__note'>The workspace no longer has the file.</span>
        {{else if (eq this.state 'unreadable')}}
          <span class='saved-file__note'>The workspace doesn’t let you read the
            file.</span>
        {{/if}}
      </td>
    </tr>
    <style scoped>
      /* The path, the Open button and the note line up on one line, as in
         the Staged table. */
      td {
        vertical-align: middle;
      }
      .saved-file__path {
        min-width: 0;
        overflow-wrap: break-word;
      }
      .saved-file__action {
        text-align: end;
      }
      .saved-file__note {
        display: block;
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
    </style>
  </template>
}

class RunDetail extends GlimmerComponent<{
  Args: {
    run: ListedRun;
    realm: string | undefined;
    // The automation card's id, whose storage the run adds to.
    automation: string | undefined;
    // The per-run limits the automation sets, which the Limits tab measures
    // the run against.
    caps: AutomationCaps | undefined;
    tools: Tools | undefined;
    // The automation's run before this one, whose milestone times the
    // milestones read against.
    previous: LastRun | undefined;
    // Opens another run of the automation: the Preview that replaced the
    // files this Preview staged.
    showRun?: (runId: string) => void;
    // When the run list was last read.
    now?: Date;
    // Whether the card turns on batched AI, which a Preview's callout
    // mentions.
    batchedAI?: boolean;
  };
}> {
  // A row's run is the same run for as long as the row is open.
  private runId = this.args.run.id;
  // A Preview is a run whose row has `dry_run` set, which the run list reads
  // as `startedBy` 'preview' and the run's report as `dryRun`. A Preview and
  // a Run now share the trigger `manual`, so the trigger never tells them
  // apart.
  // The person the run charges, as the middle of a sentence names the person.
  get payer() {
    let { run } = this.args;
    if (run.viewerIsActsAs) {
      return 'you';
    }
    return run.actsAs ?? 'a person who shares no workspace with you';
  }
  get isPreview() {
    return this.report?.dryRun ?? this.args.run.startedBy === 'preview';
  }
  // The Preview that replaced the files this Preview staged.
  get replacedBy() {
    return this.report?.dryRun
      ? this.report.writes.stagedReplacedBy
      : undefined;
  }
  showReplacement = () => {
    let runId = this.replacedBy;
    if (runId) {
      this.args.showRun?.(runId);
    }
  };
  @tracked tab = 'log';
  // The staged files whose contents show, by each file's key: its
  // workspace and path, since two workspaces can hold the same path.
  @tracked shownFiles: string[] = [];
  isShown = (key: string) => this.shownFiles.includes(key);
  toggleShown = (key: string) => {
    this.shownFiles = this.isShown(key)
      ? this.shownFiles.filter((shown) => shown !== key)
      : [...this.shownFiles, key];
  };
  // The automation's own workspace, as the server names a workspace in a
  // run's report: its URL, ending in a slash.
  get ownRealmURL(): string | undefined {
    let realm = this.args.realm;
    return realm && !realm.endsWith('/') ? `${realm}/` : realm;
  }
  // The Preview's staged files, by workspace.
  get stagedGroups(): StagedRealmGroup[] {
    return stagedByRealm(this.report?.writes.staged ?? []);
  }
  // Whether the files span more than the automation's own workspace, so
  // each workspace's files show under the workspace's name.
  get stagedInOtherRealms() {
    return this.stagedGroups.some((group) => group.realm !== undefined);
  }
  // The files the run saved, by workspace, in the order Boxel saved them:
  // the other workspaces, then the automation's own workspace.
  get savedGroups(): { realm: string | undefined; paths: string[] }[] {
    let writes = this.report?.writes;
    if (!writes) {
      return [];
    }
    return [
      ...(writes.committedRealms ?? []).map(({ realm, paths }) => ({
        realm,
        paths,
      })),
      ...(writes.committed?.length
        ? [{ realm: undefined, paths: writes.committed }]
        : []),
    ].filter((group) => group.paths.length > 0);
  }
  get savedInOtherRealms() {
    return (this.report?.writes.committedRealms ?? []).length > 0;
  }
  // The URL of the workspace a group of saved files is in: the other
  // workspace the group names, or the automation's own workspace.
  savedRealmURL = (realm: string | undefined) => realm ?? this.ownRealmURL;
  // What each saved file is now, by workspace URL and path, kept for as
  // long as the run's detail is open so the rows don't ask again.
  savedFileStates = new TrackedMap<string, SavedFileState>();
  // The least severe level the log shows; every more severe level shows too.
  @tracked leastLevel: RunLogLevel = 'log';
  get levels(): RunLogLevel[] {
    return levelsFrom(this.leastLevel);
  }
  @tracked shownLineCount = SHOWN_LOG_LINES;

  private reportResource = automationRunReport(this, () => ({
    realm: this.args.realm,
    automation: this.args.automation,
    runId: this.runId,
    tools: this.args.tools,
  }));
  private logResource = automationRunLog(this, () => ({
    realm: this.args.realm,
    runId: this.runId,
    tools: this.args.tools,
    levels: this.levels,
    onProgress: () => {
      this.reportResource.current.reread();
      this.storageResource.current.reread();
    },
  }));
  private storageResource = automationStorage(this, () => ({
    realm: this.args.realm,
    automation: this.args.automation,
    tools: this.args.tools,
  }));

  get report() {
    return this.reportResource.current.state.report;
  }
  // Why the run's details didn't read, while no earlier read shows them.
  get reportFailure() {
    return this.report ? undefined : this.reportResource.current.state.failure;
  }
  get log() {
    return this.logResource.current;
  }
  get steps() {
    return runStepRows(this.args.run, this.report);
  }
  // Once the run reaches its commit the script is over, so every milestone
  // the script reached is finished. The commit's own step says how the run
  // ended, which the server's milestones would otherwise also pin on the
  // last milestone.
  get milestoneRows() {
    let { milestones, step } = this.args.run;
    if (!milestones) {
      return [];
    }
    return runMilestoneRows(
      step === 'commit'
        ? { ...milestones, state: 'complete', failedIn: null, current: null }
        : milestones,
      this.args.previous,
      this.sinceRead,
    );
  }
  // Whether the run is in a milestone whose time still counts. Once the run
  // reaches its commit, the script is over.
  get counting() {
    let { milestones, step } = this.args.run;
    return step !== 'commit' && inOpenMilestone(milestones);
  }
  // Whether a batch of the run's AI requests is waiting with its deadline
  // ahead, so the batch's time left counts down. A run can wait on a batch
  // outside any milestone, when its script marked none. A run whose next
  // pass is queued no longer waits on its batch.
  get batchDue() {
    if (this.args.run.state === 'pending') {
      return false;
    }
    let at = now();
    return (this.report?.batches ?? []).some(
      (batch) => batch.outcome === 'waiting' && Date.parse(batch.deadline) > at,
    );
  }
  // Whether the run is in a pass whose script is running, so the time its
  // time limit counted grows.
  get passCounting() {
    return Boolean(this.report?.timings.countingSince);
  }
  // Counts the time of the milestone the run is in, a waiting batch's time
  // left, and the running pass's share of the time limit.
  private clock = liveClock(
    this,
    () => this.counting || this.batchDue || this.passCounting,
  );
  // How long ago the run list read the run, on the clock. Reads the clock
  // whether or not anything counts, so the clock notices the run stop and
  // stops its timer.
  get sinceListRead() {
    let { now } = this.args;
    return now ? this.clock.since(now.getTime()) : 0;
  }
  get sinceRead() {
    let since = this.sinceListRead;
    return this.counting ? since : 0;
  }
  // The instant a batch's time left and a running pass's time count from:
  // the run list's read, moved on by the clock while the run is in a
  // milestone, a batch waits, or a pass's script runs.
  get liveNow() {
    let { now } = this.args;
    let since = this.sinceListRead;
    return now && (this.counting || this.batchDue || this.passCounting)
      ? new Date(now.getTime() + since)
      : now;
  }
  // One serial timeline: admission, then the script's milestones in the
  // order the script runs them (the ones ahead included), then the steps
  // after the script. The script shows as a step of its own only when the
  // run has no milestones to stand for the script.
  get timelineRows(): MilestoneRow[] {
    let milestones = this.milestoneRows;
    let rows = rowsWithBatches(
      this.steps.flatMap((row) =>
        row.id === 'script' && milestones.length > 0 ? milestones : [row],
      ),
      this.report,
      this.args.run.state === 'pending',
    );
    // An ended run says when the run ended, and how long the run took from
    // start to finish, on the row where the run ended.
    let { run } = this.args;
    if (run.finishedAt) {
      let last = -1;
      rows.forEach((row, index) => {
        if (row.state !== 'not-started' && row.badge !== 'Skipped') {
          last = index;
        }
      });
      if (last >= 0) {
        let took = msBetween(run.startedAt, run.finishedAt);
        let end = `${run.state === 'complete' ? 'Finished' : 'Ended'} ${runClock(
          run.finishedAt,
        )}${took === undefined ? '' : ` · ${durationText(took)} in all`}`;
        let row = rows[last];
        rows[last] = {
          ...row,
          detail: row.detail ? `${row.detail} · ${end}` : end,
        };
      }
    }
    return rows;
  }
  // The viewer's own time zone, which every time of the run reads in.
  get timeZone() {
    return Intl.DateTimeFormat().resolvedOptions().timeZone;
  }
  get running() {
    return runUnended(this.args.run.state);
  }
  get tabs() {
    return [
      { value: 'log', label: 'Log' },
      { value: 'calls', label: 'Calls' },
      { value: 'writes', label: 'Writes' },
      { value: 'cost', label: 'Cost' },
      { value: 'limits', label: 'Limits' },
    ];
  }
  showTab = (tab: string) => (this.tab = tab);

  // Each level's count. The report counts only the lines that store a level,
  // while the log's level filter reads a line with no level (a milestone, a
  // task, most of Boxel's own lines) as info, so info is every line the
  // other levels don't count.
  get levelOptions() {
    let log = this.report?.log;
    let counts: Partial<Record<RunLogLevel, number>> = {};
    if (log) {
      let { byLevel } = log;
      counts = {
        log: byLevel.log ?? 0,
        warn: byLevel.warn ?? 0,
        error: byLevel.error ?? 0,
      };
      counts.info = Math.max(
        log.lines - counts.log! - counts.warn! - counts.error!,
        0,
      );
    }
    // Each option counts the lines the option shows: its level and every
    // more severe one.
    return LOG_LEVELS.map(({ value, label }) => {
      let n = log
        ? levelsFrom(value).reduce(
            (sum, level) => sum + (counts[level] ?? 0),
            0,
          )
        : undefined;
      return {
        value,
        label: n === undefined ? label : `${label} (${tally(n)})`,
      };
    });
  }
  showLevels = (value: string) => {
    this.leastLevel = value as RunLogLevel;
    this.shownLineCount = SHOWN_LOG_LINES;
  };
  // While the run is still going, the log follows its newest line, unless
  // the reader has scrolled up from the end. A finished log opens at its
  // first line.
  private logAtEnd = true;
  followLog = modifier((element: HTMLElement, [, live]: [number, boolean]) => {
    let atEnd = () =>
      element.scrollHeight - element.clientHeight - element.scrollTop < 8;
    let onScroll = () => {
      this.logAtEnd = atEnd();
    };
    element.addEventListener('scroll', onScroll, { passive: true });
    if (live && this.logAtEnd) {
      element.scrollTop = element.scrollHeight;
    }
    return () => element.removeEventListener('scroll', onScroll);
  });
  get logLive() {
    return runUnended(this.log.runState);
  }
  get shownLines(): RunLogLine[] {
    return this.log.lines.slice(-this.shownLineCount);
  }
  get earlierLines() {
    return Math.min(
      Math.max(this.log.lines.length - this.shownLineCount, 0),
      EARLIER_LOG_LINES,
    );
  }
  get earlierLinesLabel() {
    let n = this.earlierLines;
    return `Show ${tally(n)} earlier ${n === 1 ? 'line' : 'lines'}`;
  }
  showEarlierLines = () => (this.shownLineCount += EARLIER_LOG_LINES);
  get droppedSentence() {
    let n = this.log.dropped;
    return `Boxel didn’t keep ${tally(n)} more ${
      n === 1 ? 'line' : 'lines'
    }: a run’s log holds at most 10,000 lines and 5,000,000 characters.`;
  }
  lineTime = (line: RunLogLine) => runClock(line.at);
  lineLook = (line: RunLogLine) => LEVEL_LOOKS[line.level ?? 'info'];
  lineSource = (line: RunLogLine) =>
    line.source === 'script' ? 'Script' : 'Boxel';
  lineNumber = (line: RunLogLine) =>
    line.scriptLine === undefined ? undefined : `line ${line.scriptLine}`;

  // A call's time, to the millisecond below a second, since most calls
  // take less than one.
  callTime = (ms: number | undefined) =>
    ms === undefined
      ? '—'
      : ms < 1000
        ? `${Math.round(ms)} ms`
        : durationText(ms);
  callStatus = (call: RunCallApiCall): { label: string; tone: RunTone } =>
    call.status !== undefined
      ? {
          label: String(call.status),
          tone: call.status < 400 ? 'success' : 'danger',
        }
      : {
          label: call.code === 'failed' ? 'Failed' : 'Refused',
          tone: 'danger',
        };
  tokens = (call: RunResolveCall) =>
    call.inputTokens === undefined && call.outputTokens === undefined
      ? '—'
      : `${tally(call.inputTokens ?? 0)} in · ${tally(call.outputTokens ?? 0)} out`;
  resolveStatus = (call: RunResolveCall): { label: string; tone: RunTone } =>
    call.status === undefined
      ? { label: 'No answer', tone: 'danger' }
      : {
          label: String(call.status),
          tone: call.status < 400 ? 'success' : 'danger',
        };

  // How long Boxel keeps a complete Preview's files, while Boxel keeps them.
  get stagedKeptSentence() {
    let until = this.report?.writes.stagedKeptUntil;
    return until && this.report?.writes.staged?.length
      ? `Boxel keeps these files until ${readableDate(new Date(until))}, or until a realm administrator turns off the automation, whichever comes first. A Preview stores nothing in the workspace.`
      : undefined;
  }
  get writesSentence() {
    let report = this.report;
    if (!report) {
      return undefined;
    }
    let { writes, dryRun, state } = report;
    if (dryRun) {
      if (runUnended(state)) {
        return 'A Preview stages the files the script writes, and keeps the files once the Preview completes. A Preview saves nothing to the workspace.';
      }
      if (state !== 'complete') {
        return 'The Preview ended before completing, so Boxel kept none of the files the script staged.';
      }
      if (writes.stagedReplacedBy) {
        return 'A later Preview of the automation replaced the files the Preview staged, and Boxel keeps only the later Preview’s files.';
      }
      if (writes.stagedDropped) {
        let on = readableDate(new Date(writes.stagedDropped.at));
        return writes.stagedDropped.reason === 'turned-off'
          ? `Boxel dropped the files this Preview staged on ${on}, when Boxel turned off the automation.`
          : `Boxel dropped the files this Preview staged on ${on}: Boxel keeps a Preview’s files for 5 days.`;
      }
      if (!writes.staged?.length) {
        return 'The script staged no files.';
      }
      let files = `${tally(writes.staged.length)} ${
        writes.staged.length === 1 ? 'file' : 'files'
      }`;
      let workspaces = stagedByRealm(writes.staged).length;
      return workspaces > 1
        ? `The Preview staged ${files} in ${tally(workspaces)} workspaces, and saved nothing to any workspace.`
        : `The Preview staged ${files}, and saved nothing to the workspace.`;
    }
    let pendingRealms = writes.pendingRealms ?? [];
    if (pendingRealms.length > 0) {
      let saved = (writes.committedRealms ?? []).map(({ realm }) => realm);
      return `${
        saved.length > 0
          ? `Boxel saved the run’s changes in ${listed(saved)}, and keeps`
          : 'Boxel keeps'
      } saving the run’s changes in ${listed(
        pendingRealms.map((realm) =>
          realm === this.ownRealmURL ? 'the automation’s own workspace' : realm,
        ),
      )} until every workspace has the changes.`;
    }
    let otherSaved = writes.committedRealms ?? [];
    // A log that dropped the save lines at its cap names no paths; the
    // count below still holds.
    if (
      otherSaved.length > 0 &&
      report.timings?.committedAt &&
      this.savedGroups.length > 0
    ) {
      let workspaces = this.savedGroups.length;
      return `The run saved ${tally(writes.count)} ${
        writes.count === 1 ? 'file' : 'files'
      } to ${
        workspaces === 1
          ? listed(otherSaved.map(({ realm }) => realm))
          : `${tally(workspaces)} workspaces`
      }.`;
    }
    if (writes.committed) {
      return `The run saved ${tally(writes.count)} ${
        writes.count === 1 ? 'file' : 'files'
      } to the workspace.`;
    }
    if (writes.count > 0) {
      return `The run saved ${tally(writes.count)} ${
        writes.count === 1 ? 'file' : 'files'
      } to the workspace. The run’s log reached the log’s limit before the log named the files.`;
    }
    return state === 'complete'
      ? 'The run saved no files.'
      : runUnended(state)
        ? 'The run saves the files the script writes once the script finishes.'
        : 'The run saved no files: the run ended before the commit.';
  }

  get storage() {
    return this.storageResource.current.state.value;
  }
  // The run's charges as a receipt: one line per kind of charge, and a
  // total that is the sum of the lines, so the total reads as their sum.
  // Every figure is whole credits (`wholeShares`).
  get receiptColumns(): StatementColumn[] {
    return [
      { key: 'charge', label: 'Charge' },
      {
        key: 'credits',
        label: 'Boxel Credits',
        kind: 'number',
        digits: 0,
        width: '8rem',
      },
    ];
  }
  // A batched AI line whose batch Boxel hasn't charged for yet reads as
  // pending, with no figure, so the line never reads as a settled 0.
  get receiptLines(): {
    key: string;
    label: string;
    credits: number | undefined;
    pending?: boolean;
  }[] {
    let byKind = this.report?.cost.creditsByKind ?? {};
    let batches = this.report?.batches ?? [];
    let pending = this.pendingBatches.length;
    let lines = CREDIT_KINDS.map(({ kind, label }) => {
      if (kind !== 'batched_ai' || pending === 0) {
        return { key: kind, label, credits: byKind[kind] ?? 0 };
      }
      let charged = byKind[kind];
      return {
        key: kind,
        label:
          pending === batches.length
            ? `${label} (pending)`
            : `${label} (${this.plural(pending, 'Batched AI charge', 'Batched AI charges')} pending)`,
        credits: charged ? charged : undefined,
        pending: true,
      };
    });
    let named = new Set(CREDIT_KINDS.map(({ kind }) => kind));
    let other = Object.entries(byKind)
      .filter(([kind]) => !named.has(kind))
      .reduce((sum, [, credits]) => sum + credits, 0);
    if (other) {
      lines.push({ key: 'other', label: 'Other charges', credits: other });
    }
    return lines;
  }
  get receiptRows(): StatementRow[] {
    let lines = this.receiptLines;
    let whole = wholeShares(lines.map(({ credits }) => credits ?? 0));
    let total = whole.reduce((sum, credits) => sum + credits, 0);
    return [
      ...lines.map(({ key, label, credits, pending }, i) => ({
        key,
        cells: {
          charge: label,
          credits: credits === undefined ? undefined : whole[i],
        },
        data: {
          testAutomationRunCharge: key,
          testAutomationRunChargePending: pending,
        },
      })),
      {
        key: 'total',
        role: 'total' as const,
        cells: {
          charge: this.pendingBatches.length
            ? 'Total charged so far'
            : 'Total charged for the run',
          credits: total,
        },
        data: { testAutomationRunCharge: 'total' },
      },
    ];
  }
  // What the run adds to the automation's storage: the files the run created
  // that still exist, and their size on disk and in the index.
  get runStorage() {
    let files = (this.storage?.files ?? []).filter(
      (file) => file.run === this.args.run.id,
    );
    return {
      count: files.length,
      bytes: files.reduce(
        (sum, file) => sum + file.fileBytes + file.indexBytes,
        0,
      ),
    };
  }
  get storageBytes() {
    let storage = this.storage;
    return storage ? storage.fileBytes + storage.indexBytes : 0;
  }
  // A day of storage for every file the automation's runs keep, margin
  // included, as the server prices the daily storage charge.
  get dailyStorageCredits() {
    let credits = this.storage?.dailyCredits;
    return credits == null ? undefined : creditsADay(credits);
  }
  // Rounded up, as a hold is the most the answers can cost.
  get heldCredits() {
    let held = this.report?.cost.aiCreditsReserved ?? 0;
    return held > 0 ? creditsPhrase(held, { roundUp: true }) : undefined;
  }
  // The batches of AI requests the run submitted that Boxel hasn't charged
  // for yet, which the receipt leaves out.
  get pendingBatches() {
    return (this.report?.batches ?? []).filter(
      (batch) => batch.cost.kind === 'pending',
    );
  }
  get pendingBatchesSentence() {
    let n = this.pendingBatches.length;
    if (n === 0) {
      return undefined;
    }
    let requests = this.pendingBatches.reduce(
      (sum, batch) => sum + batch.requestCount,
      0,
    );
    return `The cost of the ${n === 1 ? 'batch' : `${tally(n)} batches`} of ${this.plural(
      requests,
      'batched AI request',
      'batched AI requests',
    )} the run submitted is pending. Boxel charges for a batch once the AI provider reports what the batch cost, and the charge then shows on the receipt.`;
  }
  plural = (n: number, one: string, many: string) =>
    `${tally(n)} ${n === 1 ? one : many}`;
  // What the run adds to the automation's storage, what the automation's
  // runs keep in all, and what a day of that storage costs.
  get storageSentence() {
    let storage = this.storage;
    if (!storage) {
      return 'Boxel is reading the automation’s storage.';
    }
    let { count, bytes: runBytes } = this.runStorage;
    let sentences = [
      count === 1
        ? `The run saved 1 file (${bytes(runBytes)}) that still exists.`
        : count > 1
          ? `The run saved ${count} files (${bytes(runBytes)}) that still exist.`
          : 'The run added no files the automation keeps.',
      `The automation’s runs keep ${this.plural(
        storage.files.length,
        'file',
        'files',
      )} in all (${bytes(this.storageBytes)}).`,
    ];
    if (this.dailyStorageCredits) {
      sentences.push(
        `A day of storage for those files costs ${this.dailyStorageCredits}.`,
      );
    }
    return sentences.join(' ');
  }
  // Whether the run sent batched AI and the server reports the time its time
  // limit counted, so the Run time limit leaves the run's wait for the
  // batches out of what the run took from start to finish.
  get waitLeftOutOfRunTime(): boolean {
    let report = this.report;
    return Boolean(
      report &&
      typeof report.timings.countedMs === 'number' &&
      report.batches?.length,
    );
  }
  // How far the run went toward each per-run limit the run was held to, in
  // the order the card's limits list them: the limits the report says the
  // run was held to (`heldCaps`), so a limit edited after the run doesn't
  // change how the run reads, or the limits the card sets for a run the
  // report has none for. A limit the card leaves unset reads as no limit; a
  // limit of 0 allows none of that use.
  get limitRows(): {
    key: string;
    label: string;
    text: string;
    value: number;
    max: number;
    hue: string | undefined;
    reached: boolean;
  }[] {
    let report = this.report;
    if (!report) {
      return [];
    }
    let { cost, timings } = report;
    let caps = report.heldCaps ?? this.args.caps;
    // The time the run's time limit counted, not a wait for batched AI, with
    // the running pass's time so far on the view's clock. A server that
    // doesn't report it leaves only the run's time from start to finish.
    let at = this.liveNow?.getTime() ?? now();
    let ranMs =
      typeof timings.countedMs === 'number'
        ? timings.countedMs +
          (timings.countingSince
            ? Math.max(0, at - Date.parse(timings.countingSince))
            : 0)
        : (timings.runMs ??
          (this.args.run.startedAt
            ? at - Date.parse(this.args.run.startedAt)
            : 0));
    let used: Record<string, number> = {
      callApiCalls: cost.callApiCalls,
      responseBytes: cost.callApiResponseBytes,
      writes: cost.writes,
      resolveCalls: cost.resolveCalls,
      aiCredits: cost.aiCreditsSpent,
      seconds: Math.round(ranMs / 1000),
    };
    let show = (key: string, n: number) =>
      key === 'responseBytes'
        ? bytes(n)
        : key === 'seconds'
          ? durationText(n * 1000)
          : key === 'aiCredits'
            ? `${spentCredits(n)} ${n === 1 ? 'credit' : 'credits'}`
            : tally(n);
    return RUN_LIMITS.map(({ key, label }) => {
      let n = used[key] ?? 0;
      let cap = caps?.[key as keyof RunLimits] as number | null | undefined;
      let limited = typeof cap === 'number';
      let limit = limited ? (cap as number) : 0;
      let share = limit > 0 ? n / limit : n > 0 ? 1 : 0;
      let reached = limited && n >= limit && (limit > 0 || n > 0);
      return {
        key,
        label,
        text: !limited
          ? `${show(key, n)}, no limit set`
          : limit === 0
            ? n > 0
              ? `${show(key, n)} of none allowed`
              : 'None allowed'
            : `${key === 'aiCredits' ? spentCredits(n) : show(key, n)} of ${show(
                key,
                limit,
              )}`,
        value: limit > 0 ? Math.min(n, limit) : reached ? 1 : 0,
        max: limit > 0 ? limit : 1,
        hue: reached
          ? 'var(--destructive)'
          : limited && share >= LIMIT_NEAR_SHARE
            ? 'var(--warning)'
            : undefined,
        reached,
      };
    });
  }

  <template>
    <div
      class='run-detail'
      {{this.clock.watch}}
      data-test-automation-run-timeline={{@run.id}}
    >
      {{#if this.isPreview}}
        <div class='run-detail__preview' data-test-automation-run-preview>
          <Chip
            @label='Preview'
            @tone='info'
            @appearance='soft'
            data-test-automation-run-preview-badge
          />
          <p>A Preview saves nothing to the workspace.</p>
        </div>
        <PreviewOutsideCalls
          @tone='info'
          @payer={{this.payer}}
          @batchedAI={{@batchedAI}}
        />
      {{/if}}
      <p class='run-detail__note' data-test-automation-run-time-zone>
        All times are in the local time zone,
        {{this.timeZone}}.
      </p>
      <div data-test-automation-run-milestones>
        <MilestoneTimeline
          @rows={{this.timelineRows}}
          @label='Timeline of the run'
          @now={{this.liveNow}}
        />
      </div>

      {{#if (eq this.reportFailure 'refused')}}
        <Callout
          @tone='warning'
          @title='Only a realm administrator can read the run’s details'
          data-test-automation-run-report-failed='refused'
        />
      {{else if this.reportFailure}}
        <Callout
          @tone='warning'
          @title='Boxel couldn’t read the run’s details'
          data-test-automation-run-report-failed='unreachable'
        >
          Boxel tries again every few seconds.
        </Callout>
      {{/if}}

      <Tabs
        @options={{this.tabs}}
        @value={{this.tab}}
        @onValueChange={{this.showTab}}
        data-test-automation-run-tabs
      >
        <:default as |tab|>
          {{#if (eq tab 'log')}}
            <div class='run-detail__panel' data-test-automation-run-log>
              <div class='run-detail__levels'>
                <SegmentedControl
                  @label='Lines to show'
                  @options={{this.levelOptions}}
                  @value={{this.leastLevel}}
                  @onValueChange={{this.showLevels}}
                  data-test-automation-run-log-levels
                />
                <span class='run-detail__note'>Each level includes the more
                  severe ones.</span>
              </div>
              {{#if this.log.dropped}}
                <p
                  class='run-detail__note'
                  data-test-automation-run-log-dropped
                >
                  {{this.droppedSentence}}
                </p>
              {{/if}}
              {{#if (eq this.log.failure 'refused')}}
                <Callout
                  @tone='warning'
                  @title='Only a realm administrator can read the run’s log'
                  data-test-automation-run-log-failed='refused'
                />
              {{else if this.log.failure}}
                <Callout
                  @tone='warning'
                  @title='Boxel couldn’t read the run’s log'
                  data-test-automation-run-log-failed='unreachable'
                >
                  Boxel tries again every few seconds.
                </Callout>
              {{/if}}
              {{#if this.shownLines.length}}
                {{#if this.earlierLines}}
                  <Button
                    @appearance='link'
                    @size='s'
                    data-test-automation-run-log-earlier
                    {{on 'click' this.showEarlierLines}}
                  >{{this.earlierLinesLabel}}</Button>
                {{/if}}
                <Table
                  class='run-detail__log-scroll'
                  @label='Lines of the run’s log'
                  @striped={{false}}
                  {{this.followLog this.shownLines.length this.logLive}}
                  data-test-automation-run-log-scroll
                >
                  <:head>
                    <tr>
                      <th scope='col'>Time</th>
                      <th scope='col'>Level</th>
                      <th scope='col'>From</th>
                      <th scope='col'>Message</th>
                    </tr>
                  </:head>
                  <:body>
                    {{#each this.shownLines as |line|}}
                      {{#let (this.lineLook line) as |look|}}
                        <tr
                          data-test-automation-run-log-line={{line.seq}}
                          data-test-automation-run-log-level={{look.label}}
                        >
                          <td class='run-detail__time'>{{this.lineTime
                              line
                            }}</td>
                          <td>
                            <Chip
                              @label={{look.label}}
                              @tone={{look.tone}}
                              @appearance='plain'
                            />
                          </td>
                          <td>{{this.lineSource line}}</td>
                          <td class='run-detail__message'>
                            {{line.message}}
                            {{#let (this.lineNumber line) as |number|}}
                              {{#if number}}
                                <Token @value={{number}} />
                              {{/if}}
                            {{/let}}
                          </td>
                        </tr>
                      {{/let}}
                    {{/each}}
                  </:body>
                </Table>
              {{else if this.log.failure}}
                {{! The callout above says why no line shows. }}
              {{else if this.log.loading}}
                <LoadingState @label='Loading the log' />
              {{else}}
                <EmptyState
                  @size='s'
                  @texture={{false}}
                  @title='No lines'
                  @message={{if
                    this.running
                    'The run hasn’t written a line at this level yet.'
                    'The run wrote no lines at this level.'
                  }}
                  data-test-automation-run-log-empty
                />
              {{/if}}
            </div>
          {{else if (eq tab 'calls')}}
            <div class='run-detail__panel' data-test-automation-run-calls>
              {{#if this.report}}
                <h4 class='run-detail__heading'>Outside service calls</h4>
                {{#if this.report.callApiCalls.length}}
                  <Table
                    @label='Outside service calls of the run'
                    @striped={{false}}
                  >
                    <:head>
                      <tr>
                        <th scope='col'>Operation</th>
                        <th scope='col'>Status</th>
                        <th scope='col'>Time</th>
                        <th scope='col'>Size</th>
                      </tr>
                    </:head>
                    <:body>
                      {{#each this.report.callApiCalls as |call|}}
                        {{#let (this.callStatus call) as |status|}}
                          <tr data-test-automation-run-call={{call.seq}}>
                            <td class='run-detail__message'>
                              {{operationTitle call.operation}}
                              {{#if call.destination}}
                                <Token
                                  @value='{{call.method}} {{call.destination}}'
                                  @wrap={{true}}
                                />
                              {{/if}}
                            </td>
                            <td>
                              <Chip
                                @label={{status.label}}
                                @tone={{status.tone}}
                                @appearance='plain'
                              />
                            </td>
                            <td class='run-detail__time'>{{this.callTime
                                call.ms
                              }}</td>
                            <td>
                              {{#if call.bytes}}
                                <FormatBytes
                                  @value={{call.bytes}}
                                  @base='decimal'
                                />
                              {{else}}
                                —
                              {{/if}}
                            </td>
                          </tr>
                        {{/let}}
                      {{/each}}
                    </:body>
                  </Table>
                {{else}}
                  <EmptyState
                    @size='s'
                    @texture={{false}}
                    @title='No outside service calls'
                    @message='The script called no outside service.'
                    data-test-automation-run-no-calls
                  />
                {{/if}}
                <h4 class='run-detail__heading'>AI requests</h4>
                {{#if this.report.resolveCalls.length}}
                  <Table @label='AI requests of the run' @striped={{false}}>
                    <:head>
                      <tr>
                        <th scope='col'>Model</th>
                        <th scope='col'>Status</th>
                        <th scope='col'>Tokens</th>
                        <th scope='col'>Time</th>
                      </tr>
                    </:head>
                    <:body>
                      {{#each this.report.resolveCalls as |call|}}
                        {{#let (this.resolveStatus call) as |status|}}
                          <tr data-test-automation-run-resolve={{call.seq}}>
                            <td class='run-detail__message'>
                              {{#if call.model}}
                                <Token @value={{call.model}} @wrap={{true}} />
                              {{else}}
                                —
                              {{/if}}
                            </td>
                            <td>
                              <Chip
                                @label={{status.label}}
                                @tone={{status.tone}}
                                @appearance='plain'
                              />
                            </td>
                            <td
                              class='run-detail__time'
                              data-test-automation-run-resolve-tokens
                            >{{this.tokens call}}</td>
                            <td class='run-detail__time'>{{this.callTime
                                call.ms
                              }}</td>
                          </tr>
                        {{/let}}
                      {{/each}}
                    </:body>
                  </Table>
                {{else}}
                  <EmptyState
                    @size='s'
                    @texture={{false}}
                    @title='No AI requests'
                    @message='The script made no AI requests.'
                    data-test-automation-run-no-resolves
                  />
                {{/if}}
              {{else if this.reportFailure}}
                {{! The callout above says Boxel couldn't read the run. }}
              {{else}}
                <LoadingState @label='Loading the calls' />
              {{/if}}
            </div>
          {{else if (eq tab 'writes')}}
            <div class='run-detail__panel' data-test-automation-run-writes>
              {{#if this.report}}
                <p data-test-automation-run-writes-sentence>
                  {{this.writesSentence}}
                </p>
                {{#if this.replacedBy}}
                  <Button
                    class='run-detail__replacement'
                    @appearance='link'
                    @size='s'
                    {{on 'click' this.showReplacement}}
                    data-test-automation-run-staged-replaced-by={{this.replacedBy}}
                  >Show the later Preview</Button>
                {{/if}}
                {{#if this.stagedKeptSentence}}
                  <p
                    class='run-detail__note'
                    data-test-automation-run-staged-kept
                  >{{this.stagedKeptSentence}}</p>
                {{/if}}
                {{#each this.stagedGroups as |group|}}
                  <section
                    class='run-detail__realm-files'
                    data-test-automation-run-staged-realm={{if
                      group.realm
                      group.realm
                      'own'
                    }}
                  >
                    {{#if this.stagedInOtherRealms}}
                      <h4
                        class='run-detail__heading run-detail__realm-heading'
                      >{{if
                          group.realm
                          group.realm
                          'The automation’s own workspace'
                        }}</h4>
                    {{/if}}
                    <Table
                      @label={{if
                        group.realm
                        (concat 'Files the Preview staged in ' group.realm)
                        'Files the Preview staged'
                      }}
                      @striped={{false}}
                    >
                      <:head>
                        <tr>
                          <th scope='col'>File</th>
                          <th scope='col'>Size</th>
                          <th scope='col'><VisuallyHidden
                            >Contents</VisuallyHidden></th>
                        </tr>
                      </:head>
                      <:body>
                        {{#each group.files as |file|}}
                          <tr
                            class='run-detail__staged'
                            data-test-automation-run-staged={{file.path}}
                          >
                            <td class='run-detail__message'><Token
                                @value={{file.path}}
                                @wrap={{true}}
                              /></td>
                            <td><FormatBytes
                                @value={{file.size}}
                                @base='decimal'
                              /></td>
                            <td class='run-detail__show'>
                              <Button
                                @appearance='plain'
                                @size='s'
                                aria-expanded={{if
                                  (this.isShown file.key)
                                  'true'
                                  'false'
                                }}
                                {{on 'click' (fn this.toggleShown file.key)}}
                                data-test-automation-run-staged-toggle={{file.path}}
                              >{{if
                                  (this.isShown file.key)
                                  'Hide'
                                  'Show'
                                }}</Button>
                            </td>
                          </tr>
                          {{#if (this.isShown file.key)}}
                            <tr>
                              <td colspan='3'>
                                <StagedFile
                                  @path={{file.path}}
                                  @runId={{this.runId}}
                                  @realm={{@realm}}
                                  @stagedRealm={{file.realm}}
                                  @tools={{@tools}}
                                />
                              </td>
                            </tr>
                          {{/if}}
                        {{/each}}
                      </:body>
                    </Table>
                  </section>
                {{/each}}
                {{#each this.savedGroups as |group|}}
                  <section
                    class='run-detail__realm-files'
                    data-test-automation-run-committed-realm={{if
                      group.realm
                      group.realm
                      'own'
                    }}
                  >
                    {{#if this.savedInOtherRealms}}
                      <h4
                        class='run-detail__heading run-detail__realm-heading'
                      >{{if
                          group.realm
                          group.realm
                          'The automation’s own workspace'
                        }}</h4>
                    {{/if}}
                    <Table
                      @label={{if
                        group.realm
                        (concat 'Files the run saved in ' group.realm)
                        'Files the run saved'
                      }}
                      @striped={{false}}
                    >
                      <:head>
                        <tr>
                          <th scope='col'>File</th>
                          <th scope='col'><VisuallyHidden
                            >Open</VisuallyHidden></th>
                        </tr>
                      </:head>
                      <:body>
                        {{#each group.paths as |path|}}
                          <SavedFileRow
                            @path={{path}}
                            @realmURL={{this.savedRealmURL group.realm}}
                            @tools={{@tools}}
                            @states={{this.savedFileStates}}
                          />
                        {{/each}}
                      </:body>
                    </Table>
                  </section>
                {{/each}}
              {{else if this.reportFailure}}
                {{! The callout above says Boxel couldn't read the run. }}
              {{else}}
                <LoadingState @label='Loading the writes' />
              {{/if}}
            </div>
          {{else if (eq tab 'limits')}}
            <div class='run-detail__panel' data-test-automation-run-limits>
              {{#if this.report}}
                <p class='run-detail__note'>
                  How far the run went toward each limit the automation sets for
                  a run. Boxel stops a run that tries to go past a limit.
                </p>
                {{#if this.waitLeftOutOfRunTime}}
                  <p
                    class='run-detail__note'
                    data-test-automation-run-limits-batch-wait
                  >
                    Boxel counts Run time while the automation’s script runs,
                    and doesn’t count the run’s wait for batched AI.
                  </p>
                {{/if}}
                <ul class='run-detail__limits'>
                  {{#each this.limitRows as |limit|}}
                    <li
                      class='run-detail__limit'
                      data-test-automation-run-limit={{limit.key}}
                      data-test-automation-run-limit-reached={{if
                        limit.reached
                        'true'
                      }}
                    >
                      <span class='run-detail__limit-head'>
                        <span
                          class='run-detail__limit-name'
                        >{{limit.label}}</span>
                        <span
                          class='run-detail__limit-text'
                        >{{limit.text}}</span>
                      </span>
                      <ProgressBar
                        @value={{limit.value}}
                        @max={{limit.max}}
                        @hue={{limit.hue}}
                        @steps={{false}}
                        @valueText={{limit.text}}
                        aria-label={{limit.label}}
                      />
                    </li>
                  {{/each}}
                </ul>
              {{else if this.reportFailure}}
                {{! The callout above says Boxel couldn't read the run. }}
              {{else}}
                <LoadingState @label='Loading the limits' />
              {{/if}}
            </div>
          {{else}}
            <div class='run-detail__panel' data-test-automation-run-cost>
              {{#if this.report}}
                <h4 class='run-detail__heading'>Charges for the run</h4>
                <StatementTable
                  @columns={{this.receiptColumns}}
                  @rows={{this.receiptRows}}
                  @label='Charges for the run'
                  @zero='show'
                  @density='compact'
                  data-test-automation-run-receipt
                />
                {{#unless this.report.dryRun}}
                  <p
                    class='run-detail__note'
                    data-test-automation-run-indexing-note
                  >
                    Boxel charges for indexing the saved files once Boxel
                    finishes indexing the files, which can come after the run
                    ends.
                  </p>
                {{/unless}}
                {{#if this.pendingBatchesSentence}}
                  <p
                    class='run-detail__note'
                    data-test-automation-run-batch-cost-pending
                  >
                    {{this.pendingBatchesSentence}}
                  </p>
                {{/if}}
                {{#if this.heldCredits}}
                  <p class='run-detail__note' data-test-automation-run-held>
                    Boxel also holds
                    {{this.heldCredits}}
                    for AI answers still to come. Boxel charges what the answers
                    cost once the answers arrive, and the hold goes away.
                  </p>
                {{/if}}

                <h4 class='run-detail__heading'>Storage, charged daily</h4>
                <p data-test-automation-run-storage>
                  {{this.storageSentence}}
                </p>
                <Callout
                  @tone='info'
                  @title='How Boxel charges for storage'
                  data-test-automation-run-storage-rules
                >
                  <ul class='run-detail__rules'>
                    <li>Storage isn’t part of any one run’s total. Boxel charges
                      the automation’s payer for every file the automation’s
                      runs created that still exists, and for the files’ entries
                      in the workspace’s search index.</li>
                    <li>Boxel charges for every day the automation exists,
                      whatever the automation’s status: On, paused, waiting for
                      credits, waiting for key approval or done.</li>
                    <li>Boxel stops charging only when a realm administrator
                      turns off the automation, or when someone deletes the
                      files.</li>
                    <li>Boxel charges whole credits: the daily amounts add up,
                      and Boxel charges the days together once the days cost at
                      least 1 credit.</li>
                    <li>A Preview saves no files, so a Preview adds nothing to
                      the storage charge.</li>
                  </ul>
                </Callout>

                <h4 class='run-detail__heading'>File traffic, charged daily</h4>
                <p data-test-automation-run-file-traffic>
                  File traffic is the data a run reads from and writes to files.
                  File traffic isn’t part of the run’s total. Boxel adds up the
                  daily file traffic of the automation’s runs and charges the
                  days together once the days cost at least 1 credit. The payer
                  pays for the automation’s own runs, and the person who starts
                  a Preview or a Run now pays for that run.
                </p>

              {{else if this.reportFailure}}
                {{! The callout above says Boxel couldn't read the run. }}
              {{else}}
                <LoadingState @label='Loading the cost' />
              {{/if}}
            </div>
          {{/if}}
        </:default>
      </Tabs>
    </div>
    <style scoped>
      .run-detail {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-sm);
        min-width: 0;
      }
      .run-detail__preview {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-xs);
        font-weight: 600;
      }
      .run-detail__replacement {
        align-self: flex-start;
      }
      .run-detail__panel {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-xs);
        padding-block-start: var(--boxel-sp-xs);
        min-width: 0;
      }
      .run-detail__heading {
        font-size: var(--boxel-font-size-sm);
        font-weight: 600;
      }
      /* A section after the first starts clear of the one above it. */
      .run-detail__heading:not(:first-child) {
        margin-block-start: var(--boxel-sp-sm);
      }
      .run-detail__note {
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      .run-detail__levels {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
      .run-detail__limits {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-sm);
        margin: 0;
        padding: 0;
        list-style: none;
        max-inline-size: 34rem;
      }
      .run-detail__limit {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-4xs);
      }
      .run-detail__limit-head {
        display: flex;
        flex-wrap: wrap;
        justify-content: space-between;
        gap: var(--boxel-sp-xs);
      }
      .run-detail__limit-name {
        font-weight: 600;
      }
      .run-detail__limit-text {
        color: var(--muted-foreground);
        font-variant-numeric: tabular-nums;
      }
      .run-detail__rules {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-4xs);
        margin: 0;
        padding-inline-start: var(--boxel-sp-lg);
      }
      .run-detail__time {
        font-variant-numeric: tabular-nums;
        white-space: nowrap;
      }
      .run-detail__message {
        min-width: 0;
        overflow-wrap: break-word;
      }
      /* Past a screenful of lines the log scrolls under its header. */
      .run-detail__log-scroll {
        --pretui-table-max-height: 24rem;
      }
      /* A staged file's row lines its path, size and Show button up on one
         line. */
      .run-detail__staged > td {
        vertical-align: middle;
      }
      .run-detail__show {
        text-align: end;
      }
      .run-detail__realm-files + .run-detail__realm-files {
        margin-block-start: var(--boxel-sp);
      }
      .run-detail__realm-heading {
        margin: 0 0 var(--boxel-sp-xs);
        overflow-wrap: break-word;
      }
    </style>
  </template>
}

// The routes behind the automation's controls, each a POST a direct writer
// of the realm makes through `AutomationRequestTool`.
const PREVIEW_ROUTE = '_automation-preview';
const RUN_NOW_ROUTE = '_automation-run-now';
const PAUSE_ROUTE = '_automation-pause';
const REMOVE_ROUTE = '_automation-remove';
const RUN_CANCEL_ROUTE = '_automation-run-cancel';

// What a refused control request says, from the realm server's answer.
function refusalOf(result: {
  status?: number | null;
  errors?: string[] | null;
}): string {
  return (
    result.errors?.[0] ?? `Boxel answered with status ${result.status ?? '?'}.`
  );
}

// The kind of each trigger the card declares, by label.
type TriggerKindOf = (label: string | null) => string | undefined;

// Whether the run is a follow-up run. A card trigger may take the same
// label, so a run is one only when the automation has no trigger of that
// label.
function isFollowUp(
  run: Pick<ListedRun, 'trigger'>,
  triggerKind: TriggerKindOf,
): boolean {
  return (
    run.trigger === FOLLOW_UP_RUN_TRIGGER &&
    triggerKind(run.trigger) === undefined
  );
}

// The name a run goes by: its trigger's label, or Preview, Run now or
// Batched AI follow-up. `unnamed` names a run whose trigger has no label.
function runName(
  run: Pick<ListedRun, 'startedBy' | 'trigger'>,
  triggerKind: TriggerKindOf,
  unnamed = 'Unnamed trigger',
): string {
  switch (run.startedBy) {
    case 'preview':
      return 'Preview';
    case 'run-now':
      return 'Run now';
    default:
      return isFollowUp(run, triggerKind)
        ? 'Batched AI follow-up'
        : run.trigger || unnamed;
  }
}

// A run that hasn't ended can be canceled, until its commit starts: a run
// waiting on a batch of AI requests too.
function cancelable(
  run: ListedRun,
  realm: string | undefined,
  tools: Tools | undefined,
): boolean {
  return (
    Boolean(realm && tools) && runUnended(run.state) && run.step !== 'commit'
  );
}

// One run at a glance: what started the run, the run's state, how far the
// run got through the script's milestones, what a waiting run waits for, and
// why a run that didn't complete ended as the run did. A row of the Runs
// list, and the head of the run's own card.
class RunSummary extends GlimmerComponent<{
  Args: {
    run: ListedRun;
    triggerKind: TriggerKindOf;
    // When the run was last read, which the relative time counts from.
    now: Date;
    realm: string | undefined;
    tools: Tools | undefined;
    // Asks to cancel the run; absent, the summary offers no cancel.
    onCancel?: (run: ListedRun) => void;
    // Opens the run's own card; absent, the summary offers no open.
    onOpen?: (run: ListedRun) => void;
  };
  Element: HTMLDivElement;
}> {
  get look() {
    return runLook(this.args.run);
  }
  get reason() {
    return runReason(this.args.run);
  }
  // The script line a script's error points at, as the token shows it.
  get reasonLine() {
    let line = this.reason?.line;
    return line === undefined ? undefined : String(line);
  }
  get progress() {
    return runProgress(this.args.run);
  }
  get isPreview() {
    return this.args.run.startedBy === 'preview';
  }
  get startedBy() {
    return runName(this.args.run, this.args.triggerKind);
  }
  get runSlot() {
    return slotTime(this.args.run.slot);
  }
  // When the run last moved: when the run ended, started, or was made.
  get when() {
    let { run } = this.args;
    return run.finishedAt ?? run.startedAt ?? run.createdAt;
  }
  // What fired the run, under its name.
  get firedBy(): string {
    let { run, triggerKind } = this.args;
    switch (run.startedBy) {
      case 'preview':
        return `${runPayer(run)} previewed the script and ${
          run.viewerIsActsAs ? 'pay' : 'pays'
        } for the Preview. A Preview saves nothing to the workspace, and still calls outside services.`;
      case 'run-now':
        return `${runPayer(run)} ran the automation by hand and ${
          run.viewerIsActsAs ? 'pay' : 'pays'
        } for the run. A Run now saves what the script writes to the workspace.`;
    }
    if (isFollowUp(run, triggerKind)) {
      return 'Boxel started the run to pick up the results of batched AI requests.';
    }
    let kind = triggerKind(run.trigger);
    if (kind === 'webhook') {
      return 'A webhook delivery fired the run.';
    }
    return slotTime(run.slot)
      ? kind === 'once'
        ? 'The one-time trigger fired the run for'
        : 'The schedule fired the run for'
      : 'The trigger fired the run.';
  }
  // The run ahead of a waiting run in the automation's queue, when one is.
  get ahead() {
    let waitingFor = this.args.run.waitingFor;
    return waitingFor?.kind === 'run' ? waitingFor : undefined;
  }
  get aheadName() {
    let ahead = this.ahead;
    return ahead
      ? runName(ahead, this.args.triggerKind, 'unnamed trigger')
      : undefined;
  }
  get aheadSlot() {
    return this.ahead ? slotTime(this.ahead.slot) : undefined;
  }
  // Whether the run is in its admission checks: an attempt started the run
  // and checks that the run may start before the script runs.
  get admitting() {
    let { run } = this.args;
    return run.state === 'running' && run.step === 'admission';
  }
  get cancelable() {
    return (
      Boolean(this.args.onCancel) &&
      cancelable(this.args.run, this.args.realm, this.args.tools)
    );
  }
  cancel = () => this.args.onCancel?.(this.args.run);
  open = () => this.args.onOpen?.(this.args.run);
  // The open button's name, which says which run it opens: every row's
  // button reads View, and a list holds many runs of one trigger.
  get openName() {
    let at = new Date(this.runSlot ?? this.args.run.createdAt).toLocaleString(
      'en-US',
      {
        month: 'short',
        day: 'numeric',
        hour: 'numeric',
        minute: '2-digit',
        hour12: viewerHour12(),
      },
    );
    return `View the ${this.startedBy} run of ${at}`;
  }

  <template>
    <Item
      @size='s'
      @wrap={{true}}
      @alignStart={{true}}
      data-test-automation-run={{@run.id}}
      data-test-automation-run-state={{this.look.label}}
      ...attributes
    >
      <:leading>
        <span class='run-summary__state'>
          <Chip @label={{this.look.label}} @tone={{this.look.tone}} />
        </span>
      </:leading>
      <:title>
        {{#if this.isPreview}}
          <Chip
            @label='Preview'
            @tone='info'
            @appearance='soft'
            data-test-automation-run-preview-badge={{@run.id}}
          />
        {{else}}
          {{this.startedBy}}
        {{/if}}
      </:title>
      <:description>
        {{this.firedBy}}
        {{#if this.runSlot}}
          <FormatDate
            @date={{this.runSlot}}
            @month='short'
            @day='numeric'
            @hour='numeric'
            @minute='2-digit'
            @locale='en-US'
            @hour12={{(viewerHour12)}}
            @timeZoneName='short'
          />
        {{/if}}
      </:description>
      <:trailing>
        <RelativeTime @date={{this.when}} @now={{@now}} />
      </:trailing>
      <:actions>
        {{#if @onOpen}}
          <Button
            @size='s'
            @appearance='outlined'
            {{on 'click' this.open}}
            aria-label={{this.openName}}
            data-test-automation-run-open={{@run.id}}
          >View</Button>
        {{/if}}
      </:actions>
      <:default>
        {{#if @run.waitingFor}}
          <p
            class='run-summary__reason'
            data-test-automation-run-waiting={{@run.waitingFor.kind}}
          >
            {{#if this.ahead}}
              Waiting for the
              {{this.aheadName}}
              run
              {{#if this.aheadSlot}}
                for
                <FormatDate
                  @date={{this.aheadSlot}}
                  @month='short'
                  @day='numeric'
                  @hour='numeric'
                  @minute='2-digit'
                  @locale='en-US'
                  @hour12={{(viewerHour12)}}
                  @timeZoneName='short'
                />
              {{/if}}
              to finish first: Boxel runs one run of an automation at a time.
            {{else}}
              Waiting for a Boxel worker.
            {{/if}}
          </p>
        {{else if this.admitting}}
          <p class='run-summary__reason' data-test-automation-run-admitting>
            Boxel is checking that the run may start: the payer’s access, the
            script, the outside services the automation calls, and the credits.
          </p>
        {{/if}}
        {{#if this.progress}}
          <p
            class='run-summary__progress'
            data-test-automation-run-progress
          >{{this.progress}}</p>
        {{/if}}
        {{#if this.cancelable}}
          <Button
            class='run-summary__cancel'
            @size='sm'
            @appearance='outlined'
            @tone='danger'
            {{on 'click' this.cancel}}
            data-test-automation-run-cancel={{@run.id}}
          ><CircleStopIcon width='14' height='14' aria-hidden='true' />Cancel
            run</Button>
        {{/if}}
        {{#if this.reason}}
          <p
            class='run-summary__reason'
            data-test-automation-run-reason={{@run.errorReason}}
          >
            {{this.reason.text}}
            {{#if this.reasonLine}}
              <Token @value={{this.reasonLine}} />
            {{/if}}
          </p>
          {{#if this.reason.explanation}}
            <p
              class='run-summary__explanation'
              data-test-automation-run-explanation
            >{{this.reason.explanation}}</p>
          {{/if}}
          {{#if this.reason.detail}}
            <Token
              class='run-summary__detail'
              @value={{this.reason.detail}}
              @wrap={{true}}
              data-test-automation-run-detail
            />
          {{/if}}
        {{/if}}
      </:default>
    </Item>
    <style scoped>
      /* One width for the state column, so each row's title starts at the
         same place whatever the state's label. The longest label is
         Waiting for batched AI. */
      .run-summary__state {
        display: block;
        inline-size: 10rem;
      }
      .run-summary__progress {
        margin-top: var(--boxel-sp-4xs);
        font-weight: 600;
      }
      .run-summary__reason {
        margin-top: var(--boxel-sp-4xs);
      }
      .run-summary__detail {
        margin-top: var(--boxel-sp-4xs);
      }
      .run-summary__explanation {
        margin-top: var(--boxel-sp-4xs);
        color: var(--muted-foreground);
      }
      .run-summary__cancel {
        margin-top: var(--boxel-sp-xs);
      }
    </style>
  </template>
}

// Asks whether to cancel a run, and cancels the run on confirmation. Open
// while `@run` names a run.
class CancelRunDialog extends GlimmerComponent<{
  Args: {
    run: ListedRun | undefined;
    realm: string | undefined;
    tools: Tools | undefined;
    // The dialog closed: the run was canceled, or the viewer kept it.
    onClose: () => void;
  };
}> {
  @tracked busy = false;
  @tracked failure: string | undefined;
  get open() {
    return this.args.run !== undefined;
  }
  // The run waits on a batch of AI requests, which Boxel still charges for.
  get waiting() {
    return this.args.run?.state === 'waiting';
  }
  close = () => {
    this.failure = undefined;
    this.args.onClose();
  };
  onOpenChange = (open: boolean) => {
    if (!open && !this.busy) {
      this.close();
    }
  };
  keep = () => {
    if (!this.busy) {
      this.close();
    }
  };
  confirm = async () => {
    let run = this.args.run;
    if (!run || this.busy) {
      return;
    }
    this.busy = true;
    this.failure = undefined;
    try {
      let result = await new AutomationRequestTool(this.args.tools!).execute({
        route: RUN_CANCEL_ROUTE,
        method: 'POST',
        realm: this.args.realm,
        run: run.id,
      });
      if (result.ok) {
        this.close();
      } else {
        this.failure = refusalOf(result);
      }
    } catch (e) {
      this.failure = e instanceof Error ? e.message : String(e);
    } finally {
      this.busy = false;
    }
  };

  <template>
    <AlertDialog
      @open={{this.open}}
      @onOpenChange={{this.onOpenChange}}
      @title={{if this.open 'Cancel the run?' ''}}
      @confirmLabel='Cancel run'
      @cancelLabel='Keep the run'
      @busy={{this.busy}}
      @onConfirm={{this.confirm}}
      @onCancel={{this.keep}}
      data-test-automation-confirm={{if this.open 'cancel-run'}}
    >
      <Stack @gap='s'>
        <p>
          Boxel stops the run and saves nothing the run wrote. Canceling one run
          leaves the automation as the automation is: on stays on, and paused
          stays paused.
        </p>
        {{#if this.waiting}}
          <p data-test-automation-confirm-cancel-waiting>
            The run is waiting for batched AI. Boxel still charges for the
            batched AI requests the run already sent.
          </p>
        {{/if}}
        {{#if this.failure}}
          <Callout
            @tone='danger'
            @title='Boxel didn’t cancel the run'
            data-test-automation-confirm-failure
          >{{this.failure}}</Callout>
        {{/if}}
      </Stack>
    </AlertDialog>
  </template>
}

// The automation's runs, for the realm's direct writers: one row per run,
// newest first, with what started the run, the run's state, and why a run
// that didn't complete ended as the run did. Each run opens as its own card
// (AutomationRun), which holds the run's timeline, log, calls, writes and
// cost. A later slot of a schedule that came due before the schedule's run
// had started, and joined that run, shows as its own row above the run. Runs
// are listed a page at a time, from the moment a trigger fires. Shows
// nothing to anyone else.
class AutomationRuns extends GlimmerComponent<{
  Args: {
    runs: RunsState;
    showPage: (page: number) => void;
    triggerKind: TriggerKindOf;
    realm: string | undefined;
    tools: Tools | undefined;
    // Opens a run's own card.
    openRun: (runId: string) => void;
  };
}> {
  get rows() {
    return runRows(this.args.runs.runs);
  }
  rowKey = (row: RunRow) => row.key;
  // Each row's accessible name: with the slot's time, or, for a run that
  // served no slot, the time the run was made, so rows of one trigger read
  // apart.
  rowLabel = (row: RunRow) => {
    if (row.skipped) {
      return `Skipped ${row.skipped.trigger} slot for ${rowTime(row.skipped.slot)}`;
    }
    let slot = slotTime(row.run.slot);
    let when = slot
      ? `for ${rowTime(slot)}`
      : `made ${rowTime(row.run.createdAt)}`;
    return `${runName(row.run, this.args.triggerKind)} run ${when}, ${
      runLook(row.run).label
    }`;
  };
  // A click on a run's row, or Enter on the focused row, opens the run's
  // card. A skipped slot has no run of its own to open.
  activate = (row: RunRow) => {
    if (!row.skipped) {
      this.args.openRun(row.run.id);
    }
  };
  openRun = (run: ListedRun) => this.args.openRun(run.id);
  // The run the cancel confirmation is about.
  @tracked canceling: ListedRun | undefined;
  askCancel = (run: ListedRun) => {
    this.canceling = run;
  };
  closeCancel = () => {
    this.canceling = undefined;
  };
  slotTime = (slot: string | null) => slotTime(slot);
  startedBy = (run: ListedRun) => runName(run, this.args.triggerKind);
  showPage = (page: number) => this.args.showPage(page);

  <template>
    {{#if @runs.failed}}
      <Callout
        @tone='warning'
        @title='Boxel couldn’t read the runs'
        data-test-automation-runs-failed
      >
        Boxel reads the runs again the next time a run moves.
      </Callout>
    {{/if}}
    {{#if this.rows.length}}
      <List
        @items={{this.rows}}
        @key={{this.rowKey}}
        @rowLabel={{this.rowLabel}}
        @label='Runs of the automation'
        @bordered={{true}}
        @busy={{@runs.paging}}
        @onActivate={{this.activate}}
        data-test-automation-runs
      >
        <:item as |row|>
          {{#if row.skipped}}
            <Item
              @size='s'
              @wrap={{true}}
              @alignStart={{true}}
              data-test-automation-skipped={{row.skipped.slot}}
            >
              <:leading>
                <span class='runs__state'>
                  <Chip @label='Skipped' @tone='neutral' />
                </span>
              </:leading>
              <:title>{{row.skipped.trigger}}</:title>
              <:description>
                Boxel started no run for the
                <FormatDate
                  @date={{row.skipped.slot}}
                  @month='short'
                  @day='numeric'
                  @hour='numeric'
                  @minute='2-digit'
                  @locale='en-US'
                  @hour12={{(viewerHour12)}}
                  @timeZoneName='short'
                />
                slot because the
                {{this.startedBy row.run}}
                run
                {{#let (this.slotTime row.run.slot) as |runSlot|}}
                  {{#if runSlot}}
                    for
                    <FormatDate
                      @date={{runSlot}}
                      @month='short'
                      @day='numeric'
                      @hour='numeric'
                      @minute='2-digit'
                      @locale='en-US'
                      @hour12={{(viewerHour12)}}
                      @timeZoneName='short'
                    />
                  {{/if}}
                {{/let}}
                hadn’t started yet. The slot joined that run.
              </:description>
              <:trailing>
                <RelativeTime @date={{row.skipped.at}} @now={{@runs.readAt}} />
              </:trailing>
            </Item>
          {{else}}
            <RunSummary
              @run={{row.run}}
              @triggerKind={{@triggerKind}}
              @now={{@runs.readAt}}
              @realm={{@realm}}
              @tools={{@tools}}
              @onCancel={{this.askCancel}}
              @onOpen={{this.openRun}}
            />
          {{/if}}
        </:item>
      </List>
      {{#if (gt @runs.pages 1)}}
        <Pagination
          class='runs__pager'
          @pages={{@runs.pages}}
          @page={{@runs.page}}
          @onPageChange={{this.showPage}}
          data-test-automation-runs-pager
        />
      {{/if}}
      <CancelRunDialog
        @run={{this.canceling}}
        @realm={{@realm}}
        @tools={{@tools}}
        @onClose={{this.closeCancel}}
      />
    {{else if @runs.loading}}
      <LoadingState @label='Loading runs' />
    {{else}}
      <EmptyState
        @size='s'
        @texture={{false}}
        @title='No runs yet'
        @message='A run shows here as soon as a trigger fires, or someone previews or runs the automation by hand.'
        data-test-automation-runs-empty
      />
    {{/if}}
    <style scoped>
      .runs__state {
        display: block;
        inline-size: 10rem;
      }
      .runs__pager {
        margin-top: var(--boxel-sp-sm);
      }
    </style>
  </template>
}

// What the realm server's switch-on estimate says (`GET
// /_automation-switch-on`): the monthly limit the card sets, which turning
// the automation on agrees to, what the automation is likely to cost a month,
// and who beyond the people the workspace names can read what the automation
// writes.
interface SwitchOnEstimate {
  switchedOn: boolean;
  monthlyCredits: number | null;
  estimate: {
    credits: number;
    perRun: { totalCredits: number };
    unboundedRunsPerMonth: number;
    boundedRunsPerMonth: number;
    onceRuns: number;
    webhookTriggers: string[];
    // True when no run of the automation has spent on AI yet, so `credits`
    // leaves AI out. Absent from servers that price AI at its limit then.
    aiUnmeasured?: boolean;
    // What the viewer's latest finished Preview of the automation cost,
    // absent before the viewer's first one.
    recentPreviewCredits?: number;
  };
  // Each declared operation's key approval, with the viewer as the payer
  // before the automation is on, and with the payer once the automation is
  // on. Absent when the realm can't check.
  keyApprovals?: KeyApprovals;
}

// Who can give a key approval the automation is missing: the payer (for the
// payer's own key, or a share whose key the payer owns), the owner of the key
// a share in the realm holds, or nobody yet, when no share in the realm fills
// an `{{apiKey}}` slot.
type KeyApprover = 'payer' | 'another-key-owner' | 'nobody-yet';

// A share that can fill a slot. The realm server names the share's owner
// only to a viewer who may see that person, and null otherwise.
interface KeyApprovalShare {
  id: string;
  label: string;
  owner: string | null;
  // A realm administrator resumes a suspended share, or replaces its key,
  // before anyone can approve the slot.
  suspended?: true;
}

interface OperationKeyApproval {
  operation: string;
  targetType: { module: string; name: string };
  state: 'approved' | 'missing' | 'unavailable';
  missing?: {
    slot: string;
    canApprove: KeyApprover;
    shares?: KeyApprovalShare[];
  }[];
  refusal?: { code: string; detail: string };
}

// The automation's key approvals, as the switch-on routes answer them.
interface KeyApprovals {
  approved: boolean;
  version: string;
  operations: OperationKeyApproval[];
}

// One row of the screen's key approvals: an operation, the operation's
// state, and who gives a missing approval.
interface KeyApprovalRow {
  key: string;
  title: string;
  typeName: string;
  look: { label: string; tone: 'success' | 'warning' | 'danger' | 'info' };
  detail?: string;
}

// A missing approval someone other than the payer gives: the share's key and
// the person who owns the key.
interface OtherApprover {
  label: string;
  owner: string;
}

type MissingKeyApproval = NonNullable<OperationKeyApproval['missing']>[number];

// A missing approval whose share is suspended: a realm administrator resumes
// the share, or replaces its key, before anyone approves the slot.
function waitsOnSuspendedShare(missing: MissingKeyApproval): boolean {
  return (
    Boolean(missing.shares?.length) &&
    missing.shares!.every((share) => share.suspended)
  );
}

// Who a missing approval waits on most: a slot nobody can fill yet, then a
// suspended share, then one another person approves, then one the payer
// approves.
function neediestWait(
  operation: OperationKeyApproval,
): KeyApprover | 'share-suspended' | undefined {
  let missing = operation.missing ?? [];
  if (missing.some((m) => m.canApprove === 'nobody-yet')) {
    return 'nobody-yet';
  }
  if (missing.some(waitsOnSuspendedShare)) {
    return 'share-suspended';
  }
  return (['another-key-owner', 'payer'] as const).find((a) =>
    missing.some((m) => m.canApprove === a),
  );
}

function ownerName(share: KeyApprovalShare | undefined): string {
  return share?.owner ?? 'The owner of the key';
}

const APPROVAL_REREAD_MS = 4_000;

// What the viewer approves in the popup for one automation: the lines that say
// what changed, and the code the popup shows beside the same lines. `code` is
// undefined until the realm server answers, and when nothing waits on the
// viewer.
type ApprovalRequest = {
  // Whether the realm server has answered.
  known: boolean;
  loading: boolean;
  lines: string[];
  code: string | undefined;
  failure: string | undefined;
  // Whether a press on the button that opens the popup waits for a read.
  checking: boolean;
  // Whether that press opened no popup because the code had changed.
  changed: boolean;
};

type ApprovalRead = {
  state: ApprovalRequest;
  reread: () => void;
  // Reads the code again, and says whether the one on screen still holds. No
  // event tells the page that a call's request was edited, which changes the
  // popup's code, so each press asks before it opens the popup.
  stillHolds: () => Promise<boolean>;
  // Counts `view` as showing the answer until the view leaves the page.
  shownIn: (view: object) => void;
};

// Reads what the viewer approves for the automation `id`, and reads it again
// whenever `basis` takes a new value, since each change to the automation or
// its approvals changes the code. The code covers exactly the automations asked
// about, so the read names the one the popup opens for.
function approvalRequest(
  owner: object,
  args: () => {
    id: string | undefined;
    realm: string | undefined;
    realmId: string | undefined;
    tools: Tools | undefined;
    // Whether the viewer has a key approval to give; nothing is read without.
    wanted: boolean;
    basis: unknown;
  },
) {
  let nothingRead = (): ApprovalRequest => ({
    known: false,
    loading: false,
    lines: [],
    code: undefined,
    failure: undefined,
    checking: false,
    changed: false,
  });
  let state = new TrackedObject(nothingRead());
  let views = 0;
  let latest = 0;
  let inFlight: Promise<void> | undefined;
  let lastBasis: unknown;
  let read = async () => {
    let { id, realm, realmId, tools } = args();
    let path = id && realmId ? pathInRealm(id, realmId) : undefined;
    let asked = ++latest;
    // An answer nothing shows is an earlier request's, which may be approved
    // already, so this request doesn't start out showing its code.
    let fresh = views === 0;
    // Not while the resource runs: the page may have read the state already
    // in this render.
    await Promise.resolve();
    if (asked !== latest || path === undefined || !realm || !tools) {
      return;
    }
    let automation = realm + path;
    Object.assign(state, fresh ? nothingRead() : {}, { loading: true });
    let known = false;
    let lines: string[] = [];
    let code: string | undefined;
    let failure: string | undefined;
    try {
      let answer = await new ListWaitingAutomationApprovalsTool(tools).execute({
        realm,
        automation,
      });
      if (!answer.visible) {
        throw new Error('The realm server didn’t list your approvals');
      }
      // An older app or realm server lists every waiting automation, whose
      // code wouldn't match a popup opened for this one. The realm server
      // lists percent-encoded URLs, so the paths are compared decoded.
      if (
        answer.automations.some(
          (listed) => !listed.id || pathInRealm(listed.id, realm) !== path,
        )
      ) {
        throw new Error(
          'This page or the realm server runs an older version of Boxel. Reload the page, or try again later',
        );
      }
      known = true;
      lines = [...answer.changes];
      code = answer.code || undefined;
    } catch (e) {
      failure = e instanceof Error ? e.message : String(e);
    }
    if (asked === latest) {
      Object.assign(state, { known, loading: false, lines, code, failure });
    }
  };
  let reread = () => {
    inFlight = read();
  };
  let stillHolds = async () => {
    let { code } = state;
    Object.assign(state, { checking: true, changed: false });
    reread();
    // Another read can start while this waits.
    let waitedFor: Promise<void> | undefined;
    while (waitedFor !== inFlight) {
      waitedFor = inFlight;
      await waitedFor;
    }
    // Once nothing shows the code, there is nothing to compare the popup with.
    let shown = views > 0 && state.code !== undefined;
    let holds = shown && state.code === code;
    Object.assign(state, { checking: false, changed: shown && !holds });
    return holds;
  };
  let shownIn = (view: object) => {
    views++;
    registerDestructor(view, () => {
      views--;
    });
  };
  let request: ApprovalRead = { state, reread, stillHolds, shownIn };
  registerDestructor(owner, () => {
    latest++;
  });
  return use(
    owner,
    resource(() => {
      let { wanted, basis } = args();
      if (wanted && basis !== lastBasis) {
        lastBasis = basis;
        reread();
      }
      return request;
    }),
  );
}

// What the viewer is about to approve, shown before the popup opens so the
// viewer can compare the popup with it: what changed, the code, and the button
// that opens the popup, which the caller passes as the block. The button shows
// only beside a code, since the popup asks the viewer to match one. A caller
// that places the button itself holds it back until there is a code.
class ApprovalToCompare extends GlimmerComponent<{
  Args: { request: ApprovalRead };
  Blocks: { default: [] };
}> {
  private retried = false;

  constructor(owner: Owner, args: ApprovalToCompare['args']) {
    super(owner, args);
    args.request.shownIn(this);
  }

  retry = () => {
    this.retried = true;
    this.args.request.reread();
  };
  // Try again leaves the page once a read succeeds, so focus moves to what
  // the read shows, unless the viewer has moved focus elsewhere meanwhile.
  focusAfterRetry = modifier((element: HTMLElement) => {
    let focused = document.activeElement;
    if (this.retried && (!focused || focused === document.body)) {
      element.focus();
    }
    this.retried = false;
  });

  <template>
    {{#if @request.state.code}}
      <div
        class='approval'
        tabindex='-1'
        role='group'
        aria-label='Changes and code to compare with the popup'
        {{this.focusAfterRetry}}
        data-test-automation-approval-request
      >
        {{#if @request.state.lines.length}}
          <p>Changes to approve:</p>
          <ul class='approval__lines'>
            {{#each @request.state.lines as |line|}}
              <li data-test-automation-approval-line>{{line}}</li>
            {{/each}}
          </ul>
        {{/if}}
        <p class='approval__code'>
          <span>Code</span>
          <code
            data-test-automation-approval-code
          >{{@request.state.code}}</code>
        </p>
        <p>
          The popup shows the same changes and the same code. If either differs,
          close the popup without approving.
          <strong role='status' data-test-automation-approval-changed>
            {{#if @request.state.changed}}
              The changes or the code were just updated, so the popup didn’t
              open. Check them, then press the button again.
            {{/if}}
          </strong>
        </p>
        {{#if (has-block)}}
          <div>{{yield}}</div>
        {{/if}}
      </div>
    {{else if @request.state.failure}}
      <div class='approval' data-test-automation-approval-failure>
        <p>
          Boxel couldn’t read what you approve, so you can’t open the popup yet:
          {{@request.state.failure}}.
        </p>
        <div>
          <Button
            @size='s'
            @appearance='outlined'
            @busy={{@request.state.loading}}
            {{on 'click' this.retry}}
            data-test-automation-approval-retry
          >Try again</Button>
        </div>
      </div>
    {{else if @request.state.known}}
      <p
        tabindex='-1'
        {{this.focusAfterRetry}}
        data-test-automation-approval-none
      >
        Boxel found no key approval for you to give. Another person may own the
        keys that still wait.
      </p>
    {{else if @request.state.loading}}
      <LoadingState @label='Reading what you approve' />
    {{/if}}
    <style scoped>
      .approval {
        display: grid;
        gap: var(--boxel-sp-xs);
        margin-block-end: var(--boxel-sp-xs);
        /* A webhook path or an error can hold a long run with no break. */
        overflow-wrap: anywhere;
      }
      .approval__lines {
        margin: 0;
        padding-inline-start: var(--boxel-sp);
      }
      .approval__code {
        display: flex;
        align-items: baseline;
        gap: var(--boxel-sp-xs);
      }
      .approval__code code {
        padding: 0 var(--boxel-sp-4xs);
        border: 1px solid var(--border);
        border-radius: var(--boxel-border-radius-xs);
        font-family: var(--font-mono);
        font-size: var(--boxel-font-size-md);
        font-weight: 600;
      }
    </style>
  </template>
}

// The routes the switch-on screen calls on the realm server. Each acts as the
// signed-in person, and answers only a direct writer of the workspace.
const SWITCH_ON_ROUTE = '_automation-switch-on';
const RESUME_ROUTE = '_automation-resume';

// How long the screen waits, after writing a new monthly limit to the card,
// for the realm server to read the card with that limit.
const CAP_SAVED_WAIT_MS = 30_000;
const NO_LIMITS =
  'The automation has no limits yet. Set the limits in the automation’s editor, then turn on the automation.';
const CAP_SAVED_POLL_MS = 500;

// Whether a paused automation waits for someone to agree to what its card
// asks for beyond the payer's agreement: a limit raised above what the payer
// agreed to, batched AI turned on, or another workspace for the runs to
// read or write. Resuming such an automation goes through the switch-on screen, which
// shows the estimate, the workspaces the runs read or write and the monthly limit
// again.
function needsReconfirm(status: ServerStatus | undefined): boolean {
  return (
    status?.switchedOn === true &&
    status.state === 'paused' &&
    (status.pauseReason === 'caps-raised' ||
      status.pauseReason === 'batched-ai-enabled' ||
      status.pauseReason === 'realms-changed')
  );
}

// The switch-on screen's key approvals: each declared operation with the
// operation's key approval, and what each missing approval waits for. Before
// the person confirms, the copy says what turning on does; after, the copy
// says what the automation waits for.
class SwitchOnKeyApprovals extends GlimmerComponent<{
  Args: {
    rows: KeyApprovalRow[];
    otherApprovers: OtherApprover[];
    nobodyYet: boolean;
    payerApproves: boolean;
    confirmed: boolean;
    windowFailure: string | undefined;
    onShareKey: () => void;
  };
}> {
  <template>
    {{#if @rows.length}}
      <PanelSection
        @title='Keys the automation uses'
        @collapsible={{false}}
        @level={{4}}
        data-test-automation-switch-on-keys
      >
        <Stack @gap='xs'>
          {{#each @rows as |row|}}
            <div data-test-automation-switch-on-key={{row.key}}>
              <Item @size='s' @wrap={{true}}>
                <:title>{{row.title}}</:title>
                <:description>
                  on
                  <Token @value={{row.typeName}} />
                  {{#if row.detail}}
                    <span
                      class='switch-on-keys__detail'
                      data-test-automation-switch-on-key-detail
                    >{{row.detail}}</span>
                  {{/if}}
                </:description>
                <:trailing>
                  <Chip
                    @label={{row.look.label}}
                    @tone={{row.look.tone}}
                    data-test-automation-switch-on-key-state={{row.look.label}}
                  />
                </:trailing>
              </Item>
            </div>
          {{/each}}
        </Stack>
      </PanelSection>
      {{#if @otherApprovers.length}}
        <Callout
          @tone='warning'
          @title='Another person approves a key'
          data-test-automation-switch-on-other-approvers
        >
          <ul class='switch-on-keys__list'>
            {{#each @otherApprovers as |approver|}}
              <li>{{approver.owner}}
                approves the automation’s use of the key
                <strong>{{approver.label}}</strong>.</li>
            {{/each}}
          </ul>
          {{#unless @confirmed}}
            Boxel turns on the automation now.
          {{/unless}}
          The automation waits and runs nothing until all approvals are in
          place.
        </Callout>
      {{/if}}
      {{#if @nobodyYet}}
        <Callout
          @tone='warning'
          @title='No key shared with the realm'
          data-test-automation-switch-on-no-share
        >
          <:default>
            The automation calls a service with a key that a realm administrator
            shares with the realm, and nobody has shared a key yet.
            {{#if @confirmed}}
              The automation waits and runs nothing until a realm administrator
              shares a key and the key’s owner approves the automation’s use of
              the key.
            {{else}}
              Share a key with the realm first, and then turn on the automation.
            {{/if}}
          </:default>
          <:action>
            {{#if @confirmed}}
              <Button
                @appearance='outlined'
                @size='sm'
                {{on 'click' @onShareKey}}
                data-test-automation-switch-on-share-key
              >Share a key</Button>
            {{/if}}
          </:action>
        </Callout>
      {{/if}}
      {{#if @payerApproves}}
        <Callout
          @tone='info'
          @title='You approve the keys next'
          data-test-automation-switch-on-payer-approves
        >
          Once the automation is on, Boxel shows what you approve and a code to
          check, and you approve the calls the automation makes with your keys
          in a popup. Boxel starts running the automation once every key
          approval is in place.
        </Callout>
      {{/if}}
      {{#if @windowFailure}}
        <Callout
          @tone='danger'
          @title='Boxel couldn’t open the popup'
          data-test-automation-switch-on-window-failure
        >{{@windowFailure}}</Callout>
      {{/if}}
    {{/if}}
    <style scoped>
      .switch-on-keys__detail {
        display: block;
        margin-top: var(--boxel-sp-4xs);
      }
      .switch-on-keys__list {
        margin: var(--boxel-sp-4xs) 0;
        padding-inline-start: var(--boxel-sp-lg);
      }
    </style>
  </template>
}

// The switch-on screen. A direct writer of the workspace turns the
// automation on here and becomes the automation's payer, after reading what
// the automation is likely to cost a month and agreeing to a monthly limit.
// The same screen resumes an automation that Boxel paused because the card
// asks for more than the payer agreed to (`needsReconfirm`): whoever
// resumes it agrees to the card as it is and becomes the payer.
//
// The realm server takes the switch-on only at the monthly limit the card
// sets, so a person who picks another limit gets that limit written to the
// card first. The screen then waits for the server to read the card with the
// new limit before asking it to turn the automation on.
export class SwitchOnDialog extends GlimmerComponent<{
  Args: {
    model: Automation;
    context: CardContext | undefined;
    // The workspace's URL, as the workspace's permissions name the
    // workspace.
    realm: string | undefined;
    status: ServerStatus | undefined;
  };
}> {
  @tracked open = false;
  @tracked loading = false;
  @tracked estimate: SwitchOnEstimate | undefined;
  @tracked estimateFailure: string | undefined;
  // The monthly limit the person typed, or undefined while the person keeps
  // the card's own.
  @tracked typedCap: number | null | undefined;
  @tracked submitted = false;
  @tracked saving = false;
  @tracked failure: string | undefined;
  // The key approvals the screen shows: the estimate's before the person
  // confirms, then each answer of the switch-on route after.
  @tracked confirmedApprovals: KeyApprovals | undefined;
  // The screen the person confirmed in, which stays open while the
  // automation waits for key approval.
  @tracked confirmedMode: 'switch-on' | 'reconfirm' | undefined;
  // Why opening the secure window failed, and which page failed to open:
  // the approve callout offers Approve again only when approving failed.
  @tracked windowFailure: string | undefined;
  @tracked failedWindow: 'approve' | 'share-key' | undefined;
  // Whether the browser blocked the secure window the screen opened.
  @tracked windowBlocked = false;
  // Whether the person opened the popup from the screen.
  @tracked windowOpened = false;
  // What the person approves, read once the automation is on: only a
  // switched-on automation has approvals to give. Every reread of the
  // switch-on route answers with a new object, which reads the code again: an
  // edit to the script, the params or a call's request changes the code and
  // leaves the route's answer the same.
  approval = approvalRequest(this, () => ({
    id: this.args.model.id,
    realm: this.args.realm,
    realmId: instanceRealmId(this.args.model),
    tools: this.tools,
    wanted: this.confirmedMode !== undefined && this.payerApproves,
    basis: this.confirmedApprovals,
  }));

  get mode(): 'switch-on' | 'reconfirm' {
    if (this.confirmedMode) {
      return this.confirmedMode;
    }
    return needsReconfirm(this.args.status) ? 'reconfirm' : 'switch-on';
  }
  get available() {
    let status = this.args.status;
    return (
      Boolean(this.args.realm && this.args.model.id && this.tools) &&
      (status?.switchedOn === false ||
        this.mode === 'reconfirm' ||
        this.confirmedMode !== undefined)
    );
  }

  get keyApprovals(): KeyApprovals | undefined {
    return this.confirmedApprovals ?? this.estimate?.keyApprovals;
  }
  get keyRows(): KeyApprovalRow[] {
    return (this.keyApprovals?.operations ?? []).map((operation, index) => {
      let row = {
        key: `${index}`,
        title: operationTitle(operation.operation),
        typeName: operation.targetType.name,
      };
      if (operation.state === 'approved') {
        return { ...row, look: { label: 'Approved', tone: 'success' } };
      }
      if (operation.state === 'unavailable') {
        return {
          ...row,
          look: { label: 'Unavailable', tone: 'danger' },
          detail: operation.refusal?.detail,
        };
      }
      let missing = operation.missing ?? [];
      switch (neediestWait(operation)) {
        case 'nobody-yet':
          return {
            ...row,
            look: { label: 'No key shared', tone: 'warning' },
            detail:
              'A realm administrator shares a key with the realm before anyone can approve the call.',
          };
        case 'share-suspended': {
          let share = missing.find(waitsOnSuspendedShare)?.shares?.[0];
          return {
            ...row,
            look: { label: 'Share suspended', tone: 'warning' },
            detail: `A realm administrator resumes the shared key ${share?.label ?? ''}, or replaces the shared key with another key, before anyone approves the call.`,
          };
        }
        case 'another-key-owner': {
          let share = missing.find((m) => m.canApprove === 'another-key-owner')
            ?.shares?.[0];
          return {
            ...row,
            look: { label: 'Another person approves', tone: 'warning' },
            detail: share
              ? `${ownerName(share)} approves the use of the key ${share.label}.`
              : 'The owner of the shared key approves the call.',
          };
        }
        default:
          return {
            ...row,
            look: {
              label: this.confirmedMode ? 'Waiting for you' : 'You approve',
              tone: 'info',
            },
          };
      }
    });
  }
  // Whether some missing approval is the payer's to give in the secure
  // window: not one whose share is suspended, which a realm administrator
  // resumes, or replaces the key of, first.
  get payerApproves() {
    return (this.keyApprovals?.operations ?? []).some((o) =>
      (o.missing ?? []).some(
        (m) => m.canApprove === 'payer' && !waitsOnSuspendedShare(m),
      ),
    );
  }
  get otherApprovers(): OtherApprover[] {
    let found = new Map<string, OtherApprover>();
    for (let operation of this.keyApprovals?.operations ?? []) {
      for (let missing of operation.missing ?? []) {
        if (
          missing.canApprove !== 'another-key-owner' ||
          waitsOnSuspendedShare(missing)
        ) {
          continue;
        }
        for (let share of missing.shares ?? []) {
          found.set(share.id, {
            label: share.label,
            owner: ownerName(share),
          });
        }
      }
    }
    return [...found.values()];
  }
  get nobodyYet() {
    return (this.keyApprovals?.operations ?? []).some((o) =>
      (o.missing ?? []).some((m) => m.canApprove === 'nobody-yet'),
    );
  }
  // Once the person confirms: the automation is on and every approval is
  // there.
  get active() {
    return (
      this.confirmedMode !== undefined && this.keyApprovals?.approved === true
    );
  }
  get tools() {
    return toolsOf(this.args.context);
  }
  get title() {
    return this.mode === 'reconfirm'
      ? 'Resume the automation'
      : 'Turn on the automation';
  }
  get openLabel() {
    return this.mode === 'reconfirm' ? 'Review and resume' : 'Turn on';
  }
  get confirmLabel() {
    return this.mode === 'reconfirm'
      ? 'Resume and pay'
      : 'Turn on the automation and pay';
  }
  // Why Boxel paused an automation that the screen resumes.
  get reconfirmLead() {
    let status = this.args.status;
    if (!status?.switchedOn) {
      return undefined;
    }
    return status.pauseReason === 'batched-ai-enabled'
      ? 'Someone turned on batched AI after the payer agreed to the automation’s limits, so Boxel paused the automation. Resuming the automation makes you the payer, with batched AI on.'
      : 'Someone raised one of the automation’s limits above what the payer agreed to, so Boxel paused the automation. Resuming the automation makes you the payer of the new limits.';
  }

  get cap(): number | null {
    if (this.typedCap !== undefined) {
      return this.typedCap;
    }
    return this.estimate?.monthlyCredits ?? null;
  }
  get writesOtherRealms() {
    return writesAnyRealm(this.args.model.realms);
  }
  get otherRealmsTitle() {
    return this.writesOtherRealms
      ? 'Other workspaces the runs read or write'
      : 'Other workspaces the runs read';
  }
  get capProblem() {
    if (!this.submitted && this.typedCap === undefined) {
      return undefined;
    }
    let cap = this.cap;
    if (cap === null) {
      return 'Enter a monthly limit. Boxel turns an automation on only with a monthly limit.';
    }
    if (!Number.isInteger(cap) || cap < 0) {
      return 'Enter a whole number of credits, or 0 to forbid any spending.';
    }
    let daily = this.args.model.caps?.dailyCredits;
    if (typeof daily === 'number' && cap < daily) {
      return `The monthly limit can’t be below the daily limit of ${tally(daily)} credits. Enter at least ${tally(daily)}, or lower the daily limit in the automation’s editor.`;
    }
    return undefined;
  }
  get capBelowEstimate() {
    let cap = this.cap;
    return (
      typeof cap === 'number' &&
      this.estimate !== undefined &&
      cap < this.estimate.estimate.credits
    );
  }
  get capHint() {
    return this.capBelowEstimate
      ? 'The limit is below the estimate, so Boxel may stop starting runs before the month ends.'
      : 'Boxel starts no run in a calendar month once the automation’s charges that month reach this limit.';
  }
  get noLimits() {
    return !this.args.model.caps;
  }

  get estimateItems() {
    let e = this.estimate?.estimate;
    if (!e) {
      return [];
    }
    let exactRuns =
      e.unboundedRunsPerMonth + e.boundedRunsPerMonth + e.onceRuns;
    let runs = Math.round(exactRuns);
    return [
      {
        key: 'estimate',
        label: 'Estimate',
        value: e.aiUnmeasured
          ? `${creditsPhrase(e.credits, { roundUp: true })} a month, plus AI`
          : `${creditsPhrase(e.credits, { roundUp: true })} a month`,
        hint: e.aiUnmeasured
          ? 'What each run is likely to cost, times the runs the triggers make in a month, without AI. Time and downloads count at their per-run limits. No run has spent on AI yet, so there is nothing to estimate it from. A Preview measures it.'
          : 'What each run is likely to cost, times the runs the triggers make in a month. Time and downloads count at their per-run limits. A run’s AI counts at twice the most a recent run spent on AI, a Preview included, and never above the AI spending limit.',
      },
      {
        key: 'perRun',
        label: 'Most one run can cost',
        value: `${tally(Math.ceil(e.perRun.totalCredits))} credits`,
        hint: 'What the per-run limits let one run spend on time, downloads and AI.',
      },
      {
        key: 'runs',
        label: 'Runs counted',
        value:
          exactRuns > 0 && exactRuns < 1
            ? 'Less than 1 run a month'
            : runs === 1
              ? '1 run a month'
              : `${tally(runs)} runs a month`,
        hint: 'Every scheduled run in an average month, and each one-time run still to come.',
      },
      {
        key: 'preview',
        label: 'Your last Preview',
        value:
          e.recentPreviewCredits === undefined
            ? 'No Preview yet'
            : creditsPhrase(e.recentPreviewCredits),
        hint: 'Boxel charges a Preview to the person who runs it, so the estimate doesn’t count Previews as runs. What a Preview spent on AI still counts toward each run’s AI.',
      },
    ];
  }
  hintOf = (key: string | undefined) =>
    this.estimateItems.find((item) => item.key === key)?.hint;
  get webhookTriggers() {
    return this.estimate?.estimate.webhookTriggers ?? [];
  }
  get canConfirm() {
    return (
      this.estimate !== undefined &&
      !this.loading &&
      !this.saving &&
      !this.capProblem &&
      !this.noLimits &&
      !this.nobodyYet
    );
  }

  show = () => {
    this.typedCap = undefined;
    this.submitted = false;
    this.failure = undefined;
    this.estimate = undefined;
    this.estimateFailure = undefined;
    this.confirmedApprovals = undefined;
    this.confirmedMode = undefined;
    this.windowFailure = undefined;
    this.failedWindow = undefined;
    this.windowBlocked = false;
    this.windowOpened = false;
    this.open = true;
    this.readEstimate();
  };
  close = () => {
    if (!this.saving) {
      this.open = false;
      this.confirmedMode = undefined;
      this.confirmedApprovals = undefined;
      this.stopRereading();
    }
  };

  willDestroy() {
    super.willDestroy();
    this.stopRereading();
  }

  // Opens the secure window on the automation's key approvals: the window
  // gathers every approval the automation is missing that the person can
  // give into one confirmation.
  approveKeys = async () => {
    this.windowFailure = undefined;
    this.failedWindow = undefined;
    this.windowBlocked = false;
    if (!(await this.approval.current.stillHolds())) {
      return;
    }
    try {
      let result = await new OpenSecureWindowTool(this.tools!).execute({
        mode: 'approve',
        automation: this.args.model.id,
        reason: 'To approve the calls the automation makes with your keys',
      });
      this.windowBlocked = result?.status === 'blocked';
      this.windowOpened = !this.windowBlocked;
    } catch (e) {
      this.windowFailure = e instanceof Error ? e.message : String(e);
      this.failedWindow = 'approve';
    }
  };

  // Opens the secure window's share page for the automation's realm, where a
  // realm administrator shares a key with the realm. When the person comes
  // back to the page, the screen reads the switch-on route again, so a key
  // shared meanwhile shows who approves the key.
  shareKey = async () => {
    this.windowFailure = undefined;
    this.failedWindow = undefined;
    window.removeEventListener('focus', this.readAfterSharing);
    window.addEventListener('focus', this.readAfterSharing, { once: true });
    try {
      await new OpenSecureWindowTool(this.tools!).execute({
        mode: 'share-key',
        realm: this.args.realm,
        reason: 'To share a key the automation can use',
      });
    } catch (e) {
      this.windowFailure = e instanceof Error ? e.message : String(e);
      this.failedWindow = 'share-key';
    }
  };
  readAfterSharing = () => {
    if (this.isDestroying || this.isDestroyed || !this.open) {
      return;
    }
    if (this.confirmedMode) {
      this.rereadApprovals();
    } else {
      this.readEstimate();
    }
  };

  // While the automation waits for key approval, the screen asks the
  // switch-on route again each time the person comes back to the page, and
  // every few seconds, until every approval is there.
  private rereadTimer: ReturnType<typeof setInterval> | undefined;
  private startRereading() {
    this.stopRereading();
    window.addEventListener('focus', this.rereadApprovals);
    this.rereadTimer = setInterval(this.rereadApprovals, APPROVAL_REREAD_MS);
  }
  private stopRereading() {
    window.removeEventListener('focus', this.readAfterSharing);
    window.removeEventListener('focus', this.rereadApprovals);
    if (this.rereadTimer !== undefined) {
      clearInterval(this.rereadTimer);
      this.rereadTimer = undefined;
    }
    // A read still in flight answers for a screen that has stopped reading.
    this.rereads++;
  }
  // Each read is numbered, so only the latest answer counts, and a read
  // starts only once the one before it has answered, so a slow route still
  // gets its answers through.
  private rereads = 0;
  private rereading = false;
  rereadApprovals = async () => {
    if (
      this.isDestroying ||
      this.isDestroyed ||
      !this.confirmedMode ||
      this.rereading ||
      // Each answer reads the code again, so a slow read of the code finishes
      // before the next one starts.
      this.approval.current.state.loading
    ) {
      return;
    }
    let read = ++this.rereads;
    this.rereading = true;
    try {
      let estimate = await this.fetchEstimate();
      if (
        read !== this.rereads ||
        this.isDestroying ||
        this.isDestroyed ||
        !this.confirmedMode
      ) {
        return;
      }
      if (estimate.keyApprovals) {
        this.confirmedApprovals = estimate.keyApprovals;
      }
      if (this.active) {
        this.stopRereading();
      }
    } catch {
      // The next read tries again.
    } finally {
      this.rereading = false;
    }
  };
  setCap = (value: number | null) => {
    this.typedCap = value;
    this.failure = undefined;
  };

  private request(attributes: {
    route: string;
    method: 'GET' | 'POST';
    monthlyCredits?: number;
  }) {
    return new AutomationRequestTool(this.tools!).execute({
      ...attributes,
      realm: this.args.realm,
      automation: this.args.model.id,
    });
  }

  private async fetchEstimate(): Promise<SwitchOnEstimate> {
    let result = await this.request({ route: SWITCH_ON_ROUTE, method: 'GET' });
    if (!result.ok) {
      throw new Error(
        result.errors?.[0] ??
          `Boxel answered with status ${result.status} for the estimate.`,
      );
    }
    return result.body?.data?.attributes as SwitchOnEstimate;
  }

  readEstimate = async () => {
    this.loading = true;
    try {
      this.estimate = await this.fetchEstimate();
      this.estimateFailure = undefined;
    } catch (e) {
      this.estimateFailure = e instanceof Error ? e.message : String(e);
    } finally {
      this.loading = false;
    }
  };

  // Writes the monthly limit to the card, and waits for the realm server to
  // read the card with that limit. The write is a PATCH of that one field,
  // which the realm merges into the card's stored file under the file's write
  // lock, so every other field keeps what the file holds. The copy of the card
  // this page loaded can be older than the file, as when someone pushed the
  // card while the page was open, and is never saved from here: saving it
  // would put the copy's schedule and limits back in place of the newer ones.
  private async writeCap(cap: number) {
    if (!this.args.model.caps) {
      throw new Error(NO_LIMITS);
    }
    // The daily limit `capProblem` checks is the loaded copy's, so the screen
    // checks the typed limit again against the file's own daily limit: the
    // realm takes a monthly limit below it, which leaves the card's limits
    // contradicting each other.
    let current = await new AuthedFetchTool(this.tools!).execute({
      url: this.args.model.id,
      acceptHeader: CARD_MIME_TYPE,
    });
    let daily = current.ok
      ? current.body?.data?.attributes?.caps?.dailyCredits
      : undefined;
    if (typeof daily === 'number' && cap < daily) {
      throw new Error(
        `The monthly limit can’t be below the daily limit of ${tally(daily)} credits. Enter at least ${tally(daily)}, or lower the daily limit in the automation’s editor.`,
      );
    }
    let adoptsFrom = identifyCard(this.args.model.constructor);
    if (!adoptsFrom) {
      throw new Error(
        'Boxel couldn’t tell which kind of card the automation is, so it didn’t save the monthly limit.',
      );
    }
    let saved = await new AuthedFetchTool(this.tools!).execute({
      url: this.args.model.id,
      method: 'PATCH',
      acceptHeader: CARD_MIME_TYPE,
      contentType: CARD_MIME_TYPE,
      body: JSON.stringify({
        data: {
          type: 'card',
          attributes: { caps: { monthlyCredits: cap } },
          meta: { adoptsFrom },
        },
      }),
    });
    if (!saved.ok) {
      throw new Error(
        `Boxel answered with status ${saved.status} when saving the monthly limit.`,
      );
    }
    let started = Date.now();
    for (;;) {
      let estimate = await this.fetchEstimate();
      if (estimate.monthlyCredits === cap) {
        this.estimate = estimate;
        return;
      }
      if (Date.now() - started > CAP_SAVED_WAIT_MS) {
        throw new Error(
          'Boxel hasn’t read the automation with the new monthly limit yet. Try again in a moment.',
        );
      }
      await new Promise((resolve) => setTimeout(resolve, CAP_SAVED_POLL_MS));
    }
  }

  confirm = async () => {
    this.submitted = true;
    let cap = this.cap;
    // The screen the person clicked in decides the route, even when the
    // status changes while the screen waits for the card to save the limit.
    let mode = this.mode;
    if (!this.canConfirm || cap === null) {
      return;
    }
    this.saving = true;
    this.failure = undefined;
    try {
      if (cap !== this.estimate?.monthlyCredits) {
        await this.writeCap(cap);
      }
      let result = await this.request({
        route: mode === 'reconfirm' ? RESUME_ROUTE : SWITCH_ON_ROUTE,
        method: 'POST',
        monthlyCredits: cap,
      });
      if (!result.ok) {
        this.failure =
          result.errors?.[0] ?? `Boxel answered with status ${result.status}.`;
        if (result.status === 409) {
          // The card changed after the screen read it: show the limits the
          // card holds, in place of the one typed.
          this.typedCap = undefined;
          await this.readEstimate();
        }
        return;
      }
      let approvals = result.body?.meta?.keyApprovals as
        | KeyApprovals
        | undefined;
      if (!approvals || approvals.approved) {
        this.open = false;
        return;
      }
      // The automation is on and waits for key approval: the screen stays
      // open on what each approval waits for, and shows what the person
      // approves and the code before the person opens the secure window.
      this.confirmedMode = mode;
      this.confirmedApprovals = approvals;
      this.startRereading();
    } catch (e) {
      this.failure = e instanceof Error ? e.message : String(e);
    } finally {
      this.saving = false;
    }
  };

  <template>
    {{#if this.available}}
      {{! The opener sits in the automation's controls row, beside Preview
          and Run now, as Turn off does for a switched-on automation. }}
      <Button
        @appearance='outlined'
        {{on 'click' this.show}}
        data-test-automation-switch-on
      >{{#if (eq this.mode 'reconfirm')}}<PlayIcon
            width='14'
            height='14'
            aria-hidden='true'
          />{{else}}<PowerIcon
            width='14'
            height='14'
            aria-hidden='true'
          />{{/if}}{{this.openLabel}}</Button>
      <Dialog
        @open={{this.open}}
        @onClose={{this.close}}
        @size='m'
        @label={{this.title}}
      >
        <:title>{{this.title}}</:title>
        <:default>
          <Stack @gap='m' data-test-automation-switch-on-screen>
            {{#if this.reconfirmLead}}
              <p
                data-test-automation-switch-on-reconfirm
              >{{this.reconfirmLead}}</p>
            {{/if}}
            {{#if this.noLimits}}
              <div data-test-automation-switch-on-no-limits>
                <Callout
                  @tone='warning'
                  @title='The automation has no limits'
                >{{NO_LIMITS}}</Callout>
              </div>
            {{/if}}
            {{#if this.confirmedMode}}
              {{#if this.active}}
                <Callout
                  @tone='success'
                  @title='The automation is on'
                  data-test-automation-switch-on-active
                >
                  Every key approval is in place, so Boxel runs the automation
                  each time a trigger fires.
                </Callout>
              {{else}}
                <Callout
                  @tone='warning'
                  @title='The automation is waiting for key approval'
                  data-test-automation-switch-on-waiting
                >
                  {{if
                    (eq this.mode 'reconfirm')
                    'Boxel resumed the automation.'
                    'Boxel turned on the automation.'
                  }}
                  The automation runs nothing until every key approval below is
                  in place.
                </Callout>
                {{#if this.payerApproves}}
                  <Callout
                    @tone='info'
                    @title={{if
                      this.windowBlocked
                      'The browser blocked the popup'
                      'Approve the calls in the popup'
                    }}
                    data-test-automation-switch-on-approve-keys
                  >
                    <:default>
                      <ApprovalToCompare @request={{this.approval.current}}>
                        <Button
                          @size='s'
                          @tone='primary'
                          @appearance='accent'
                          @busy={{this.approval.current.state.checking}}
                          {{on 'click' this.approveKeys}}
                          data-test-automation-switch-on-reopen-window
                        >Approve</Button>
                      </ApprovalToCompare>
                      {{#if this.windowBlocked}}
                        The browser kept Boxel from opening the popup. Press
                        Approve to open the popup, and then approve the calls
                        the automation makes with your keys, in one step.
                      {{else if (eq this.failedWindow 'approve')}}
                        Press Approve to try opening the popup again, and then
                        approve the calls the automation makes with your keys,
                        in one step.
                      {{else if this.windowOpened}}
                        Boxel opened a popup, where you approve the calls the
                        automation makes with your keys, in one step. If you
                        closed the popup, press Approve to open the popup again.
                      {{/if}}
                      Once every key approval is in place, the screen shows the
                      automation as on.
                    </:default>
                  </Callout>
                {{/if}}
              {{/if}}
              <SwitchOnKeyApprovals
                @rows={{this.keyRows}}
                @otherApprovers={{this.otherApprovers}}
                @nobodyYet={{this.nobodyYet}}
                @payerApproves={{false}}
                @confirmed={{true}}
                @windowFailure={{this.windowFailure}}
                @onShareKey={{this.shareKey}}
              />
            {{else if this.estimate}}
              <Descriptions
                @items={{this.estimateItems}}
                @columns={{2}}
                @layout='vertical'
                @bordered={{true}}
                data-test-automation-switch-on-estimate
              >
                <:value as |item|>
                  <span
                    class='switch-on__value'
                    data-test-automation-switch-on-fact={{item.key}}
                  >{{item.value}}</span>
                  <span class='switch-on__hint'>{{this.hintOf item.key}}</span>
                </:value>
              </Descriptions>
              <Callout
                @tone='info'
                @title='What the estimate leaves out'
                data-test-automation-switch-on-left-out
              >
                <ul class='switch-on__list'>
                  <li>The indexing that each run’s saves cause.</li>
                  <li>The daily storage of the files the runs create.</li>
                  <li>File traffic: the data the runs read from and write to
                    files.</li>
                  <li>
                    Runs that a webhook delivery starts, since no schedule
                    predicts webhook deliveries.
                    {{#if this.webhookTriggers.length}}
                      This automation has webhook triggers:
                      {{#each this.webhookTriggers as |label|}}
                        <Token @value={{label}} />
                      {{/each}}
                    {{/if}}
                  </li>
                </ul>
                Boxel counts these charges toward the monthly limit too.
              </Callout>
              <Field
                @label='Monthly limit, in Boxel credits'
                @hint={{this.capHint}}
                @error={{this.capProblem}}
                as |id|
              >
                <NumberInput
                  @controlId={{id}}
                  @value={{this.cap}}
                  @invalid={{if this.capProblem true false}}
                  @min={{0}}
                  @onInput={{this.setCap}}
                  data-test-automation-switch-on-cap
                />
              </Field>
              {{#if @model.realms.length}}
                <Callout
                  @tone='info'
                  @title={{this.otherRealmsTitle}}
                  data-test-automation-switch-on-read-realms
                >
                  {{#if this.writesOtherRealms}}
                    The runs read the cards and files of each workspace below.
                    In a workspace marked “reads and writes”, the runs also save
                    cards and files. Boxel saves the changes in every workspace
                    together once the script finishes. When Boxel can’t save
                    every workspace, Boxel saves nothing. Boxel turns the
                    automation on only when the payer is a realm administrator
                    of each workspace.
                  {{else}}
                    The runs read the cards and files of each workspace below
                    and never change those workspaces. Boxel turns the
                    automation on only when the payer is a realm administrator
                    of each workspace.
                  {{/if}}
                  <ul class='switch-on__list'>
                    {{#each @model.realms as |entry|}}
                      <li
                        data-test-automation-switch-on-read-realm={{entry.realm}}
                        data-test-automation-read-realm-access={{realmAccessOf
                          entry.access
                        }}
                      ><Token @value={{entry.realm}} @wrap={{true}} />
                        <span class='switch-on__access'>{{realmAccessLower
                            entry.access
                          }}</span></li>
                    {{/each}}
                  </ul>
                </Callout>
              {{/if}}
              <SwitchOnKeyApprovals
                @rows={{this.keyRows}}
                @otherApprovers={{this.otherApprovers}}
                @nobodyYet={{this.nobodyYet}}
                @payerApproves={{this.payerApproves}}
                @confirmed={{false}}
                @windowFailure={{this.windowFailure}}
                @onShareKey={{this.shareKey}}
              />
              <Callout
                @tone='info'
                @title='You become the payer'
                data-test-automation-switch-on-payer
              >
                Boxel charges every scheduled run to your credits, and the
                storage of the files the runs create for every day the
                automation exists, whatever the automation’s status. Boxel also
                charges you for the scheduled runs’ file traffic, the data the
                runs read from and write to files. Pausing the automation
                doesn’t stop the storage charge; turning off the automation or
                deleting the files does. The monthly limit stops Boxel from
                starting runs. Any realm administrator can pause the automation,
                or resume the automation and become the payer instead.
              </Callout>
            {{else if this.estimateFailure}}
              <div data-test-automation-switch-on-estimate-failure>
                <Callout
                  @tone='danger'
                  @title='Boxel couldn’t read the estimate'
                >{{this.estimateFailure}}</Callout>
              </div>
            {{else}}
              <LoadingState @label='Reading the estimate' />
            {{/if}}
            {{#if this.failure}}
              <div data-test-automation-switch-on-failure>
                <Callout
                  @tone='danger'
                  @title={{if
                    (eq this.mode 'reconfirm')
                    'Boxel didn’t resume the automation'
                    'Boxel didn’t turn the automation on'
                  }}
                >{{this.failure}}</Callout>
              </div>
            {{/if}}
          </Stack>
        </:default>
        <:footer>
          {{#if this.confirmedMode}}
            <Button
              @appearance={{if this.payerApproves 'outlined'}}
              {{on 'click' this.close}}
              data-test-automation-switch-on-close
            >Close</Button>
          {{else}}
            <Button
              @tone='neutral'
              @appearance='outlined'
              @disabled={{this.saving}}
              {{on 'click' this.close}}
            >Cancel</Button>
            {{#if this.estimateFailure}}
              <Button
                @busy={{this.loading}}
                {{on 'click' this.readEstimate}}
                data-test-automation-switch-on-retry
              >Try again</Button>
            {{else if this.nobodyYet}}
              <Button
                {{on 'click' this.shareKey}}
                data-test-automation-switch-on-share-key
              >Share a key</Button>
            {{else}}
              <Button
                @busy={{this.saving}}
                @disabled={{if this.estimate false true}}
                {{on 'click' this.confirm}}
                data-test-automation-switch-on-confirm
              >{{this.confirmLabel}}</Button>
            {{/if}}
          {{/if}}
        </:footer>
      </Dialog>
    {{/if}}
    <style scoped>
      .switch-on__value {
        display: block;
        font-size: var(--boxel-font-size-md);
        font-weight: 600;
        font-variant-numeric: tabular-nums;
      }
      .switch-on__hint {
        display: block;
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      .switch-on__list {
        margin: var(--boxel-sp-4xs) 0;
        padding-inline-start: var(--boxel-sp-lg);
      }
      .switch-on__access {
        color: var(--muted-foreground);
      }
    </style>
  </template>
}

// A slot's state as a chip.
const SLOT_LOOKS: Record<
  SlotApprovalState,
  { label: string; tone: 'success' | 'warning' | 'danger' | 'neutral' }
> = {
  approved: { label: 'Approved', tone: 'success' },
  waiting: { label: 'Waiting for approval', tone: 'warning' },
  'no-share': { label: 'No shared key', tone: 'warning' },
  'needs-reapproval': { label: 'Needs reapproval', tone: 'warning' },
  'share-suspended': { label: 'Shared key suspended', tone: 'danger' },
  'key-rejected': { label: 'Key rejected', tone: 'danger' },
};

// The button that opens the secure window on the page that fixes a slot.
// Approving is one button for the whole automation, above the rows: the
// secure window gathers every approval the viewer can give into one
// confirmation.
const FIX_LABELS: Record<Exclude<SlotApprovalFix, 'approve'>, string> = {
  'review-changes': 'Review the changes',
  'replace-key': 'Replace the key',
  'swap-key': 'Replace the shared key',
  'share-key': 'Share a key',
};

// The one line the secure window shows as the card's words, per page.
const FIX_REASONS: Record<SlotApprovalFix, string> = {
  approve: 'To approve the calls the automation makes with your keys',
  'review-changes':
    'To review the calls the automation makes that changed since you approved them',
  'replace-key': 'To replace the key the service refused',
  'swap-key': 'To replace the shared key with one of your keys',
  'share-key': 'To share a key the automation can use',
};

// The key a slot uses, as a sentence names the key.
function keyWords(slot: SlotApproval): string {
  if (slot.share) {
    return `the shared key “${slot.share.label}”`;
  }
  if (slot.key) {
    return `the key “${slot.key.name}”`;
  }
  return slot.kind === 'apiKey' ? 'a shared key' : 'the key';
}

// Who acts for a slot, as the subject of a sentence: the viewer, the key's
// owner by Matrix id when ADR 011 lets the viewer see them, or a description.
function ownerWords(slot: SlotApproval): string {
  if (slot.viewerIsKeyOwner) {
    return 'You';
  }
  if (slot.keyOwner) {
    return slot.keyOwner;
  }
  return slot.kind === 'apiKey' && !slot.share
    ? 'The owner of a shared key'
    : 'The key’s owner';
}

// Why a share is suspended, and who brings the share back, as sentences.
function suspendedSentence(slot: SlotApproval): string {
  let key = keyWords(slot);
  switch (slot.share?.suspensionReason) {
    case 'owner-lost-write':
      return `Boxel suspended ${key} because the key’s owner is no longer a realm administrator. A realm administrator needs to replace the shared key with another key.`;
    case 'key-deleted':
      return `Boxel suspended ${key} because the key’s owner deleted the key. A realm administrator needs to replace the shared key with another key.`;
    default: {
      let who = slot.share?.suspendedByViewer
        ? 'You'
        : (slot.share?.suspendedBy ?? 'A realm administrator');
      return `${who} suspended ${key}. A realm administrator needs to resume the shared key, or replace the shared key with another key.`;
    }
  }
}

// What a slot's state means, and who acts on it, as a sentence.
function slotSentence(slot: SlotApproval): string {
  let who = ownerWords(slot);
  let key = keyWords(slot);
  switch (slot.state) {
    case 'approved':
      return `${who} approved the automation’s use of ${key}.`;
    case 'waiting':
      return slot.viewerIsKeyOwner
        ? `You need to approve the automation’s use of ${key}.`
        : `${who} needs to approve the automation’s use of ${key}.`;
    case 'no-share':
      return 'Nobody has shared a key for this service in this workspace. A realm administrator needs to share a key, and the key’s owner then needs to approve the automation’s use of the key.';
    case 'needs-reapproval':
      return slot.viewerIsKeyOwner
        ? `The service request changed since you approved the request. You need to review the changes before Boxel uses ${key} again.`
        : `The service request changed since ${lowerFirst(who)} approved the request. ${who} needs to review the changes before Boxel uses ${key} again.`;
    case 'share-suspended':
      return suspendedSentence(slot);
    case 'key-rejected':
      if (slot.viewerIsKeyOwner) {
        return `The service refused ${key}. You need to replace the key, or sign in to the service again.`;
      }
      // A refused share is also any realm administrator's to fix, by
      // replacing the shared key with one of their own keys.
      return slot.fix === 'swap-key'
        ? `The service refused ${key}. A realm administrator needs to replace the shared key with another key, or ${lowerFirst(who)} needs to replace the key.`
        : `The service refused ${key}. ${who} needs to replace the key, or sign in to the service again.`;
  }
}

// Whether some key of the automation waits on the viewer's approval.
function waitsOnViewerApproval(approvals: KeyApprovalStatus): boolean {
  return approvals.operations.some(({ slots }) =>
    slots.some(({ fix }) => fix === 'approve'),
  );
}

// Each declared operation of a switched-on automation, with where each of the
// operation's keys stands and, for a key the viewer can fix, the secure
// window page that fixes it. The section reads the automation's status,
// which an `automation` event refreshes, so an approval, a share or a
// replaced key shows without a reload.
class KeyApprovalsSection extends GlimmerComponent<{
  Args: {
    approvals: KeyApprovalStatus;
    // What the viewer approves, when any key waits on the viewer.
    approval: ApprovalRead;
    automation: string | undefined;
    realm: string | undefined;
    tools: Tools | undefined;
  };
}> {
  // The fix whose secure window page the browser blocked, and why opening
  // the secure window failed, if it did.
  @tracked blockedFix: SlotApprovalFix | undefined;
  @tracked windowFailure: string | undefined;

  // The button that opens the blocked page again, as the blocked callout
  // names it.
  get blockedButton() {
    let fix = this.blockedFix;
    return fix === 'approve'
      ? 'Approve your keys'
      : fix
        ? FIX_LABELS[fix]
        : undefined;
  }

  get lead() {
    let slots = this.args.approvals.operations.flatMap(({ slots }) => slots);
    if (!this.args.approvals.approved) {
      return 'Boxel holds every run until the owner of each key marked below approves the automation’s use of the key.';
    }
    return slots.every(({ state }) => state === 'approved')
      ? 'The owner of each key the automation uses approved the automation’s use of the key. Each approval lasts until someone changes the calls the automation makes, its webhook triggers or who pays for the automation, or raises a limit.'
      : 'The owner of each key the automation uses approved the automation’s use of the key, but a run that uses a key marked below fails until someone fixes the key.';
  }
  get operations() {
    return this.args.approvals.operations.filter(
      ({ state, slots }) => state === 'unavailable' || slots.length > 0,
    );
  }
  // Whether the viewer can approve any key the automation still waits on.
  get viewerApproves() {
    return (
      Boolean(this.args.tools) && waitsOnViewerApproval(this.args.approvals)
    );
  }
  look = (slot: SlotApproval) => SLOT_LOOKS[slot.state];
  sentence = (slot: SlotApproval) => slotSentence(slot);
  fixLabel = (slot: SlotApproval) =>
    slot.fix && slot.fix !== 'approve' ? FIX_LABELS[slot.fix] : undefined;
  // Whether the row offers its own fix: every fix but approving, which the
  // button above the rows covers, and only where the card can open the
  // secure window.
  offersFix = (slot: SlotApproval) =>
    Boolean(this.args.tools && this.fixLabel(slot));
  // The fix button's accessible name, which names the operation, since rows
  // can share a button's label.
  fixName = (operation: OperationApproval, slot: SlotApproval) =>
    `${this.fixLabel(slot)} for ${operation.operation} on ${operation.targetType.name}`;
  approve = async () => {
    if (await this.args.approval.stillHolds()) {
      await this.open(
        { mode: 'approve', automation: this.args.automation },
        'approve',
      );
    }
  };
  fix = (operation: OperationApproval, slot: SlotApproval) => {
    let { realm } = this.args;
    if (!slot.fix || slot.fix === 'approve') {
      return;
    }
    let input =
      slot.fix === 'share-key'
        ? { mode: 'share-key', realm }
        : slot.fix === 'swap-key'
          ? { mode: 'swap-key', realm, share: slot.share?.id }
          : {
              mode: slot.fix,
              module: operation.targetType.module,
              name: operation.targetType.name,
              realm,
              operation: operation.operation,
            };
    return this.open(input, slot.fix);
  };
  private open = async (
    input: Record<string, string | undefined>,
    fix: SlotApprovalFix,
  ) => {
    let { tools } = this.args;
    if (!tools) {
      return;
    }
    this.windowFailure = undefined;
    this.blockedFix = undefined;
    try {
      let result = await new OpenSecureWindowTool(tools).execute({
        ...input,
        reason: FIX_REASONS[fix],
      });
      this.blockedFix = result?.status === 'blocked' ? fix : undefined;
    } catch (e) {
      this.windowFailure = e instanceof Error ? e.message : String(e);
    }
  };

  <template>
    <p class='key-approvals__lead' data-test-automation-key-approvals-lead>
      {{this.lead}}
    </p>
    {{#if this.viewerApproves}}
      <div class='key-approvals__approve'>
        <ApprovalToCompare @request={{@approval}}>
          <Button
            @appearance='outlined'
            @size='s'
            @busy={{@approval.state.checking}}
            data-test-automation-key-approval-fix='approve'
            {{on 'click' this.approve}}
          >Approve your keys</Button>
        </ApprovalToCompare>
      </div>
    {{/if}}
    {{#if this.blockedFix}}
      <Callout
        @tone='warning'
        @title='The browser blocked the popup'
        data-test-automation-key-approvals-window-blocked
      >
        The browser kept Boxel from opening the popup. Press
        {{this.blockedButton}}
        to open the popup.
      </Callout>
    {{/if}}
    {{#if this.windowFailure}}
      <Callout
        @tone='danger'
        @title='Boxel couldn’t open the popup'
        data-test-automation-key-approvals-window-failure
      >
        {{this.windowFailure}}
      </Callout>
    {{/if}}
    <ul class='key-approvals'>
      {{#each this.operations as |operation|}}
        <li
          class='key-approvals__operation'
          data-test-automation-key-approval={{operation.operation}}
        >
          <h3 class='key-approvals__name'>
            <Token @value={{operation.operation}} />
            on
            {{operation.targetType.name}}
          </h3>
          {{#if (eq operation.state 'unavailable')}}
            <Item
              @size='s'
              @wrap={{true}}
              @alignStart={{true}}
              data-test-automation-key-approval-unavailable
            >
              <:leading>
                <Chip @label='Unavailable' @tone='neutral' />
              </:leading>
              <:description>
                Boxel can’t read this outside service in this workspace, so a
                run can’t call the service. A realm administrator needs to fix
                the outside service in the edit view.
              </:description>
            </Item>
          {{/if}}
          {{#each operation.slots as |slot|}}
            {{#let (this.look slot) as |look|}}
              <Item
                @size='s'
                @wrap={{true}}
                @alignStart={{true}}
                data-test-automation-key-approval-slot={{slot.slot}}
                data-test-automation-key-approval-state={{slot.state}}
              >
                <:leading>
                  <Chip @label={{look.label}} @tone={{look.tone}} />
                </:leading>
                <:description>
                  <span
                    data-test-automation-key-approval-sentence
                  >{{this.sentence slot}}</span>
                  {{#if slot.approvedAt}}
                    <span
                      class='key-approvals__since'
                      data-test-automation-key-approval-since
                    >
                      Approved
                      <FormatDate
                        @date={{slot.approvedAt}}
                        @month='short'
                        @day='numeric'
                        @year='numeric'
                      />
                    </span>
                  {{/if}}
                </:description>
                <:actions>
                  {{#if (this.offersFix slot)}}
                    <Button
                      @appearance='outlined'
                      @size='s'
                      aria-label={{this.fixName operation slot}}
                      data-test-automation-key-approval-fix={{slot.fix}}
                      {{on 'click' (fn this.fix operation slot)}}
                    >{{this.fixLabel slot}}</Button>
                  {{/if}}
                </:actions>
              </Item>
            {{/let}}
          {{/each}}
        </li>
      {{/each}}
    </ul>
    <style scoped>
      .key-approvals__approve {
        margin-block: var(--boxel-sp-xs) var(--boxel-sp-sm);
      }
      .key-approvals {
        list-style: none;
        padding: 0;
        display: grid;
        gap: var(--boxel-sp);
      }
      .key-approvals__operation {
        display: grid;
        gap: var(--boxel-sp-xs);
      }
      .key-approvals__name {
        font: inherit;
        font-weight: 600;
      }
      .key-approvals__since {
        display: block;
      }
    </style>
  </template>
}

// How many storage charges a storage route that doesn't say whether it left
// older ones out lists at most.
const OLDER_SERVER_CHARGES_LISTED = 30;

// The month a YYYY-MM-DD day falls in, as the YYYY-MM-01 day that starts it.
function monthOf(day: string): string {
  return `${day.slice(0, 7)}-01`;
}

// A YYYY-MM-01 day's month in words, as the charge history's toggles name it.
function monthWords(month: string): string {
  return new Date(`${month}T00:00:00Z`).toLocaleDateString('en-US', {
    month: 'long',
    year: 'numeric',
    timeZone: 'UTC',
  });
}

// A cell of the charge history's first column: a month or one charge's days,
// each with the days Boxel billed, or the total. The days are words under the
// period, so the credits are the table's only column of figures.
type ChargePeriodCell =
  | { kind: 'month'; month: string; days: number }
  | { kind: 'span'; firstDay: string; lastDay: string; days: number }
  | { kind: 'total' };
// A cell of the charge history's bytes column: the bytes billed a day.
type ChargeBytesCell = { fileBytes: number; indexBytes: number } | undefined;

// The bytes billed a day over several charges, each weighted by the days it
// billed.
function bytesADay(charges: StorageCharge[]): ChargeBytesCell {
  let days = 0;
  let fileByteDays = 0;
  let indexByteDays = 0;
  for (let charge of charges) {
    if (charge.fileBytes == null || !charge.days) {
      continue;
    }
    days += charge.days;
    fileByteDays += charge.fileBytes * charge.days;
    indexByteDays += (charge.indexBytes ?? 0) * charge.days;
  }
  return days
    ? {
        fileBytes: Math.round(fileByteDays / days),
        indexBytes: Math.round(indexByteDays / days),
      }
    : undefined;
}

// What the automation cost, as the realm server's `_automation-cost` route
// answers it: what Boxel charged the payer on each of the last 30 UTC days
// and in each of the last 12 UTC months (oldest first, every span listed),
// by kind, with the number of the automation's own runs; the daily and
// monthly limits the payer agreed to; and the changes a chart marks. A span's
// `credits`, `total` and `runs` are the charges the limits count. Boxel
// charges Previews and Run nows to the person who starts them, so the limits
// don't count Previews and Run nows; `byHand` gives what the automation's
// Previews and Run nows were charged over the span, apart. A server that
// doesn't give `byHand` reads as no Previews or Run nows.
type CostKind =
  | 'ai'
  | 'runTime'
  | 'outsideCalls'
  | 'storage'
  | 'fileTraffic'
  | 'indexing'
  | 'other';
interface CostCharges {
  credits: Partial<Record<CostKind, number>>;
  total: number;
  runs: number;
}
interface CostSpan extends CostCharges {
  byHand?: CostCharges;
}

// The credits a span's Previews and Run nows were charged, by kind, and how
// many Previews and Run nows started in the span.
function byHandOf(span: CostSpan): CostCharges {
  return {
    credits: span.byHand?.credits ?? {},
    total: span.byHand?.total ?? 0,
    runs: span.byHand?.runs ?? 0,
  };
}

// The legend's, the tooltip's and the table's name for what Previews and Run
// nows cost.
const BY_HAND_LABEL = 'Run now and Preview';

// Who pays for Previews and Run nows, in words that follow a count of them.
const BY_HAND_PAYER = 'which Boxel charges to the person who starts the run';

// A count of Previews and Run nows in words: "1 Run now or Preview", "3 Run
// nows and Previews".
function byHandRunsWords(runs: number): string {
  return runs === 1
    ? '1 Run now or Preview'
    : `${tally(runs)} Run nows and Previews`;
}

// A bar's segments for one set of charges: each kind with credits, in the
// kinds' stacking order, as tall as its share.
function segmentsOf(credits: Partial<Record<CostKind, number>>) {
  return COST_KINDS.map(({ kind, label }) => ({
    kind,
    label,
    credits: credits[kind] ?? 0,
  }))
    .filter(({ credits }) => credits > 0)
    .map((segment) => ({
      ...segment,
      style: htmlSafe(`flex-grow: ${segment.credits}`),
    }));
}
interface CostChange {
  at: string;
  day: string;
  kinds: ('switched-on' | 'switched-off' | 'state' | 'payer' | 'limits')[];
  state: string;
  pauseReason: string | null;
  dailyCredits: number | null;
  monthlyCredits: number | null;
}
interface AutomationCost {
  today: string;
  switchedOn: boolean;
  dailyCredits: number | null;
  monthlyCredits: number | null;
  days: (CostSpan & { day: string })[];
  months: (CostSpan & { month: string })[];
  changes: CostChange[];
}

// The charge kinds, in the order a bar stacks them from the baseline up and
// the legend lists them, each with its color. The chart opts out of the
// theme's `--chart-1` to `--chart-5` on purpose: a theme's chart colors are
// not checked for adjacent-pair color-vision separation, and these six are,
// in this stacking order, in light and dark (the dark steps follow Boxel's
// dark scheme). A charge of a kind the server adds later stacks on top in a
// neutral gray.
const COST_KINDS: { kind: CostKind; label: string }[] = [
  { kind: 'ai', label: 'AI' },
  { kind: 'runTime', label: 'Run time' },
  { kind: 'outsideCalls', label: 'Outside calls' },
  { kind: 'storage', label: 'Storage' },
  { kind: 'fileTraffic', label: 'File traffic' },
  { kind: 'indexing', label: 'Indexing' },
  { kind: 'other', label: 'Other charges' },
];

// A change in words, for a bar's tooltip and the table: what changed, with
// the new limits where a limit changed.
function costChangeWords(change: CostChange): string[] {
  let words: string[] = [];
  for (let kind of change.kinds) {
    if (kind === 'switched-on') {
      words.push('A realm administrator turned the automation on');
    } else if (kind === 'switched-off') {
      words.push('Turned off');
    } else if (kind === 'payer') {
      words.push('Another person became the payer');
    } else if (kind === 'state') {
      words.push(
        change.state === 'paused'
          ? automationPausedReason(change.pauseReason)
          : change.state === 'waiting-for-credits'
            ? 'Waiting for credits'
            : change.state === 'waiting-for-key-approval'
              ? 'Waiting for key approval'
              : change.state === 'done'
                ? 'Done'
                : 'Running again',
      );
    } else if (kind === 'limits') {
      let limits = [
        change.dailyCredits != null
          ? `daily limit ${tally(change.dailyCredits)}`
          : 'no daily limit',
        change.monthlyCredits != null
          ? `monthly limit ${tally(change.monthlyCredits)}`
          : 'no monthly limit',
      ];
      words.push(
        `A realm administrator changed the limits: ${limits.join(', ')}`,
      );
    }
  }
  return words;
}

// A whole number of credits, as the card shows every credit figure: charges
// split between run time and outside calls in fractions of a credit.
function wholeCredits(n: number): string {
  return tally(Math.round(n));
}

// A daily charge in whole credits, with its unit. A few small files cost a
// fraction of a credit a day, which reads as less than 1 credit.
function creditsADay(n: number): string {
  return creditsPhrase(n);
}

// An axis tick in compact form past 10,000: 0 / 5K / 10K. The fraction digits
// keep a tick a step of 2.5 lands on exact: 12.5K, never a rounded 13K.
function tickWords(n: number, top: number): string {
  return top >= 10_000
    ? n.toLocaleString('en-US', {
        notation: 'compact',
        maximumFractionDigits: 2,
      })
    : tally(n);
}

// A y axis that reaches at least `n`: a clean step between ticks (1, 2 or 5
// times a power of ten, or 2.5 times one from 25 up, so every tick is a whole
// number of credits) and the top tick, at most five steps up. The step is the
// smallest that fits `n` in five, which keeps the top within a step of `n`.
// An axis with nothing to reach goes from 0 to 10.
const MOST_AXIS_STEPS = 5;
function niceAxis(n: number): { top: number; step: number } {
  if (n <= 0) {
    return { top: 10, step: 5 };
  }
  let rough = n / MOST_AXIS_STEPS;
  let power = 10 ** Math.floor(Math.log10(rough));
  let step =
    [1, 2, 2.5, 5, 10]
      .map((factor) => factor * power)
      .find((candidate) => candidate >= rough && Number.isInteger(candidate)) ??
    10 * power;
  step = Math.max(1, step);
  return { top: Math.ceil(n / step) * step, step };
}

// The share of the limit from which a chart draws the limit, stretching its
// axis to take the limit in. Below it the axis follows the tallest bar alone,
// so bars far under the limit fill the chart instead of a strip along its
// baseline, and the legend names the limit instead. From it up, the limit
// is near enough to matter. Taking the limit in, with the label's room and
// the axis rounded up to a clean top, leaves the tallest bar at over two
// fifths of the chart's height for a limit of 10 credits or more (a third
// for the smallest limits, whose ticks stay whole credits).
const COST_LIMIT_SHOWN_SHARE = 0.66;
// Room above the tallest bar, so it doesn't touch the top of the chart.
const COST_BAR_HEADROOM = 1.05;
// Room above the limit for the limit's label, which sits on the line.
const COST_LIMIT_HEADROOM = 1.15;

// One bar of a cost chart: a day or a month.
interface CostBar {
  key: string;
  // The axis label, shown on some bars only.
  tick: string | undefined;
  // A tick a narrow chart leaves out, so the ticks it keeps don't collide.
  minorTick?: boolean;
  // The bar's span in words, for the tooltip and the bar's name.
  name: string;
  span: CostSpan;
  // The credits a month in progress is on pace to add by the month's end.
  pace?: number;
  changes: string[];
}

// A stacked bar chart of what the automation cost per day or per month: one
// bar a span, the charges the limit counts split by charge kind, with the
// span's Previews and Run nows split by kind in faded, hatched kind
// colors on top; the limit as a
// labeled line once the charges the limit counts come near it; the credits a
// month in progress is on pace for as a dashed line when they fit under the
// top of the axis; and a mark over each span where the payer, the state or
// the limits changed. The limit and the pace compare the charges the limit
// counts alone. Hovering, focusing or tapping a bar shows the span's total
// the limit counts, each kind's credits and share, the runs, the Previews'
// and Run nows' credits apart, and the changes. A table holds the same
// numbers.
class CostChart extends GlimmerComponent<{
  Args: {
    label: string;
    bars: CostBar[];
    limit: number | null;
    limitLabel: string;
    spanHeader: string;
  };
}> {
  @tracked active: number | undefined;
  @tracked pinned = false;

  // The tallest bar: the credits Boxel charged in a span, the Previews and
  // Run nows on top of the charges the limit counts. A month's pace is a
  // projection, not a charge, so the pace never stretches the axis.
  get highest() {
    return Math.max(
      0,
      ...this.args.bars.map(({ span }) => span.total + byHandOf(span).total),
    );
  }
  // Whether the chart draws the limit: when the tallest bar comes near it or
  // past it, or when there are no bars to squash. This frames the axis
  // alone: the line still marks the limit on the charges the limit counts,
  // which each bar stacks below its faded, hatched Previews and Run nows.
  get showsLimit() {
    let { limit } = this.args;
    if (limit == null) {
      return false;
    }
    let highest = this.highest;
    return highest === 0 || highest >= limit * COST_LIMIT_SHOWN_SHARE;
  }
  get axis() {
    let reach = this.highest * COST_BAR_HEADROOM;
    if (this.showsLimit) {
      reach = Math.max(reach, (this.args.limit ?? 0) * COST_LIMIT_HEADROOM);
    }
    return niceAxis(reach);
  }
  get top() {
    return this.axis.top;
  }
  get ticks() {
    let { top, step } = this.axis;
    return Array.from(
      { length: Math.round(top / step) + 1 },
      (_, index) => top - index * step,
    ).map((value) => ({
      value,
      words: tickWords(value, top),
      style: htmlSafe(`bottom: ${(value / top) * 100}%`),
    }));
  }
  // The credits the month in progress is on pace for by the month's end: its
  // credits so far plus its pace.
  get paceTotal() {
    let bar = this.args.bars.find(({ pace }) => (pace ?? 0) > 0);
    return bar ? bar.span.total + (bar.pace ?? 0) : undefined;
  }
  // Whether the chart draws the pace: only when the pace fits under the top
  // of the axis, which the credits charged set.
  get showsPace() {
    let paceTotal = this.paceTotal;
    return paceTotal != null && paceTotal <= this.top;
  }
  get paceStyle() {
    let paceTotal = this.paceTotal;
    return paceTotal == null || !this.showsPace
      ? undefined
      : htmlSafe(`bottom: ${(paceTotal / this.top) * 100}%`);
  }
  // The legend carries the pace's figure, so no label on the line covers the
  // bars or rises past the top of the chart.
  get paceWords() {
    let paceTotal = this.paceTotal;
    return paceTotal == null || !this.showsPace
      ? undefined
      : `On pace for ${wholeCredits(paceTotal)} by month’s end`;
  }
  // The legend names a pace the chart leaves off its axis, as it names a
  // limit above the chart, so the month's projection stays in view.
  get paceAboveWords() {
    let paceTotal = this.paceTotal;
    return paceTotal == null || this.showsPace
      ? undefined
      : `On pace for ${wholeCredits(paceTotal)} by month’s end, above the top of the chart`;
  }
  get limitStyle() {
    let { limit } = this.args;
    return limit == null || !this.showsLimit
      ? undefined
      : htmlSafe(`bottom: ${(limit / this.top) * 100}%`);
  }
  get limitWords() {
    let { limit, limitLabel } = this.args;
    return limit == null || !this.showsLimit
      ? undefined
      : `${limitLabel} ${tally(limit)}`;
  }
  // The legend names a limit the chart leaves off its axis, so the chart
  // names every limit the payer agreed to.
  get limitAboveWords() {
    let { limit, limitLabel } = this.args;
    return limit == null || this.showsLimit
      ? undefined
      : `${limitLabel} ${tally(limit)}, above the top of the chart`;
  }
  // Each bar stacks the charges the limit counts by kind, then the Previews
  // and Run nows by kind in faded, hatched kind colors, so the solid colors
  // are the part of the bar the limit counts.
  get columns() {
    let top = this.top;
    return this.args.bars.map((bar, index) => {
      let byHand = byHandOf(bar.span);
      let byHandSegments = segmentsOf(byHand.credits);
      return {
        bar,
        index,
        counted: segmentsOf(bar.span.credits),
        byHand: byHandSegments,
        stackStyle: htmlSafe(
          `height: ${((bar.span.total + byHand.total) / top) * 100}%`,
        ),
        name: this.barName(bar),
      };
    });
  }
  barName(bar: CostBar) {
    let byHand = byHandOf(bar.span);
    let anyByHand = byHand.total > 0 || byHand.runs > 0;
    let parts = [
      `${bar.name}: ${wholeCredits(bar.span.total)} credits${anyByHand ? ' the limits count' : ''}`,
      ...COST_KINDS.filter(({ kind }) => bar.span.credits[kind]).map(
        ({ kind, label }) =>
          `${label} ${wholeCredits(bar.span.credits[kind] ?? 0)}`,
      ),
      `${tally(bar.span.runs)} ${bar.span.runs === 1 ? 'run' : 'runs'}`,
    ];
    if (bar.pace) {
      parts.push(
        `on pace for ${wholeCredits(bar.span.total + bar.pace)} credits`,
      );
    }
    if (anyByHand) {
      parts.push(
        `${BY_HAND_LABEL} ${wholeCredits(byHand.total)} credits`,
        ...COST_KINDS.filter(({ kind }) => byHand.credits[kind]).map(
          ({ kind, label }) =>
            `${label} ${wholeCredits(byHand.credits[kind] ?? 0)}`,
        ),
        `${byHandRunsWords(byHand.runs)}, ${BY_HAND_PAYER}`,
      );
    }
    return [...parts, ...bar.changes].join(', ');
  }
  get legend() {
    let shown = new Set(
      this.args.bars.flatMap(({ span }) =>
        [span.credits, byHandOf(span).credits].flatMap((credits) =>
          (Object.keys(credits) as CostKind[]).filter(
            (kind) => (credits[kind] ?? 0) > 0,
          ),
        ),
      ),
    );
    return COST_KINDS.filter(
      ({ kind }) => kind !== 'other' || shown.has('other'),
    );
  }
  // Whether any span has Previews or Run nows to show.
  get anyByHand() {
    return this.args.bars.some(({ span }) => byHandOf(span).total > 0);
  }
  get tip() {
    let index = this.active;
    let bar = index === undefined ? undefined : this.args.bars[index];
    if (!bar || index === undefined) {
      return undefined;
    }
    let total = bar.span.total;
    let n = this.args.bars.length;
    // The tip sits beside its bar, on the side with more room, so it never
    // hides the bar it describes.
    let center = ((index + 0.5) / n) * 100;
    let align = center < 50 ? 'after' : 'before';
    return {
      name: bar.name,
      total: wholeCredits(total),
      pace:
        bar.pace && bar.pace > 0
          ? wholeCredits(bar.span.total + bar.pace)
          : undefined,
      runs: `${tally(bar.span.runs)} ${bar.span.runs === 1 ? 'run' : 'runs'}`,
      kinds: COST_KINDS.filter(({ kind }) => bar.span.credits[kind]).map(
        ({ kind, label }) => {
          let credits = bar.span.credits[kind] ?? 0;
          return {
            kind,
            label,
            credits: wholeCredits(credits),
            share: total
              ? `${Math.round((credits / total) * 100).toLocaleString('en-US')}%`
              : '',
          };
        },
      ),
      byHand: this.byHandTip(bar),
      changes: bar.changes,
      align,
      style: htmlSafe(`left: ${center}%`),
    };
  }
  // The tooltip's Previews and Run nows, apart from the total the limit
  // counts, when the span has any.
  byHandTip(bar: CostBar) {
    let byHand = byHandOf(bar.span);
    if (byHand.total <= 0 && byHand.runs <= 0) {
      return undefined;
    }
    return {
      credits: wholeCredits(byHand.total),
      kinds: COST_KINDS.filter(({ kind }) => byHand.credits[kind]).map(
        ({ kind, label }) => ({
          kind,
          label,
          credits: wholeCredits(byHand.credits[kind] ?? 0),
        }),
      ),
      runs: `${byHandRunsWords(byHand.runs)}, ${BY_HAND_PAYER}`,
    };
  }
  get tableRows() {
    return this.args.bars.map((bar) => {
      let byHand = byHandOf(bar.span);
      return {
        key: bar.key,
        name: bar.name,
        kinds: COST_KINDS.map(({ kind }) =>
          wholeCredits(bar.span.credits[kind] ?? 0),
        ),
        total: wholeCredits(bar.span.total),
        runs: tally(bar.span.runs),
        byHandKinds: COST_KINDS.map(({ kind }) =>
          wholeCredits(byHand.credits[kind] ?? 0),
        ),
        byHand: wholeCredits(byHand.total),
        byHandRuns: tally(byHand.runs),
        changes: bar.changes.join('; '),
      };
    });
  }
  // The columns under each of the table's two headings: every kind, the
  // total and the count.
  get groupSpan() {
    return COST_KINDS.length + 2;
  }
  show = (index: number) => {
    if (!this.pinned) {
      this.active = index;
    }
  };
  hide = () => {
    if (!this.pinned) {
      this.active = undefined;
    }
  };
  // A tap pins the bar's tip, and a second tap on the same bar lets go.
  toggle = (index: number) => {
    if (this.pinned && this.active === index) {
      this.pinned = false;
      this.active = undefined;
    } else {
      this.pinned = true;
      this.active = index;
    }
  };
  blur = () => {
    this.pinned = false;
    this.active = undefined;
  };
  isActive = (index: number) => this.active === index;
  isPinned = (index: number) => this.pinned && this.active === index;
  // Escape lets go of a shown tip. It stops there, so operator mode doesn't
  // also take it as closing the card.
  keydown = (event: Event) => {
    if (
      (event as KeyboardEvent).key === 'Escape' &&
      this.active !== undefined
    ) {
      event.stopPropagation();
      this.pinned = false;
      this.active = undefined;
    }
  };

  <template>
    <figure class='cost-chart' data-test-automation-cost-chart={{@spanHeader}}>
      <figcaption class='cost-chart__label'>{{@label}}</figcaption>
      <div class='cost-chart__frame'>
        <div class='cost-chart__axis' aria-hidden='true'>
          {{#each this.ticks as |tick|}}
            <span
              class='cost-chart__tick'
              style={{tick.style}}
              data-test-automation-cost-tick
            >
              {{tick.words}}
            </span>
          {{/each}}
        </div>
        <div class='cost-chart__plot'>
          {{#each this.ticks as |tick|}}
            <span
              class='cost-chart__grid'
              style={{tick.style}}
              aria-hidden='true'
            ></span>
          {{/each}}
          <ol class='cost-chart__bars'>
            {{#each this.columns as |column|}}
              <li class='cost-chart__slot'>
                <button
                  type='button'
                  class='cost-chart__bar'
                  aria-label={{column.name}}
                  aria-pressed={{if
                    (this.isPinned column.index)
                    'true'
                    'false'
                  }}
                  data-active={{if (this.isActive column.index) 'true'}}
                  data-test-automation-cost-bar={{column.bar.key}}
                  {{on 'mouseenter' (fn this.show column.index)}}
                  {{on 'mouseleave' this.hide}}
                  {{on 'focus' (fn this.show column.index)}}
                  {{on 'blur' this.blur}}
                  {{on 'click' (fn this.toggle column.index)}}
                  {{on 'keydown' this.keydown}}
                >
                  {{#if column.bar.changes.length}}
                    <span
                      class='cost-chart__mark'
                      aria-hidden='true'
                      data-test-automation-cost-change={{column.bar.key}}
                    ></span>
                  {{/if}}
                  <span class='cost-chart__column'>
                    <span
                      class='cost-chart__stack'
                      style={{column.stackStyle}}
                      data-test-automation-cost-stack
                    >
                      {{#each column.counted as |segment|}}
                        <span
                          class='cost-chart__segment'
                          data-kind={{segment.kind}}
                          style={{segment.style}}
                          data-test-automation-cost-segment={{segment.kind}}
                        ></span>
                      {{/each}}
                      {{#each column.byHand as |segment|}}
                        <span
                          class='cost-chart__segment'
                          data-kind={{segment.kind}}
                          data-by-hand='true'
                          style={{segment.style}}
                          data-test-automation-cost-by-hand-segment={{segment.kind}}
                        ></span>
                      {{/each}}
                    </span>
                  </span>
                </button>
              </li>
            {{/each}}
          </ol>
          {{#if this.paceStyle}}
            <div
              class='cost-chart__pace'
              style={{this.paceStyle}}
              aria-hidden='true'
              data-test-automation-cost-pace
            ></div>
          {{/if}}
          {{#if this.limitStyle}}
            <div
              class='cost-chart__limit'
              style={{this.limitStyle}}
              data-test-automation-cost-limit
            >
              <span class='cost-chart__limit-label'>{{this.limitWords}}</span>
            </div>
          {{/if}}
          {{#if this.tip}}
            <div
              class='cost-chart__tip'
              data-align={{this.tip.align}}
              style={{this.tip.style}}
              aria-hidden='true'
              data-test-automation-cost-tip
            >
              <p class='cost-chart__tip-name'>{{this.tip.name}}</p>
              <p class='cost-chart__tip-total'>
                {{this.tip.total}}
                credits
                {{#if this.tip.byHand}}
                  <span class='cost-chart__tip-note'>the limits count</span>
                {{/if}}
                {{#if this.tip.pace}}
                  <span class='cost-chart__tip-note'>on pace for
                    {{this.tip.pace}}</span>
                {{/if}}
              </p>
              {{#if this.tip.kinds.length}}
                <ul class='cost-chart__tip-kinds'>
                  {{#each this.tip.kinds as |row|}}
                    <li>
                      <span
                        class='cost-chart__key'
                        data-kind={{row.kind}}
                        aria-hidden='true'
                      ></span>
                      <span class='cost-chart__tip-kind'>{{row.label}}</span>
                      <span
                        class='cost-chart__tip-figure'
                      >{{row.credits}}</span>
                      <span class='cost-chart__tip-share'>{{row.share}}</span>
                    </li>
                  {{/each}}
                </ul>
              {{/if}}
              <p class='cost-chart__tip-note'>{{this.tip.runs}}</p>
              {{#if this.tip.byHand}}
                <div
                  class='cost-chart__tip-by-hand'
                  data-test-automation-cost-tip-by-hand
                >
                  <p class='cost-chart__tip-total'>
                    {{this.tip.byHand.credits}}
                    credits
                    <span class='cost-chart__tip-note'>{{BY_HAND_LABEL}}</span>
                  </p>
                  <ul class='cost-chart__tip-kinds'>
                    {{#each this.tip.byHand.kinds as |row|}}
                      <li>
                        <span
                          class='cost-chart__key'
                          data-kind={{row.kind}}
                          data-by-hand='true'
                          aria-hidden='true'
                        ></span>
                        <span class='cost-chart__tip-kind'>{{row.label}}</span>
                        <span
                          class='cost-chart__tip-figure'
                        >{{row.credits}}</span>
                        <span class='cost-chart__tip-share'></span>
                      </li>
                    {{/each}}
                  </ul>
                  <p class='cost-chart__tip-note'>{{this.tip.byHand.runs}}</p>
                </div>
              {{/if}}
              {{#each this.tip.changes as |change|}}
                <p class='cost-chart__tip-change'>{{change}}</p>
              {{/each}}
            </div>
          {{/if}}
        </div>
        <ol class='cost-chart__ticks' aria-hidden='true'>
          {{#each @bars as |bar|}}
            <li data-minor={{if bar.minorTick 'true'}}>{{bar.tick}}</li>
          {{/each}}
        </ol>
      </div>
      <ul class='cost-chart__legend'>
        {{#each this.legend as |entry|}}
          <li>
            <span
              class='cost-chart__key'
              data-kind={{entry.kind}}
              aria-hidden='true'
            ></span>
            {{entry.label}}
          </li>
        {{/each}}
        {{#if this.anyByHand}}
          <li data-test-automation-cost-by-hand-legend>
            <span
              class='cost-chart__key'
              data-kind='byHand'
              data-by-hand='true'
              aria-hidden='true'
            ></span>
            Faded and hatched:
            {{BY_HAND_LABEL}},
            {{BY_HAND_PAYER}}
          </li>
        {{/if}}
        {{#if this.paceWords}}
          <li data-test-automation-cost-pace-legend>
            <span
              class='cost-chart__key'
              data-kind='pace'
              aria-hidden='true'
            ></span>
            {{this.paceWords}}
          </li>
        {{/if}}
        {{#if this.limitWords}}
          <li>
            <span
              class='cost-chart__key'
              data-kind='limit'
              aria-hidden='true'
            ></span>
            {{@limitLabel}}
          </li>
        {{/if}}
        {{#if this.limitAboveWords}}
          <li data-test-automation-cost-limit-above>
            {{this.limitAboveWords}}
          </li>
        {{/if}}
        {{#if this.paceAboveWords}}
          <li data-test-automation-cost-pace-above>
            {{this.paceAboveWords}}
          </li>
        {{/if}}
      </ul>
      <details class='cost-chart__table'>
        <summary>Show the numbers</summary>
        <div class='cost-chart__table-scroll'>
          <table>
            <colgroup><col /></colgroup>
            <colgroup span={{this.groupSpan}}></colgroup>
            <colgroup span={{this.groupSpan}}></colgroup>
            <colgroup><col /></colgroup>
            <thead>
              <tr>
                <th scope='col' rowspan='2'>{{@spanHeader}}</th>
                <th scope='colgroup' colspan={{this.groupSpan}}>Charges the
                  limits count</th>
                <th scope='colgroup' colspan={{this.groupSpan}}>
                  {{BY_HAND_LABEL}},
                  {{BY_HAND_PAYER}}
                </th>
                <th scope='col' rowspan='2'>Changes</th>
              </tr>
              <tr>
                {{#each COST_KINDS as |entry|}}
                  <th scope='col'>{{entry.label}}</th>
                {{/each}}
                <th scope='col'>Total</th>
                <th scope='col'>Runs</th>
                {{#each COST_KINDS as |entry|}}
                  <th scope='col'>{{entry.label}}</th>
                {{/each}}
                <th scope='col'>Total</th>
                <th scope='col'>Started</th>
              </tr>
            </thead>
            <tbody>
              {{#each this.tableRows as |row|}}
                <tr>
                  <th scope='row'>{{row.name}}</th>
                  {{#each row.kinds as |figure|}}
                    <td>{{figure}}</td>
                  {{/each}}
                  <td>{{row.total}}</td>
                  <td>{{row.runs}}</td>
                  {{#each row.byHandKinds as |figure|}}
                    <td>{{figure}}</td>
                  {{/each}}
                  <td
                    data-test-automation-cost-table-by-hand
                  >{{row.byHand}}</td>
                  <td>{{row.byHandRuns}}</td>
                  <td>{{row.changes}}</td>
                </tr>
              {{/each}}
            </tbody>
          </table>
        </div>
      </details>
    </figure>
    <style scoped>
      .cost-chart {
        --cost-ai: #257de0;
        --cost-run-time: #f47230;
        --cost-outside-calls: #00b894;
        --cost-storage: #f2a600;
        --cost-file-traffic: #5b3cc4;
        --cost-indexing: #ee7fac;
        --cost-other: #9c9c9c;
        /* What fades a Preview's or Run now's kind color toward the card. */
        --cost-fade: color-mix(in srgb, var(--card) 75%, transparent);
        display: grid;
        /* One column as wide as the section, so the table's width scrolls
           inside the table instead of stretching the plot past the edge. */
        grid-template-columns: minmax(0, 1fr);
        gap: var(--boxel-sp-xs);
        margin: 0;
        min-width: 0;
        container: cost-chart / inline-size;
      }
      /* The theme's dark scheme, which Boxel signals with an inherited
         --boxel-color-scheme rather than the system setting. */
      @container style(--boxel-color-scheme: dark) {
        .cost-chart {
          --cost-ai: #338ced;
          --cost-run-time: #e76624;
          --cost-outside-calls: #00a888;
          --cost-storage: #d28e05;
          --cost-file-traffic: #7a5ce0;
          --cost-indexing: #e24d8b;
          --cost-other: #6b6b6b;
        }
      }
      .cost-chart__label {
        font-weight: 600;
      }
      .cost-chart__frame {
        display: grid;
        grid-template-columns: auto minmax(0, 1fr);
        grid-template-rows: 10rem auto;
        column-gap: var(--boxel-sp-xs);
        row-gap: var(--boxel-sp-5xs);
      }
      .cost-chart__axis {
        position: relative;
        min-width: 2.5rem;
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
        font-variant-numeric: tabular-nums;
      }
      .cost-chart__tick {
        position: absolute;
        right: 0;
        transform: translateY(50%);
        line-height: 1;
      }
      .cost-chart__plot {
        position: relative;
        min-width: 0;
      }
      .cost-chart__grid {
        position: absolute;
        left: 0;
        right: 0;
        height: 1px;
        background-color: var(--border);
      }
      .cost-chart__bars {
        position: absolute;
        inset: 0;
        display: flex;
        align-items: stretch;
        gap: var(--boxel-sp-6xs);
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .cost-chart__slot {
        flex: 1 1 0;
        min-width: 0;
        display: flex;
        justify-content: center;
      }
      .cost-chart__bar {
        position: relative;
        display: flex;
        justify-content: center;
        width: 100%;
        max-width: 1.5rem;
        height: 100%;
        padding: 0;
        border: 0;
        background: none;
        color: inherit;
      }
      .cost-chart__bar:focus-visible {
        outline: 2px solid var(--ring);
        outline-offset: 2px;
        border-radius: var(--boxel-border-radius-xs);
      }
      .cost-chart__bar[data-active='true'] .cost-chart__column {
        opacity: 1;
      }
      .cost-chart__bars:has([data-active='true'])
        .cost-chart__bar:not([data-active='true'])
        .cost-chart__column {
        opacity: 0.55;
      }
      .cost-chart__column {
        position: absolute;
        inset: 0;
        display: flex;
        flex-direction: column-reverse;
      }
      .cost-chart__stack {
        display: flex;
        flex-direction: column-reverse;
        gap: var(--boxel-sp-6xs);
        min-height: 0;
        overflow: hidden;
        border-radius: var(--boxel-border-radius-xs)
          var(--boxel-border-radius-xs) 0 0;
      }
      .cost-chart__segment {
        flex-basis: 0;
        flex-shrink: 1;
        min-height: 1px;
      }
      .cost-chart__mark {
        position: absolute;
        top: -0.875rem;
        width: 0.5rem;
        height: 0.5rem;
        border-radius: 50%;
        background-color: var(--foreground);
        box-shadow: 0 0 0 2px var(--card);
      }
      .cost-chart__limit {
        position: absolute;
        left: 0;
        right: 0;
        height: 0;
        border-top: 2px solid var(--foreground);
        pointer-events: none;
      }
      .cost-chart__limit-label {
        position: absolute;
        right: 0;
        bottom: var(--boxel-sp-6xs);
        padding: 0 var(--boxel-sp-5xs);
        border-radius: var(--boxel-border-radius-xs);
        background-color: var(--card);
        font-size: var(--boxel-font-size-xs);
        color: var(--foreground);
        white-space: nowrap;
      }
      /* The pace line is dashed, so it reads apart from the limit's solid
         line. The legend carries its figure. */
      .cost-chart__pace {
        position: absolute;
        left: 0;
        right: 0;
        height: 0;
        border-top: 2px dashed var(--muted-foreground);
        pointer-events: none;
      }
      .cost-chart__ticks {
        grid-column: 2;
        display: flex;
        gap: var(--boxel-sp-6xs);
        margin: 0;
        padding: 0;
        list-style: none;
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      /* A tick centers under its bar; the first and last keep to the
         chart's edges so a label wider than its bar isn't cut off. */
      .cost-chart__ticks > li {
        flex: 1 1 0;
        min-width: 0;
        display: flex;
        justify-content: center;
        overflow: visible;
        white-space: nowrap;
      }
      .cost-chart__ticks > li:first-child {
        justify-content: flex-start;
      }
      .cost-chart__ticks > li:last-child {
        justify-content: flex-end;
      }
      @container cost-chart (width < 28rem) {
        .cost-chart__ticks > li[data-minor] {
          visibility: hidden;
        }
      }
      .cost-chart__tip {
        position: absolute;
        top: 0;
        z-index: 1;
        min-width: 11rem;
        max-width: 16rem;
        padding: var(--boxel-sp-xs);
        border: 1px solid var(--border);
        border-radius: var(--radius);
        background-color: var(--popover);
        color: var(--popover-foreground);
        box-shadow: var(--shadow-md);
        font-size: var(--boxel-font-size-xs);
        pointer-events: none;
      }
      .cost-chart__tip[data-align='after'] {
        transform: translateX(1.25rem);
      }
      .cost-chart__tip[data-align='before'] {
        transform: translateX(calc(-100% - 1.25rem));
      }
      .cost-chart__tip-name {
        color: var(--muted-foreground);
      }
      .cost-chart__tip-total {
        font-weight: 600;
        font-size: var(--boxel-font-size-sm);
      }
      .cost-chart__tip-note {
        font-weight: normal;
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      .cost-chart__tip-kinds {
        display: grid;
        grid-template-columns: auto 1fr auto auto;
        column-gap: var(--boxel-sp-xs);
        margin: var(--boxel-sp-5xs) 0;
        padding: 0;
        list-style: none;
      }
      .cost-chart__tip-kinds > li {
        display: contents;
      }
      .cost-chart__tip-figure,
      .cost-chart__tip-share {
        text-align: right;
        font-variant-numeric: tabular-nums;
      }
      .cost-chart__tip-share {
        color: var(--muted-foreground);
      }
      .cost-chart__tip-change {
        margin-top: var(--boxel-sp-5xs);
        font-weight: 600;
      }
      .cost-chart__tip-by-hand {
        margin-top: var(--boxel-sp-5xs);
        padding-top: var(--boxel-sp-5xs);
        border-top: 1px solid var(--border);
      }
      .cost-chart__legend {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-4xs) var(--boxel-sp-sm);
        margin: 0;
        padding: 0;
        list-style: none;
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      .cost-chart__legend > li {
        display: inline-flex;
        align-items: center;
        gap: var(--boxel-sp-5xs);
      }
      .cost-chart__key {
        display: inline-block;
        width: 0.625rem;
        height: 0.625rem;
        border-radius: var(--boxel-border-radius-xxs);
        align-self: center;
      }
      [data-kind='ai'] {
        background-color: var(--cost-ai);
      }
      [data-kind='runTime'] {
        background-color: var(--cost-run-time);
      }
      [data-kind='outsideCalls'] {
        background-color: var(--cost-outside-calls);
      }
      [data-kind='storage'] {
        background-color: var(--cost-storage);
      }
      [data-kind='fileTraffic'] {
        background-color: var(--cost-file-traffic);
      }
      [data-kind='indexing'] {
        background-color: var(--cost-indexing);
      }
      [data-kind='other'] {
        background-color: var(--cost-other);
      }
      /* Previews and Run nows: each kind's own color, faded toward the
         card between hatch stripes of the full color, so the kind stays
         readable and the solid colors stay the charges the limits count.
         The legend's key is the same hatch over a neutral. */
      [data-by-hand='true'] {
        background-image: repeating-linear-gradient(
          135deg,
          transparent 0 1.5px,
          var(--cost-fade) 1.5px 5px
        );
      }
      .cost-chart__key[data-by-hand='true'] {
        border-radius: 0;
        background-image: repeating-linear-gradient(
          135deg,
          transparent 0 1px,
          var(--cost-fade) 1px 3px
        );
      }
      .cost-chart__key[data-kind='byHand'] {
        background-color: var(--muted-foreground);
      }
      .cost-chart__key[data-kind='pace'] {
        width: 0.875rem;
        height: 0;
        border-top: 2px dashed var(--muted-foreground);
        border-radius: 0;
        background: none;
      }
      .cost-chart__key[data-kind='limit'] {
        height: 2px;
        border-radius: 0;
        background-color: var(--foreground);
      }
      .cost-chart__table {
        font-size: var(--boxel-font-size-xs);
      }
      .cost-chart__table summary {
        cursor: pointer;
        color: var(--muted-foreground);
      }
      .cost-chart__table-scroll {
        overflow-x: auto;
      }
      .cost-chart__table table {
        width: 100%;
        border-collapse: collapse;
        font-variant-numeric: tabular-nums;
      }
      .cost-chart__table th,
      .cost-chart__table td {
        padding: var(--boxel-sp-5xs) var(--boxel-sp-xs);
        border-bottom: 1px solid var(--border);
        text-align: right;
        white-space: nowrap;
      }
      .cost-chart__table th[scope='row'],
      .cost-chart__table td:last-child,
      .cost-chart__table thead tr:first-child > th {
        text-align: left;
      }
      .cost-chart__table td:last-child {
        white-space: normal;
      }
    </style>
  </template>
}

// The isolated view's Cost section, for the realm's direct writers: a line
// summing up this month, yesterday and an average day, then what Boxel
// charged per day over the last 30 days and per month over the last 12, each
// against its limit.
class CostSection extends GlimmerComponent<{
  Args: { cost: AutomationCost };
}> {
  get cost() {
    return this.args.cost;
  }
  get dayBars(): CostBar[] {
    let { days, changes } = this.cost;
    let last = days.length - 1;
    return days.map((day, index) => ({
      key: day.day,
      // Every seventh day back from today carries a tick.
      tick: (last - index) % 7 === 0 ? shortDay(day.day) : undefined,
      minorTick: (last - index) % 14 === 7,
      name: index === last ? `Today, ${longDay(day.day)}` : longDay(day.day),
      span: day,
      changes: changes
        .filter((change) => change.day === day.day)
        .flatMap(costChangeWords),
    }));
  }
  get monthBars(): CostBar[] {
    let { months, changes } = this.cost;
    let last = months.length - 1;
    return months.map((month, index) => ({
      key: month.month,
      tick: index % 3 === last % 3 ? shortMonth(month.month) : undefined,
      name:
        index === last
          ? `${monthWords(`${month.month}-01`)} so far`
          : monthWords(`${month.month}-01`),
      span: month,
      pace: index === last ? this.monthPace : undefined,
      changes: changes
        .filter((change) => change.day.startsWith(`${month.month}-`))
        .flatMap(costChangeWords),
    }));
  }
  // What the current month adds by its end at the pace of its days so far,
  // today counted whole.
  get monthPace() {
    let month = this.cost.months[this.cost.months.length - 1];
    if (!month || month.total <= 0) {
      return undefined;
    }
    let today = new Date(`${this.cost.today}T00:00:00Z`);
    let elapsed = today.getUTCDate();
    let length = new Date(
      Date.UTC(today.getUTCFullYear(), today.getUTCMonth() + 1, 0),
    ).getUTCDate();
    return (month.total / elapsed) * length - month.total;
  }
  get thisMonth() {
    return this.cost.months[this.cost.months.length - 1]?.total ?? 0;
  }
  get yesterday() {
    let { days } = this.cost;
    return days[days.length - 2]?.total ?? 0;
  }
  // The average of the whole days listed since the first day Boxel charged
  // anything, leaving out today, which isn't over.
  get averageDay() {
    let whole = this.cost.days.slice(0, -1);
    let first = whole.findIndex((day) => day.total > 0);
    if (first < 0) {
      return undefined;
    }
    let counted = whole.slice(first);
    return counted.reduce((sum, day) => sum + day.total, 0) / counted.length;
  }
  get summary() {
    let { monthlyCredits } = this.cost;
    let parts = [
      monthlyCredits != null
        ? `This month: ${wholeCredits(this.thisMonth)} credits of ${tally(monthlyCredits)}`
        : `This month: ${wholeCredits(this.thisMonth)} credits`,
      `Yesterday: ${wholeCredits(this.yesterday)}`,
    ];
    let average = this.averageDay;
    if (average !== undefined) {
      parts.push(`Average day: ${wholeCredits(average)}`);
    }
    let month = this.cost.months[this.cost.months.length - 1];
    let byHand = month ? byHandOf(month).total : 0;
    if (byHand > 0) {
      parts.push(`${BY_HAND_LABEL} this month: ${wholeCredits(byHand)}`);
    }
    return parts.join(' · ');
  }
  get anyCharge() {
    return this.cost.months.some(
      (month) => month.total > 0 || byHandOf(month).total > 0,
    );
  }

  <template>
    <p class='cost__lead' data-test-automation-cost-lead>
      What Boxel charged for the automation, by UTC day and month: the same days
      and months the daily and monthly limits count. Boxel charges the
      automation’s payer for the automation’s own runs and storage, and the
      limits count those charges. File traffic, the data the runs read from and
      write to files, shows on the day the traffic happened, and Boxel charges
      the days together once the days cost at least 1 credit. Boxel charges a
      Preview or a Run now to the person who starts the run, so the limits don’t
      count Previews and Run nows. Each bar stacks the charges the limits count
      by kind, then the Previews and Run nows by kind in faded, hatched versions
      of the same colors.
    </p>
    <p class='cost__summary' data-test-automation-cost-summary>
      {{this.summary}}
    </p>
    {{#unless this.anyCharge}}
      <p class='cost__empty' data-test-automation-cost-empty>
        Boxel hasn’t charged anything for the automation in the last 12 months.
      </p>
    {{/unless}}
    <div class='cost__charts'>
      <CostChart
        @label='By day, last 30 days'
        @bars={{this.dayBars}}
        @limit={{this.cost.dailyCredits}}
        @limitLabel='Daily limit'
        @spanHeader='Day'
      />
      <CostChart
        @label='By month, last 12 months'
        @bars={{this.monthBars}}
        @limit={{this.cost.monthlyCredits}}
        @limitLabel='Monthly limit'
        @spanHeader='Month'
      />
    </div>
    <style scoped>
      .cost__lead,
      .cost__empty {
        color: var(--muted-foreground);
      }
      .cost__summary {
        margin-top: var(--boxel-sp-xs);
        font-weight: 600;
        font-variant-numeric: tabular-nums;
      }
      .cost__charts {
        display: grid;
        grid-template-columns: minmax(0, 1fr);
        gap: var(--boxel-sp-xl);
        margin-top: var(--boxel-sp-lg);
      }
    </style>
  </template>
}

// A UTC day as an axis tick: "Nov 3".
function shortDay(day: string): string {
  return new Date(`${day}T00:00:00Z`).toLocaleDateString('en-US', {
    month: 'short',
    day: 'numeric',
    timeZone: 'UTC',
  });
}

// A UTC day in words: "Tuesday, November 3".
function longDay(day: string): string {
  return new Date(`${day}T00:00:00Z`).toLocaleDateString('en-US', {
    weekday: 'long',
    month: 'long',
    day: 'numeric',
    timeZone: 'UTC',
  });
}

// A YYYY-MM month as an axis tick: "Nov", with the year on January ("Jan
// 2026"), which a two-digit year would make read as a day.
function shortMonth(month: string): string {
  let date = new Date(`${month}-01T00:00:00Z`);
  return date.toLocaleDateString('en-US', {
    month: 'short',
    ...(date.getUTCMonth() === 0 ? { year: 'numeric' } : {}),
    timeZone: 'UTC',
  });
}

// The isolated view's Storage section, for the realm's direct writers: every
// file the automation's runs created that still exists, with totals, what a
// day of that storage costs, and the storage charges from the ledger, one row
// a month that opens to the month's charges and the days each charge covers.
class StorageSection extends GlimmerComponent<{
  Args: {
    storage: AutomationStorage;
    // Opens the Runs section on the run that created a file, at the page of
    // the run list that holds the run.
    // Opens a run's own card.
    showRun: (runId: string) => void;
  };
}> {
  get files() {
    return this.args.storage.files;
  }
  // Whether the runs have created a file, still there or not. Without one,
  // the empty state says storage costs nothing yet.
  get hasStorage() {
    return this.files.length > 0 || this.charges.length > 0;
  }
  // The data the automation's own runs read and wrote this UTC month, or
  // undefined for a server that doesn't charge for it.
  get trafficBytes() {
    let traffic = this.args.storage.trafficThisMonth;
    return traffic && traffic.readBytes + traffic.writtenBytes;
  }
  // Whether there is anything to total. Runs that only read files cost file
  // traffic with nothing stored.
  get hasTotals() {
    return this.hasStorage || Boolean(this.trafficBytes);
  }
  get charges(): StorageCharge[] {
    return this.args.storage.charges ?? [];
  }
  // Whether a server that lists a number of charges, rather than whole
  // months, may have cut the oldest month listed short.
  get oldestMonthCut() {
    return (
      this.args.storage.moreCharges === undefined &&
      this.charges.length >= OLDER_SERVER_CHARGES_LISTED
    );
  }
  // The listed charges a month at a time, newest first, leaving out a month
  // the list may have cut short.
  get months(): { month: string; charges: StorageCharge[] }[] {
    let months: { month: string; charges: StorageCharge[] }[] = [];
    for (let charge of this.charges) {
      let month = monthOf(charge.day);
      let last = months[months.length - 1];
      if (last?.month === month) {
        last.charges.push(charge);
      } else {
        months.push({ month, charges: [charge] });
      }
    }
    return this.oldestMonthCut ? months.slice(0, -1) : months;
  }
  // The current UTC month, as the charges' days are UTC days.
  get thisMonth() {
    return monthOf(new Date().toISOString().slice(0, 10));
  }
  get chargedThisMonth() {
    let month = this.months.find(({ month }) => month === this.thisMonth);
    return (month?.charges ?? []).reduce(
      (sum, charge) => sum + charge.credits,
      0,
    );
  }
  // A day of the storage.
  get dailyCharge() {
    let { storage } = this.args;
    if (!storage.switchedOn) {
      return 'None while the automation is off';
    }
    if (storage.dailyCredits == null) {
      return 'Unknown';
    }
    return `${creditsADay(storage.dailyCredits)} a day`;
  }
  // The totals, each a text or a byte count FormatBytes sets, as the file
  // and charge rows set theirs.
  get facts(): {
    label: string;
    value?: string;
    bytes?: number;
    credits?: string;
  }[] {
    let { storage } = this.args;
    let month = this.chargedThisMonth;
    return [
      { label: 'Files', value: tally(storage.files.length) },
      { label: 'On disk', bytes: storage.fileBytes },
      { label: 'In the index', bytes: storage.indexBytes },
      { label: 'Daily charge', value: this.dailyCharge },
      {
        label: 'Storage charged this month',
        value: creditsPhrase(month),
      },
      ...(this.trafficBytes == null
        ? []
        : [
            {
              label: 'File traffic this month',
              bytes: this.trafficBytes,
              credits: creditsPhrase(storage.trafficThisMonth?.credits ?? 0),
            },
          ]),
    ];
  }
  get chargeColumns(): StatementColumn[] {
    return [
      { key: 'period', label: 'Period', kind: 'custom' },
      {
        key: 'bytes',
        label: 'Stored a day',
        kind: 'custom',
        priority: 'secondary',
      },
      {
        key: 'credits',
        label: 'Credits charged',
        kind: 'number',
        digits: 0,
        width: '9rem',
      },
    ];
  }
  // One row a month, newest first, that opens to the month's charges, and a
  // total of the months listed.
  get chargeRows(): StatementRow[] {
    let rows: StatementRow[] = this.months.map(({ month, charges }) => ({
      key: month.slice(0, 7),
      cells: {
        period: {
          kind: 'month',
          month,
          days: charges.reduce((sum, charge) => sum + (charge.days ?? 1), 0),
        } satisfies ChargePeriodCell,
        bytes: bytesADay(charges),
        credits: charges.reduce((sum, charge) => sum + charge.credits, 0),
      },
      data: { testAutomationStorageMonth: month.slice(0, 7) },
      children: charges.map((charge) => ({
        key: charge.day,
        cells: {
          period: {
            kind: 'span',
            firstDay: charge.firstDay ?? charge.day,
            lastDay: charge.day,
            days: charge.days ?? 1,
          } satisfies ChargePeriodCell,
          bytes: bytesADay([charge]),
          credits: charge.credits,
        },
        data: { testAutomationStorageCharge: charge.day },
      })),
    }));
    if (rows.length > 1) {
      let all = this.months.flatMap(({ charges }) => charges);
      rows.push({
        key: 'total',
        role: 'total',
        cells: {
          period: { kind: 'total' } satisfies ChargePeriodCell,
          credits: all.reduce((sum, charge) => sum + charge.credits, 0),
        },
        data: { testAutomationStorageTotal: true },
      });
    }
    return rows;
  }
  // Whether the history leaves older charges out, so the note says how far
  // back the history goes.
  get olderLeftOut() {
    return Boolean(this.args.storage.moreCharges) || this.oldestMonthCut;
  }
  expandLabel = (row: StatementRow) => {
    let cell = row.cells.period as ChargePeriodCell | undefined;
    return cell?.kind === 'month'
      ? `Show the charges of ${monthWords(cell.month)}`
      : 'Show the charges';
  };
  isBytes = (index: number) => this.facts[index]?.bytes != null;
  bytesOf = (index: number) => this.facts[index]?.bytes ?? 0;
  creditsOf = (index: number) => this.facts[index]?.credits;
  periodCell = (value: unknown) => value as ChargePeriodCell;
  bytesCell = (value: unknown) => value as ChargeBytesCell;
  isMonth = (cell: ChargePeriodCell) => cell.kind === 'month';
  isTotal = (cell: ChargePeriodCell) => cell.kind === 'total';
  spansDays = (cell: ChargePeriodCell) =>
    cell.kind === 'span' && cell.firstDay !== cell.lastDay;
  // The days a month or a charge billed, in words.
  daysWords = (cell: ChargePeriodCell) => {
    if (cell.kind === 'total') {
      return '';
    }
    let days = `${tally(cell.days)} ${cell.days === 1 ? 'day' : 'days'}`;
    return cell.kind === 'month' ? `${days} billed` : days;
  };
  showRunName = (path: string) => `Show the run that created ${path}`;
  // Whether the file's run still exists: the server places a run it still
  // has in the run list, and says nothing of where a removed run was.
  runExists = (file: AutomationStorage['files'][number]) =>
    typeof file.runsAhead === 'number';
  showFileRun = (file: AutomationStorage['files'][number]) => {
    if (this.runExists(file)) {
      this.args.showRun(file.run);
    }
  };

  <template>
    <p class='storage__lead' data-test-automation-storage-lead>
      Boxel charges the automation’s payer for each day the automation exists,
      whatever the automation’s status, for every file the automation’s runs
      created that still exists and for the files’ entries in the workspace’s
      search index. Pausing the automation doesn’t stop the storage charge;
      turning off the automation or deleting the files does. Boxel charges whole
      credits, so one charge covers the days since the charge before, once those
      days cost at least 1 credit.
    </p>
    {{#if @storage.trafficThisMonth}}
      <p class='storage__lead' data-test-automation-storage-traffic-lead>
        Boxel charges for file traffic apart from storage. File traffic is the
        data the automation’s runs read from and write to files. Each file a run
        looks up counts as at least 4 KB, so a run that goes through a large
        folder costs more. The payer pays for the automation’s own runs, which
        the total here counts, and the person who starts a Preview or a Run now
        pays for that run.
      </p>
    {{/if}}
    {{#if this.hasTotals}}
      <Descriptions
        @items={{this.facts}}
        @columns={{3}}
        @layout='vertical'
        @size='s'
        data-test-automation-storage-totals
      >
        <:value as |fact index|>
          {{#if (this.isBytes index)}}
            <FormatBytes @value={{this.bytesOf index}} @base='decimal' />
            {{#if (this.creditsOf index)}}
              ·
              {{this.creditsOf index}}
            {{/if}}
          {{else}}
            {{fact.value}}
          {{/if}}
        </:value>
      </Descriptions>
    {{/if}}

    <h4 class='storage__heading'>Files</h4>
    {{#if this.files.length}}
      <Table
        class='storage__files'
        @label='Files the automation’s runs created'
        @striped={{false}}
        data-test-automation-storage-files
      >
        <:head>
          <tr>
            <th scope='col'>File</th>
            <th scope='col'>Created</th>
            <th scope='col'>On disk</th>
            <th scope='col'>In the index</th>
            <th scope='col'><VisuallyHidden>Run</VisuallyHidden></th>
          </tr>
        </:head>
        <:body>
          {{#each this.files as |file|}}
            <tr data-test-automation-storage-file={{file.path}}>
              <td><Token @value={{file.path}} @wrap={{true}} /></td>
              <td><FormatDate
                  @date={{file.createdAt}}
                  @month='short'
                  @day='numeric'
                  @year='numeric'
                  @hour='numeric'
                  @minute='2-digit'
                  @locale='en-US'
                  @hour12={{(viewerHour12)}}
                  @timeZoneName='short'
                /></td>
              <td data-test-automation-storage-file-bytes><FormatBytes
                  @value={{file.fileBytes}}
                  @base='decimal'
                /></td>
              <td data-test-automation-storage-index-bytes><FormatBytes
                  @value={{file.indexBytes}}
                  @base='decimal'
                /></td>
              <td>
                {{#if (this.runExists file)}}
                  <Button
                    @appearance='link'
                    @size='s'
                    aria-label={{this.showRunName file.path}}
                    {{on 'click' (fn this.showFileRun file)}}
                    data-test-automation-storage-show-run={{file.run}}
                  >Show the run</Button>
                {{/if}}
              </td>
            </tr>
          {{/each}}
        </:body>
      </Table>
    {{else}}
      <EmptyState
        @size='s'
        @texture={{false}}
        @title={{if this.hasStorage 'No files' 'Storage costs nothing yet'}}
        @message={{if
          this.hasStorage
          'No file the automation’s runs created still exists, so a day of storage costs nothing.'
          'The automation’s runs haven’t created any files, so storage costs nothing yet. Boxel charges for storage once a run creates a file.'
        }}
        data-test-automation-storage-empty
      />
    {{/if}}

    {{#if this.months.length}}
      <h4 class='storage__heading'>Charges</h4>
      <StatementTable
        @columns={{this.chargeColumns}}
        @rows={{this.chargeRows}}
        @label='Storage charges by month'
        @zero='show'
        @density='compact'
        @expandLabel={{this.expandLabel}}
        data-test-automation-storage-charges
      >
        <:cell as |value _row column|>
          {{#if (eq column.key 'period')}}
            {{#let (this.periodCell value) as |cell|}}
              {{#if (this.isTotal cell)}}
                Total charged
              {{else}}
                <span class='storage__period'>
                  {{#if (this.isMonth cell)}}
                    <FormatDate
                      @date={{cell.month}}
                      @month='long'
                      @year='numeric'
                    />
                  {{else}}
                    <span data-test-automation-storage-charge-days>
                      {{#if (this.spansDays cell)}}
                        <FormatDate
                          @date={{cell.firstDay}}
                          @month='short'
                          @day='numeric'
                        />
                        –
                      {{/if}}
                      <FormatDate
                        @date={{cell.lastDay}}
                        @month='short'
                        @day='numeric'
                        @year='numeric'
                      />
                    </span>
                  {{/if}}
                  <span
                    class='storage__days'
                    data-test-automation-storage-days
                  >{{this.daysWords cell}}</span>
                </span>
              {{/if}}
            {{/let}}
          {{else}}
            {{#let (this.bytesCell value) as |billed|}}
              {{#if billed}}
                <span data-test-automation-storage-charge-bytes>
                  <FormatBytes @value={{billed.fileBytes}} @base='decimal' />
                  on disk,
                  <FormatBytes @value={{billed.indexBytes}} @base='decimal' />
                  in the index
                </span>
              {{/if}}
            {{/let}}
          {{/if}}
        </:cell>
      </StatementTable>
      {{#if this.olderLeftOut}}
        <p class='storage__note' data-test-automation-storage-older>
          Boxel lists the charges of the last 12 months.
        </p>
      {{/if}}
    {{/if}}
    <style scoped>
      .storage__lead {
        margin: 0 0 var(--boxel-sp-sm);
        color: var(--foreground);
      }
      .storage__heading {
        margin: var(--boxel-sp) 0 var(--boxel-sp-xs);
        font-size: var(--boxel-font-size-sm);
        font-weight: 600;
      }
      .storage__files {
        --pretui-table-max-height: 20rem;
      }
      /* Beside the month row's disclosure button, on the button's line. */
      .storage__period {
        display: inline-grid;
        vertical-align: top;
      }
      .storage__days {
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-xs);
      }
      .storage__note {
        margin-block-start: var(--boxel-sp-xs);
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-xs);
      }
    </style>
  </template>
}

// Whether the way into the automations console shows: to a direct writer,
// on a card that knows its realm, outside the console itself.
function showsConsoleAction(
  model: { [realmURL]?: URL },
  context: CardContext | undefined,
  directWriter: boolean,
  inConsole: boolean | undefined,
): boolean {
  return (
    directWriter &&
    !inConsole &&
    Boolean(model[realmURL] && context?.toolContext)
  );
}

// The way from an automation's card to the automations console: the realm
// config card's Automations section, opened with the automation's row in
// view and marked. Shown to the realm's direct writers alone, the only
// viewers the console lists automations for, and left out of the automation
// rows the console itself shows.
class ShowInConsole extends GlimmerComponent<{
  Args: {
    // The automation card: its id, and the realm the card lives in.
    model: { id?: string; [realmURL]?: URL };
    context: CardContext | undefined;
    // Whether the status route answered that the viewer is a direct writer.
    directWriter: boolean;
    // An icon button for the fitted view's narrow heading row, or a labelled
    // button.
    iconOnly?: boolean;
  };
  Element: HTMLElement;
}> {
  @consume(AutomationsConsoleContextName) declare inConsole:
    | boolean
    | undefined;

  get shows() {
    return showsConsoleAction(
      this.args.model,
      this.args.context,
      this.args.directWriter,
      this.inConsole,
    );
  }

  @tracked private opening = false;

  // A click opens the console and nothing else: the card around the button
  // opens the automation on a click of its own.
  show = async (event: Event) => {
    event.stopPropagation();
    let realm = this.args.model[realmURL]?.href;
    let id = this.args.model.id;
    let toolContext = this.args.context?.toolContext;
    if (!realm || !id || !toolContext || this.opening) {
      return;
    }
    this.opening = true;
    try {
      await showAutomationInConsole(toolContext, realm, id);
    } catch (error) {
      // The host reports a card that fails to open; the button only has to
      // return to its idle state.
      console.error('Show in Automations could not open the console', error);
    } finally {
      this.opening = false;
    }
  };

  <template>
    {{#if this.shows}}
      {{#if @iconOnly}}
        <IconButton
          @label='Show in Automations'
          @icon={{LayoutListIcon}}
          @size='xs'
          @appearance='plain'
          @busy={{this.opening}}
          {{on 'click' this.show}}
          data-test-automation-show-in-console
          ...attributes
        />
      {{else}}
        <Button
          @size='s'
          @icon={{LayoutListIcon}}
          @busy={{this.opening}}
          {{on 'click' this.show}}
          data-test-automation-show-in-console
          ...attributes
        >
          Show in Automations
        </Button>
      {{/if}}
    {{/if}}
  </template>
}

// What a notice's fix opens: the secure window's page for the key fix, by
// what the host's OpenSecureWindow tool takes, with the button's label.
type SecureWindowInput = Parameters<OpenSecureWindowTool['execute']>[0];
interface NoticeFix {
  label: string;
  input: SecureWindowInput;
}

// The fix for a broken or suspended share: the page that replaces the share's
// key with one of the viewer's own keys, which also resumes a share a realm
// administrator suspended.
function replaceSharedKey(
  realm: string | undefined,
  share: string,
  reason: string,
): NoticeFix | undefined {
  return realm
    ? {
        label: 'Replace the shared key',
        input: { mode: 'swap-key', realm, share, reason },
      }
    : undefined;
}

// Whether a notice's fix is approving the automation in the secure window.
function noticeAsksApproval(notice: AutomationNotice): boolean {
  switch (notice.reason) {
    case 'waiting-for-key-approval':
    case 'binding-not-approved':
    case 'binding-needs-reapproval':
    case 'key-approval-ended':
      return !notice.credential;
    default:
      return false;
  }
}

// The notice an automation's realm administrators get when the automation
// stopped doing its job: what happened, who fixes it, and the fix itself for
// a viewer the notice is for. A key fix opens the secure window: approving
// the automation itself for a key approval, the connect page on the broken
// connection, or the page that replaces the key of a broken or suspended
// share, which also resumes a share a realm administrator suspended. Every
// other fix is on this card (resume, the card's settings) or with the payer's
// credits. A notice about a run leads to that run in the Runs section.
class AutomationNoticeCallout extends GlimmerComponent<{
  Args: {
    notice: AutomationNotice;
    // What the viewer approves, when the fix is approving the automation.
    approval: ApprovalRead;
    name: string;
    // The automation card's id.
    automation: string | undefined;
    realm: string | undefined;
    tools: Tools | undefined;
    showRun: (runId: string) => void;
  };
}> {
  get text() {
    return automationNoticeText(this.args.notice, this.args.name);
  }

  get runId() {
    return this.args.notice.run?.runId;
  }

  get fix(): NoticeFix | undefined {
    let { notice, realm, automation } = this.args;
    let reason = this.text.happened;
    // A credential that still refuses is fixed at the credential, whatever
    // paused the automation over it.
    switch (notice.credential?.kind) {
      case 'reconnect':
        return {
          label: 'Reconnect the account',
          input: {
            mode: 'connect',
            reconnect: notice.credential.keyId,
            reason,
          },
        };
      case 'connect-again':
        return realm
          ? {
              label: 'Connect the account',
              input: { mode: 'connect', realm, reason },
            }
          : undefined;
      case 'fix-share':
        return replaceSharedKey(realm, notice.credential.shareId, reason);
      case 'fix-client':
        return undefined;
    }
    // The secure window approves every key approval the automation is missing
    // that the viewer can give, for this automation, which is what ends its
    // wait.
    if (noticeAsksApproval(notice)) {
      return automation
        ? {
            label: 'Approve',
            input: { mode: 'approve', automation, reason },
          }
        : undefined;
    }
    switch (notice.reason) {
      // The page replaces the share's key with one of the viewer's own keys,
      // or resumes the share as it is when a realm administrator suspended
      // it.
      case 'share-suspended':
        return notice.shareId
          ? replaceSharedKey(realm, notice.shareId, reason)
          : undefined;
      default:
        return undefined;
    }
  }

  // Whether the notice shows what the viewer approves, which it does whenever
  // the fix is approving the automation.
  get asksApproval() {
    return this.fix !== undefined && noticeAsksApproval(this.args.notice);
  }

  // The fix the notice offers a button for: approving waits for the code the
  // viewer compares with the popup's.
  get offeredFix() {
    return this.asksApproval && !this.args.approval.state.code
      ? undefined
      : this.fix;
  }

  @tracked private opening = false;
  @tracked private blocked = false;
  @tracked private failure: string | undefined;

  openFix = async () => {
    let fix = this.fix;
    let tools = this.args.tools;
    if (!fix || !tools || this.opening) {
      return;
    }
    this.opening = true;
    this.blocked = false;
    this.failure = undefined;
    try {
      if (this.asksApproval && !(await this.args.approval.stillHolds())) {
        return;
      }
      let result = await new OpenSecureWindowTool(tools).execute(fix.input);
      this.blocked = result?.status === 'blocked';
    } catch (error) {
      this.failure = error instanceof Error ? error.message : String(error);
    } finally {
      this.opening = false;
    }
  };

  showRun = () => {
    if (this.runId) {
      this.args.showRun(this.runId);
    }
  };

  <template>
    <Callout
      @tone='warning'
      @title={{this.text.happened}}
      data-test-automation-notice={{@notice.reason}}
    >
      <p class='notice__fix' data-test-automation-notice-fix>
        {{this.text.fix}}
      </p>
      {{#if @notice.run.message}}
        <p class='notice__error' data-test-automation-notice-error>
          {{@notice.run.message}}
        </p>
      {{/if}}
      {{#if this.blocked}}
        <p class='notice__fix' data-test-automation-notice-blocked>
          The browser blocked the popup. Use the button in the dialog Boxel
          shows to open the popup.
        </p>
      {{/if}}
      {{#if this.failure}}
        <p class='notice__fix' data-test-automation-notice-failure>
          Boxel couldn’t open the popup:
          {{this.failure}}. Try again, or ask a realm administrator.
        </p>
      {{/if}}
      {{#if this.asksApproval}}
        <ApprovalToCompare @request={{@approval}} />
      {{/if}}
      <Stack @orientation='horizontal' @wrap={{true}} @gap='xs'>
        {{#if this.offeredFix}}
          <Button
            @size='s'
            @tone='primary'
            @appearance='accent'
            @busy={{this.opening}}
            {{on 'click' this.openFix}}
            data-test-automation-notice-action={{this.offeredFix.input.mode}}
          >
            {{this.offeredFix.label}}
          </Button>
        {{/if}}
        {{#if this.runId}}
          <Button
            @size='s'
            @appearance='outlined'
            {{on 'click' this.showRun}}
            data-test-automation-notice-show-run={{this.runId}}
          >
            Show the run
          </Button>
        {{/if}}
      </Stack>
    </Callout>
    <style scoped>
      .notice__fix,
      .notice__error {
        margin: 0 0 var(--boxel-sp-xs);
      }
      .notice__error {
        font-family: var(--font-mono);
        font-size: var(--boxel-font-size-xs);
        overflow-wrap: anywhere;
      }
    </style>
  </template>
}

type ControlAction = 'preview' | 'run-now' | 'pause' | 'resume' | 'turn-off';

// The words a batch count reads as: "1 batch", "3 batches".
function openBatchWords(n: number): string {
  return n === 1 ? '1 batch' : `${tally(n)} batches`;
}

// The automation's controls for the realm's direct writers: Preview and Run
// now, whether or not the automation is switched on, and Pause, Resume and
// Turn off for a switched-on automation. Turn off removes the automation's
// server state (the payer and the limits the payer agreed to), so turning the
// automation on again goes through the switch-on screen; a pause keeps that
// state for a one-click resume. Each asks for a confirmation that says what
// the control does, who pays, and what becomes of the automation's batched AI
// requests that haven't come back. A Preview or a Run now that starts opens the run's
// row in the Runs section, which shows the run's log, timings and cost, and a
// Preview's staged files. A paused automation lists the batches whose runs
// the pause holds, each with the batch's deadline.
class AutomationControls extends GlimmerComponent<{
  Args: {
    model: Automation;
    realm: string | undefined;
    status: ServerStatus;
    tools: Tools | undefined;
    context: CardContext | undefined;
    // Opens the run's row in the Runs section.
    showRun: (runId: string) => void;
    // Opens the automation's editor, where the limits are set, or, where the
    // view can't open an editor, takes the viewer to the Limits section.
    setLimit: () => void;
  };
}> {
  setLimit = () => this.args.setLimit();
  // Whether the card turns on batched AI, which the Preview confirmation
  // mentions.
  get showsBatchedAI() {
    return (
      Boolean(this.args.model.batchedAI) && allowsAIRequests(this.args.model)
    );
  }
  @tracked confirming: ControlAction | undefined;
  // One click id per confirmation, so confirming again after a lost answer
  // names the run the first confirm started rather than starting another.
  private click: string | undefined;
  @tracked busy = false;
  @tracked failure: string | undefined;
  // What the last control that succeeded said, kept until the next one.
  @tracked done:
    | {
        action: ControlAction;
        // The status shown when the control landed, until the next read.
        statusBefore: ServerStatus;
        becamePayer?: boolean;
        waitsForKeys?: boolean;
      }
    | undefined;

  get switchedOn() {
    return this.args.status.switchedOn;
  }
  get state() {
    let status = this.args.status;
    return status.switchedOn ? status.state : undefined;
  }
  get canPause() {
    let state = this.state;
    return state !== undefined && state !== 'paused' && state !== 'done';
  }
  // A paused automation whose card asks for nothing beyond what the payer
  // agreed to resumes here. One paused for a raised limit or batched AI
  // resumes through the switch-on screen, which shows the estimate again.
  get canResume() {
    return (
      this.state === 'paused' &&
      !needsReconfirm(this.args.status) &&
      this.monthlyCap !== undefined
    );
  }
  // A paused automation whose card has no monthly limit can't resume: the
  // resumer agrees to the card's monthly limit.
  get resumeNeedsCap() {
    return (
      this.state === 'paused' &&
      !needsReconfirm(this.args.status) &&
      this.monthlyCap === undefined
    );
  }
  get available() {
    return Boolean(this.args.realm && this.args.model.id && this.args.tools);
  }
  get viewerIsPayer() {
    let status = this.args.status;
    return status.switchedOn ? status.viewerIsPayer : false;
  }
  get payerName() {
    let status = this.args.status;
    return status.switchedOn && status.payer
      ? status.payer
      : 'the current payer, a person who shares no workspace with you';
  }
  get monthlyCap(): number | undefined {
    let cap = this.args.model.caps?.monthlyCredits;
    return typeof cap === 'number' ? cap : undefined;
  }
  get openBatches(): OpenBatch[] {
    let status = this.args.status;
    return status.switchedOn ? (status.openBatches ?? []) : [];
  }
  get openBatchCount() {
    let status = this.args.status;
    return status.switchedOn
      ? (status.openBatchCount ?? this.openBatches.length)
      : 0;
  }
  // The batches whose runs a paused automation holds, each with the batch's
  // deadline.
  get heldBatches(): OpenBatch[] {
    return this.state === 'paused'
      ? this.openBatches.filter((batch) => batch.held)
      : [];
  }
  get heldNotListed() {
    let shown = this.heldBatches.length;
    return shown > 0 && this.openBatchCount > shown
      ? this.openBatchCount - shown
      : 0;
  }
  get heldNotListedWords() {
    return tally(this.heldNotListed);
  }
  batchTitle = (batch: OpenBatch) =>
    batch.requestCount === 1
      ? 'Batched AI: 1 request'
      : `Batched AI: ${tally(batch.requestCount)} requests`;

  get dialogTitle() {
    switch (this.confirming) {
      case 'preview':
        return 'Preview the automation?';
      case 'run-now':
        return 'Run the automation now?';
      case 'pause':
        return 'Pause the automation?';
      case 'resume':
        return 'Resume the automation?';
      case 'turn-off':
        return 'Turn off the automation?';
      default:
        return '';
    }
  }
  get confirmLabel() {
    switch (this.confirming) {
      case 'preview':
        return 'Preview';
      case 'run-now':
        return 'Run now';
      case 'pause':
        return 'Pause';
      case 'resume':
        return this.viewerIsPayer ? 'Resume' : 'Resume and pay';
      case 'turn-off':
        return 'Turn off';
      default:
        return 'Continue';
    }
  }
  get confirmTone(): 'primary' | 'danger' {
    return this.confirming === 'turn-off' ? 'danger' : 'primary';
  }
  get dialogOpen() {
    return this.confirming !== undefined;
  }
  get confirmingPreview() {
    return this.confirming === 'preview';
  }
  get confirmingRunNow() {
    return this.confirming === 'run-now';
  }
  get confirmingPause() {
    return this.confirming === 'pause';
  }
  get confirmingResume() {
    return this.confirming === 'resume';
  }
  get confirmingTurnOff() {
    return this.confirming === 'turn-off';
  }
  get monthlyCapWords() {
    let cap = this.monthlyCap;
    return cap === undefined ? '' : tally(cap);
  }
  get openBatchesWords() {
    return openBatchWords(this.openBatchCount);
  }

  ask = (action: ControlAction) => {
    this.failure = undefined;
    this.done = undefined;
    this.click = crypto.randomUUID();
    this.confirming = action;
  };
  onOpenChange = (open: boolean) => {
    if (!open && !this.busy) {
      this.confirming = undefined;
      this.failure = undefined;
    }
  };
  cancelConfirm = () => {
    if (!this.busy) {
      this.confirming = undefined;
      this.failure = undefined;
    }
  };

  private request(route: string, attributes: Record<string, unknown> = {}) {
    return new AutomationRequestTool(this.args.tools!).execute({
      route,
      method: 'POST',
      realm: this.args.realm,
      automation: this.args.model.id,
      ...attributes,
    });
  }

  confirm = async () => {
    let action = this.confirming;
    if (!action || this.busy) {
      return;
    }
    let becamePayer = action === 'resume' && !this.viewerIsPayer;
    this.busy = true;
    this.failure = undefined;
    try {
      let result;
      switch (action) {
        case 'preview':
        case 'run-now':
          result = await this.request(
            action === 'preview' ? PREVIEW_ROUTE : RUN_NOW_ROUTE,
            { click: this.click },
          );
          break;
        case 'pause':
          result = await this.request(PAUSE_ROUTE);
          break;
        case 'resume':
          result = await this.request(RESUME_ROUTE, {
            monthlyCredits: this.monthlyCap,
          });
          break;
        case 'turn-off':
          result = await this.request(REMOVE_ROUTE);
          break;
      }
      if (!result.ok) {
        this.failure = refusalOf(result);
        return;
      }
      this.confirming = undefined;
      let approvals = result.body?.meta?.keyApprovals as
        | KeyApprovals
        | undefined;
      this.done = {
        action,
        statusBefore: this.args.status,
        becamePayer,
        waitsForKeys: approvals ? !approvals.approved : false,
      };
      let runId = result.body?.data?.id;
      if (
        (action === 'preview' || action === 'run-now') &&
        typeof runId === 'string'
      ) {
        this.args.showRun(runId);
      }
    } catch (e) {
      this.failure = e instanceof Error ? e.message : String(e);
    } finally {
      this.busy = false;
    }
  };

  // What the last control said: while the status read before the control
  // landed is still the one shown, and then while the status reads as the
  // control left the automation. A later pause, resume, remove or switch-on
  // by anyone makes it stale.
  get shownDone() {
    let done = this.done;
    if (!done) {
      return undefined;
    }
    let status = this.args.status;
    let outcome: boolean;
    switch (done.action) {
      case 'pause':
        outcome = this.state === 'paused';
        break;
      case 'resume':
        outcome = status.switchedOn && this.state !== 'paused';
        break;
      case 'turn-off':
        outcome = !status.switchedOn;
        break;
      default:
        return done;
    }
    return outcome || status === done.statusBefore ? done : undefined;
  }
  get doneTitle() {
    switch (this.done?.action) {
      case 'preview':
        return 'Boxel started a Preview';
      case 'run-now':
        return 'Boxel started a run';
      case 'pause':
        return 'Boxel paused the automation';
      case 'resume':
        return this.done.waitsForKeys
          ? 'Boxel resumed the automation, which waits for key approval'
          : 'Boxel resumed the automation';
      case 'turn-off':
        return 'Boxel turned off the automation';
      default:
        return '';
    }
  }
  get doneTone() {
    return this.done?.action === 'turn-off' || this.done?.action === 'pause'
      ? 'info'
      : 'success';
  }
  // The control that opened the confirmation can leave with the status the
  // control changed, so focus moves to what the control says it did.
  focusOnInsert = modifier((element: HTMLElement) => {
    element.focus();
  });
  // The title of a failure, by what the confirmation asked for.
  get failureTitle() {
    switch (this.confirming) {
      case 'preview':
        return 'Boxel didn’t start the Preview';
      case 'run-now':
        return 'Boxel didn’t start the run';
      case 'pause':
        return 'Boxel didn’t pause the automation';
      case 'resume':
        return 'Boxel didn’t resume the automation';
      case 'turn-off':
        return 'Boxel didn’t turn off the automation';
      default:
        return 'Boxel didn’t finish the request';
    }
  }
  // Resume goes on with the runs the pause held, when the pause held any.
  get resumeStartsHeld() {
    return this.heldBatches.length > 0;
  }

  <template>
    {{#if this.available}}
      <Stack
        class='controls'
        @orientation='horizontal'
        @wrap={{true}}
        @gap='xs'
        data-test-automation-controls
      >
        <Button
          @appearance='outlined'
          {{on 'click' (fn this.ask 'preview')}}
          data-test-automation-control='preview'
        ><EyeIcon width='14' height='14' aria-hidden='true' />Preview</Button>
        <Button
          @appearance='outlined'
          {{on 'click' (fn this.ask 'run-now')}}
          data-test-automation-control='run-now'
        ><PlayIcon width='14' height='14' aria-hidden='true' />Run now</Button>
        {{#if this.canPause}}
          <Button
            @appearance='outlined'
            @tone='neutral'
            {{on 'click' (fn this.ask 'pause')}}
            data-test-automation-control='pause'
          ><CirclePauseIcon
              width='14'
              height='14'
              aria-hidden='true'
            />Pause</Button>
        {{/if}}
        {{#if this.canResume}}
          <Button
            {{on 'click' (fn this.ask 'resume')}}
            data-test-automation-control='resume'
          ><PlayIcon width='14' height='14' aria-hidden='true' />Resume</Button>
        {{/if}}
        {{! Turn on, or Review and resume for an automation paused for a
            raised limit or batched AI: the switch-on screen's opener. }}
        <SwitchOnDialog
          @model={{@model}}
          @context={{@context}}
          @realm={{@realm}}
          @status={{@status}}
        />
        {{#if this.switchedOn}}
          <Button
            @appearance='outlined'
            @tone='danger'
            {{on 'click' (fn this.ask 'turn-off')}}
            data-test-automation-control='turn-off'
          ><PowerIcon width='14' height='14' aria-hidden='true' />Turn off</Button>
        {{/if}}
      </Stack>

      {{#if this.shownDone}}
        <Callout
          class='controls__done'
          @tone={{this.doneTone}}
          @title={{this.doneTitle}}
          tabindex='-1'
          {{this.focusOnInsert}}
          data-test-automation-control-done={{this.shownDone.action}}
        >
          {{#if (eq this.shownDone.action 'preview')}}
            The Preview shows under Runs, with the files the script staged, the
            log, the timings and the cost. A Preview saves nothing to the
            workspace, and still sends the script’s calls to outside services.
            Boxel charges you for running the Preview.
          {{else if (eq this.shownDone.action 'run-now')}}
            The run shows under Runs, with the log, the timings and the cost.
            Boxel charges you for running the automation.
          {{else if (eq this.shownDone.action 'pause')}}
            Future triggers will be ignored until a realm administrator resumes
            the automation.
          {{else if (eq this.shownDone.action 'resume')}}
            {{#if this.shownDone.becamePayer}}
              <span data-test-automation-control-new-payer>
                You are now the automation’s payer. Boxel charges every later
                run to your credits, up to the monthly limit of
                {{this.monthlyCapWords}}
                credits.
              </span>
            {{else}}
              Boxel runs the automation again each time a trigger fires.
            {{/if}}
          {{else if (eq this.shownDone.action 'turn-off')}}
            The card and the script stay. Turning the automation on again shows
            the switch-on screen, with a new estimate and a new agreement to
            pay.
          {{/if}}
        </Callout>
      {{/if}}

      {{#if this.heldBatches.length}}
        <Callout
          class='controls__held'
          @tone='warning'
          @title='Runs waiting on batched AI'
          data-test-automation-held-runs
        >
          <p class='controls__lead'>
            A run waits on each batch of batched AI requests below. The pause
            holds each run waiting on a batch until a realm administrator
            resumes the automation. Boxel still charges for the batched AI
            requests the automation already sent.
          </p>
          <ul class='controls__batches'>
            {{#each this.heldBatches as |batch|}}
              <li data-test-automation-held-batch={{batch.batchId}}>
                <Item @size='s' @wrap={{true}} @title={{this.batchTitle batch}}>
                  <:description>
                    Due back
                    <FormatDate
                      @date={{batch.deadline}}
                      @month='short'
                      @day='numeric'
                      @hour='numeric'
                      @minute='2-digit'
                      @locale='en-US'
                      @hour12={{(viewerHour12)}}
                      @timeZoneName='short'
                    />
                  </:description>
                </Item>
              </li>
            {{/each}}
          </ul>
          {{#if this.heldNotListed}}
            <p class='controls__more' data-test-automation-held-more>
              And
              {{this.heldNotListedWords}}
              more.
            </p>
          {{/if}}
        </Callout>
      {{/if}}

      {{#if this.resumeNeedsCap}}
        <Callout
          class='controls__held'
          @tone='warning'
          @title='Set a monthly limit to resume'
          data-test-automation-resume-needs-cap
        >
          <:default>
            An edit to the card removed the automation’s monthly limit while the
            automation was paused. The realm administrator who resumes the
            automation agrees to pay up to the card’s monthly limit, so the card
            needs one before anyone can resume the automation.
          </:default>
          <:action>
            <Button
              @appearance='outlined'
              @size='s'
              {{on 'click' this.setLimit}}
              data-test-automation-set-limit
            ><PencilIcon width='14' height='14' aria-hidden='true' />Set the
              monthly limit</Button>
          </:action>
        </Callout>
      {{/if}}

      <AlertDialog
        @open={{this.dialogOpen}}
        @onOpenChange={{this.onOpenChange}}
        @title={{this.dialogTitle}}
        @confirmLabel={{this.confirmLabel}}
        @tone={{this.confirmTone}}
        @busy={{this.busy}}
        @onConfirm={{this.confirm}}
        @onCancel={{this.cancelConfirm}}
        data-test-automation-confirm={{this.confirming}}
      >
        <Stack @gap='s'>
          {{#if this.confirmingPreview}}
            <p>
              Boxel runs the script now and saves nothing: Boxel stages the
              files the script writes, for you to look at. Boxel charges you for
              running the Preview.
            </p>
            <PreviewOutsideCalls
              @tone='warning'
              @payer='you'
              @batchedAI={{this.showsBatchedAI}}
            />
          {{else if this.confirmingRunNow}}
            <p>
              Boxel runs the script now and saves what the script writes,
              whether or not the automation is on. Boxel charges you for running
              the automation.
            </p>
          {{else if this.confirmingPause}}
            <p>
              Boxel will cancel the automation, and future triggers will be
              ignored until a realm administrator resumes the automation.
            </p>
            <p data-test-automation-confirm-pause-storage>
              Pausing doesn’t stop the storage charge for the files the
              automation’s runs created.
            </p>
            {{#if this.openBatchCount}}
              <Callout
                @tone='warning'
                @title='The automation is waiting on batched AI requests'
                data-test-automation-confirm-open-batches
              >
                The automation sent
                {{this.openBatchesWords}}
                of batched AI requests that haven’t come back. The pause holds
                each run waiting on a batch until a realm administrator resumes
                the automation, and Boxel still charges for the batched AI
                requests the automation already sent.
              </Callout>
            {{/if}}
          {{else if this.confirmingResume}}
            <p>
              Boxel runs the automation again each time a trigger fires{{if
                this.resumeStartsHeld
                ', and goes on with each run the pause held'
              }}.
            </p>
            <p data-test-automation-confirm-canceled-runs>
              A run the pause canceled partway saved nothing, and Boxel doesn’t
              start that run again. Triggers that fired while the automation was
              paused don’t run either.
            </p>
            {{#if this.viewerIsPayer}}
              <p>
                Boxel keeps charging the runs to you, up to the monthly limit of
                {{this.monthlyCapWords}}
                credits.
              </p>
            {{else}}
              <Callout
                @tone='info'
                @title='You become the payer'
                data-test-automation-confirm-new-payer
              >
                Resuming the automation makes you the payer in place of
                {{this.payerName}}. Boxel charges every later run{{if
                  this.resumeStartsHeld
                  ', and each run the pause held,'
                }}
                to your credits, up to the monthly limit of
                {{this.monthlyCapWords}}
                credits.
              </Callout>
            {{/if}}
          {{else if this.confirmingTurnOff}}
            <p>
              Boxel will cancel the automation’s waiting and running runs and
              turn the automation off.
            </p>
            <p data-test-automation-confirm-turn-off-vs-pause>
              Unlike a pause, turning off forgets the payer and the limits the
              payer agreed to, and stops the storage charge for the files the
              automation’s runs created. Turning the automation on again shows
              the switch-on screen, with a new estimate and a new agreement to
              pay. The card, the script and the files stay.
            </p>
            {{#if this.openBatchCount}}
              <Callout
                @tone='warning'
                @title='The automation is waiting on batched AI requests'
                data-test-automation-confirm-open-batches
              >
                The automation sent
                {{this.openBatchesWords}}
                of batched AI requests that haven’t come back. Turning off
                cancels each run waiting on a batch, and Boxel still charges for
                the batched AI requests the automation already sent.
              </Callout>
            {{/if}}
          {{/if}}
          {{#if this.failure}}
            <Callout
              @tone='danger'
              @title={{this.failureTitle}}
              data-test-automation-confirm-failure
            >{{this.failure}}</Callout>
          {{/if}}
        </Stack>
      </AlertDialog>
    {{/if}}
    <style scoped>
      .controls {
        margin: 0 0 var(--boxel-sp-sm);
      }
      .controls__done,
      .controls__held {
        margin: 0 0 var(--boxel-sp-sm);
      }
      .controls__lead {
        margin: 0 0 var(--boxel-sp-xs);
      }
      .controls__batches {
        display: grid;
        gap: var(--boxel-sp-4xs);
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .controls__more {
        margin: var(--boxel-sp-4xs) 0 0;
      }
    </style>
  </template>
}

// The automation's open batches of AI requests, earliest deadline first: a
// batch stays open until a pass of the run waiting on the batch reads the
// batch, the run reaches the deadline, or the run ends. Each row has the run
// that waits on the batch, how many requests the batch holds, when the run
// sent the batch, the deadline, OpenRouter's status for the batch, and what
// Boxel charged for the batch.
class OpenBatches extends GlimmerComponent<{
  Args: {
    batches: OpenBatch[];
    // How many open batches the automation has in all; the list holds the
    // ones with the earliest deadlines.
    count: number;
    showRun?: (runId: string) => void;
  };
}> {
  get more() {
    let { batches, count } = this.args;
    return count > batches.length
      ? `The list shows the ${tally(batches.length)} open batches with the earliest deadlines, of ${tally(count)} in all.`
      : undefined;
  }
  time = (iso: string | undefined) => (iso ? runClock(iso) : '—');
  // Each row's button names the batch the row is for.
  runLabel = (batch: OpenBatch) =>
    `Show the run waiting on the batch due ${runClock(batch.deadline)}`;
  stateText = (batch: OpenBatch) => {
    let state = batch.state ? batchStateText(batch.state) : '—';
    return batch.held ? `${state} · Run on hold` : state;
  };
  costText = (batch: OpenBatch) => batchCostText(batch.cost);
  pending = (batch: OpenBatch) => !batch.cost || batch.cost.kind === 'pending';
  showRun = (runId: string) => this.args.showRun?.(runId);
  get timeZone() {
    return localTimeZone();
  }
  <template>
    <div class='open-batches' data-test-automation-open-batches>
      {{#if @batches.length}}
        <p class='open-batches__lead'>
          Each batch of AI requests a run waits on, earliest deadline first. All
          times are in the local time zone,
          {{this.timeZone}}.
        </p>
        <Table @label='Open Batched AI requests'>
          <:head>
            <tr>
              <th scope='col'>Run</th>
              <th scope='col'>Requests</th>
              <th scope='col'>Submitted</th>
              <th scope='col'>Deadline</th>
              <th scope='col'>AI provider status</th>
              <th scope='col'>Cost</th>
            </tr>
          </:head>
          <:body>
            {{#each @batches as |batch|}}
              <tr data-test-automation-open-batch={{batch.batchId}}>
                <td>
                  {{#if batch.runId}}
                    <Button
                      @appearance='link'
                      @size='s'
                      aria-label={{this.runLabel batch}}
                      data-test-automation-open-batch-run={{batch.runId}}
                      {{on 'click' (fn this.showRun batch.runId)}}
                    >Show the run</Button>
                  {{else}}
                    —
                  {{/if}}
                </td>
                <td>{{tally batch.requestCount}}</td>
                <td>{{this.time batch.submittedAt}}</td>
                <td>{{this.time batch.deadline}}</td>
                <td data-test-automation-open-batch-state>{{this.stateText
                    batch
                  }}</td>
                <td>
                  {{#if (this.pending batch)}}
                    <Chip
                      @label='Pending'
                      @tone='neutral'
                      data-test-automation-open-batch-cost='pending'
                    />
                  {{else}}
                    <span
                      data-test-automation-open-batch-cost='settled'
                    >{{this.costText batch}}</span>
                  {{/if}}
                </td>
              </tr>
            {{/each}}
          </:body>
        </Table>
        {{#if this.more}}
          <p class='open-batches__lead' data-test-automation-open-batches-more>
            {{this.more}}
          </p>
        {{/if}}
      {{else}}
        <EmptyState
          @size='s'
          @texture={{false}}
          @title='No open Batched AI requests'
          @message='Boxel lists a batch of AI requests here from the moment a run sends the batch until the run goes on past the batch, or the run ends.'
          data-test-automation-open-batches-empty
        />
      {{/if}}
    </div>
    <style scoped>
      .open-batches {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-xs);
      }
      .open-batches__lead {
        color: var(--muted-foreground);
      }
    </style>
  </template>
}

class Isolated extends Component<typeof Automation> {
  // Leads the triggers: how many there are, and how they combine.
  get showsBatchedAI() {
    return (
      Boolean(this.args.model.batchedAI) && allowsAIRequests(this.args.model)
    );
  }
  get batchedAILabel() {
    let minutes =
      this.args.model.batchDeadlineMinutes ?? DEFAULT_BATCH_DEADLINE_MINUTES;
    return `Batched AI, waits up to ${waitLength(minutes)}`;
  }
  get triggerLead() {
    let n = this.args.model.triggers?.length ?? 0;
    return n === 1
      ? 'This automation has one trigger and runs each time that trigger fires.'
      : `This automation has ${n} triggers and runs each time any one of those triggers fires.`;
  }
  get hasOperations() {
    return (this.args.model.operations?.length ?? 0) > 0;
  }
  get params() {
    return (this.args.model.params ?? []).map((p) => ({
      key: p.name ?? '',
      value: p.value ?? '',
    }));
  }
  get scriptURL() {
    return this.args.model.script?.id;
  }
  get realmHref() {
    return this.args.model[realmURL]?.href;
  }
  get realmId() {
    return instanceRealmId(this.args.model as Automation);
  }
  get automation() {
    return this.args.model as Automation;
  }
  get tools() {
    return toolsOf(this.args.context);
  }
  private server = automationStatus(this, () => ({
    id: this.args.model.id,
    realm: this.realmHref,
    realmId: this.realmId,
    tools: toolsOf(this.args.context),
    keyApprovals: true,
  }));
  get status() {
    return this.server.current.visible ? this.server.current.status : undefined;
  }
  get directWriter() {
    return this.server.current.visible;
  }
  get statusKnown() {
    return this.server.current.known;
  }
  get keyApprovals() {
    let status = this.status;
    return status?.switchedOn &&
      status.keyApprovals?.operations.some(
        ({ state, slots }) => state === 'unavailable' || slots.length > 0,
      )
      ? status.keyApprovals
      : undefined;
  }
  // What the viewer approves for the automation, which the notice and the Key
  // approvals section each show beside their Approve button. An edit, an
  // approval or a run that ends answers the status with new key approvals. A
  // run that only moved keeps the ones already read, and changes no code.
  approval = approvalRequest(this, () => ({
    id: this.args.model.id,
    realm: this.realmHref,
    realmId: this.realmId,
    tools: this.tools,
    wanted:
      (this.notice !== undefined && noticeAsksApproval(this.notice)) ||
      (this.keyApprovals !== undefined &&
        waitsOnViewerApproval(this.keyApprovals)),
    basis: this.keyApprovals ?? this.status,
  }));
  private runList = automationRuns(this, () => ({
    id: this.args.model.id,
    realm: this.realmHref,
    realmId: this.realmId,
    tools: toolsOf(this.args.context),
  }));
  get runs() {
    return this.runList.current.state;
  }
  get showsRuns() {
    return this.runs.visible;
  }
  // The automation's open batches of AI requests, shown while the card turns
  // on batched AI or any batch is still open.
  get openBatches(): { batches: OpenBatch[]; count: number } | undefined {
    let status = this.status;
    if (!status?.switchedOn || status.openBatches === undefined) {
      return undefined;
    }
    let batches = status.openBatches;
    let count = status.openBatchCount ?? batches.length;
    return this.showsBatchedAI || count > 0 ? { batches, count } : undefined;
  }
  get openBatchesSummary() {
    let count = this.openBatches?.count ?? 0;
    return count === 1 ? '1 open batch' : `${tally(count)} open batches`;
  }
  // The automation's storage, read again whenever the automation's last run
  // or state moves on, since a run that saves files adds to the storage and
  // a state change starts or stops the charge.
  private storageRead = automationStorage(this, () => ({
    realm: this.directWriter ? this.realmHref : undefined,
    automation: this.args.model.id,
    tools: toolsOf(this.args.context),
    refresh: [
      this.status?.switchedOn ? this.status.state : 'off',
      this.status?.lastRun?.runId,
      this.status?.lastRun?.state,
    ].join('|'),
  }));
  get storage() {
    return this.storageRead.current.state.value;
  }
  get storageFailure() {
    return this.storageRead.current.state.failure;
  }
  // Only the realm's direct writers read the storage; the route refuses
  // anyone else, and the section stays hidden for them.
  get showsStorage() {
    return this.directWriter && this.storageFailure !== 'refused';
  }
  // What the automation cost, read again whenever the automation's last run
  // or state moves on, which brings the run's own charges, and on a slow
  // interval for the charges that land later (`automationCost`).
  private costRead = automationCost(this, () => ({
    realm: this.directWriter ? this.realmHref : undefined,
    automation: this.args.model.id,
    tools: toolsOf(this.args.context),
    refresh: [
      this.status?.switchedOn ? this.status.state : 'off',
      this.status?.lastRun?.runId,
      this.status?.lastRun?.state,
    ].join('|'),
  }));
  get cost() {
    return this.costRead.current.state.value;
  }
  get costFailure() {
    return this.costRead.current.state.failure;
  }
  // Only the realm's direct writers read the cost. Only a switched-on
  // automation has charges the limits count, but Previews and Run nows need
  // no switch-on, so the section also shows for an automation that isn't on
  // once Boxel has charged a Preview or a Run now.
  get showsCost() {
    if (!this.directWriter || this.costFailure === 'refused') {
      return false;
    }
    return Boolean(
      this.status?.switchedOn ||
      this.cost?.months.some((month) => byHandOf(month).total > 0),
    );
  }
  // The automation's notice, when the viewer is someone the notice is for.
  get notice(): AutomationNotice | undefined {
    let status = this.status;
    let notice = status?.switchedOn ? status.notice : undefined;
    return notice?.forViewer ? notice : undefined;
  }
  get noticeName() {
    return this.args.model.cardTitle?.trim() || 'the automation';
  }
  // The Runs section's disclosure, which a run a control starts opens.
  @tracked runsOpen = false;
  toggleRuns = (open: boolean) => {
    this.runsOpen = open;
  };
  // Opens a run's own card, on the stack in interact mode or in code mode's
  // preview: a notice's run, a stored file's, a batch's, or a row of Runs.
  openRun = (runId: string) => {
    let realm = this.realmHref;
    if (realm) {
      this.args.viewCard?.(runCardURL(realm, runId), 'isolated');
    }
  };
  // This view's own Limits section. The page can show several Automation
  // cards at once, such as two stack items or a code-mode preview beside a
  // stack, so a search of the whole page could find another card's section.
  private limitsSection: HTMLElement | undefined;
  holdLimitsSection = modifier((element: HTMLElement) => {
    this.limitsSection = element;
    return () => {
      if (this.limitsSection === element) {
        this.limitsSection = undefined;
      }
    };
  });
  // Opens the automation's editor, where the monthly limit is set, or, where
  // the view can't open an editor, scrolls to this view's Limits section and
  // moves focus there, so keyboard and screen-reader users land on the
  // section too. The scroll is instant for a viewer who asks for reduced
  // motion.
  setLimit = () => {
    if (this.args.editCard) {
      this.args.editCard(this.args.model as Automation);
      return;
    }
    let section = this.limitsSection;
    if (!section) {
      return;
    }
    let reduceMotion = window.matchMedia?.(
      '(prefers-reduced-motion: reduce)',
    ).matches;
    section.scrollIntoView({
      behavior: reduceMotion ? 'auto' : 'smooth',
      block: 'start',
    });
    section.focus({ preventScroll: true });
  };
  // A run a control just started: the run's card opens, and the Runs
  // section opens on page 1, read again so the page lists the new run.
  showStartedRun = (runId: string) => {
    this.runsOpen = true;
    this.showRunsPage(1);
    this.openRun(runId);
  };
  showRunsPage = (page: number) => this.runList.current.showPage(page);
  get runsSummary() {
    let total = this.runs.total;
    return total === 1 ? '1 run' : `${total.toLocaleString('en-US')} runs`;
  }
  triggerKindOf = (label: string | null) =>
    (this.args.model.triggers ?? []).find((trigger) => trigger?.label === label)
      ?.kind ?? undefined;
  get look() {
    return stateLook(this.status);
  }
  get stateSentence() {
    if (!this.status) {
      return undefined;
    }
    return stateSteps(this.status)?.lead ?? stateSentence(this.status);
  }
  get stateSteps() {
    return this.status ? (stateSteps(this.status)?.steps ?? []) : [];
  }
  get statusItems() {
    return this.status
      ? statusItems(this.status, this.args.model.triggers)
      : [];
  }
  get pauseProblems() {
    return pauseProblemRows(
      this.status,
      (this.args.model.triggers ?? []).map((trigger) => trigger?.label),
    );
  }
  // The script, read once for the Script section and for the milestones the
  // script declares.
  private script = scriptText(this, () => ({
    url: this.scriptURL,
    realm: this.realmHref,
    realmId: this.realmId,
    tools: toolsOf(this.args.context),
  }));
  get scriptState() {
    return this.script.current;
  }
  // The milestones the script declares with realm.progress.plan, read from
  // its text, shown before any run has reported its own.
  get declaredPlan() {
    let text = this.scriptState.text;
    return text ? declaredMilestones(text) : undefined;
  }
  get declaredRows() {
    return declaredMilestoneRows(this.declaredPlan ?? []);
  }
  // The run in progress when there is one, otherwise the last run that
  // ended, when it reported milestones or a plan.
  get shownRun() {
    let run = this.status?.currentRun ?? this.status?.lastRun;
    return run && (run.milestones.length > 0 || run.plan.length > 0)
      ? run
      : undefined;
  }
  // Counts the time of the milestone the run in progress is in.
  private clock = liveClock(this, () =>
    inOpenMilestone(this.status?.currentRun),
  );
  get shownRunRows() {
    return this.shownRun
      ? runMilestoneRows(
          this.shownRun,
          undefined,
          this.clock.since(this.server.current.readAt),
        )
      : [];
  }
  get shownRunLead() {
    return this.shownRun ? runLead(this.shownRun) : undefined;
  }

  // What the section says when there is no last run to list: a viewer who
  // isn't a direct writer never sees runs; a direct writer sees them once a
  // run ends and the script reports milestones.
  get milestonesEmptyMessage() {
    if (!this.status) {
      return 'A realm administrator sees the milestones of the last run here.';
    }
    return this.status.lastRun
      ? 'The last run reported no milestones. A script reports milestones with realm.progress.plan and realm.progress.milestone.'
      : 'The milestones the script reports show here after a run ends.';
  }

  timeZoneAt = (index: number) => this.args.model.triggers?.[index]?.timeZone;
  // Each trigger's view reads its own status by label, to list its last runs.
  @provide(TriggerStatusContextName)
  get triggerStatus() {
    let status = this.status;
    return (label: string | null | undefined) => statusOfTrigger(status, label);
  }
  triggerStatusAt = (index: number) =>
    statusOfTrigger(this.status, this.args.model.triggers?.[index]?.label);
  <template>
    <article class='automation' {{this.clock.watch}} data-test-automation>
      <header class='automation__header'>
        <span class='automation__badge' aria-hidden='true'>
          <CalendarClockIcon width='28' height='28' />
        </span>
        <div class='automation__intro'>
          <p class='automation__eyebrow'>Automation</p>
          <h1 class='automation__title'><@fields.cardTitle /></h1>
          {{#if @model.cardDescription}}
            <p class='automation__summary'><@fields.cardDescription /></p>
          {{/if}}
          <ShowInConsole
            class='automation__console'
            @model={{@model}}
            @context={{@context}}
            @directWriter={{this.directWriter}}
          />
        </div>
        <Stack
          class='automation__chips'
          @orientation='horizontal'
          @wrap={{true}}
          @gap='xs'
          @justify='end'
        >
          {{#if this.look}}
            <Chip
              @label={{this.look.label}}
              @tone={{this.look.tone}}
              data-test-automation-header-state={{this.look.label}}
            />
          {{/if}}
          {{#if this.showsBatchedAI}}
            <Chip @label={{this.batchedAILabel}} @tone='info' />
          {{/if}}
        </Stack>
      </header>

      {{#if this.notice}}
        <AutomationNoticeCallout
          @notice={{this.notice}}
          @approval={{this.approval.current}}
          @name={{this.noticeName}}
          @automation={{@model.id}}
          @realm={{this.realmHref}}
          @tools={{this.tools}}
          @showRun={{this.openRun}}
        />
      {{/if}}
      {{#if this.status}}
        <PanelSection
          @title='Status'
          @collapsible={{false}}
          data-test-automation-status
        >
          <p class='automation__lead' data-test-automation-state-sentence>
            {{this.stateSentence}}
          </p>
          {{#if this.stateSteps.length}}
            <ol class='automation__steps' data-test-automation-state-steps>
              {{#each this.stateSteps as |step|}}
                <li>{{step}}</li>
              {{/each}}
            </ol>
          {{/if}}
          <AutomationControls
            @model={{this.automation}}
            @context={{@context}}
            @realm={{this.realmHref}}
            @status={{this.status}}
            @tools={{this.tools}}
            @showRun={{this.showStartedRun}}
            @setLimit={{this.setLimit}}
          />
          <StatusFacts @items={{this.statusItems}} @columns={{2}} />
          {{#if this.pauseProblems.length}}
            <Callout
              @tone='danger'
              @title='Problems to fix'
              data-test-automation-pause-problems
            >
              <ul class='automation__problems'>
                {{#each this.pauseProblems as |problem|}}
                  <li>
                    <Item
                      @size='s'
                      @wrap={{true}}
                      @title={{problem.place}}
                      @description={{problem.message}}
                      data-test-automation-pause-problem={{problem.place}}
                    />
                  </li>
                {{/each}}
              </ul>
            </Callout>
          {{/if}}
        </PanelSection>
      {{else if this.statusKnown}}
        <Callout
          @tone='info'
          @title='Who turns this automation on, and who pays'
          data-test-automation-who-pays
        >
          This automation runs only after a realm administrator turns the
          automation on. That person pays for every run.
        </Callout>
      {{/if}}

      {{! The script declares its milestones and marks each one as a run
          reaches it; they come from the last run, not from a field here. }}
      <PanelSection
        @title='Run milestones'
        @collapsible={{false}}
        data-test-automation-milestones
      >
        {{#if this.shownRun}}
          <p class='automation__lead' data-test-automation-milestones-lead>
            {{this.shownRunLead}}
          </p>
          <MilestoneTimeline
            @rows={{this.shownRunRows}}
            @label='Milestones of the run'
          />
        {{else if this.declaredPlan}}
          <p class='automation__lead' data-test-automation-milestones-lead>
            The milestones the script plans to reach, in order. Each run reports
            how far the script got.
          </p>
          <MilestoneTimeline
            @rows={{this.declaredRows}}
            @label='Milestones the script declares'
          />
        {{else if this.statusKnown}}
          <EmptyState
            @size='s'
            @texture={{false}}
            @title='Shown from runs'
            @message={{this.milestonesEmptyMessage}}
          />
        {{else}}
          {{! Until the status answers, the view can't tell an administrator
              from anyone else, so the empty state waits for it. }}
          <LoadingState @label='Loading the milestones' />
        {{/if}}
      </PanelSection>

      <PanelSection @title='When the automation runs' @collapsible={{false}}>
        {{#if @model.triggers.length}}
          <p class='automation__lead'>{{this.triggerLead}}</p>
          <div class='automation__rows'>
            {{#each @fields.triggers as |Trigger index|}}
              <div class='automation__row'>
                <Trigger />
                {{#let (this.triggerStatusAt index) as |progress|}}
                  {{#if progress}}
                    <div
                      class='automation__progress'
                      data-test-automation-trigger-progress={{progress.label}}
                    >
                      <StatusFacts
                        @items={{triggerItems progress (this.timeZoneAt index)}}
                        @size='s'
                      />
                    </div>
                  {{/if}}
                {{/let}}
              </div>
            {{/each}}
          </div>
        {{else}}
          <EmptyState
            @size='s'
            @texture={{false}}
            @title='No triggers'
            @message='Add a schedule, a one-time run or a webhook to say when this automation runs.'
          />
        {{/if}}
      </PanelSection>

      {{#if this.openBatches}}
        <PanelSection
          @title='Batched AI'
          @collapsible={{false}}
          @summary={{this.openBatchesSummary}}
          data-test-automation-open-batches-section
        >
          <OpenBatches
            @batches={{this.openBatches.batches}}
            @count={{this.openBatches.count}}
            @showRun={{this.openRun}}
          />
        </PanelSection>
      {{/if}}

      {{#if this.showsRuns}}
        <PanelSection
          @title='Runs'
          @open={{this.runsOpen}}
          @onToggle={{this.toggleRuns}}
          @summary={{this.runsSummary}}
          data-test-automation-runs-section
        >
          <AutomationRuns
            @runs={{this.runs}}
            @showPage={{this.showRunsPage}}
            @triggerKind={{this.triggerKindOf}}
            @realm={{this.realmHref}}
            @tools={{this.tools}}
            @openRun={{this.openRun}}
          />
        </PanelSection>
      {{/if}}

      <PanelSection @title='Script' @collapsible={{false}}>
        <p class='automation__lead'>
          The script is what actually runs each time this automation runs.
        </p>
        {{#if this.scriptURL}}
          <ScriptView @url={{this.scriptURL}} @state={{this.scriptState}} />
        {{else}}
          <EmptyState
            @size='s'
            @texture={{false}}
            @title='No script'
            @message='Link a script file, or create one, in the edit view. This automation won’t run without a script.'
          />
        {{/if}}
      </PanelSection>

      {{#if this.showsCost}}
        <PanelSection
          @title='Cost'
          @collapsible={{false}}
          data-test-automation-cost
        >
          {{#if this.cost}}
            <CostSection @cost={{this.cost}} />
          {{else if this.costFailure}}
            <Callout
              @tone='warning'
              @title='Boxel couldn’t read the cost'
              data-test-automation-cost-unreachable
            >
              Boxel tries again every few seconds.
            </Callout>
          {{else}}
            <LoadingState @label='Loading the cost' />
          {{/if}}
        </PanelSection>
      {{/if}}

      {{#if this.showsStorage}}
        <PanelSection
          @title='Storage'
          @collapsible={{false}}
          data-test-automation-storage
        >
          {{#if this.storage}}
            <StorageSection
              @storage={{this.storage}}
              @showRun={{this.openRun}}
            />
          {{else if this.storageFailure}}
            <Callout
              @tone='warning'
              @title='Boxel couldn’t read the storage'
              data-test-automation-storage-unreachable
            >
              Boxel tries again every few seconds.
            </Callout>
          {{else}}
            <LoadingState @label='Loading the storage' />
          {{/if}}
        </PanelSection>
      {{/if}}

      <PanelSection
        @title='Limits'
        @collapsible={{false}}
        tabindex='-1'
        data-test-automation-limits
        {{this.holdLimitsSection}}
      >
        <p class='automation__lead'>
          Boxel allows you to configure limits on what automations may do. Boxel
          stops any run that tries to exceed these limits.
        </p>
        <@fields.caps />
      </PanelSection>

      <PanelSection @title='Outside services' @collapsible={{false}}>
        {{#if this.hasOperations}}
          <p class='automation__lead'>
            The only outside calls the script may make. The script can’t reach
            any other service.
          </p>
          <div class='automation__rows'>
            {{#each @fields.operations as |Operation|}}
              <Operation class='automation__row' />
            {{/each}}
          </div>
        {{else}}
          <EmptyState
            @size='s'
            @texture={{false}}
            @title='No outside services'
            @message='The script can’t contact any service outside this workspace.'
          />
        {{/if}}
      </PanelSection>

      {{#if this.keyApprovals}}
        <PanelSection
          @title='Key approvals'
          @collapsible={{false}}
          data-test-automation-key-approvals
        >
          <KeyApprovalsSection
            @approvals={{this.keyApprovals}}
            @approval={{this.approval.current}}
            @automation={{@model.id}}
            @realm={{this.realmHref}}
            @tools={{this.tools}}
          />
        </PanelSection>
      {{/if}}

      <PanelSection
        @title='Other workspaces'
        @collapsible={{false}}
        data-test-automation-read-realms
      >
        {{#if @model.realms.length}}
          <p class='automation__lead'>
            {{#if (writesAnyRealm @model.realms)}}
              The runs read the cards and files of each workspace below, and
              save cards and files in each workspace marked “reads and writes”.
              Boxel saves the changes in every workspace together once the
              script finishes. When Boxel can’t save every workspace, Boxel
              saves nothing. Boxel runs the automation only while the payer is a
              realm administrator of each workspace.
            {{else}}
              The runs read the cards and files of each workspace below and
              never change those workspaces. Boxel runs the automation only
              while the payer is a realm administrator of each workspace.
            {{/if}}
          </p>
          <div class='automation__rows'>
            {{#each @fields.realms as |Realm|}}
              <Realm class='automation__row' />
            {{/each}}
          </div>
        {{else}}
          <EmptyState
            @size='s'
            @texture={{false}}
            @title='No other workspaces'
            @message='The runs read and write only this workspace.'
          />
        {{/if}}
      </PanelSection>

      <PanelSection @title='Params' @collapsible={{false}}>
        {{#if this.params.length}}
          <KeyValue @items={{this.params}} @divided={{true}} />
        {{else}}
          <EmptyState
            @size='s'
            @texture={{false}}
            @title='No params'
            @message='Values handed to the script at the start of each run.'
          />
        {{/if}}
      </PanelSection>
    </article>
    <style scoped>
      .automation {
        /* The containing block of the visually hidden text Pret UI
           components carry, which is positioned: without one here, that
           text lands on the host's card container, which then scrolls as
           well as this view. */
        position: relative;
        display: grid;
        align-content: start;
        gap: var(--boxel-sp-lg);
        height: 100%;
        overflow-y: auto;
        padding: var(--boxel-sp-xl);
        container-type: inline-size;
      }
      .automation__header {
        display: grid;
        grid-template-columns: auto minmax(0, 1fr) auto;
        align-items: start;
        gap: var(--boxel-sp);
      }
      /* Under the title, where the title's column gives the action room,
         rather than in the chip column, which would take that room from the
         title. */
      .automation__console {
        margin-block-start: var(--boxel-sp-xs);
      }
      .automation__badge {
        display: grid;
        place-items: center;
        width: 3.5rem;
        height: 3.5rem;
        border-radius: var(--radius);
        background-color: var(--primary);
        color: var(--primary-foreground);
      }
      .automation__eyebrow {
        font-family: var(--boxel-eyebrow-font-family);
        font-size: var(--boxel-eyebrow-font-size);
        font-weight: var(--boxel-eyebrow-font-weight);
        line-height: var(--boxel-eyebrow-line-height);
        letter-spacing: var(--boxel-eyebrow-letter-spacing);
        text-transform: uppercase;
        color: var(--muted-foreground);
      }
      .automation__summary {
        margin-top: var(--boxel-sp-4xs);
        color: var(--muted-foreground);
        max-width: 60ch;
      }
      .automation__lead {
        margin: 0 0 var(--boxel-sp-sm);
        color: var(--foreground);
      }
      .automation__steps {
        margin: 0 0 var(--boxel-sp-sm);
        padding-inline-start: var(--boxel-sp-lg);
        display: grid;
        gap: var(--boxel-sp-4xs);
        color: var(--foreground);
      }
      .automation__problems {
        display: grid;
        gap: var(--boxel-sp-xs);
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .automation__rows {
        display: grid;
        border: 1px solid var(--border);
        border-radius: var(--radius);
      }
      .automation__row + .automation__row {
        border-top: 1px solid var(--border);
      }
      .automation__row {
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
      }
      .automation__progress {
        margin-top: var(--boxel-sp-xs);
        padding-inline-start: calc(2rem + var(--boxel-sp-sm));
      }
      @container (inline-size < 40rem) {
        .automation {
          padding: var(--boxel-sp);
        }
        /* A narrow header gives the chips a row of their own under the
           title, so the title's column keeps room for the title and the
           Show in Automations button. */
        .automation__chips {
          grid-column: 2 / -1;
          justify-content: start;
        }
      }
    </style>
  </template>
}

// What a new script starts with: a comment on what a script is, and one
// reported step, so it runs as soon as it's created.
const STARTER_SCRIPT = `/* global realm */
// A Realm Runner script: the body of an async function, run with the
// automation's \`realm\` object. Find cards with realm.cards.search and
// write files with realm.fs.writeText. Name the run's milestones up front
// with realm.progress.plan, mark each as the script reaches it with
// realm.progress.milestone, and report each notable task inside one, such
// as "Grouped the bug label", with realm.progress.task.

realm.progress.plan(['Start']);
realm.progress.milestone('Start');
`;

// A file path inside the workspace, without its extension: letters, digits,
// dashes, underscores and dots, with folders separated by slashes.
const SCRIPT_PATH =
  /^[A-Za-z0-9_-][A-Za-z0-9_.-]*(\/[A-Za-z0-9_-][A-Za-z0-9_.-]*)*$/;

function slugOf(title: string | undefined) {
  return (title ?? '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '');
}

// Creates a script file in the card's workspace, starting from a short
// outline, and links it to the card. Shaped like code mode's new-file
// dialog, with the workspace fixed: an automation's script must live in its
// own workspace.
class NewScript extends GlimmerComponent<{
  Args: {
    realm: string | undefined;
    context: CardContext | undefined;
    cardTitle: string | undefined;
    onCreated: (file: FileDef) => void;
  };
}> {
  @tracked open = false;
  @tracked name: string | undefined;
  @tracked creating = false;
  @tracked failure: string | undefined;
  get suggested() {
    return `scripts/${slugOf(this.args.cardTitle) || 'automation'}`;
  }
  get path() {
    return (this.name ?? this.suggested).trim().replace(/\.js$/, '');
  }
  get scriptFile() {
    return `${this.path}.js`;
  }
  get problem() {
    if (this.name === undefined) {
      return undefined;
    }
    if (!this.path) {
      return 'Enter a file name.';
    }
    if (!SCRIPT_PATH.test(this.path) || this.path.split('/').includes('..')) {
      return 'Use letters, numbers, dashes and underscores, with folders separated by a slash.';
    }
    return undefined;
  }
  get available() {
    return Boolean(this.args.realm && toolsOf(this.args.context));
  }
  get canCreate() {
    return !this.problem && Boolean(this.path) && !this.creating;
  }
  show = () => {
    this.name = undefined;
    this.failure = undefined;
    this.open = true;
  };
  close = () => {
    if (!this.creating) {
      this.open = false;
    }
  };
  setName = (value: string) => {
    this.name = value;
    this.failure = undefined;
  };
  create = async () => {
    let tools = toolsOf(this.args.context);
    let store = this.args.context?.store;
    if (!this.canCreate || !tools || !store || !this.args.realm) {
      return;
    }
    let url = new URL(`${this.path}.js`, this.args.realm).href;
    this.creating = true;
    this.failure = undefined;
    try {
      await new WriteTextFileTool(tools).execute({
        path: url,
        content: STARTER_SCRIPT,
      });
      let file = await store.get(url, { type: 'file-meta' });
      if (!(file instanceof FileDef)) {
        throw new Error('The script was created, but couldn’t be linked.');
      }
      this.args.onCreated(file);
      this.open = false;
    } catch (e) {
      let message = e instanceof Error ? e.message : String(e);
      this.failure = message.startsWith('File already exists')
        ? 'A file with that name already exists. Choose another name, or link the existing file with Link a file.'
        : message;
    } finally {
      this.creating = false;
    }
  };
  <template>
    {{#if this.available}}
      <Button
        @tone='neutral'
        @appearance='outlined'
        {{on 'click' this.show}}
        data-test-automation-new-script
      >New script</Button>
      <Dialog
        @open={{this.open}}
        @onClose={{this.close}}
        @size='m'
        @label='New script'
      >
        <:title>New script</:title>
        <:default>
          <div class='new-script'>
            <Field
              @label='File name'
              @hint='In this workspace. Use a slash for folders.'
              @error={{this.problem}}
              as |id|
            >
              <div
                class='new-script__name'
                data-test-automation-new-script-name
              >
                <Input
                  @controlId={{id}}
                  @suffix='.js'
                  @value={{this.path}}
                  @onInput={{this.setName}}
                />
              </div>
            </Field>
            {{#unless this.problem}}
              <div class='new-script__path'>
                <span>Will be created as</span>
                <Token @value={{this.scriptFile}} @wrap={{true}} />
                <span>The new script starts from a short outline and is linked
                  to this automation.</span>
              </div>
            {{/unless}}
            {{#if this.failure}}
              <div data-test-automation-new-script-failure>
                <Callout @tone='danger' @title='The script wasn’t created'>
                  {{this.failure}}
                </Callout>
              </div>
            {{/if}}
          </div>
        </:default>
        <:footer>
          <Button
            @tone='neutral'
            @appearance='outlined'
            @disabled={{this.creating}}
            {{on 'click' this.close}}
          >Cancel</Button>
          <Button
            @busy={{this.creating}}
            @disabled={{if this.canCreate false true}}
            {{on 'click' this.create}}
            data-test-automation-new-script-create
          >Create</Button>
        </:footer>
      </Dialog>
    {{/if}}
    <style scoped>
      .new-script {
        display: grid;
        gap: var(--boxel-sp-sm);
      }
      /* Field sizes its control to its content */
      .new-script__name {
        justify-self: stretch;
      }
      .new-script__path {
        display: grid;
        gap: var(--boxel-sp-4xs);
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
    </style>
  </template>
}

// One outside call a card can make, as the chooser lists it.
interface OutsideCall {
  name: string;
  label: string;
  host: string;
}

// The workspaces every run reads, which the list never names.
const ALWAYS_READ_WORKSPACES = ['@cardstack/base/', '@cardstack/catalog/'];

// Adds another workspace for the runs to reach: one of the workspaces the
// viewer can write, other than the automation's own and the ones already
// listed. The new entry's access is `read`; the Read / Read and write
// control on the entry's row sets either access. The server checks that the
// payer is a realm administrator of the workspace when the automation is
// turned on. Without the host's tools (a prerendered view), or for a
// workspace the list doesn't show, the person types the workspace's URL.
interface AddRealmSignature {
  Args: {
    realm: string | undefined;
    chosen: string[];
    context: CardContext | undefined;
    onAdd: (realm: string) => void;
  };
}

class AddRealm extends GlimmerComponent<AddRealmSignature> {
  @tracked writable: { value: string; label: string; description: string }[] =
    [];
  @tracked picked: string | undefined;
  @tracked typed = '';

  constructor(owner: Owner, args: AddRealmSignature['Args']) {
    super(owner, args);
    this.loadWorkspaces();
  }

  private async loadWorkspaces() {
    let tools = toolsOf(this.args.context);
    if (!tools) {
      return;
    }
    try {
      let result = await new GetAllRealmMetasTool(tools).execute();
      this.writable = (result?.results ?? [])
        .filter((meta) => meta.canWrite && meta.realmIdentifier)
        .map((meta) => ({
          value: meta.realmIdentifier!,
          label: meta.info?.name || meta.realmIdentifier!,
          description: meta.realmIdentifier!,
        }));
    } catch {
      this.writable = [];
    }
  }

  private normalized(realm: string) {
    return realm.endsWith('/') ? realm : `${realm}/`;
  }

  get options() {
    let taken = new Set(
      [this.args.realm ?? '', ...this.args.chosen].map((realm) =>
        this.normalized(realm),
      ),
    );
    return this.writable.filter(
      (option) => !taken.has(this.normalized(option.value)),
    );
  }

  pick = (value: string) => (this.picked = value);
  type = (value: string) => (this.typed = value);

  // A workspace URL, or a prefix such as `@cardstack/catalog/`, as the server
  // reads the list (ADR 002 §1.1).
  get typedURL(): string | undefined {
    let value = this.typed.trim();
    return value && isAbsoluteIdentifier(value)
      ? this.normalized(value)
      : undefined;
  }

  get typedProblem(): string | undefined {
    return this.typed.trim() && !this.typedURL
      ? 'Enter the URL of a workspace, starting with https://'
      : undefined;
  }

  addPicked = () => {
    if (this.picked) {
      this.args.onAdd(this.normalized(this.picked));
      this.picked = undefined;
    }
  };

  addTyped = () => {
    let url = this.typedURL;
    if (url) {
      this.args.onAdd(url);
      this.typed = '';
    }
  };

  <template>
    <div class='add-realm'>
      {{#if this.options.length}}
        <Field @label='Add a workspace' @reserveMessage={{false}} as |id|>
          <div class='add-realm__row'>
            <Select
              @controlId={{id}}
              @options={{this.options}}
              @value={{this.picked}}
              @placeholder='Pick a workspace'
              @searchEnabled={{true}}
              @onValueChange={{this.pick}}
              data-test-automation-realm-picker
            />
            <Button
              @icon={{PlusIcon}}
              @tone='neutral'
              @appearance='outlined'
              @disabled={{if this.picked false true}}
              {{on 'click' this.addPicked}}
              data-test-automation-add-realm
            >Add</Button>
          </div>
        </Field>
      {{/if}}
      <Field
        @label='Or add a workspace by the workspace URL'
        @reserveMessage={{false}}
        @error={{this.typedProblem}}
        as |id|
      >
        <div class='add-realm__row'>
          <Input
            @controlId={{id}}
            @value={{this.typed}}
            @placeholder='https://…'
            @onInput={{this.type}}
            data-test-automation-realm-url
          />
          <Button
            @icon={{PlusIcon}}
            @tone='neutral'
            @appearance='outlined'
            @disabled={{if this.typedURL false true}}
            {{on 'click' this.addTyped}}
            data-test-automation-add-realm-url
          >Add</Button>
        </div>
      </Field>
    </div>
    <style scoped>
      .add-realm {
        display: grid;
        gap: var(--boxel-sp-sm);
      }
      /* A field's control area takes the width of what it holds, so the row
         sets its own: wide enough for a workspace URL, never wider than the
         section. */
      .add-realm__row {
        inline-size: 36rem;
        max-inline-size: 100%;
        display: grid;
        grid-template-columns: minmax(0, 1fr) auto;
        gap: var(--boxel-sp-xs);
        align-items: center;
      }
    </style>
  </template>
}

// Adds an outside service by choosing, not typing: pick the card the script
// will call, then one of the outside calls its type declares. Saved as the
// card's type and the call's name, which is what the server checks a run
// against.
class AddOutsideService extends GlimmerComponent<{
  Args: {
    realm: string | undefined;
    realmId: string | undefined;
    context: CardContext | undefined;
    onAdd: (targetType: ResolvedCodeRef, operation: string) => void;
  };
}> {
  @tracked open = false;
  @tracked card: CardDef | undefined;
  @tracked calls: OutsideCall[] = [];
  @tracked picked: string | undefined;
  @tracked failure: string | undefined;
  get available() {
    return Boolean(this.args.context?.store);
  }
  get cardName() {
    return this.card?.cardTitle ?? 'This card';
  }
  get options() {
    return this.calls.map((call) => ({
      value: call.name,
      label: call.label,
      description: call.host,
    }));
  }
  // The script names the card by its path in the workspace.
  get scriptLine() {
    let id = this.card?.id ?? '';
    let realmId = this.args.realmId;
    let path = (realmId ? pathInRealm(id, realmId) : undefined) ?? id;
    return `realm.operations.invoke('${path}', '${this.picked ?? ''}', {})`;
  }
  choose = async () => {
    this.failure = undefined;
    // The dialog is modal, so the card chooser can't be used while it's
    // open. It reopens once a card is picked, or when the chooser is
    // cancelled from Choose another card.
    let wasOpen = this.open;
    this.open = false;
    let id = await chooseCard(
      { filter: { type: baseCardRef } },
      this.args.realm
        ? {
            consumingRealm: new URL(this.args.realm),
            preselectConsumingRealm: true,
          }
        : undefined,
    );
    if (!id) {
      this.open = wasOpen;
      return;
    }
    let card = await this.args.context?.store.get(id);
    if (!(card instanceof CardDef)) {
      this.failure = 'That card couldn’t be loaded.';
      this.open = true;
      return;
    }
    this.card = card;
    this.calls = Object.entries(getDeclaredOperations(card))
      .filter(([, declaration]) => declaration.base === 'callApi')
      .map(([name, declaration]) => {
        let url = (declaration as { url?: string }).url ?? '';
        let host = '';
        try {
          host = new URL(url).host;
        } catch {
          host = url;
        }
        return { name, label: declaration.label ?? name, host };
      });
    this.picked = this.calls[0]?.name;
    this.open = true;
  };
  pick = (name: string) => (this.picked = name);
  close = () => (this.open = false);
  add = () => {
    let ref = this.card ? identifyCard(this.card.constructor) : undefined;
    if (!ref || !('module' in ref) || !this.picked) {
      return;
    }
    this.args.onAdd(ref as ResolvedCodeRef, this.picked);
    this.open = false;
  };
  <template>
    {{#if this.available}}
      <div>
        <Button
          @icon={{PlusIcon}}
          @tone='neutral'
          @appearance='outlined'
          {{on 'click' this.choose}}
          data-test-automation-add-service
        >Add an outside service</Button>
      </div>
      <Dialog
        @open={{this.open}}
        @onClose={{this.close}}
        @size='m'
        @label='Add an outside service'
      >
        <:title>Add an outside service</:title>
        <:default>
          <div class='add-service'>
            {{#if this.failure}}
              <p class='add-service__note'>{{this.failure}}</p>
            {{else if this.calls.length}}
              <p class='add-service__note'>The outside calls
                {{this.cardName}}
                can make:</p>
              <RadioGroup
                @options={{this.options}}
                @value={{this.picked}}
                @label='Outside calls'
                @onValueChange={{this.pick}}
                data-test-automation-service-calls
              />
              <div class='add-service__script'>
                <span>The script makes this call with</span>
                <Token @value={{this.scriptLine}} @wrap={{true}} />
              </div>
            {{else}}
              <p class='add-service__note' data-test-automation-no-calls>
                {{this.cardName}}
                makes no outside calls. Choose a card whose type declares one,
                such as a card for a GitHub repository.
              </p>
            {{/if}}
          </div>
        </:default>
        <:footer>
          <Button
            @tone='neutral'
            @appearance='outlined'
            {{on 'click' this.choose}}
            data-test-automation-choose-another-service
          >Choose another card</Button>
          <Button
            @disabled={{if this.picked false true}}
            {{on 'click' this.add}}
            data-test-automation-add-service-confirm
          >Add</Button>
        </:footer>
      </Dialog>
    {{/if}}
    <style scoped>
      .add-service {
        display: grid;
        gap: var(--boxel-sp);
      }
      .add-service {
        min-inline-size: 0;
      }
      .add-service__script {
        display: grid;
        gap: var(--boxel-sp-4xs);
        justify-items: start;
        font-size: var(--boxel-font-size-sm);
        color: var(--muted-foreground);
      }
    </style>
  </template>
}

class Edit extends Component<typeof Automation> {
  // A new automation starts with every limit filled in, so it can run as soon
  // as it has a script and a trigger. Only a card with no limits at all is
  // filled; one that has any keeps them as they are.
  constructor(owner: Owner, args: Edit['args']) {
    super(owner, args);
    Promise.resolve().then(() => {
      let caps = this.args.model.caps as unknown as
        | Record<string, unknown>
        | undefined;
      if (!caps || Object.keys(CAP_DEFAULTS).some((k) => caps![k] != null)) {
        return;
      }
      for (let [key, value] of Object.entries(CAP_DEFAULTS)) {
        caps[key] = value;
      }
    });
  }
  // Batched AI only changes how AI requests are sent, so it means nothing
  // while the limits allow no AI request or no AI spending.
  get allowsAI() {
    return allowsAIRequests(this.args.model);
  }
  // Left switchable while on, so a card that allows no AI requests can still
  // turn it off.
  get batchedAILocked() {
    return !this.allowsAI && !this.args.model.batchedAI;
  }
  setBatchedAI = (value: boolean) => (this.args.model.batchedAI = value);
  setBatchDeadline = (value: number | null) =>
    (this.args.model.batchDeadlineMinutes = value ?? undefined);
  get batchDeadlineHint() {
    let minutes =
      this.args.model.batchDeadlineMinutes ?? DEFAULT_BATCH_DEADLINE_MINUTES;
    return `Waits ${waitLength(minutes)}${
      this.args.model.batchDeadlineMinutes == null ? ' when left empty' : ''
    }. Up to 1,440 (24 hours).`;
  }
  get batchDeadlineProblem() {
    let minutes = this.args.model.batchDeadlineMinutes;
    return typeof minutes === 'number' && minutes < 60
      ? 'Under an hour, more answers miss the deadline and cost full price.'
      : undefined;
  }
  get scriptURL() {
    return this.args.model.script?.id;
  }
  @tracked scriptIssue: ReturnType<typeof listIssue> | undefined;
  linkScript = (file: FileDef) => {
    this.scriptIssue = undefined;
    this.args.model.script = file;
  };
  // Each trigger's runs are counted under its label, so no two may share one.
  get triggersIssue() {
    let labels = (this.args.model.triggers ?? [])
      .map((t) => (t.label ?? '').trim())
      .filter(Boolean);
    let repeated = labels.find((label, i) => labels.indexOf(label) !== i);
    return repeated
      ? listIssue(
          'triggers',
          `Two triggers share the label “${repeated}”: each needs its own`,
        )
      : undefined;
  }
  get paramsIssue() {
    return paramsIssue(this.args.model.params, 'params');
  }
  // The server refuses the automation's own workspace, the base and catalog
  // workspaces and a workspace named twice. The editor flags each one the
  // card's own identifiers can tell, as the person picks; the server judges
  // any other spelling when the automation is turned on.
  get realmsIssue() {
    let own = this.realmId;
    let realms = this.chosenRealms.map((realm) =>
      realm.endsWith('/') ? realm : `${realm}/`,
    );
    if (own && realms.includes(own.endsWith('/') ? own : `${own}/`)) {
      return listIssue(
        'realms',
        'Every run reads the automation’s own workspace already; remove the automation’s own workspace from the list',
      );
    }
    let always = realms.find((realm) => ALWAYS_READ_WORKSPACES.includes(realm));
    if (always) {
      return listIssue(
        'realms',
        `Every run reads ${always} already; remove ${always} from the list`,
      );
    }
    let repeated = realms.find((realm, i) => realms.indexOf(realm) !== i);
    return repeated
      ? listIssue('realms', `The list names ${repeated} more than once`)
      : undefined;
  }
  addOperation = (targetType: ResolvedCodeRef, operation: string) => {
    this.args.model.operations = [
      ...(this.args.model.operations ?? []),
      new AutomationOperation({ targetType, operation }),
    ];
  };
  // Triggers and params are lists drawn here, with Pret UI's buttons, rather
  // than the base list editor's. Each change replaces the list so the card
  // notices it.
  addTrigger = () => {
    this.args.model.triggers = [
      ...(this.args.model.triggers ?? []),
      new AutomationTrigger(),
    ];
  };
  // Each row's controls are named for their row, so a screen reader's list
  // of buttons says which trigger, service or param each one removes. A row
  // with no name yet goes by its position.
  removeTriggerLabel = (index: number) => {
    let label = this.args.model.triggers?.[index]?.label?.trim();
    return `Remove this trigger, ${label || `trigger ${index + 1}`}`;
  };
  removeServiceLabel = (index: number) => {
    let operation = this.args.model.operations?.[index]?.operation;
    return operation
      ? `Remove the outside service ${operationTitle(operation)}`
      : `Remove outside service ${index + 1}`;
  };
  removeParamLabel = (index: number) => {
    let name = this.args.model.params?.[index]?.name?.trim();
    return name ? `Remove the param ${name}` : `Remove param ${index + 1}`;
  };
  paramInputLabel = (index: number, part: 'Name' | 'Value') =>
    `${part} of param ${index + 1}`;
  removeTrigger = (index: number) => {
    this.args.model.triggers = (this.args.model.triggers ?? []).filter(
      (_, i) => i !== index,
    );
  };
  // Each change replaces the list so the card notices it.
  setParam = (index: number, key: 'name' | 'value', value: string) => {
    let params = [...(this.args.model.params ?? [])];
    params[index][key] = value;
    this.args.model.params = params;
  };
  addParam = () => {
    this.args.model.params = [
      ...(this.args.model.params ?? []),
      new AutomationParam({ name: '', value: '' }),
    ];
  };
  removeParam = (index: number) => {
    this.args.model.params = (this.args.model.params ?? []).filter(
      (_, i) => i !== index,
    );
  };
  removeOperation = (index: number) => {
    this.args.model.operations = (this.args.model.operations ?? []).filter(
      (_, i) => i !== index,
    );
  };
  addRealm = (realm: string) => {
    this.args.model.realms = [
      ...(this.args.model.realms ?? []),
      new AutomationRealm({ realm, access: 'read' }),
    ];
  };
  // Each change replaces the list so the card notices it.
  setRealmAccess = (index: number, access: string) => {
    let realms = [...(this.args.model.realms ?? [])];
    realms[index].access = realmAccessOf(access);
    this.args.model.realms = realms;
  };
  realmAccessLabel = (index: number) => {
    let realm = this.args.model.realms?.[index]?.realm?.trim();
    return realm
      ? `What the runs do in ${realm}`
      : `What the runs do in workspace ${index + 1}`;
  };
  removeRealm = (index: number) => {
    this.args.model.realms = (this.args.model.realms ?? []).filter(
      (_, i) => i !== index,
    );
  };
  removeRealmLabel = (index: number) => {
    let realm = this.args.model.realms?.[index]?.realm?.trim();
    return realm
      ? `Remove the workspace ${realm}`
      : `Remove workspace ${index + 1}`;
  };
  get chosenRealms(): string[] {
    return (this.args.model.realms ?? [])
      .map((entry) => entry.realm?.trim())
      .filter((realm): realm is string => Boolean(realm));
  }
  // A run reads its script from the automation's own workspace, so a file
  // from another one can't be linked.
  chooseScript = async () => {
    let file = await chooseFile();
    if (!file) {
      return;
    }
    let realmId = this.realmId;
    if (realmId && file.id && !pathInRealm(file.id, realmId)) {
      this.scriptIssue = listIssue(
        'script',
        'Choose a file in this workspace: an automation runs a script from its own workspace',
      );
      return;
    }
    this.linkScript(file);
  };
  get realmHref() {
    return this.args.model[realmURL]?.href;
  }
  get realmId() {
    return instanceRealmId(this.args.model as Automation);
  }
  <template>
    <div class='automation-edit'>
      <FormSection @title='About'>
        <@fields.cardInfo />
      </FormSection>
      <FormSection
        @title='Script'
        @description='The script is what actually runs each time this automation runs: a JavaScript file in this workspace.'
      >
        {{#if @model.script}}
          <@fields.script />
        {{else}}
          {{! Both ways to get a script, drawn alike: link a file that's
              already here, or create one from a short outline. }}
          <div class='automation-edit__script-pick'>
            <Button
              @tone='neutral'
              @appearance='outlined'
              {{on 'click' this.chooseScript}}
              data-test-automation-link-script
            >Link a file</Button>
            <NewScript
              @realm={{this.realmHref}}
              @context={{@context}}
              @cardTitle={{@model.cardTitle}}
              @onCreated={{this.linkScript}}
            />
          </div>
          {{#if this.scriptIssue}}
            <FieldError
              @issue={{this.scriptIssue}}
              data-test-automation-script-problem
            />
          {{/if}}
        {{/if}}
        <ScriptEditor
          @url={{this.scriptURL}}
          @realm={{this.realmHref}}
          @realmId={{this.realmId}}
          @context={{@context}}
        />
      </FormSection>
      <FormSection
        @title='When the automation runs'
        @description='A trigger says when this automation runs: on a schedule, once at a set time, or when a delivery arrives at a webhook. The automation runs each time any one of the triggers fires.'
      >
        {{#each @fields.triggers as |Trigger index|}}
          <div
            class='automation-edit__item'
            data-test-automation-trigger={{index}}
          >
            <Trigger />
            <Button
              @icon={{TrashIcon}}
              @tone='neutral'
              @appearance='plain'
              @size='s'
              class='automation-edit__remove'
              aria-label={{this.removeTriggerLabel index}}
              {{on 'click' (fn this.removeTrigger index)}}
              data-test-automation-remove-trigger={{index}}
            >Remove this trigger</Button>
          </div>
        {{/each}}
        <div>
          <Button
            @icon={{PlusIcon}}
            @tone='neutral'
            @appearance='outlined'
            {{on 'click' this.addTrigger}}
            data-test-automation-add-trigger
          >Add a trigger</Button>
        </div>
        {{#if this.triggersIssue}}
          <FieldError
            @issue={{this.triggersIssue}}
            data-test-automation-triggers-problem
          />
        {{/if}}
      </FormSection>
      <FormSection
        @title='Limits'
        @description='Boxel allows you to configure limits on what automations may do. Boxel stops any run that tries to exceed these limits. Enter 0 to forbid something outright, such as AI requests. For credits, a daily or a monthly limit is enough.'
      >
        <@fields.caps />
      </FormSection>
      <FormSection
        @title='Batched AI'
        @description='Lets the script send AI requests that can wait as one batch, instead of one at a time.'
      >
        {{#unless this.allowsAI}}
          <p class='automation-edit__note'>This automation may not make AI
            requests. To use batched AI, set AI requests and AI spending under
            Limits above 0.</p>
        {{/unless}}
        <div class='automation-edit__batch-row'>
          <Field
            @label='Pay less, wait longer'
            @hint='About half price, but answers come back later'
            as |id|
          >
            <Switch
              @controlId={{id}}
              @checked={{@model.batchedAI}}
              @onCheckedChange={{this.setBatchedAI}}
              @disabled={{this.batchedAILocked}}
            />
          </Field>
          {{#if @model.batchedAI}}
            <Field
              @label='Deadline, in minutes'
              @hint={{this.batchDeadlineHint}}
              @error={{this.batchDeadlineProblem}}
              as |id|
            >
              <NumberInput
                @controlId={{id}}
                @invalid={{if this.batchDeadlineProblem true false}}
                @value={{@model.batchDeadlineMinutes}}
                @min={{1}}
                @max={{1440}}
                @precision={{0}}
                @placeholder='60'
                @onInput={{this.setBatchDeadline}}
              />
            </Field>
          {{/if}}
        </div>
        <Callout @tone='info' @title='When batched AI pays off'>
          <ul class='automation-edit__list'>
            <li>Batched AI answers cost about half as much, but come back later
              instead of right away. Most arrive within minutes, and nearly all
              within an hour.</li>
            <li>The deadline is how long a run waits for batched answers. An
              answer that isn’t back by then is requested again at full price,
              and the batch is still paid for.</li>
            <li>Set the deadline to an hour or more, so nearly every answer
              makes it. Use batched AI for work nobody is waiting on, such as a
              nightly report.</li>
          </ul>
        </Callout>

      </FormSection>
      <FormSection
        @title='Outside services'
        @description='The only outside calls the script may make. Each one is a call a card’s type declares, such as listing a GitHub repository’s open issues.'
      >
        {{#if @model.operations.length}}
          <div class='automation-edit__operations'>
            {{#each @fields.operations as |Operation index|}}
              <div class='automation-edit__operation'>
                <Operation @format='embedded' />
                <IconButton
                  @label={{this.removeServiceLabel index}}
                  @icon={{TrashIcon}}
                  @tone='neutral'
                  @appearance='plain'
                  @size='s'
                  {{on 'click' (fn this.removeOperation index)}}
                  data-test-automation-remove-service
                />
              </div>
            {{/each}}
          </div>
        {{/if}}
        <AddOutsideService
          @realm={{this.realmHref}}
          @realmId={{this.realmId}}
          @context={{@context}}
          @onAdd={{this.addOperation}}
        />
      </FormSection>
      <FormSection
        @title='Other workspaces'
        @description='Workspaces the runs read, or read and write, besides the automation’s own workspace. Boxel adds a new workspace with Read access. Choose Read or Read and write on the workspace’s row to change the access. Outside the automation’s own workspace, the runs save cards and files only in a workspace with Read and write access. The payer must be a realm administrator of each workspace.'
        data-test-automation-edit-realms
      >
        {{#if @model.realms.length}}
          <div class='automation-edit__rows'>
            {{#each @model.realms as |entry index|}}
              <div
                class='automation-edit__realm'
                data-test-automation-edit-realm={{index}}
              >
                <Token @value={{entry.realm}} @wrap={{true}} />
                <SegmentedControl
                  @label={{this.realmAccessLabel index}}
                  @options={{REALM_ACCESS_OPTIONS}}
                  @value={{realmAccessOf entry.access}}
                  @onValueChange={{fn this.setRealmAccess index}}
                  data-test-automation-edit-realm-access={{index}}
                />
                <IconButton
                  @label={{this.removeRealmLabel index}}
                  @icon={{TrashIcon}}
                  @tone='neutral'
                  @appearance='plain'
                  @size='s'
                  {{on 'click' (fn this.removeRealm index)}}
                  data-test-automation-remove-realm={{index}}
                />
              </div>
            {{/each}}
          </div>
        {{/if}}
        <AddRealm
          @realm={{this.realmId}}
          @chosen={{this.chosenRealms}}
          @context={{@context}}
          @onAdd={{this.addRealm}}
        />
        {{#if this.realmsIssue}}
          <FieldError
            @issue={{this.realmsIssue}}
            data-test-automation-realms-problem
          />
        {{/if}}
      </FormSection>
      <FormSection
        @title='Params'
        @description='Values handed to the script at the start of each run'
      >
        {{#if @model.params.length}}
          <div class='automation-edit__params'>
            <span
              class='automation-edit__param-head'
              aria-hidden='true'
            >Name</span>
            <span
              class='automation-edit__param-head'
              aria-hidden='true'
            >Value</span>
            <span></span>
            {{#each @model.params as |param index|}}
              <div
                class='automation-edit__param'
                data-test-automation-param={{index}}
              >
                <Input
                  @value={{param.name}}
                  aria-label={{this.paramInputLabel index 'Name'}}
                  @onInput={{fn this.setParam index 'name'}}
                />
                <Input
                  @value={{param.value}}
                  aria-label={{this.paramInputLabel index 'Value'}}
                  @onInput={{fn this.setParam index 'value'}}
                />
                <IconButton
                  @label={{this.removeParamLabel index}}
                  @icon={{TrashIcon}}
                  @tone='neutral'
                  @appearance='plain'
                  @size='s'
                  {{on 'click' (fn this.removeParam index)}}
                  data-test-automation-remove-param={{index}}
                />
              </div>
            {{/each}}
          </div>
        {{/if}}
        <div>
          <Button
            @icon={{PlusIcon}}
            @tone='neutral'
            @appearance='outlined'
            {{on 'click' this.addParam}}
            data-test-automation-add-param
          >Add a param</Button>
        </div>
        {{#if this.paramsIssue}}
          <FieldError
            @issue={{this.paramsIssue}}
            data-test-automation-params-problem
          />
        {{/if}}
      </FormSection>
    </div>
    <style scoped>
      /* The switch and its deadline sit side by side, and stack when the
         section is too narrow for both. */
      .automation-edit__batch-row {
        display: flex;
        flex-wrap: wrap;
        align-items: flex-start;
        gap: var(--boxel-sp) var(--boxel-sp-2xl);
      }
      .automation-edit__batch-row > :deep(*) {
        flex: 0 1 20rem;
      }
      /* each trigger is a panel of its own, with its remove button at the
         top right */
      .automation-edit__item {
        position: relative;
        display: grid;
        gap: var(--boxel-sp-sm);
        padding: var(--boxel-sp);
        border-radius: var(--radius);
        background-color: var(--muted);
      }
      .automation-edit__remove {
        justify-self: end;
      }
      .automation-edit__rows {
        display: grid;
        gap: var(--boxel-sp-xs);
      }
      .automation-edit__realm {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        justify-content: space-between;
        gap: var(--boxel-sp-xs);
        min-inline-size: 0;
      }
      .automation-edit__realm > :first-child {
        flex: 1 1 12rem;
        min-inline-size: 0;
      }
      /* One grid for the whole list: Name and Value head it once, and each
         row's inputs and remove button sit centered on one line. */
      .automation-edit__params {
        display: grid;
        grid-template-columns: minmax(0, 1fr) minmax(0, 2fr) auto;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
      .automation-edit__param {
        display: contents;
      }
      .automation-edit__param-head {
        font-size: var(--boxel-font-size-sm);
        font-weight: 600;
      }
      .automation-edit__operations {
        display: grid;
        gap: var(--boxel-sp-xs);
      }
      /* Each service is a full-width row, shaded like a trigger's panel, with
         its remove button at the right edge, in line with the params'. */
      .automation-edit__operation {
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: var(--boxel-sp-xs);
        padding: var(--boxel-sp-xs) var(--boxel-sp-xs) var(--boxel-sp-xs)
          var(--boxel-sp-sm);
        border-radius: var(--radius);
        background-color: var(--muted);
      }
      .automation-edit__operation > :first-child {
        min-width: 0;
      }
      .automation-edit__script-pick {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
      .automation-edit__note {
        margin: 0;
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      .automation-edit__list {
        display: grid;
        gap: var(--boxel-sp-2xs);
        margin: 0;
        padding-inline-start: var(--boxel-sp);
      }
      .automation-edit {
        --pretui-section-gap: var(--boxel-sp);
        display: grid;
        gap: var(--boxel-sp-2xl);
        padding: var(--boxel-sp-xl);
      }
      /* A legend sits outside its fieldset's grid, so the section gap never
         reaches the line under it; give what follows the rule room. */
      .automation-edit :deep(.pretui-formsection-legend) {
        margin-bottom: var(--boxel-sp-sm);
      }
    </style>
  </template>
}

// When a trigger fires, as a short phrase for the at-a-glance views, and
// the zone the phrase's times read in, for a phrase with a time of day, a
// day or a month. The zone's abbreviation is the one the trigger's next run
// goes by, when the server names the next run, and for a one-time run, the
// one its own date goes by.
interface TriggerWords {
  kind: AutomationTrigger['kind'];
  text: string;
  zone?: ZoneLabel;
}
function triggerWords(
  trigger: AutomationTrigger,
  nextRun?: string,
): TriggerWords {
  let { kind, expression, date, time, webhookPath } = trigger;
  let at = nextRun ? new Date(nextRun) : undefined;
  if (kind === 'cron') {
    let reading = describeCron(expression, viewerClock());
    return {
      kind,
      text: reading?.summary ?? 'On a schedule',
      zone: reading?.zoned ? zoneLabel(triggerZone(trigger), at) : undefined,
    };
  }
  if (kind === 'once') {
    let when = [
      time ? `at ${readableTime(time)}` : undefined,
      readableDate(date) ? `on ${readableDate(date)}` : undefined,
    ]
      .filter(Boolean)
      .join(' ');
    return {
      kind,
      text: when ? `Once, ${when}` : 'Once',
      zone: time
        ? zoneLabel(
            triggerZone(trigger),
            at ?? zonedMoment(date, time, triggerZone(trigger)),
          )
        : undefined,
    };
  }
  return {
    kind,
    text: webhookPath
      ? `When a delivery arrives at ${webhookPath}`
      : 'When a delivery arrives',
  };
}
// The words as one line: "Every day at 7:30 AM Denver time", or with the
// zone's abbreviation for a tight space: "Every day at 7:30 AM MST".
function triggerLine(words: TriggerWords, size: 'long' | 'short'): string {
  return words.zone ? `${words.text} ${words.zone[size]}` : words.text;
}

// What the fitted and embedded views show of the automation's milestones:
// the run in progress, otherwise the last run that ended, otherwise the plan
// the script declares. A run's milestones come from the run, never from a
// field on the card.
type GlanceKind = 'running' | 'failed' | 'stopped' | 'complete' | 'planned';

interface MilestoneGlance {
  kind: GlanceKind;
  // One sentence on where the run stands, such as "Failed in Group by label".
  headline: string;
  // "2 of 5"
  count: string;
  done: number;
  total: number;
  // The fill color of the progress bar, in the run's state color.
  hue: string;
  steps: StepItem[];
  // Each step's last task, by the step's index. Only the fitted list shows
  // them: the embedded track's narrow columns have no room for a task.
  lastTasks: (string | undefined)[];
  // The index of the milestone the run is in, failed in or stopped in; the
  // last milestone otherwise.
  focus: number;
}

const STEP_STATES: Record<MilestoneState, StepState> = {
  reached: 'complete',
  running: 'in-progress',
  failed: 'error',
  stopped: 'blocked',
  'not-started': 'upcoming',
};

const GLANCE_HUES: Record<GlanceKind, string> = {
  running: 'var(--info)',
  failed: 'var(--destructive)',
  stopped: 'var(--muted-foreground)',
  complete: 'var(--success)',
  planned: 'var(--muted-foreground)',
};

function milestoneWord(n: number): string {
  return n === 1 ? 'milestone' : 'milestones';
}

// `holdsRun` names what holds a run waiting for batched AI, when the
// automation's state does: the run's next pass waits for that too.
function milestoneGlance(
  rows: MilestoneRow[],
  run: LastRun | undefined,
  holdsRun?: 'paused' | 'waiting-for-key-approval',
): MilestoneGlance | undefined {
  if (rows.length === 0) {
    return undefined;
  }
  let total = rows.length;
  let done = rows.filter((row) => row.state === 'reached').length;
  let focusIndex = rows.findIndex(
    (row) =>
      row.state === 'running' ||
      row.state === 'failed' ||
      row.state === 'stopped',
  );
  let focusRow = focusIndex >= 0 ? rows[focusIndex] : undefined;
  let kind: GlanceKind;
  let headline: string;
  if (!run) {
    kind = 'planned';
    headline = `${tally(total)} ${milestoneWord(total)} planned`;
  } else if (run.state === 'pending') {
    // A run in progress that is pending has waited for batched AI inside
    // the milestone its pass sent the batched AI requests from, and the run
    // continues there once a Boxel worker takes the run's next pass.
    kind = 'running';
    headline =
      focusRow?.state === 'running'
        ? `Resuming in ${focusRow.name}`
        : 'Resuming';
  } else if (run.state === 'running') {
    // A run that has reached no milestone yet has no running row, and
    // neither has a run whose script is over.
    kind = 'running';
    headline = run.commitStarted
      ? 'Saving the script’s changes'
      : focusRow?.state === 'running'
        ? `Running ${focusRow.name}`
        : 'Running, before the first milestone';
  } else if (run.state === 'waiting' && holdsRun) {
    kind = 'stopped';
    let where =
      focusRow?.state === 'running' ? `Held in ${focusRow.name}` : 'Held';
    headline =
      holdsRun === 'paused'
        ? `${where} while the automation is paused`
        : `${where} while the automation waits for key approval`;
  } else if (run.state === 'waiting') {
    // A run waits for batched AI inside the milestone its pass sent the
    // batched AI requests from, so the run is still in progress.
    kind = 'running';
    headline =
      focusRow?.state === 'running'
        ? `Waiting for batched AI in ${focusRow.name}`
        : 'Waiting for batched AI';
  } else if (run.state === 'error') {
    kind = 'failed';
    headline = run.commitStarted
      ? 'Failed while saving the script’s changes'
      : focusRow?.state === 'failed'
        ? `Failed in ${focusRow.name}`
        : 'Failed before the first milestone';
  } else if (run.state === 'canceled') {
    kind = 'stopped';
    headline =
      focusRow?.state === 'stopped'
        ? `Stopped in ${focusRow.name}`
        : 'Stopped before the first milestone';
  } else if (done === total) {
    kind = 'complete';
    headline =
      total === 1
        ? 'The 1 milestone done'
        : `All ${tally(total)} milestones done`;
  } else {
    // A complete run that left milestones of its plan unreached.
    kind = 'complete';
    headline = `Completed without ${tally(total - done)} planned ${milestoneWord(total - done)}`;
  }
  return {
    kind,
    headline,
    count: `${tally(done)} of ${tally(total)}`,
    done,
    total,
    hue: GLANCE_HUES[kind],
    // StepList has no state for a stopped step; it reads as blocked, so
    // the detail says where Boxel stopped the run.
    steps: rows.map((row) => ({
      label: row.name,
      state: STEP_STATES[row.state],
      detail:
        row.state === 'stopped'
          ? ['Stopped here', row.detail].filter(Boolean).join(' · ')
          : row.detail,
    })),
    lastTasks: rows.map((row) => row.tasks.at(-1)),
    // The milestone a run is in, failed in or stopped in. Otherwise the
    // first milestone the run didn't reach, or the last one when the run
    // reached them all, and the first one before any run.
    focus:
      focusIndex >= 0
        ? focusIndex
        : kind === 'planned'
          ? 0
          : Math.min(done, total - 1),
  };
}

interface StepWindow {
  steps: StepItem[];
  // "2 earlier milestones" and "3 more milestones", for the milestones the
  // window leaves out before and after it.
  earlier: string | undefined;
  later: string | undefined;
}

// At most `size` milestones around the one the run is in, so a short list
// still shows where the run stands.
function stepWindow(glance: MilestoneGlance, size: number): StepWindow {
  let { steps, focus } = glance;
  if (steps.length <= size) {
    return { steps, earlier: undefined, later: undefined };
  }
  // The milestone in focus, with the one after it when there is room: the
  // run's milestone and the next one, a complete run's last two, or the
  // first two before any run.
  let start = Math.min(
    Math.max(focus - Math.max(size - 2, 0), 0),
    steps.length - size,
  );
  let before = start;
  let after = steps.length - start - size;
  return {
    steps: steps.slice(start, start + size),
    earlier:
      before > 0
        ? `${tally(before)} earlier ${milestoneWord(before)}`
        : undefined,
    later:
      after > 0 ? `${tally(after)} more ${milestoneWord(after)}` : undefined,
  };
}

// What the fitted and embedded views show at a glance: the automation's
// state, when it runs, how its last run ended and where its milestones stand.
// A viewer who isn't a direct writer sees the card's own fields and the
// milestones the script declares. A prerender reads neither the status nor
// the script, so it shows the card's own fields alone.
class AtAGlance extends Component<typeof Automation> {
  private server = automationStatus(this, () => ({
    id: this.args.model.id,
    realm: this.args.model[realmURL]?.href,
    realmId: instanceRealmId(this.args.model as Automation),
    tools: toolsOf(this.args.context),
  }));
  // Read, for the plan the script declares, only once the status has
  // answered with no run that reports milestones.
  private script = scriptText(this, () => ({
    url: this.args.model.script?.id,
    realm: this.args.model[realmURL]?.href,
    realmId: instanceRealmId(this.args.model as Automation),
    tools: toolsOf(this.args.context),
  }));
  get status() {
    return this.server.current.visible ? this.server.current.status : undefined;
  }
  get directWriter() {
    return this.server.current.visible;
  }
  @consume(AutomationsConsoleContextName) declare inConsole:
    | boolean
    | undefined;
  // Whether ShowInConsole renders for this viewer, for a view that lays out
  // a place for the action only when the action shows.
  get showsConsoleAction() {
    return showsConsoleAction(
      this.args.model,
      this.args.context,
      this.directWriter,
      this.inConsole,
    );
  }
  // Whether the automation has a notice for the viewer: the card marks its
  // icon, so a list of automations shows which ones need the viewer.
  // Why Boxel paused the automation, in a few words, while the automation is
  // paused: the console's row says why in place of a next run.
  get pausedReason(): string | undefined {
    let status = this.status;
    return status?.switchedOn && status.state === 'paused'
      ? automationPausedReason(status.pauseReason)
      : undefined;
  }
  get needsAttention() {
    let status = this.status;
    return Boolean(status?.switchedOn && status.notice?.forViewer);
  }
  get look() {
    return stateLook(this.status);
  }
  get triggers() {
    return this.args.model.triggers ?? [];
  }
  // Each trigger in words, its times in the trigger's own zone.
  @cached
  get triggerWords(): TriggerWords[] {
    let status = this.status;
    let served = status?.switchedOn ? status.triggers : [];
    return this.triggers.map((trigger) =>
      triggerWords(
        trigger,
        served.find((t) => t.label === trigger.label)?.nextRun,
      ),
    );
  }
  get when(): TriggerWords {
    return this.triggerWords[0] ?? { kind: undefined, text: 'No triggers yet' };
  }
  // The fitted and embedded views show a run's time on the viewer's own
  // clock, so a list of automations whose triggers name different zones
  // reads on one clock. The zone the time belongs to follows in brackets
  // when that zone's clock reads the time apart.
  get viewerZone() {
    return localTimeZone();
  }
  // The zone of the trigger that fires the next run, read beside the
  // viewer's time.
  get nextRunAside() {
    return zoneReading(this.nextRun, nextRunZone(this.triggers, this.status));
  }
  // The automation's own zone, read beside the viewer's time, since no one
  // trigger sets a batch deadline.
  get batchDeadlineAside() {
    return zoneReading(this.batchDeadline, automationZone(this.triggers));
  }
  get firstKind() {
    return this.triggers[0]?.kind;
  }
  get moreTriggers() {
    let more = this.triggers.length - 1;
    return more > 0
      ? `Plus ${tally(more)} more ${more === 1 ? 'trigger' : 'triggers'}`
      : undefined;
  }
  get hasScript() {
    return Boolean(this.args.model.script);
  }
  get showsBatchedAI() {
    return (
      Boolean(this.args.model.batchedAI) && allowsAIRequests(this.args.model)
    );
  }
  get hasWarnings() {
    return !this.hasScript || this.showsBatchedAI;
  }
  get hasRunFacts() {
    return Boolean(this.batchDeadline || this.nextRun || this.lastRun);
  }
  // The earliest deadline among the automation's open batches of AI
  // requests, while Boxel runs the automation (active, or done with the run
  // of its last slot still going) and no run is running: the automation
  // waits on batched AI until then. The run in progress may be the run
  // waiting for batched AI. A run whose next pass is queued no longer waits
  // on its batch, so the headline's "Resuming in …" says it
  // all and there's no deadline.
  // Only when no next run comes first. Past the deadline, the automation
  // waits for the run to go on (`batchDue` is false).
  get batchDeadline() {
    let status = this.status;
    if (
      !status?.switchedOn ||
      (status.state !== 'active' && status.state !== 'done') ||
      (status.currentRun && status.currentRun.state !== 'waiting')
    ) {
      return undefined;
    }
    let [first] = status.openBatches ?? [];
    if (!first) {
      return undefined;
    }
    if (
      status.nextRun &&
      Date.parse(status.nextRun) < Date.parse(first.deadline)
    ) {
      return undefined;
    }
    return first.deadline;
  }
  get batchDue() {
    let deadline = this.batchDeadline;
    return deadline ? Date.parse(deadline) > nowDate().getTime() : false;
  }
  // The next run, only while Boxel runs the automation.
  get nextRun() {
    let status = this.status;
    return status?.switchedOn && status.state === 'active'
      ? (status.nextRun ?? undefined)
      : undefined;
  }
  get lastRun() {
    let status = this.status;
    if (!status?.switchedOn || !status.lastFinishedAt) {
      return undefined;
    }
    let result = lastRunText(status);
    return result
      ? {
          label: `Last run ${result.toLowerCase()}`,
          at: status.lastFinishedAt,
          result: status.lastResult,
        }
      : undefined;
  }
  get shownRun() {
    let run = this.status?.currentRun ?? this.status?.lastRun;
    return run && (run.milestones.length > 0 || run.plan.length > 0)
      ? run
      : undefined;
  }
  // Counts the time of the milestone the run in progress is in.
  protected clock = liveClock(this, () =>
    inOpenMilestone(this.status?.currentRun),
  );
  // What holds the run in progress while the run waits for batched AI: a
  // pause or a wait for key approval holds the run's next pass too.
  get holdsRun() {
    let status = this.status;
    return status?.switchedOn &&
      status.currentRun?.state === 'waiting' &&
      (status.state === 'paused' || status.state === 'waiting-for-key-approval')
      ? status.state
      : undefined;
  }
  @cached
  get milestones(): MilestoneGlance | undefined {
    if (!this.server.current.known) {
      return undefined;
    }
    let run = this.shownRun;
    if (run) {
      return milestoneGlance(
        runMilestoneRows(
          run,
          undefined,
          this.clock.since(this.server.current.readAt),
        ),
        run,
        this.holdsRun,
      );
    }
    let text = this.script.current.text;
    let plan = text ? declaredMilestones(text) : undefined;
    return plan
      ? milestoneGlance(declaredMilestoneRows(plan), undefined)
      : undefined;
  }
  get milestoneValueText() {
    let m = this.milestones;
    return m ? `${m.headline}. ${m.count} ${milestoneWord(m.total)} done.` : '';
  }
  get stepped() {
    return (this.milestones?.total ?? 0) <= 12;
  }
  // Each trigger in words, for a view with room for more than the first.
  get triggerSummary() {
    let lines = this.triggerWords.slice(0, 3);
    let more = this.triggers.length - lines.length;
    return {
      lines,
      more:
        more > 0
          ? `Plus ${tally(more)} more ${more === 1 ? 'trigger' : 'triggers'}`
          : undefined,
    };
  }
  // What one run may spend: its time limit, and its AI credits when the
  // limits allow AI requests.
  get runLimit() {
    let caps = this.args.model.caps;
    if (typeof caps?.seconds !== 'number') {
      return undefined;
    }
    let time = `Up to ${duration(caps.seconds)}`;
    return allowsAIRequests(this.args.model)
      ? `${time} and ${count(caps.aiCredits)} AI credits`
      : time;
  }
  // The outside services a run may call: each operation in words, with the
  // card type that declares it.
  get serviceNames(): string[] {
    return (this.args.model.operations ?? [])
      .filter((op) => op.operation && op.targetType?.name)
      .map((op) => `${operationTitle(op.operation)} (${op.targetType!.name})`);
  }
  get readRealms() {
    return this.realmsLine('read');
  }
  get writeRealms() {
    return this.realmsLine('write');
  }
  // The other workspaces with the access, in a line, or undefined when the
  // card names none.
  private realmsLine(access: RealmAccess) {
    let realms = (this.args.model.realms ?? [])
      .filter((entry) => realmAccessOf(entry.access) === access)
      .map((entry) => entry.realm?.trim())
      .filter(Boolean) as string[];
    if (realms.length === 0) {
      return undefined;
    }
    // A workspace's name is the end of its URL, which a cut-off line would
    // hide, so the line names the workspace by its last segment.
    return realms.length === 1
      ? (realms[0].replace(/\/$/, '').split('/').pop() ?? realms[0])
      : `${tally(realms.length)} other workspaces`;
  }
  get services() {
    let names = this.serviceNames;
    if (names.length === 0) {
      return 'None';
    }
    let shown = names.slice(0, 3).join(', ');
    let more = names.length - 3;
    return more > 0 ? `${shown}, plus ${tally(more)} more` : shown;
  }

  // Why Boxel holds the automation's runs, or why the last one failed, for a
  // direct writer: a pause, waiting for credits or for key approval, or a
  // failure streak.
  get statusNote() {
    let status = this.status;
    if (!status?.switchedOn) {
      return undefined;
    }
    if (
      status.state === 'paused' ||
      status.state === 'waiting-for-credits' ||
      status.state === 'waiting-for-key-approval'
    ) {
      return stateSentence(status);
    }
    let error = status.lastFailure?.message || status.lastFailure?.reason;
    return status.failuresInARow && error ? `Last error: ${error}` : undefined;
  }
  // Each per-run limit the automation's last run came near or reached: what
  // that run used against the limit that run was held to, near from 80% of
  // the limit, reached at 100%. Most severe first. The status reports the
  // limits the run was held to (`lastRunLimits`), so a limit edited after the
  // run changes later runs and not how this one reads; for a server that
  // doesn't report them, or a run that has none, the run is judged by the
  // limits the card sets. The run's Limits tab under Runs measures the run
  // against the same limits (`limitRows`), so the two agree. Only the last
  // run counts, so a run that stays
  // within its limits clears what an earlier run came near or reached. The
  // last run is the status's `lastRun`: the latest run that started and
  // ended, leaving out a run in progress, a run Boxel didn't start and a
  // Preview. This month's and today's spend add up every run, so neither is
  // in this list; the spending line and its bar show this month's.
  get limitsNear(): LimitNear[] {
    let usage = this.status?.lastRunUsage;
    if (!usage) {
      return [];
    }
    let caps = this.status?.lastRunLimits ?? this.args.model.caps;
    let near: LimitNear[] = [];
    let consider = (
      name: string,
      short: string,
      used: number | null | undefined,
      cap: number | null | undefined,
      show: (n: number) => string = tally,
    ) => {
      if (typeof used !== 'number' || typeof cap !== 'number' || cap <= 0) {
        return;
      }
      let share = used / cap;
      if (share < LIMIT_NEAR_SHARE) {
        return;
      }
      near.push({
        name,
        short,
        reached: share >= 1,
        share,
        text: `${name}: ${show(used)} of ${show(cap)} last run`,
      });
    };
    consider('Outside calls', 'Calls', usage.callApiCalls, caps?.callApiCalls);
    consider(
      'Response size',
      'Response size',
      usage.responseBytes,
      caps?.responseBytes,
      bytes,
    );
    consider(
      'AI requests',
      'AI requests',
      usage.resolveCalls,
      caps?.resolveCalls,
    );
    consider(
      'AI credits',
      'AI credits',
      usage.aiCredits,
      caps?.aiCredits,
      spentCredits,
    );
    consider('Saves', 'Saves', usage.writes, caps?.writes);
    consider('Run time', 'Run time', usage.seconds, caps?.seconds, duration);
    return near.sort(
      (a, b) => Number(b.reached) - Number(a.reached) || b.share - a.share,
    );
  }
  // The last run's limits as one short chip naming the most pressing one:
  // "AI requests at limit", "Saves near limit", with "+2" for the others,
  // and every limit in words for the chip's tooltip.
  get limitLook():
    | { label: string; tone: 'warning' | 'danger'; detail: string }
    | undefined {
    let near = this.limitsNear;
    let [first, ...rest] = near;
    if (!first) {
      return undefined;
    }
    let label = `${first.short} ${first.reached ? 'at' : 'near'} limit${
      rest.length ? ` +${tally(rest.length)}` : ''
    }`;
    return {
      label,
      tone: first.reached ? 'danger' : 'warning',
      detail: near.map((limit) => limit.text).join('. '),
    };
  }
  // The monthly spend bar's color: red at the monthly cap, amber from 80% of
  // the cap.
  get spendHue() {
    let spend = this.spendShare;
    if (!spend) {
      return undefined;
    }
    let share = spend.spent / spend.max;
    return share >= 1
      ? 'var(--destructive)'
      : share >= LIMIT_NEAR_SHARE
        ? 'var(--warning)'
        : undefined;
  }
  // This month's spend against the monthly cap, as a share for a bar.
  get spendShare() {
    let status = this.status;
    if (
      !status?.switchedOn ||
      typeof status.spentThisMonth !== 'number' ||
      typeof status.monthlyCredits !== 'number' ||
      status.monthlyCredits <= 0
    ) {
      return undefined;
    }
    return {
      spent: status.spentThisMonth,
      value: Math.min(status.spentThisMonth, status.monthlyCredits),
      max: status.monthlyCredits,
    };
  }
  // Who pays, for a direct writer's view: "Nobody yet" until someone turns
  // the automation on.
  get payer() {
    let status = this.status;
    return status ? payerText(status) : undefined;
  }
  // The spending line's label and value: this month's spend against the
  // monthly cap once the automation is on, or the monthly cap the card sets
  // until then.
  get spendLabel() {
    return this.status?.switchedOn ? 'This month' : 'Monthly limit';
  }
  get spending() {
    let status = this.status;
    if (!status) {
      return undefined;
    }
    if (!status.switchedOn) {
      let cap = this.args.model.caps?.monthlyCredits;
      return typeof cap === 'number'
        ? `Up to ${tally(cap)} credits a month`
        : 'No monthly limit';
    }
    if (typeof status.spentThisMonth !== 'number') {
      return undefined;
    }
    let spent = spentCredits(status.spentThisMonth);
    return typeof status.monthlyCredits === 'number'
      ? `${spent} of ${tally(status.monthlyCredits)} credits`
      : `${spent} ${status.spentThisMonth === 1 ? 'credit' : 'credits'}, with no monthly limit`;
  }
}

// Sixteen sizes, one layout: each step up in height adds the next most useful
// fact. A single line holds the title and, in a strip, the state. Then the
// first trigger, or where a running or failed run stands. Then the milestones
// as a bar. A tile adds the last run and the warnings; a card, or a tile from
// 240px tall, also the other triggers and the next run; a tile from 240px
// wide and 270px tall lists the milestones in place of the bar. A wide card,
// from 560px wide and 165px tall (the Extra Wide Card fitted size), also shows
// who pays and this month's spend against the monthly cap, in a column of its
// own. The root is the size container, so every rule queries its content box;
// the padding sits on the body inside it.
class Fitted extends AtAGlance {
  get focusLine() {
    let m = this.milestones;
    return m && (m.kind === 'running' || m.kind === 'failed')
      ? m.headline
      : triggerLine(this.when, 'short');
  }
  // The milestones as the fitted lists show them: each step's detail ends
  // with the milestone's last task, joined by index here once, so the lists
  // window over these steps rather than finding each one again.
  @cached
  get fittedMilestones(): MilestoneGlance | undefined {
    let milestones = this.milestones;
    if (!milestones) {
      return undefined;
    }
    let { lastTasks } = milestones;
    return {
      ...milestones,
      steps: milestones.steps.map((step, index) => {
        let detail = [step.detail, lastTasks[index]]
          .filter(Boolean)
          .join(' · ');
        return {
          label: step.label,
          state: step.state,
          ...(detail ? { detail } : {}),
        };
      }),
    };
  }
  // The fitted lists name each milestone, with its time, last task or where
  // Boxel stopped the run beside it.
  private list(size: number) {
    if (!this.fittedMilestones) {
      return { steps: [], earlier: undefined, later: undefined };
    }
    return stepWindow(this.fittedMilestones, size);
  }
  // The space the card leaves the list under the bar (`fitToSpace`), in
  // pixels: the list names as many milestones as fit there around the one
  // in focus, so the run's milestone is always named and its neighbours join
  // as the card grows. With room for two lines a milestone, each also shows
  // its time and last task.
  @tracked private spaceForList = 0;
  @tracked private rowHeight = 24;
  // The stretch of rail that marks milestones before or after the list
  // takes a little height too.
  private static moreHeight = 6;
  get fitDetails() {
    let total = this.milestones?.total ?? 0;
    return total > 0 && total * this.rowHeight * 2 <= this.spaceForList;
  }
  get fitList() {
    let none = { steps: [], earlier: undefined, later: undefined };
    let milestones = this.fittedMilestones;
    let total = milestones?.total ?? 0;
    let space = this.spaceForList;
    if (!milestones || total === 0) {
      return none;
    }
    let row = this.fitDetails ? this.rowHeight * 2 : this.rowHeight;
    if (total * row <= space) {
      return this.list(total);
    }
    // A shorter list says what it leaves out, with a line before or after
    // it, so the list keeps as many milestones as fit beside those lines.
    let more = Fitted.moreHeight;
    for (
      let size = Math.min(total - 1, Math.floor(space / row));
      size >= 1;
      size--
    ) {
      let window = stepWindow(milestones, size);
      let before = milestones.steps.indexOf(window.steps[0]);
      let after = total - before - window.steps.length;
      let needed =
        size * row + (before > 0 ? more : 0) + (after > 0 ? more : 0);
      if (needed <= space) {
        return {
          steps: window.steps,
          earlier:
            before > 0
              ? `${tally(before)} earlier ${milestoneWord(before)}`
              : undefined,
          later:
            after > 0
              ? `${tally(after)} more ${milestoneWord(after)}`
              : undefined,
        };
      }
    }
    return none;
  }
  // Measures the space the milestone list has, and the height of one of its
  // rows, whenever the card or anything shown after the list changes size,
  // and whenever something after the list appears.
  private fitToSpace = modifier((element: HTMLElement) => {
    let root = element.closest('[data-fit-root]') as HTMLElement | null;
    let body = element.closest('[data-fit-body]') as HTMLElement | null;
    let block = element.closest('[data-fit-milestones]') as HTMLElement | null;
    if (
      !root ||
      !body ||
      !block ||
      typeof ResizeObserver === 'undefined' ||
      typeof MutationObserver === 'undefined'
    ) {
      return;
    }
    let measure = () => {
      let rootBox = root!.getBoundingClientRect();
      let top = element.getBoundingClientRect().top;
      // Whatever shows after the milestones takes its space first.
      let after = 0;
      for (
        let next = block!.nextElementSibling as HTMLElement | null;
        next;
        next = next.nextElementSibling as HTMLElement | null
      ) {
        if (next.offsetParent !== null && next.offsetHeight > 0) {
          after += next.offsetHeight + 6;
        }
      }
      let padding = parseFloat(getComputedStyle(body!).paddingBottom);
      let lineHeight = parseFloat(getComputedStyle(element).lineHeight) || 18;
      // The list may run part way into the card's bottom padding: the
      // stretch of rail that marks later milestones is small enough to sit
      // there.
      let available = Math.max(
        0,
        Math.floor(rootBox.bottom - top - after - padding / 2),
      );
      if (available !== this.spaceForList) {
        this.spaceForList = available;
      }
      // A row's height without its detail line. A row with one is two
      // lines tall, so it counts half when every row has one.
      let rows = [...element.querySelectorAll('li')] as HTMLElement[];
      let plain = rows.find(
        (row) => !row.querySelector('[data-milestone-detail]'),
      );
      let rowHeight = plain
        ? Math.ceil(plain.getBoundingClientRect().height)
        : rows[0]
          ? Math.ceil(rows[0].getBoundingClientRect().height / 2)
          : lineHeight + 6;
      if (rowHeight !== this.rowHeight) {
        this.rowHeight = rowHeight;
      }
    };
    let resized = new ResizeObserver(() => measure());
    // The card's own size, and each element after the list: one that goes
    // from hidden to shown, or wraps onto another line, takes space from
    // the list.
    let watchAfterList = () => {
      for (
        let next = block!.nextElementSibling;
        next;
        next = next.nextElementSibling
      ) {
        resized.observe(next);
      }
    };
    resized.observe(root);
    watchAfterList();
    // An element rendered after the list later, such as a limit chip once
    // the status arrives, is watched too.
    let added = new MutationObserver(() => {
      watchAfterList();
      measure();
    });
    added.observe(body, { childList: true });
    // After the render that installed the modifier, so the measurement
    // never updates state that render read.
    let frame = requestAnimationFrame(measure);
    return () => {
      cancelAnimationFrame(frame);
      resized.disconnect();
      added.disconnect();
    };
  });
  <template>
    <div
      class='af'
      data-fit-root
      {{this.clock.watch}}
      data-test-automation-fitted
    >
      <div class='af__body' data-fit-body>
        <div class='af__head'>
          <Indicator
            @tone='attention'
            @invisible={{not this.needsAttention}}
            @label='Needs attention'
            data-test-automation-fitted-notice={{if this.needsAttention 'true'}}
          >
            <span class='af__icon' aria-hidden='true'>
              <CalendarClockIcon width='16' height='16' />
            </span>
          </Indicator>
          <div class='af__heading'>
            <p class='af__eyebrow'>Automation</p>
            <h3 class='af__title'>{{@model.cardTitle}}</h3>
          </div>
          {{#if this.look}}
            <Chip
              class='af__state'
              @label={{this.look.label}}
              @tone={{this.look.tone}}
              data-test-automation-fitted-state={{this.look.label}}
            />
          {{/if}}
          <ShowInConsole
            class='af__console'
            @model={{@model}}
            @context={{@context}}
            @directWriter={{this.directWriter}}
            @iconOnly={{true}}
          />
        </div>

        {{#if this.payer}}
          <div class='af__money' data-test-automation-fitted-money>
            <dl class='af__pairs'>
              <div class='af__money-pair'>
                <dt>Payer</dt>
                <dd data-test-automation-fitted-payer>{{this.payer}}</dd>
              </div>
              {{#if this.spending}}
                <div class='af__money-pair'>
                  <dt>{{this.spendLabel}}</dt>
                  <dd
                    data-test-automation-fitted-spending
                  >{{this.spending}}</dd>
                </div>
              {{/if}}
            </dl>
            {{#if this.spendShare}}
              <ProgressBar
                class='af__spend-bar'
                @value={{this.spendShare.value}}
                @max={{this.spendShare.max}}
                @hue={{this.spendHue}}
                @valueText={{this.spending}}
                aria-label='This month’s spending'
              />
            {{/if}}
            <dl class='af__pairs af__pairs--extra'>
              {{#if this.runLimit}}
                <div class='af__money-pair'>
                  <dt>Each run</dt>
                  <dd
                    data-test-automation-fitted-run-limit
                  >{{this.runLimit}}</dd>
                </div>
              {{/if}}
              <div class='af__money-pair'>
                <dt>Outside services</dt>
                <dd data-test-automation-fitted-services>{{this.services}}</dd>
              </div>
              {{#if this.readRealms}}
                <div class='af__money-pair'>
                  <dt>Also reads</dt>
                  <dd
                    data-test-automation-fitted-read-realms
                  >{{this.readRealms}}</dd>
                </div>
              {{/if}}
              {{#if this.writeRealms}}
                <div class='af__money-pair'>
                  <dt>Also writes</dt>
                  <dd
                    data-test-automation-fitted-write-realms
                  >{{this.writeRealms}}</dd>
                </div>
              {{/if}}
            </dl>
            {{#if this.statusNote}}
              <p
                class='af__note'
                data-test-automation-fitted-note
              >{{this.statusNote}}</p>
            {{/if}}
            {{#if this.limitsNear.length}}
              <ul class='af__limits' data-test-automation-fitted-limits>
                {{#each this.limitsNear as |limit|}}
                  <li
                    class='af__limit'
                    data-reached={{if limit.reached 'true' 'false'}}
                    data-test-automation-fitted-limit-item={{limit.name}}
                  >
                    <span class='af__limit-icon' aria-hidden='true'>
                      {{#if limit.reached}}
                        <OctagonAlertIcon width='12' height='12' />
                      {{else}}
                        <AlertTriangleIcon width='12' height='12' />
                      {{/if}}
                    </span>
                    <span class='af__limit-text'>{{limit.text}}</span>
                  </li>
                {{/each}}
              </ul>
            {{/if}}
          </div>
        {{/if}}

        <p
          class='af__focus'
          title={{this.focusLine}}
          data-test-automation-fitted-focus
        >
          {{this.focusLine}}
        </p>

        <p class='af__when' data-test-automation-fitted-when>
          {{#if (eq this.firstKind 'cron')}}
            <RepeatIcon width='13' height='13' aria-hidden='true' />
          {{else if (eq this.firstKind 'once')}}
            <CalendarCheckIcon width='13' height='13' aria-hidden='true' />
          {{else if this.firstKind}}
            <ZapIcon width='13' height='13' aria-hidden='true' />
          {{/if}}
          <span>{{this.when.text}}{{#if this.when.zone}}
              <span
                class='af__zone-long'
                data-test-automation-zone='long'
              >{{this.when.zone.long}}</span><span
                class='af__zone-short'
                data-test-automation-zone='short'
              >{{this.when.zone.short}}</span>{{/if}}</span>
        </p>
        {{#if this.moreTriggers}}
          <p class='af__more' data-test-automation-fitted-more>
            {{this.moreTriggers}}
          </p>
        {{/if}}
        <ul class='af__triggers' data-test-automation-fitted-triggers>
          {{#each this.triggerSummary.lines as |line|}}
            <li class='af__trigger'>
              {{#if (eq line.kind 'cron')}}
                <RepeatIcon width='13' height='13' aria-hidden='true' />
              {{else if (eq line.kind 'once')}}
                <CalendarCheckIcon width='13' height='13' aria-hidden='true' />
              {{else if line.kind}}
                <ZapIcon width='13' height='13' aria-hidden='true' />
              {{/if}}
              <span>{{line.text}}{{#if line.zone}}
                  <span
                    class='af__zone-long'
                    data-test-automation-zone='long'
                  >{{line.zone.long}}</span><span
                    class='af__zone-short'
                    data-test-automation-zone='short'
                  >{{line.zone.short}}</span>{{/if}}</span>
            </li>
          {{/each}}
          {{#if this.triggerSummary.more}}
            <li class='af__trigger af__trigger--more'>
              {{this.triggerSummary.more}}
            </li>
          {{/if}}
        </ul>

        {{#if this.pausedReason}}
          <p
            class='af__fact af__fact--next af__fact--paused'
            data-test-automation-fitted-paused
          >
            {{this.pausedReason}}
          </p>
        {{/if}}
        {{#if this.batchDeadline}}
          <p
            class='af__fact af__fact--next'
            data-test-automation-fitted-waiting-batch
          >
            {{#if this.batchDue}}
              Waiting for batched AI, due
              <FormatDate
                @date={{this.batchDeadline}}
                @month='short'
                @day='numeric'
                @hour='numeric'
                @minute='2-digit'
                @locale='en-US'
                @hour12={{(viewerHour12)}}
                @timeZone={{this.viewerZone}}
              />
              your time{{#if this.batchDeadlineAside}}
                <span class='af__aside'>({{this.batchDeadlineAside}})</span>
              {{/if}}
            {{else}}
              Waiting for the run to go on after batched AI
            {{/if}}
          </p>
        {{else if this.nextRun}}
          <p class='af__fact af__fact--next' data-test-automation-fitted-next>
            Next run
            <FormatDate
              @date={{this.nextRun}}
              @month='short'
              @day='numeric'
              @hour='numeric'
              @minute='2-digit'
              @locale='en-US'
              @hour12={{(viewerHour12)}}
              @timeZone={{this.viewerZone}}
            />
            your time{{#if this.nextRunAside}}
              <span
                class='af__aside'
                data-test-automation-fitted-next-zone
              >({{this.nextRunAside}})</span>
            {{/if}}
          </p>
        {{/if}}
        {{#if this.serviceNames.length}}
          <p
            class='af__fact af__fact--services'
            data-test-automation-fitted-services-line
          >
            <PlugIcon width='13' height='13' aria-hidden='true' />
            <span>Calls {{this.services}}</span>
          </p>
        {{/if}}
        {{#if this.payer}}
          <p
            class='af__fact af__fact--payer'
            data-test-automation-fitted-paid-by
          >
            Paid by
            {{lowerFirst this.payer}}
          </p>
        {{/if}}
        {{#if this.lastRun}}
          <p
            class='af__fact af__fact--last'
            data-result={{this.lastRun.result}}
            data-test-automation-fitted-last={{this.lastRun.result}}
          >
            {{this.lastRun.label}}
            <RelativeTime @date={{this.lastRun.at}} />
          </p>
        {{/if}}

        {{#if this.milestones}}
          <div
            class='af__milestones'
            data-fit-milestones
            data-kind={{this.milestones.kind}}
            data-test-automation-fitted-milestones={{this.milestones.kind}}
          >
            <p class='af__headline'>
              <span
                class='af__headline-text'
              >{{this.milestones.headline}}</span>
              <span class='af__count'>{{this.milestones.count}}</span>
            </p>
            <ProgressBar
              class='af__bar'
              @value={{this.milestones.done}}
              @max={{this.milestones.total}}
              @steps={{this.stepped}}
              @hue={{this.milestones.hue}}
              @valueText={{this.milestoneValueText}}
              aria-label='Milestones'
            />
            <div class='af__fit' {{this.fitToSpace}}>
              {{#if this.fitList.steps.length}}
                <FittedMilestones
                  @steps={{this.fitList.steps}}
                  @details={{this.fitDetails}}
                  @earlier={{this.fitList.earlier}}
                  @later={{this.fitList.later}}
                />
              {{/if}}
            </div>
          </div>
        {{/if}}

        {{#unless this.hasScript}}
          <p class='af__hint' data-test-automation-fitted-hint>
            Add a script in the edit view to run this automation.
          </p>
        {{/unless}}

        {{#if @model.cardDescription}}
          <p class='af__summary'>{{@model.cardDescription}}</p>
        {{/if}}

        {{#if (or this.hasWarnings (bool this.look) (bool this.limitLook))}}
          <div class='af__chips'>
            {{#if this.limitLook}}
              <Chip
                @label={{this.limitLook.label}}
                @tone={{this.limitLook.tone}}
                title={{this.limitLook.detail}}
                data-test-automation-fitted-limit={{this.limitLook.tone}}
              />
            {{/if}}
            {{#if this.look}}
              <Chip
                class='af__state-foot'
                @label={{this.look.label}}
                @tone={{this.look.tone}}
              />
            {{/if}}
            {{#unless this.hasScript}}
              <Chip
                @label='No script yet'
                @tone='warning'
                data-test-automation-fitted-no-script
              />
            {{/unless}}
            {{#if this.showsBatchedAI}}
              <Chip
                @label='Batched AI'
                @tone='info'
                data-test-automation-fitted-batched-ai
              />
            {{/if}}
          </div>
        {{/if}}
      </div>
    </div>
    <style scoped>
      .af {
        container-type: size;
        inline-size: 100%;
        block-size: 100%;
        overflow: hidden;
      }
      .af__body {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-5xs);
        box-sizing: border-box;
        block-size: 100%;
        padding: var(--boxel-sp-xs);
        overflow: hidden;
        color: var(--foreground);
        font-size: var(--boxel-font-size-xs);
        line-height: var(--boxel-line-height-xs);
      }
      /* A line that doesn't fit is cut at the bottom of the card rather than
         squeezed into the lines above it. */
      .af__body > * {
        flex-shrink: 0;
      }
      /* A time names its zone by abbreviation ("MST") where space is tight,
         and by city ("Denver time") where a line has room. A run's time on
         the viewer's clock adds the trigger zone's reading where a line has
         room, when that zone's clock reads the time apart. */
      .af__zone-long,
      .af__aside {
        display: none;
      }
      @container (min-width: 390px) {
        .af__zone-long,
        .af__aside {
          display: inline;
        }
        .af__zone-short {
          display: none;
        }
      }
      .af__aside {
        color: var(--muted-foreground);
      }
      .af__head {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-xs);
        min-inline-size: 0;
        flex-shrink: 0;
      }
      .af__icon {
        display: grid;
        place-items: center;
        flex-shrink: 0;
        inline-size: 1.5rem;
        block-size: 1.5rem;
        border-radius: var(--radius);
        background-color: var(--primary);
        color: var(--primary-foreground);
      }
      .af__heading {
        flex: 1;
        min-inline-size: 0;
      }
      .af__eyebrow {
        display: none;
        color: var(--muted-foreground);
        font-family: var(--boxel-eyebrow-font-family);
        font-size: var(--boxel-eyebrow-font-size);
        font-weight: var(--boxel-eyebrow-font-weight);
        line-height: var(--boxel-eyebrow-line-height);
        letter-spacing: var(--boxel-eyebrow-letter-spacing);
        text-transform: uppercase;
      }
      .af__title {
        overflow: hidden;
        font-size: var(--boxel-font-size-sm);
        font-weight: 600;
        line-height: var(--boxel-line-height-sm);
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .af__state {
        display: none;
        flex-shrink: 0;
      }
      .af__console {
        display: none;
        flex-shrink: 0;
      }
      .af__focus,
      .af__when,
      .af__more,
      .af__fact,
      .af__milestones,
      .af__summary,
      .af__chips,
      .af__money,
      .af__triggers {
        display: none;
      }
      .af__triggers {
        flex-direction: column;
        gap: var(--boxel-sp-6xs);
        margin: 0;
        padding: 0;
        list-style: none;
        color: var(--muted-foreground);
      }
      .af__trigger {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-5xs);
        min-inline-size: 0;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .af__trigger > svg {
        flex-shrink: 0;
      }
      /* The ellipsis goes on the text, since a flex container cuts its
         content without one. */
      .af__trigger > span {
        min-inline-size: 0;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .af__spend-bar {
        margin-block-start: var(--boxel-sp-6xs);
      }
      .af__limits {
        display: grid;
        gap: var(--boxel-sp-6xs);
        margin: 0;
        padding: 0;
        list-style: none;
      }
      /* A caution sign marks a limit drawing near and a stop sign one
         reached, each centered on the limit's first line. A limit wraps
         onto a second line before it is cut. */
      .af__limit {
        display: grid;
        grid-template-columns: auto minmax(0, 1fr);
        align-items: start;
        gap: var(--boxel-sp-5xs);
        color: var(--warning-ink);
      }
      .af__limit-icon {
        display: flex;
        align-items: center;
        block-size: 1lh;
      }
      .af__limit-text {
        display: -webkit-box;
        overflow: hidden;
        -webkit-box-orient: vertical;
        -webkit-line-clamp: 2;
      }
      .af__limit[data-reached='true'] {
        color: var(--destructive-ink);
      }
      .af__note {
        margin: 0;
        color: var(--muted-foreground);
        display: -webkit-box;
        overflow: hidden;
        -webkit-box-orient: vertical;
        -webkit-line-clamp: 3;
      }
      .af__money {
        flex-direction: column;
        gap: var(--boxel-sp-4xs);
        margin: 0;
        padding-inline-start: var(--boxel-sp-sm);
        border-inline-start: 1px solid var(--border);
      }
      /* The pairs read as one list to a screen reader; the spending bar,
         the note and the limits sit between and after the lists. */
      .af__pairs {
        display: flex;
        flex-direction: column;
        gap: inherit;
        margin: 0;
      }
      .af__money-pair {
        display: grid;
        gap: var(--boxel-sp-6xs);
        min-inline-size: 0;
      }
      .af__money dt {
        color: var(--muted-foreground);
      }
      .af__money dd {
        margin: 0;
        overflow: hidden;
        font-weight: 600;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .af__focus,
      .af__when,
      .af__fact,
      .af__more {
        overflow: hidden;
        color: var(--muted-foreground);
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .af__when {
        align-items: center;
        gap: var(--boxel-sp-5xs);
      }
      .af__when > svg {
        flex-shrink: 0;
      }
      .af__when > span {
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .af__fact--services {
        align-items: center;
        gap: var(--boxel-sp-5xs);
      }
      .af__fact--services > svg {
        flex-shrink: 0;
      }
      .af__fact--services > span {
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .af__fact[data-result='error'] {
        color: var(--destructive-ink);
      }
      .af__milestones {
        flex-direction: column;
        gap: var(--boxel-sp-5xs);
        min-inline-size: 0;
      }
      .af__headline {
        display: flex;
        align-items: baseline;
        justify-content: space-between;
        gap: var(--boxel-sp-xs);
        min-inline-size: 0;
      }
      .af__headline-text {
        overflow: hidden;
        font-weight: 600;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .af__milestones[data-kind='failed'] .af__headline-text {
        color: var(--destructive-ink);
      }
      .af__count {
        flex-shrink: 0;
        color: var(--muted-foreground);
        font-variant-numeric: tabular-nums;
      }
      .af__list-more {
        color: var(--muted-foreground);
      }
      /* The milestones in the colors the isolated view gives them: green
         once done, blue while running, red where the run failed and gray
         where Boxel stopped the run. A short list can start partway through
         the run, so it leaves out the step numbers, which would count from
         its own first row. */
      .af__list {
        --pretui-step-upcoming-marker-fg: transparent;
        --pretui-step-complete-bar: var(--success);
        --pretui-step-in-progress-bar: var(--info);
        --pretui-step-in-progress-ring: var(--info);
        --pretui-step-in-progress-marker-fg: var(--info-ink);
        --pretui-step-blocked-tone: var(--foreground);
        --pretui-step-blocked-marker-fg: var(--muted-foreground);
        --pretui-step-blocked-ring: var(--muted-foreground);
        --pretui-step-blocked-bar: var(--muted-foreground);
      }
      .af__summary {
        display: none;
        overflow: hidden;
        color: var(--muted-foreground);
        -webkit-box-orient: vertical;
        -webkit-line-clamp: 3;
      }
      .af__chips {
        flex-wrap: wrap;
        gap: var(--boxel-sp-4xs);
        margin-block-start: auto;
      }
      .af__state-foot,
      .af__hint {
        display: none;
      }
      .af__hint {
        color: var(--muted-foreground);
      }

      /* A strip has room for the state, and the way into the console,
         beside the title. */
      @container (min-width: 240px) {
        .af__state,
        .af__console {
          display: inline-flex;
        }
      }
      /* Two lines: the first trigger, or where a running or failed run
         stands. */
      @container (min-height: 60px) {
        .af__focus {
          display: block;
        }
      }
      /* Three lines: the first trigger, and the milestones as a bar. */
      @container (min-height: 100px) {
        .af__focus {
          display: none;
        }
        .af__when {
          display: flex;
        }
        .af__milestones {
          display: flex;
        }
      }
      /* A tile: the eyebrow, a two-line title, the last run and the
         warnings. */
      @container (min-height: 165px) {
        .af__body {
          gap: var(--boxel-sp-4xs);
          padding: var(--boxel-sp-sm);
        }
        .af__head {
          align-items: flex-start;
        }
        .af__icon {
          inline-size: 2rem;
          block-size: 2rem;
        }
        .af__eyebrow {
          display: block;
        }
        .af__title {
          display: -webkit-box;
          white-space: normal;
          -webkit-box-orient: vertical;
          -webkit-line-clamp: 2;
        }
        .af__fact--last,
        .af__fact--payer,
        .af__hint {
          display: block;
        }
        .af__chips {
          display: flex;
        }
        .af__milestones {
          margin-block-start: var(--boxel-sp-4xs);
        }
      }
      /* A card, or a tall tile: the other triggers and the next run too. */
      @container (min-height: 165px) and (min-width: 390px),
        (min-height: 240px) {
        .af__more,
        .af__fact {
          display: block;
        }
      }
      /* The outside services, on a card or tile tall enough. */
      .af__fact.af__fact--services {
        display: none;
      }
      @container (min-height: 240px) and (min-width: 240px) {
        .af__fact.af__fact--services {
          display: flex;
        }
      }
      /* A short card already shows the next and last run, so it leaves out
         the payer line, which would push the chips off the bottom. */
      @container (min-height: 165px) and (max-height: 239px) and (min-width: 390px) {
        .af__fact--payer {
          display: none;
        }
      }
      /* A small, narrow tile leaves out the payer line, so the chips can wrap
         onto a second line. */
      @container (max-width: 239px) and (max-height: 239px) {
        .af__fact--payer {
          display: none;
        }
      }
      /* A narrow card with room for more than one line wraps the schedule
         and the next run onto a second line, so the zone that ends each one
         still shows. */
      @container (max-width: 239px) and (min-height: 100px) {
        .af__when > span {
          display: -webkit-box;
          white-space: normal;
          -webkit-box-orient: vertical;
          -webkit-line-clamp: 2;
        }
      }
      @container (max-width: 239px) and (min-height: 240px) {
        .af__fact--next {
          display: -webkit-box;
          white-space: normal;
          -webkit-box-orient: vertical;
          -webkit-line-clamp: 2;
        }
      }
      /* A tall, narrow tile has no room for the milestones' list, so it
         spends the height on the description. */
      @container (min-height: 270px) and (max-width: 239px) {
        .af__summary {
          display: -webkit-box;
        }
      }
      /* A narrow tile gives the title the whole width, and the state moves
         to the footer. */
      @container (min-height: 165px) and (max-width: 239px) {
        .af__icon,
        .af__state {
          display: none;
        }
        .af__state-foot {
          display: inline-flex;
        }
      }
      /* A wide strip, such as the realm config's: three columns, so the
         strip's width shows what a taller card stacks. The title, state and
         first trigger with the last run; the milestones with the next run;
         and who pays, this month's spend and the closest limit. */
      @container (min-width: 560px) and (min-height: 100px) and (max-height: 164px) {
        .af__body {
          display: grid;
          grid-template-columns: minmax(0, 1.3fr) minmax(0, 1fr) minmax(0, 1fr);
          grid-template-rows: auto auto auto auto 1fr;
          column-gap: var(--boxel-sp);
          row-gap: var(--boxel-sp-5xs);
          align-content: start;
        }
        .af__body:not(:has(.af__money)) {
          grid-template-columns: minmax(0, 1.3fr) minmax(0, 1fr);
        }
        .af__head {
          grid-column: 1;
          grid-row: 1;
        }
        .af__when {
          display: flex;
          grid-column: 1;
          grid-row: 2;
        }
        .af__fact--next {
          display: block;
          grid-column: 1;
          grid-row: 3;
        }
        .af__fact--last {
          display: block;
          grid-column: 1;
          grid-row: 4;
        }
        .af__milestones {
          display: flex;
          grid-column: 2;
          grid-row: 1 / -1;
        }
        .af__money {
          display: flex;
          grid-column: 3;
          grid-row: 1 / -1;
          gap: var(--boxel-sp-6xs);
        }
        .af__money-pair {
          grid-template-columns: auto minmax(0, 1fr);
          column-gap: var(--boxel-sp-4xs);
          align-items: baseline;
        }
        .af__spend-bar,
        .af__note,
        .af__pairs--extra,
        .af__limit:not(:first-child),
        .af__focus,
        .af__more,
        .af__triggers,
        .af__fact--payer,
        .af__summary,
        .af__chips,
        .af__hint,
        .af__aside {
          display: none;
        }
      }
      /* A wide card, such as the Extra Wide Card fitted size: who pays and
         this month's spend, in a column beside the rest. */
      @container (min-height: 165px) and (min-width: 560px) {
        .af__body {
          display: grid;
          grid-template-columns: minmax(0, 1fr) minmax(0, 14rem);
          grid-auto-rows: min-content;
          column-gap: var(--boxel-sp);
          align-content: start;
        }
        .af__body > * {
          grid-column: 1;
        }
        .af__head {
          grid-column: 1 / -1;
        }
        .af__body:not(:has(.af__money)) {
          grid-template-columns: minmax(0, 1fr);
        }
        .af__money {
          display: flex;
          grid-column: 2;
          grid-row: 2 / span 12;
        }
        .af__money-pair {
          grid-template-columns: auto minmax(0, 1fr);
          column-gap: var(--boxel-sp-4xs);
          align-items: baseline;
        }
        .af__spend-bar {
          grid-column: 1 / -1;
        }
        .af__summary {
          display: -webkit-box;
          -webkit-line-clamp: 2;
        }
        .af__when,
        .af__more,
        .af__fact--payer {
          display: none;
        }
        .af__triggers {
          display: flex;
        }
      }
      /* The tallest card: the description too. */
      @container (min-height: 440px) and (min-width: 240px) {
        .af__summary {
          display: -webkit-box;
        }
      }
    </style>
  </template>
}

// The automation as a row in a list: the title and state, each trigger in
// words, the next and last run, and the milestones, as a bar with where the
// run stands when narrow and as a track of every milestone when wide. The
// root is the inline-size container, so the padding sits on the body inside
// it.
class Embedded extends AtAGlance {
  // The limit chip's label, naming the run the chip describes: "Last run:
  // Saves at limit +1".
  get limitLabel() {
    let look = this.limitLook;
    return look ? `Last run: ${look.label}` : undefined;
  }
  get triggerLines() {
    return this.triggerWords.map((words) => ({
      kind: words.kind,
      phrase: triggerLine(words, 'long'),
    }));
  }
  // A track of more than eight milestones is too dense to read, so a longer
  // run keeps the bar at every width.
  get showsTrack() {
    return (this.milestones?.total ?? 0) <= 8;
  }
  // What the automation cost each of the last 30 days, for the realm's
  // direct writers: the days alone, read again as the automation's last run
  // or state moves on, and on a slow interval (`automationCost`). Previews
  // and Run nows need no switch-on, so the cost is read whether or not the
  // automation is on.
  private costRead = automationCost(
    this,
    () => ({
      realm: this.directWriter ? this.args.model[realmURL]?.href : undefined,
      automation: this.args.model.id,
      tools: toolsOf(this.args.context),
      refresh: [
        this.status?.switchedOn ? this.status.state : 'off',
        this.status?.lastRun?.runId,
        this.status?.lastRun?.state,
      ].join('|'),
    }),
    'days',
  );
  // The spark of everything Boxel charged for the automation each day, the
  // Previews and Run nows included, once any of the 30 days has a charge.
  get costSpark() {
    let days = this.costRead.current.state.value?.days;
    let totals = (days ?? []).map((day) =>
      Math.round(day.total + byHandOf(day).total),
    );
    if (!totals.some((total) => total > 0)) {
      return undefined;
    }
    let today = totals[totals.length - 1] ?? 0;
    return {
      values: totals,
      today: `${tally(today)} ${today === 1 ? 'credit' : 'credits'} today`,
    };
  }
  <template>
    <div class='ae' {{this.clock.watch}} data-test-automation-embedded>
      <div class='ae__body'>
        {{! Item lays out an actions column whenever it gets an actions block,
            so the block is passed only to a viewer the action shows to. }}
        {{#if this.showsConsoleAction}}
          <Item
            @size='s'
            @alignStart={{true}}
            @title={{@model.cardTitle}}
            @description={{@model.cardDescription}}
          >
            <:leading>
              <Indicator
                @tone='attention'
                @invisible={{not this.needsAttention}}
                @label='Needs attention'
                data-test-automation-embedded-notice={{if
                  this.needsAttention
                  'true'
                }}
              >
                <span class='ae__icon' aria-hidden='true'>
                  <CalendarClockIcon width='20' height='20' />
                </span>
              </Indicator>
            </:leading>
            <:trailing>
              {{#if this.look}}
                <Chip
                  @label={{this.look.label}}
                  @tone={{this.look.tone}}
                  data-test-automation-embedded-state={{this.look.label}}
                />
              {{/if}}
            </:trailing>
            <:actions>
              <ShowInConsole
                @model={{@model}}
                @context={{@context}}
                @directWriter={{this.directWriter}}
              />
            </:actions>
          </Item>
        {{else}}
          <Item
            @size='s'
            @alignStart={{true}}
            @title={{@model.cardTitle}}
            @description={{@model.cardDescription}}
          >
            <:leading>
              <Indicator
                @tone='attention'
                @invisible={{not this.needsAttention}}
                @label='Needs attention'
                data-test-automation-embedded-notice={{if
                  this.needsAttention
                  'true'
                }}
              >
                <span class='ae__icon' aria-hidden='true'>
                  <CalendarClockIcon width='20' height='20' />
                </span>
              </Indicator>
            </:leading>
            <:trailing>
              {{#if this.look}}
                <Chip
                  @label={{this.look.label}}
                  @tone={{this.look.tone}}
                  data-test-automation-embedded-state={{this.look.label}}
                />
              {{/if}}
            </:trailing>
          </Item>
        {{/if}}

        {{#if this.triggerLines.length}}
          <div class='ae__grid'>
            <Stack @gap='none' class='ae__triggers'>
              {{#each this.triggerLines as |trigger|}}
                <Item
                  @size='xs'
                  @title={{trigger.phrase}}
                  data-test-automation-embedded-trigger
                >
                  <:leading>
                    {{#if (eq trigger.kind 'cron')}}
                      <RepeatIcon width='14' height='14' aria-hidden='true' />
                    {{else if (eq trigger.kind 'once')}}
                      <CalendarCheckIcon
                        width='14'
                        height='14'
                        aria-hidden='true'
                      />
                    {{else}}
                      <ZapIcon width='14' height='14' aria-hidden='true' />
                    {{/if}}
                  </:leading>
                </Item>
              {{/each}}
            </Stack>
            {{#if this.hasRunFacts}}
              <div class='ae__runs'>
                {{#if this.batchDeadline}}
                  <p
                    class='ae__fact'
                    data-test-automation-embedded-waiting-batch
                  >
                    {{#if this.batchDue}}
                      <span class='ae__label'>Waiting for batched AI, due</span>
                      <span class='ae__when'>
                        <FormatDate
                          @date={{this.batchDeadline}}
                          @month='short'
                          @day='numeric'
                          @hour='numeric'
                          @minute='2-digit'
                          @locale='en-US'
                          @hour12={{(viewerHour12)}}
                          @timeZone={{this.viewerZone}}
                        />
                        your time
                      </span>{{#if this.batchDeadlineAside}}
                        <span
                          class='ae__aside'
                        >({{this.batchDeadlineAside}})</span>
                      {{/if}}
                    {{else}}
                      <span class='ae__label'>Waiting for the run to go on after
                        batched AI</span>
                    {{/if}}
                  </p>
                {{/if}}
                {{#if this.nextRun}}
                  <p class='ae__fact' data-test-automation-embedded-next>
                    <span class='ae__label'>Next run</span>
                    <span class='ae__when'>
                      <FormatDate
                        @date={{this.nextRun}}
                        @month='short'
                        @day='numeric'
                        @hour='numeric'
                        @minute='2-digit'
                        @locale='en-US'
                        @hour12={{(viewerHour12)}}
                        @timeZone={{this.viewerZone}}
                      />
                      your time
                    </span>{{#if this.nextRunAside}}
                      <span
                        class='ae__aside'
                        data-test-automation-embedded-next-zone
                      >({{this.nextRunAside}})</span>
                    {{/if}}
                  </p>
                {{/if}}
                {{#if this.lastRun}}
                  <p
                    class='ae__fact'
                    data-result={{this.lastRun.result}}
                    data-test-automation-embedded-last={{this.lastRun.result}}
                  >
                    <span class='ae__label'>{{this.lastRun.label}}</span>
                    <RelativeTime @date={{this.lastRun.at}} />
                  </p>
                {{/if}}
              </div>
            {{/if}}
          </div>
        {{else}}
          <EmptyState
            @size='s'
            @texture={{false}}
            @title='No triggers'
            @message='Add a schedule, a one-time run or a webhook in the edit view.'
          />
        {{/if}}

        {{#if this.milestones}}
          <div
            class='ae__milestones'
            data-kind={{this.milestones.kind}}
            data-track={{if this.showsTrack 'true' 'false'}}
            data-test-automation-embedded-milestones={{this.milestones.kind}}
          >
            <p class='ae__headline'>
              <span
                class='ae__headline-text'
              >{{this.milestones.headline}}</span>
              <span class='ae__count'>{{this.milestones.count}}</span>
            </p>
            <ProgressBar
              class='ae__bar'
              @value={{this.milestones.done}}
              @max={{this.milestones.total}}
              @steps={{this.stepped}}
              @hue={{this.milestones.hue}}
              @valueText={{this.milestoneValueText}}
              aria-label='Milestones'
            />
            {{#if this.showsTrack}}
              <div class='ae__track'>
                <StepList
                  @steps={{this.milestones.steps}}
                  @variant='track'
                  @announce={{false}}
                  @label='Milestones'
                />
              </div>
            {{/if}}
          </div>
        {{/if}}

        {{#if this.costSpark}}
          <div class='ae__cost' data-test-automation-embedded-cost>
            <span class='ae__label'>Cost, last 30 days</span>
            <Sparkline
              @kind='bar'
              @tone='neutral'
              @values={{this.costSpark.values}}
              @label='Credits a day, last 30 days'
              @width={{120}}
              @height={{20}}
            />
            <span>{{this.costSpark.today}}</span>
          </div>
        {{/if}}

        {{#if (or this.hasWarnings (bool this.limitLook))}}
          <div class='ae__chips'>
            {{#if this.limitLook}}
              {{! The embedded view lists no limits and may show no last run,
                  so the chip names the run, and its tooltip every limit. }}
              <Chip
                @label={{this.limitLabel}}
                @tone={{this.limitLook.tone}}
                title={{this.limitLook.detail}}
                data-test-automation-embedded-limit={{this.limitLook.tone}}
              />
            {{/if}}
            {{#unless this.hasScript}}
              <Chip
                @label='No script yet'
                @tone='warning'
                data-test-automation-embedded-no-script
              />
            {{/unless}}
            {{#if this.showsBatchedAI}}
              <Chip
                @label='Batched AI'
                @tone='info'
                data-test-automation-embedded-batched-ai
              />
            {{/if}}
          </div>
        {{/if}}
      </div>
    </div>
    <style scoped>
      .ae {
        container-type: inline-size;
      }
      .ae__body {
        display: grid;
        gap: var(--boxel-sp-sm);
        padding: var(--boxel-sp-sm);
        font-size: var(--boxel-font-size-xs);
        line-height: var(--boxel-line-height-xs);
      }
      .ae__icon {
        display: grid;
        place-items: center;
        width: 2.25rem;
        height: 2.25rem;
        border-radius: var(--radius);
        background-color: var(--primary);
        color: var(--primary-foreground);
      }
      .ae__grid {
        display: grid;
        gap: var(--boxel-sp-xs);
      }
      .ae__triggers {
        color: var(--muted-foreground);
      }
      .ae__runs {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-4xs) var(--boxel-sp-lg);
      }
      .ae__fact {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-5xs);
      }
      .ae__label,
      .ae__aside {
        color: var(--muted-foreground);
      }
      /* A run's time and its "your time" label wrap as one piece. */
      .ae__when {
        white-space: nowrap;
      }
      .ae__cost {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-4xs) var(--boxel-sp-xs);
      }
      .ae__fact[data-result='error'] .ae__label {
        color: var(--destructive-ink);
      }
      .ae__milestones {
        display: grid;
        gap: var(--boxel-sp-4xs);
        padding-block-start: var(--boxel-sp-xs);
        border-block-start: 1px solid var(--border);
      }
      .ae__headline {
        display: flex;
        align-items: baseline;
        justify-content: space-between;
        gap: var(--boxel-sp-xs);
      }
      .ae__headline-text {
        font-weight: 600;
      }
      .ae__milestones[data-kind='failed'] .ae__headline-text {
        color: var(--destructive-ink);
      }
      .ae__count {
        flex-shrink: 0;
        color: var(--muted-foreground);
        font-variant-numeric: tabular-nums;
      }
      .ae__track {
        display: none;
        --pretui-step-complete-bar: var(--success);
        --pretui-step-in-progress-bar: var(--info);
        --pretui-step-in-progress-ring: var(--info);
        --pretui-step-in-progress-marker-fg: var(--info-ink);
        --pretui-step-blocked-tone: var(--foreground);
        --pretui-step-blocked-marker-fg: var(--muted-foreground);
        --pretui-step-blocked-ring: var(--muted-foreground);
        --pretui-step-blocked-bar: var(--muted-foreground);
      }
      .ae__chips {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-4xs);
      }
      /* Wide enough for the triggers and the runs side by side. */
      @container (min-width: 36rem) {
        .ae__grid {
          grid-template-columns: minmax(0, 3fr) minmax(0, 2fr);
          align-items: start;
        }
        .ae__runs {
          flex-direction: column;
        }
      }
      /* Wide enough for a track of every milestone in place of the bar. */
      @container (min-width: 36rem) {
        .ae__milestones[data-track='true'] .ae__bar {
          display: none;
        }
        .ae__milestones[data-track='true'] .ae__track {
          display: block;
        }
      }
    </style>
  </template>
}

export class Automation extends CardDef {
  static displayName = 'Automation';
  static icon = CalendarClockIcon;

  // A script file in the same realm as this card.
  @field script = linksTo(FileDef);
  @field triggers = containsMany(AutomationTrigger);
  @field operations = containsMany(AutomationOperation);
  @field caps = contains(AutomationCaps);
  @field params = containsMany(AutomationParam);
  // Other workspaces the runs read, or read and write, besides this card's own.
  @field realms = containsMany(AutomationRealm);
  // Lets a run hand its AI requests to a provider's batch API: the run waits
  // on the batch, and goes on with the batch's results when the batch
  // finishes or the deadline comes. Off unless set.
  @field batchedAI = contains(BooleanField);
  // With batchedAI on: how many minutes a batch may take, at most 1440 (24
  // hours) and 60 when unset. Answers not back by then are requested again at
  // the normal price.
  @field batchDeadlineMinutes = contains(NumberField);

  // A run acts with its payer's authority, and its payer administers the
  // realm. So no policy grant may change this card's definition: each write
  // below is open only to a caller the realm's own permissions let write.
  // These are the writes a card carries, declared in their built-in form so
  // they can be marked; each does what it does on any other card. `create`
  // isn't marked, since a new automation runs nothing until a direct writer
  // turns it on. The linked script file is a separate file, which these marks
  // don't cover.
  @operation static update = {
    base: 'update',
    nonGrantable: true,
  } satisfies OperationDeclaration;

  @operation static delete = {
    base: 'delete',
    nonGrantable: true,
  } satisfies OperationDeclaration;

  @operation static transform = {
    base: 'transform',
    nonGrantable: true,
  } satisfies OperationDeclaration;

  @operation static appendContainsMany = {
    base: 'appendContainsMany',
    nonGrantable: true,
  } satisfies OperationDeclaration;

  static isolated = Isolated;
  static embedded = Embedded;
  static fitted = Fitted;
  static edit = Edit;
}

// The automation's run before `runId` on the page `runs` lists that started
// and ended, leaving Previews out as the automation's last run does, and
// leaving out a run admission refused, which never ran the script: the run
// whose milestone times an opened run's milestones read against.
function previousRunOf(runs: ListedRun[], runId: string): LastRun | undefined {
  let index = runs.findIndex(({ id }) => id === runId);
  return (
    runs
      .slice(index + 1)
      .find(
        (earlier) =>
          earlier.startedBy !== 'preview' &&
          earlier.startedAt !== null &&
          earlier.finishedAt !== null &&
          !(earlier.state === 'error' && earlier.step === 'admission'),
      )?.milestones ?? undefined
  );
}

class RunIsolated extends Component<typeof AutomationRun> {
  get automation() {
    return this.args.model.automation as Automation | undefined;
  }
  get tools() {
    return toolsOf(this.args.context);
  }
  get realmHref() {
    return this.automation?.[realmURL]?.href;
  }
  get realmId() {
    return this.automation
      ? instanceRealmId(this.automation as Automation)
      : undefined;
  }
  // The page of the automation's runs that lists this run, kept live as the
  // run moves, so the card shows the run as it is now.
  private runList = automationRuns(this, () => ({
    id: this.automation?.id,
    realm: this.realmHref,
    realmId: this.realmId,
    tools: this.tools,
    run: this.args.model.runId ?? undefined,
  }));
  get runs() {
    return this.runList.current.state;
  }
  get run(): ListedRun | undefined {
    let runId = this.args.model.runId;
    return this.runs.runs.find(({ id }) => id === runId);
  }
  get previous() {
    let runId = this.args.model.runId;
    return runId ? previousRunOf(this.runs.runs, runId) : undefined;
  }
  get automationTitle() {
    return this.automation?.cardTitle?.trim() || 'Automation';
  }
  triggerKindOf = (label: string | null) =>
    (this.automation?.triggers ?? []).find(
      (trigger) => trigger?.label === label,
    )?.kind ?? undefined;
  get showsBatchedAI() {
    let automation = this.automation;
    return Boolean(
      automation?.batchedAI && allowsAIRequests(automation as Automation),
    );
  }
  // The run this run links to, such as the Preview that replaced this
  // Preview's files, opens as its own card.
  openRun = (runId: string) => {
    let realm = this.realmHref;
    if (realm) {
      this.args.viewCard?.(runCardURL(realm, runId), 'isolated');
    }
  };
  // The run the cancel confirmation is about.
  @tracked canceling: ListedRun | undefined;
  askCancel = (run: ListedRun) => {
    this.canceling = run;
  };
  closeCancel = () => {
    this.canceling = undefined;
  };

  <template>
    <article class='automation-run' data-test-automation-run-card>
      <header class='automation-run__header'>
        <span class='automation-run__badge' aria-hidden='true'>
          <CalendarClockIcon width='28' height='28' />
        </span>
        <div>
          <p class='automation-run__eyebrow'>Automation run</p>
          <h1 class='automation-run__title'>{{this.automationTitle}}</h1>
          <p class='automation-run__note'>
            A run is a record of what happened, so nobody edits it.
          </p>
        </div>
      </header>
      {{#if this.run}}
        <RunSummary
          class='automation-run__summary'
          @run={{this.run}}
          @triggerKind={{this.triggerKindOf}}
          @now={{this.runs.readAt}}
          @realm={{this.realmHref}}
          @tools={{this.tools}}
          @onCancel={{this.askCancel}}
        />
        <RunDetail
          @run={{this.run}}
          @realm={{this.realmHref}}
          @automation={{this.automation.id}}
          @caps={{this.automation.caps}}
          @tools={{this.tools}}
          @previous={{this.previous}}
          @showRun={{this.openRun}}
          @now={{this.runs.readAt}}
          @batchedAI={{this.showsBatchedAI}}
        />
        <CancelRunDialog
          @run={{this.canceling}}
          @realm={{this.realmHref}}
          @tools={{this.tools}}
          @onClose={{this.closeCancel}}
        />
      {{else if (not this.automation)}}
        {{! The realm serves a run's card only for a run it keeps, so the
            run is there; its automation card is what didn't load. }}
        <Callout
          @tone='warning'
          @title='Boxel couldn’t load the run’s automation'
          data-test-automation-run-card-no-automation
        >
          Boxel reads a run through its automation, so it can show the run once
          the automation card loads again.
        </Callout>
      {{else if this.runs.loading}}
        <LoadingState @label='Loading the run' />
      {{else if this.runs.failed}}
        <Callout
          @tone='warning'
          @title='Boxel couldn’t read the run'
          data-test-automation-run-card-failed
        >
          Boxel reads the run again the next time the run moves.
        </Callout>
      {{else}}
        <EmptyState
          @size='s'
          @texture={{false}}
          @title='No such run'
          @message='Only the workspace’s direct writers see an automation’s runs, and Boxel keeps no run by this id.'
          data-test-automation-run-card-missing
        />
      {{/if}}
    </article>
    <style scoped>
      .automation-run {
        position: relative;
        display: grid;
        align-content: start;
        gap: var(--boxel-sp-lg);
        height: 100%;
        overflow-y: auto;
        padding: var(--boxel-sp-xl);
        container-type: inline-size;
      }
      .automation-run__header {
        display: grid;
        grid-template-columns: auto minmax(0, 1fr);
        align-items: start;
        gap: var(--boxel-sp);
      }
      .automation-run__badge {
        display: grid;
        place-items: center;
        width: 3.5rem;
        height: 3.5rem;
        border-radius: var(--radius);
        background-color: var(--primary);
        color: var(--primary-foreground);
      }
      .automation-run__eyebrow {
        font-family: var(--boxel-eyebrow-font-family);
        font-size: var(--boxel-eyebrow-font-size);
        font-weight: var(--boxel-eyebrow-font-weight);
        line-height: var(--boxel-eyebrow-line-height);
        letter-spacing: var(--boxel-eyebrow-letter-spacing);
        text-transform: uppercase;
        color: var(--muted-foreground);
      }
      .automation-run__note {
        margin-top: var(--boxel-sp-4xs);
        color: var(--muted-foreground);
      }
      .automation-run__summary {
        border: 1px solid var(--border);
        border-radius: var(--radius);
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
      }
      @container (inline-size < 40rem) {
        .automation-run {
          padding: var(--boxel-sp);
        }
      }
    </style>
  </template>
}

// One run of an automation, as its own card. The realm serves it at
// `<realm>_automation-runs/<run id>`, from the run's server row rather than
// a file, to the realm's direct writers alone, so it is never edited: a run
// records what happened. Its view reads the run from the run list and keeps
// it live.
export class AutomationRun extends CardDef {
  static displayName = 'Automation Run';
  static icon = CalendarClockIcon;

  @field automation = linksTo(() => Automation);
  @field runId = contains(StringField);

  static isolated = RunIsolated;

  // A run records what happened, so its menu offers only its link: the
  // other default items edit, copy, pin or render the card in ways that
  // don't apply to a card no file or index row stands behind.
  [getMenuItems](params: GetMenuItemParams): MenuItemOptions[] {
    return super
      [getMenuItems](params)
      .filter((item) => item.label === 'Copy Card URL');
  }
}
