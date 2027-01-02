// Reads the LLM's price suggestion for a custom design. The formula price is
// the floor and MAX_SUGGESTION_FACTOR times it the ceiling, whatever the
// model says; an answer outside is clamped and flagged, never taken silently.

export const MAX_SUGGESTION_FACTOR = 2;

export interface Suggestion {
  cents: number; // clamped into the allowed range
  askedCents: number; // what the model answered
  outOfRange: boolean;
  adjustments: { what: string; cents: number }[];
  reason: string;
  shopperReason: string; // one sentence the shopper reads when the price isn't the formula price
}

// How long the reason shown to the shopper may be: one or two short sentences.
export const SHOPPER_REASON_MAX = 160;

// null: the answer can't be used (not JSON, no whole cents, or adjustments
// that don't add up to the difference from the formula price).
export function readSuggestion(
  text: string,
  formulaCents: number,
): Suggestion | null {
  let parsed: any;
  try {
    parsed = JSON.parse(
      text.slice(text.indexOf('{'), text.lastIndexOf('}') + 1),
    );
  } catch {
    parsed = cutOffAnswer(text);
    if (!parsed) return null;
  }
  let asked = Number(parsed?.cents);
  if (!Number.isInteger(asked) || asked <= 0) return null;
  let list = Array.isArray(parsed.adjustments) ? parsed.adjustments : [];
  let adjustments = list.map((a: any) => ({
    what: String(a?.what ?? '').slice(0, 60),
    cents: Number(a?.cents),
  }));
  if (adjustments.some((a: { cents: number }) => !Number.isInteger(a.cents)))
    return null;
  let sum = adjustments.reduce(
    (s: number, a: { cents: number }) => s + a.cents,
    0,
  );
  if (sum !== asked - formulaCents) return null;
  let max = formulaCents * MAX_SUGGESTION_FACTOR;
  let cents = Math.min(max, Math.max(formulaCents, asked));
  return {
    cents,
    askedCents: asked,
    outOfRange: cents !== asked,
    adjustments,
    reason: String(parsed.reason ?? '').slice(0, 160),
    shopperReason: String(parsed.shopperReason ?? '')
      .trim()
      .slice(0, SHOPPER_REASON_MAX),
  };
}

// An answer the model's output limit cut off before its closing brace. The
// amount and the whole adjustments list must have arrived, since they decide
// the price; a sentence that was cut is read as missing, never guessed.
const QUOTED = '"((?:[^"\\\\]|\\\\.)*)"';
const CENTS_RE = new RegExp('"cents"\\s*:\\s*(-?\\d+(?:\\.\\d+)?)\\s*[,}]');
const ADJUSTMENTS_RE = new RegExp('"adjustments"\\s*:\\s*(\\[[^\\]]*\\])');
const REASON_RE = new RegExp('"reason"\\s*:\\s*' + QUOTED);
const SHOPPER_REASON_RE = new RegExp('"shopperReason"\\s*:\\s*' + QUOTED);
function cutOffAnswer(text: string): any {
  let cents = CENTS_RE.exec(text);
  let adjustments = ADJUSTMENTS_RE.exec(text);
  if (!cents || !adjustments) return null;
  try {
    let sentence = (found: RegExpExecArray | null) =>
      found ? JSON.parse(`"${found[1]}"`) : '';
    return {
      cents: Number(cents[1]),
      adjustments: JSON.parse(adjustments[1]),
      reason: sentence(REASON_RE.exec(text)),
      shopperReason: sentence(SHOPPER_REASON_RE.exec(text)),
    };
  } catch {
    return null;
  }
}

// Canned answers; run with `node --experimental-strip-types` or call from a test.
export function selfCheck() {
  let ok = (c: unknown, m: string) => {
    if (!c) throw new Error(`price-suggestion self-check: ${m}`);
  };
  let s = readSuggestion(
    '{"cents":900,"adjustments":[{"what":"logo","cents":200}],"reason":"Logo adds print time."}',
    700,
  );
  ok(
    s && s.cents === 900 && !s.outOfRange && s.shopperReason === '',
    'in range',
  );
  s = readSuggestion(
    '{"cents":900,"adjustments":[{"what":"logo","cents":200}],"reason":"x","shopperReason":"The logo adds a third colour and extra print time."}',
    700,
  );
  ok(
    s &&
      s.shopperReason === 'The logo adds a third colour and extra print time.',
    'shopper reason read',
  );
  s = readSuggestion(
    '```json\n{"cents":700,"adjustments":[],"reason":"Standard sign."}\n```',
    700,
  );
  ok(s && s.cents === 700 && !s.outOfRange, 'formula price, fenced');
  s = readSuggestion(
    '{"cents":6500,"adjustments":[{"what":"Braille","cents":5800}],"reason":"x"}',
    700,
  );
  ok(
    s && s.cents === 1400 && s.outOfRange && s.askedCents === 6500,
    'above 2x is clamped and flagged',
  );
  s = readSuggestion(
    '{"cents":500,"adjustments":[{"what":"discount","cents":-200}],"reason":"x"}',
    700,
  );
  ok(
    s && s.cents === 700 && s.outOfRange,
    'below formula is clamped and flagged',
  );
  ok(
    readSuggestion(
      '{"cents":900,"adjustments":[{"what":"logo","cents":100}],"reason":"x"}',
      700,
    ) === null,
    'adjustments must add up',
  );
  ok(
    readSuggestion('{"cents":6500,"reason":"x"}', 700) === null,
    'missing adjustments for a raise',
  );
  ok(readSuggestion('About $9 should do.', 700) === null, 'not JSON');
  // a real answer, cut off at the output limit after the model spent most of it thinking
  s = readSuggestion(
    '{"cents": 700, "adjustments": [], "reason": "Standard sign at the formula price.", "shopperReason": ',
    700,
  );
  ok(
    s &&
      s.cents === 700 &&
      !s.outOfRange &&
      s.shopperReason === '' &&
      s.reason === 'Standard sign at the formula price.',
    'cut off after the amount and adjustments',
  );
  s = readSuggestion(
    '{"cents": 900, "adjustments": [{"what": "logo", "cents": 200}], "shopperReason": "The logo adds a third col',
    700,
  );
  ok(
    s && s.cents === 900 && s.shopperReason === '',
    'cut off inside the shopper sentence: the sentence is missing, not guessed',
  );
  ok(
    readSuggestion(
      '{"cents": 900, "adjustments": [{"what": "logo", "cen',
      700,
    ) === null,
    'cut off inside the adjustments',
  );
  ok(readSuggestion('{"cents": 9', 700) === null, 'cut off inside the amount');
  ok(
    readSuggestion('{"cents":"9.5","adjustments":[]}', 700) === null,
    'not whole cents',
  );
  return true;
}
