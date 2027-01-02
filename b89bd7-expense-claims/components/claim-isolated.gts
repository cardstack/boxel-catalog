import { Component } from '@cardstack/base/card-api';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { eq } from '@cardstack/boxel-ui/helpers';
import ReceiptIcon from '@cardstack/boxel-icons/receipt';
import { Alert } from '@cardstack/pretui/components/alert';
import { Button } from '@cardstack/pretui/components/button';
import { Chip } from '@cardstack/pretui/components/chip';
import { Field } from '@cardstack/pretui/components/field';
import { Textarea } from '@cardstack/pretui/components/textarea';
import { ALERT_STYLE } from '@cardstack/catalog/components/pretui-helpers';
import {
  IsoHead,
  IsoPage,
  Kv,
  Panel,
  SheetLine,
  StatStrip,
  type StripItem,
} from '@cardstack/catalog/cards/shared/compact-sheet';
import { DotLabel } from '@cardstack/catalog/cards/hr/dot-enum-field';
import { ApproveChainStepCommand } from '@cardstack/catalog/cards/hr/commands/approve-chain-step-command';
import { SubmitClaimCommand } from '../commands/submit-claim-command';
import { SendClaimToBooksCommand } from '../commands/send-claim-to-books-command';
import { ScanBar } from './scan-bar';
import {
  CLAIM_STATUS_HUES,
  FLAG_LABELS,
  dayText,
  flagCountText,
  moneyText,
  type ClaimStatus,
} from '../claim-logic';
import type { ExpenseClaim } from '../expense-claim';

// The claim's page, in the HR kit's layout (IsoPage / IsoHead / Panel) so it sits
// beside PTO requests and offers as one family. The employee submits from the
// header; the current approver decides in the Approval panel.
export class ClaimIsolated extends Component<typeof ExpenseClaim> {
  @tracked busy = false;
  @tracked error: string | undefined;
  @tracked notice: string | undefined;
  @tracked comment = '';

  get status(): ClaimStatus {
    return (this.args.model.status ?? 'draft') as ClaimStatus;
  }
  get hue() {
    return CLAIM_STATUS_HUES[this.status];
  }
  /**
   * False only for a viewer who can't write this workspace (a published copy, a
   * read-only share): then no action is offered, since none could be saved.
   */
  get canAct() {
    return this.args.canEdit !== false;
  }
  get canSubmit() {
    return (
      this.canAct && (this.status === 'draft' || this.status === 'rejected')
    );
  }
  get submitLabel() {
    return this.status === 'rejected' ? 'Submit again' : 'Submit for approval';
  }
  /** Approved and not yet in the books. Who may enter a bill is the Ledger's own roles' call. */
  get canSend() {
    return this.canAct && this.status === 'approved';
  }
  get awaitingDecision() {
    return this.args.model.approvalChain?.status === 'in-progress';
  }
  get canDecide() {
    return this.canAct && this.awaitingDecision;
  }
  /** The header gets an actions row only when there is a button for it (no empty row on phones). */
  get hasActions() {
    return this.canSubmit || this.canSend;
  }
  get nextApprover(): string | undefined {
    let chain = this.args.model.approvalChain;
    let step = chain?.steps?.[chain?.currentStepIndex ?? -1];
    return (step as any)?.approver?.name ?? undefined;
  }
  get decideLabel() {
    return this.nextApprover
      ? `Comment from ${this.nextApprover} (optional)`
      : 'Comment (optional)';
  }

  /** Policy flags recorded at submission (P1, P3, P4). */
  get flags() {
    return (this.args.model.policyFlags ?? []).filter(Boolean);
  }
  get flagTitle() {
    let text = flagCountText(this.flags.length);
    return this.awaitingDecision ? `${text} to check` : `${text} at submission`;
  }
  get flagLabelsByLine() {
    let byLine = new Map<number, string[]>();
    for (let flag of this.flags) {
      let label = FLAG_LABELS[flag.rule ?? ''];
      if (!flag.lineNo || !label) continue;
      let labels = byLine.get(flag.lineNo) ?? [];
      if (!labels.includes(label)) labels.push(label);
      byLine.set(flag.lineNo, labels);
    }
    return byLine;
  }

  get rows() {
    let currency = this.args.model.currency;
    let flagged = this.flagLabelsByLine;
    return (this.args.model.lines ?? []).filter(Boolean).map((l, i) => ({
      date: dayText(l.date),
      merchant: l.merchant || '—',
      category: l.categoryLabel || '—',
      amount: moneyText(l.amountMinor, currency),
      note: l.note,
      receiptUrl: l.receipt?.resolvedUrl,
      receiptAlt: `Receipt from ${l.merchant || 'merchant'}`,
      flags: flagged.get(i + 1) ?? [],
      ai: l.aiChecked ? `AI · ${l.aiChecked}` : '',
    }));
  }

  get strip(): StripItem[] {
    let m = this.args.model;
    let count = m.lineCount ?? 0;
    return [
      {
        label: 'Total',
        value: m.totalText,
        hint: `${count} receipt${count === 1 ? '' : 's'}`,
        tone: 'info',
      },
      {
        label: 'Approval',
        value: m.statusLabel,
        hint: this.nextApprover ? `${this.nextApprover} next` : undefined,
        tone:
          this.status === 'rejected'
            ? 'danger'
            : this.status === 'in-progress'
              ? 'warning'
              : 'neutral',
      },
      {
        label: 'Submitted',
        value: m.submittedDate ? dayText(m.submittedDate) : 'Not yet',
      },
    ];
  }

  get linkedItems() {
    let m = this.args.model;
    return [
      { key: 'Employee', value: m.employeeName || 'Not chosen' },
      { key: 'Policy', value: 'No policy linked' },
      { key: 'Bill', value: 'Not in the books yet' },
    ];
  }
  get detailItems() {
    let m = this.args.model;
    return [
      { key: 'Claim no', value: m.claimNo || '—' },
      { key: 'Currency', value: m.currency || '—' },
    ];
  }

  setComment = (value: string) => {
    this.comment = value;
  };
  submit = () => {
    void this.perform(async (ctx) => {
      let result = await new SubmitClaimCommand(ctx).execute({
        claim: this.args.model,
      } as any);
      return result?.message ?? 'Submitted.';
    });
  };
  send = () => {
    void this.perform(async (ctx) => {
      let result = await new SendClaimToBooksCommand(ctx).execute({
        claim: this.args.model,
      } as any);
      return result?.message ?? 'Sent to the books.';
    });
  };
  decide = (decision: 'approved' | 'rejected') => {
    void this.perform(async (ctx) => {
      let chain = this.args.model.approvalChain;
      await new ApproveChainStepCommand(ctx).execute({
        target: this.args.model,
        stepIndex: chain?.currentStepIndex,
        decision,
        comment: this.comment.trim() || undefined,
      } as any);
      this.comment = '';
      return decision === 'approved' ? 'Step approved.' : 'Claim rejected.';
    });
  };
  private perform = async (work: (ctx: any) => Promise<string>) => {
    let ctx = this.args.context?.commandContext;
    if (!ctx) {
      this.error = 'Actions are unavailable in this view.';
      return;
    }
    this.error = undefined;
    this.notice = undefined;
    this.busy = true;
    try {
      this.notice = await work(ctx);
    } catch (e: any) {
      this.error = e?.message ?? String(e);
    } finally {
      this.busy = false;
    }
  };

  <template>
    <IsoPage data-test-expense-claim>
      <:head>
        {{#if this.hasActions}}
          <IsoHead @title={{@model.cardTitle}} @meta={{@model.purpose}}>
            <:mark><ReceiptIcon width='18' height='18' /></:mark>
            <:aside><DotLabel
                @label={{@model.statusLabel}}
                @hue={{this.hue}}
                data-test-status
              /></:aside>
            <:stats><StatStrip @items={{this.strip}} /></:stats>
            <:actions as |a|>
              {{#if this.canSubmit}}
                <a.Action
                  @id='submit'
                  @label={{this.submitLabel}}
                  @primary={{true}}
                  @loading={{this.busy}}
                  @disabled={{this.busy}}
                  @onClick={{this.submit}}
                />
              {{/if}}
              {{#if this.canSend}}
                <a.Action
                  @id='send-to-books'
                  @label='Send to books'
                  @primary={{true}}
                  @loading={{this.busy}}
                  @disabled={{this.busy}}
                  @onClick={{this.send}}
                />
              {{/if}}
            </:actions>
          </IsoHead>
        {{else}}
          <IsoHead @title={{@model.cardTitle}} @meta={{@model.purpose}}>
            <:mark><ReceiptIcon width='18' height='18' /></:mark>
            <:aside><DotLabel
                @label={{@model.statusLabel}}
                @hue={{this.hue}}
                data-test-status
              /></:aside>
            <:stats><StatStrip @items={{this.strip}} /></:stats>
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
        {{#if this.notice}}
          <Alert
            @tone='success'
            @title={{this.notice}}
            style={{ALERT_STYLE.success}}
            data-test-notice
          />
        {{/if}}

        <Panel @title='Receipts'>
          {{#if this.canSubmit}}
            <ScanBar
              @claim={{@model}}
              @commandContext={{@context.commandContext}}
            />
          {{/if}}
          {{#if this.rows.length}}
            <div class='lines-wrap'>
              <table class='lines'>
                <thead>
                  <tr>
                    <th scope='col'>Date</th>
                    <th scope='col'>Merchant</th>
                    <th scope='col'>Category</th>
                    <th scope='col' class='num'>Amount</th>
                    <th scope='col'>Receipt</th>
                  </tr>
                </thead>
                <tbody>
                  {{#each this.rows as |row|}}
                    <tr data-test-line>
                      <td class='c-date'>{{row.date}}</td>
                      <td class='c-merchant'><span
                          class='merchant'
                        >{{row.merchant}}</span>{{#if row.note}}<span
                            class='note'
                          >{{row.note}}</span>{{/if}}{{#if
                          row.flags.length
                        }}<span class='line-flags'>{{#each
                              row.flags
                              as |label|
                            }}<Chip
                                @label={{label}}
                                @tone='warning'
                                @appearance='plain'
                                data-test-line-flag
                              />{{/each}}</span>{{/if}}{{#if row.ai}}<span
                            class='line-flags'
                          ><Chip
                              @label={{row.ai}}
                              @tone='info'
                              @appearance='plain'
                              title='Read from the receipt by AI; changing a value removes it from this list.'
                              data-test-line-ai
                            /></span>{{/if}}</td>
                      <td class='c-category'>{{row.category}}</td>
                      <td class='c-amount num'>{{row.amount}}</td>
                      <td class='c-receipt'>
                        {{#if row.receiptUrl}}
                          <img
                            class='thumb'
                            src={{row.receiptUrl}}
                            alt={{row.receiptAlt}}
                          />
                        {{else}}
                          <span class='muted'>No receipt</span>
                        {{/if}}
                      </td>
                    </tr>
                  {{/each}}
                </tbody>
                <tfoot>
                  <tr>
                    <th scope='row' colspan='3' class='c-label'>Total</th>
                    <td
                      class='c-amount num'
                      data-test-total
                    >{{@model.totalText}}</td>
                    <td class='c-pad'></td>
                  </tr>
                </tfoot>
              </table>
            </div>
          {{else}}
            <SheetLine><span class='muted'>No receipts yet. Add a line in edit
                mode.</span></SheetLine>
          {{/if}}
        </Panel>

        <Panel @title='Approval'>
          {{#if this.flags.length}}
            <div class='flags'>
              <Alert
                @tone='warning'
                @title={{this.flagTitle}}
                style={{ALERT_STYLE.attention}}
                data-test-flags
              >
                <ul class='flag-list'>
                  {{#each this.flags as |flag|}}
                    <li>{{flag.message}}</li>
                  {{/each}}
                </ul>
              </Alert>
            </div>
          {{/if}}
          {{#if @model.approvalChain.steps.length}}
            <@fields.approvalChain @format='embedded' />
            {{#if @model.approvalNotes.length}}
              <ul class='why' aria-label='Why these approvers'>
                {{#each @model.approvalNotes as |note|}}
                  <li>{{note}}</li>
                {{/each}}
              </ul>
            {{/if}}
          {{else}}
            <SheetLine><span class='muted'>Not submitted yet. The employee's
                manager approves first; the policy adds Finance above its limit.</span></SheetLine>
          {{/if}}
          {{#if this.canDecide}}
            <div class='decide'>
              <Field @label={{this.decideLabel}} as |id|>
                <Textarea
                  @controlId={{id}}
                  @value={{this.comment}}
                  @onInput={{this.setComment}}
                  @placeholder='Why you approve or reject'
                />
              </Field>
              <div
                class='decide-actions'
                role='toolbar'
                aria-label='Decide the current approval step'
              >
                <Button
                  @tone='primary'
                  @appearance='accent'
                  @size='xs'
                  @busy={{this.busy}}
                  @disabled={{this.busy}}
                  {{on 'click' (fn this.decide 'approved')}}
                  data-test-approve
                >Approve</Button>
                <Button
                  @tone='danger'
                  @appearance='link'
                  @size='xs'
                  @disabled={{this.busy}}
                  {{on 'click' (fn this.decide 'rejected')}}
                  data-test-reject
                >Reject</Button>
              </div>
            </div>
          {{/if}}
        </Panel>
      </:main>
      <:aside>
        <Panel @title='Linked'>
          <Kv @items={{this.linkedItems}}>
            <:value as |row|>
              {{#if (eq row.key 'Employee')}}
                {{#if @model.employee}}<@fields.employee
                    @format='atom'
                    @displayContainer={{false}}
                  />{{else}}{{row.value}}{{/if}}
              {{else if (eq row.key 'Policy')}}
                {{#if @model.policy}}<@fields.policy
                    @format='atom'
                    @displayContainer={{false}}
                  />{{else}}{{row.value}}{{/if}}
              {{else if (eq row.key 'Bill')}}
                {{#if @model.bill}}<@fields.bill
                    @format='atom'
                    @displayContainer={{false}}
                  />{{else}}{{row.value}}{{/if}}
              {{else}}
                {{row.value}}
              {{/if}}
            </:value>
          </Kv>
        </Panel>
        <Panel @title='Details'><Kv @items={{this.detailItems}} /></Panel>
      </:aside>
    </IsoPage>
    <style scoped>
      .lines-wrap {
        --_thumb: 2.25rem;
        container-type: inline-size;
      }
      .lines {
        width: 100%;
        border-collapse: collapse;
        font-size: var(--boxel-font-size-sm);
      }
      .lines th,
      .lines td {
        padding: var(--boxel-sp-2xs) var(--boxel-sp-xs);
        border-bottom: 1px solid var(--border);
        text-align: left;
        vertical-align: middle;
      }
      .lines thead th {
        font-weight: 500;
        color: var(--muted-foreground);
      }
      .lines tfoot th,
      .lines tfoot td {
        font-weight: 600;
        border-bottom: none;
      }
      .lines .num {
        text-align: right;
        font-variant-numeric: tabular-nums;
        white-space: nowrap;
      }
      .c-date {
        white-space: nowrap;
      }
      .merchant {
        display: block;
      }
      .note {
        display: block;
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      .thumb {
        display: block;
        width: var(--_thumb);
        height: var(--_thumb);
        object-fit: cover;
        border-radius: var(--boxel-border-radius-sm);
        border: 1px solid var(--border);
      }
      .muted {
        color: var(--muted-foreground);
      }
      /* Narrow panes (phones): each line becomes a two-column block. */
      @container (max-width: 34rem) {
        .lines,
        .lines tbody,
        .lines tfoot {
          display: block;
        }
        .lines thead {
          display: none;
        }
        .lines tr {
          display: grid;
          grid-template-columns: minmax(0, 1fr) auto;
          grid-template-areas:
            'merchant amount'
            'date receipt'
            'category receipt';
          column-gap: var(--boxel-sp-xs);
          padding: var(--boxel-sp-xs);
          border-bottom: 1px solid var(--border);
        }
        .lines th,
        .lines td {
          padding: 0;
          border-bottom: none;
        }
        .c-merchant {
          grid-area: merchant;
        }
        .merchant {
          font-weight: 600;
        }
        .c-amount {
          grid-area: amount;
        }
        .c-date {
          grid-area: date;
          color: var(--muted-foreground);
        }
        .c-category {
          grid-area: category;
          color: var(--muted-foreground);
        }
        .c-receipt {
          grid-area: receipt;
          justify-self: end;
        }
        .lines tfoot tr {
          grid-template-areas: 'label amount';
          border-bottom: none;
        }
        .c-label {
          grid-area: label;
        }
        .c-pad {
          display: none;
        }
      }
      .line-flags {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-5xs) var(--boxel-sp-xs);
        margin-top: var(--boxel-sp-5xs);
        font-size: var(--boxel-font-size-xs);
      }
      .flags {
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm) 0;
      }
      .flag-list {
        margin: 0;
        padding-left: 1.1em;
        display: grid;
        gap: var(--boxel-sp-5xs);
      }
      .why {
        margin: 0;
        padding: var(--boxel-sp-2xs) var(--boxel-sp-sm);
        list-style: none;
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      .decide {
        display: grid;
        gap: var(--boxel-sp-xs);
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
      }
      .decide-actions {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
    </style>
  </template>
}
