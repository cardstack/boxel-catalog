import {
  CardDef,
  field,
  contains,
  linksTo,
  StringField,
} from 'https://cardstack.com/base/card-api';
import NumberField from 'https://cardstack.com/base/number';
import { Command } from '@cardstack/runtime-common';
import { operations } from '@cardstack/base/operations';

import { ApprovalDecisionField } from '../approval-step-field';

export class ApproveChainStepInput extends CardDef {
  // Position or Offer — whichever card owns the `approvalChain` field being
  // decided on. Typed as CardDef rather than a union so this command works
  // against either consumer without importing both (Offer already imports
  // Position, so importing Position here too risks a cycle through offer.gts).
  @field target = linksTo(() => CardDef, { searchable: true });
  @field stepIndex = contains(NumberField);
  @field decision = contains(ApprovalDecisionField);
  @field comment = contains(StringField);
}

// An approval opens the step after it, unless that step is missing, is not
// pending, or is already open (a chain whose steps were all stamped when it
// was created): openNextStep's asserts would refuse the whole batch.
export function opensNextStep(
  steps: ReadonlyArray<{ openedAt?: unknown }>,
  stepIndex: number,
  decision: string,
): boolean {
  return (
    decision === 'approved' &&
    stepIndex + 1 < steps.length &&
    !steps[stepIndex + 1]?.openedAt
  );
}

export class ApproveChainStepResult extends CardDef {
  @field message = contains(StringField);
}

export class ApproveChainStepCommand extends Command<
  typeof ApproveChainStepInput,
  typeof ApproveChainStepResult
> {
  static actionVerb = 'Decide';
  static displayName = 'Approve/Reject Chain Step';

  async getInputType() {
    return ApproveChainStepInput;
  }

  protected async run(
    input: ApproveChainStepInput,
  ): Promise<ApproveChainStepResult> {
    let { target, stepIndex, decision, comment } = input;
    if (!target) {
      throw new Error('target is required');
    }
    if (stepIndex == null) {
      throw new Error('stepIndex is required');
    }
    if (decision !== 'approved' && decision !== 'rejected') {
      throw new Error(
        `decision must be "approved" or "rejected" (got: ${decision ?? 'none'})`,
      );
    }
    let chain = (target as any).approvalChain;
    if (!chain) {
      throw new Error('target has no approvalChain to decide on');
    }
    let steps = chain.steps ?? [];
    let step = steps[stepIndex];
    if (!step) {
      throw new Error(`No approval step at index ${stepIndex}`);
    }
    // Out-of-order attempts are refused: a step can only be decided once it
    // is the chain's current pending step. This keeps the sequence honest —
    // approving step 2 while step 0 still sits pending would silently skip
    // the earlier approver's sign-off.
    if (chain.currentStepIndex !== stepIndex) {
      throw new Error(
        `Step ${stepIndex} is not the current step (current step is ${chain.currentStepIndex}); steps must be decided in order`,
      );
    }
    if (!target.id) {
      throw new Error('Save the record before deciding its approval chain');
    }
    // The realm makes the change through the card's `decideStep` operation,
    // so a realm whose policy admits only the current step's approver
    // refuses anyone else here (see decideStepOperation). The checks above
    // only give a quicker message; the realm checks again.
    //
    // An approval also opens the step after it, in the same batch so both
    // land or neither does. See opensNextStep for when there is one to open.
    await (operations(target as any) as any).atomic((b: any) => {
      b.decideStep({
        stepIndex,
        decision,
        ...(comment != null ? { comment } : {}),
      });
      if (opensNextStep(steps, stepIndex, decision)) {
        b.openNextStep({ stepIndex });
      }
    });

    return new ApproveChainStepResult({
      message: `Step ${stepIndex} ${decision}.`,
    });
  }
}
