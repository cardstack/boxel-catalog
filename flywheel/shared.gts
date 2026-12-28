import { markDefinition } from '@cardstack/base/mark-definition';
// Flywheel shared vocabulary: enums, number and date formatting, and the brand mark.
// Every card module imports from here; nothing here imports a card module.
import type { TemplateOnlyComponent } from '@ember/component/template-only';
import StringField from '@cardstack/base/string';
import enumField from '@cardstack/base/enum';

// ── Research ────────────────────────────────────────────────────────────────
export const REQUEST_KINDS = ['Research', 'Sweep', 'Metric capture'];
export const REQUEST_STATUSES = [
  'Draft',
  'Ready',
  'Claimed',
  'Needs clarification',
  'Delivered',
  'Interpreted',
  'Failed',
  'Cancelled',
];
export const PRIORITIES = ['Low', 'Normal', 'High', 'Urgent'];
export const CONFIDENCES = ['Low', 'Medium', 'High'];
export const MEDIA_TYPES = [
  'none',
  'image',
  'video',
  'gif',
  'poll',
  'link-card',
  'mixed',
];
export const TRIAGE = ['New', 'Kept', 'Ignored'];

export const RequestKindField = markDefinition(
  enumField(StringField, {
    options: REQUEST_KINDS,
  }),
);
export const RequestStatusField = markDefinition(
  enumField(StringField, {
    options: REQUEST_STATUSES,
  }),
);
export const PriorityField = markDefinition(
  enumField(StringField, { options: PRIORITIES }),
);
export const ConfidenceField = markDefinition(
  enumField(StringField, { options: CONFIDENCES }),
);
export const MediaTypeField = markDefinition(
  enumField(StringField, { options: MEDIA_TYPES }),
);
export const TriageField = markDefinition(
  enumField(StringField, { options: TRIAGE }),
);
/** Who engaged with our posts: Claude's call, overriding the signal rules (kit/engagement.ts). */
export const ASSESSMENTS = ['Person', 'Unclear', 'Likely bot'];
export const AssessmentField = markDefinition(
  enumField(StringField, { options: ASSESSMENTS }),
);

// ── Pulse ───────────────────────────────────────────────────────────────────
// Horizons are ordered longest first: the order the Pulse board lays them out.
export const HORIZONS = ['Month', 'Week', 'Weekend', 'Day'];
export const HORIZON_LABEL: Record<string, string> = {
  Month: 'This month',
  Week: 'This week',
  Weekend: 'Weekend',
  Day: 'Today',
};
export const STAGES = ['Emerging', 'Rising', 'Peak', 'Fading', 'Gone', 'Watch'];
export const KINDS = [
  'Debate',
  'Field',
  'Model release',
  'Tool / workflow',
  'Format',
];
export const HorizonField = markDefinition(
  enumField(StringField, { options: HORIZONS }),
);
export const StageField = markDefinition(
  enumField(StringField, { options: STAGES }),
);
export const MomentumField = markDefinition(
  enumField(StringField, {
    options: ['Up', 'Flat', 'Down'],
  }),
);
export const ConversationKindField = markDefinition(
  enumField(StringField, { options: KINDS }),
);

// ── Playbook ────────────────────────────────────────────────────────────────
export const PILLARS = [
  'Hook & copy',
  'Algorithm',
  'Cadence',
  'Amplification',
  'Proof & narrative',
  'Listening',
  'Paid creative',
];
export const VERDICTS = [
  'Holds up',
  'Challenged',
  'Untested',
  'Parked',
  'Always on',
];
export const VERDICT_MARK: Record<string, string> = {
  'Holds up': '✓',
  Challenged: '!',
  Untested: '?',
  Parked: '–',
  'Always on': '§',
};
export const METRICS = [
  'Replies',
  'Bookmarks',
  'Quote posts',
  'Impressions',
  'Profile visits',
  'Link clicks',
  'Signups',
];
export const PillarField = markDefinition(
  enumField(StringField, { options: PILLARS }),
);
export const VerdictField = markDefinition(
  enumField(StringField, { options: VERDICTS }),
);
export const MetricField = markDefinition(
  enumField(StringField, { options: METRICS }),
);

// ── Network ─────────────────────────────────────────────────────────────────
export const ACCOUNT_ROLES = [
  'Founder anchor',
  'Company',
  'Team',
  'QRT network',
];
export const CREATOR_STATUSES = [
  'Researching',
  'Shortlisted',
  'Contacted',
  'Booked',
  'Passed',
];
export const AccountRoleField = markDefinition(
  enumField(StringField, {
    options: ACCOUNT_ROLES,
  }),
);
export const CreatorStatusField = markDefinition(
  enumField(StringField, {
    options: CREATOR_STATUSES,
  }),
);

// ── Plan ────────────────────────────────────────────────────────────────────
export const IDEA_SOURCES = [
  'Ramble',
  'Call',
  'Note',
  'Claude',
  'Grok',
  'Feed',
];
export const IDEA_STATUSES = ['Heard', 'Accepted', 'Applied', 'Skipped'];
export const SHAPES = [
  'Single',
  'Thread',
  'Poll',
  'Quote',
  'Reply',
  'Video',
  'Image',
];
// "Posted" is recorded by a person after they post by hand. Nothing in Flywheel posts to X.
export const DRAFT_STATUSES = [
  'Drafting',
  'Needs review',
  'Changes requested',
  'Approved',
  'Posted',
  'Dropped',
];
export const IdeaSourceField = markDefinition(
  enumField(StringField, {
    options: IDEA_SOURCES,
  }),
);
export const IdeaStatusField = markDefinition(
  enumField(StringField, {
    options: IDEA_STATUSES,
  }),
);
export const ShapeField = markDefinition(
  enumField(StringField, { options: SHAPES }),
);
export const DraftStatusField = markDefinition(
  enumField(StringField, {
    options: DRAFT_STATUSES,
  }),
);

// ── Numbers ─────────────────────────────────────────────────────────────────
/** 1.2M, 84K, 950. Null and undefined print as an em dash, never as 0. */
export function compact(n: number | null | undefined): string {
  if (n == null || Number.isNaN(Number(n))) return '—';
  let v = Number(n);
  if (Math.abs(v) >= 1e6) return `${(v / 1e6).toFixed(v >= 1e7 ? 0 : 1)}M`;
  if (Math.abs(v) >= 1e4) return `${Math.round(v / 1e3)}K`;
  if (Math.abs(v) >= 1e3) return `${(v / 1e3).toFixed(1)}K`;
  return String(Math.round(v));
}

/** Views over the author's median, or null when either is missing. */
export function liftOf(
  views?: number | null,
  median?: number | null,
): number | null {
  if (!views || !median) return null;
  return Math.round((views / median) * 10) / 10;
}

export function liftText(lift: number | null | undefined): string {
  if (lift == null) return 'no baseline';
  return lift >= 10 ? `${Math.round(lift)}×` : `${lift.toFixed(1)}×`;
}

// ── Dates (display in New York time; stored in UTC) ─────────────────────────
const TZ = 'America/New_York';
function asDate(d: Date | string | null | undefined): Date | null {
  if (!d) return null;
  let v = d instanceof Date ? d : new Date(d);
  return Number.isNaN(v.getTime()) ? null : v;
}
export function shortDate(d: Date | string | null | undefined): string {
  let v = asDate(d);
  return v
    ? v.toLocaleDateString('en-US', {
        timeZone: TZ,
        month: 'short',
        day: 'numeric',
      })
    : '—';
}
export function dayTime(d: Date | string | null | undefined): string {
  let v = asDate(d);
  return v
    ? v.toLocaleString('en-US', {
        timeZone: TZ,
        weekday: 'short',
        month: 'short',
        day: 'numeric',
        hour: 'numeric',
        minute: '2-digit',
      })
    : '—';
}
export function timeOnly(d: Date | string | null | undefined): string {
  let v = asDate(d);
  return v
    ? v.toLocaleTimeString('en-US', {
        timeZone: TZ,
        hour: 'numeric',
        minute: '2-digit',
      })
    : '—';
}
/** YYYY-MM-DD of a moment, in New York time. Used to bucket posts into days. */
export function dayKey(d: Date | string | null | undefined): string {
  let v = asDate(d);
  if (!v) return '';
  let p = new Intl.DateTimeFormat('en-CA', {
    timeZone: TZ,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).formatToParts(v);
  let get = (t: string) => p.find((x) => x.type === t)?.value ?? '';
  return `${get('year')}-${get('month')}-${get('day')}`;
}
export function ago(
  d: Date | string | null | undefined,
  now = new Date(),
): string {
  let v = asDate(d);
  if (!v) return '—';
  let m = Math.round((now.getTime() - v.getTime()) / 60000);
  if (m < 1) return 'just now';
  if (m < 60) return `${m}m ago`;
  let h = Math.round(m / 60);
  if (h < 48) return `${h}h ago`;
  return `${Math.round(h / 24)}d ago`;
}
export function untilText(
  d: Date | string | null | undefined,
  now = new Date(),
): string {
  let v = asDate(d);
  if (!v) return '—';
  let h = Math.round((v.getTime() - now.getTime()) / 3600000);
  if (h < 0) return `${shortDate(v)} · passed`;
  if (h < 48) return `in ${h}h`;
  return `in ${Math.round(h / 24)}d`;
}

/** Splits X copy on lines that are exactly `---` (the thread separator). */
export function threadParts(text: string | null | undefined): string[] {
  return String(text ?? '')
    .split(/\n\s*---\s*\n/)
    .map((s) => s.trim())
    .filter(Boolean);
}

export function initials(name: string | null | undefined): string {
  return (
    String(name ?? '')
      .replace(/^@/, '')
      .split(/[\s_]+/)
      .filter(Boolean)
      .slice(0, 2)
      .map((w) => w[0]?.toUpperCase())
      .join('') || '·'
  );
}

// ── Brand mark ──────────────────────────────────────────────────────────────
/** The flywheel: a dashed ring with one lime segment, the part that needs you. */
export const FlywheelMark: TemplateOnlyComponent<{ Args: { size?: number } }> =
  <template>
    <svg
      class='fw-mark'
      width={{if @size @size 28}}
      height={{if @size @size 28}}
      viewBox='0 0 32 32'
      aria-hidden='true'
    >
      <circle
        cx='16'
        cy='16'
        r='11'
        fill='none'
        stroke-width='5'
        stroke-dasharray='9.5 2.02'
        transform='rotate(-86 16 16)'
        class='ring'
      />
      <circle
        cx='16'
        cy='16'
        r='11'
        fill='none'
        stroke-width='5'
        stroke-dasharray='9.5 59.62'
        transform='rotate(-86 16 16)'
        class='hot'
      />
      <circle cx='16' cy='16' r='2.5' class='hub' />
    </svg>
    <style scoped>
      .fw-mark .ring {
        stroke: var(--fw-ink, var(--foreground, #131416));
      }
      .fw-mark .hot {
        stroke: var(--fw-hot, #3e3d39);
      }
      .fw-mark .hub {
        fill: var(--fw-ink, var(--foreground, #131416));
      }
    </style>
  </template>;

/** Every surface says it: Flywheel plans and drafts; a person posts. */
export const SandboxPill: TemplateOnlyComponent<{ Args: {} }> = <template>
  <span class='fw-sandbox'><span class='dot'></span>SANDBOX · NOTHING POSTS TO X</span>
  <style scoped>
    .fw-sandbox {
      display: inline-flex;
      align-items: center;
      gap: 8px;
      padding: 5px 11px;
      border: 1px solid var(--fw-warn-line, #c9c8c1);
      background: var(--fw-warn-bg, #efeeea);
      border-radius: 999px;
      font: 500 11px var(--fw-mono, monospace);
      color: var(--fw-warn-text, #131416);
      white-space: nowrap;
    }
    .dot {
      width: 7px;
      height: 7px;
      border-radius: 50%;
      background: var(--fw-warn-dot, #5f5d57);
    }
  </style>
</template>;
