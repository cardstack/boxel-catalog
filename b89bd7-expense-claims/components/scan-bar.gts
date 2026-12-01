import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import type { CommandContext } from '@cardstack/runtime-common';
import SparklesIcon from '@cardstack/boxel-icons/sparkles';
import { Alert } from '@cardstack/pretui/components/alert';
import { Button } from '@cardstack/pretui/components/button';
import { ALERT_STYLE } from '@cardstack/catalog/components/pretui-helpers';
import { ScanReceiptCommand } from '../commands/scan-receipt-command';
import { needsScan } from '../scan-logic';

// What the bar reads from the claim (a card format's @model is a partial ExpenseClaim).
interface ScanLine {
  hasReceipt?: boolean | null;
  receipt?: { resolvedUrl?: string | null } | null;
  aiFilled?: (string | null | undefined)[] | null;
  merchant?: string | null;
  date?: unknown;
  amount?: number | null;
  categoryLabel?: string | null;
}

interface Signature {
  Args: {
    claim: { lines?: (ScanLine | null | undefined)[] | null };
    commandContext?: CommandContext;
  };
}

// "Read receipts": AI fills the EMPTY fields of the lines that have a receipt photo
// (ScanReceiptCommand), and marks them AI for the employee to check. Shown on the
// claim's page and in its edit form while the claim can still change.
export class ScanBar extends Component<Signature> {
  @tracked busy = false;
  @tracked error: string | undefined;
  @tracked notice: string | undefined;
  @tracked notes: string[] = [];

  get count() {
    return (this.args.claim.lines ?? []).filter(
      (l) =>
        l &&
        needsScan({
          hasReceipt: Boolean(l.hasReceipt),
          receiptUrl: l.receipt?.resolvedUrl,
          aiFilled: l.aiFilled,
          merchant: l.merchant,
          date: l.date,
          amount: l.amount,
          category: l.categoryLabel,
        }),
    ).length;
  }
  get label() {
    return this.count === 1 ? 'Read receipt' : 'Read receipts';
  }
  get hint() {
    let n = this.count;
    return `${n} receipt photo${n === 1 ? '' : 's'} not read yet. AI fills only the empty fields and marks them AI for you to check.`;
  }

  read = async () => {
    let ctx = this.args.commandContext;
    if (!ctx) {
      this.error = 'Actions are unavailable in this view.';
      return;
    }
    this.busy = true;
    this.error = undefined;
    this.notice = undefined;
    this.notes = [];
    try {
      let result = await new ScanReceiptCommand(ctx).execute({
        claim: this.args.claim,
      } as any);
      this.notice = result?.lead || result?.message || 'Receipts read.';
      this.notes = ((result?.notes ?? []) as (string | null)[]).filter(
        (n): n is string => Boolean(n),
      );
    } catch (e: any) {
      this.error = e?.message ?? String(e);
    } finally {
      this.busy = false;
    }
  };

  <template>
    {{#if this.count}}
      <div class='scan' data-test-scan-bar>
        <p class='hint'>{{this.hint}}</p>
        <Button
          @tone='primary'
          @appearance='outlined'
          @size='xs'
          @icon={{SparklesIcon}}
          @busy={{this.busy}}
          @busyLabel='Reading'
          @disabled={{this.busy}}
          {{on 'click' this.read}}
          data-test-scan-receipts
        >{{this.label}}</Button>
      </div>
    {{/if}}
    {{#if this.error}}
      <Alert
        @tone='danger'
        @title='Receipts not read'
        style={{ALERT_STYLE.danger}}
        data-test-scan-error
      >{{this.error}}</Alert>
    {{/if}}
    {{#if this.notice}}
      <Alert
        @tone='info'
        @title='Receipts read'
        style={{ALERT_STYLE.info}}
        data-test-scan-notice
      >
        <p class='lead'>{{this.notice}}</p>
        {{#if this.notes.length}}
          <ul class='notes'>
            {{#each this.notes as |note|}}
              <li data-test-scan-note>{{note}}</li>
            {{/each}}
          </ul>
        {{/if}}
      </Alert>
    {{/if}}
    <style scoped>
      .scan {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        justify-content: space-between;
        gap: var(--boxel-sp-xs) var(--boxel-sp-sm);
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
      }
      .lead {
        margin: 0;
      }
      .notes {
        margin: var(--boxel-sp-4xs) 0 0;
        padding-left: 1.1em;
        display: grid;
        gap: var(--boxel-sp-5xs);
      }
      .hint {
        flex: 1 1 14rem;
        margin: 0;
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
    </style>
  </template>
}
