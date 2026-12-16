// Pure rules for Expense Claims: status, totals and money text.
// No card imports here, so every rule can be tested on its own and read by any format.

export type ClaimStatus =
  | 'draft'
  | 'in-progress'
  | 'approved'
  | 'rejected'
  | 'in-books'
  | 'posted'
  | 'paid'
  | 'voided';

export const CLAIM_STATUS_LABELS: Record<ClaimStatus, string> = {
  draft: 'Draft',
  'in-progress': 'Awaiting approval',
  approved: 'Approved',
  rejected: 'Rejected',
  'in-books': 'Draft bill in the books',
  posted: 'Posted to the books',
  paid: 'Paid',
  voided: 'Bill voided',
};

// Pret UI Chip tones.
export const CLAIM_STATUS_TONES: Record<ClaimStatus, string> = {
  draft: 'neutral',
  'in-progress': 'info',
  approved: 'success',
  rejected: 'danger',
  'in-books': 'attention',
  posted: 'primary',
  paid: 'success',
  voided: 'warning',
};

// Hues for the HR kit's DotLabel (same palette as PTO requests and offers).
export const CLAIM_STATUS_HUES: Record<
  ClaimStatus,
  'slate' | 'blue' | 'green' | 'red' | 'amber'
> = {
  draft: 'slate',
  'in-progress': 'blue',
  approved: 'green',
  rejected: 'red',
  'in-books': 'amber',
  posted: 'blue',
  paid: 'green',
  voided: 'amber',
};

export interface ClaimStatusInput {
  /** Steps on the approval chain; none means the claim was never submitted. */
  chainStepCount: number;
  /** ApprovalChainField.status: not-started | in-progress | approved | rejected. */
  chainStatus?: string | null;
  /** The linked Bill, once the claim went to the books. */
  bill?: {
    status?: string | null;
    openMinor?: number | null;
    voidDate?: unknown;
  } | null;
}

/**
 * Where a claim stands. An empty chain is a draft (not yet submitted), which is a
 * different fact from the chain's own 'not-started' (same rule as PtoRequest).
 * After approval the linked Bill decides: draft bill, posted, paid, or voided.
 */
export function claimStatus(input: ClaimStatusInput): ClaimStatus {
  if (!input.chainStepCount) return 'draft';
  if (input.chainStatus === 'rejected') return 'rejected';
  if (input.chainStatus !== 'approved') return 'in-progress';
  let bill = input.bill;
  if (!bill) return 'approved';
  if (bill.voidDate) return 'voided';
  if (!bill.status || bill.status === 'draft') return 'in-books';
  if (typeof bill.openMinor === 'number' && bill.openMinor <= 0) return 'paid';
  return 'posted';
}

export interface SubmitLine {
  merchant?: string | null;
  amountMinor?: number | null;
  hasCategory?: boolean;
  hasReceipt?: boolean;
}

/**
 * Why a claim can't be submitted yet, in words for the employee; empty = it can.
 * Policy rule P2: a line at or above the receipt threshold needs a receipt.
 */
export function submitProblems(input: {
  lines: (SubmitLine | null | undefined)[] | null | undefined;
  /** Cents; empty = every line needs a receipt. */
  receiptRequiredFromMinor?: number | null;
  /** ApprovalChainField status, when the chain has steps. */
  chainStatus?: string | null;
  chainStepCount: number;
  currency?: string | null;
}): string[] {
  let problems: string[] = [];
  if (input.chainStepCount && input.chainStatus !== 'rejected') {
    problems.push('This claim was already submitted.');
    return problems;
  }
  let lines = (input.lines ?? []).filter(Boolean) as SubmitLine[];
  if (!lines.length) {
    problems.push('Add at least one receipt line.');
  }
  let from = input.receiptRequiredFromMinor;
  lines.forEach((l, i) => {
    let name = `Line ${i + 1}${l.merchant ? ` (${l.merchant})` : ''}`;
    if (!l.amountMinor || l.amountMinor <= 0) {
      problems.push(`${name} needs an amount.`);
    }
    if (!l.hasCategory) {
      problems.push(`${name} needs a category.`);
    }
    let needsReceipt = typeof from !== 'number' || (l.amountMinor ?? 0) >= from;
    if (needsReceipt && !l.hasReceipt) {
      problems.push(
        typeof from === 'number'
          ? `${name} needs a receipt photo (receipts are required from ${moneyText(from, input.currency)}).`
          : `${name} needs a receipt photo.`,
      );
    }
  });
  return problems;
}

export interface FiredRule {
  name: string;
  because: string;
  roles: string[];
}

export interface ChainPlanStep {
  approverId: string;
  /** Why this approver is on the chain (the rule and its reason); empty for the manager. */
  reason: string | null;
}

/**
 * The approval chain a submitted claim gets: the employee's manager first, then one
 * step for each role the fired ApprovalRules require, filled from the policy's role
 * approvers. A person is never asked twice, and never to approve their own claim.
 */
export function planApprovalChain(input: {
  employeeId?: string | null;
  employeeName?: string | null;
  managerId?: string | null;
  firedRules: FiredRule[];
  roleApprovers: { role?: string | null; approverId?: string | null }[];
}): { steps: ChainPlanStep[]; problems: string[] } {
  let steps: ChainPlanStep[] = [];
  let problems: string[] = [];
  let who = input.employeeName?.trim() || 'This employee';
  if (!input.managerId) {
    problems.push(`${who} has no manager in HR. Set one before submitting.`);
  } else if (input.managerId === input.employeeId) {
    problems.push(`${who} is set as their own manager in HR.`);
  } else {
    steps.push({ approverId: input.managerId, reason: null });
  }
  for (let rule of input.firedRules) {
    for (let role of rule.roles) {
      let match = input.roleApprovers.find(
        (r) => r.role?.trim().toLowerCase() === role.trim().toLowerCase(),
      );
      if (!match?.approverId) {
        problems.push(
          `The policy has no approver for the ${role} role, which "${rule.name}" requires.`,
        );
        continue;
      }
      if (match.approverId === input.employeeId) {
        problems.push(
          `${who} is the ${role} approver and can't approve their own claim. Set another ${role} approver in the policy.`,
        );
        continue;
      }
      if (steps.some((s) => s.approverId === match!.approverId)) continue;
      steps.push({
        approverId: match.approverId,
        reason: `${rule.name}: ${rule.because}`,
      });
    }
  }
  return { steps, problems };
}

// ── Policy flags (H3a) ───────────────────────────────────────────────────────
// Warnings for the approvers, not blocks: P1 over a category cap, P3 an old (or
// future-dated) receipt, P4 the same receipt twice. Worked out when the claim is
// submitted and kept on it, so they show what the policy found at that moment.

export type FlagRule = 'P1' | 'P3' | 'P4';

export interface PolicyFlag {
  rule: FlagRule;
  /** 1-based line on the claim. */
  lineNo: number;
  message: string;
}

/** Short labels for a flagged receipt line. */
export const FLAG_LABELS: Record<string, string> = {
  P1: 'Over cap',
  P3: 'Receipt date',
  P4: 'Possible duplicate',
};

export interface FlagLine {
  merchant?: string | null;
  /** A Date or yyyy-mm-dd. */
  date?: unknown;
  amountMinor?: number | null;
  categoryLabel?: string | null;
  /** The category's cap per receipt in cents; empty or 0 = no cap. */
  capMinor?: number | null;
}

export interface OtherClaim {
  claimNo?: string | null;
  /** Where it stands, in words (e.g. "awaiting approval"). */
  status?: string | null;
  lines: (Omit<FlagLine, 'categoryLabel' | 'capMinor'> | null | undefined)[];
}

/** Days from `from` to `to`, both yyyy-mm-dd (negative when `to` is earlier). */
function daysBetween(from: string, to: string): number {
  let [fy, fm, fd] = from.split('-').map(Number);
  let [ty, tm, td] = to.split('-').map(Number);
  return Math.round(
    (Date.UTC(ty, tm - 1, td) - Date.UTC(fy, fm - 1, fd)) / 86400000,
  );
}

/** One receipt's identity for P4: merchant (case and spacing ignored), day, amount. '' if any is missing. */
export function receiptKey(
  line: Omit<FlagLine, 'categoryLabel' | 'capMinor'> | null | undefined,
): string {
  let merchant = (line?.merchant ?? '')
    .trim()
    .toLowerCase()
    .replace(/\s+/g, ' ');
  let day = isoDayOf(line?.date);
  let amount = line?.amountMinor ?? 0;
  return merchant && day && amount > 0 ? `${merchant}|${day}|${amount}` : '';
}

/**
 * The policy flags a claim carries when it is submitted on `submittedOn` (yyyy-mm-dd).
 * `otherClaims` = the same employee's other submitted claims (P4 across claims).
 */
export function policyFlags(input: {
  lines: FlagLine[];
  submitWithinDays?: number | null;
  submittedOn: string;
  otherClaims: OtherClaim[];
  currency?: string | null;
}): PolicyFlag[] {
  let flags: PolicyFlag[] = [];
  let money = (minor: number | null | undefined) =>
    moneyText(minor, input.currency);
  let within = input.submitWithinDays;
  let seen = new Map<string, number>();
  input.lines.forEach((line, i) => {
    let lineNo = i + 1;
    let name = `Line ${lineNo}${line.merchant ? ` (${line.merchant})` : ''}`;
    let cap = line.capMinor;
    if (typeof cap === 'number' && cap > 0 && (line.amountMinor ?? 0) > cap) {
      flags.push({
        rule: 'P1',
        lineNo,
        message: `${name} is ${money(line.amountMinor)}, over the ${line.categoryLabel || 'category'} cap of ${money(cap)} per receipt.`,
      });
    }
    let day = isoDayOf(line.date);
    let age =
      day && input.submittedOn ? daysBetween(day, input.submittedOn) : 0;
    if (day && age < 0) {
      flags.push({
        rule: 'P3',
        lineNo,
        message: `${name} is dated ${dayText(day)}, after the claim was submitted.`,
      });
    } else if (
      day &&
      typeof within === 'number' &&
      within > 0 &&
      age > within
    ) {
      flags.push({
        rule: 'P3',
        lineNo,
        message: `${name} is ${age} days old; the policy takes receipts up to ${within} days old.`,
      });
    }
    let key = receiptKey(line);
    if (!key) return;
    let first = seen.get(key);
    if (first) {
      flags.push({
        rule: 'P4',
        lineNo,
        message: `${name} looks like the same receipt as line ${first}.`,
      });
    } else {
      seen.set(key, lineNo);
    }
    for (let other of input.otherClaims) {
      if (other.lines.some((l) => receiptKey(l) === key)) {
        let where = other.claimNo?.trim() || 'another claim';
        flags.push({
          rule: 'P4',
          lineNo,
          message: `${name} matches a receipt on ${where}${other.status ? ` (${other.status})` : ''}.`,
        });
      }
    }
  });
  return flags;
}

/** "1 policy flag" / "3 policy flags"; '' for none. */
export function flagCountText(count: number | null | undefined): string {
  let n = count ?? 0;
  return n > 0 ? `${n} policy flag${n === 1 ? '' : 's'}` : '';
}

// ── The desk (app home) ──────────────────────────────────────────────────────

export type DeskBucket = 'waiting' | 'ready' | 'books' | 'drafts';

/** The desk's sets, and the indexed `status` values each one lists. */
export const DESK_BUCKETS: Record<
  DeskBucket,
  { label: string; empty: string; statuses: ClaimStatus[] }
> = {
  waiting: {
    label: 'Waiting on approvers',
    empty: 'No claims are waiting on an approver.',
    statuses: ['in-progress'],
  },
  ready: {
    label: 'Ready for the books',
    empty: 'No approved claims are waiting to go to the books.',
    statuses: ['approved'],
  },
  books: {
    label: 'In the books',
    empty: 'No claims have gone to the books yet.',
    statuses: ['in-books', 'posted', 'paid', 'voided'],
  },
  drafts: {
    label: 'Drafts and returned',
    empty: 'No drafts, and nothing was sent back.',
    statuses: ['draft', 'rejected'],
  },
};

/**
 * Which set a claim is in, from facts a listed claim always has: its chain (contained)
 * and whether it links a Bill (the link itself, which needs no loading). Matches the
 * indexed `status` each set lists.
 */
export function deskBucket(input: {
  chainStepCount: number;
  chainStatus?: string | null;
  hasBill: boolean;
}): DeskBucket {
  if (!input.chainStepCount || input.chainStatus === 'rejected') {
    return 'drafts';
  }
  if (input.chainStatus !== 'approved') return 'waiting';
  return input.hasBill ? 'books' : 'ready';
}

/** The next claim number in the desk's pattern <prefix>-<year>-<0001>, after the highest one in use. */
export function nextClaimNo(
  existing: (string | null | undefined)[],
  prefix: string | null | undefined,
  year: number,
): string {
  let p = (prefix ?? '').trim() || 'EC';
  let pattern = new RegExp(
    `^${p.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}-${year}-(\\d+)$`,
  );
  let highest = existing.reduce((max, no) => {
    let m = pattern.exec((no ?? '').trim());
    return m ? Math.max(max, Number(m[1])) : max;
  }, 0);
  return `${p}-${year}-${String(highest + 1).padStart(4, '0')}`;
}

/** Claims submitted in the month of `today` (yyyy-mm-dd), drafts and returned claims left out. */
export function monthTotal(
  claims: {
    submittedDate?: unknown;
    totalMinor?: number | null;
    bucket: DeskBucket;
  }[],
  today: string,
): { count: number; totalMinor: number } {
  let month = today.slice(0, 7);
  let inMonth = claims.filter(
    (c) =>
      c.bucket !== 'drafts' && isoDayOf(c.submittedDate).slice(0, 7) === month,
  );
  return {
    count: inMonth.length,
    totalMinor: inMonth.reduce((sum, c) => sum + (c.totalMinor ?? 0), 0),
  };
}

// ── To the books (H4) ────────────────────────────────────────────────────────

/** A Date or a yyyy-mm-dd string as the yyyy-mm-dd the books store (local getters, like the books' isoDay). */
export function isoDayOf(value: unknown): string {
  if (value instanceof Date && !Number.isNaN(value.getTime())) {
    let m = String(value.getMonth() + 1).padStart(2, '0');
    let d = String(value.getDate()).padStart(2, '0');
    return `${value.getFullYear()}-${m}-${d}`;
  }
  return typeof value === 'string' && /^\d{4}-\d{2}-\d{2}/.test(value)
    ? value.slice(0, 10)
    : '';
}

/** The books' vendor id for an employee: emp-<end of the Employee card id>, like the catalog's emp-jordan. */
export function vendorIdFor(employeeId: string | null | undefined): string {
  let tail = (employeeId ?? '').split('/').filter(Boolean).pop() ?? '';
  return tail ? `emp-${tail.toLowerCase()}` : '';
}

/** The day a claim was fully approved: the latest decision on its chain ('' if none is dated). */
export function approvedOn(
  steps: ({ decidedAt?: unknown } | null | undefined)[] | null | undefined,
): string {
  let days = (steps ?? [])
    .map((s) => isoDayOf(s?.decidedAt))
    .filter(Boolean)
    .sort();
  return days[days.length - 1] ?? '';
}

export interface BooksLine {
  merchant?: string | null;
  date?: unknown;
  categoryLabel?: string | null;
  /** The category's expense account code. */
  account?: string | null;
  amountMinor?: number | null;
}

/** Bill lines in the shape the books' BillLine takes (same keys as the catalog bridge's billLinesFrom). */
export function billLinesFor(lines: BooksLine[]) {
  return lines.map((l) => ({
    account: l.account || null,
    sku: null,
    qty: null,
    unitCostMinor: null,
    amountMinor: l.amountMinor ?? 0,
    lot: null,
    debitAccount: l.account || null,
    description: [
      l.merchant?.trim() || 'Receipt',
      l.categoryLabel?.trim(),
      isoDayOf(l.date),
    ]
      .filter(Boolean)
      .join(' · '),
    cls: null,
    loc: null,
  }));
}

export interface BillPlanInput {
  claimNo?: string | null;
  chainStepCount: number;
  chainStatus?: string | null;
  employeeId?: string | null;
  lines: BooksLine[];
  /** Home currency of the claim's realm and of the books' realm (realm.json → config). */
  claimCurrency: string;
  booksCurrency: string;
  /** The books' chart; undefined = any code posts. */
  chart?: string[] | null;
  /** yyyy-mm-dd; nothing dated on or before it posts. '' = none. */
  closedThrough?: string | null;
  /** yyyy-mm-dd the claim was fully approved ('' if unknown). */
  approvedOn: string;
  today: string;
}

/**
 * The draft bill an approved claim becomes, or why it can't go to the books yet (all
 * reasons at once, in words for the accountant). The bill is dated the day the claim
 * was approved; if that day is in a closed period it is dated today instead, and
 * `movedFrom` says so. Checks what Bill.post would refuse later (P5), so the person
 * sending finds out now, not the accountant posting.
 */
export function planBill(input: BillPlanInput) {
  let problems: string[] = [];
  if (!input.chainStepCount) {
    problems.push('Submit the claim and get it approved first.');
  } else if (input.chainStatus === 'rejected') {
    problems.push('This claim was rejected, so it does not go to the books.');
  } else if (input.chainStatus !== 'approved') {
    problems.push(
      'Only an approved claim goes to the books. This one is still awaiting approval.',
    );
  }
  let billNo = input.claimNo?.trim() ?? '';
  if (!billNo) {
    problems.push(
      'Give the claim a number first. It becomes the bill number in the books.',
    );
  }
  let vendorId = vendorIdFor(input.employeeId);
  if (!vendorId) {
    problems.push('Choose the employee this claim is for.');
  }
  if (input.claimCurrency !== input.booksCurrency) {
    problems.push(
      `The claim is in ${input.claimCurrency} and the books are kept in ${input.booksCurrency}.`,
    );
  }
  if (!input.lines.length) {
    problems.push('The claim has no receipt lines.');
  }
  let notInChart = new Set<string>();
  input.lines.forEach((l, i) => {
    let name = `Line ${i + 1}${l.merchant ? ` (${l.merchant})` : ''}`;
    if (!l.amountMinor || l.amountMinor <= 0) {
      problems.push(`${name} has no amount.`);
    }
    if (!l.account) {
      problems.push(`${name}: its category has no ledger account.`);
    } else if (input.chart && !input.chart.includes(l.account)) {
      notInChart.add(l.account);
    }
  });
  if (notInChart.size) {
    let codes = [...notInChart].join(', ');
    problems.push(
      `Account ${codes} is not in the books' chart of accounts. Add it to the chart, or point the category at an account that is.`,
    );
  }
  let date = input.approvedOn || input.today;
  let movedFrom: string | undefined;
  let closed = input.closedThrough || '';
  if (closed && date <= closed) {
    if (input.today > closed) {
      movedFrom = date;
      date = input.today;
    } else {
      problems.push(
        `The books are closed through ${closed}, so no bill can be dated yet.`,
      );
    }
  }
  let lines = billLinesFor(input.lines);
  return {
    problems,
    billNo,
    vendorId,
    date,
    movedFrom,
    lines,
    totalMinor: totalMinor(lines),
  };
}

/**
 * Why a bill already in the books under the claim's number is not this claim's bill
 * (another employee, or another total), or null when it is. The books accept a
 * duplicate billNo (C6), so the claim checks before entering one.
 */
export function billNoClash(
  found: { vendorId?: string | null; totalMinor?: number | null },
  plan: { billNo: string; vendorId: string; totalMinor: number },
  currency?: string | null,
): string | null {
  if (found.vendorId && found.vendorId !== plan.vendorId) {
    return `Bill ${plan.billNo} is already in the books for ${found.vendorId}. Give this claim another number.`;
  }
  if (
    typeof found.totalMinor === 'number' &&
    found.totalMinor !== plan.totalMinor
  ) {
    return `Bill ${plan.billNo} is already in the books for ${moneyText(found.totalMinor, currency)}, and this claim totals ${moneyText(plan.totalMinor, currency)}. Check the bill in the books before sending again.`;
  }
  return null;
}

/** Sum of line amounts in cents (each line converts with the books' own toMinor). Lines without an amount count as zero. */
export function totalMinor(
  lines:
    | ({ amountMinor?: number | null } | null | undefined)[]
    | null
    | undefined,
): number {
  return (lines ?? []).reduce((sum, l) => sum + (l?.amountMinor ?? 0), 0);
}

/**
 * A DateField value (a Date at local midnight) or a yyyy-mm-dd string, as "17 Nov 2026".
 * Read with local getters, like the books' isoDay, so the day never shifts by time zone.
 */
export function dayText(value: unknown): string {
  let d: Date | undefined;
  if (value instanceof Date && !Number.isNaN(value.getTime())) {
    d = value;
  } else if (typeof value === 'string') {
    let m = /^(\d{4})-(\d{2})-(\d{2})/.exec(value);
    if (m) d = new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]));
  }
  if (!d) return '—';
  return new Intl.DateTimeFormat('en-MY', {
    day: 'numeric',
    month: 'short',
    year: 'numeric',
  }).format(d);
}

/** Cents as money text in the books' currency, e.g. RM 134.50. */
export function moneyText(
  minor: number | null | undefined,
  currency?: string | null,
): string {
  if (typeof minor !== 'number' || !Number.isFinite(minor)) return '—';
  let code = currency && /^[A-Z]{3}$/.test(currency) ? currency : 'USD';
  try {
    return new Intl.NumberFormat('en-MY', {
      style: 'currency',
      currency: code,
      currencyDisplay: 'narrowSymbol',
    }).format(minor / 100);
  } catch {
    return `${code} ${(minor / 100).toFixed(2)}`;
  }
}
