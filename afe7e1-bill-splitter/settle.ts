// The arithmetic behind Bill Splitter, kept free of imports so it can be read
// and tested on its own. Every amount in here is a whole number of the
// currency's smallest unit: cents for USD, yen for JPY, fils for KWD.

export interface ExpenseInput {
  amount: number; // in the currency's main unit, e.g. 12.5
  paidBy: string;
  splitAmong: string[]; // empty means everyone in the group
}

export interface Balance {
  name: string;
  paid: number;
  share: number;
  net: number; // positive: is owed money. negative: owes money.
}

export interface Transfer {
  from: string;
  to: string;
  amount: number;
}

// How many decimals the currency has, as Intl reports them: 2 for USD, 0 for
// JPY, 3 for KWD. An unknown code counts as 2.
export function digitsFor(currency?: string | null): number {
  try {
    return (
      new Intl.NumberFormat('en-US', {
        style: 'currency',
        currency: (currency ?? '').trim().toUpperCase() || 'USD',
      }).resolvedOptions().maximumFractionDigits ?? 2
    );
  } catch {
    return 2;
  }
}

export function toMinor(
  amount: number | null | undefined,
  digits = 2,
): number {
  return Math.round((Number(amount) || 0) * 10 ** digits);
}

function clean(names: (string | null | undefined)[]): string[] {
  return [...new Set(names.map((n) => (n ?? '').trim()).filter(Boolean))];
}

// Everyone named in the group, plus anyone an expense names who was left off
// the list, so a missing or misspelt name shows up instead of losing money.
// A negative amount is a refund. An expense with no payer cannot be counted
// and is left out; the card tells the user which ones.
export function computeBalances(
  people: (string | null | undefined)[],
  expenses: ExpenseInput[],
  digits = 2, // from digitsFor(currency)
): Balance[] {
  let valid = expenses
    .map((e) => ({
      cents: toMinor(e.amount, digits),
      paidBy: (e.paidBy ?? '').trim(),
      splitAmong: clean(e.splitAmong ?? []),
    }))
    .filter((e) => e.cents !== 0 && e.paidBy);

  let group = clean([
    ...people,
    ...valid.flatMap((e) => [e.paidBy, ...e.splitAmong]),
  ]);
  let byName = new Map<string, Balance>(
    group.map((name) => [name, { name, paid: 0, share: 0, net: 0 }]),
  );

  for (let e of valid) {
    let sharers = e.splitAmong.length ? e.splitAmong : group;
    let base = Math.floor(e.cents / sharers.length);
    let leftover = e.cents - base * sharers.length;
    byName.get(e.paidBy)!.paid += e.cents;
    // The units that do not divide evenly go to the first sharers, one each,
    // so the shares always add up to the expense.
    sharers.forEach((name, i) => {
      byName.get(name)!.share += base + (i < leftover ? 1 : 0);
    });
  }

  for (let b of byName.values()) {
    b.net = b.paid - b.share;
  }
  return [...byName.values()];
}

// Who pays whom. The person who owes the most pays the person owed the most,
// and so on, which settles a group of n people in at most n - 1 payments.
// ponytail: greedy, not always the fewest payments; the exact answer is a
// subset-sum search, worth it only if groups get large.
export function settleUp(balances: Balance[]): Transfer[] {
  let debtors = balances
    .filter((b) => b.net < 0)
    .map((b) => ({ name: b.name, left: -b.net }))
    .sort((a, b) => b.left - a.left);
  let creditors = balances
    .filter((b) => b.net > 0)
    .map((b) => ({ name: b.name, left: b.net }))
    .sort((a, b) => b.left - a.left);

  let transfers: Transfer[] = [];
  let d = 0;
  let c = 0;
  while (d < debtors.length && c < creditors.length) {
    let amount = Math.min(debtors[d].left, creditors[c].left);
    transfers.push({ from: debtors[d].name, to: creditors[c].name, amount });
    debtors[d].left -= amount;
    creditors[c].left -= amount;
    if (debtors[d].left === 0) d++;
    if (creditors[c].left === 0) c++;
  }
  return transfers;
}

export function formatCents(cents: number, currency?: string | null): string {
  let digits = digitsFor(currency);
  let value = cents / 10 ** digits;
  try {
    return new Intl.NumberFormat(undefined, {
      style: 'currency',
      currency: (currency ?? '').trim().toUpperCase() || 'USD',
    }).format(value);
  } catch {
    // Not a currency code Intl knows: show the number and the code as typed.
    return `${value.toFixed(digits)} ${currency}`;
  }
}
