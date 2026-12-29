import { CardDef, Component } from '@cardstack/base/card-api';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { realmURL } from '@cardstack/runtime-common';
import PackageIcon from '@cardstack/boxel-icons/package';
import { Button } from '@cardstack/pretui/components/button';
import { Alert } from '@cardstack/pretui/components/alert';
import { EmptyState } from '@cardstack/pretui/components/empty-state';
import { LoadingState } from '@cardstack/pretui/components/loading-state';
import { StatusChip } from '@cardstack/pretui/components/status-chip';
import { StepList } from '@cardstack/pretui/components/step-list';
import { IconButton } from '@cardstack/pretui/components/icon-button';
import EyeIcon from '@cardstack/boxel-icons/eye';
import RefreshIcon from '@cardstack/boxel-icons/refresh-cw';
import { EmptyActions } from './ada/empty-actions';
import { LoadFonts } from './ada/fonts';
import { PageIntro } from './ada/page-intro';
import { DocumentScroll } from './ada/document-scroll';
import { ShopHeader } from './ada/shop-header';
import { isPrerender } from './ada/cart';
import { orderHref, pageHref } from './ada/routes';
import {
  ORDER_WHO,
  isPreview,
  keepFresh,
  loadOrder,
  nextFor,
  orderParams,
  orderSteps,
  stepOf,
  type OrderView,
} from './ada/order-status';
import { isShopOwner } from './ada/owner';
import { APP_ROOT } from './ada/realm-root';

const HEADLINE: Record<string, string> = {
  paid: 'We’re preparing your signs',
  'proof ready': 'Your final preview is ready',
  approved: 'Your signs go to print next',
  printing: 'Your signs are printing',
  shipped: 'Your signs are out for delivery',
};

// /order?id=… : one order's status, read from its public record. It shows no
// name, email, address or amount.
class OrderView_ extends Component<typeof OrderPage> {
  @tracked order: OrderView | null = null;
  @tracked state: 'loading' | 'ready' | 'missing' | 'error' = 'loading';
  @tracked error = '';
  // the address has no order id at all (not a wrong one): the page explains where the link is
  @tracked noId = false;
  key = '';
  @tracked checking = false;
  @tracked checked = '';

  constructor(owner: unknown, args: any) {
    super(owner as any, args);
    // the prerender has no address to read: it keeps the loading state
    if (!isPrerender()) {
      this.load();
      keepFresh(this, this.quietCheck);
    }
  }
  quietCheck = async () => {
    if (!this.order || this.checking) return;
    try {
      this.order = (await loadOrder(this.order.id)) ?? this.order;
    } catch {
      // the next look tries again
    }
  };
  get preview() {
    return isPreview() || isShopOwner(this.args.model, this.args.context);
  }

  load = async () => {
    let { id, key } = orderParams();
    this.key = key;
    if (!id) {
      this.noId = true;
      this.state = 'missing';
      return;
    }
    try {
      this.order = await loadOrder(id);
      this.state = this.order ? 'ready' : 'missing';
    } catch (e: any) {
      this.error = String(e?.message ?? e);
      this.state = 'error';
    }
  };

  // the same record again, for a shopper who left the page open
  checkNow = async () => {
    if (!this.order || this.checking) return;
    this.checking = true;
    this.checked = '';
    try {
      this.order = (await loadOrder(this.order.id)) ?? this.order;
      this.checked = 'Up to date.';
    } catch {
      this.checked = 'We couldn’t check just now. Try again in a moment.';
    } finally {
      this.checking = false;
    }
  };

  get realm(): string {
    return (this.args.model as any)[realmURL]?.href ?? APP_ROOT;
  }
  get shopHref() {
    return pageHref(this.realm, 'shop');
  }
  get proofHref() {
    if (!this.order) return '';
    let href = orderHref(
      this.realm,
      'proof',
      this.order.id,
      this.preview ? '' : this.key,
    );
    return this.preview ? `${href}&preview=1` : href;
  }
  get current() {
    return stepOf(this.order?.status ?? '');
  }
  get rail() {
    return orderSteps(
      this.order?.status ?? 'paid',
      this.order?.proof.needed ?? true,
      'shopper',
    );
  }
  get who() {
    return ORDER_WHO[this.order?.status ?? 'paid'] ?? ORDER_WHO.paid;
  }
  get tone() {
    return this.proofReady
      ? 'warning'
      : this.order?.status === 'shipped'
        ? 'success'
        : 'info';
  }
  // each sign with the shopper's own answer, once the proof is out
  get signs() {
    return (this.order?.lines ?? []).map((l) => ({
      ...l,
      answer:
        this.current < 1
          ? ''
          : l.verdict === 'looks right'
            ? 'Looks right'
            : l.verdict === 'change'
              ? 'Change asked'
              : this.proofReady
                ? 'To check'
                : '',
      tone:
        l.verdict === 'looks right'
          ? 'success'
          : l.verdict === 'change'
            ? 'warning'
            : 'neutral',
    }));
  }
  // the page's title says where the order is, in the shopper's words
  get headline() {
    return HEADLINE[this.order?.status ?? 'paid'] ?? HEADLINE.paid;
  }
  get approvedCount() {
    return (this.order?.lines ?? []).filter((l) => l.verdict === 'looks right')
      .length;
  }
  get progress() {
    let n = (this.order?.lines ?? []).length;
    if (this.current < 1) return `${n} ${n === 1 ? 'sign' : 'signs'}`;
    return `${this.approvedCount} of ${n} ${this.proofReady ? 'checked' : 'approved'}`;
  }
  get next() {
    return nextFor(
      this.order?.status ?? 'paid',
      this.order?.proof.needed ?? true,
      this.order?.deliveryBy,
    );
  }
  get proofReady() {
    return this.order?.status === 'proof ready';
  }
  get isLoading() {
    return this.state === 'loading';
  }
  get isMissing() {
    return this.state === 'missing';
  }
  get isError() {
    return this.state === 'error';
  }
  get accountHref() {
    return pageHref(this.realm, 'account');
  }

  <template>
    <div class='op' {{LoadFonts}} {{DocumentScroll}}>
      <ShopHeader @realm={{this.realm}} />
      {{#if this.preview}}
        {{#if this.order}}
          <p class='preview-bar'><EyeIcon
              class='preview-icon'
              aria-hidden='true'
            /><span><strong>Preview</strong>
              · what your customer sees.</span></p>
        {{/if}}
      {{/if}}
      <main class='page' aria-label='Your order'>
        {{#if this.isLoading}}
          <PageIntro
            @title='Your order'
            @lede='Where your order is and what happens next.'
          />
          <LoadingState @label='Loading your order' />
        {{else if this.isMissing}}
          <PageIntro
            @title='Your order'
            @lede='Where your order is and what happens next.'
          />
          {{! shortcut: the shop has no public contact address, so the account (which lists every order with its link) is the way back; add a contact link once the shop publishes one }}
          <EmptyState
            @title={{if
              this.noId
              'Open your order from its link'
              'We can’t find that order'
            }}
            @message={{if
              this.noId
              'Each order has its own page. Open the “Follow your order” link in one of our emails, or find the order in your account.'
              'The link may be cut short. Open it again from our email, or find the order in your account.'
            }}
          >
            <:action>
              <EmptyActions>
                <:first><Button
                    @appearance='accent'
                    @href={{this.accountHref}}
                  >Find it in your account</Button></:first>
                <:second><Button
                    @appearance='outlined'
                    @href={{this.shopHref}}
                  >Back to the shop</Button></:second>
              </EmptyActions>
            </:action>
          </EmptyState>
        {{else if this.isError}}
          <PageIntro
            @title='Your order'
            @lede='Where your order is and what happens next.'
          />
          <Alert
            @tone='danger'
            @title='Your order could not be loaded'
          >{{this.error}} This is on our side. Try again in a moment.</Alert>
          <div class='acts'><Button
              @appearance='outlined'
              @href={{this.shopHref}}
            >Back to the shop</Button></div>
        {{else}}
          <div class='intro'>
            <p class='eyebrow'>Order {{this.order.orderNumber}}</p>
            <PageIntro @title={{this.headline}} @lede={{this.next}} />
          </div>
          <StepList
            @steps={{this.rail.steps}}
            @current={{this.rail.current}}
            @label='Where your order is'
          />

          <section class='sec' aria-labelledby='op-signs'>
            {{! where the order is and who acts next: one line beside the signs, not a box }}
            <div class='sec-head'>
              <div class='now'>
                <h2 id='op-signs'>Your signs</h2>
                <span class='state' data-tone={{this.tone}}><span
                    class='dot'
                    aria-hidden='true'
                  ></span>{{this.who}}
                  ·
                  {{this.progress}}</span>
              </div>
              <span class='refresh'>
                <span class='muted small' role='status'>{{if
                    this.checked
                    this.checked
                    'Updated just now'
                  }}</span>
                <IconButton
                  @label='Check for updates'
                  @icon={{RefreshIcon}}
                  @appearance='outlined'
                  @busy={{this.checking}}
                  {{on 'click' this.checkNow}}
                />
              </span>
            </div>
            {{#if this.proofReady}}
              <div class='acts'><Button
                  @appearance='accent'
                  @href={{this.proofHref}}
                >Check your final preview</Button></div>
            {{/if}}
            <ul class='signs'>
              {{#each this.signs key='lineId' as |l|}}
                <li class='sign'>
                  <img class='thumb' src={{l.picture}} alt='{{l.sign}} sign' />
                  <div class='what'>
                    <h3>{{l.sign}}</h3>
                    <p class='muted small'>{{l.detail}}</p>
                    {{#if l.staffNote}}
                      <figure class='shop-note'>
                        <span class='shop-mark' aria-hidden='true'>T</span>
                        <span class='shop-text'><figcaption
                            class='shop-cap'
                          >From the shop</figcaption><span
                          >{{l.staffNote}}</span></span>
                      </figure>
                    {{/if}}
                  </div>
                  {{#if l.answer}}<StatusChip
                      @value={{l.answer}}
                      @tone={{l.tone}}
                    />{{/if}}
                </li>
              {{/each}}
            </ul>
          </section>
          <div class='acts'><Button
              @appearance='outlined'
              @href={{this.shopHref}}
            >Back to the shop</Button></div>
        {{/if}}
      </main>
    </div>
    <style scoped>
      .op {
        container-type: inline-size;
        min-height: 100%;
        background: var(--background);
        color: var(--foreground);
      }
      .page {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-xl);
        /* centered, at most 72rem wide */
        box-sizing: border-box;
        width: 100%;
        max-width: 72rem;
        margin-inline: auto;
        padding: var(--boxel-sp-xl);
      }
      .sec {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-sm);
      }
      .intro {
        display: grid;
        gap: var(--boxel-sp-4xs);
      }
      .eyebrow {
        margin: 0;
        font-family: var(--font-mono);
        font-size: var(--boxel-font-size-xs);
        font-weight: 600;
        letter-spacing: 0.12em;
        text-transform: uppercase;
        color: var(--muted-foreground);
      }
      .preview-bar {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-xs);
        margin: 0;
        padding: var(--boxel-sp-xs) var(--boxel-sp-xl);
        border-bottom: 1px solid var(--border);
        background: var(--muted);
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-sm);
      }
      .preview-bar strong {
        color: var(--foreground);
      }
      .preview-icon {
        flex: none;
        width: 1rem;
        height: 1rem;
      }
      .sec-head {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        justify-content: space-between;
        gap: var(--boxel-sp-sm);
        padding-bottom: var(--boxel-sp-xs);
        border-bottom: 1px solid var(--border);
      }
      .now {
        display: flex;
        flex-wrap: wrap;
        align-items: baseline;
        gap: var(--boxel-sp-4xs) var(--boxel-sp-sm);
      }
      .state {
        display: inline-flex;
        align-items: center;
        gap: var(--boxel-sp-4xs);
        font-weight: 600;
      }
      .dot {
        width: 0.5rem;
        height: 0.5rem;
        border-radius: 50%;
        background: var(--muted-foreground);
      }
      .state[data-tone='warning'] .dot {
        background: var(--destructive);
      }
      .refresh {
        display: inline-flex;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
      .shop-note {
        display: flex;
        gap: var(--boxel-sp-xs);
        margin: var(--boxel-sp-4xs) 0 0;
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
        border-radius: var(--radius);
        background: var(--muted);
      }
      .shop-mark {
        display: grid;
        flex: none;
        place-items: center;
        width: 1.5rem;
        height: 1.5rem;
        border-radius: 50%;
        background: var(--foreground);
        color: var(--background);
        font-size: var(--boxel-font-size-xs);
        font-weight: 700;
      }
      .shop-text {
        display: grid;
        gap: var(--boxel-sp-5xs);
        min-width: 0;
      }
      .shop-cap {
        font-size: var(--boxel-font-size-xs);
        font-weight: 600;
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--muted-foreground);
      }
      .acts {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-xs);
      }
      .signs {
        display: grid;
        gap: var(--boxel-sp-sm);
        list-style: none;
        margin: 0;
        padding: 0;
      }
      .sign {
        display: grid;
        grid-template-columns: 10rem minmax(0, 1fr) auto;
        gap: var(--boxel-sp);
        align-items: start;
        padding: var(--boxel-sp-sm);
        border: 1px solid var(--border);
        border-radius: var(--radius);
      }
      .thumb {
        width: 100%;
        height: auto;
        box-sizing: border-box;
        padding: var(--boxel-sp-sm);
        border-radius: var(--radius);
        background: var(--muted);
      }
      .what {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-4xs);
        min-width: 0;
      }
      .muted {
        color: var(--muted-foreground);
      }
      .small {
        font-size: var(--boxel-font-size-xs);
      }
      @container (max-width: 47.5rem) {
        .page {
          padding: var(--boxel-sp);
        }
        .preview-bar {
          padding-inline: var(--boxel-sp);
        }
        .sign {
          grid-template-columns: 6rem minmax(0, 1fr);
          gap: var(--boxel-sp-sm);
        }
        .sign > :last-child:not(.what) {
          grid-column: 2;
          justify-self: start;
        }
      }
    </style>
  </template>
}

export class OrderPage extends CardDef {
  static displayName = 'Customer order (page)';
  static prefersWideFormat = true;
  static icon = PackageIcon;
  static isolated = OrderView_;
}
