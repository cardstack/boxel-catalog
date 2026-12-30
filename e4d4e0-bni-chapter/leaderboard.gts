import {
  CardDef,
  Component,
  contains,
  field,
  getRelationshipMembershipState,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import { codeRef, realmURL } from '@cardstack/runtime-common';
import { Table } from '@cardstack/pretui/components/table';
import TrophyIcon from '@cardstack/boxel-icons/trophy';
import type { FunnelBoard, FunnelPlacement } from './funnel-board';

// @ts-ignore import.meta is host-supported
const here: string = import.meta.url;
// The cards live in a chapter's own realm, not in this code realm, so every
// search and create goes to the realm of the card being shown.
function realmsOf(card: CardDef): string[] {
  let href = card[realmURL]?.href;
  return href ? [href] : [];
}
const BOARD = codeRef(here, './funnel-board', 'FunnelBoard');

// Each name a member has placed on the funnel earns points by how far down it
// got: a deeper stage is harder to reach, so it is worth more.
const WEIGHT = {
  visibility: 1,
  credibility1: 2,
  credibility2: 3,
  profit: 4,
} as const;
type Stage = keyof typeof WEIGHT;

type Row = {
  id: string;
  rank: number;
  name: string;
  visibility: number;
  credibility1: number;
  credibility2: number;
  profit: number;
  score: number;
};

// A link's target id, read off the link so it is known before (and whether or
// not) the linked card loads; relative references resolve against the card.
function linkId(card: FunnelPlacement, field: 'partner') {
  let ref = getRelationshipMembershipState(card, field).membership?.[0]
    ?.reference;
  if (ref && card.id) return new URL(ref, card.id).href;
  return ref ?? card[field]?.id;
}

// Every funnel board already carries its own placements (its query-backed
// `placements` field), so the leaderboard reads each board and counts what it
// holds; a partner counts once per board.
function stageCounts(board: FunnelBoard) {
  let byPartner = new Map<string, Stage>();
  for (let p of (board.placements ?? []).filter(Boolean)) {
    let placement = p as FunnelPlacement;
    if (!(placement.stage && placement.stage in WEIGHT)) continue;
    byPartner.set(
      linkId(placement, 'partner') ?? placement.id,
      placement.stage as Stage,
    );
  }
  let c = { visibility: 0, credibility1: 0, credibility2: 0, profit: 0 };
  for (let stage of byPartner.values()) c[stage]++;
  return c;
}

export function rank(boards: FunnelBoard[]): Row[] {
  let rows = boards.map((b) => {
    let c = stageCounts(b);
    return {
      id: b.id,
      rank: 0,
      name: b.ownerName || 'Member',
      ...c,
      score:
        c.visibility * WEIGHT.visibility +
        c.credibility1 * WEIGHT.credibility1 +
        c.credibility2 * WEIGHT.credibility2 +
        c.profit * WEIGHT.profit,
    };
  });
  rows.sort((a, b) => b.score - a.score || a.name.localeCompare(b.name));
  // equal scores share a rank (1, 2, 2, 4)
  rows.forEach((r, i) => {
    r.rank = i > 0 && rows[i - 1].score === r.score ? rows[i - 1].rank : i + 1;
  });
  return rows;
}

class LeaderboardIsolated extends Component<typeof Leaderboard> {
  boards = this.args.context?.getCards(
    this,
    () => ({ filter: { type: BOARD } }),
    () => realmsOf(this.args.model as CardDef),
    { isLive: true },
  );

  get loading() {
    return !!this.boards?.isLoading;
  }

  get rows() {
    return rank((this.boards?.instances ?? []) as FunnelBoard[]);
  }

  <template>
    <article class='lb'>
      <h1 id='lb-heading'>Leaderboard</h1>
      <Table @labelledBy='lb-heading'>
        <:head>
          <tr>
            <th scope='col' class='num'>#</th>
            <th scope='col'>Name</th>
            <th scope='col' class='num'>Visibility</th>
            <th scope='col' class='num'>Credibility 1</th>
            <th scope='col' class='num'>Credibility 2</th>
            <th scope='col' class='num'>Profit $</th>
            <th scope='col' class='num'>Score</th>
          </tr>
        </:head>
        <:body>
          {{#each this.rows key='id' as |r|}}
            <tr>
              <td class='num'>{{r.rank}}</td>
              <th scope='row'>{{r.name}}</th>
              <td class='num'>{{r.visibility}}</td>
              <td class='num'>{{r.credibility1}}</td>
              <td class='num'>{{r.credibility2}}</td>
              <td class='num'>{{r.profit}}</td>
              <td class='num score'>{{r.score}}</td>
            </tr>
          {{else}}
            <tr>
              <td colspan='7' class='empty'>{{if
                  this.loading
                  'Loading…'
                  'No funnel boards yet.'
                }}</td>
            </tr>
          {{/each}}
        </:body>
      </Table>
      <p class='how'>Score = Visibility × 1 + Credibility 1 × 2 + Credibility 2
        × 3 + Profit × 4</p>
    </article>
    <style scoped>
      .lb {
        padding: 1.25rem;
        display: flex;
        flex-direction: column;
        gap: 0.75rem;
        color: #0b1b33;
      }
      h1 {
        margin: 0;
        font-size: 1.75rem;
        font-weight: 900;
      }
      .num {
        text-align: end;
        font-variant-numeric: tabular-nums;
      }
      .score {
        font-weight: 800;
      }
      .empty {
        color: #4b5d76;
      }
      .how {
        margin: 0;
        font-size: 0.8125rem;
        color: #4b5d76;
      }
    </style>
  </template>
}

export class Leaderboard extends CardDef {
  static displayName = 'Leaderboard';
  static icon = TrophyIcon;

  @field cardTitle = contains(StringField, {
    computeVia: function () {
      return 'Leaderboard';
    },
  });

  static isolated = LeaderboardIsolated;

  // The ranking is live data the prerender does not wait for, so the small
  // formats name the card rather than bake a stale or empty ranking.
  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <div class='row'><strong>Leaderboard</strong>
        <span>Chapter funnel activity</span></div>
      <style scoped>
        .row {
          display: flex;
          flex-direction: column;
          padding: 0.75rem 1rem;
        }
        span {
          font-size: 0.8125rem;
          color: #4b5d76;
        }
      </style>
    </template>
  };

  static fitted = class Fitted extends Component<typeof this> {
    <template>
      <div class='fit'>
        <strong>Leaderboard</strong>
        <span>Chapter funnel activity</span>
      </div>
      <style scoped>
        .fit {
          width: 100%;
          height: 100%;
          display: flex;
          flex-direction: column;
          justify-content: center;
          padding: 0.5rem 0.75rem;
          overflow: hidden;
        }
        strong {
          font-size: 1rem;
          font-weight: 900;
          white-space: nowrap;
          overflow: hidden;
          text-overflow: ellipsis;
        }
        span {
          font-size: 0.75rem;
          color: #4b5d76;
          white-space: nowrap;
          overflow: hidden;
          text-overflow: ellipsis;
        }
        @container fitted-card (height <= 50px) {
          span {
            display: none;
          }
        }
      </style>
    </template>
  };
}
