import { CardDef, Component, contains, field } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import { tracked } from '@glimmer/tracking';
import { modifier } from 'ember-modifier';
import { on } from '@ember/modifier';
import { realmURL } from '@cardstack/runtime-common';
import { operations, OperationsError } from '@cardstack/base/operations';
import BroomIcon from '@cardstack/boxel-icons/brush-cleaning';
import { Button } from '@cardstack/pretui/components/button';
import { Alert } from '@cardstack/pretui/components/alert';
import {
  RowLink,
  OfficePage,
  PageHead,
  StatusLine,
  Status,
  StatGrid,
  Panel,
  Eyebrow,
  type OfficeStat,
} from './office-ui';
import {
  cleanupPlan,
  cleanupSelfCheck,
  CLEANUP_DAYS,
  type CleanupPlan,
} from './cleanup-rule';
import { APP_ROOT } from '../ada/realm-root';

// Staff's Clean up page: opening it is a dry run of the cleanup rule
// (cleanup-rule.ts); only the confirmed Remove button deletes, and only the
// rows shown that still match the rule at that moment.

const when = (iso?: string | null) => {
  if (!iso) return 'never saved';
  let d = new Date(iso);
  return Number.isNaN(d.getTime())
    ? iso
    : d.toLocaleString('en-US', {
        month: 'short',
        day: 'numeric',
        year: 'numeric',
      });
};
const count = (n: number, one: string, many: string) =>
  `${n} ${n === 1 ? one : many}`;

let selfCheck = '';
try {
  cleanupSelfCheck();
} catch (e) {
  selfCheck = String((e as Error).message ?? e);
}

class CleanupView extends Component<typeof OfficeCleanup> {
  @tracked confirming = false;
  @tracked busy = false;
  @tracked result:
    | { removed: number; skipped: { id: string; why: string }[] }
    | undefined;
  @tracked error = '';
  // the rows the page showed when Remove was pressed
  shown: CleanupPlan | undefined;

  get realm(): string {
    return (this.args.model as any)[realmURL]?.href ?? APP_ROOT;
  }
  private search(name: string, module: string) {
    let context: any = this.args.context;
    return context?.getCards?.(
      this,
      () => ({ filter: { type: { module: `${APP_ROOT}${module}`, name } } }),
      () => [this.realm],
      { isLive: true },
    );
  }
  cartSearch = this.search('SignCart', 'sign-cart');
  designSearch = this.search('SignDesign', 'sign-design');
  orderSearch = this.search('Order', 'order');
  priceSearch = this.search('DesignPrice', 'design-price');

  private list(s: any): any[] {
    return (s?.instances ?? []) as any[];
  }
  get loading() {
    return [
      this.cartSearch,
      this.designSearch,
      this.orderSearch,
      this.priceSearch,
    ].some((s) => !s || (s.isLoading && !this.list(s).length));
  }
  get loadError() {
    let s = [
      this.cartSearch,
      this.designSearch,
      this.orderSearch,
      this.priceSearch,
    ].find((x) => x?.errors?.length);
    return s ? String(s.errors[0]?.message ?? s.errors[0]) : '';
  }

  private byId = new Map<string, any>();
  private planAt(now: number): CleanupPlan {
    let carts = this.list(this.cartSearch);
    let designs = this.list(this.designSearch);
    this.byId = new Map([...carts, ...designs].map((c) => [c.id, c]));
    let plan = cleanupPlan(
      {
        carts,
        designs,
        orders: this.list(this.orderSearch),
        prices: this.list(this.priceSearch),
      },
      now,
    );
    // a view narrowed to ids containing idFilter (used to test Remove on test records only)
    let only = this.args.model.idFilter;
    if (!only) return plan;
    return {
      carts: plan.carts.filter((m) => m.id.includes(only!)),
      designs: plan.designs.filter((m) => m.id.includes(only!)),
    };
  }
  get plan() {
    return this.planAt(Date.now());
  }

  get cartRows() {
    return this.plan.carts.map((m) => {
      let c = this.byId.get(m.id);
      return {
        ...m,
        what: `${c?.company || 'Guest'} · ${count(Number(c?.itemCount) || 0, 'sign', 'signs')}`,
        last: when(m.lastChange),
      };
    });
  }
  get designRows() {
    return this.plan.designs.map((m) => {
      let d = this.byId.get(m.id);
      return {
        ...m,
        what: d?.title || d?.designId || 'Design',
        sku: d?.designSku ?? '',
        last: when(m.lastChange),
      };
    });
  }
  get priceKeys() {
    return this.plan.designs.flatMap((d) => d.priceKeys);
  }
  get total() {
    return this.plan.carts.length + this.plan.designs.length;
  }
  get countsText() {
    let parts = [
      this.plan.carts.length
        ? count(this.plan.carts.length, 'cart', 'carts')
        : '',
      this.plan.designs.length
        ? count(this.plan.designs.length, 'design', 'designs')
        : '',
    ];
    return parts.filter(Boolean).join(' and ');
  }
  get removeLabel() {
    return `Remove ${count(this.total, 'record', 'records')}`;
  }
  get stats(): OfficeStat[] {
    return [
      {
        label: 'Carts to remove',
        tone: this.plan.carts.length ? 'warning' : 'neutral',
        value: this.plan.carts.length,
        hint: `unpaid ${CLEANUP_DAYS} days, or empty a day`,
      },
      {
        label: 'Designs to remove',
        tone: this.plan.designs.length ? 'warning' : 'neutral',
        value: this.plan.designs.length,
        hint: 'in no cart, order or account',
      },
      {
        label: 'Prices to archive',
        tone: this.priceKeys.length ? 'info' : 'neutral',
        value: this.priceKeys.length,
        hint: 'by hand, in Stripe',
      },
    ];
  }
  selfCheck = selfCheck;
  get viewCard() {
    return (this.args as any).viewCard;
  }

  // the confirmation replaces the button that opened it, so focus moves to its heading
  focusOnShow = modifier((el: HTMLElement) => el.focus());
  get resultTitle() {
    return `Removed ${count(this.result?.removed ?? 0, 'record', 'records')}`;
  }

  askToRemove = () => {
    this.shown = this.plan;
    this.result = undefined;
    this.error = '';
    this.confirming = true;
  };
  cancel = () => {
    this.confirming = false;
  };

  remove = async () => {
    let shown = this.shown;
    if (!shown || this.busy) return;
    this.busy = true;
    this.error = '';
    // re-check each shown row against the rule as the records stand now
    let now = this.planAt(Date.now());
    let still = new Set([...now.carts, ...now.designs].map((m) => m.id));
    let rows = [...shown.carts, ...shown.designs];
    let go = rows
      .filter((m) => still.has(m.id) && this.byId.has(m.id))
      .map((m) => this.byId.get(m.id));
    let skipped = rows
      .filter((m) => !still.has(m.id) || !this.byId.has(m.id))
      .map((m) => ({
        id: m.id,
        why: this.byId.has(m.id)
          ? 'Changed since the list was shown; no longer matches the rule'
          : 'Already gone',
      }));
    try {
      if (go.length) {
        await operations(go[0]).atomic((b: any) => {
          for (let card of go) b.on(card).delete();
        });
      }
      this.result = { removed: go.length, skipped };
      this.confirming = false;
    } catch (e) {
      this.error =
        e instanceof OperationsError ? (e.detail ?? e.message) : String(e);
    } finally {
      this.busy = false;
    }
  };

  <template>
    <OfficePage>
      <PageHead @eyebrow='Tactile · Back office' @title='Clean up'>
        Carts and designs nobody will use again. Opening this page only lists
        them; nothing is removed until you confirm.
      </PageHead>

      <StatusLine @label='Rule'>
        {{#if @model.idFilter}}<Status @tone='warn'>Showing only ids containing
            “{{@model.idFilter}}”</Status>{{/if}}
        {{#if this.selfCheck}}<Status @tone='bad'>Rule check failed:
            {{this.selfCheck}}</Status>{{else}}<Status @tone='ok'>Rule check
            passed</Status>{{/if}}
        <Status @tone='off'>Orders, paid carts, accounts and brand kits are
          never removed</Status>
      </StatusLine>

      {{#if this.loadError}}
        <Alert
          @tone='danger'
          @title='Records could not be loaded'
        >{{this.loadError}} Reload the page to try again.</Alert>
      {{else if this.loading}}
        <p class='muted' role='status'>Checking carts and designs…</p>
      {{else}}
        <StatGrid @stats={{this.stats}} />

        {{#if this.result}}
          <Alert @tone='success' @title={{this.resultTitle}}>
            {{#if this.result.skipped.length}}
              Kept
              {{this.result.skipped.length}}:
              <ul class='plain'>{{#each this.result.skipped as |s|}}<li><span
                      class='mono'
                    >{{s.id}}</span>
                    ·
                    {{s.why}}</li>{{/each}}</ul>
            {{else}}Every listed record still matched the rule and was removed.{{/if}}
          </Alert>
        {{/if}}

        {{#if this.total}}
          <section class='act' aria-label='Remove these records'>
            {{#if this.confirming}}
              <div class='confirm'>
                <h2 tabindex='-1' {{this.focusOnShow}}>Remove
                  {{this.countsText}}?</h2>
                <p>They are deleted from the back office and cannot be restored.
                  Each one is checked against the rule again first.</p>
                {{#if this.error}}<Alert
                    @tone='danger'
                    @title='Nothing was removed'
                  >{{this.error}}
                    Try again, or reload the page to see the current list.</Alert>{{/if}}
                <span class='buttons'>
                  <Button
                    @tone='danger'
                    @appearance='accent'
                    @size='sm'
                    @busy={{this.busy}}
                    @busyLabel='Removing'
                    {{on 'click' this.remove}}
                  >{{this.removeLabel}}</Button>
                  <Button
                    @appearance='outlined'
                    @size='sm'
                    @disabled={{this.busy}}
                    {{on 'click' this.cancel}}
                  >Cancel</Button>
                </span>
              </div>
            {{else}}
              <Button
                @tone='danger'
                @appearance='accent'
                @size='sm'
                {{on 'click' this.askToRemove}}
              >{{this.removeLabel}}</Button>
            {{/if}}
          </section>
        {{/if}}

        <Panel
          @title='Carts'
          @meta={{count this.plan.carts.length 'match' 'matches'}}
        >
          <div class='row head'><Eyebrow>Cart</Eyebrow><Eyebrow>Last change</Eyebrow><Eyebrow
            >Why</Eyebrow></div>
          <ul class='plain'>
            {{#each this.cartRows as |r|}}
              <li class='row'>
                <RowLink @href={{r.id}} @viewCard={{this.viewCard}}><span
                    class='ell'
                  >{{r.what}}</span></RowLink>
                <span class='mono muted'>{{r.last}}</span>
                <span class='muted'>{{r.reason}}</span>
              </li>
            {{else}}
              <li class='row one muted'>No carts match the rule.</li>
            {{/each}}
          </ul>
        </Panel>

        <Panel
          @title='Designs'
          @meta={{count this.plan.designs.length 'match' 'matches'}}
        >
          <div class='row head'><Eyebrow>Design</Eyebrow><Eyebrow>Last change</Eyebrow><Eyebrow
            >Why</Eyebrow></div>
          <ul class='plain'>
            {{#each this.designRows as |r|}}
              <li class='row'>
                <RowLink @href={{r.id}} @viewCard={{this.viewCard}}><span
                    class='what'
                  ><span class='ell'>{{r.what}}</span><span
                      class='mono muted ell'
                    >{{r.sku}}</span></span></RowLink>
                <span class='mono muted'>{{r.last}}</span>
                <span class='muted'>{{r.reason}}</span>
              </li>
            {{else}}
              <li class='row one muted'>No designs match the rule.</li>
            {{/each}}
          </ul>
        </Panel>

        {{#if this.priceKeys.length}}
          <Panel
            @title='Prices to archive in Stripe'
            @meta='archive each by its lookup key after removing'
          >
            <ul class='plain'>
              {{#each this.priceKeys as |k|}}<li
                  class='row one mono'
                >{{k}}</li>{{/each}}
            </ul>
          </Panel>
        {{/if}}
      {{/if}}
    </OfficePage>
    <style scoped>
      .plain {
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .mono {
        font-family: var(--font-mono);
        font-size: var(--boxel-font-size-xs);
        font-variant-numeric: tabular-nums;
      }
      .muted {
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-xs);
      }
      .ell {
        min-width: 0;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .row {
        position: relative;
        display: grid;
        grid-template-columns: minmax(0, 1.4fr) minmax(0, 7rem) minmax(0, 1.6fr);
        align-items: center;
        column-gap: var(--boxel-sp-sm);
        min-height: 1.875rem;
        padding: var(--boxel-sp-4xs) var(--boxel-sp-sm);
        border-top: 1px solid var(--border);
      }
      .row.one {
        grid-template-columns: minmax(0, 1fr);
      }
      .what {
        display: grid;
        min-width: 0;
      }
      .act {
        display: flex;
      }
      .confirm {
        display: grid;
        gap: var(--boxel-sp-2xs);
        width: 100%;
        padding: var(--boxel-sp-sm);
        border: 1px solid var(--destructive);
        border-radius: var(--radius);
        background-color: var(--card);
        color: var(--card-foreground);
      }
      .confirm h2:focus-visible {
        outline: 2px solid var(--ring);
        outline-offset: 2px;
      }
      .confirm h2 {
        font-size: var(--boxel-font-size-sm);
        font-weight: 800;
      }
      .buttons {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-xs);
      }
    </style>
  </template>
}

export class OfficeCleanup extends CardDef {
  static displayName = 'Clean up (page)';
  static icon = BroomIcon;
  static prefersWideFormat = true;

  @field name = contains(StringField);
  // optional: list only records whose id contains this text
  @field idFilter = contains(StringField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: OfficeCleanup) {
      return this.name ?? 'Clean up';
    },
  });

  static isolated = CleanupView;
}
