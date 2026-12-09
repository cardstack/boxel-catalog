import {
  CardDef,
  contains,
  field,
  linksTo,
  StringField,
} from '@cardstack/base/card-api';
import { Command } from '@cardstack/runtime-common';
import GetCardCommand from '@cardstack/boxel-host/commands/get-card';
import PatchCardInstanceCommand from '@cardstack/boxel-host/commands/patch-card-instance';
import { operations } from '@cardstack/base/operations';

import {
  PurchaseOrder,
  PO_ROUTE_STEP_ROLES,
  poApprovalRouteFor,
} from '../purchase-order';
import { ProcurementBudget } from '../procurement-budget';
import { ApprovalDecisionField } from '../../hr/approval-step-field';
import { ApproveChainStepCommand } from '../../hr/commands/approve-chain-step-command';

// Approve Purchase Order — decides the current step of a PO's
// threshold-routed approval chain, reusing the shared
// ApproveChainStepCommand (from cards/hr) for the
// step mutation itself. What this command adds is the procurement
// consequence: when the chain completes, the PO flips to `approved` and its
// total is COMMITTED against the linked budget (commitment accounting);
// a rejection flips the PO to `rejected` and commits nothing.

// The status is merged over the PO's stored file by the realm. A patch
// through the store would send the whole PO as held here, whose chain is
// still the one from before the realm wrote the decision, and put the
// pending step back.
async function setStatus(po: PurchaseOrder, status: 'approved' | 'rejected') {
  await (operations(po) as any).update({ attributes: { status } });
}

export class ApprovePurchaseOrderInput extends CardDef {
  @field purchaseOrder = linksTo(() => PurchaseOrder, { searchable: true });
  @field decision = contains(ApprovalDecisionField);
  @field comment = contains(StringField);
}

export class ApprovePurchaseOrderResult extends CardDef {
  @field message = contains(StringField);
}

export default class ApprovePurchaseOrderCommand extends Command<
  typeof ApprovePurchaseOrderInput,
  typeof ApprovePurchaseOrderResult
> {
  static actionVerb = 'Decide';
  static displayName = 'Approve Purchase Order';

  async getInputType() {
    return ApprovePurchaseOrderInput;
  }

  protected async run(
    input: ApprovePurchaseOrderInput,
  ): Promise<ApprovePurchaseOrderResult> {
    let { purchaseOrder: po, decision, comment } = input;
    if (!po) {
      throw new Error('A purchase order is required');
    }
    if (decision !== 'approved' && decision !== 'rejected') {
      throw new Error('decision must be "approved" or "rejected"');
    }

    if (po.id) {
      po = (await new GetCardCommand(this.commandContext).execute({
        cardId: po.id,
      })) as PurchaseOrder;
    }
    if (po.status !== 'pending-approval') {
      throw new Error(
        `Only a pending-approval PO can be decided (this one is "${po.status ?? 'draft'}")`,
      );
    }
    let chain = po.approvalChain;
    if (!chain || !(chain.steps ?? []).length) {
      throw new Error('This PO has no approval chain to decide');
    }
    // A chain already decided while the PO is still pending means an earlier
    // run stopped between the step write and the PO status write; a retry
    // finishes that instead of deciding the step again.
    let resuming = chain.status === 'approved' || chain.status === 'rejected';
    if (
      !resuming &&
      chain.status !== 'in-progress' &&
      chain.status !== 'not-started'
    ) {
      throw new Error(`This approval chain is already ${chain.status}`);
    }

    let route = poApprovalRouteFor(po.totalAmount ?? 0);
    if (po.approvalRoute !== route) {
      throw new Error(
        `This PO's total needs the ${route} route, but it stores "${po.approvalRoute ?? 'none'}" — reissue it before deciding`,
      );
    }
    let roles = PO_ROUTE_STEP_ROLES[route];
    if ((chain.steps ?? []).length !== roles.length) {
      throw new Error(
        `The ${route} route has ${roles.length} step(s), but this chain has ${(chain.steps ?? []).length}`,
      );
    }
    let stepIndex = chain.currentStepIndex ?? 0;
    let roleLabel = roles[stepIndex] ?? `Step ${stepIndex + 1}`;

    // The step mutation itself is the shared block's job.
    if (!resuming) {
      await new ApproveChainStepCommand(this.commandContext).execute({
        target: po,
        stepIndex,
        decision,
        comment,
      } as any);
    }

    // The chain's state after the decision, worked out rather than re-read:
    // the realm writes the step, and the PO held here only catches up when
    // its index event reloads it, which can come after this point.
    let lastStep = stepIndex === (chain.steps ?? []).length - 1;
    let chainStatus = resuming
      ? chain.status
      : decision === 'rejected'
        ? 'rejected'
        : lastStep
          ? 'approved'
          : 'in-progress';

    if (chainStatus === 'rejected') {
      await setStatus(po, 'rejected');
      return new ApprovePurchaseOrderResult({
        message: `${po.poNumber ?? 'PO'} rejected at the ${roleLabel} step — nothing committed to budget.`,
      });
    }

    if (chainStatus === 'approved') {
      await setStatus(po, 'approved');

      let total = po.totalAmount ?? 0;
      // shortcut: committed is read then written, so two concurrent writers
      // can lose an update (no atomic increment or compare-and-set command);
      // re-read just before the write to keep the window small, and move to a
      // server-side increment when one exists.
      let budget = po.budget
        ? ((await new GetCardCommand(this.commandContext).execute({
            cardId: (po.budget as ProcurementBudget).id!,
          })) as ProcurementBudget)
        : undefined;
      if (budget?.id) {
        await new PatchCardInstanceCommand(this.commandContext, {
          cardType: ProcurementBudget,
        }).execute({
          cardId: budget.id,
          patch: {
            attributes: {
              committed: (budget.committed ?? 0) + total,
            },
          },
        });
        return new ApprovePurchaseOrderResult({
          message: `${po.poNumber ?? 'PO'} fully approved — $${total.toLocaleString('en-US')} committed against ${budget.title ?? 'budget'}.`,
        });
      }
      return new ApprovePurchaseOrderResult({
        message: `${po.poNumber ?? 'PO'} fully approved (no budget linked — nothing committed).`,
      });
    }

    return new ApprovePurchaseOrderResult({
      message: `${roleLabel} step approved — awaiting the next approver.`,
    });
  }
}
