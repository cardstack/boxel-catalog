// Pure rules for reading receipt photos with AI (ReadReceiptCommand, ScanReceiptCommand).
// No card imports, so the prompt, the parsing and what gets filled are tested on their own
// (scan-logic.test.gts). The reader only ever fills EMPTY fields and never invents a value.
import { dayText, isoDayOf, moneyText } from './claim-logic';

/** The line fields the receipt reader may fill, in the order they are reported. */
export const SCAN_FIELDS = ['merchant', 'date', 'amount', 'category'] as const;
export type ScanField = (typeof SCAN_FIELDS)[number];

/**
 * OpenRouter model used when the policy names none (ExpensePolicy.scanModel).
 * Chosen by measurement on the synthetic receipts (KB16); U2 re-checks it on real ones.
 */
export const DEFAULT_SCAN_MODEL = 'anthropic/claude-haiku-5.5';

/** A photo's long edge is scaled down to this before it is sent (pixels). */
export const SCAN_MAX_EDGE = 1600;

export interface ReceiptRead {
  isReceipt: boolean;
  merchant: string | null;
  /** yyyy-mm-dd, a real calendar day. */
  date: string | null;
  /** The amount paid, in the receipt's own currency. */
  total: number | null;
  /** ISO 4217, upper case. */
  currency: string | null;
  /** One of the offered category labels, exactly as offered. */
  category: string | null;
}

/** The instruction sent with the photo. `today` = yyyy-mm-dd. */
export function scanPrompt(input: {
  categories: string[];
  today: string;
}): string {
  let list = input.categories.length
    ? input.categories.map((c) => `  - ${c}`).join('\n')
    : '  (no categories: use null)';
  return `You read one photo of a purchase receipt for a staff expense claim.
Reply with ONE JSON object only, no prose and no markdown fences:
{"isReceipt":true,"merchant":"<name or null>","date":"<YYYY-MM-DD or null>","total":<number or null>,"currency":"<ISO 4217 code or null>","category":"<label or null>"}
Rules:
- isReceipt: false when the picture is not a receipt, bill or invoice for something paid; then every other field is null.
- merchant: the business that was paid, as printed on the receipt (not its address, the cashier or the card network).
- date: the day of the purchase. Read it the way the receipt's country writes dates: most countries, Malaysia included, write day/month/year (05/11/2026 is 5 November 2026); the United States writes month/day/year. Use the address, currency and tax labels to decide. A purchase is never after today, ${input.today}.
- total: the final amount paid, after tax, service charge, discounts and rounding. Not the subtotal, not the cash handed over, not the change.
- currency: the currency of the total, from its symbol or code (RM is MYR); null if the receipt shows none.
- category: the one label from this list that fits the purchase best, copied exactly, or null if none fits:
${list}
- Use null for anything you cannot read clearly. Never guess or invent a value.`;
}

/** The text of a chat-completion message (a string, or text parts). */
export function replyText(content: unknown): string {
  if (typeof content === 'string') return content;
  if (Array.isArray(content)) {
    return content
      .filter((p) => p && p.type === 'text' && typeof p.text === 'string')
      .map((p) => p.text)
      .join('\n');
  }
  return '';
}

function cleanText(value: unknown): string | null {
  if (typeof value !== 'string') return null;
  let text = value.replace(/\s+/g, ' ').trim();
  return text && text.toLowerCase() !== 'null' ? text.slice(0, 120) : null;
}

function calendarDay(value: unknown): string | null {
  let m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(value ?? '').trim());
  if (!m) return null;
  let [y, mo, d] = [Number(m[1]), Number(m[2]), Number(m[3])];
  let date = new Date(Date.UTC(y, mo - 1, d));
  return date.getUTCMonth() === mo - 1 && date.getUTCDate() === d ? m[0] : null;
}

function positiveAmount(value: unknown): number | null {
  let n: number;
  if (typeof value === 'number') {
    n = value;
  } else if (typeof value === 'string') {
    // "181.20", "RM 181.20", "USD 49", "1,234.50"; words ("about 40") are unread, not guessed.
    let text = value
      .trim()
      .replace(/^(?:[A-Z]{3}|RM|[$€£¥])\s*/, '')
      .replace(/,/g, '');
    if (!/^\d+(\.\d+)?$/.test(text)) return null;
    n = Number(text);
  } else {
    return null;
  }
  return Number.isFinite(n) && n > 0 ? Math.round(n * 100) / 100 : null;
}

function currencyCode(value: unknown): string | null {
  let code = String(value ?? '')
    .trim()
    .toUpperCase();
  if (code === 'RM') return 'MYR';
  return /^[A-Z]{3}$/.test(code) ? code : null;
}

function offeredLabel(value: unknown, categories: string[]): string | null {
  let wanted = String(value ?? '')
    .trim()
    .toLowerCase();
  if (!wanted) return null;
  return categories.find((c) => c.trim().toLowerCase() === wanted) ?? null;
}

/** The reader's reply as a ReceiptRead. Anything unreadable becomes null; a reply with no JSON is an error. */
export function parseReceiptRead(
  output: string,
  categories: string[],
): ReceiptRead {
  let text = String(output ?? '').trim();
  let start = text.indexOf('{');
  let end = text.lastIndexOf('}');
  let raw: any;
  if (start >= 0 && end > start) {
    try {
      raw = JSON.parse(text.slice(start, end + 1));
    } catch {
      raw = undefined;
    }
  }
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
    throw new Error(
      `The receipt reader did not answer in the expected form: ${
        text.slice(0, 160) || '(empty reply)'
      }`,
    );
  }
  if (raw.isReceipt === false) {
    return {
      isReceipt: false,
      merchant: null,
      date: null,
      total: null,
      currency: null,
      category: null,
    };
  }
  return {
    isReceipt: true,
    merchant: cleanText(raw.merchant),
    date: calendarDay(raw.date),
    total: positiveAmount(raw.total),
    currency: currencyCode(raw.currency),
    category: offeredLabel(raw.category, categories),
  };
}

/** A failed reader call in words for the employee. */
export function readerError(status: number, body: string): string {
  let detail = body;
  try {
    let parsed = JSON.parse(body);
    detail = parsed?.error?.message || parsed?.error || body;
  } catch {
    // not JSON: keep the raw text
  }
  let text = String(detail ?? '').slice(0, 200);
  if (status === 402 || /credit/i.test(text)) {
    return 'Out of AI credits, so the receipt could not be read. Credits are in Profile → Subscription.';
  }
  return `The receipt reader failed (${status})${text ? `: ${text}` : ''}.`;
}

/** A line as it stands before reading. */
export interface ScanLineNow {
  merchant?: string | null;
  /** A Date or yyyy-mm-dd. */
  date?: unknown;
  amount?: number | null;
  /** The linked category's label (labelEn); '' or null = none linked. */
  category?: string | null;
}

export interface ScanFill {
  merchant?: string;
  /** yyyy-mm-dd */
  date?: string;
  amount?: number;
  /** A category label as offered. */
  category?: string;
}

export interface ScanPlan {
  fill: ScanFill;
  /** Fields filled now, in SCAN_FIELDS order. */
  filled: ScanField[];
  /** The line's new aiFilled: earlier marks for other fields, then `field=value` for each filled now. */
  aiFilled: string[];
  /** What the person should know, in words: what was left alone, and where the receipt disagrees. */
  notes: string[];
}

function blank(value: unknown): boolean {
  return value == null || (typeof value === 'string' && !value.trim());
}

function hasAmount(value: unknown): value is number {
  return typeof value === 'number' && Number.isFinite(value) && value > 0;
}

/** The mark text of a field's current value: what `aiFilled` stores and compares against. */
function markOf(field: ScanField, now: ScanLineNow): string {
  switch (field) {
    case 'merchant':
      return (now.merchant ?? '').trim();
    case 'date':
      return isoDayOf(now.date);
    case 'amount':
      return hasAmount(now.amount) ? String(now.amount) : '';
    case 'category':
      return (now.category ?? '').trim();
  }
}

function fieldOf(mark: string): string {
  let i = mark.indexOf('=');
  return i > 0 ? mark.slice(0, i) : '';
}

/** A date read further back than this is treated as a misread, not filled (the person checks it). */
export const MAX_RECEIPT_AGE_DAYS = 366;

/** Days from `day` back to `today`, both yyyy-mm-dd. */
function daysBefore(day: string, today: string): number {
  let utc = (d: string) => {
    let [y, m, dd] = d.split('-').map(Number);
    return Date.UTC(y, m - 1, dd);
  };
  return Math.round((utc(today) - utc(day)) / 86400000);
}

function money(amount: number, currency: string | null): string {
  return moneyText(Math.round(amount * 100), currency);
}

/**
 * What to write on one line from a read: EMPTY fields only (a person's value is never
 * overwritten), nothing when the photo is not a receipt, no amount when the receipt is in
 * another currency than the books, no date after `today` or more than a year before it.
 */
export function planScanFill(input: {
  lineNo: number;
  now: ScanLineNow;
  aiFilled?: (string | null | undefined)[] | null;
  /** The photo that was read; recorded so the same photo is not offered for reading again. */
  receiptUrl?: string | null;
  read: ReceiptRead;
  booksCurrency: string;
  /** yyyy-mm-dd */
  today: string;
}): ScanPlan {
  let { now, read } = input;
  let tag = `Line ${input.lineNo}`;
  let fill: ScanFill = {};
  let notes: string[] = [];
  if (!read.isReceipt) {
    notes.push(
      `${tag}: the picture doesn't look like a receipt, so nothing was filled.`,
    );
  } else {
    let books = (input.booksCurrency || '').toUpperCase();
    let foreign = Boolean(read.currency && books && read.currency !== books);
    if (blank(now.merchant) && read.merchant) fill.merchant = read.merchant;

    let nowDay = isoDayOf(now.date);
    if (read.date && read.date > input.today) {
      notes.push(
        `${tag}: the date read from the receipt (${dayText(read.date)}) is after today, so the date was left for you.`,
      );
    } else if (
      read.date &&
      daysBefore(read.date, input.today) > MAX_RECEIPT_AGE_DAYS
    ) {
      // A year misread on faded print (2016 for 2026) is the usual cause, so it is not filled.
      notes.push(
        `${tag}: the date read from the receipt (${dayText(read.date)}) is more than a year ago, so the date was left for you to check.`,
      );
    } else if (read.date && !nowDay) {
      fill.date = read.date;
    } else if (read.date && nowDay !== read.date) {
      notes.push(
        `${tag}: the receipt is dated ${dayText(read.date)}; the line says ${dayText(nowDay)}.`,
      );
    }

    if (read.total != null && foreign) {
      notes.push(
        `${tag}: the receipt is in ${read.currency} and the books are in ${books}, so the amount was left for you to enter in ${books}.`,
      );
    } else if (read.total != null && !hasAmount(now.amount)) {
      fill.amount = read.total;
    } else if (
      read.total != null &&
      hasAmount(now.amount) &&
      Math.abs(now.amount - read.total) >= 0.005
    ) {
      let currency = read.currency ?? books;
      notes.push(
        `${tag}: the receipt total is ${money(read.total, currency)}; the line says ${money(now.amount, currency)}.`,
      );
    }

    if (blank(now.category) && read.category) fill.category = read.category;

    let unread = [
      blank(now.merchant) && !read.merchant ? 'merchant' : '',
      !nowDay && !read.date ? 'date' : '',
      !hasAmount(now.amount) && read.total == null ? 'total' : '',
    ].filter(Boolean);
    if (unread.length) {
      notes.push(
        `${tag}: couldn't read the ${wordList(unread)} on the receipt; please type ${unread.length > 1 ? 'them' : 'it'}.`,
      );
    }
  }

  let filled = SCAN_FIELDS.filter((f) => fill[f] !== undefined);
  let photo = photoMark(input.receiptUrl);
  let kept = (input.aiFilled ?? []).filter(
    (m): m is string =>
      typeof m === 'string' &&
      !filled.includes(fieldOf(m) as ScanField) &&
      !(photo && fieldOf(m) === 'receipt'),
  );
  let after: ScanLineNow = {
    merchant: fill.merchant ?? now.merchant,
    date: fill.date ?? now.date,
    amount: fill.amount ?? now.amount,
    category: fill.category ?? now.category,
  };
  return {
    fill,
    filled,
    aiFilled: [
      ...kept,
      ...filled.map((f) => `${f}=${markOf(f, after)}`),
      ...(photo ? [photo] : []),
    ],
    notes,
  };
}

/** `receipt=<url>`: the photo the reader has looked at (query and hash dropped). */
function photoMark(url: string | null | undefined): string {
  let clean = String(url ?? '')
    .trim()
    .split(/[?#]/)[0];
  return clean ? `receipt=${clean}` : '';
}

/** The fields that still hold what the reader wrote; a person's edit clears a field's mark. */
export function aiStillFilled(
  aiFilled: (string | null | undefined)[] | null | undefined,
  now: ScanLineNow,
): ScanField[] {
  let still = new Set<string>();
  for (let mark of aiFilled ?? []) {
    if (typeof mark !== 'string') continue;
    let field = fieldOf(mark) as ScanField;
    if (!SCAN_FIELDS.includes(field)) continue;
    let value = mark.slice(field.length + 1);
    if (value && markOf(field, now) === value) still.add(field);
  }
  return SCAN_FIELDS.filter((f) => still.has(f));
}

/** A line as ScanReceipt sees it when choosing what to read. */
export interface ScanCandidate {
  hasReceipt: boolean;
  /** The photo's URL; with aiFilled, tells whether this photo was read already. */
  receiptUrl?: string | null;
  aiFilled?: (string | null | undefined)[] | null;
  merchant?: string | null;
  date?: unknown;
  amount?: number | null;
  category?: string | null;
}

/**
 * True when a line has a receipt photo the reader hasn't read yet and at least one empty
 * field. A photo read once is not offered again (what it couldn't fill, a person types);
 * a new photo on the line is.
 */
export function needsScan(line: ScanCandidate | null | undefined): boolean {
  if (!line?.hasReceipt) return false;
  let photo = photoMark(line.receiptUrl);
  if (photo && (line.aiFilled ?? []).includes(photo)) return false;
  return (
    blank(line.merchant) ||
    !isoDayOf(line.date) ||
    !hasAmount(line.amount) ||
    blank(line.category)
  );
}

/** The 1-based lines to read: `lineNo` when given, else every line that needsScan. */
export function scanTargets(
  lines: ScanCandidate[],
  lineNo?: number | null,
): { targets: number[]; problem?: string } {
  if (typeof lineNo === 'number' && lineNo > 0) {
    let line = lines[lineNo - 1];
    if (!line) {
      return { targets: [], problem: `This claim has no line ${lineNo}.` };
    }
    return line.hasReceipt
      ? { targets: [lineNo] }
      : {
          targets: [],
          problem: `Line ${lineNo} has no receipt photo to read.`,
        };
  }
  let targets = lines
    .map((line, i) => (needsScan(line) ? i + 1 : 0))
    .filter(Boolean);
  if (targets.length) return { targets };
  return {
    targets,
    problem: lines.some((l) => l?.hasReceipt)
      ? 'Every receipt photo is read or filled in already. To read one again, choose its line.'
      : 'Add a receipt photo to a line first, then read it.',
  };
}

function wordList(words: string[]): string {
  return words.length < 2
    ? (words[0] ?? '')
    : `${words.slice(0, -1).join(', ')} and ${words[words.length - 1]}`;
}

export interface ScanOutcome {
  lineNo: number;
  filled: ScanField[];
  notes: string[];
  error?: string;
}

/**
 * The result in words: a one-line lead (how much was filled, and to check it), then one
 * note per thing left alone, disagreement or failure. Per-line detail is on the lines (AI marks).
 */
export function scanSummary(outcomes: ScanOutcome[]): {
  lead: string;
  notes: string[];
} {
  let read = outcomes.filter((o) => !o.error);
  let fields = read.reduce((n, o) => n + o.filled.length, 0);
  let receipts = `${read.length} receipt${read.length === 1 ? '' : 's'}`;
  let lead = !read.length
    ? 'No receipt could be read.'
    : fields
      ? `Read ${receipts} and filled ${fields} field${fields === 1 ? '' : 's'}, marked AI. Check them against the photos.`
      : `Read ${receipts}; nothing new to fill.`;
  let notes = read.flatMap((o) => o.notes);
  for (let o of outcomes.filter((x) => x.error)) {
    notes.push(`Line ${o.lineNo} couldn't be read: ${o.error}`);
  }
  return { lead, notes };
}

/** yyyy-mm-dd as that day at local midnight, the way DateField stores a day. */
export function localDate(day: string): Date | undefined {
  let m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(day);
  if (!m) return undefined;
  let date = new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]));
  return date.getDate() === Number(m[3]) ? date : undefined;
}
