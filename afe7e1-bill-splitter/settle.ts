// The arithmetic behind Bill Splitter, kept free of imports so it can be read
// and tested on its own. Every amount in here is a whole number of cents.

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

function clean(names: (string | null | undefined)[]): string[] {
  return [...new Set(names.map((n) => (n ?? '').trim()).filter(Boolean))];
}

// Everyone named in the group, plus anyone an expense names who was left off
// the list, so a missing or misspelt name shows up instead of losing money.
export function computeBalances(
  people: (string | null | undefined)[],
  expenses: ExpenseInput[],
): Balance[] {
  let valid = expenses
    .map((e) => ({
      cents: Math.round((Number(e.amount) || 0) * 100),
      paidBy: (e.paidBy ?? '').trim(),
      splitAmong: clean(e.splitAmong ?? []),
    }))
    .filter((e) => e.cents > 0 && e.paidBy);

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
    // The cents that do not divide evenly go to the first sharers, one each,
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
  let value = cents / 100;
  try {
    return new Intl.NumberFormat(undefined, {
      style: 'currency',
      currency: (currency ?? '').trim().toUpperCase() || 'USD',
    }).format(value);
  } catch {
    // Not a currency code Intl knows: show the number and the code as typed.
    return `${value.toFixed(2)} ${currency}`;
  }
}
