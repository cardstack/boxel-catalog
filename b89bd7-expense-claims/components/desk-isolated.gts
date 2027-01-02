import { Component, realmURL } from '@cardstack/base/card-api';
import {
  identifyCard,
  type LooseSingleCardDocument,
  type ResolvedCodeRef,
} from '@cardstack/runtime-common';
import { tracked } from '@glimmer/tracking';
import LayoutDashboardIcon from '@cardstack/boxel-icons/layout-dashboard';
import { Alert } from '@cardstack/pretui/components/alert';
import { ALERT_STYLE } from '@cardstack/catalog/components/pretui-helpers';
import {
  Dashboard,
  type DashboardTile,
} from '@cardstack/catalog/components/dashboard';
import {
  IsoHead,
  IsoPage,
  Kv,
  Panel,
  SheetLine,
} from '@cardstack/catalog/cards/shared/compact-sheet';
import { toMinor } from '@cardstack/catalog/cards/accounting/ledger-bridge';
import { eq } from '@cardstack/boxel-ui/helpers';
import { linkedId } from '@cardstack/catalog/utils/linked-id';
import { ExpenseClaim } from '../expense-claim';
import {
  DESK_BUCKETS,
  deskBucket,
  isoDayOf,
  monthTotal,
  moneyText,
  nextClaimNo,
  type DeskBucket,
} from '../claim-logic';
import type { ExpenseDesk } from '../expense-desk';

const MONTH = new Intl.DateTimeFormat('en-MY', { month: 'long' });

// The desk page, in the HR kit's layout like the claim page. Everything reads
// the desk's query-backed `claims` link: the tiles count its claims by set
// (from each claim's chain and Bill link, which need no loading), and the list
// shows the open set's claims through `@fields.claims`, so each row is the
// claim's own embedded card and opens it.
export class DeskIsolated extends Component<typeof ExpenseDesk> {
  @tracked view: DeskBucket = 'waiting';
  @tracked error: string | undefined;
  @tracked creating = false;

  /** Each claim's set, in the order of `@model.claims` (and `@fields.claims`). */
  get buckets(): (DeskBucket | undefined)[] {
    return (this.args.model.claims ?? []).map((claim) =>
      claim
        ? deskBucket({
            chainStepCount: claim.approvalChain?.steps?.length ?? 0,
            chainStatus: claim.approvalChain?.status,
            hasBill: Boolean(linkedId(claim, 'bill')),
          })
        : undefined,
    );
  }
  get counts(): Record<DeskBucket, number> {
    let counts = { waiting: 0, ready: 0, books: 0, drafts: 0 };
    for (let bucket of this.buckets) if (bucket) counts[bucket]++;
    return counts;
  }
  get flagged() {
    let claims = this.args.model.claims ?? [];
    return this.buckets.filter(
      (bucket, i) => bucket === 'waiting' && (claims[i]?.flagCount ?? 0) > 0,
    ).length;
  }
  get returned() {
    return (this.args.model.claims ?? []).filter(
      (c) => c?.approvalChain?.status === 'rejected',
    ).length;
  }

  get tiles(): DashboardTile[] {
    let n = this.counts;
    let open = (bucket: DeskBucket) => () => {
      this.view = bucket;
    };
    let claims = this.args.model.claims ?? [];
    let month = monthTotal(
      this.buckets.flatMap((bucket, i) =>
        bucket
          ? [
              {
                submittedDate: claims[i]?.submittedDate,
                totalMinor: claims[i]?.totalMinor,
                bucket,
              },
            ]
          : [],
      ),
      isoDayOf(new Date()),
    );
    return [
      {
        label: DESK_BUCKETS.waiting.label,
        value: n.waiting,
        intent: this.flagged ? 'amber' : 'blue',
        detail: this.flagged ? `${this.flagged} flagged` : 'Nothing flagged',
        onOpen: open('waiting'),
      },
      {
        label: DESK_BUCKETS.ready.label,
        value: n.ready,
        intent: n.ready ? 'green' : 'neutral',
        detail: 'Approved, no bill yet',
        onOpen: open('ready'),
      },
      {
        label: DESK_BUCKETS.books.label,
        value: n.books,
        intent: 'neutral',
        detail: 'Draft, posted or paid bills',
        onOpen: open('books'),
      },
      {
        label: DESK_BUCKETS.drafts.label,
        value: n.drafts,
        intent: this.returned ? 'red' : 'neutral',
        detail: this.returned
          ? `${this.returned} sent back`
          : 'Not submitted yet',
        onOpen: open('drafts'),
      },
      {
        label: `Submitted in ${MONTH.format(new Date())}`,
        value: moneyText(month.totalMinor, this.args.model.currency),
        intent: 'neutral',
        detail: `${month.count} claim${month.count === 1 ? '' : 's'}`,
      },
    ];
  }

  get listTitle() {
    return `${DESK_BUCKETS[this.view].label} · ${this.counts[this.view]}`;
  }
  get viewCount() {
    return this.counts[this.view];
  }
  get emptyText() {
    return DESK_BUCKETS[this.view].empty;
  }
  inView = (index: number) => this.buckets[index] === this.view;

  get policyItems() {
    let policy = this.args.model.policy;
    let from = policy?.receiptRequiredAbove;
    let days = policy?.submitWithinDays;
    return [
      { key: 'Policy', value: policy ? '' : 'No policy linked' },
      {
        key: 'Receipts',
        value:
          typeof from === 'number'
            ? `Needed from ${moneyText(toMinor(from), this.args.model.currency)}`
            : 'Needed for every line',
      },
      {
        key: 'Submit',
        value: typeof days === 'number' ? `Within ${days} days` : '—',
      },
      { key: 'Currency', value: this.args.model.currency || '—' },
    ];
  }

  get meta() {
    let policy = this.args.model.policy?.policyName;
    return policy ? `Staff expense claims · ${policy}` : 'Staff expense claims';
  }

  /** False only for a viewer who can't write this workspace (a published copy): no New claim. */
  get canAct() {
    return this.args.canEdit !== false;
  }

  newClaim = () => {
    void this.create();
  };
  private async create() {
    let createCard = this.args.createCard;
    let ref = identifyCard(ExpenseClaim) as ResolvedCodeRef | undefined;
    let realmHref = this.args.model[realmURL]?.href;
    if (!createCard || !ref || !realmHref) {
      this.error = 'Adding claims is unavailable in this view.';
      return;
    }
    this.error = undefined;
    this.creating = true;
    try {
      let claimNo = nextClaimNo(
        (this.args.model.claims ?? []).map((c) => c?.claimNo),
        this.args.model.claimNoPrefix,
        new Date().getFullYear(),
      );
      let policyId = linkedId(this.args.model as any, 'policy');
      let doc: LooseSingleCardDocument = {
        data: {
          type: 'card',
          attributes: { claimNo },
          ...(policyId
            ? { relationships: { policy: { links: { self: policyId } } } }
            : {}),
          meta: { adoptsFrom: ref },
        },
      };
      let realm = new URL(realmHref);
      await createCard(ref, realm, { realmURL: realm, doc });
    } catch (e: any) {
      this.error = e?.message ?? String(e);
    } finally {
      this.creating = false;
    }
  }

  <template>
    <IsoPage data-test-expense-desk>
      <:head>
        {{#if this.canAct}}
          <IsoHead @title={{@model.cardTitle}} @meta={{this.meta}}>
            <:mark><LayoutDashboardIcon width='18' height='18' /></:mark>
            <:actions as |a|>
              <a.Action
                @id='new-claim'
                @label='New claim'
                @primary={{true}}
                @loading={{this.creating}}
                @disabled={{this.creating}}
                @onClick={{this.newClaim}}
              />
            </:actions>
          </IsoHead>
        {{else}}
          <IsoHead @title={{@model.cardTitle}} @meta={{this.meta}}>
            <:mark><LayoutDashboardIcon width='18' height='18' /></:mark>
          </IsoHead>
        {{/if}}
      </:head>
      <:main>
        {{#if this.error}}
          <Alert
            @tone='danger'
            @title='Not yet'
            style={{ALERT_STYLE.danger}}
            data-test-error
          >{{this.error}}</Alert>
        {{/if}}
        <Dashboard @tiles={{this.tiles}} @tileMin='10rem' data-test-tiles />
        <Panel @title={{this.listTitle}} data-test-desk-list>
          {{#if this.viewCount}}
            <ul class='claims'>
              {{#each @fields.claims as |Claim index|}}
                {{#if (this.inView index)}}
                  <li><Claim @format='embedded' /></li>
                {{/if}}
              {{/each}}
            </ul>
          {{else}}
            <SheetLine><span class='muted'>{{this.emptyText}}</span></SheetLine>
          {{/if}}
        </Panel>
      </:main>
      <:aside>
        <Panel @title='Policy'>
          <Kv @items={{this.policyItems}}>
            <:value as |row|>
              {{#if (eq row.key 'Policy')}}
                {{#if @model.policy}}<@fields.policy
                    @format='atom'
                    @displayContainer={{false}}
                  />{{else}}{{row.value}}{{/if}}
              {{else}}
                {{row.value}}
              {{/if}}
            </:value>
          </Kv>
        </Panel>
        <Panel @title='How it works'>
          <ol class='steps'>
            <li>Staff add their receipts to a claim and submit it.</li>
            <li>Their manager approves; the policy adds Finance above its limit,
              and flags anything to check.</li>
            <li>An approved claim goes to the books as a draft bill.</li>
            <li>An accountant posts the bill and pays the employee.</li>
          </ol>
        </Panel>
      </:aside>
    </IsoPage>
    <style scoped>
      .claims {
        list-style: none;
        margin: 0;
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
        display: grid;
        gap: var(--boxel-sp-xs);
      }
      .muted {
        color: var(--muted-foreground);
      }
      .steps {
        margin: 0;
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm) var(--boxel-sp-xs)
          calc(var(--boxel-sp-sm) + 1.1em);
        display: grid;
        gap: var(--boxel-sp-2xs);
        font-size: var(--boxel-font-size-sm);
      }
    </style>
  </template>
}
