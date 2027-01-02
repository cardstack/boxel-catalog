import { array, fn } from '@ember/helper';
import { on } from '@ember/modifier';
import { tracked } from '@glimmer/tracking';
import { htmlSafe } from '@ember/template';
import type { TemplateOnlyComponent } from '@ember/component/template-only';
import { modifier } from 'ember-modifier';
import {
  CardDef,
  Component,
  contains,
  field,
  getRelationshipMembershipState,
  linksTo,
  linksToMany,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import {
  OperationsError,
  card,
  instance,
  linkTo,
  operation,
  operations,
  params,
  type OperationDeclaration,
} from '@cardstack/base/operations';
import { codeRef, type Query, realmURL } from '@cardstack/runtime-common';
import { eq } from '@cardstack/boxel-ui/helpers';
import { Alert } from '@cardstack/pretui/components/alert';
import { Button } from '@cardstack/pretui/components/button';
import { Tooltip } from '@cardstack/pretui/components/tooltip';
import FilterIcon from '@cardstack/boxel-icons/filter';
import LockIcon from '@cardstack/boxel-icons/lock';
import StickyNoteIcon from '@cardstack/boxel-icons/sticky-note';
// Choreo and glimmer-motion come from the host, which shims them into every
// realm — never a copy bundled into the realm.
import { Choreo } from '@cardstack/choreo';
import { motion } from 'glimmer-motion';
import { CONTACT_SPHERES, ReferralPartner } from './referral-partner';

// @ts-ignore import.meta is host-supported
const here: string = import.meta.url;
// The cards live in a chapter's own realm, not in this code realm, so every
// search and create goes to the realm of the card being shown.
function realmsOf(card: CardDef): string[] {
  let href = card[realmURL]?.href;
  return href ? [href] : [];
}
const PARTNER = codeRef(here, './referral-partner', 'ReferralPartner');
const PLACEMENT = codeRef(here, './funnel-board', 'FunnelPlacement');

export type Stage = 'visibility' | 'credibility1' | 'credibility2' | 'profit';

// What a name has to have earned to sit in each band. A name with no
// placement waits in the Names tray above the funnel.
const STAGES: {
  id: Stage;
  label: string;
  short: string;
  criterion: string;
}[] = [
  {
    id: 'visibility',
    label: 'Visibility',
    short: 'V',
    criterion: '121 Complete',
  },
  {
    id: 'credibility1',
    label: 'Credibility 1',
    short: 'C1',
    criterion: 'You have tried product/service',
  },
  {
    id: 'credibility2',
    label: 'Credibility 2',
    short: 'C2',
    criterion: 'Introduced a friend to product/service',
  },
  {
    id: 'profit',
    label: 'Profit $',
    short: '$',
    criterion: 'Referred Business',
  },
];

function isStage(value: unknown): value is Stage {
  return STAGES.some((s) => s.id === value);
}

function stageLabel(stage: string | undefined) {
  return STAGES.find((s) => s.id === stage)?.label ?? 'Names';
}

// Header colours for the contact spheres, in the chapter's order. Any other
// name (an older card, "Other") gets one by hash, so it is stable per name.
export function toneOf(sphere: string) {
  let i = CONTACT_SPHERES.indexOf(sphere);
  if (i >= 0) return i % 8;
  let h = 0;
  for (let i = 0; i < sphere.length; i++)
    h = (h * 31 + sphere.charCodeAt(i)) >>> 0;
  return h % 8;
}

// The partner a placement names, read off the link itself so it is known
// before (and whether or not) the linked card has loaded. Waiting for the load
// would show a placed name in the roster for one render and fly it out.
function partnerIdOf(p: FunnelPlacement): string | undefined {
  let ref = getRelationshipMembershipState(p, 'partner').membership?.[0]
    ?.reference;
  if (ref && p.id) return new URL(ref, p.id).href;
  return ref ?? p.partner?.id;
}

// One placement per partner, for everything that draws or scores a board. Two
// tabs can add the same partner twice, so the lowest id wins whatever order
// they arrive in. Owners don't count on their own board.
export function placementsByPartner(
  placements: (FunnelPlacement | undefined)[] | undefined,
  ownerId: string | undefined,
): Map<string, FunnelPlacement> {
  let out = new Map<string, FunnelPlacement>();
  for (let p of placements ?? []) {
    if (!p || !isStage(p.stage)) continue;
    let pid = partnerIdOf(p) ?? p.id;
    if (!pid || pid === ownerId) continue;
    let kept = out.get(pid);
    if (!kept || (p.id ?? '') < (kept.id ?? '')) out.set(pid, p);
  }
  return out;
}

// Whose board it is, read off the link like partnerIdOf.
export function ownerIdOf(board: Partial<FunnelBoard>): string | undefined {
  let ref = getRelationshipMembershipState(board as FunnelBoard, 'owner')
    .membership?.[0]?.reference;
  if (ref && board.id) return new URL(ref, board.id).href;
  return ref ?? board.owner?.id;
}

// A partner's photo URL, read off the stored link like partnerIdOf: cards from
// a live search don't load their photo link, so `partner.photo` stays empty.
function photoOf(p: ReferralPartner): string | undefined {
  let ref = getRelationshipMembershipState(p, 'photo').membership?.[0]
    ?.reference;
  if (ref && p.id) return new URL(ref, p.id).href;
  return p.photo?.url ?? undefined;
}

// `--cols` per sphere count, cached: a fresh SafeString every render would
// rewrite the attribute and cut a Choreo pass.
const COLS = new Map<number, ReturnType<typeof htmlSafe>>();
function colsStyle(n: number) {
  let out = COLS.get(n);
  if (!out) {
    out = htmlSafe(`--cols: ${Math.max(n, 1)}`);
    COLS.set(n, out);
  }
  return out;
}

function refusalMessage(err: unknown) {
  if (err instanceof OperationsError) return err.detail ?? err.message;
  return err instanceof Error ? err.message : String(err);
}

// Name (stage) ↔ whose board, in one line, the stage pill in its band colour.
const PlacementLine: TemplateOnlyComponent<{
  Args: { model: Partial<FunnelPlacement> | undefined };
}> = <template>
  <div class='line'>
    <strong class='name'>{{@model.partner.name}}</strong>
    <span class='pill stage-{{@model.stage}}'>{{stageLabel @model.stage}}</span>
    <span class='link' aria-label='on'>↔</span>
    <span class='board'>{{@model.board.ownerName}}</span>
  </div>
  <style scoped>
    .line {
      display: flex;
      align-items: center;
      gap: 0.5em;
      min-width: 0;
      padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
      white-space: nowrap;
    }
    .name,
    .board {
      overflow: hidden;
      text-overflow: ellipsis;
      min-width: 0;
    }
    .name {
      font-weight: 700;
    }
    .pill {
      flex: none;
      padding: 0.15em 0.6em;
      border-radius: 999px;
      font-size: 0.75em;
      font-weight: 700;
      color: #fff;
      background: #6b7280;
    }
    .stage-visibility {
      background: #29b6f6;
      color: #04223a;
    }
    .stage-credibility1 {
      background: #1a72c9;
    }
    .stage-credibility2 {
      background: #0c3a8c;
    }
    .stage-profit {
      background: #071a4a;
    }
    .link {
      flex: none;
      font-size: 1.25em;
      line-height: 1;
      color: var(--muted-foreground);
    }
    .board {
      color: var(--muted-foreground);
    }
  </style>
</template>;

// One sticker on one member's board. Only ever minted, moved and removed by the
// named operations below, so a later RealmPolicy can grant members exactly
// those and nothing else.
export class FunnelPlacement extends CardDef {
  static displayName = 'Funnel Placement';
  static icon = StickyNoteIcon;

  @field board = linksTo(() => FunnelBoard);
  @field partner = linksTo(() => ReferralPartner);
  @field stage = contains(StringField);
  @field ownerId = contains(StringField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: FunnelPlacement) {
      let name = this.partner?.name;
      return name ? `${name} · ${stageLabel(this.stage)}` : 'Funnel Placement';
    },
  });

  @operation static moveReferralPartnerToStage = {
    base: 'transform',
    params: { stage: StringField },
    set: { stage: params('stage') },
  } satisfies OperationDeclaration;

  @operation static removeFromBoard = {
    base: 'delete',
  } satisfies OperationDeclaration;

  static isolated = class Isolated extends Component<typeof this> {
    <template>
      <div class='page'><PlacementLine @model={{@model}} /></div>
      <style scoped>
        .page {
          padding: var(--boxel-sp-xl);
          font-size: var(--boxel-font-size-lg);
        }
      </style>
    </template>
  };

  static embedded = class Embedded extends Component<typeof this> {
    <template><PlacementLine @model={{@model}} /></template>
  };

  static fitted = class Fitted extends Component<typeof this> {
    <template>
      <div class='fit'><PlacementLine @model={{@model}} /></div>
      <style scoped>
        .fit {
          height: 100%;
          display: flex;
          align-items: center;
          padding: 0 var(--boxel-sp-sm);
          overflow: hidden;
        }
      </style>
    </template>
  };
}

type Entry = {
  id: string;
  partner: ReferralPartner;
  photo?: string;
  stage: Stage | null;
  placementId?: string;
  placement?: FunnelPlacement;
};
type Override = { stage: Stage | null; placementId?: string };

// The two live searches every format of a board reads: the chapter roster, and
// this board's placements. Formats extend this rather than repeat it.
class BoardData extends Component<typeof FunnelBoard> {
  partners = this.args.context?.getCards(
    this,
    () => ({
      filter: { type: PARTNER },
      sort: [{ by: 'name', on: PARTNER, direction: 'asc' }],
    }),
    () => realmsOf(this.args.model as CardDef),
    { isLive: true },
  );

  placements = this.args.context?.getCards(
    this,
    (): Query => ({
      filter: {
        every: [
          { type: PLACEMENT },
          { on: PLACEMENT, eq: { 'board.id': this.args.model.id ?? '' } },
        ],
      },
    }),
    () => realmsOf(this.args.model as CardDef),
    { isLive: true },
  );

  get partnerList(): ReferralPartner[] {
    let owner = ownerIdOf(this.args.model);
    return ((this.partners?.instances ?? []) as ReferralPartner[]).filter(
      (p) => p.id !== owner,
    );
  }

  // partner id → its placement, as the realm last reported it
  get stored(): Map<string, FunnelPlacement> {
    return placementsByPartner(
      this.placements?.instances as FunnelPlacement[] | undefined,
      ownerIdOf(this.args.model),
    );
  }

  // Counts for the summary formats read the board's query-backed
  // `placements`, which the index resolves before it prerenders; a component
  // getCards is not waited for there and would bake zeros into the tile.
  get counts() {
    let c = { visibility: 0, credibility1: 0, credibility2: 0, profit: 0 };
    let placed = placementsByPartner(
      this.args.model.placements,
      ownerIdOf(this.args.model),
    );
    for (let p of placed.values()) c[p.stage as Stage]++;
    return c;
  }

  get visibility(): number {
    return this.counts.visibility;
  }

  get progressed() {
    let c = this.counts;
    return c.credibility1 + c.credibility2 + c.profit;
  }
}

const FLIGHT = { bounce: 0.18, visualDuration: 0.45 };
const DRAG_SLOP = 6; // px before a press becomes a drag
const HOLD = 280; // ms a finger must rest before it drags instead of scrolls

class FunnelIsolated extends BoardData {
  @tracked selectedId: string | null = null;
  @tracked overrides = new Map<string, Override>();
  @tracked busy = new Set<string>();
  @tracked refusal: string | undefined;
  @tracked announcement = '';
  @tracked adding = false;
  @tracked saving = false;
  // the click a browser sends after a drag ends is not a tap
  private suppressClickUntil = -1;
  // the sticker being dragged right now, if any (not tracked: no render reads it)
  private activeDrag: string | null = null;

  // Safety net: a press on the board while nothing is being dragged clears
  // any drag state a lost gesture left behind.
  staleGuard = modifier<{ Element: HTMLElement }>((root) => {
    root.addEventListener('pointerdown', this.clearStaleDrag, true);
    return () =>
      root.removeEventListener('pointerdown', this.clearStaleDrag, true);
  });

  clearStaleDrag = (event: Event) => {
    if (this.activeDrag) return;
    let root = (event.currentTarget as HTMLElement | null) ?? null;
    if (!root?.hasAttribute('data-dragging')) return;
    delete root.dataset.dragging;
    for (let n of root.querySelectorAll<HTMLElement>('[data-dragging]')) {
      delete n.dataset.dragging;
      n.style.translate = '';
    }
    for (let n of root.querySelectorAll<HTMLElement>('[data-over]')) {
      delete n.dataset.over;
    }
  };
  private loadedOnce = false;

  get board() {
    return this.args.model as FunnelBoard;
  }

  // Hide the affordances only on a definite no; `undefined` is "not asked yet".
  get canWrite() {
    return (
      this.args.context?.canInvoke?.('addReferralPartner', this.board) !== false
    );
  }

  get canCreate() {
    return (
      this.args.context?.canInvoke?.('createReferralPartner', this.board) !==
      false
    );
  }

  contactSpheres = CONTACT_SPHERES;

  toggleAdding = () => {
    this.adding = !this.adding;
  };

  createPartner = async (event: Event) => {
    event.preventDefault();
    let form = event.target as HTMLFormElement;
    let data = new FormData(form);
    let value = (k: string) => String(data.get(k) ?? '').trim();
    let name = value('name');
    this.refusal = undefined;
    this.saving = true;
    try {
      await operations<typeof FunnelBoard>(this.board).createReferralPartner({
        name,
        contactSphere: value('contactSphere'),
        classification: value('classification'),
      });
      form.reset();
      this.adding = false;
      this.announcement = `${name} added to Names.`;
    } catch (err) {
      this.refusal = `Could not add ${name}: ${refusalMessage(err)}`;
    } finally {
      this.saving = false;
    }
  };

  get reduceMotion() {
    return (
      typeof matchMedia === 'function' &&
      matchMedia('(prefers-reduced-motion: reduce)').matches
    );
  }

  // The region mounts once both searches have answered, and stays mounted
  // through every live refresh after — otherwise the first placements to
  // arrive would fly out of the roster on load.
  get ready() {
    if (
      !this.loadedOnce &&
      this.partners &&
      !this.partners.isLoading &&
      this.placements &&
      !this.placements.isLoading
    ) {
      this.loadedOnce = true;
    }
    return this.loadedOnce;
  }

  get entries(): Entry[] {
    let stored = this.stored;
    return this.partnerList.map((partner) => {
      let placement = stored.get(partner.id);
      let o = this.overrides.get(partner.id);
      let stage: Stage | null = o
        ? o.stage
        : isStage(placement?.stage)
          ? placement!.stage
          : null;
      return {
        id: partner.id,
        partner,
        photo: photoOf(partner),
        stage,
        placement,
        placementId: o?.placementId ?? placement?.id,
      };
    });
  }

  get spheres() {
    let groups = new Map<string, Entry[]>();
    for (let e of this.entries) {
      let name = e.partner.contactSphere || 'Other';
      if (!groups.has(name)) groups.set(name, []);
      groups.get(name)!.push(e);
    }
    return [...groups.entries()]
      .sort(([a], [b]) => a.localeCompare(b))
      .map(([name, entries]) => ({
        name,
        tone: `tone-${toneOf(name)}`,
        edge: `edge-${toneOf(name)}`,
        entries,
        waiting: entries.filter((e) => !e.stage),
      }));
  }

  // Every stage row keeps the roster's sphere columns, so a name only ever
  // travels down its own column.
  get rows() {
    let spheres = this.spheres;
    return STAGES.map((s) => {
      let cells = spheres.map((sp) => ({
        name: sp.name,
        edge: sp.edge,
        entries: sp.entries.filter((e) => e.stage === s.id),
      }));
      return {
        ...s,
        count: cells.reduce((n, c) => n + c.entries.length, 0),
        cells,
      };
    });
  }

  get boardStyle() {
    return colsStyle(this.spheres.length);
  }

  get selected(): Entry | undefined {
    return this.entries.find((e) => e.id === this.selectedId);
  }

  isBusy = (id: string) => this.busy.has(id);

  stickerLabel = (e: Entry) =>
    `${e.partner.name}, ${e.partner.classification}. In ${stageLabel(
      e.stage ?? undefined,
    )}.${this.canWrite ? ' Press to choose a stage.' : ''}`;

  // ── click / keyboard path ───────────────────────────────────────────
  pick = (id: string, event: Event) => {
    if (event.timeStamp < this.suppressClickUntil) return;
    if (!this.canWrite) return;
    this.selectedId = this.selectedId === id ? null : id;
  };

  clearSelection = () => {
    this.selectedId = null;
  };

  onKey = (event: Event) => {
    if ((event as KeyboardEvent).key === 'Escape') this.selectedId = null;
  };

  sendSelected = (stage: Stage | null) => {
    let id = this.selectedId;
    this.selectedId = null;
    if (id) this.place(id, stage);
  };

  // ── drag path (mouse, pen, and touch after a short hold) ───────────
  drag = modifier<{ Element: HTMLElement; Args: { Positional: [string] } }>(
    (el, [id]) => {
      let start: {
        x: number;
        y: number;
        t: number;
        pointerId: number;
        touch: boolean;
      } | null = null;
      let dragging = false;
      let over: HTMLElement | null = null;
      let scroller: HTMLElement | null = null;
      let scroll0 = 0;
      let last = { x: 0, y: 0 };
      // The nearest ancestor that scrolls — the stack item in operator mode,
      // the document on a phone.
      let findScroller = () => {
        for (let n = el.parentElement; n; n = n.parentElement) {
          let oy = getComputedStyle(n).overflowY;
          if (
            (oy === 'auto' || oy === 'scroll') &&
            n.scrollHeight > n.clientHeight
          ) {
            return n;
          }
        }
        return (el.ownerDocument.scrollingElement as HTMLElement) ?? null;
      };
      let place = () => {
        if (!start) return;
        let dx = last.x - start.x;
        let dy = last.y - start.y + ((scroller?.scrollTop ?? 0) - scroll0);
        el.style.translate = `${dx}px ${dy}px`;
        setOver(zoneAt(last.x, last.y));
      };
      let root = () => el.closest<HTMLElement>('.vcp');

      let zoneAt = (x: number, y: number) => {
        for (let hit of el.ownerDocument.elementsFromPoint(x, y)) {
          if (el.contains(hit)) continue;
          return (hit as HTMLElement).closest<HTMLElement>('[data-drop]');
        }
        return null;
      };
      let setOver = (zone: HTMLElement | null) => {
        if (zone === over) return;
        // data-, not a class: Glimmer re-renders `class` and would drop it
        delete over?.dataset.over;
        if (zone) zone.dataset.over = '';
        over = zone;
      };
      let snapBack = () => {
        let from = el.style.translate;
        el.style.translate = '';
        if (from && !this.reduceMotion) {
          el.animate([{ translate: from }, { translate: '0px 0px' }], {
            duration: 220,
            easing: 'cubic-bezier(.2,.8,.2,1)',
          });
        }
      };
      let doc = el.ownerDocument;
      let end = () => {
        start = null;
        dragging = false;
        setOver(null);
        delete el.dataset.dragging;
        delete root()?.dataset.dragging;
        if (this.activeDrag === id) this.activeDrag = null;
        detach();
      };

      let down = (e: PointerEvent) => {
        if (e.button !== 0 || !this.canWrite || this.busy.has(id)) return;
        start = {
          x: e.clientX,
          y: e.clientY,
          t: e.timeStamp,
          pointerId: e.pointerId,
          touch: e.pointerType === 'touch',
        };
        // Follow the drag on the document, not through pointer capture: a
        // re-render that moves this element in the DOM (a live search landing
        // after an index) silently drops capture, and the release then goes
        // to the cell under the sticker — leaving it frozen mid-drag.
        attach();
      };
      let move = (e: PointerEvent) => {
        if (!start || e.pointerId !== start.pointerId) return;
        let dx = e.clientX - start.x;
        let dy = e.clientY - start.y;
        if (!dragging) {
          if (Math.hypot(dx, dy) < DRAG_SLOP) return;
          if (start.touch && e.timeStamp - start.t < HOLD) {
            start = null; // a quick swipe is a scroll
            return;
          }
          dragging = true;
          scroller = findScroller();
          scroll0 = scroller?.scrollTop ?? 0;
          // Drag state lives in data- attributes. Clearing the selection
          // below re-renders this sticker, and Glimmer rewrites its `class`
          // from the template — a class added here would vanish, dropping
          // the sticker's z-index under the rows it is dragged across.
          el.dataset.dragging = '';
          let r = root();
          if (r) r.dataset.dragging = '';
          this.activeDrag = id;
          this.selectedId = null;
        }
        e.preventDefault();
        last = { x: e.clientX, y: e.clientY };
        // Near the top or bottom edge, each move nudges the page along so a
        // name can travel from the roster to Profit on a phone.
        if (scroller) {
          let box =
            scroller === el.ownerDocument.scrollingElement
              ? { top: 0, bottom: el.ownerDocument.defaultView!.innerHeight }
              : scroller.getBoundingClientRect();
          let edge = 56;
          if (e.clientY > box.bottom - edge) scroller.scrollTop += 14;
          else if (e.clientY < box.top + edge) scroller.scrollTop -= 14;
        }
        place();
      };
      // A touch that has rested long enough must not scroll the page.
      let touchMove = (e: TouchEvent) => {
        if (dragging || (start?.touch && e.timeStamp - start.t >= HOLD)) {
          e.preventDefault();
        }
      };
      let up = (e: PointerEvent) => {
        if (!start || e.pointerId !== start.pointerId) return;
        if (!dragging) {
          start = null;
          detach();
          return;
        }
        this.suppressClickUntil = e.timeStamp + 500;
        let target = over?.dataset.drop;
        let current = this.entries.find((x) => x.id === id)?.stage ?? null;
        let next: Stage | null | undefined =
          target === 'palette' ? null : isStage(target) ? target : undefined;
        end();
        if (next === undefined || next === current) {
          snapBack();
        } else {
          // The sticker stays where it was dropped; the re-render moves it to
          // its new home and the score flies it there from this spot.
          this.place(id, next);
        }
      };
      let cancel = () => {
        if (dragging) snapBack();
        end();
      };

      // Only the press is heard on the sticker; one drag's moves, release and
      // cancel are heard on the document, in the capture phase so nothing on
      // the page can swallow them.
      let attached = false;
      function attach() {
        if (attached) return;
        attached = true;
        doc.addEventListener('pointermove', move, true);
        doc.addEventListener('pointerup', up, true);
        doc.addEventListener('pointercancel', cancel, true);
        doc.addEventListener('touchmove', touchMove, {
          capture: true,
          passive: false,
        });
      }
      function detach() {
        if (!attached) return;
        attached = false;
        doc.removeEventListener('pointermove', move, true);
        doc.removeEventListener('pointerup', up, true);
        doc.removeEventListener('pointercancel', cancel, true);
        doc.removeEventListener('touchmove', touchMove, true);
      }

      el.addEventListener('pointerdown', down);
      return () => {
        el.removeEventListener('pointerdown', down);
        // This modifier re-runs on the SAME element whenever a live search
        // lands (an index finishing rebuilds every entry, so its argument is
        // invalidated even though the id is unchanged). A drag in progress
        // must survive that: its document listeners keep running and end it
        // on release. Only a sticker that has left the page is cleaned up
        // here — never left marked as dragging, offset, and deaf to the
        // pointer.
        if (el.isConnected) return;
        if (dragging) el.style.translate = '';
        end();
      };
    },
  );

  // ── writes: always through the named operations ────────────────────
  private setOverride(id: string, value: Override | undefined) {
    let next = new Map(this.overrides);
    if (value) next.set(id, value);
    else next.delete(id);
    this.overrides = next;
  }

  private setBusy(id: string, on: boolean) {
    let next = new Set(this.busy);
    if (on) next.add(id);
    else next.delete(id);
    this.busy = next;
  }

  // Drop overrides the live search has caught up with.
  // ponytail: pruned on the next action, not when the search lands; a second
  // tab moving the same partner meanwhile is shown late. Prune in a resource
  // if that ever matters.
  private prune() {
    let stored = this.stored;
    let next = new Map(this.overrides);
    for (let [id, o] of next) {
      let s = stored.get(id);
      if ((s?.stage ?? null) === o.stage && (!o.stage || s)) next.delete(id);
    }
    this.overrides = next;
  }

  private async placementCard(entry: Entry): Promise<FunnelPlacement> {
    if (entry.placement && entry.placement.id === entry.placementId) {
      return entry.placement;
    }
    let loaded = entry.placementId
      ? await this.args.context?.store.get(entry.placementId)
      : undefined;
    if (!(loaded instanceof FunnelPlacement)) {
      throw new Error(
        'That sticker is still being saved. Try again in a moment.',
      );
    }
    return loaded;
  }

  place = async (id: string, stage: Stage | null) => {
    let entry = this.entries.find((e) => e.id === id);
    if (!entry || entry.stage === stage || this.busy.has(id)) return;
    this.prune();
    let before = this.overrides.get(id);
    this.refusal = undefined;
    this.setBusy(id, true);
    this.setOverride(id, { stage, placementId: entry.placementId });
    let name = entry.partner.name;
    try {
      if (stage === null) {
        let placement = await this.placementCard(entry);
        await operations<typeof FunnelPlacement>(placement).removeFromBoard();
        this.setOverride(id, { stage: null });
        this.announcement = `${name} is back in Names.`;
      } else if (!entry.placementId) {
        let result = await operations<typeof FunnelBoard>(
          this.board,
        ).addReferralPartner({ partner: id, stage });
        this.setOverride(id, { stage, placementId: result.id });
        this.announcement = `${name} added to ${stageLabel(stage)}.`;
      } else {
        let placement = await this.placementCard(entry);
        await operations<typeof FunnelPlacement>(
          placement,
        ).moveReferralPartnerToStage({ stage });
        this.announcement = `${name} moved to ${stageLabel(stage)}.`;
      }
    } catch (err) {
      this.setOverride(id, before);
      this.refusal = `Could not move ${name}: ${refusalMessage(err)}`;
    } finally {
      this.setBusy(id, false);
    }
  };

  <template>
    {{! template-lint-disable no-invalid-interactive }}
    <div class='vcp' {{on 'keydown' this.onKey}} {{this.staleGuard}}>
      <header class='top'>
        <h1>VCP Funnel</h1>
        <p class='owner'>{{if @model.ownerName @model.ownerName 'Member'}}'s
          board</p>
        {{#if this.canWrite}}
          <p class='hint'>Drag a name down the funnel as the relationship grows.
            On a phone, tap a name, then choose its stage.</p>
        {{else}}
          <p class='view-only' role='status'>
            <span class='badge'><LockIcon
                width='14'
                height='14'
                aria-hidden='true'
              />View only</span>
            <span>Only
              {{if @model.ownerName @model.ownerName 'the owner'}}
              can move names on this board.</span>
          </p>
        {{/if}}
        {{#if this.canCreate}}
          <div class='add'>
            <Button
              @tone='primary'
              @appearance={{if this.adding 'outlined' 'accent'}}
              aria-expanded={{if this.adding 'true' 'false'}}
              {{on 'click' this.toggleAdding}}
            >{{if this.adding 'Cancel' '+ Add referral partner'}}</Button>
          </div>
          {{#if this.adding}}
            <form class='add-form' {{on 'submit' this.createPartner}}>
              <label>Name
                <input name='name' required autocomplete='off' />
              </label>
              <label>Contact sphere
                <select name='contactSphere' required>
                  <option value=''>Choose…</option>
                  {{#each this.contactSpheres as |n|}}
                    <option value={{n}}>{{n}}</option>
                  {{/each}}
                </select>
              </label>
              <label>Classification
                <input name='classification' autocomplete='off' />
              </label>
              <Button
                @tone='primary'
                @appearance='accent'
                type='submit'
                @disabled={{this.saving}}
              >{{if this.saving 'Adding…' 'Add'}}</Button>
            </form>
          {{/if}}
        {{/if}}
      </header>

      {{#if this.ready}}
        <Choreo @id='vcp-funnel' class='region' as |c|>
          <div
            class='board {{unless this.canWrite "read-only"}}'
            style={{this.boardStyle}}
          >
            <div class='tray-label'>Names</div>
            <section
              class='lane tray'
              data-drop='palette'
              aria-label='Names not yet on the funnel, by contact sphere'
            >
              {{#each this.spheres key='name' as |s|}}
                <div class='sphere {{s.edge}}'>
                  <h2 class='sphere-head {{s.tone}}'>{{s.name}}</h2>
                  <ul class='names'>
                    {{#each s.waiting key='id' as |e|}}
                      <li class='slot'>
                        <button
                          type='button'
                          class='sticker
                            {{if (eq this.selectedId e.id) "is-selected"}}
                            {{if (this.isBusy e.id) "is-busy"}}
                            {{if this.canWrite "can-drag"}}'
                          aria-pressed={{if
                            (eq this.selectedId e.id)
                            'true'
                            'false'
                          }}
                          aria-label={{this.stickerLabel e}}
                          {{motion id=e.id role='sticker'}}
                          {{this.drag e.id}}
                          {{on 'click' (fn this.pick e.id)}}
                        >
                          {{#if e.photo}}
                            <img
                              class='face'
                              src={{e.photo}}
                              alt=''
                              draggable='false'
                            />
                          {{/if}}
                          <strong>{{e.partner.name}}</strong>
                          <span>{{e.partner.classification}}</span>
                        </button>
                      </li>
                    {{/each}}
                  </ul>
                </div>
              {{else}}
                <p class='empty'>No chapter members yet.</p>
              {{/each}}
            </section>

            {{#each this.rows key='id' as |row|}}
              <div class='band band-{{row.id}}'>
                <Tooltip @content={{row.criterion}} @side='bottom'>
                  <button
                    type='button'
                    class='band-label'
                    aria-describedby='vcp-crit-{{row.id}}'
                  ><span class='band-text'>{{row.label}}</span></button>
                </Tooltip>
                <span
                  class='criterion'
                  id='vcp-crit-{{row.id}}'
                >{{row.criterion}}</span>
              </div>
              <section
                class='lane row row-{{row.id}}'
                data-drop={{row.id}}
                aria-label='{{row.label}}, {{row.count}} names'
              >
                {{#each row.cells key='name' as |cell|}}
                  <div class='cell {{cell.edge}}'>
                    {{#each cell.entries key='id' as |e|}}
                      <button
                        type='button'
                        class='sticker
                          {{if (eq this.selectedId e.id) "is-selected"}}
                          {{if (this.isBusy e.id) "is-busy"}}
                          {{if this.canWrite "can-drag"}}'
                        aria-pressed={{if
                          (eq this.selectedId e.id)
                          'true'
                          'false'
                        }}
                        aria-label={{this.stickerLabel e}}
                        {{motion id=e.id role='sticker'}}
                        {{this.drag e.id}}
                        {{on 'click' (fn this.pick e.id)}}
                      >
                        {{#if e.photo}}
                          <img
                            class='face'
                            src={{e.photo}}
                            alt=''
                            draggable='false'
                          />
                        {{/if}}
                        <strong>{{e.partner.name}}</strong>
                        <span>{{e.partner.classification}}</span>
                      </button>
                    {{/each}}
                  </div>
                {{/each}}
                {{#if this.canWrite}}
                  {{#unless row.count}}
                    <span class='drop-hint'>Drop names here</span>
                  {{/unless}}
                {{/if}}
              </section>
            {{/each}}
          </div>

          {{#unless this.reduceMotion}}
            <c.Sequence>
              {{! the element left behind is never a second skin }}
              <c.Hold @of={{c.counterpart 'sticker'}} @opacity={{0}} />
              <c.Hold @of={{c.moved 'sticker'}} @zIndex={{20}} />
              <c.Parallel>
                <c.Move
                  @of={{c.moved 'sticker'}}
                  @spring={{FLIGHT}}
                  @size={{false}}
                  @swap='none'
                />
                <c.Tween
                  @of={{c.inserted 'sticker'}}
                  @opacity={{array 0 1}}
                  @scale={{array 0.85 1}}
                  @duration={{0.25}}
                />
                <c.Tween
                  @of={{c.removed 'sticker'}}
                  @opacity={{0}}
                  @duration={{0.15}}
                />
                <c.Tween
                  @of={{c.kept 'sticker'}}
                  @opacity={{1}}
                  @scale={{1}}
                  @duration={{0.12}}
                />
              </c.Parallel>
            </c.Sequence>
          {{/unless}}
        </Choreo>
      {{else}}
        <p class='loading'>Loading the chapter roster…</p>
      {{/if}}

      {{#if this.selected}}
        <div class='actionbar' role='group' aria-label='Choose a stage'>
          <p class='picked'>Move
            <strong>{{this.selected.partner.name}}</strong>
            to</p>
          <div class='choices'>
            {{#each this.rows key='id' as |row|}}
              <Button
                @tone='primary'
                @appearance={{if
                  (eq this.selected.stage row.id)
                  'outlined'
                  'accent'
                }}
                @disabled={{eq this.selected.stage row.id}}
                {{on 'click' (fn this.sendSelected row.id)}}
              >{{row.label}}</Button>
            {{/each}}
            {{#if this.selected.stage}}
              <Button
                @tone='neutral'
                @appearance='outlined'
                {{on 'click' (fn this.sendSelected null)}}
              >Back to names</Button>
            {{/if}}
            <Button
              @tone='neutral'
              @appearance='plain'
              {{on 'click' this.clearSelection}}
            >Cancel</Button>
          </div>
        </div>
      {{/if}}

      {{#if this.refusal}}
        <Alert @tone='danger' @title='Not saved'>{{this.refusal}}</Alert>
      {{/if}}
      <p class='sr-only' role='status'>{{this.announcement}}</p>
    </div>

    <style scoped>
      .vcp {
        --v: #29b6f6;
        --c1: #1a72c9;
        --c2: #0c3a8c;
        --p: #071a4a;
        --frame: #1f8ae0;
        --ink: #0b1b33;
        --gap: 0.375rem;
        container: vcp / inline-size;
        min-height: 100%;
        padding: 1.25rem;
        background: #f4f7fb;
        color: var(--ink);
        display: flex;
        flex-direction: column;
        gap: 0.875rem;
      }
      .top h1 {
        margin: 0;
        font-size: 2rem;
        font-weight: 900;
        letter-spacing: 0.02em;
        line-height: 1;
      }
      .top p {
        margin: 0.25rem 0 0;
      }
      .owner {
        font-weight: 700;
      }
      .top {
        --primary: #1a72c9;
        --primary-foreground: #fff;
      }
      .add {
        margin-top: 0.5rem;
      }
      .add-form {
        margin-top: 0.5rem;
        display: flex;
        flex-wrap: wrap;
        align-items: flex-end;
        gap: 0.5rem 0.75rem;
        padding: 0.75rem;
        background: #fff;
        border: 1px solid #d5dde8;
        border-radius: 10px;
      }
      .add-form label {
        display: flex;
        flex-direction: column;
        gap: 0.25rem;
        flex: 1 1 10rem;
        font-size: 0.8125rem;
        font-weight: 600;
      }
      .add-form input,
      .add-form select {
        font: inherit;
        font-weight: 400;
        padding: 0.4rem 0.5rem;
        border: 1px solid #b9c5d6;
        border-radius: 6px;
      }
      .view-only {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 0.5rem;
        margin: 0.5rem 0 0;
        color: #4b5d76;
        font-size: 0.875rem;
      }
      .badge {
        display: inline-flex;
        align-items: center;
        gap: 0.25rem;
        padding: 0.125rem 0.5rem;
        border: 1px solid #c9d3e0;
        border-radius: 999px;
        background: #eef2f7;
        color: #0b1b33;
        font-size: 0.75rem;
        font-weight: 700;
        letter-spacing: 0.04em;
        text-transform: uppercase;
      }
      .hint,
      .loading {
        color: #4b5d76;
        font-size: 0.875rem;
      }
      /* One grid: the funnel column, then one column per contact sphere.
         Every lane is a subgrid of it, so the roster's columns run straight
         down through Credibility 1, Credibility 2 and Profit. */
      .board {
        display: grid;
        grid-template-columns:
          minmax(8.5rem, 24%)
          repeat(var(--cols, 1), minmax(5.75rem, 1fr));
        column-gap: var(--gap);
        row-gap: 4px;
        overflow-x: auto;
      }
      /* Opacity, not a filter: a filter would become the containing block for
         the flights' fixed-position sprites. */
      .board.read-only {
        opacity: 0.6;
        cursor: default;
        transition: opacity 0.2s ease;
      }
      .board.read-only:hover,
      .board.read-only:focus-within {
        opacity: 0.85;
      }
      .lane {
        grid-column: 2 / -1;
        display: grid;
        grid-template-columns: subgrid;
        padding: var(--gap) 0;
        background: var(--frame);
      }

      /* ── the funnel: one trapezoid per band, sharing the row's height ── */
      .band {
        --t: 0%;
        --b: 9%;
        display: grid;
        place-items: center;
        /* rem, not %: a grid item's % padding is of its whole grid area */
        padding: 0.5rem 1rem;
        isolation: isolate;
        color: #fff;
        text-align: center;
        line-height: 1.1;
        font-size: clamp(0.8rem, 1.9cqi, 1.45rem);
        position: sticky;
        left: 0;
        z-index: 3;
      }
      /* The trapezoid is painted on ::before, not clipped onto the band:
         a clip-path would also cut off the criterion tip inside it. */
      .band::before {
        content: '';
        position: absolute;
        inset: 0;
        z-index: -1;
        background: var(--band);
        clip-path: polygon(
          var(--t) 0,
          calc(100% - var(--t)) 0,
          calc(100% - var(--b)) 100%,
          var(--b) 100%
        );
      }
      /* the open tip hangs below its band; lift that band over the next one
         or the next band paints across the tip */
      .band:hover,
      .band:focus-within {
        z-index: 4;
      }
      /* the whole band is the hover region for the criterion tip */
      .band :deep(.pretui-tipwrap) {
        align-self: stretch;
        justify-self: stretch;
      }
      .band-label {
        width: 100%;
        height: 100%;
        display: grid;
        place-items: center;
        appearance: none;
        margin: 0;
        padding: 0.125rem 0.25rem;
        border: 0;
        border-radius: 4px;
        background: none;
        color: inherit;
        font: inherit;
        /* the band's lettering lives here, so the criterion tip beside it
           keeps the wording exactly as written */
        font-weight: 900;
        text-transform: uppercase;
        letter-spacing: 0.02em;
        line-height: inherit;
        cursor: help;
      }
      /* one word per line, as on the paper board: CREDIBILITY / 1 */
      .band-text {
        width: min-content;
      }
      .band-label:focus-visible {
        outline: 3px solid #ffd54a;
        outline-offset: 2px;
      }
      /* desktop: the criterion is the hover tip; the text stays for
         screen readers via aria-describedby */
      .criterion {
        display: none;
      }
      .band-visibility {
        --band: var(--v);
      }
      .band-credibility1 {
        --t: 9%;
        --b: 18%;
        --band: var(--c1);
      }
      .band-credibility2 {
        --t: 18%;
        --b: 27%;
        --band: var(--c2);
      }
      .band-profit {
        --t: 27%;
        --b: 34%;
        --band: var(--p);
      }

      /* ── the roster, in the Visibility band ── */
      /* the Names tray sits above the funnel, a neutral surface so it reads
         as "not on the funnel yet" */
      .tray {
        background: #dfe6ef;
      }
      .tray-label {
        display: grid;
        place-items: center;
        padding: 0.5rem;
        color: #4b5d76;
        font-weight: 900;
        letter-spacing: 0.08em;
        text-transform: uppercase;
        font-size: 0.875rem;
        position: sticky;
        left: 0;
        z-index: 3;
      }
      .row-visibility {
        background: var(--v);
      }
      /* each stage row carries its funnel band's colour across the board */
      .row-credibility1 {
        background: var(--c1);
      }
      .row-credibility2 {
        background: var(--c2);
      }
      .row-profit {
        background: var(--p);
      }
      .sphere {
        min-width: 0;
        /* no white body: the column sits on the Visibility blue, outlined
           like the stage cells (outline, so widths match and flights don't
           snap) */
        outline: 2px dashed var(--edge, rgb(255 255 255 / 0.7));
        outline-offset: -2px;
        display: flex;
        flex-direction: column;
      }
      .sphere-head {
        margin: 0;
        padding: 0.375rem 0.25rem;
        min-height: 2.5rem;
        display: grid;
        place-items: center;
        text-align: center;
        font-size: 0.6875rem;
        font-weight: 800;
        letter-spacing: 0.04em;
        text-transform: uppercase;
        line-height: 1.15;
        color: #fff;
      }
      .tone-0 {
        background: #8e2430;
      }
      .tone-1 {
        background: #c2307f;
      }
      .tone-2 {
        background: #e2701e;
      }
      .tone-3 {
        background: #f2dc2b;
        color: var(--ink);
      }
      .tone-4 {
        background: #13873d;
      }
      .tone-5 {
        background: #1e6fc0;
      }
      .tone-6 {
        background: #6b3fa0;
      }
      .tone-7 {
        background: #0f8b8d;
      }
      .edge-0 {
        --edge: #8e2430;
      }
      .edge-1 {
        --edge: #c2307f;
      }
      .edge-2 {
        --edge: #e2701e;
      }
      .edge-3 {
        --edge: #f2dc2b;
      }
      .edge-4 {
        --edge: #13873d;
      }
      .edge-5 {
        --edge: #1e6fc0;
      }
      .edge-6 {
        --edge: #6b3fa0;
      }
      .edge-7 {
        --edge: #0f8b8d;
      }
      .names {
        list-style: none;
        margin: 0;
        padding: 0.25rem;
        display: flex;
        flex-direction: column;
        gap: 0.25rem;
      }
      .slot {
        display: flex;
      }
      .hole {
        display: block;
        width: 100%;
        min-height: 2.75rem;
        border: 1.5px dashed rgb(255 255 255 / 0.85);
        border-radius: 3px;
      }

      /* ── the stage rows: one dashed cell per sphere column ── */
      .row {
        position: relative;
        outline: 2px dashed transparent;
        outline-offset: -4px;
      }
      .cell {
        min-width: 0;
        min-height: 6rem;
        padding: 0.25rem;
        display: flex;
        flex-direction: column;
        gap: 0.25rem;
        /* outline and shadow, not border: the sticker must be exactly as
           wide here as in the roster, or every flight snaps 2px at the end */
        /* the sphere's colour runs the whole column, roster to Profit */
        outline: 2px dashed var(--edge, rgb(255 255 255 / 0.55));
        outline-offset: -2px;
      }
      .drop-hint {
        position: absolute;
        inset: 0;
        display: grid;
        place-items: center;
        pointer-events: none;
        color: rgb(255 255 255 / 0.85);
        font-size: 0.8125rem;
        font-weight: 600;
      }
      .vcp[data-dragging] .row,
      .vcp[data-dragging] .tray {
        outline: 2px dashed rgb(255 255 255 / 0.7);
        outline-offset: -4px;
      }
      /* a light wash over the zone's own colour, so Profit stays navy */
      .vcp [data-over] {
        outline: 3px solid #ffd54a !important;
        background-image: linear-gradient(
          rgb(255 255 255 / 0.16),
          rgb(255 255 255 / 0.16)
        );
      }

      /* ── the sticker ── */
      .sticker {
        position: relative;
        appearance: none;
        margin: 0;
        width: 100%;
        min-height: 2.75rem;
        padding: 0.3rem 0.375rem;
        border: 1px solid #d5dde8;
        border-radius: 3px;
        background: #fff;
        box-shadow: 0 1px 2px rgb(11 27 51 / 0.25);
        color: var(--ink);
        font: inherit;
        line-height: 1.2;
        text-align: center;
        display: flex;
        flex-direction: column;
        justify-content: center;
        gap: 0.0625rem;
        user-select: none;
        -webkit-user-select: none;
        -webkit-touch-callout: none;
        touch-action: manipulation;
      }
      .sticker .face {
        align-self: center;
        width: 2rem;
        height: 2rem;
        margin-bottom: 0.125rem;
        border-radius: 50%;
        object-fit: cover;
        background: #eef2f7;
        pointer-events: none;
      }
      .sticker strong {
        font-size: 0.75rem;
        font-weight: 800;
      }
      .sticker span {
        font-size: 0.625rem;
        color: #44556d;
      }
      .sticker.can-drag {
        cursor: grab;
      }
      .sticker:focus-visible {
        outline: 3px solid #ffd54a;
        outline-offset: 2px;
      }
      .sticker.is-selected {
        outline: 3px solid #ffd54a;
        outline-offset: 1px;
        box-shadow: 0 6px 16px rgb(11 27 51 / 0.35);
      }
      .sticker.is-busy {
        opacity: 0.7;
      }
      .sticker[data-dragging] {
        z-index: 50;
        cursor: grabbing;
        pointer-events: none;
        box-shadow: 0 12px 24px rgb(11 27 51 / 0.4);
      }

      /* ── stage chooser ── */
      .actionbar {
        --primary: #1a72c9;
        --primary-foreground: #fff;
        position: sticky;
        bottom: 0;
        z-index: 30;
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 0.5rem 0.75rem;
        padding: 0.75rem;
        background: #fff;
        border: 1px solid #d5dde8;
        border-radius: 10px;
        box-shadow: 0 -4px 18px rgb(11 27 51 / 0.15);
      }
      .picked {
        margin: 0;
      }
      .choices {
        display: flex;
        flex-wrap: wrap;
        gap: 0.5rem;
      }
      .empty {
        grid-column: 1 / -1;
        color: #fff;
        margin: 0.5rem;
      }
      .sr-only {
        position: absolute;
        width: 1px;
        height: 1px;
        margin: -1px;
        overflow: hidden;
        clip-path: inset(50%);
        white-space: nowrap;
      }

      /* ── phone: each band becomes the header of its own row ── */
      @container vcp (width < 640px) {
        /* the sphere columns keep their width and the board scrolls sideways
           as one piece; each band becomes a header pinned to the left */
        .board {
          /* fixed width so the next column peeks in: there is more to see */
          grid-template-columns: repeat(var(--cols, 1), 6.5rem);
          row-gap: 0;
        }
        .lane {
          grid-column: 1 / -1;
        }
        .band {
          grid-column: 1 / -1;
          justify-self: start;
          width: calc(100cqi - 1.5rem);
          min-height: 2.5rem;
          padding: 0.25rem 1rem;
          font-size: 0.95rem;
          margin-top: 6px;
          place-items: center;
          align-content: center;
          gap: 0.125rem;
        }
        /* phones have no hover: print the criterion under the band name */
        .band-text {
          width: auto;
        }
        .criterion {
          display: block;
          font-size: 0.6875rem;
          font-weight: 600;
          text-transform: none;
          letter-spacing: 0;
          opacity: 0.9;
        }
        .band-visibility {
          --t: 0%;
          --b: 4%;
        }
        .tray-label {
          grid-column: 1 / -1;
          justify-self: start;
          width: calc(100cqi - 1.5rem);
        }
        .band-credibility1 {
          --t: 4%;
          --b: 8%;
        }
        .band-credibility2 {
          --t: 8%;
          --b: 12%;
        }
        .band-profit {
          --t: 12%;
          --b: 16%;
        }
        .cell {
          min-height: 4.5rem;
        }
        .top h1 {
          font-size: 1.5rem;
        }
        .vcp {
          padding: 0.75rem;
        }
      }
    </style>
  </template>
}

class FunnelEmbedded extends BoardData {
  <template>
    <div class='summary'>
      <div class='who'>
        <span class='eyebrow'>VCP funnel</span>
        <strong>{{@model.ownerName}}</strong>
      </div>
      <ol class='bands'>
        <li class='b b-v'><span>Visibility</span><b>{{this.visibility}}</b></li>
        <li class='b b-c1'><span>Credibility 1</span><b
          >{{this.counts.credibility1}}</b></li>
        <li class='b b-c2'><span>Credibility 2</span><b
          >{{this.counts.credibility2}}</b></li>
        <li class='b b-p'><span>Profit $</span><b
          >{{this.counts.profit}}</b></li>
      </ol>
    </div>
    <style scoped>
      .summary {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 0.75rem 1.25rem;
        padding: 0.75rem 1rem;
      }
      .who {
        display: flex;
        flex-direction: column;
        min-width: 8rem;
      }
      .eyebrow {
        font-size: 0.6875rem;
        font-weight: 800;
        letter-spacing: 0.1em;
        text-transform: uppercase;
        color: #4b5d76;
      }
      strong {
        font-size: 1.125rem;
      }
      .bands {
        list-style: none;
        margin: 0;
        padding: 0;
        display: flex;
        flex-wrap: wrap;
        gap: 0.375rem;
      }
      .b {
        display: flex;
        align-items: baseline;
        gap: 0.375rem;
        padding: 0.25rem 0.625rem;
        border-radius: 999px;
        color: #fff;
        font-size: 0.75rem;
        font-weight: 700;
      }
      .b b {
        font-size: 0.9375rem;
      }
      .b-v {
        background: #1f9fdc;
      }
      .b-c1 {
        background: #1a72c9;
      }
      .b-c2 {
        background: #0c3a8c;
      }
      .b-p {
        background: #071a4a;
      }
    </style>
  </template>
}

class FunnelFitted extends BoardData {
  <template>
    <article class='fit'>
      <ol class='funnel' aria-label='Names per stage'>
        <li class='fb fb-v'><span class='l'>V</span><b
          >{{this.visibility}}</b></li>
        <li class='fb fb-c1'><span class='l'>C1</span><b
          >{{this.counts.credibility1}}</b></li>
        <li class='fb fb-c2'><span class='l'>C2</span><b
          >{{this.counts.credibility2}}</b></li>
        <li class='fb fb-p'><span class='l'>$</span><b
          >{{this.counts.profit}}</b></li>
      </ol>
      <div class='txt'>
        <span class='eyebrow'>VCP funnel</span>
        <span class='owner'>{{@model.ownerName}}</span>
        <span class='meta'>{{this.progressed}} progressed</span>
      </div>
    </article>
    <style scoped>
      .fit {
        width: 100%;
        height: 100%;
        display: grid;
        grid-template-rows: auto minmax(0, 1fr);
        grid-template-areas: 'txt' 'funnel';
        gap: 6px;
        padding: 8px;
        overflow: hidden;
        background: #f4f7fb;
        color: #0b1b33;
      }
      .txt {
        grid-area: txt;
        display: flex;
        flex-direction: column;
        min-width: 0;
        overflow: hidden;
      }
      .eyebrow {
        font-size: 0.625rem;
        font-weight: 800;
        letter-spacing: 0.1em;
        text-transform: uppercase;
        color: #4b5d76;
      }
      .owner {
        font-weight: 800;
        font-size: 1rem;
        line-height: 1.15;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .meta {
        font-size: 0.75rem;
        color: #4b5d76;
        white-space: nowrap;
      }
      .funnel {
        grid-area: funnel;
        list-style: none;
        margin: 0;
        padding: 0;
        min-height: 0;
        display: flex;
        flex-direction: column;
        gap: 2px;
      }
      .fb {
        --t: 0%;
        --b: 9%;
        flex: 1 1 0;
        min-height: 0;
        display: flex;
        align-items: center;
        justify-content: center;
        gap: 0.35em;
        clip-path: polygon(
          var(--t) 0,
          calc(100% - var(--t)) 0,
          calc(100% - var(--b)) 100%,
          var(--b) 100%
        );
        color: #fff;
        font-size: clamp(0.625rem, 9cqh, 1.25rem);
        line-height: 1;
        overflow: hidden;
      }
      .fb .l {
        font-size: 0.7em;
        font-weight: 700;
        opacity: 0.85;
      }
      .fb b {
        font-weight: 900;
      }
      .fb-v {
        background: #29b6f6;
      }
      .fb-c1 {
        --t: 9%;
        --b: 18%;
        background: #1a72c9;
      }
      .fb-c2 {
        --t: 18%;
        --b: 27%;
        background: #0c3a8c;
      }
      .fb-p {
        --t: 27%;
        --b: 36%;
        background: #071a4a;
      }

      /* wide: funnel beside the text */
      @container fitted-card (aspect-ratio > 1.4) {
        .fit {
          grid-template-rows: minmax(0, 1fr);
          grid-template-columns: minmax(0, 0.9fr) minmax(0, 1.1fr);
          grid-template-areas: 'funnel txt';
          align-items: center;
          gap: 10px;
        }
        .funnel {
          height: 100%;
        }
        .fb {
          font-size: clamp(0.5625rem, 8cqh, 1.25rem);
        }
      }
      /* short strips: no labels inside the bands */
      @container fitted-card (height <= 80px) {
        .fb .l,
        .eyebrow {
          display: none;
        }
        .fit {
          padding: 4px 8px;
          gap: 1px;
        }
        .funnel {
          gap: 1px;
        }
      }
      /* badge: a glyph of a funnel, the name, the total */
      @container fitted-card (height <= 50px) {
        .fit {
          grid-template-columns: 2rem minmax(0, 1fr);
          grid-template-areas: 'funnel txt';
          align-items: center;
        }
        .fb b,
        .meta {
          display: none;
        }
        .owner {
          font-size: 0.875rem;
        }
      }
      @container fitted-card (width <= 170px) and (height <= 130px) {
        .meta {
          display: none;
        }
      }
    </style>
  </template>
}

// One member's VCP funnel: the whole chapter roster in Visibility, and the
// names they have progressed into Credibility 1, Credibility 2 and Profit.
export class FunnelBoard extends CardDef {
  static displayName = 'VCP Funnel Board';
  static icon = FilterIcon;
  static prefersWideFormat = true;

  // the member whose funnel this is; the board shows their name from their card
  @field owner = linksTo(() => ReferralPartner);
  @field ownerName = contains(StringField, {
    computeVia: function (this: FunnelBoard) {
      return this.owner?.name;
    },
  });
  // The owner's Boxel username — `maria`, not `@maria:boxel.ai`.
  // Editable by realm writers only (no grant reaches it). It names whose board
  // this is; it no longer gates edits, since anyone may edit any board.
  @field ownerUserName = contains(StringField);
  // The owner's Matrix id, built exactly as the policy builds it, so what the
  // board shows is what the policy checks.
  @field ownerAccount = contains(StringField, {
    computeVia: function (this: FunnelBoard) {
      return this.ownerUserName ? `@${this.ownerUserName}:boxel.ai` : '';
    },
  });
  // This board's stickers, for the summary formats. Read-only and stored
  // nowhere: the placements point at the board, not the other way round.
  @field placements = linksToMany(() => FunnelPlacement, {
    query: { filter: { eq: { 'board.id': '$this.id' } } },
  });

  @field cardTitle = contains(StringField, {
    computeVia: function (this: FunnelBoard) {
      return this.ownerName?.length
        ? `${this.ownerName}'s VCP Funnel`
        : 'VCP Funnel';
    },
  });

  // A new chapter member, straight onto the shared roster.
  @operation static createReferralPartner = {
    base: 'create',
    of: ReferralPartner,
    params: {
      name: StringField,
      contactSphere: StringField,
      classification: StringField,
    },
    fill: {
      name: params('name'),
      contactSphere: params('contactSphere'),
      classification: params('classification'),
    },
  } satisfies OperationDeclaration;

  @operation static addReferralPartner = {
    base: 'create',
    of: FunnelPlacement,
    params: { partner: linkTo(ReferralPartner), stage: StringField },
    fill: {
      partner: card(params('partner')),
      stage: params('stage'),
      board: instance('id'),
    },
  } satisfies OperationDeclaration;

  static isolated = FunnelIsolated;
  static embedded = FunnelEmbedded;
  static fitted = FunnelFitted;
}
