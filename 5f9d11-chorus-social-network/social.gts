// Chorus: a small social network as Boxel cards.
//
//   Person                  source
//   Post                    source holding its own reactions and comments;
//                           its counts are BXL over them
//   Profile                 over its person and linked posts: reach,
//                           influence, top friends, tags, hours
//   Analytics               over every profile: the network pulse
//   Feed                    the viewer's newsfeed and discovery, as queries
//
// Every value is a BXL program (the FORMULAS block below), computed like any
// other computed field: in the browser as the cards change, and by the indexer
// when a card or a card it links to is saved. Each tier links the one below
// it, so a reaction saved on a post re-indexes that author's profile and then
// the pulse. Lists are read-time queries over those indexed values. Templates
// format; they never compute.
import {
  CardDef,
  FieldDef,
  Component,
  field,
  contains,
  containsMany,
  linksTo,
  linksToMany,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import { JsonField } from '@cardstack/base/json-field';
import { bxl } from '@cardstack/bxl';
import {
  operation,
  operations,
  params,
  OperationsError,
  type OperationDeclaration,
} from '@cardstack/base/operations';
import { cached, tracked } from '@glimmer/tracking';
import { get } from '@ember/helper';
import { eq } from '@cardstack/boxel-ui/helpers';
import Rss from '@cardstack/boxel-icons/rss';
import type { TOC } from '@ember/component/template-only';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import ContextProvider from 'ember-provide-consume-context/components/context-provider';
import ArrowUpRight from '@cardstack/boxel-icons/arrow-up-right';
import UserRound from '@cardstack/boxel-icons/user-round';
import MessageCircle from '@cardstack/boxel-icons/message-circle';
import IdCard from '@cardstack/boxel-icons/id-card';
import Activity from '@cardstack/boxel-icons/activity';
import LayoutDashboard from '@cardstack/boxel-icons/layout-dashboard';
import ThumbsUp from '@cardstack/boxel-icons/thumbs-up';
import Heart from '@cardstack/boxel-icons/heart';
import Laugh from '@cardstack/boxel-icons/laugh';
import Sparkles from '@cardstack/boxel-icons/sparkles';
import Trophy from '@cardstack/boxel-icons/trophy';
import { htmlSafe } from '@ember/template';
import Modifier, { modifier } from 'ember-modifier';

// ── Display kit: formatting only; nothing here derives data ─────────────
// Every value these helpers touch was computed by a BXL program on a card;
// nothing here derives data.

const clamp01 = (v: unknown) => Math.max(0, Math.min(1, Number(v) || 0));

// A person's color: every avatar is tinted from the hue on their card.
const avatarStyle = (hue: unknown) =>
  htmlSafe(`--hue: ${Math.round(Number(hue) || 0)}`);
// A bar's length as a share (0..1) of its series' largest value.
const barStyle = (share: unknown) => htmlSafe(`--share: ${clamp01(share)}`);

const initials = (name: unknown) =>
  String(name ?? '')
    .split(' ')
    .filter(Boolean)
    .slice(0, 2)
    .map((part) => part[0]!.toUpperCase())
    .join('') || '·';

const when = (value: unknown) => {
  const date = new Date(String(value ?? ''));
  if (Number.isNaN(date.getTime())) return '';
  return date.toLocaleString(undefined, {
    month: 'short',
    day: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
  });
};

const num = (value: unknown) => {
  const n = Number(value);
  return Number.isFinite(n) ? n.toLocaleString() : '—';
};

const hourLabel = (hour: unknown) =>
  `${String(Math.round(Number(hour) || 0)).padStart(2, '0')}:00`;

const percent = (share: unknown) => `${Math.round(clamp01(share) * 100)}%`;

// A card shows whether the viewer's last change to it is still on its way to
// the realm. Everything else on the page recomputes in the browser as soon as
// that change is made, so there is no other "updating" to report.
const saving = (card: unknown, context: unknown) => {
  let id = (card as { id?: string } | undefined)?.id;
  let store = (
    context as
      | {
          store?: {
            getSaveState?: (id: string) => { isSaving?: boolean } | undefined;
          };
        }
      | undefined
  )?.store;
  return Boolean(id && store?.getSaveState?.(id)?.isSaving);
};
const stateLabel = (card: unknown, context?: unknown) =>
  saving(card, context) ? 'Saving' : 'Live';
const stateClass = (card: unknown, context?: unknown) =>
  saving(card, context) ? 'state pending' : 'state live';

// Flashes a value that changed between renders. The previous value lives on
// the element; a modifier may touch its element, not tracked state.
const moved = modifier((element: HTMLElement, [value]: [unknown]) => {
  const next = String(value);
  const prev = element.dataset.prev;
  if (prev !== undefined && prev !== next) {
    element.dataset.dir = Number(value) >= Number(prev) ? 'up' : 'down';
    element.classList.remove('flash');
    void element.offsetWidth;
    element.classList.add('flash');
  }
  element.dataset.prev = next;
});

// The demo's signed-in persona. Reactions made from the app are Robin's.
const VIEWER = { handle: 'robin', name: 'Robin Vale', hue: 11 };
const nowIso = () => new Date().toISOString().replace(/\.\d{3}Z$/, 'Z');
// The host outlines and labels every linked card it tracks. Chorus renders its
// lists inside a card context whose tracker does nothing, the same way the
// host's own markdown preview does, and offers explicit open buttons instead.
class QuietModifier extends Modifier<any> {
  modify() {}
}
const quietContext = (context: unknown): any => ({
  ...(context as object),
  cardComponentModifier: QuietModifier,
});

// The reactions list is a log of clicks; a person's current reaction is their
// last entry, and an empty kind means they took it back.
const currentKind = (
  reactions: unknown,
  handle: string,
): string | undefined => {
  let mine = ((reactions ?? []) as any[]).filter((r) => r?.actor === handle);
  return mine[mine.length - 1]?.kind || undefined;
};

// BEGIN FORMULAS (verify.mjs evaluates this block; keep it plain constants)
// ── Post: counts over its own reactions and comments ───────────────────
// The stored list is an append-only log of clicks. A person's current
// reaction is their last entry; an empty kind means they took it back.
const REACTIONS =
  '((.reactions // []) | group_by(.actor) | map(.[-1]) | map(select((.kind // "") != "")))';
const COMMENTS = '(.comments // [])';
const POST_TAGS =
  '[ (.body // "") | scan("#[A-Za-z][A-Za-z0-9_]*") | ascii_downcase | ltrimstr("#") ] | unique';
const POST_REACTIONS = `${REACTIONS} | length`;
const postKind = (kind: string) =>
  `[ ${REACTIONS}[] | select(.kind == "${kind}") ] | length`;
const POST_COMMENTS = `${COMMENTS} | length`;
const POST_ENGAGEMENT = `(${POST_REACTIONS}) + 3 * (${POST_COMMENTS})`;
const POST_TOP_REACTION = `${REACTIONS} | if length == 0 then "" else (group_by(.kind) | max_by(length) | .[0].kind) end`;
const POST_LAST_ACTIVITY = `[ .createdAt, (${REACTIONS} | map(.at) | max), (${COMMENTS} | map(.at) | max) ] | map(select(. != null)) | max`;
const POST_PREVIEW =
  '(.body // "") | if length > 120 then .[0:117] + "…" else . end';
// The newest two, oldest first.
const POST_RECENT_COMMENTS = `${COMMENTS} | sort_by(.at) | .[-2:] | map({ actor, actorName, actorHue, text, at })`;
// Everyone who reacted or commented, for "your activity".
const POST_ENGAGED_BY = `[ ${REACTIONS}[].actor, ${COMMENTS}[].actor ] | map(select(. != null)) | unique`;
// Who engaged with this post, for the author's profile: one reaction worth
// one and a comment three, the author left out. The top twenty travel with
// the post; the full count as engagerCount.
const ENGAGEMENTS = `.authorHandle as $me
  | [ (${REACTIONS}[] | { actor, actorName, actorHue, r: 1, c: 0 }),
      (${COMMENTS}[] | { actor, actorName, actorHue, r: 0, c: 1 }) ]
  | map(select(.actor != $me)) | group_by(.actor)`;
const POST_ENGAGERS = `${ENGAGEMENTS}
  | map({ handle: .[0].actor, name: .[0].actorName, hue: (.[0].actorHue // 0),
          reactions: (map(.r) | add), comments: (map(.c) | add) }
        | . + { score: (.reactions + 3 * .comments), rank: 0 })
  | sort_by(-.score, .handle) | .[0:20]`;
const POST_ENGAGER_COUNT = `${ENGAGEMENTS} | length`;
// Hour of day (UTC) of every reaction, for the profile's clock.
const POST_REACTION_HOURS = `[ ${REACTIONS}[] | .at | select(. != null) | fromdateiso8601 | gmtime | .[3] ]
  | group_by(.) | map({ hour: .[0], posts: 0, reactions: length, share: 0 })`;
const POST_TITLE = '(.authorName // "") + ": " + ((.body // "") | .[0:40])';

// ── Profile: a person, their posts and their posts' activity ───────────
// Everything comes from the Posts: their counts, and the engagers and
// reaction hours each post rolls up from its own activity.
const ME = '(.person.handle // "") as $me';
// Links that are not loaded yet arrive as null: skip them.
const POSTS = '((.posts // []) | map(select(. != null)))';
const ENGAGERS = `[ ${POSTS}[] | (.engagers // [])[] | select(.handle != $me) ]`;
const ENGAGEMENT_SUM = `([ ${POSTS}[] | (.engagement // 0) ] | add // 0)`;

const PROFILE_HANDLE = '.person.handle // ""';
const PROFILE_NAME = '.person.name // ""';
const PROFILE_HUE = '.person.hue // 0';
const PROFILE_FOLLOWING = '(.person.followingHandles // []) | length';
const PROFILE_POSTS = `${POSTS} | length`;
const PROFILE_REACTIONS = `[ ${POSTS}[] | (.reactionCount // 0) ] | add // 0`;
const PROFILE_COMMENTS = `[ ${POSTS}[] | (.commentCount // 0) ] | add // 0`;
const PROFILE_ENGAGEMENT = ENGAGEMENT_SUM;
// Reach: people who engaged, counted per post and summed (a person who
// engaged with two posts counts twice).
const REACH = `([ ${POSTS}[] | (.engagerCount // 0) ] | add // 0)`;
const PROFILE_REACH = REACH;
// Influence: everything a person's posts drew, plus five for every person
// who engaged. Sorted on by the "top people" list.
const PROFILE_INFLUENCE = `${ENGAGEMENT_SUM} + 5 * ${REACH}`;
const PROFILE_AVG_ENGAGEMENT = `${POSTS} as $p | if ($p | length) == 0 then 0 else ((${ENGAGEMENT_SUM} / ($p | length) * 10) | round) / 10 end`;
// Momentum: the linear trend of engagement over the last eight posts, read
// off at the next one (FORECAST from the formula library).
const PROFILE_MOMENTUM = `[ ${POSTS}[] | { createdAt, e: (.engagement // 0) } ] | sort_by(.createdAt) | .[-8:] as $p | ($p | length) as $n
  | if $n < 3 then 0 else (FORECAST($n; [ $p[].e ]; [ range($n) ]) | if . < 0 then 0 else . end | ((. * 10) | round) / 10) end`;
// Top friends: the people who engage with this person most, a reaction
// worth one and a comment three.
const PROFILE_TOP_FRIENDS = `${ME}
  | ${ENGAGERS} | group_by(.handle)
  | map({ handle: .[0].handle, name: .[0].name, hue: (.[0].hue // 0),
          reactions: (map(.reactions) | add), comments: (map(.comments) | add) }
        | . + { score: (.reactions + 3 * .comments) })
  | sort_by(-.score, .handle) | .[0:6]
  | [ range(length) as $i | .[$i] + { rank: ($i + 1) } ]`;
const PROFILE_TAGS = `[ ${POSTS}[] | (.tags // [])[] ] | group_by(.) | map({ tag: .[0], count: length })
  | sort_by(-.count, .tag) | (map(.count) | max // 0) as $m
  | map(. + { share: (if $m == 0 then 0 else ((.count / $m * 1000) | round) / 1000 end) })`;
const PROFILE_TOP_TAGS = `${PROFILE_TAGS} | .[0:5]`;
// Hour of day (UTC) of every post and every reaction received.
const HOUR_COUNTS =
  '(group_by(.) | map({ key: (.[0] | tostring), value: length }) | from_entries)';
const PROFILE_HOURS = `([ ${POSTS}[] | .createdAt | select(. != null) | fromdateiso8601 | gmtime | .[3] ] | ${HOUR_COUNTS}) as $ph
  | ([ ${POSTS}[] | (.reactionHours // [])[] ] | group_by(.hour) | map({ key: (.[0].hour | tostring), value: (map(.reactions) | add) }) | from_entries) as $rh
  | [ range(24) as $h | { hour: $h, posts: ($ph[$h | tostring] // 0), reactions: ($rh[$h | tostring] // 0) } ]
  | (map(.posts + .reactions) | max // 0) as $m
  | map(. + { share: (if $m == 0 then 0 else (((.posts + .reactions) / $m * 1000) | round) / 1000 end) })`;
const PROFILE_REACTION_KINDS = `${POSTS} as $posts
  | [ ["like", "likeCount"], ["love", "loveCount"], ["laugh", "laughCount"], ["wow", "wowCount"] ]
  | map(. as [$kind, $field] | { kind: $kind, count: ([ $posts[] | (.[$field] // 0) ] | add // 0) })
  | map(select(.count > 0))
  | (map(.count) | add // 0) as $t
  | map(. + { share: (if $t == 0 then 0 else ((.count / $t * 1000) | round) / 1000 end) }) | sort_by(-.count, .kind)`;
const PROFILE_BEST_POST = `[ ${POSTS}[] | { postId: (.postId // ""), preview: (.preview // ""), engagement: (.engagement // 0), createdAt: (.createdAt // "") } ]
  | sort_by(-.engagement, .createdAt) | .[0] // { postId: "", preview: "", engagement: 0, createdAt: "" }`;
const PROFILE_TITLE = '(.person.name // "") + " · profile"';

// ── Analytics: every profile in the network ────────────────────────────
const PROFILES = '((.profiles // []) | map(select(. != null)))';
const sumOf = (field: string) =>
  `([ ${PROFILES}[] | (.${field} // 0) ] | add // 0)`;
const HOUR_TOTALS = `[ ${PROFILES}[] | (.hours // [])[] ] | group_by(.hour)
  | map({ hour: .[0].hour, posts: (map(.posts) | add), reactions: (map(.reactions) | add) })`;

const NET_PEOPLE = `${PROFILES} | length`;
const NET_POSTS = sumOf('postCount');
const NET_REACTIONS = sumOf('reactionsReceived');
const NET_COMMENTS = sumOf('commentsReceived');
const NET_ENGAGEMENT = sumOf('engagement');
const NET_PER_POST = `${sumOf('engagement')} as $e | ${sumOf('postCount')} as $n | if $n == 0 then 0 else ((($e / $n) * 10) | round) / 10 end`;
const NET_HOURS = `${HOUR_TOTALS} | (map(.posts + .reactions) | max // 0) as $m
  | map(. + { share: (if $m == 0 then 0 else (((.posts + .reactions) / $m * 1000) | round) / 1000 end) })`;
const NET_BUSIEST_HOUR = `${HOUR_TOTALS} | if length == 0 then 0 else (max_by(.posts + .reactions) | .hour) end`;
const NET_TRENDING = `[ ${PROFILES}[] | (.tagCounts // [])[] ] | group_by(.tag)
  | map({ tag: .[0].tag, count: (map(.count) | add) }) | sort_by(-.count, .tag) | .[0:8]
  | (map(.count) | max // 0) as $m
  | map(. + { share: (if $m == 0 then 0 else ((.count / $m * 1000) | round) / 1000 end) })`;
const NET_REACTION_MIX = `[ ${PROFILES}[] | (.reactionKinds // [])[] ] | group_by(.kind)
  | map({ kind: .[0].kind, count: (map(.count) | add) }) | (map(.count) | add // 0) as $t
  | map(. + { share: (if $t == 0 then 0 else ((.count / $t * 1000) | round) / 1000 end) }) | sort_by(-.count, .kind)`;
const NET_TITLE = '"Chorus network"';

// ── Feed ─────────────────────────────────────────────────────────────────
export const FEED_TITLE = '(.viewerHandle // "") + " · feed"';
const FEED_FOLLOWING_LIST = '[ (.followingHandles // [])[] ]';

// ── Bounty: a question with points on it ───────────────────────────────
// Answers and awards are both append-only lists; the first award is the
// one that stands, so two awards racing never overwrite each other.
const BOUNTY_WINNER = '((.awards // [])[0].winner) // ""';
const BOUNTY_WINNER_NAME = '((.awards // [])[0].winnerName) // ""';
const BOUNTY_STATUS =
  'if ((.awards // []) | length) > 0 then "awarded" else "open" end';
const BOUNTY_ANSWERS = '(.answers // []) | length';
const BOUNTY_TITLE = '"Bounty: " + ((.body // "") | .[0:40])';
// END FORMULAS

// Plain jq, plus the formula library for FORECAST.
const calc = (expression: string) =>
  bxl(expression, { libraries: ['core', 'formula'], readableSyntax: false });
const calcRecords = (expression: string, as: any) =>
  bxl(expression, {
    libraries: ['core', 'formula'],
    readableSyntax: false,
    as,
  });

// A computed over linked cards reads its links through the card first. A
// linked card that is not loaded yet reads as null inside the program; going
// through the card's own getter is what starts loading it and makes the field
// recompute when it arrives, instead of keeping a total that left it out.
const overLinks = (compute: (this: any) => unknown, ...links: string[]) =>
  function (this: any) {
    for (let link of links) {
      let value = this[link];
      if (Array.isArray(value)) value.length;
    }
    return compute.call(this);
  };

// ── Records ─────────────────────────────────────────────────────────────

export class Reaction extends FieldDef {
  static displayName = 'Reaction';
  @field actor = contains(StringField);
  @field actorName = contains(StringField);
  @field actorHue = contains(NumberField);
  @field kind = contains(StringField);
  @field at = contains(StringField);
  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <span class='reaction'>{{@model.actorName}} · {{@model.kind}}</span>
      <style scoped>
        .reaction {
          font-size: 13px;
        }
      </style>
    </template>
  };
}

export class Comment extends FieldDef {
  static displayName = 'Comment';
  @field actor = contains(StringField);
  @field actorName = contains(StringField);
  @field actorHue = contains(NumberField);
  @field text = contains(StringField);
  @field at = contains(StringField);
  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <div class='comment'>
        <span class='avatar' style={{avatarStyle @model.actorHue}}>{{initials
            @model.actorName
          }}</span>
        <p><strong>{{@model.actorName}}</strong> {{@model.text}}</p>
      </div>
      <style scoped>
        .comment {
          display: flex;
          gap: 8px;
          align-items: flex-start;
        }
        .avatar {
          flex: none;
          width: 22px;
          height: 22px;
          border-radius: 50%;
          display: grid;
          place-items: center;
          font-size: 9px;
          font-weight: 600;
          background: hsl(var(--hue) 60% 88%);
          color: hsl(var(--hue) 45% 28%);
        }
        p {
          margin: 0;
          font-size: 13px;
          line-height: 1.4;
          color: var(--ch-ink, #1e1a16);
        }
        strong {
          font-weight: 600;
        }
      </style>
    </template>
  };
}

export class FriendEntry extends FieldDef {
  static displayName = 'Friend';
  @field rank = contains(NumberField);
  @field handle = contains(StringField);
  @field name = contains(StringField);
  @field hue = contains(NumberField);
  @field reactions = contains(NumberField);
  @field comments = contains(NumberField);
  @field score = contains(NumberField);
  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <span class='friend'>{{@model.rank}}.
        {{@model.name}}
        ·
        {{@model.score}}</span>
      <style scoped>
        .friend {
          font-size: 13px;
        }
      </style>
    </template>
  };
}

export class TagCount extends FieldDef {
  static displayName = 'Tag Count';
  @field tag = contains(StringField);
  @field count = contains(NumberField);
  @field share = contains(NumberField);
  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <span class='tag'>#{{@model.tag}} {{@model.count}}</span>
      <style scoped>
        .tag {
          font-size: 13px;
        }
      </style>
    </template>
  };
}

export class HourBucket extends FieldDef {
  static displayName = 'Hour';
  @field hour = contains(NumberField);
  @field posts = contains(NumberField);
  @field reactions = contains(NumberField);
  @field share = contains(NumberField);
  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <span class='hour'>{{hourLabel @model.hour}}
        ·
        {{@model.posts}}
        posts ·
        {{@model.reactions}}
        reactions</span>
      <style scoped>
        .hour {
          font-size: 13px;
        }
      </style>
    </template>
  };
}

export class ReactionMix extends FieldDef {
  static displayName = 'Reaction Mix';
  @field kind = contains(StringField);
  @field count = contains(NumberField);
  @field share = contains(NumberField);
  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <span class='mix'>{{@model.kind}} {{percent @model.share}}</span>
      <style scoped>
        .mix {
          font-size: 13px;
        }
      </style>
    </template>
  };
}

export class BestPost extends FieldDef {
  static displayName = 'Best Post';
  @field postId = contains(StringField);
  @field preview = contains(StringField);
  @field engagement = contains(NumberField);
  @field createdAt = contains(StringField);
  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <span class='best'>{{@model.preview}} · {{@model.engagement}}</span>
      <style scoped>
        .best {
          font-size: 13px;
        }
      </style>
    </template>
  };
}

class PostEmbedded extends Component<typeof Post> {
  open = () => this.args.viewCard?.(this.args.model as CardDef, 'isolated');
  @tracked draft = '';
  setDraft = (event: Event) => {
    this.draft = (event.target as HTMLInputElement).value;
  };
  get ops() {
    return operations<typeof Post>(this.args.model as Post, {
      skipIndexWait: true,
    });
  }
  // The viewer's current reaction on this post, as the card holds it.
  @cached get myKinds(): Set<string> {
    let kinds = new Set<string>();
    let kind = currentKind((this.args.model as any)?.reactions, VIEWER.handle);
    if (kind) kinds.add(kind);
    return kinds;
  }
  // ── What the viewer just did, before the card shows it ──────────────
  // An operation answers once the realm has written the post, and the card
  // follows a moment later, when the realm's index event reloads it. Until
  // the card itself shows the change, the pressed button, the moved count
  // and the new comment are drawn here; each gives way to the card the
  // moment the card agrees, so nothing is ever counted twice.
  // The reaction the viewer is waiting on: a kind, or null for taken back.
  @tracked private pendingKind: string | null | undefined;
  @tracked private pendingComments: Array<{ text: string; at: string }> = [];
  @tracked refusal: string | undefined;
  private get liveKind(): string | null | undefined {
    let pending = this.pendingKind;
    if (pending === undefined) return undefined;
    let shown =
      pending === null
        ? this.myKinds.size === 0
        : this.myKinds.has(pending) && this.myKinds.size === 1;
    return shown ? undefined : pending;
  }
  get liveComments(): Array<{ text: string; at: string }> {
    let landed = new Set(
      (((this.args.model as any)?.comments ?? []) as any[])
        .filter((c) => c?.actor === VIEWER.handle)
        .map((c) => c.at),
    );
    return this.pendingComments.filter((c) => !landed.has(c.at));
  }
  mineIs = (kind: string) => {
    let pending = this.liveKind;
    return pending === undefined ? this.myKinds.has(kind) : pending === kind;
  };
  // The card's count, moved by the reaction the card does not show yet.
  count = (kind: string) => {
    let held = ((this.args.model as any)?.[`${kind}Count`] as number) ?? 0;
    let pending = this.liveKind;
    if (pending === undefined) return held;
    return held + (pending === kind ? 1 : 0) - (this.myKinds.has(kind) ? 1 : 0);
  };
  viewerName = VIEWER.name;
  get hasComments(): boolean {
    return Boolean(
      (this.args.model as any)?.recentComments?.length ||
      this.liveComments.length,
    );
  }
  get commentCount(): number {
    return (
      ((this.args.model as any)?.commentCount ?? 0) + this.liveComments.length
    );
  }
  get engagement(): number {
    let model = this.args.model as any;
    let reactions = ['like', 'love', 'laugh', 'wow'].reduce(
      (sum, k) => sum + this.count(k),
      0,
    );
    let held = model?.engagement ?? 0;
    let heldReactions = model?.reactionCount ?? 0;
    return held + (reactions - heldReactions) + 3 * this.liveComments.length;
  }
  private async run(write: () => Promise<unknown>, undo: () => void) {
    this.refusal = undefined;
    try {
      await write();
    } catch (err) {
      undo();
      this.refusal =
        err instanceof OperationsError
          ? (err.detail ?? err.message)
          : String(err);
    }
  }
  postComment = (event: Event) => {
    event.preventDefault();
    let text = this.draft.trim();
    if (!text) return;
    this.draft = '';
    let at = nowIso();
    let pending = { text, at };
    this.pendingComments = [...this.pendingComments, pending];
    void this.run(
      () =>
        this.ops.addComment({
          actor: VIEWER.handle,
          actorName: VIEWER.name,
          actorHue: VIEWER.hue,
          text,
          at,
        }),
      () => {
        this.pendingComments = this.pendingComments.filter(
          (c) => c !== pending,
        );
      },
    );
  };
  react = (kind: string) => {
    let undo = this.mineIs(kind);
    this.pendingKind = undo ? null : kind;
    void this.run(
      () =>
        this.ops.react({
          actor: VIEWER.handle,
          actorName: VIEWER.name,
          actorHue: VIEWER.hue,
          kind: undo ? '' : kind,
          at: nowIso(),
        }),
      () => {
        this.pendingKind = undefined;
      },
    );
  };
  <template>
    <article class='post'>
      <header>
        <span class='avatar' style={{avatarStyle @model.authorHue}}>{{initials
            @model.authorName
          }}</span>
        <div class='who'>
          <strong>{{@model.authorName}}</strong>
          <span>@{{@model.authorHandle}} · {{when @model.createdAt}}</span>
        </div>
        <span class='eng' {{moved this.engagement}}>{{num
            this.engagement
          }}</span>
        <button
          type='button'
          class='open'
          aria-label='Open post'
          title='Open post'
          {{on 'click' this.open}}
        ><ArrowUpRight width='16' height='16' /></button>
      </header>
      <p class='body'>{{@model.body}}</p>
      {{#if @model.tags.length}}
        <ul class='tags'>
          {{#each @model.tags as |tag|}}<li>#{{tag}}</li>{{/each}}
        </ul>
      {{/if}}
      <footer>
        <button
          type='button'
          class='chip like {{if (this.mineIs "like") "mine"}}'
          aria-pressed={{if (this.mineIs 'like') 'true' 'false'}}
          title='Like'
          {{on 'click' (fn this.react 'like')}}
        ><ThumbsUp width='14' height='14' /><b
            {{moved (this.count 'like')}}
          >{{this.count 'like'}}</b></button>
        <button
          type='button'
          class='chip love {{if (this.mineIs "love") "mine"}}'
          aria-pressed={{if (this.mineIs 'love') 'true' 'false'}}
          title='Love'
          {{on 'click' (fn this.react 'love')}}
        ><Heart width='14' height='14' /><b
            {{moved (this.count 'love')}}
          >{{this.count 'love'}}</b></button>
        <button
          type='button'
          class='chip laugh {{if (this.mineIs "laugh") "mine"}}'
          aria-pressed={{if (this.mineIs 'laugh') 'true' 'false'}}
          title='Laugh'
          {{on 'click' (fn this.react 'laugh')}}
        ><Laugh width='14' height='14' /><b
            {{moved (this.count 'laugh')}}
          >{{this.count 'laugh'}}</b></button>
        <button
          type='button'
          class='chip wow {{if (this.mineIs "wow") "mine"}}'
          aria-pressed={{if (this.mineIs 'wow') 'true' 'false'}}
          title='Wow'
          {{on 'click' (fn this.react 'wow')}}
        ><Sparkles width='14' height='14' /><b
            {{moved (this.count 'wow')}}
          >{{this.count 'wow'}}</b></button>
        <button
          type='button'
          class='chip talk'
          title='Open to read the comments'
          {{on 'click' this.open}}
        ><MessageCircle width='14' height='14' /><b
            {{moved this.commentCount}}
          >{{this.commentCount}}</b></button>
      </footer>
      {{#if this.hasComments}}
        <div class='recent'>
          {{#each @fields.recentComments as |RecentComment|}}<RecentComment
            />{{/each}}
          {{#each this.liveComments as |c|}}
            <div class='comment sending'>
              <span class='avatar' style={{avatarStyle VIEWER.hue}}>{{initials
                  VIEWER.name
                }}</span>
              <p><strong>{{this.viewerName}}</strong> {{c.text}}</p>
            </div>
          {{/each}}
        </div>
      {{/if}}
      {{#if this.refusal}}<p
          class='refusal'
          role='alert'
        >{{this.refusal}}</p>{{/if}}
      <form class='reply' {{on 'submit' this.postComment}}>
        <span class='me' style={{avatarStyle VIEWER.hue}}>{{initials
            VIEWER.name
          }}</span>
        <input
          type='text'
          aria-label='Write a comment'
          placeholder='Comment as {{VIEWER.name}}…'
          value={{this.draft}}
          {{on 'input' this.setDraft}}
        />
        <button
          type='submit'
          disabled={{if this.draft false true}}
        >Post</button>
      </form>
    </article>
    <style scoped>
      .post {
        box-sizing: border-box;
        background: var(--ch-card, #fffdf9);
        border: 1px solid var(--ch-rule, #e8dfd2);
        border-radius: var(--ch-radius, 16px);
        padding: 16px 18px 14px;
        color: var(--ch-ink, #1e1a16);
        font-family: var(--ch-sans, 'Inter', system-ui, sans-serif);
      }
      header {
        display: flex;
        gap: 10px;
        align-items: center;
      }
      .avatar {
        flex: none;
        width: 38px;
        height: 38px;
        border-radius: 50%;
        display: grid;
        place-items: center;
        font-size: 13px;
        font-weight: 600;
        background: hsl(var(--hue) 62% 88%);
        color: hsl(var(--hue) 45% 27%);
        box-shadow:
          0 0 0 2px var(--ch-card, #fffdf9),
          0 0 0 3px hsl(var(--hue) 55% 70%);
      }
      .who {
        display: flex;
        flex-direction: column;
        min-width: 0;
        line-height: 1.25;
      }
      .who strong {
        font-size: 15px;
        font-weight: 600;
      }
      .who span {
        font-size: 12.5px;
        color: var(--ch-soft, #6d655b);
      }
      .eng {
        margin-left: auto;
        margin-right: 6px;
        font-family: var(--ch-serif, 'Fraunces', Georgia, serif);
        font-size: 22px;
        font-weight: 500;
        font-variant-numeric: tabular-nums;
        color: var(--ch-accent, #e0533d);
        border-radius: 6px;
        padding: 0 5px;
      }
      .body {
        margin: 12px 0 8px;
        font-size: 16px;
        line-height: 1.5;
      }
      .tags {
        display: flex;
        flex-wrap: wrap;
        gap: 6px;
        margin: 0 0 10px;
        padding: 0;
        list-style: none;
      }
      .tags li {
        font-size: 12px;
        color: var(--ch-teal, #1f6e6a);
        background: var(--ch-teal-soft, #e1efec);
        padding: 2px 8px;
        border-radius: 999px;
      }
      footer {
        display: flex;
        gap: 6px;
        flex-wrap: wrap;
        border-top: 1px solid var(--ch-rule, #e8dfd2);
        padding-top: 10px;
      }
      .chip {
        display: inline-flex;
        align-items: center;
        gap: 5px;
        font: inherit;
        font-size: 12.5px;
        cursor: pointer;
        padding: 3px 9px;
        border-radius: 999px;
        border: 1px solid transparent;
        background: var(--ch-paper, #f7f2ea);
        color: var(--ch-soft, #6d655b);
        transition:
          transform 0.12s ease,
          background 0.12s ease,
          border-color 0.12s ease;
      }
      .chip:hover {
        background: #efe6d8;
      }
      .chip:active {
        transform: scale(0.94);
      }
      .chip:focus-visible,
      .open:focus-visible {
        outline: 2px solid var(--ch-teal, #1f6e6a);
        outline-offset: 2px;
      }
      .chip.mine {
        background: #fff;
        border-color: currentColor;
        box-shadow: 0 1px 0 rgba(0, 0, 0, 0.04);
      }
      .open {
        flex: none;
        display: grid;
        place-items: center;
        width: 30px;
        height: 30px;
        padding: 0;
        cursor: pointer;
        border-radius: 50%;
        border: 1px solid var(--ch-rule, #e8dfd2);
        background: var(--ch-card, #fffdf9);
        color: var(--ch-soft, #6d655b);
      }
      .open:hover {
        color: var(--ch-ink, #1e1a16);
        border-color: var(--ch-soft, #6d655b);
      }
      .chip b {
        font-weight: 600;
        font-variant-numeric: tabular-nums;
        color: var(--ch-ink, #1e1a16);
        border-radius: 4px;
      }
      .chip.love {
        color: var(--ch-accent, #e0533d);
      }
      .chip.laugh {
        color: #c98a12;
      }
      .chip.wow {
        color: #7a5bd1;
      }
      .chip.like {
        color: var(--ch-teal, #1f6e6a);
      }
      .recent {
        display: flex;
        flex-direction: column;
        gap: 6px;
        margin-top: 10px;
        padding-top: 10px;
        border-top: 1px dashed var(--ch-rule, #e8dfd2);
      }
      /* The viewer's own comment until the card shows it: the same row the
         card renders it as, a shade lighter, so the post does not change
         shape when the card's version takes its place. */
      .recent .comment {
        display: flex;
        gap: 8px;
        align-items: flex-start;
      }
      .recent .comment .avatar {
        flex: none;
        width: 22px;
        height: 22px;
        border-radius: 50%;
        display: grid;
        place-items: center;
        font-size: 9px;
        font-weight: 600;
        background: hsl(var(--hue) 60% 88%);
        color: hsl(var(--hue) 45% 28%);
      }
      .recent .comment p {
        margin: 0;
        font-size: 13px;
        line-height: 1.4;
        color: var(--ch-ink, #1e1a16);
      }
      .recent .comment strong {
        font-weight: 600;
      }
      .recent .sending {
        opacity: 0.62;
      }
      .refusal {
        margin: 8px 0 0;
        font-size: 12.5px;
        color: var(--ch-accent, #e0533d);
      }
      .reply {
        display: flex;
        gap: 8px;
        align-items: center;
        margin-top: 10px;
      }
      .reply .me {
        flex: none;
        width: 24px;
        height: 24px;
        border-radius: 50%;
        display: grid;
        place-items: center;
        font-size: 9.5px;
        font-weight: 600;
        background: hsl(var(--hue) 62% 88%);
        color: hsl(var(--hue) 45% 27%);
      }
      .reply input {
        flex: 1;
        min-width: 0;
        font: inherit;
        font-size: 13px;
        padding: 6px 12px;
        border-radius: 999px;
        border: 1px solid var(--ch-rule, #e8dfd2);
        background: var(--ch-paper, #f7f2ea);
        color: var(--ch-ink, #1e1a16);
      }
      .reply input:focus {
        outline: 2px solid var(--ch-teal, #1f6e6a);
        outline-offset: 1px;
        background: #fff;
      }
      .reply button {
        font: inherit;
        font-size: 12.5px;
        font-weight: 600;
        padding: 6px 12px;
        border-radius: 999px;
        border: 0;
        cursor: pointer;
        background: var(--ch-accent, #e0533d);
        color: #fff;
      }
      .reply button:disabled {
        opacity: 0.35;
        cursor: default;
      }
      .flash {
        animation: ch-flash 1.4s ease-out;
      }
      @keyframes ch-flash {
        0% {
          background: var(--ch-butter, #f2c45a);
        }
        100% {
          background: transparent;
        }
      }
      @media (prefers-reduced-motion: reduce) {
        .flash {
          animation: none;
        }
      }
    </style>
  </template>
}

// ── Post ────────────────────────────────────────────────────────────────

export class Post extends CardDef {
  static displayName = 'Post';
  static icon = MessageCircle;
  @field postId = contains(StringField);
  @field network = contains(StringField);
  @field authorHandle = contains(StringField);
  @field authorName = contains(StringField);
  @field authorHue = contains(NumberField);
  @field body = contains(StringField);
  @field createdAt = contains(StringField);
  // Every reaction click (a log; see REACTIONS) and every comment, kept on
  // the post itself.
  @field reactions = containsMany(Reaction);
  @field comments = containsMany(Comment);
  @field tags = containsMany(StringField, { computeVia: calc(POST_TAGS) });
  @field reactionCount = contains(NumberField, {
    computeVia: calc(POST_REACTIONS),
  });
  @field likeCount = contains(NumberField, {
    computeVia: calc(postKind('like')),
  });
  @field loveCount = contains(NumberField, {
    computeVia: calc(postKind('love')),
  });
  @field laughCount = contains(NumberField, {
    computeVia: calc(postKind('laugh')),
  });
  @field wowCount = contains(NumberField, {
    computeVia: calc(postKind('wow')),
  });
  @field commentCount = contains(NumberField, {
    computeVia: calc(POST_COMMENTS),
  });
  @field engagement = contains(NumberField, {
    computeVia: calc(POST_ENGAGEMENT),
  });
  @field topReaction = contains(StringField, {
    computeVia: calc(POST_TOP_REACTION),
  });
  @field lastActivityAt = contains(StringField, {
    computeVia: calc(POST_LAST_ACTIVITY),
  });
  @field preview = contains(StringField, { computeVia: calc(POST_PREVIEW) });
  @field engagedBy = containsMany(StringField, {
    computeVia: calc(POST_ENGAGED_BY),
  });
  @field recentComments = containsMany(Comment, {
    computeVia: calcRecords(POST_RECENT_COMMENTS, Comment),
  });
  @field engagers = containsMany(FriendEntry, {
    computeVia: calcRecords(POST_ENGAGERS, FriendEntry),
  });
  @field engagerCount = contains(NumberField, {
    computeVia: calc(POST_ENGAGER_COUNT),
  });
  @field reactionHours = containsMany(HourBucket, {
    computeVia: calcRecords(POST_REACTION_HOURS, HourBucket),
  });
  @field cardTitle = contains(StringField, { computeVia: calc(POST_TITLE) });

  // ── Operations: how the app writes a post ──────────────────────────────
  // Reactions and comments go through the realm as declared operations, not
  // as a save of the whole post, so two people reacting at once compose
  // instead of one overwriting the other. Who is acting is the demo persona,
  // passed as data: `actor()` would be the signed-in Matrix account.
  //
  // A comment is an append into the stored list, made without assembling
  // the post.
  @operation static addComment = {
    base: 'appendContainsMany',
    field: 'comments',
    params: {
      actor: StringField,
      actorName: StringField,
      actorHue: NumberField,
      text: StringField,
      at: StringField,
    },
    item: {
      actor: params('actor'),
      actorName: params('actorName'),
      actorHue: params('actorHue'),
      text: params('text'),
      at: params('at'),
    },
  } satisfies OperationDeclaration;

  // A reaction is an append too: the list is a log of clicks, and a person's
  // current reaction is their last entry. Taking one back appends an entry
  // with an empty kind. Appends compose, so two people reacting at
  // once never overwrite each other, and no program runs on the realm.
  @operation static react = {
    base: 'appendContainsMany',
    field: 'reactions',
    params: {
      actor: StringField,
      actorName: StringField,
      actorHue: NumberField,
      kind: StringField,
      at: StringField,
    },
    item: {
      actor: params('actor'),
      actorName: params('actorName'),
      actorHue: params('actorHue'),
      kind: params('kind'),
      at: params('at'),
    },
  } satisfies OperationDeclaration;

  static embedded = PostEmbedded;

  static fitted = class Fitted extends Component<typeof this> {
    open = () => this.args.viewCard?.(this.args.model as CardDef, 'isolated');
    <template>
      <button
        type='button'
        class='tile'
        aria-label='Open post'
        {{on 'click' this.open}}
      >
        <div class='top'>
          <span class='avatar' style={{avatarStyle @model.authorHue}}>{{initials
              @model.authorName
            }}</span>
          <span class='name'>{{@model.authorName}}</span>
          <span class='eng' {{moved @model.engagement}}>{{num
              @model.engagement
            }}</span>
        </div>
        <p class='preview'>{{@model.preview}}</p>
        <div class='meta'>
          <span><Heart width='12' height='12' /> {{@model.reactionCount}}</span>
          <span><MessageCircle width='12' height='12' />
            {{@model.commentCount}}</span>
        </div>
      </button>
      <style scoped>
        .tile {
          width: 100%;
          border: 0;
          font: inherit;
          text-align: left;
          cursor: pointer;
          box-sizing: border-box;
          height: 100%;
          overflow: hidden;
          display: grid;
          grid-template-rows: auto minmax(0, 1fr) auto;
          gap: 6px;
          padding: 10px 12px;
          background: var(--ch-card, #fffdf9);
          color: var(--ch-ink, #1e1a16);
          font-family: var(--ch-sans, 'Inter', system-ui, sans-serif);
        }
        .top {
          display: flex;
          align-items: center;
          gap: 8px;
          min-width: 0;
        }
        .avatar {
          flex: none;
          width: 24px;
          height: 24px;
          border-radius: 50%;
          display: grid;
          place-items: center;
          font-size: 10px;
          font-weight: 600;
          background: hsl(var(--hue) 62% 88%);
          color: hsl(var(--hue) 45% 27%);
        }
        .name {
          font-size: 13px;
          font-weight: 600;
          white-space: nowrap;
          overflow: hidden;
          text-overflow: ellipsis;
        }
        .eng {
          margin-left: auto;
          font-family: var(--ch-serif, 'Fraunces', Georgia, serif);
          font-size: 20px;
          color: var(--ch-accent, #e0533d);
          border-radius: 4px;
        }
        .preview {
          margin: 0;
          font-size: 13px;
          line-height: 1.4;
          color: var(--ch-soft, #6d655b);
          overflow: hidden;
          display: -webkit-box;
          -webkit-line-clamp: 3;
          -webkit-box-orient: vertical;
        }
        .meta {
          display: flex;
          gap: 12px;
          font-size: 12px;
          color: var(--ch-faint, #a59b8e);
        }
        .meta span {
          display: inline-flex;
          align-items: center;
          gap: 4px;
        }
        .flash {
          animation: ch-flash 1.4s ease-out;
        }
        @keyframes ch-flash {
          0% {
            background: var(--ch-butter, #f2c45a);
          }
          100% {
            background: transparent;
          }
        }
      </style>
    </template>
  };

  static isolated = class Isolated extends Component<typeof this> {
    // Every comment, newest first.
    get comments() {
      return [
        ...(((this.args.model as any)?.comments ?? []) as any[]),
      ].reverse();
    }
    <template>
      <article class='page'>
        <header>
          <span class='avatar' style={{avatarStyle @model.authorHue}}>{{initials
              @model.authorName
            }}</span>
          <div>
            <h1>{{@model.authorName}}</h1>
            <p class='sub'>@{{@model.authorHandle}}
              ·
              {{when @model.createdAt}}
              · last activity
              {{when @model.lastActivityAt}}</p>
          </div>
          <span class={{stateClass @model @context}}>{{stateLabel
              @model
              @context
            }}</span>
        </header>
        <p class='body'>{{@model.body}}</p>
        <div class='stats'>
          <div><span class='big' {{moved @model.engagement}}>{{num
                @model.engagement
              }}</span><span>engagement</span></div>
          <div><span class='big'>{{@model.reactionCount}}</span><span
            >reactions</span></div>
          <div><span class='big'>{{@model.commentCount}}</span><span
            >comments</span></div>
          <div><span class='big small'>{{if
                @model.topReaction
                @model.topReaction
                '—'
              }}</span><span>most given</span></div>
        </div>
        <section>
          <h2>Comments</h2>
          <div class='comments'>
            {{#each this.comments as |c|}}
              <div class='comment'>
                <span
                  class='avatar mini'
                  style={{avatarStyle c.actorHue}}
                >{{initials c.actorName}}</span>
                <p><strong>{{c.actorName}}</strong>
                  {{c.text}}
                  <time>{{when c.at}}</time></p>
              </div>
            {{else}}
              <p class='empty'>No comments yet.</p>
            {{/each}}
          </div>
        </section>
      </article>
      <style scoped>
        .page {
          max-width: 720px;
          margin: 0 auto;
          padding: 32px 28px 48px;
          color: var(--ch-ink, #1e1a16);
          font-family: var(--ch-sans, 'Inter', system-ui, sans-serif);
        }
        header {
          display: flex;
          gap: 14px;
          align-items: center;
        }
        .avatar {
          width: 56px;
          height: 56px;
          border-radius: 50%;
          display: grid;
          place-items: center;
          font-size: 18px;
          font-weight: 600;
          background: hsl(var(--hue) 62% 88%);
          color: hsl(var(--hue) 45% 27%);
        }
        h1 {
          margin: 0;
          font-family: var(--ch-serif, 'Fraunces', Georgia, serif);
          font-weight: 500;
          font-size: 26px;
        }
        .sub {
          margin: 2px 0 0;
          color: var(--ch-soft, #6d655b);
          font-size: 13px;
        }
        .state {
          margin-left: auto;
          font-size: 11px;
          letter-spacing: 0.08em;
          text-transform: uppercase;
          padding: 2px 8px;
          border-radius: 999px;
        }
        .state.live {
          background: var(--ch-teal-soft, #e1efec);
          color: var(--ch-teal, #1f6e6a);
        }
        .state.pending {
          background: #fbf0d4;
          color: #9a6b00;
        }
        .body {
          font-family: var(--ch-serif, 'Fraunces', Georgia, serif);
          font-size: 24px;
          line-height: 1.45;
          margin: 26px 0;
        }
        .stats {
          display: grid;
          grid-template-columns: repeat(4, 1fr);
          gap: 12px;
          margin-bottom: 28px;
        }
        .stats div {
          display: flex;
          flex-direction: column;
          background: var(--ch-card, #fffdf9);
          border: 1px solid var(--ch-rule, #e8dfd2);
          border-radius: 14px;
          padding: 12px 14px;
        }
        .stats span:last-child {
          color: var(--ch-soft, #6d655b);
          font-size: 12px;
          text-transform: uppercase;
          letter-spacing: 0.06em;
        }
        .big {
          font-family: var(--ch-serif, 'Fraunces', Georgia, serif);
          font-size: 30px;
          color: var(--ch-accent, #e0533d);
          border-radius: 6px;
        }
        .big.small {
          font-size: 20px;
          color: var(--ch-ink, #1e1a16);
          text-transform: capitalize;
        }
        h2 {
          font-size: 12px;
          letter-spacing: 0.1em;
          text-transform: uppercase;
          color: var(--ch-soft, #6d655b);
          margin: 24px 0 10px;
        }
        .comments {
          display: flex;
          flex-direction: column;
          gap: 10px;
        }
        .comment {
          display: flex;
          gap: 8px;
          align-items: flex-start;
        }
        .avatar.mini {
          flex: none;
          width: 22px;
          height: 22px;
          font-size: 9px;
          background: hsl(var(--hue) 60% 88%);
          color: hsl(var(--hue) 45% 28%);
        }
        .comment p {
          margin: 0;
          font-size: 13px;
          line-height: 1.4;
        }
        .comment strong {
          font-weight: 600;
        }
        .comment time {
          color: var(--ch-faint, #a59b8e);
          font-size: 11px;
          margin-left: 4px;
        }
        .empty {
          color: var(--ch-faint, #a59b8e);
        }
        .flash {
          animation: ch-flash 1.4s ease-out;
        }
        @keyframes ch-flash {
          0% {
            background: var(--ch-butter, #f2c45a);
          }
          100% {
            background: transparent;
          }
        }
      </style>
    </template>
  };
}

// ── Bounty ──────────────────────────────────────────────────────────────

export class Award extends FieldDef {
  static displayName = 'Award';
  @field winner = contains(StringField);
  @field winnerName = contains(StringField);
  @field at = contains(StringField);
}

class BountyEmbedded extends Component<typeof Bounty> {
  open = () => this.args.viewCard?.(this.args.model as CardDef, 'isolated');
  @tracked draft = '';
  setDraft = (event: Event) => {
    this.draft = (event.target as HTMLInputElement).value;
  };
  get ops() {
    return operations<typeof Bounty>(this.args.model as Bounty, {
      skipIndexWait: true,
    });
  }
  get model(): any {
    return this.args.model as any;
  }
  get isMine(): boolean {
    return this.model?.authorHandle === VIEWER.handle;
  }
  // Drawn here the moment the viewer acts; each gives way once the card
  // shows it (same pattern as a post's comments).
  @tracked private pendingAnswers: Array<{ text: string; at: string }> = [];
  @tracked private pendingWinner: { handle: string; name: string } | undefined;
  @tracked refusal: string | undefined;
  get liveAnswers() {
    let landed = new Set(
      ((this.model?.answers ?? []) as any[])
        .filter((a) => a?.actor === VIEWER.handle)
        .map((a) => a.at),
    );
    return this.pendingAnswers.filter((a) => !landed.has(a.at));
  }
  get winner(): string {
    return this.model?.winner || this.pendingWinner?.handle || '';
  }
  get winnerName(): string {
    return this.model?.winnerName || this.pendingWinner?.name || '';
  }
  get isOpen(): boolean {
    return !this.winner;
  }
  get answerCount(): number {
    return (this.model?.answerCount ?? 0) + this.liveAnswers.length;
  }
  get canAnswer(): boolean {
    return this.isOpen && !this.isMine;
  }
  get canAward(): boolean {
    return this.isOpen && this.isMine;
  }
  isWinner = (handle: string) => handle === this.winner;
  private async run(write: () => Promise<unknown>, undo: () => void) {
    this.refusal = undefined;
    try {
      await write();
    } catch (err) {
      undo();
      this.refusal =
        err instanceof OperationsError
          ? (err.detail ?? err.message)
          : String(err);
    }
  }
  postAnswer = (event: Event) => {
    event.preventDefault();
    let text = this.draft.trim();
    if (!text) return;
    this.draft = '';
    let pending = { text, at: nowIso() };
    this.pendingAnswers = [...this.pendingAnswers, pending];
    void this.run(
      () =>
        this.ops.answer({
          actor: VIEWER.handle,
          actorName: VIEWER.name,
          actorHue: VIEWER.hue,
          text,
          at: pending.at,
        }),
      () => {
        this.pendingAnswers = this.pendingAnswers.filter((a) => a !== pending);
      },
    );
  };
  award = (handle: string, name: string) => {
    if (!this.canAward) return;
    this.pendingWinner = { handle, name };
    void this.run(
      () => this.ops.award({ winner: handle, winnerName: name, at: nowIso() }),
      () => {
        this.pendingWinner = undefined;
      },
    );
  };
  <template>
    <article class='bounty {{if this.isOpen "open" "done"}}'>
      <header>
        <span class='avatar' style={{avatarStyle @model.authorHue}}>{{initials
            @model.authorName
          }}</span>
        <div class='who'>
          <strong>{{@model.authorName}}</strong>
          <span>@{{@model.authorHandle}} · {{when @model.createdAt}}</span>
        </div>
        <span class='reward' title='Points to the best answer'><Trophy
            width='16'
            height='16'
          />{{num @model.reward}}<small>pts</small></span>
        <button
          type='button'
          class='go'
          aria-label='Open bounty'
          title='Open bounty'
          {{on 'click' this.open}}
        ><ArrowUpRight width='16' height='16' /></button>
      </header>
      <p class='body'>{{@model.body}}</p>
      <div class='bar'>
        {{#if this.isOpen}}
          <span class='pill open'>Open</span>
        {{else}}
          <span class='pill won'>Awarded to {{this.winnerName}}</span>
        {{/if}}
        <span class='count'><MessageCircle width='13' height='13' /><b
            {{moved this.answerCount}}
          >{{this.answerCount}}</b>
          answers</span>
      </div>
      {{#if this.answerCount}}
        <ul class='answers'>
          {{#each @model.answers as |a|}}
            <li class={{if (this.isWinner a.actor) 'win'}}>
              <span
                class='avatar mini'
                style={{avatarStyle a.actorHue}}
              >{{initials a.actorName}}</span>
              <p><strong>{{a.actorName}}</strong> {{a.text}}</p>
              {{#if (this.isWinner a.actor)}}
                <span class='badge'><Trophy width='12' height='12' />
                  +{{num @model.reward}}</span>
              {{else if this.canAward}}
                <button
                  type='button'
                  class='give'
                  {{on 'click' (fn this.award a.actor a.actorName)}}
                >Award</button>
              {{/if}}
            </li>
          {{/each}}
          {{#each this.liveAnswers as |a|}}
            <li class='sending'>
              <span
                class='avatar mini'
                style={{avatarStyle VIEWER.hue}}
              >{{initials VIEWER.name}}</span>
              <p><strong>{{VIEWER.name}}</strong> {{a.text}}</p>
            </li>
          {{/each}}
        </ul>
      {{/if}}
      {{#if this.refusal}}<p
          class='refusal'
          role='alert'
        >{{this.refusal}}</p>{{/if}}
      {{#if this.canAnswer}}
        <form class='reply' {{on 'submit' this.postAnswer}}>
          <span class='me' style={{avatarStyle VIEWER.hue}}>{{initials
              VIEWER.name
            }}</span>
          <input
            type='text'
            aria-label='Write an answer'
            placeholder='Answer as {{VIEWER.name}}…'
            value={{this.draft}}
            {{on 'input' this.setDraft}}
          />
          <button
            type='submit'
            disabled={{if this.draft false true}}
          >Answer</button>
        </form>
      {{else if this.canAward}}
        <p class='hint'>Your bounty: award the answer that helped.</p>
      {{/if}}
    </article>
    <style scoped>
      .bounty {
        box-sizing: border-box;
        max-width: 720px;
        margin: 0 auto;
        padding: 16px 18px 14px;
        background: var(--ch-card, #fffdf9);
        color: var(--ch-ink, #1e1a16);
        border: 1px solid var(--ch-rule, #e8dfd2);
        border-left: 4px solid var(--ch-butter, #f2c45a);
        border-radius: var(--ch-radius, 16px);
        font-family: var(--ch-sans, 'Inter', system-ui, sans-serif);
      }
      .bounty.done {
        border-left-color: var(--ch-teal, #1f6e6a);
      }
      header {
        display: flex;
        gap: 10px;
        align-items: center;
      }
      .avatar {
        flex: none;
        width: 38px;
        height: 38px;
        border-radius: 50%;
        display: grid;
        place-items: center;
        font-size: 13px;
        font-weight: 600;
        background: hsl(var(--hue) 62% 88%);
        color: hsl(var(--hue) 45% 27%);
      }
      .avatar.mini {
        width: 22px;
        height: 22px;
        font-size: 9px;
      }
      .who {
        display: flex;
        flex-direction: column;
        min-width: 0;
        line-height: 1.25;
      }
      .who strong {
        font-size: 15px;
        font-weight: 600;
      }
      .who span {
        font-size: 12.5px;
        color: var(--ch-soft, #6d655b);
      }
      .reward {
        margin-left: auto;
        display: inline-flex;
        align-items: baseline;
        gap: 4px;
        font-family: var(--ch-serif, 'Fraunces', Georgia, serif);
        font-size: 24px;
        color: var(--ch-accent, #e0533d);
        font-variant-numeric: tabular-nums;
      }
      .reward svg {
        align-self: center;
        color: #c98a12;
      }
      .reward small {
        font-family: var(--ch-sans, 'Inter', system-ui, sans-serif);
        font-size: 11px;
        color: var(--ch-soft, #6d655b);
      }
      .go {
        flex: none;
        display: grid;
        place-items: center;
        width: 30px;
        height: 30px;
        padding: 0;
        cursor: pointer;
        border-radius: 50%;
        border: 1px solid var(--ch-rule, #e8dfd2);
        background: var(--ch-card, #fffdf9);
        color: var(--ch-soft, #6d655b);
      }
      .body {
        margin: 12px 0 10px;
        font-size: 16px;
        line-height: 1.5;
      }
      .bar {
        display: flex;
        align-items: center;
        gap: 10px;
        border-top: 1px solid var(--ch-rule, #e8dfd2);
        padding-top: 10px;
      }
      .pill {
        font-size: 11px;
        letter-spacing: 0.08em;
        text-transform: uppercase;
        padding: 2px 8px;
        border-radius: 999px;
        font-weight: 600;
      }
      .pill.open {
        background: #fbf0d4;
        color: #9a6b00;
      }
      .pill.won {
        background: var(--ch-teal-soft, #e1efec);
        color: var(--ch-teal, #1f6e6a);
        text-transform: none;
        letter-spacing: 0;
      }
      .count {
        display: inline-flex;
        align-items: center;
        gap: 4px;
        font-size: 12.5px;
        color: var(--ch-soft, #6d655b);
      }
      .count b {
        color: var(--ch-ink, #1e1a16);
        font-variant-numeric: tabular-nums;
        border-radius: 4px;
      }
      .answers {
        list-style: none;
        margin: 10px 0 0;
        padding: 10px 0 0;
        border-top: 1px dashed var(--ch-rule, #e8dfd2);
        display: flex;
        flex-direction: column;
        gap: 8px;
      }
      .answers li {
        display: flex;
        gap: 8px;
        align-items: flex-start;
        padding: 4px 6px;
        border-radius: 10px;
      }
      .answers li.win {
        background: var(--ch-teal-soft, #e1efec);
      }
      .answers li.sending {
        opacity: 0.62;
      }
      .answers p {
        flex: 1;
        margin: 0;
        font-size: 13px;
        line-height: 1.4;
      }
      .answers strong {
        font-weight: 600;
      }
      .badge {
        flex: none;
        display: inline-flex;
        align-items: center;
        gap: 3px;
        font-size: 12px;
        font-weight: 600;
        color: var(--ch-teal, #1f6e6a);
      }
      .give {
        flex: none;
        font: inherit;
        font-size: 12px;
        font-weight: 600;
        padding: 3px 10px;
        border-radius: 999px;
        cursor: pointer;
        border: 1px solid var(--ch-teal, #1f6e6a);
        background: var(--ch-card, #fffdf9);
        color: var(--ch-teal, #1f6e6a);
      }
      .give:hover {
        background: var(--ch-teal, #1f6e6a);
        color: #fff;
      }
      .give:focus-visible,
      .go:focus-visible {
        outline: 2px solid var(--ch-teal, #1f6e6a);
        outline-offset: 2px;
      }
      .hint {
        margin: 10px 0 0;
        font-size: 12.5px;
        color: var(--ch-soft, #6d655b);
      }
      .refusal {
        margin: 8px 0 0;
        font-size: 12.5px;
        color: var(--ch-accent, #e0533d);
      }
      .reply {
        display: flex;
        gap: 8px;
        align-items: center;
        margin-top: 10px;
      }
      .reply .me {
        flex: none;
        width: 24px;
        height: 24px;
        border-radius: 50%;
        display: grid;
        place-items: center;
        font-size: 9.5px;
        font-weight: 600;
        background: hsl(var(--hue) 62% 88%);
        color: hsl(var(--hue) 45% 27%);
      }
      .reply input {
        flex: 1;
        min-width: 0;
        font: inherit;
        font-size: 13px;
        padding: 6px 12px;
        border-radius: 999px;
        border: 1px solid var(--ch-rule, #e8dfd2);
        background: var(--ch-paper, #f7f2ea);
        color: var(--ch-ink, #1e1a16);
      }
      .reply input:focus {
        outline: 2px solid var(--ch-teal, #1f6e6a);
        outline-offset: 1px;
        background: #fff;
      }
      .reply button {
        font: inherit;
        font-size: 12.5px;
        font-weight: 600;
        padding: 6px 12px;
        border-radius: 999px;
        border: 0;
        cursor: pointer;
        background: var(--ch-accent, #e0533d);
        color: #fff;
      }
      .reply button:disabled {
        opacity: 0.35;
        cursor: default;
      }
      .flash {
        animation: ch-flash 1.4s ease-out;
      }
      @keyframes ch-flash {
        0% {
          background: var(--ch-butter, #f2c45a);
        }
        100% {
          background: transparent;
        }
      }
      @media (prefers-reduced-motion: reduce) {
        .flash {
          animation: none;
        }
      }
    </style>
  </template>
}

export class Bounty extends CardDef {
  static displayName = 'Bounty';
  static icon = Trophy;
  @field network = contains(StringField);
  @field authorHandle = contains(StringField);
  @field authorName = contains(StringField);
  @field authorHue = contains(NumberField);
  @field body = contains(StringField);
  @field reward = contains(NumberField);
  @field createdAt = contains(StringField);
  @field answers = containsMany(Comment);
  @field awards = containsMany(Award);
  @field tags = containsMany(StringField, { computeVia: calc(POST_TAGS) });
  @field answerCount = contains(NumberField, {
    computeVia: calc(BOUNTY_ANSWERS),
  });
  @field status = contains(StringField, { computeVia: calc(BOUNTY_STATUS) });
  @field winner = contains(StringField, { computeVia: calc(BOUNTY_WINNER) });
  @field winnerName = contains(StringField, {
    computeVia: calc(BOUNTY_WINNER_NAME),
  });
  @field cardTitle = contains(StringField, { computeVia: calc(BOUNTY_TITLE) });

  // Both writes are appends, never transforms. Who acts is the demo
  // persona; the template only offers Award to the bounty's author.
  // ponytail: author check is UI-only; gate `award` with a realm policy
  // (actor() == authorHandle) once Chorus has real sign-in.
  @operation static answer = {
    base: 'appendContainsMany',
    field: 'answers',
    params: {
      actor: StringField,
      actorName: StringField,
      actorHue: NumberField,
      text: StringField,
      at: StringField,
    },
    item: {
      actor: params('actor'),
      actorName: params('actorName'),
      actorHue: params('actorHue'),
      text: params('text'),
      at: params('at'),
    },
  } satisfies OperationDeclaration;

  @operation static award = {
    base: 'appendContainsMany',
    field: 'awards',
    params: { winner: StringField, winnerName: StringField, at: StringField },
    item: {
      winner: params('winner'),
      winnerName: params('winnerName'),
      at: params('at'),
    },
  } satisfies OperationDeclaration;

  static embedded = BountyEmbedded;
  static isolated = BountyEmbedded;
}

// ── Person ──────────────────────────────────────────────────────────────

export class Person extends CardDef {
  static displayName = 'Person';
  static icon = UserRound;
  @field handle = contains(StringField);
  @field name = contains(StringField);
  @field bio = contains(StringField);
  @field location = contains(StringField);
  @field community = contains(StringField);
  @field hue = contains(NumberField);
  @field joinedAt = contains(StringField);
  @field network = contains(StringField);
  @field followingHandles = containsMany(StringField);
  // A view: this person's posts, newest first, read at request time.
  @field posts = linksToMany(Post, {
    query: {
      filter: { eq: { authorHandle: '$this.handle' } },
      sort: [{ by: 'createdAt', direction: 'desc' }],
      page: { size: 20 },
      realm: '$REALM',
    },
  });
  @field cardTitle = contains(StringField, { computeVia: calc('.name // ""') });

  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <div class='person'>
        <span class='avatar' style={{avatarStyle @model.hue}}>{{initials
            @model.name
          }}</span>
        <div class='who'>
          <strong>{{@model.name}}</strong>
          <span>@{{@model.handle}} · {{@model.location}}</span>
          <p>{{@model.bio}}</p>
        </div>
      </div>
      <style scoped>
        .person {
          display: flex;
          gap: 12px;
          align-items: flex-start;
          padding: 12px 14px;
          background: var(--ch-card, #fffdf9);
          color: var(--ch-ink, #1e1a16);
          font-family: var(--ch-sans, 'Inter', system-ui, sans-serif);
        }
        .avatar {
          flex: none;
          width: 40px;
          height: 40px;
          border-radius: 50%;
          display: grid;
          place-items: center;
          font-size: 14px;
          font-weight: 600;
          background: hsl(var(--hue) 62% 88%);
          color: hsl(var(--hue) 45% 27%);
        }
        .who {
          display: flex;
          flex-direction: column;
          min-width: 0;
        }
        strong {
          font-size: 15px;
          font-weight: 600;
        }
        span {
          font-size: 12.5px;
          color: var(--ch-soft, #6d655b);
        }
        p {
          margin: 4px 0 0;
          font-size: 13px;
          color: var(--ch-ink, #1e1a16);
        }
      </style>
    </template>
  };

  static fitted = class Fitted extends Component<typeof this> {
    open = () => this.args.viewCard?.(this.args.model as CardDef, 'isolated');
    <template>
      <button
        type='button'
        class='chip'
        aria-label='Open person'
        {{on 'click' this.open}}
      >
        <span class='avatar' style={{avatarStyle @model.hue}}>{{initials
            @model.name
          }}</span>
        <span class='name'>{{@model.name}}</span>
      </button>
      <style scoped>
        .chip {
          width: 100%;
          border: 0;
          font: inherit;
          text-align: left;
          cursor: pointer;
          box-sizing: border-box;
          height: 100%;
          display: flex;
          align-items: center;
          gap: 8px;
          padding: 6px 10px;
          overflow: hidden;
          background: var(--ch-card, #fffdf9);
          color: var(--ch-ink, #1e1a16);
          font-family: var(--ch-sans, 'Inter', system-ui, sans-serif);
        }
        .avatar {
          flex: none;
          width: 26px;
          height: 26px;
          border-radius: 50%;
          display: grid;
          place-items: center;
          font-size: 10px;
          font-weight: 600;
          background: hsl(var(--hue) 62% 88%);
          color: hsl(var(--hue) 45% 27%);
        }
        .name {
          font-size: 13px;
          font-weight: 500;
          white-space: nowrap;
          overflow: hidden;
          text-overflow: ellipsis;
        }
      </style>
    </template>
  };

  static isolated = class Isolated extends Component<typeof this> {
    <template>
      <article class='page'>
        <header class='hero' style={{avatarStyle @model.hue}}>
          <span class='avatar'>{{initials @model.name}}</span>
          <div>
            <h1>{{@model.name}}</h1>
            <p class='sub'>@{{@model.handle}}
              ·
              {{@model.location}}
              ·
              {{@model.community}}</p>
            <p class='bio'>{{@model.bio}}</p>
            <p class='sub'>follows
              {{@model.followingHandles.length}}
              people · joined
              {{when @model.joinedAt}}</p>
          </div>
        </header>
        <div class='grid'>
          <section class='posts'>
            <h2>Posts</h2>
            <div class='list'>
              {{#each @fields.posts as |PersonPost|}}<PersonPost
                  @format='embedded'
                  @displayContainer={{false}}
                />{{/each}}
            </div>
          </section>
        </div>
      </article>
      <style scoped>
        .page {
          min-height: 100%;
          box-sizing: border-box;
          padding: 0 0 48px;
          background: var(--ch-paper, #f7f2ea);
          color: var(--ch-ink, #1e1a16);
          font-family: var(--ch-sans, 'Inter', system-ui, sans-serif);
        }
        .hero {
          display: flex;
          gap: 20px;
          align-items: center;
          padding: 36px 40px 28px;
          background: linear-gradient(
            120deg,
            hsl(var(--hue) 70% 93%),
            var(--ch-paper, #f7f2ea) 70%
          );
        }
        .avatar {
          flex: none;
          width: 88px;
          height: 88px;
          border-radius: 50%;
          display: grid;
          place-items: center;
          font-size: 30px;
          font-weight: 600;
          background: hsl(var(--hue) 62% 86%);
          color: hsl(var(--hue) 45% 26%);
          box-shadow:
            0 0 0 4px var(--ch-paper, #f7f2ea),
            0 0 0 6px hsl(var(--hue) 55% 68%);
        }
        h1 {
          margin: 0;
          font-family: var(--ch-serif, 'Fraunces', Georgia, serif);
          font-weight: 500;
          font-size: 34px;
        }
        .sub {
          margin: 2px 0;
          color: var(--ch-soft, #6d655b);
          font-size: 13px;
        }
        .bio {
          margin: 8px 0;
          font-size: 16px;
        }
        .grid {
          display: grid;
          grid-template-columns: minmax(0, 720px);
          gap: 24px;
          padding: 8px 40px;
        }
        h2 {
          font-size: 12px;
          letter-spacing: 0.1em;
          text-transform: uppercase;
          color: var(--ch-soft, #6d655b);
          margin: 18px 0 10px;
        }
        .list {
          display: flex;
          flex-direction: column;
          gap: 12px;
        }
        @media (max-width: 800px) {
          .grid {
            grid-template-columns: 1fr;
            padding: 8px 16px;
          }
          .hero {
            padding: 24px 16px;
          }
        }
      </style>
    </template>
  };
}

// ── Profile: the middle tier ────────────────────────────────────────────

export class Profile extends CardDef {
  static displayName = 'Profile';
  static icon = IdCard;
  @field network = contains(StringField);
  @field person = linksTo(Person);
  @field posts = linksToMany(Post);
  @field handle = contains(StringField, {
    computeVia: overLinks(calc(PROFILE_HANDLE), 'person', 'posts'),
  });
  @field name = contains(StringField, {
    computeVia: overLinks(calc(PROFILE_NAME), 'person', 'posts'),
  });
  @field hue = contains(NumberField, {
    computeVia: overLinks(calc(PROFILE_HUE), 'person', 'posts'),
  });
  @field followingCount = contains(NumberField, {
    computeVia: overLinks(calc(PROFILE_FOLLOWING), 'person', 'posts'),
  });
  @field postCount = contains(NumberField, {
    computeVia: overLinks(calc(PROFILE_POSTS), 'person', 'posts'),
  });
  @field reactionsReceived = contains(NumberField, {
    computeVia: overLinks(calc(PROFILE_REACTIONS), 'person', 'posts'),
  });
  @field commentsReceived = contains(NumberField, {
    computeVia: overLinks(calc(PROFILE_COMMENTS), 'person', 'posts'),
  });
  @field engagement = contains(NumberField, {
    computeVia: overLinks(calc(PROFILE_ENGAGEMENT), 'person', 'posts'),
  });
  @field reach = contains(NumberField, {
    computeVia: overLinks(calc(PROFILE_REACH), 'person', 'posts'),
  });
  @field influence = contains(NumberField, {
    computeVia: overLinks(calc(PROFILE_INFLUENCE), 'person', 'posts'),
  });
  @field avgEngagement = contains(NumberField, {
    computeVia: overLinks(calc(PROFILE_AVG_ENGAGEMENT), 'person', 'posts'),
  });
  @field momentum = contains(NumberField, {
    computeVia: overLinks(calc(PROFILE_MOMENTUM), 'person', 'posts'),
  });
  @field topFriends = containsMany(FriendEntry, {
    computeVia: overLinks(
      calcRecords(PROFILE_TOP_FRIENDS, FriendEntry),
      'person',
      'posts',
    ),
  });
  @field tagCounts = containsMany(TagCount, {
    computeVia: overLinks(
      calcRecords(PROFILE_TAGS, TagCount),
      'person',
      'posts',
    ),
  });
  @field topTags = containsMany(TagCount, {
    computeVia: overLinks(
      calcRecords(PROFILE_TOP_TAGS, TagCount),
      'person',
      'posts',
    ),
  });
  @field hours = containsMany(HourBucket, {
    computeVia: overLinks(
      calcRecords(PROFILE_HOURS, HourBucket),
      'person',
      'posts',
    ),
  });
  @field reactionKinds = containsMany(ReactionMix, {
    computeVia: overLinks(
      calcRecords(PROFILE_REACTION_KINDS, ReactionMix),
      'person',
      'posts',
    ),
  });
  @field bestPost = contains(BestPost, {
    computeVia: overLinks(
      calcRecords(PROFILE_BEST_POST, BestPost),
      'person',
      'posts',
    ),
  });
  @field cardTitle = contains(StringField, {
    computeVia: overLinks(calc(PROFILE_TITLE), 'person', 'posts'),
  });

  static embedded = class Embedded extends Component<typeof this> {
    open = () => this.args.viewCard?.(this.args.model as CardDef, 'isolated');
    <template>
      <div class='profile' style={{avatarStyle @model.hue}}>
        <header>
          <span class='avatar'>{{initials @model.name}}</span>
          <div class='who'><strong>{{@model.name}}</strong><span
            >@{{@model.handle}}</span></div>
          <span class={{stateClass @model @context}}>{{stateLabel
              @model
              @context
            }}</span>
          <button
            type='button'
            class='open'
            aria-label='Open profile'
            title='Open profile'
            {{on 'click' this.open}}
          ><ArrowUpRight width='16' height='16' /></button>
        </header>
        <div class='numbers'>
          <div class='lead'><b {{moved @model.influence}}>{{num
                @model.influence
              }}</b><span>influence</span></div>
          <div><b {{moved @model.reach}}>{{@model.reach}}</b><span
            >reach</span></div>
          <div><b>{{@model.postCount}}</b><span>posts</span></div>
          <div><b>{{@model.avgEngagement}}</b><span>per post</span></div>
          <div><b>{{@model.momentum}}</b><span>trend</span></div>
        </div>
        <div class='spark' aria-label='Activity by hour of day'>
          {{#each @model.hours as |h|}}<i
              style={{barStyle h.share}}
              title='{{hourLabel h.hour}}'
            ></i>{{/each}}
        </div>
        <h3>Top friends</h3>
        {{#if @model.topFriends.length}}
          <ol class='friends'>
            {{#each @model.topFriends key='handle' as |f|}}
              <li>
                <span class='rank'>{{f.rank}}</span>
                <span class='mini' style={{avatarStyle f.hue}}>{{initials
                    f.name
                  }}</span>
                <span class='fname'>{{f.name}}</span>
                <span class='score' {{moved f.score}}>{{f.score}}</span>
              </li>
            {{/each}}
          </ol>
        {{else}}
          <p class='empty'>No one has engaged yet.</p>
        {{/if}}
        {{#if @model.topTags.length}}
          <ul class='tags'>{{#each @model.topTags as |t|}}<li>#{{t.tag}}
                <b>{{t.count}}</b></li>{{/each}}</ul>
        {{/if}}
      </div>
      <style scoped>
        .profile {
          box-sizing: border-box;
          padding: 16px 18px;
          border-radius: var(--ch-radius, 16px);
          background: var(--ch-card, #fffdf9);
          border: 1px solid var(--ch-rule, #e8dfd2);
          color: var(--ch-ink, #1e1a16);
          font-family: var(--ch-sans, 'Inter', system-ui, sans-serif);
        }
        header {
          display: flex;
          gap: 10px;
          align-items: center;
        }
        .avatar {
          width: 42px;
          height: 42px;
          border-radius: 50%;
          display: grid;
          place-items: center;
          font-size: 14px;
          font-weight: 600;
          background: hsl(var(--hue) 62% 88%);
          color: hsl(var(--hue) 45% 27%);
        }
        .who {
          display: flex;
          flex-direction: column;
          line-height: 1.25;
        }
        .who strong {
          font-size: 15px;
          font-weight: 600;
        }
        .who span {
          font-size: 12.5px;
          color: var(--ch-soft, #6d655b);
        }
        .state {
          margin-left: auto;
          font-size: 10px;
          letter-spacing: 0.1em;
          text-transform: uppercase;
          padding: 2px 7px;
          border-radius: 999px;
        }
        .state.live {
          background: var(--ch-teal-soft, #e1efec);
          color: var(--ch-teal, #1f6e6a);
        }
        .state.pending {
          background: #fbf0d4;
          color: #9a6b00;
        }
        .open {
          flex: none;
          display: grid;
          place-items: center;
          width: 28px;
          height: 28px;
          padding: 0;
          cursor: pointer;
          border-radius: 50%;
          border: 1px solid var(--ch-rule, #e8dfd2);
          background: var(--ch-card, #fffdf9);
          color: var(--ch-soft, #6d655b);
        }
        .open:hover {
          color: var(--ch-ink, #1e1a16);
          border-color: var(--ch-soft, #6d655b);
        }
        .numbers {
          display: grid;
          grid-template-columns: minmax(max-content, 1.3fr) repeat(
              4,
              minmax(0, 1fr)
            );
          gap: 8px;
          margin: 14px 0 10px;
        }
        .numbers div {
          display: flex;
          flex-direction: column;
        }
        .numbers b {
          font-family: var(--ch-serif, 'Fraunces', Georgia, serif);
          font-weight: 500;
          font-size: 20px;
          font-variant-numeric: tabular-nums;
          border-radius: 4px;
        }
        .numbers .lead b {
          font-size: 28px;
          color: var(--ch-accent, #e0533d);
        }
        .numbers span {
          font-size: 9.5px;
          letter-spacing: 0.06em;
          text-transform: uppercase;
          color: var(--ch-soft, #6d655b);
          overflow-wrap: anywhere;
        }
        .spark {
          display: grid;
          grid-template-columns: repeat(24, 1fr);
          gap: 2px;
          align-items: end;
          height: 34px;
          margin-bottom: 12px;
        }
        .spark i {
          display: block;
          height: calc(4% + var(--share) * 96%);
          border-radius: 2px 2px 0 0;
          background: hsl(var(--hue) 55% 62%);
          opacity: calc(0.35 + var(--share) * 0.65);
        }
        h3 {
          font-size: 11px;
          letter-spacing: 0.1em;
          text-transform: uppercase;
          color: var(--ch-soft, #6d655b);
          margin: 4px 0 6px;
          font-weight: 600;
        }
        .friends {
          list-style: none;
          margin: 0;
          padding: 0;
          display: flex;
          flex-direction: column;
          gap: 4px;
        }
        .friends li {
          display: grid;
          grid-template-columns: 1.6ch 22px minmax(0, 1fr) auto;
          gap: 8px;
          align-items: center;
          font-size: 13.5px;
        }
        .rank {
          color: var(--ch-faint, #a59b8e);
          font-variant-numeric: tabular-nums;
          font-size: 12px;
        }
        .mini {
          width: 22px;
          height: 22px;
          border-radius: 50%;
          display: grid;
          place-items: center;
          font-size: 9px;
          font-weight: 600;
          background: hsl(var(--hue) 62% 88%);
          color: hsl(var(--hue) 45% 27%);
        }
        .fname {
          white-space: nowrap;
          overflow: hidden;
          text-overflow: ellipsis;
        }
        .score {
          font-variant-numeric: tabular-nums;
          color: var(--ch-accent, #e0533d);
          font-weight: 600;
          border-radius: 4px;
          padding: 0 3px;
        }
        .tags {
          display: flex;
          flex-wrap: wrap;
          gap: 6px;
          margin: 12px 0 0;
          padding: 0;
          list-style: none;
        }
        .tags li {
          font-size: 12px;
          color: var(--ch-teal, #1f6e6a);
          background: var(--ch-teal-soft, #e1efec);
          padding: 2px 8px;
          border-radius: 999px;
        }
        .empty {
          color: var(--ch-faint, #a59b8e);
          font-size: 13px;
          margin: 0;
        }
        .flash {
          animation: ch-flash 1.4s ease-out;
        }
        @keyframes ch-flash {
          0% {
            background: var(--ch-butter, #f2c45a);
          }
          100% {
            background: transparent;
          }
        }
        @media (prefers-reduced-motion: reduce) {
          .flash {
            animation: none;
          }
        }
      </style>
    </template>
  };

  static fitted = class Fitted extends Component<typeof this> {
    open = () => this.args.viewCard?.(this.args.model as CardDef, 'isolated');
    <template>
      <button
        type='button'
        class='row'
        style={{avatarStyle @model.hue}}
        aria-label='Open profile'
        {{on 'click' this.open}}
      >
        <span class='avatar'>{{initials @model.name}}</span>
        <span class='who'><strong>{{@model.name}}</strong><span>reach
            {{@model.reach}}
            ·
            {{@model.postCount}}
            posts</span></span>
        <span class='inf' {{moved @model.influence}}>{{num
            @model.influence
          }}</span>
      </button>
      <style scoped>
        .row {
          width: 100%;
          border: 0;
          font: inherit;
          text-align: left;
          cursor: pointer;
          box-sizing: border-box;
          height: 100%;
          display: flex;
          align-items: center;
          gap: 10px;
          padding: 8px 12px;
          overflow: hidden;
          background: var(--ch-card, #fffdf9);
          color: var(--ch-ink, #1e1a16);
          font-family: var(--ch-sans, 'Inter', system-ui, sans-serif);
        }
        .avatar {
          flex: none;
          width: 30px;
          height: 30px;
          border-radius: 50%;
          display: grid;
          place-items: center;
          font-size: 11px;
          font-weight: 600;
          background: hsl(var(--hue) 62% 88%);
          color: hsl(var(--hue) 45% 27%);
        }
        .who {
          display: flex;
          flex-direction: column;
          min-width: 0;
          line-height: 1.25;
        }
        .who strong {
          font-size: 13.5px;
          font-weight: 600;
          white-space: nowrap;
          overflow: hidden;
          text-overflow: ellipsis;
        }
        .who span {
          font-size: 11.5px;
          color: var(--ch-soft, #6d655b);
        }
        .inf {
          margin-left: auto;
          font-family: var(--ch-serif, 'Fraunces', Georgia, serif);
          font-size: 20px;
          color: var(--ch-accent, #e0533d);
          border-radius: 4px;
        }
        .flash {
          animation: ch-flash 1.4s ease-out;
        }
        @keyframes ch-flash {
          0% {
            background: var(--ch-butter, #f2c45a);
          }
          100% {
            background: transparent;
          }
        }
      </style>
    </template>
  };

  static isolated = class Isolated extends Component<typeof this> {
    <template>
      <article class='page' style={{avatarStyle @model.hue}}>
        <header>
          <span class='avatar'>{{initials @model.name}}</span>
          <div>
            <h1>{{@model.name}}</h1>
            <p class='sub'>@{{@model.handle}}
              · follows
              {{@model.followingCount}}
              ·
              {{@model.postCount}}
              posts</p>
          </div>
          <span class={{stateClass @model @context}}>{{stateLabel
              @model
              @context
            }}</span>
        </header>
        <div class='numbers'>
          <div><b {{moved @model.influence}}>{{num @model.influence}}</b><span
            >influence</span></div>
          <div><b>{{num @model.engagement}}</b><span>engagement</span></div>
          <div><b>{{@model.reach}}</b><span>reach</span></div>
          <div><b>{{num @model.reactionsReceived}}</b><span
            >reactions</span></div>
          <div><b>{{num @model.commentsReceived}}</b><span>comments</span></div>
          <div><b>{{@model.momentum}}</b><span>next-post forecast</span></div>
        </div>
        <section>
          <h2>When they are heard (hour of day, UTC)</h2>
          <div class='hours'>
            {{#each @model.hours as |h|}}
              <div
                class='col'
                title='{{hourLabel
                  h.hour
                }}: {{h.posts}} posts, {{h.reactions}} reactions'
              >
                <i style={{barStyle h.share}}></i><span>{{h.hour}}</span>
              </div>
            {{/each}}
          </div>
        </section>
        <div class='two'>
          <section>
            <h2>Top friends</h2>
            <ol class='friends'>
              {{#each @model.topFriends as |f|}}
                <li><span class='mini' style={{avatarStyle f.hue}}>{{initials
                      f.name
                    }}</span><span>{{f.name}}</span><span
                    class='detail'
                  >{{f.reactions}} reactions · {{f.comments}} comments</span><b
                  >{{f.score}}</b></li>
              {{/each}}
            </ol>
          </section>
          <section>
            <h2>Tags</h2>
            <ul class='bars'>
              {{#each @model.tagCounts as |t|}}
                <li><span>#{{t.tag}}</span><i style={{barStyle t.share}}></i><b
                  >{{t.count}}</b></li>
              {{/each}}
            </ul>
            <h2>Reactions received</h2>
            <ul class='bars'>
              {{#each @model.reactionKinds as |k|}}
                <li><span class='kind'>{{k.kind}}</span><i
                    style={{barStyle k.share}}
                  ></i><b>{{percent k.share}}</b></li>
              {{/each}}
            </ul>
          </section>
        </div>
        <section>
          <h2>Best post</h2>
          <blockquote>{{@model.bestPost.preview}}
            <b>{{@model.bestPost.engagement}}</b></blockquote>
        </section>
        <section>
          <h2>Posts</h2>
          <div class='posts'>{{#each
              @fields.posts
              as |ProfilePost|
            }}<ProfilePost
                @format='embedded'
                @displayContainer={{false}}
              />{{/each}}</div>
        </section>
        <section>
          <h2>Person</h2>
          <@fields.person @format='embedded' @displayContainer={{false}} />
        </section>
      </article>
      <style scoped>
        .page {
          max-width: 920px;
          margin: 0 auto;
          padding: 32px 28px 48px;
          color: var(--ch-ink, #1e1a16);
          font-family: var(--ch-sans, 'Inter', system-ui, sans-serif);
        }
        header {
          display: flex;
          gap: 14px;
          align-items: center;
        }
        .avatar {
          width: 60px;
          height: 60px;
          border-radius: 50%;
          display: grid;
          place-items: center;
          font-size: 20px;
          font-weight: 600;
          background: hsl(var(--hue) 62% 88%);
          color: hsl(var(--hue) 45% 27%);
        }
        h1 {
          margin: 0;
          font-family: var(--ch-serif, 'Fraunces', Georgia, serif);
          font-weight: 500;
          font-size: 30px;
        }
        .sub {
          margin: 2px 0 0;
          color: var(--ch-soft, #6d655b);
          font-size: 13px;
        }
        .state {
          margin-left: auto;
          font-size: 11px;
          letter-spacing: 0.08em;
          text-transform: uppercase;
          padding: 2px 8px;
          border-radius: 999px;
        }
        .state.live {
          background: var(--ch-teal-soft, #e1efec);
          color: var(--ch-teal, #1f6e6a);
        }
        .state.pending {
          background: #fbf0d4;
          color: #9a6b00;
        }
        .numbers {
          display: grid;
          grid-template-columns: repeat(6, 1fr);
          gap: 10px;
          margin: 24px 0;
        }
        .numbers div {
          display: flex;
          flex-direction: column;
          background: var(--ch-card, #fffdf9);
          border: 1px solid var(--ch-rule, #e8dfd2);
          border-radius: 14px;
          padding: 10px 12px;
        }
        .numbers b {
          font-family: var(--ch-serif, 'Fraunces', Georgia, serif);
          font-weight: 500;
          font-size: 24px;
          border-radius: 4px;
        }
        .numbers div:first-child b {
          color: var(--ch-accent, #e0533d);
        }
        .numbers span {
          font-size: 10.5px;
          letter-spacing: 0.08em;
          text-transform: uppercase;
          color: var(--ch-soft, #6d655b);
        }
        h2 {
          font-size: 12px;
          letter-spacing: 0.1em;
          text-transform: uppercase;
          color: var(--ch-soft, #6d655b);
          margin: 22px 0 10px;
        }
        .hours {
          display: grid;
          grid-template-columns: repeat(24, 1fr);
          gap: 4px;
          height: 120px;
          align-items: end;
        }
        .col {
          display: flex;
          flex-direction: column;
          align-items: center;
          justify-content: flex-end;
          height: 100%;
          gap: 4px;
        }
        .col i {
          display: block;
          width: 100%;
          height: calc(3% + var(--share) * 85%);
          border-radius: 4px 4px 0 0;
          background: hsl(var(--hue) 55% 62%);
        }
        .col span {
          font-size: 10px;
          color: var(--ch-faint, #a59b8e);
          font-variant-numeric: tabular-nums;
        }
        .two {
          display: grid;
          grid-template-columns: 1fr 1fr;
          gap: 28px;
        }
        .friends {
          list-style: none;
          margin: 0;
          padding: 0;
          display: flex;
          flex-direction: column;
          gap: 8px;
        }
        .friends li {
          display: grid;
          grid-template-columns: 26px minmax(0, 1fr) auto auto;
          gap: 10px;
          align-items: center;
          font-size: 14px;
        }
        .friends .detail {
          font-size: 12px;
          color: var(--ch-soft, #6d655b);
        }
        .friends b {
          color: var(--ch-accent, #e0533d);
          font-variant-numeric: tabular-nums;
        }
        .mini {
          width: 26px;
          height: 26px;
          border-radius: 50%;
          display: grid;
          place-items: center;
          font-size: 10px;
          font-weight: 600;
          background: hsl(var(--hue) 62% 88%);
          color: hsl(var(--hue) 45% 27%);
        }
        .bars {
          list-style: none;
          margin: 0;
          padding: 0;
          display: flex;
          flex-direction: column;
          gap: 6px;
        }
        .bars li {
          display: grid;
          grid-template-columns: 11ch minmax(0, 1fr) 5ch;
          gap: 10px;
          align-items: center;
          font-size: 13px;
        }
        .bars i {
          display: block;
          height: 10px;
          width: calc(var(--share) * 100%);
          border-radius: 999px;
          background: var(--ch-teal, #1f6e6a);
          opacity: 0.8;
        }
        .bars b {
          text-align: right;
          font-variant-numeric: tabular-nums;
        }
        .kind {
          text-transform: capitalize;
        }
        .posts {
          display: flex;
          flex-direction: column;
          gap: 12px;
        }
        blockquote {
          margin: 0;
          font-family: var(--ch-serif, 'Fraunces', Georgia, serif);
          font-size: 20px;
          line-height: 1.45;
          padding: 14px 18px;
          border-left: 3px solid var(--ch-accent, #e0533d);
          background: var(--ch-card, #fffdf9);
          border-radius: 0 12px 12px 0;
        }
        blockquote b {
          color: var(--ch-accent, #e0533d);
          font-family: var(--ch-sans, 'Inter', system-ui, sans-serif);
          font-size: 14px;
        }
        .flash {
          animation: ch-flash 1.4s ease-out;
        }
        @keyframes ch-flash {
          0% {
            background: var(--ch-butter, #f2c45a);
          }
          100% {
            background: transparent;
          }
        }
        @media (max-width: 800px) {
          .numbers {
            grid-template-columns: repeat(3, 1fr);
          }
          .two {
            grid-template-columns: 1fr;
          }
        }
      </style>
    </template>
  };
}

// ── Feed: one viewer's queries ───────────────────────────────────────────
// Read-time queries over the indexed posts: who you follow, what is catching
// on outside your circle, and what you have reacted to or commented on.

class FeedEmbedded extends Component<typeof Feed> {
  @tracked tab = 'following';
  show = (tab: string) => {
    this.tab = tab;
  };
  // Your activity, read off the posts you engaged with: how many of each
  // kind you gave and how many you commented on. A chip picks among them.
  @tracked filter = '';
  pick = (filter: string) => {
    this.filter = this.filter === filter ? '' : filter;
  };
  private get engaged(): any[] {
    return ((this.args.model as any)?.engaged ?? []).filter(Boolean);
  }
  private kindOf(post: any): string | undefined {
    return currentKind(post?.reactions, VIEWER.handle);
  }
  private commented(post: any): boolean {
    return (post?.comments ?? []).some((c: any) => c?.actor === VIEWER.handle);
  }
  get kindCounts() {
    return ['like', 'love', 'laugh', 'wow'].map((kind) => ({
      kind,
      count: this.engaged.filter((p) => this.kindOf(p) === kind).length,
    }));
  }
  get openBounties(): number {
    return ((this.args.model as any)?.bounties ?? []).filter(
      (b: any) => b?.status === 'open',
    ).length;
  }
  get reactionTotal(): number {
    return this.engaged.filter((p) => this.kindOf(p)).length;
  }
  get commentTotal(): number {
    return this.engaged.filter((p) => this.commented(p)).length;
  }
  // With no chip selected every post shows, whether or not its slot has
  // resolved yet: hiding a slot while it loads tears the post down and
  // rebuilds it.
  shows = (post: unknown) => {
    if (!this.filter) return true;
    if (!post) return false;
    return this.filter === 'commented'
      ? this.commented(post)
      : this.kindOf(post) === this.filter;
  };
  <template>
    <section class='feed'>
      {{#if @model.circle.length}}
        <div class='circle' aria-label='People you follow'>
          {{#each @fields.circle as |Friend|}}<div class='c'><Friend
                @format='fitted'
                @displayContainer={{false}}
              /></div>{{/each}}
        </div>
      {{/if}}
      <nav class='tabs' aria-label='Feed'>
        <button
          type='button'
          class='tab {{if (eq this.tab "following") "on"}}'
          aria-pressed={{if (eq this.tab 'following') 'true' 'false'}}
          {{on 'click' (fn this.show 'following')}}
        >Following <b>{{@model.following.length}}</b></button>
        <button
          type='button'
          class='tab hot {{if (eq this.tab "discover") "on"}}'
          aria-pressed={{if (eq this.tab 'discover') 'true' 'false'}}
          {{on 'click' (fn this.show 'discover')}}
        >Hot · new for you <b>{{@model.discover.length}}</b></button>
        <button
          type='button'
          class='tab {{if (eq this.tab "mine") "on"}}'
          aria-pressed={{if (eq this.tab 'mine') 'true' 'false'}}
          {{on 'click' (fn this.show 'mine')}}
        >Your activity
          <b {{moved this.reactionTotal}}>{{this.reactionTotal}}</b><small
          >reactions</small><b
            {{moved this.commentTotal}}
          >{{this.commentTotal}}</b><small>comments</small></button>
        <button
          type='button'
          class='tab bounty {{if (eq this.tab "bounties") "on"}}'
          aria-pressed={{if (eq this.tab 'bounties') 'true' 'false'}}
          {{on 'click' (fn this.show 'bounties')}}
        ><Trophy width='13' height='13' />
          Bounties
          <b {{moved this.openBounties}}>{{this.openBounties}}</b><small
          >open</small></button>
        <span class={{stateClass @model @context}}>{{stateLabel
            @model
            @context
          }}</span>
      </nav>
      <div class='list'>
        {{#if (eq this.tab 'following')}}
          {{#each @fields.following as |FeedPost|}}<FeedPost
              @format='embedded'
              @displayContainer={{false}}
            />{{/each}}
        {{else if (eq this.tab 'bounties')}}
          {{#each @fields.bounties as |B|}}<B
              @format='embedded'
              @displayContainer={{false}}
            />{{else}}<p class='empty'>No bounties yet.</p>{{/each}}
        {{else if (eq this.tab 'discover')}}
          {{#each @fields.discover as |HotPost|}}<HotPost
              @format='embedded'
              @displayContainer={{false}}
            />{{else}}<p class='empty'>Nothing is catching on outside your
              circle yet.</p>{{/each}}
        {{else}}
          <div class='kinds'>
            {{#each this.kindCounts as |k|}}
              <button
                type='button'
                class='kind {{k.kind}} {{if (eq this.filter k.kind) "on"}}'
                aria-pressed={{if (eq this.filter k.kind) 'true' 'false'}}
                {{on 'click' (fn this.pick k.kind)}}
              >{{k.kind}} <b {{moved k.count}}>{{k.count}}</b></button>
            {{/each}}
            <button
              type='button'
              class='kind talk {{if (eq this.filter "commented") "on"}}'
              aria-pressed={{if (eq this.filter 'commented') 'true' 'false'}}
              {{on 'click' (fn this.pick 'commented')}}
            >commented
              <b {{moved this.commentTotal}}>{{this.commentTotal}}</b></button>
          </div>
          {{#each @fields.engaged as |MyPost i|}}
            {{#if (this.shows (get @model.engaged i))}}<MyPost
                @format='embedded'
                @displayContainer={{false}}
              />{{/if}}
          {{else}}<p class='empty'>Nothing yet: react to a post or leave a
              comment.</p>{{/each}}
        {{/if}}
      </div>
    </section>
    <style scoped>
      .feed {
        font-family: var(--ch-sans, 'Inter', system-ui, sans-serif);
        color: var(--ch-ink, #1e1a16);
      }
      .circle {
        display: flex;
        gap: 6px;
        overflow-x: auto;
        padding-bottom: 8px;
        margin-bottom: 8px;
        scrollbar-width: thin;
      }
      .c {
        flex: none;
        width: 150px;
        height: 38px;
        border-radius: 999px;
        overflow: hidden;
        border: 1px solid var(--ch-rule, #e8dfd2);
      }
      .tabs {
        display: flex;
        flex-wrap: wrap;
        gap: 6px;
        align-items: center;
        margin-bottom: 12px;
      }
      .tab,
      .kind {
        font: inherit;
        font-size: 13px;
        cursor: pointer;
        padding: 6px 12px;
        border-radius: 999px;
        border: 1px solid var(--ch-rule, #e8dfd2);
        background: var(--ch-card, #fffdf9);
        color: var(--ch-soft, #6d655b);
      }
      .tab b,
      .kind b {
        color: var(--ch-ink, #1e1a16);
        font-variant-numeric: tabular-nums;
        margin-left: 4px;
        border-radius: 4px;
      }
      .tab small {
        margin-left: 3px;
        font-size: 11px;
        opacity: 0.75;
      }
      .tab.on {
        background: var(--ch-ink, #1e1a16);
        color: #f7f2ea;
        border-color: var(--ch-ink, #1e1a16);
      }
      .tab.on b {
        color: var(--ch-butter, #f2c45a);
      }
      .tab.hot:not(.on) {
        color: var(--ch-accent, #e0533d);
      }
      .tab.bounty:not(.on) {
        color: #9a6b00;
      }
      .tab.bounty svg {
        vertical-align: -2px;
      }
      .tab:focus-visible,
      .kind:focus-visible {
        outline: 2px solid var(--ch-teal, #1f6e6a);
        outline-offset: 2px;
      }
      .state {
        margin-left: auto;
        font-size: 10px;
        letter-spacing: 0.1em;
        text-transform: uppercase;
        padding: 2px 7px;
        border-radius: 999px;
      }
      .state.live {
        background: var(--ch-teal-soft, #e1efec);
        color: var(--ch-teal, #1f6e6a);
      }
      .state.pending {
        background: #fbf0d4;
        color: #9a6b00;
      }
      .kinds {
        display: flex;
        gap: 6px;
        margin: -4px 0 12px;
      }
      .kind {
        text-transform: capitalize;
        font-size: 12.5px;
        padding: 4px 10px;
      }
      .kind.on {
        border-color: currentColor;
        background: #fff;
      }
      .kind.like {
        color: var(--ch-teal, #1f6e6a);
      }
      .kind.love {
        color: var(--ch-accent, #e0533d);
      }
      .kind.laugh {
        color: #c98a12;
      }
      .kind.wow {
        color: #7a5bd1;
      }
      .kind.talk {
        color: var(--ch-soft, #6d655b);
      }
      .kinds {
        flex-wrap: wrap;
        margin: 0;
      }
      .list {
        display: flex;
        flex-direction: column;
        gap: 14px;
      }
      .empty {
        color: var(--ch-faint, #a59b8e);
      }
      .flash {
        animation: ch-flash 1.4s ease-out;
      }
      @keyframes ch-flash {
        0% {
          background: var(--ch-butter, #f2c45a);
        }
        100% {
          background: transparent;
        }
      }
    </style>
  </template>
}

export class Feed extends CardDef {
  static displayName = 'Feed';
  static icon = Rss;
  @field network = contains(StringField);
  @field viewerHandle = contains(StringField);
  @field followingHandles = containsMany(StringField);
  // The same handles as a plain list for the queries below: interpolating a
  // containsMany hands the search its live array, which cannot be cloned.
  @field followingList = contains(JsonField, {
    computeVia: calc(FEED_FOLLOWING_LIST),
  });
  @field following = linksToMany(Post, {
    query: {
      filter: { in: { authorHandle: '$this.followingList' } },
      sort: [{ by: 'createdAt', direction: 'desc' }],
      page: { size: 20 },
    },
  });
  // Hot and new for you: recent posts from outside your circle that are
  // already drawing a crowd.
  @field discover = linksToMany(Post, {
    query: {
      filter: {
        every: [
          { eq: { network: '$this.network' } },
          { not: { in: { authorHandle: '$this.followingList' } } },
          { not: { eq: { authorHandle: '$this.viewerHandle' } } },
          { range: { engagement: { gte: 5 } } },
        ],
      },
      sort: [{ by: 'createdAt', direction: 'desc' }],
      page: { size: 12 },
    },
  });
  @field circle = linksToMany(Person, {
    query: {
      filter: { in: { handle: '$this.followingList' } },
      sort: [{ by: 'name', direction: 'asc' }],
      page: { size: 30 },
    },
  });
  // Your activity: every post you reacted to or commented on.
  @field engaged = linksToMany(Post, {
    query: {
      filter: { eq: { engagedBy: '$this.viewerHandle' } },
      sort: [{ by: 'lastActivityAt', direction: 'desc' }],
      page: { size: 40 },
    },
  });
  // Bounties across the network, open ones first.
  @field bounties = linksToMany(Bounty, {
    query: {
      filter: { eq: { network: '$this.network' } },
      sort: [
        { by: 'status', direction: 'desc' },
        { by: 'createdAt', direction: 'desc' },
      ],
      page: { size: 20 },
    },
  });
  @field cardTitle = contains(StringField, { computeVia: calc(FEED_TITLE) });

  static embedded = FeedEmbedded;

  static fitted = class Fitted extends Component<typeof this> {
    <template>
      <div class='tile'><strong>@{{@model.viewerHandle}}'s feed</strong><span
        >{{@model.following.length}}
          posts ·
          {{@model.engaged.length}}
          you engaged with</span></div>
      <style scoped>
        .tile {
          box-sizing: border-box;
          height: 100%;
          display: flex;
          flex-direction: column;
          justify-content: center;
          padding: 8px 12px;
          overflow: hidden;
          background: var(--ch-paper, #f7f2ea);
          font-family: var(--ch-sans, 'Inter', system-ui, sans-serif);
        }
        span {
          font-size: 12px;
          color: var(--ch-soft, #6d655b);
        }
      </style>
    </template>
  };

  static isolated = class Isolated extends Component<typeof this> {
    <template>
      <article class='page'>
        <h1>@{{@model.viewerHandle}}'s feed</h1>
        <p class='sub'>you engaged with {{@model.engaged.length}} posts</p>
        <div class='list'>{{#each @fields.following as |FeedPost|}}<FeedPost
              @format='embedded'
              @displayContainer={{false}}
            />{{/each}}</div>
      </article>
      <style scoped>
        .page {
          max-width: 720px;
          margin: 0 auto;
          padding: 28px 24px;
          font-family: var(--ch-sans, 'Inter', system-ui, sans-serif);
        }
        h1 {
          font-family: var(--ch-serif, 'Fraunces', Georgia, serif);
          font-weight: 500;
          margin: 0;
        }
        .sub {
          color: var(--ch-soft, #6d655b);
        }
        .list {
          display: flex;
          flex-direction: column;
          gap: 14px;
        }
      </style>
    </template>
  };
}

// ── Analytics: the network's pulse ──────────────────────────────────────
// The pulse, shared by the pulse card's embedded and isolated formats.
interface PulseSignature {
  Args: { model: Partial<Analytics>; context?: unknown };
}
const PulseView: TOC<PulseSignature> = <template>
  <div class='pulse'>
    <header>
      <h3>Network pulse</h3>
      <span class={{stateClass @model @context}}>{{stateLabel
          @model
          @context
        }}</span>
    </header>
    <div class='odo'>
      <div class='lead'><b {{moved @model.engagement}}>{{num
            @model.engagement
          }}</b><span>engagement</span></div>
      <div><b {{moved @model.posts}}>{{num @model.posts}}</b><span
        >posts</span></div>
      <div><b {{moved @model.reactions}}>{{num @model.reactions}}</b><span
        >reactions</span></div>
      <div><b {{moved @model.comments}}>{{num @model.comments}}</b><span
        >comments</span></div>
      <div><b>{{@model.perPost}}</b><span>per post</span></div>
      <div><b>{{@model.people}}</b><span>people</span></div>
    </div>
    <div class='hours' aria-label='Activity by hour of day'>
      {{#each @model.hours as |h|}}<i
          style={{barStyle h.share}}
          title='{{hourLabel
            h.hour
          }}: {{h.posts}} posts, {{h.reactions}} reactions'
        ></i>{{/each}}
    </div>
    <p class='caption'>busiest at {{hourLabel @model.busiestHour}} UTC</p>
    <h4>Trending</h4>
    {{! A CSS transition, not a Choreo scene: the bar eases to its share
            and the count flashes. }}
    <ul class='bars'>
      {{#each @model.trending key='tag' as |t|}}
        <li><span>#{{t.tag}}</span><i style={{barStyle t.share}}></i><b
            {{moved t.count}}
          >{{t.count}}</b></li>
      {{/each}}
    </ul>
    <h4>Reactions</h4>
    <div class='mix'>
      {{#each @model.reactionMix as |m|}}<span
          class='seg {{m.kind}}'
          style={{barStyle m.share}}
          title='{{m.kind}} {{percent m.share}}'
        ></span>{{/each}}
    </div>
    <ul class='legend'>
      {{#each @model.reactionMix as |m|}}<li class={{m.kind}}><i></i>{{m.kind}}
          {{percent m.share}}</li>{{/each}}
    </ul>
  </div>
  <style scoped>
    .pulse {
      box-sizing: border-box;
      padding: 16px 18px;
      border-radius: var(--ch-radius, 16px);
      background: var(--ch-ink, #1e1a16);
      color: #f7f2ea;
      font-family: var(--ch-sans, 'Inter', system-ui, sans-serif);
    }
    header {
      display: flex;
      align-items: center;
    }
    h3 {
      margin: 0;
      font-family: var(--ch-serif, 'Fraunces', Georgia, serif);
      font-weight: 500;
      font-size: 18px;
    }
    .state {
      margin-left: auto;
      font-size: 10px;
      letter-spacing: 0.1em;
      text-transform: uppercase;
      padding: 2px 7px;
      border-radius: 999px;
    }
    .state.live {
      background: rgba(120, 200, 180, 0.18);
      color: #8fd6c4;
    }
    .state.pending {
      background: rgba(242, 196, 90, 0.2);
      color: var(--ch-butter, #f2c45a);
    }
    .odo {
      display: grid;
      grid-template-columns: repeat(3, 1fr);
      gap: 10px 12px;
      margin: 14px 0;
    }
    .odo div {
      display: flex;
      flex-direction: column;
    }
    .odo b {
      font-family: var(--ch-serif, 'Fraunces', Georgia, serif);
      font-weight: 500;
      font-size: 22px;
      font-variant-numeric: tabular-nums;
      border-radius: 4px;
    }
    .odo .lead b {
      color: var(--ch-butter, #f2c45a);
    }
    .odo span {
      font-size: 10px;
      letter-spacing: 0.1em;
      text-transform: uppercase;
      color: #b8ad9f;
    }
    .hours {
      display: grid;
      grid-template-columns: repeat(24, 1fr);
      gap: 2px;
      align-items: end;
      height: 54px;
    }
    .hours i {
      display: block;
      height: calc(4% + var(--share) * 96%);
      border-radius: 2px 2px 0 0;
      background: linear-gradient(
        to top,
        var(--ch-accent, #e0533d),
        var(--ch-butter, #f2c45a)
      );
      opacity: calc(0.4 + var(--share) * 0.6);
    }
    .caption {
      margin: 6px 0 0;
      font-size: 11px;
      color: #b8ad9f;
    }
    h4 {
      font-size: 10.5px;
      letter-spacing: 0.12em;
      text-transform: uppercase;
      color: #b8ad9f;
      margin: 14px 0 6px;
      font-weight: 600;
    }
    .bars {
      list-style: none;
      margin: 0;
      padding: 0;
      display: flex;
      flex-direction: column;
      gap: 5px;
    }
    .bars li {
      display: grid;
      grid-template-columns: 12ch minmax(0, 1fr) 3ch;
      gap: 8px;
      align-items: center;
      font-size: 12.5px;
    }
    .bars i {
      display: block;
      height: 8px;
      width: calc(var(--share) * 100%);
      transition: width 0.4s ease;
      border-radius: 999px;
      background: #8fd6c4;
    }
    .bars b {
      text-align: right;
      font-variant-numeric: tabular-nums;
      border-radius: 3px;
    }
    .mix {
      display: flex;
      height: 10px;
      border-radius: 999px;
      overflow: hidden;
    }
    .seg {
      flex: var(--share) 0 0;
    }
    .like,
    .legend .like i {
      background: #8fd6c4;
    }
    .love,
    .legend .love i {
      background: var(--ch-accent, #e0533d);
    }
    .laugh,
    .legend .laugh i {
      background: var(--ch-butter, #f2c45a);
    }
    .wow,
    .legend .wow i {
      background: #a992ec;
    }
    .legend {
      display: flex;
      flex-wrap: wrap;
      gap: 4px 12px;
      list-style: none;
      margin: 8px 0 0;
      padding: 0;
      font-size: 11.5px;
      color: #d8cfc4;
      text-transform: capitalize;
    }
    .legend li {
      background: none;
      display: inline-flex;
      align-items: center;
      gap: 5px;
    }
    .legend i {
      width: 8px;
      height: 8px;
      border-radius: 50%;
      display: inline-block;
    }
    .flash {
      animation: ch-flash-dark 1.4s ease-out;
    }
    @keyframes ch-flash-dark {
      0% {
        background: rgba(242, 196, 90, 0.45);
      }
      100% {
        background: transparent;
      }
    }
    @media (prefers-reduced-motion: reduce) {
      .flash {
        animation: none;
      }
    }
  </style>
</template>;

export class Analytics extends CardDef {
  static displayName = 'Network Pulse';
  static icon = Activity;
  @field network = contains(StringField);
  // Every profile, linked: a profile re-indexed after a reaction re-indexes
  // the pulse with it.
  @field profiles = linksToMany(Profile);
  // Leaders, as read-time queries over the indexed values.
  @field topPosts = linksToMany(Post, {
    query: {
      filter: { eq: { network: '$this.network' } },
      sort: [{ by: 'engagement', direction: 'desc' }],
      page: { size: 6 },
    },
  });
  @field topPeople = linksToMany(Profile, {
    query: {
      filter: { eq: { network: '$this.network' } },
      sort: [{ by: 'influence', direction: 'desc' }],
      page: { size: 6 },
    },
  });
  @field people = contains(NumberField, {
    computeVia: overLinks(calc(NET_PEOPLE), 'profiles'),
  });
  @field posts = contains(NumberField, {
    computeVia: overLinks(calc(NET_POSTS), 'profiles'),
  });
  @field reactions = contains(NumberField, {
    computeVia: overLinks(calc(NET_REACTIONS), 'profiles'),
  });
  @field comments = contains(NumberField, {
    computeVia: overLinks(calc(NET_COMMENTS), 'profiles'),
  });
  @field engagement = contains(NumberField, {
    computeVia: overLinks(calc(NET_ENGAGEMENT), 'profiles'),
  });
  @field perPost = contains(NumberField, {
    computeVia: overLinks(calc(NET_PER_POST), 'profiles'),
  });
  @field busiestHour = contains(NumberField, {
    computeVia: overLinks(calc(NET_BUSIEST_HOUR), 'profiles'),
  });
  @field hours = containsMany(HourBucket, {
    computeVia: overLinks(calcRecords(NET_HOURS, HourBucket), 'profiles'),
  });
  @field trending = containsMany(TagCount, {
    computeVia: overLinks(calcRecords(NET_TRENDING, TagCount), 'profiles'),
  });
  @field reactionMix = containsMany(ReactionMix, {
    computeVia: overLinks(
      calcRecords(NET_REACTION_MIX, ReactionMix),
      'profiles',
    ),
  });
  @field cardTitle = contains(StringField, {
    computeVia: overLinks(calc(NET_TITLE), 'profiles'),
  });

  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <div class='net'>
        <PulseView @model={{@model}} @context={{@context}} />
        <h2>Top posts</h2>
        <div class='tiles'>
          {{#each @fields.topPosts as |TopPost|}}<div class='tile'><TopPost
                @format='fitted'
                @displayContainer={{false}}
              /></div>{{/each}}
        </div>
        <h2>Top people</h2>
        <div class='rows'>
          {{#each @fields.topPeople as |TopPerson|}}<div class='row'><TopPerson
                @format='fitted'
                @displayContainer={{false}}
              /></div>{{/each}}
        </div>
      </div>
      <style scoped>
        .net {
          display: flex;
          flex-direction: column;
          font-family: var(--ch-sans, 'Inter', system-ui, sans-serif);
        }
        h2 {
          font-size: 11.5px;
          letter-spacing: 0.12em;
          text-transform: uppercase;
          color: var(--ch-soft, #6d655b);
          margin: 16px 0 10px;
          font-weight: 600;
        }
        .tiles {
          display: grid;
          grid-template-columns: 1fr 1fr;
          gap: 8px;
        }
        .tile {
          height: 130px;
          border-radius: 14px;
          overflow: hidden;
          border: 1px solid var(--ch-rule, #e8dfd2);
        }
        .rows {
          display: flex;
          flex-direction: column;
          gap: 6px;
        }
        .row {
          height: 52px;
          border-radius: 12px;
          overflow: hidden;
          border: 1px solid var(--ch-rule, #e8dfd2);
        }
      </style>
    </template>
  };

  static fitted = class Fitted extends Component<typeof this> {
    <template>
      <div class='tile'>
        <b {{moved @model.engagement}}>{{num @model.engagement}}</b>
        <span>engagement ·
          {{num @model.posts}}
          posts ·
          {{@model.people}}
          people</span>
      </div>
      <style scoped>
        .tile {
          box-sizing: border-box;
          height: 100%;
          display: flex;
          flex-direction: column;
          justify-content: center;
          padding: 10px 14px;
          overflow: hidden;
          background: var(--ch-ink, #1e1a16);
          color: #f7f2ea;
          font-family: var(--ch-sans, 'Inter', system-ui, sans-serif);
        }
        b {
          font-family: var(--ch-serif, 'Fraunces', Georgia, serif);
          font-size: 26px;
          font-weight: 500;
          color: var(--ch-butter, #f2c45a);
        }
        span {
          font-size: 12px;
          color: #b8ad9f;
          white-space: nowrap;
          overflow: hidden;
          text-overflow: ellipsis;
        }
      </style>
    </template>
  };

  static isolated = class Isolated extends Component<typeof this> {
    <template>
      <article class='page'>
        <h1>The network, computed live</h1>
        <p class='sub'>Every number here is a BXL program over every profile,
          and every profile is one over its posts.</p>
        <PulseView @model={{@model}} @context={{@context}} />
      </article>
      <style scoped>
        .page {
          max-width: 560px;
          margin: 0 auto;
          padding: 32px 24px;
          font-family: var(--ch-sans, 'Inter', system-ui, sans-serif);
          color: var(--ch-ink, #1e1a16);
        }
        h1 {
          font-family: var(--ch-serif, 'Fraunces', Georgia, serif);
          font-weight: 500;
          font-size: 30px;
          margin: 0;
        }
        .sub {
          color: var(--ch-soft, #6d655b);
          margin: 6px 0 20px;
        }
      </style>
    </template>
  };
}

// ── SocialHome: the app ─────────────────────────────────────────────────

export class SocialHome extends CardDef {
  static displayName = 'Chorus';
  static icon = LayoutDashboard;
  static prefersWideFormat = true;
  @field network = contains(StringField);
  @field viewerHandle = contains(StringField);
  @field followingHandles = containsMany(StringField);
  @field viewer = linksTo(Person);
  @field viewerProfile = linksTo(Profile);
  @field analytics = linksTo(Analytics);
  // The viewer's Feed and the network pulse hold every list on the page.
  // This card only lays them out.
  @field feed = linksTo(Feed);
  @field cardTitle = contains(StringField, { computeVia: calc('"Chorus"') });

  static isolated = class Isolated extends Component<typeof this> {
    <template>
      <div class='chorus'>
        <header class='mast'>
          <div class='brand'>
            <span class='mark' aria-hidden='true'><i></i><i></i><i></i></span>
            <h1>Chorus</h1>
          </div>
          <p class='tag'>a small network, every number computed as it happens</p>
          <div class='viewer'><ContextProvider
              @key='card-context'
              @value={{quietContext @context}}
            ><@fields.viewer
                @format='fitted'
                @displayContainer={{false}}
              /></ContextProvider></div>
        </header>
        <ContextProvider @key='card-context' @value={{quietContext @context}}>
          <div class='cols'>
            <aside class='left' aria-label='You and your circle'>
              <h2>You</h2>
              <@fields.viewerProfile
                @format='embedded'
                @displayContainer={{false}}
              />
            </aside>
            <main class='feed'>
              <h2>Newsfeed</h2>
              <@fields.feed @format='embedded' @displayContainer={{false}} />
            </main>
            <aside class='right' aria-label='Network pulse and leaders'>
              <@fields.analytics
                @format='embedded'
                @displayContainer={{false}}
              />
            </aside>
          </div>
        </ContextProvider>
      </div>
      <style scoped>
        .chorus {
          min-height: 100%;
          box-sizing: border-box;
          background: var(--ch-paper, #f7f2ea);
          color: var(--ch-ink, #1e1a16);
          font-family: var(--ch-sans, 'Inter', system-ui, sans-serif);
          padding: 0 0 40px;
        }
        .mast {
          position: sticky;
          top: 0;
          z-index: 2;
          display: flex;
          align-items: center;
          gap: 18px;
          padding: 14px 28px;
          background: color-mix(
            in srgb,
            var(--ch-paper, #f7f2ea) 88%,
            transparent
          );
          backdrop-filter: blur(8px);
          border-bottom: 1px solid var(--ch-rule, #e8dfd2);
        }
        .brand {
          display: flex;
          align-items: center;
          gap: 10px;
        }
        .mark {
          display: inline-flex;
          gap: 3px;
          align-items: flex-end;
          height: 22px;
        }
        .mark i {
          display: block;
          width: 6px;
          border-radius: 3px;
          background: var(--ch-accent, #e0533d);
        }
        .mark i:nth-child(1) {
          height: 12px;
        }
        .mark i:nth-child(2) {
          height: 22px;
          background: var(--ch-butter, #f2c45a);
        }
        .mark i:nth-child(3) {
          height: 16px;
          background: var(--ch-teal, #1f6e6a);
        }
        h1 {
          margin: 0;
          font-family: var(--ch-serif, 'Fraunces', Georgia, serif);
          font-style: italic;
          font-weight: 600;
          font-size: 28px;
          letter-spacing: -0.01em;
        }
        .tag {
          margin: 0;
          color: var(--ch-soft, #6d655b);
          font-size: 13px;
        }
        .viewer {
          margin-left: auto;
          width: 200px;
          height: 44px;
          border-radius: 999px;
          overflow: hidden;
          border: 1px solid var(--ch-rule, #e8dfd2);
        }
        .cols {
          display: grid;
          grid-template-columns: minmax(240px, 300px) minmax(0, 1fr) minmax(
              260px,
              320px
            );
          gap: 24px;
          padding: 20px 28px;
          align-items: start;
        }
        h2 {
          font-size: 11.5px;
          letter-spacing: 0.12em;
          text-transform: uppercase;
          color: var(--ch-soft, #6d655b);
          margin: 16px 0 10px;
          font-weight: 600;
        }
        h2 span {
          text-transform: none;
          letter-spacing: 0;
          font-weight: 400;
          color: var(--ch-faint, #a59b8e);
          margin-left: 6px;
        }
        .left,
        .right {
          display: flex;
          flex-direction: column;
        }
        .left h2:first-child,
        .feed h2:first-child {
          margin-top: 0;
        }
        .circle {
          display: grid;
          grid-template-columns: 1fr 1fr;
          gap: 6px;
        }
        .circle-item {
          height: 40px;
          border-radius: 999px;
          overflow: hidden;
          border: 1px solid var(--ch-rule, #e8dfd2);
        }
        .list {
          display: flex;
          flex-direction: column;
          gap: 14px;
        }
        .tiles {
          display: grid;
          grid-template-columns: 1fr 1fr;
          gap: 8px;
        }
        .tile {
          height: 130px;
          border-radius: 14px;
          overflow: hidden;
          border: 1px solid var(--ch-rule, #e8dfd2);
        }
        .rows {
          display: flex;
          flex-direction: column;
          gap: 6px;
        }
        .row {
          height: 52px;
          border-radius: 12px;
          overflow: hidden;
          border: 1px solid var(--ch-rule, #e8dfd2);
        }
        @media (max-width: 1100px) {
          .cols {
            grid-template-columns: minmax(0, 1fr) minmax(260px, 320px);
          }
          .left {
            display: none;
          }
        }
        @media (max-width: 720px) {
          .cols {
            grid-template-columns: 1fr;
            padding: 16px;
          }
          .right,
          .left {
            position: static;
          }
          .tag,
          .viewer {
            display: none;
          }
        }
      </style>
    </template>
  };

  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <div class='chip'><strong>Chorus</strong>
        · @{{@model.viewerHandle}}
        ·
        {{@model.followingHandles.length}}
        followed</div>
      <style scoped>
        .chip {
          padding: 12px 14px;
          font-family: var(--ch-sans, 'Inter', system-ui, sans-serif);
          background: var(--ch-paper, #f7f2ea);
          color: var(--ch-ink, #1e1a16);
        }
        strong {
          font-family: var(--ch-serif, 'Fraunces', Georgia, serif);
          font-style: italic;
        }
      </style>
    </template>
  };

  static fitted = class Fitted extends Component<typeof this> {
    <template>
      <div class='tile'>
        <span class='mark' aria-hidden='true'><i></i><i></i><i></i></span>
        <strong>Chorus</strong>
        <span>@{{@model.viewerHandle}}</span>
      </div>
      <style scoped>
        .tile {
          box-sizing: border-box;
          height: 100%;
          display: flex;
          align-items: center;
          gap: 8px;
          padding: 8px 12px;
          overflow: hidden;
          background: var(--ch-paper, #f7f2ea);
          color: var(--ch-ink, #1e1a16);
          font-family: var(--ch-sans, 'Inter', system-ui, sans-serif);
        }
        .mark {
          display: inline-flex;
          gap: 2px;
          align-items: flex-end;
          height: 16px;
        }
        .mark i {
          display: block;
          width: 4px;
          height: 10px;
          border-radius: 2px;
          background: var(--ch-accent, #e0533d);
        }
        .mark i:nth-child(2) {
          height: 16px;
          background: var(--ch-butter, #f2c45a);
        }
        .mark i:nth-child(3) {
          height: 12px;
          background: var(--ch-teal, #1f6e6a);
        }
        strong {
          font-family: var(--ch-serif, 'Fraunces', Georgia, serif);
          font-style: italic;
          font-size: 18px;
        }
        span {
          font-size: 12px;
          color: var(--ch-soft, #6d655b);
        }
      </style>
    </template>
  };
}
