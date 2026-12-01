import { FieldDef, contains, field } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import FlagIcon from '@cardstack/boxel-icons/flag';

// One policy flag a claim carried when it was submitted: P1 over a category cap,
// P3 receipt date, P4 possible duplicate (rules in claim-logic.ts). Written by
// SubmitClaimCommand only, so the approvers see what the policy found at that
// moment; a field, like the lines, so it changes only with the claim.
export class ClaimFlagField extends FieldDef {
  static displayName = 'Claim Flag';
  static icon = FlagIcon;

  /** P1 | P3 | P4. */
  @field rule = contains(StringField);
  /** The 1-based receipt line it is about. */
  @field lineNo = contains(NumberField);
  @field message = contains(StringField);
}
