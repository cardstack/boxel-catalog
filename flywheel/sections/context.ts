// What every Flywheel section receives as @fw: the live collections, the time, and the write path.
// The app card (app.gts) implements it; sections never query or write on their own.
import type { CardDef } from '@cardstack/base/card-api';
import type {
  PostSample,
  Conversation,
  ResearchRequest,
  Interpretation,
  PostReading,
  Engager,
} from '../research';
import type { Play } from '../playbook';
import type { Account, Creator, Voice, Deal } from '../network';
import type { Idea, PostDraft } from '../plan';
import type { Format, Series, MediaAsset } from '../craft';
import type { Shipped, Launch, MorningShow, Ramble } from '../launch';
import type { PromoChannel } from '../channels';
import type { Todo } from '../todo';

export type SectionId =
  | 'today'
  | 'rubric'
  | 'ideas'
  | 'outcomes'
  | 'daily'
  | 'board'
  | 'compose'
  | 'media'
  | 'ramble'
  | 'studio'
  | 'pulse'
  | 'playbooks'
  | 'network'
  | 'channels'
  | 'posts'
  | 'evidence'
  | 'overview';

export interface FwApp {
  title?: string;
  campaign?: string;
  lede?: string;
  launchAt?: Date | string;
  horizonStart?: Date | string;
  sweepNote?: string;
  targetImpressions?: number;
  targetReplies?: number;
  targetBookmarks?: number;
  targetSignups?: number;
  budget?: number;
}

export interface FwData {
  // ── live collections (each a live search over this realm, newest data always) ──
  readonly convs: Conversation[];
  readonly requests: ResearchRequest[];
  readonly samples: PostSample[];
  readonly newSamples: PostSample[];
  readonly reads: Interpretation[];
  readonly drafts: PostDraft[];
  readonly ideas: Idea[];
  readonly plays: Play[];
  readonly accounts: Account[];
  readonly creators: Creator[];
  readonly voices: Voice[];
  readonly deals: Deal[];
  readonly formats: Format[];
  readonly series: Series[];
  readonly media: MediaAsset[];
  readonly shipped: Shipped[];
  readonly launches: Launch[];
  readonly shows: MorningShow[];
  readonly rambles: Ramble[];
  /** Where we can post (self-promo allowed) and where we only engage. */
  readonly channels: PromoChannel[];
  /** Todo cards: Content (Create card, Write post) and Engagement (Engage). */
  readonly todos: Todo[];
  /** Later metric readings of posts (Metric capture), oldest first. */
  readonly readings: PostReading[];
  /** Accounts that engaged with our posts (engagement checks), most followers first. */
  readonly engagers: Engager[];
  readonly loading: boolean;

  // ── time ──
  readonly now: Date;
  readonly launch: Date | null;
  readonly daysToLaunch: number;

  // ── the app card ──
  readonly app: FwApp;

  // ── navigation and rendering ──
  go: (section: SectionId) => void;
  /** Open any card in the host's stack (isolated). */
  open: (card: CardDef, e?: Event) => void;
  /** The component that renders a card: {{#let (@fw.cmp c) as |C|}}<C @format='embedded' />{{/let}} */
  cmp: (card: CardDef) => any;

  // ── writes ──
  /**
   * Run a write with a busy key and error/notice handling, e.g.
   * `this.args.fw.run('approve-' + d.id, () => operations(d).approve({}), 'Approved.')`.
   * Errors surface in the app's banner; never swallow them.
   */
  run: (
    key: string,
    fn: () => Promise<unknown>,
    done?: string,
  ) => Promise<void>;
  isBusy: (key: string) => boolean;
  /**
   * Load a card by id (e.g. one an operation just created) to set fields on it directly; field
   * assignments autosave. Link params can't be null in an operation, so a create carries only its
   * required links and the rest are set this way:
   *   let r = await fw.appOps.atomic((b) => [b.proposeDraft({ ...every param, null where unset })]);
   *   let draft = await fw.getCard(r[0].id); draft.conversation = conv; draft.play = play;
   */
  getCard: (id: string) => Promise<any>;
  /** operations(app card): newRequest, addIdea, proposeDraft (account link only), newConversation. */
  readonly appOps: any;
  notify: (message: string) => void;
}

export interface SectionSignature {
  Args: { fw: FwData };
}
