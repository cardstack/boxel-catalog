import { CardDef, Component } from '@cardstack/base/card-api';
import { DrawerHead } from './ada/drawer-head';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { schedule } from '@ember/runloop';
import { realmURL } from '@cardstack/runtime-common';
import FileCheckIcon from '@cardstack/boxel-icons/file-check';
import { Button } from '@cardstack/pretui/components/button';
import { Field } from '@cardstack/pretui/components/field';
import { Textarea as NoteInput } from '@cardstack/pretui/components/textarea';
import { Alert } from '@cardstack/pretui/components/alert';
import { EmptyState } from '@cardstack/pretui/components/empty-state';
import { LoadingState } from '@cardstack/pretui/components/loading-state';
import { EmptyActions } from './ada/empty-actions';
import { Drawer } from '@cardstack/pretui/components/drawer';
import { StatusChip } from '@cardstack/pretui/components/status-chip';
import { StepList } from '@cardstack/pretui/components/step-list';
import { IconButton } from '@cardstack/pretui/components/icon-button';
import EyeIcon from '@cardstack/boxel-icons/eye';
import RefreshIcon from '@cardstack/boxel-icons/refresh-cw';
import { LoadFonts } from './ada/fonts';
import { PageIntro } from './ada/page-intro';
import { DocumentScroll } from './ada/document-scroll';
import { ShopHeader } from './ada/shop-header';
import { isPrerender } from './ada/cart';
import { orderHref, pageHref } from './ada/routes';
import {
  BAD_LINK,
  approveOrder,
  proofHoldKey,
  isPreview,
  keepFresh,
  loadOrder,
  nextFor,
  orderParams,
  orderSteps,
  saveVerdict,
  stepOf,
  type OrderView,
} from './ada/order-status';
import { isShopOwner } from './ada/owner';
import { ToneToaster, ToneToastStore } from './ada/tone-toaster';
import { ShareHead } from './ada/share-head';
import { APP_ROOT } from './ada/realm-root';

// /proof?id=…&key=… : the shopper checks each sign of a paid order. Each
// answer and the approval go to the back office through the order's
// key-checked operations; without the key the page only shows the proof.
const holdKey = proofHoldKey;
const answerOf = (line?: { verdict?: string; comment?: string }) =>
  `${line?.verdict ?? ''}|${line?.comment ?? ''}`;

class ProofPage extends Component<typeof ProofApproval> {
  @tracked order: OrderView | null = null;
  @tracked state: 'loading' | 'ready' | 'missing' | 'error' = 'loading';
  @tracked loadError = '';
  // the address has no order id at all (not a wrong one): the page explains where the link is
  @tracked noId = false;
  key = '';
  // the shop refused this link's key on a save
  @tracked keyRefused = false;
  // the sign whose change note is being written, and the note
  @tracked changeId = '';
  @tracked changeOpen = false;
  @tracked note = '';
  @tracked noteError = '';
  // per sign: its error and what just saved
  @tracked busy = '';
  @tracked errors: Record<string, string> = {};
  @tracked saved: Record<string, string> = {};
  @tracked releaseError = '';
  @tracked checked = '';
  // answers and the approval as pressed here, shown at once; the shop's record catches up behind them
  @tracked local: Record<
    string,
    { verdict: string; comment: string; was: string }
  > = {};
  // when this browser approved the order, until the public record shows it
  @tracked approvedAt = 0;
  @tracked said = '';

  constructor(owner: unknown, args: any) {
    super(owner as any, args);
    if (!isPrerender()) {
      this.load();
      keepFresh(this, this.quietCheck);
    }
  }
  // a quiet re-read; what was pressed here stays on top of it
  quietCheck = async () => {
    if (!this.order || this.busy) return;
    try {
      this.order = (await loadOrder(this.order.id)) ?? this.order;
      this.reconcile();
    } catch {
      // the next look tries again
    }
  };
  // What was pressed here stays on top until the public record moves on from
  // what it held at the press: it catches up when staff open the order, and
  // after that it wins, so an answer staff recorded for the customer shows up
  // here too. Kept in this browser, so a reload in the meantime doesn't lose
  // the answers or the approval.
  private reconcile() {
    let lines = this.order?.lines ?? [];
    let keep: typeof this.local = {};
    for (let [id, mine] of Object.entries(this.local)) {
      let theirs = lines.find((l) => l.lineId === id);
      if (answerOf(theirs) === mine.was && mine.was !== answerOf(mine))
        keep[id] = mine;
    }
    this.local = keep;
    if (this.approvedAt && this.order?.status !== 'proof ready')
      this.approvedAt = 0;
    this.remember();
  }
  private remember() {
    let id = this.order?.id;
    if (!id) return;
    try {
      globalThis.localStorage?.setItem(
        holdKey(id),
        JSON.stringify({ local: this.local, approvedAt: this.approvedAt }),
      );
    } catch {
      // no storage: the answers stay for this visit only
    }
  }
  private recall() {
    let id = this.order?.id;
    if (!id) return;
    try {
      let held = JSON.parse(
        globalThis.localStorage?.getItem(holdKey(id)) ?? 'null',
      );
      if (held && typeof held === 'object') {
        this.local =
          held.local && typeof held.local === 'object' ? held.local : {};
        this.approvedAt = Number(held.approvedAt) || 0;
      }
    } catch {
      // nothing held
    }
    this.reconcile();
  }
  // staff, or the owner in the workspace: they see the page, and can answer nothing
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
      this.recall();
    } catch (e: any) {
      this.loadError = String(e?.message ?? e);
      this.state = 'error';
    }
  };
  // the same record again, for a shopper who left the page open
  checkNow = async () => {
    if (!this.order || this.busy) return;
    this.busy = 'check';
    this.checked = '';
    try {
      this.order = (await loadOrder(this.order.id)) ?? this.order;
      this.checked = 'Up to date.';
    } catch {
      this.checked = 'We couldn’t check just now. Try again in a moment.';
    } finally {
      this.busy = '';
    }
  };

  get realm(): string {
    return (this.args.model as any)[realmURL]?.href ?? APP_ROOT;
  }
  get shopHref() {
    return pageHref(this.realm, 'shop');
  }
  get accountHref() {
    return pageHref(this.realm, 'account');
  }
  get orderPageHref() {
    return this.order ? orderHref(this.realm, 'order', this.order.id) : '';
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
  get status() {
    let status = this.order?.status ?? 'paid';
    return this.approvedAt && status === 'proof ready' ? 'approved' : status;
  }
  get current() {
    return stepOf(this.status);
  }
  get needed() {
    return this.order?.proof.needed ?? true;
  }
  get rail() {
    return orderSteps(this.status, this.needed, 'shopper');
  }
  get open() {
    return this.status === 'proof ready';
  }
  // the shopper may answer only with the key, and only while the proof is out
  get canWrite() {
    return Boolean(this.key) && !this.keyRefused && this.open && !this.preview;
  }

  get signs() {
    return (this.order?.lines ?? [])
      .map((line) => ({ ...line, ...(this.local[line.lineId] ?? {}) }))
      .map((l) => ({
        ...l,
        ok: l.verdict === 'looks right',
        change: l.verdict === 'change',
        status:
          l.verdict === 'looks right'
            ? 'Looks right'
            : l.verdict === 'change'
              ? 'Change asked'
              : 'To check',
        busy: this.busy === l.lineId,
        error: this.errors[l.lineId] ?? '',
        saved: this.saved[l.lineId] ?? '',
      }));
  }
  get reviewed() {
    return this.signs.filter((s) => s.ok || s.change).length;
  }
  get changes() {
    return this.signs.filter((s) => s.change);
  }
  get allOk() {
    return this.signs.length > 0 && this.signs.every((s) => s.ok);
  }
  get progress() {
    return `${this.reviewed} of ${this.signs.length} checked`;
  }
  get okCount() {
    return this.signs.filter((s) => s.ok).length;
  }
  one = () => this.signs.length === 1;
  get canApprove() {
    return this.canWrite && this.allOk;
  }
  get changing() {
    return this.signs.find((s) => s.lineId === this.changeId);
  }

  // where the order is, who acts next and what happens then
  get now(): {
    tone: 'info' | 'success' | 'warning';
    title: string;
    text: string;
  } {
    if (!this.open) {
      if (this.current < 1)
        return {
          tone: 'info',
          title: 'Waiting on us',
          text: nextFor(this.status, this.needed),
        };
      if (this.status === 'shipped')
        return {
          tone: 'success',
          title: 'Out for delivery',
          text: 'Your signs are out for delivery. You don’t need to do anything else.',
        };
      if (this.status === 'printing')
        return {
          tone: 'success',
          title: 'Printing',
          text: 'We’re printing your signs. You don’t need to do anything else.',
        };
      return {
        tone: 'success',
        title: 'Approved',
        text: 'We print your signs next. You don’t need to do anything else.',
      };
    }
    if (!this.preview) {
      if (this.keyRefused)
        return {
          tone: 'warning',
          title: 'You can look, not answer',
          text: BAD_LINK,
        };
      if (!this.key)
        return {
          tone: 'info',
          title: 'You can look, not answer',
          text: 'This link is missing its key. Open the full link we sent you, or open the order from your account.',
        };
    }
    let left = this.signs.length - this.reviewed;
    let more = left ? ` ${left} more to check.` : '';
    if (this.changes.length) {
      let names = this.changes.map((s) => s.sign).join(', ');
      return {
        tone: 'warning',
        title: 'Waiting on us',
        text: `You asked for a change on ${names}. We’ll update ${this.changes.length === 1 ? 'this sign' : 'these signs'} and ask you again. Nothing prints meanwhile.${more}`,
      };
    }
    if (this.allOk)
      return {
        tone: 'success',
        title: 'Every sign looks right',
        text: 'Approve to start printing.',
      };
    if (this.reviewed)
      return {
        tone: 'info',
        title: 'Waiting on you',
        text: `${left} ${left === 1 ? 'sign' : 'signs'} left to check.`,
      };
    return {
      tone: 'info',
      title: 'Waiting on you',
      text: 'Look at each sign and tell us if it looks right. Nothing prints until every sign does and you approve.',
    };
  }
  // after an answer: the "what now" block comes into view, takes focus and is read out
  private showNow() {
    this.said = `${this.now.title}. ${this.now.text} ${this.progress}.`;
    // eslint-disable-next-line ember/no-runloop -- focus moves once the re-render lands
    schedule('afterRender', () => {
      let block = document.querySelector<HTMLElement>('[data-proof-now]');
      block?.scrollIntoView({ block: 'nearest' });
      (
        block?.querySelector<HTMLElement>('[data-proof-approve]') ?? block
      )?.focus();
    });
  }

  // saves one answer, then shows the record as the back office now holds it
  save = async (
    lineId: string,
    verdict: 'looks right' | 'change',
    comment: string,
  ): Promise<string> => {
    if (!this.order || this.busy) return 'busy';
    this.busy = lineId;
    this.errors = { ...this.errors, [lineId]: '' };
    this.saved = { ...this.saved, [lineId]: '' };
    // shown from the press; taken back below if the shop refuses it
    let before = this.local;
    let was =
      this.local[lineId]?.was ??
      answerOf(this.order.lines.find((l) => l.lineId === lineId));
    this.local = { ...this.local, [lineId]: { verdict, comment, was } };
    this.remember();
    this.showNow();
    try {
      await saveVerdict(
        this.order,
        this.key,
        lineId,
        verdict,
        comment,
        this.approver,
      );
      this.saved = {
        ...this.saved,
        [lineId]: verdict === 'change' ? 'Change request sent.' : 'Saved.',
      };
      this.busy = '';
      this.quietCheck();
      return '';
    } catch (e: any) {
      this.local = before;
      this.remember();
      let message = String(e?.message ?? e);
      if (message === BAD_LINK) this.keyRefused = true;
      else
        this.errors = {
          ...this.errors,
          [lineId]: `${message} Your answer was not saved.`,
        };
      return message;
    } finally {
      this.busy = '';
    }
  };
  // pressing the answer already given changes nothing
  looksRight = (lineId: string) =>
    this.signs.find((s) => s.lineId === lineId)?.ok
      ? undefined
      : this.save(lineId, 'looks right', '');
  askChange = (lineId: string, comment: string) => {
    this.changeId = lineId;
    this.note = comment;
    this.noteError = '';
    this.changeOpen = true;
  };
  closeChange = () => {
    this.changeOpen = false;
  };
  setNote = (value: string) => {
    this.note = value;
  };
  sendChange = async () => {
    let note = this.note.trim();
    if (!note) {
      this.noteError = 'Say what should change, so we can fix it.';
      return;
    }
    let failed = await this.save(this.changeId, 'change', note);
    if (failed && failed !== BAD_LINK)
      this.noteError = `${failed} Your note was not sent.`;
    else this.closeChange();
  };
  get approver() {
    return 'the customer, from the proof link';
  }

  toasts = new ToneToastStore();
  openOrder = () => globalThis.location?.assign(this.orderPageHref);
  approve = async () => {
    if (!this.order || !this.canApprove || this.busy) return;
    this.busy = 'approve';
    this.releaseError = '';
    try {
      let emailed = await approveOrder(this.order, this.key, this.approver);
      this.approvedAt = Date.now();
      this.remember();
      this.toasts.show({
        id: 'approved',
        title: 'Approved · your signs go to print next',
        message: emailed
          ? 'We emailed you a confirmation. Follow the order on its page.'
          : 'We’ll take it from here. Follow the order on its page.',
        tone: 'success',
        duration: 6,
        actionLabel: 'See your order',
        onAction: this.openOrder,
      });
      this.showNow();
      this.quietCheck();
    } catch (e: any) {
      let message = String(e?.message ?? e);
      if (message === BAD_LINK) this.keyRefused = true;
      else this.releaseError = `${message} The order was not approved.`;
    } finally {
      this.busy = '';
    }
  };
  get approving() {
    return this.busy === 'approve';
  }
  get checking() {
    return this.busy === 'check';
  }

  <template>
    <div class='pa' {{LoadFonts}} {{DocumentScroll}}>
      <ShopHeader @realm={{this.realm}} />
      <ToneToaster
        @store={{this.toasts}}
        @tone='success'
        @label='Order approved'
      />
      {{#if this.preview}}
        {{#unless this.isLoading}}
          <p class='preview-bar'><EyeIcon
              class='preview-icon'
              aria-hidden='true'
            /><span><strong>Preview</strong>
              · what your customer sees. Only they can answer here.</span></p>
        {{/unless}}
      {{/if}}

      {{#if this.isLoading}}
        <main class='page' aria-label='Check your final preview'>
          <PageIntro
            @title='Check your final preview'
            @lede='A last look at your signs before we print them.'
          />
          <LoadingState @label='Loading your final preview' />
        </main>
      {{else if this.isMissing}}
        <main class='page' aria-label='Check your final preview'>
          <PageIntro
            @title='Check your final preview'
            @lede='A last look at your signs before we print them.'
          />
          {{! shortcut: the shop has no public contact address, so the account (which lists every order with its link) is the way back; add a contact link once the shop publishes one }}
          <EmptyState
            @title={{if
              this.noId
              'Open your final preview from its link'
              'We can’t find that order'
            }}
            @message={{if
              this.noId
              'When your final preview is ready, we email you a “Check your signs” link. Open it from that email, or find the order in your account.'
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
        </main>
      {{else if this.isError}}
        <main class='page' aria-label='Check your final preview'>
          <PageIntro
            @title='Check your final preview'
            @lede='A last look at your signs before we print them.'
          />
          <Alert
            @tone='danger'
            @title='Your final preview could not be loaded'
          >{{this.loadError}}
            This is on our side. Try again in a moment.</Alert>
          <div class='acts'><Button
              @appearance='outlined'
              @href={{this.shopHref}}
            >Back to the shop</Button></div>
        </main>
      {{else}}
        <main class='page' aria-label='Check your final preview'>
          <PageIntro
            @title='Check your final preview'
            @lede='Order {{this.order.orderNumber}}. Look at every sign: nothing prints until each one looks right and you approve.'
          />
          <StepList
            @steps={{this.rail.steps}}
            @current={{this.rail.current}}
            @label='Where your order is'
          />

          <p class='boxel-sr-only' role='status'>{{this.said}}</p>
          {{#if this.releaseError}}<Alert
              @tone='danger'
              @title='That did not go through'
            >{{this.releaseError}}</Alert>{{/if}}

          <section class='sec' aria-labelledby='s-signs'>
            {{! where the order is and who acts next: one line beside the signs, not a box }}
            <div class='sec-head signs-head'>
              <div class='now' data-proof-now tabindex='-1'>
                <h2 id='s-signs'>Your signs</h2>
                <span class='state' data-tone={{this.now.tone}}><span
                    class='dot'
                    aria-hidden='true'
                  ></span>{{this.now.title}}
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
            <p class='muted now-text'>{{this.now.text}}</p>
            <ul class='signs'>
              {{#each this.signs key='lineId' as |s|}}
                <li class='sign'>
                  <img
                    class='art'
                    src={{s.picture}}
                    alt='Final preview of {{s.sign}}'
                  />
                  <div class='what'>
                    <div class='sec-head'>
                      <h3>{{s.sign}}</h3>
                      <StatusChip
                        @value={{s.status}}
                        @tone={{if
                          s.ok
                          'success'
                          (if s.change 'warning' 'neutral')
                        }}
                      />
                    </div>
                    <p class='muted small'>{{s.detail}}</p>
                    {{#if s.staffNote}}
                      <figure class='shop-note'>
                        <span class='shop-mark' aria-hidden='true'>T</span>
                        <span class='shop-text'><figcaption
                            class='shop-cap'
                          >From the shop</figcaption><span
                          >{{s.staffNote}}</span></span>
                      </figure>
                    {{/if}}
                    {{#if s.change}}<p class='small'>You asked:
                        {{s.comment}}</p>{{/if}}
                    {{#if this.canWrite}}
                      <div class='acts answer'>
                        <Button
                          @tone={{if s.ok 'success' 'neutral'}}
                          @appearance={{if s.ok 'filled' 'outlined'}}
                          @busy={{s.busy}}
                          @busyLabel='Saving'
                          @disabled={{if this.busy true false}}
                          aria-label='Looks right: {{s.sign}}'
                          aria-pressed={{if s.ok 'true' 'false'}}
                          {{on 'click' (fn this.looksRight s.lineId)}}
                        >Looks right</Button>
                        <Button
                          @tone={{if s.change 'warning' 'neutral'}}
                          @appearance={{if s.change 'filled' 'outlined'}}
                          @disabled={{if this.busy true false}}
                          aria-label='{{if
                            s.change
                            "Edit your note"
                            "Ask for a change"
                          }}: {{s.sign}}'
                          aria-pressed={{if s.change 'true' 'false'}}
                          {{on 'click' (fn this.askChange s.lineId s.comment)}}
                        >{{if
                            s.change
                            'Edit your note'
                            'Ask for a change'
                          }}</Button>
                      </div>
                    {{/if}}
                    <p class='small muted' role='status'>{{s.saved}}</p>
                    {{#if s.error}}<p
                        class='small err'
                        role='alert'
                      >{{s.error}}</p>{{/if}}
                  </div>
                </li>
              {{/each}}
            </ul>
          </section>

          <div class='acts'>
            {{#if this.open}}<Button
                @appearance='outlined'
                @href={{this.orderPageHref}}
              >See your order</Button>{{/if}}
          </div>

          {{#if this.open}}
            <div class='approve-bar'>
              <span class='approve-text'><strong>{{this.okCount}}
                  of
                  {{this.signs.length}}
                  {{if (this.one) 'sign looks' 'signs look'}}
                  right</strong><span class='muted small'>Check each sign, then
                  approve the order.</span></span>
              <Button
                @appearance='accent'
                data-proof-approve
                @busy={{this.approving}}
                @busyLabel='Approving'
                @disabled={{if this.canApprove false true}}
                {{on 'click' this.approve}}
              >Approve and send to print</Button>
            </div>
          {{else}}
            <div class='acts'><Button
                @appearance={{if this.current 'accent' 'outlined'}}
                @href={{this.orderPageHref}}
              >See your order</Button></div>
          {{/if}}

          <Drawer
            class='change'
            @open={{this.changeOpen}}
            @onClose={{this.closeChange}}
            @label='Ask for a change on {{this.changing.sign}}'
            @placement='end'
          >
            <:title><DrawerHead
                @title='Ask for a change'
                @onClose={{this.closeChange}}
              /></:title>
            <:default>
              {{#if this.changing}}
                <div class='change-body'>
                  <img
                    class='art'
                    src={{this.changing.picture}}
                    alt='Final preview of {{this.changing.sign}}'
                  />
                  <Field
                    @label='What should change on {{this.changing.sign}}?'
                    @error={{this.noteError}}
                    @hint='We read this before anything prints.'
                    as |id|
                  >
                    <NoteInput
                      @controlId={{id}}
                      @value={{this.note}}
                      @onInput={{this.setNote}}
                    />
                  </Field>
                </div>
              {{/if}}
            </:default>
            <:footer>
              <div class='acts'>
                <Button
                  @appearance='accent'
                  @busy={{this.changing.busy}}
                  @busyLabel='Sending'
                  {{on 'click' this.sendChange}}
                >Send change request</Button>
                <Button
                  @appearance='outlined'
                  {{on 'click' this.closeChange}}
                >Cancel</Button>
              </div>
            </:footer>
          </Drawer>
        </main>
      {{/if}}
    </div>

    <style scoped>
      .pa {
        container-type: inline-size;
        min-height: 100%;
        background: var(--background);
        color: var(--foreground);
      }
      .page {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-lg);
        /* centered, at most 72rem wide */
        box-sizing: border-box;
        width: 100%;
        max-width: 72rem;
        margin-inline: auto;
        padding: var(--boxel-sp-xl);
      }
      .what,
      .sec,
      .change-body {
        display: flex;
        flex-direction: column;
        min-width: 0;
      }
      .what {
        gap: var(--boxel-sp-xs);
      }
      .change-body {
        gap: var(--boxel-sp);
      }
      .muted {
        color: var(--muted-foreground);
      }
      .small {
        font-size: var(--boxel-font-size-xs);
      }
      .sec {
        gap: var(--boxel-sp-sm);
      }
      .sec-head {
        display: flex;
        justify-content: space-between;
        align-items: baseline;
        flex-wrap: wrap;
        gap: var(--boxel-sp-sm);
      }
      .signs {
        list-style: none;
        margin: 0;
        padding: 0;
      }
      /* two signs a row: each card is its picture over its details, the pictures one height so the row lines up */
      .signs {
        display: grid;
        grid-template-columns: repeat(2, minmax(0, 1fr));
        gap: var(--boxel-sp);
      }
      .sign {
        display: grid;
        grid-template-rows: auto 1fr;
        gap: var(--boxel-sp);
        padding: var(--boxel-sp);
        border: 1px solid var(--border);
        border-radius: var(--radius);
      }
      .art {
        display: block;
        width: 100%;
        height: 14rem;
        object-fit: contain;
        box-sizing: border-box;
        padding: var(--boxel-sp);
        border-radius: var(--radius);
        background: var(--muted);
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
      .signs-head {
        align-items: center;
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
      .state[data-tone='success'] .dot {
        background: var(--chart-2, var(--primary));
      }
      .state[data-tone='warning'] .dot {
        background: var(--destructive);
      }
      .refresh {
        display: inline-flex;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
      .now-text {
        margin: 0;
      }
      .shop-note {
        display: flex;
        gap: var(--boxel-sp-xs);
        margin: 0;
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
        border-radius: var(--radius);
        background: var(--muted);
      }
      .shop-mark {
        display: grid;
        flex: none;
        place-items: center;
        width: 1.75rem;
        height: 1.75rem;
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
      .answer > * {
        flex: 1 1 10rem;
      }
      /* the one decision of the page, docked at the bottom while the signs scroll */
      .approve-bar {
        position: sticky;
        bottom: 0;
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        justify-content: space-between;
        gap: var(--boxel-sp-sm);
        margin-inline: calc(-1 * var(--boxel-sp-xl));
        padding: var(--boxel-sp-sm) var(--boxel-sp-xl);
        border-top: 1px solid var(--border);
        background: var(--background);
      }
      .approve-text {
        display: grid;
        gap: var(--boxel-sp-5xs);
      }
      .now:focus-visible {
        outline: 2px solid var(--ring);
        outline-offset: 2px;
      }
      .acts {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
      .change {
        --pretui-drawer-size: 26rem;
      }
      .err {
        color: var(--destructive);
      }
      @container (max-width: 47.5rem) {
        .page {
          padding: var(--boxel-sp);
        }
        .preview-bar {
          padding-inline: var(--boxel-sp);
        }
        .approve-bar {
          margin-inline: calc(-1 * var(--boxel-sp));
          padding-inline: var(--boxel-sp);
        }
        .signs {
          grid-template-columns: minmax(0, 1fr);
        }
        .art {
          height: 11rem;
        }
      }
    </style>
  </template>
}

// one title from the first render on, whatever the record's name or the order's state
class ProofHead extends ShareHead {
  get title() {
    return 'Final preview · Tactile';
  }
}

export class ProofApproval extends CardDef {
  static displayName = 'Customer proof (page)';
  static prefersWideFormat = true;
  static icon = FileCheckIcon;
  static isolated = ProofPage;
  static head = ProofHead;
}
