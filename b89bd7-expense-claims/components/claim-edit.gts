import { Component } from '@cardstack/base/card-api';
import type { ExpenseClaim } from '../expense-claim';
import { ScanBar } from './scan-bar';
import type { ClaimStatus } from '../claim-logic';

// The claim's edit form: only what the employee fills in. The approval chain,
// its notes, the bill and the submitted date are written by commands, so they are
// not here. Once submitted, the claim is locked (shown read-only) so an approval
// always covers what was approved; a rejected claim opens again.
export class ClaimEdit extends Component<typeof ExpenseClaim> {
  get locked() {
    let status = (this.args.model.status ?? 'draft') as ClaimStatus;
    return status !== 'draft' && status !== 'rejected';
  }

  <template>
    <div class='claim-edit' data-test-claim-edit>
      {{#if this.locked}}
        <p class='locked' role='status' data-test-claim-locked>
          This claim is submitted, so it is locked: the approval covers what was
          approved. A rejected claim can be changed and submitted again.
        </p>
        <section class='grid'>
          <div class='f'><span class='l'>Claim no</span>{{@model.claimNo}}</div>
          <div class='f'><span class='l'>Employee</span><@fields.employee
              @format='atom'
            /></div>
          <div class='f'><span class='l'>Policy</span><@fields.policy
              @format='atom'
            /></div>
          <label class='f f-wide'><span class='l'>Purpose</span><@fields.purpose
            /></label>
        </section>
        <section>
          <h2>Receipts</h2>
          <@fields.lines @format='embedded' />
        </section>
      {{else}}
        <section class='grid'>
          <label class='f'><span class='l'>Claim no</span><@fields.claimNo
            /></label>
          <div class='f'><span class='l'>Employee</span><@fields.employee
            /></div>
          <div class='f'><span class='l'>Policy</span><@fields.policy /></div>
          <label class='f f-wide'><span class='l'>Purpose</span><@fields.purpose
            /></label>
        </section>
        <section>
          <h2>Receipts</h2>
          <ScanBar
            @claim={{@model}}
            @commandContext={{@context.commandContext}}
          />
          <@fields.lines />
        </section>
      {{/if}}
    </div>
    <style scoped>
      .claim-edit {
        container-type: inline-size;
        display: grid;
        grid-template-columns: minmax(0, 1fr);
        gap: var(--boxel-sp-lg);
        padding: var(--boxel-sp-lg);
      }
      .grid {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(14rem, 1fr));
        gap: var(--boxel-sp-sm);
      }
      .f {
        display: grid;
        gap: var(--boxel-sp-4xs);
        min-width: 0;
      }
      .f-wide {
        grid-column: 1 / -1;
      }
      .l {
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      h2 {
        margin: 0 0 var(--boxel-sp-xs);
        font-size: var(--boxel-font-size);
      }
      .locked {
        margin: 0;
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
        border: 1px solid var(--border);
        border-radius: var(--boxel-border-radius);
        background-color: var(--muted);
        color: var(--foreground);
      }
    </style>
  </template>
}
