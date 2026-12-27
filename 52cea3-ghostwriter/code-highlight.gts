// Ghostwriter: a small, forgiving syntax colourer. It is built for
// code that is half-typed (an unclosed string or comment just colours to the
// end), and for the languages Boxel cards are written in: TypeScript and
// .gts (code, Glimmer templates, scoped CSS), plus JSON, CSS, HTML and
// Python-style # comments. It colours; it doesn't parse.

export type Seg = { text: string; kind: string };
export type Line = {
  // the line's content, so an unchanged line can be reused as is
  key: string;
  segs: Seg[];
};

const KEYWORDS = new Set(
  (
    'import export from as default class extends static get set new return if else for while do switch case break ' +
    'continue const let var function async await yield try catch finally throw typeof instanceof in of this super ' +
    'null undefined true false void delete type interface implements enum public private protected readonly declare ' +
    'namespace keyof def elif lambda pass None True False and or not is with self'
  ).split(' '),
);

// one alternative per kind, tried in order at each position
const PARTS = (hash: boolean) =>
  [
    hash
      ? String.raw`(#[^\n]*)`
      : String.raw`(\/\/[^\n]*|\/\*[\s\S]*?(?:\*\/|$)|<!--[\s\S]*?(?:-->|$))`,
    String.raw`('(?:\\.|[^'\\\n])*'?|"(?:\\.|[^"\\\n])*"?|` +
      '`' +
      String.raw`(?:\\[\s\S]|[^` +
      '`' +
      String.raw`\\])*` +
      '`' +
      '?)',
    String.raw`(<\/?[A-Za-z][\w.:-]*|\/>)`,
    String.raw`(\{\{[#/~]?|~?\}\})`,
    String.raw`(@[A-Za-z_][\w.]*)`,
    String.raw`(\b\d[\d_]*(?:\.\d+)?(?:e[+-]?\d+)?\b)`,
    String.raw`([A-Za-z_$][\w$]*)`,
    String.raw`(\s+)`,
    String.raw`([^\s])`,
  ].join('|');

const CODE_RE = new RegExp(PARTS(false), 'g');
const HASH_RE = new RegExp(PARTS(true), 'g');
const KINDS = ['com', 'str', 'tag', 'hb', 'dec', 'num', 'id', 'ws', 'punc'];
const HASH_LANGS = /^(py|python|sh|bash|zsh|shell|yaml|yml|rb|ruby|toml|r)$/i;

// one token: its text, its colour, and where it starts in the source
export type Tok = { text: string; kind: string; start: number };

// the tokens of `src` from position `from` on (from a token boundary)
function tokensFrom(src: string, language: string, from: number): Tok[] {
  const re = HASH_LANGS.test(language) ? HASH_RE : CODE_RE;
  re.lastIndex = from;
  const out: Tok[] = [];
  let m: RegExpExecArray | null;
  while ((m = re.exec(src))) {
    if (!m[0]) {
      re.lastIndex++;
      continue;
    }
    let kind = 'punc';
    for (let g = 1; g < m.length; g++) {
      if (m[g] !== undefined) {
        kind = KINDS[g - 1];
        break;
      }
    }
    if (kind === 'id') {
      const word = m[0];
      let j = re.lastIndex;
      while (src[j] === ' ') j++;
      if (KEYWORDS.has(word)) kind = 'kw';
      else if (src[j] === '(') kind = 'fn';
      else if (/^[A-Z]/.test(word)) kind = 'type';
      else if (src[j] === ':' && src[j + 1] !== ':') kind = 'prop';
      else kind = '';
    } else if (kind === 'ws') kind = '';
    // JSON-style keys: a string followed by a colon
    if (kind === 'str') {
      let j = re.lastIndex;
      while (src[j] === ' ') j++;
      if (src[j] === ':' && m[0][0] === '"') kind = 'prop';
    }
    out.push({ text: m[0], kind, start: m.index });
  }
  return out;
}

export function tokenize(src: string, language = 'gts'): Seg[] {
  const out: Seg[] = [];
  for (const t of tokensFrom(src, language, 0)) {
    const last = out[out.length - 1];
    if (last && last.kind === t.kind) last.text += t.text;
    else out.push({ text: t.text, kind: t.kind });
  }
  return out;
}

// Colours text that changes a little at a time (code being typed): only
// from the line with the first change on is coloured again. A token's colour
// depends on text up to the end of its line at most (a digit run followed by
// a letter, a word followed by "(" or ":"), so earlier lines stay as they were.
export class Colourer {
  private text = '';
  private lang = '';
  private toks: Tok[] = [];
  // where the last call's text first differed from the one before (0: all)
  changedAt = 0;
  colour(text: string, language: string): Tok[] {
    if (language !== this.lang) {
      this.lang = language;
      this.text = '';
      this.toks = [];
    }
    if (text === this.text) {
      this.changedAt = text.length;
      return this.toks;
    }
    const old = this.text;
    const max = Math.min(old.length, text.length);
    let same = 0;
    while (same < max && old.charCodeAt(same) === text.charCodeAt(same)) same++;
    this.changedAt = same;
    const lineStart = same > 0 ? old.lastIndexOf('\n', same - 1) + 1 : 0;
    // tokens that end before that line (they're in order); the last of them
    // is redone too, as whitespace can run on into the changed line
    let lo = 0;
    let hi = this.toks.length;
    while (lo < hi) {
      const mid = (lo + hi) >> 1;
      const t = this.toks[mid];
      if (t.start + t.text.length < lineStart) lo = mid + 1;
      else hi = mid;
    }
    const keep = Math.max(0, lo - 1);
    const from = keep > 0 ? this.toks[keep].start : 0;
    this.toks = this.toks
      .slice(0, keep)
      .concat(tokensFrom(text, language, from));
    this.text = text;
    return this.toks;
  }
}

// split into lines, with the caret (a zero-width segment) at `cursor`;
// lines identical to last time come back as the same objects, so the view
// only redraws the lines that changed
export function toLines(
  text: string,
  language: string,
  cursor: number,
  previous: Line[] = [],
  tokens: { text: string; kind: string }[] = tokenize(text, language),
): Line[] {
  return buildLines(cursor, tokens, 0, 0, [], [], previous).lines;
}

// lines from token `k` on, starting `skip` characters into it, at text
// position `pos`; `lines`/`starts` already hold the lines before
function buildLines(
  cursor: number,
  tokens: { text: string; kind: string }[],
  k: number,
  skip: number,
  lines: Line[],
  starts: number[],
  previous: Line[],
): { lines: Line[]; starts: number[] } {
  let segs: Seg[] = [];
  let pos = starts.length ? starts[starts.length - 1] : 0;
  if (!starts.length) starts.push(0);
  let placed = cursor < 0 || cursor < pos;
  const push = (t: string, kind: string) => {
    if (!t) return;
    const last = segs[segs.length - 1];
    if (last && last.kind === kind) last.text += t;
    else segs.push({ text: t, kind });
  };
  const caret = () => {
    segs.push({ text: '', kind: 'cursor' });
    placed = true;
  };
  const endLine = () => {
    const key = segs.map((s) => `${s.kind}\u0001${s.text}`).join('\u0002');
    const old = previous[lines.length];
    lines.push(old && old.key === key ? old : { key, segs });
    segs = [];
  };
  for (let i = k; i < tokens.length; i++) {
    const tok = tokens[i];
    const parts = (i === k && skip ? tok.text.slice(skip) : tok.text).split(
      '\n',
    );
    for (let j = 0; j < parts.length; j++) {
      if (j > 0) {
        if (!placed && pos === cursor) caret();
        endLine();
        pos += 1;
        starts.push(pos);
      }
      const part = parts[j];
      if (!placed && cursor >= pos && cursor < pos + part.length) {
        push(part.slice(0, cursor - pos), tok.kind);
        caret();
        push(part.slice(cursor - pos), tok.kind);
      } else push(part, tok.kind);
      pos += part.length;
    }
  }
  if (!placed) caret();
  endLine();
  return { lines, starts };
}

// Draws code that changes a frame at a time: colours only what changed
// (Colourer), and keeps every line before the first change and before the
// caret exactly as it was, building only the lines from there on.
export class LinePainter {
  private colourer = new Colourer();
  private text: string | null = null;
  private lang = '';
  private cursor = -2;
  private lines: Line[] = [];
  private starts: number[] = [];
  paint(text: string, language: string, cursor: number): Line[] {
    if (text === this.text && language === this.lang && cursor === this.cursor)
      return this.lines;
    const toks = this.colourer.colour(text, language);
    let from = 0;
    if (this.text !== null && language === this.lang) {
      from = this.colourer.changedAt;
      if (this.cursor >= 0) from = Math.min(from, this.cursor);
      if (cursor >= 0) from = Math.min(from, cursor);
    }
    // the line that holds `from`, and the token that holds that line's start
    let lo = 0;
    let hi = this.starts.length;
    while (lo < hi) {
      const mid = (lo + hi) >> 1;
      if (this.starts[mid] <= from) lo = mid + 1;
      else hi = mid;
    }
    const line = Math.max(0, lo - 1);
    const at = this.starts[line] ?? 0;
    lo = 0;
    hi = toks.length;
    while (lo < hi) {
      const mid = (lo + hi) >> 1;
      if (toks[mid].start + toks[mid].text.length <= at) lo = mid + 1;
      else hi = mid;
    }
    const k = lo;
    const skip = k < toks.length ? Math.max(0, at - toks[k].start) : 0;
    const built = buildLines(
      cursor,
      toks,
      k,
      skip,
      this.lines.slice(0, line),
      this.starts.slice(0, line + 1),
      this.lines,
    );
    this.lines = built.lines;
    this.starts = built.starts;
    this.text = text;
    this.lang = language;
    this.cursor = cursor;
    return this.lines;
  }
}
