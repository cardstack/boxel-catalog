// Over the Shoulder: a small, forgiving syntax colourer. It is built for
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

export function tokenize(src: string, language = 'gts'): Seg[] {
  const re = HASH_LANGS.test(language) ? HASH_RE : CODE_RE;
  re.lastIndex = 0;
  const out: Seg[] = [];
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
    const last = out[out.length - 1];
    if (last && last.kind === kind && kind !== 'cursor') last.text += m[0];
    else out.push({ text: m[0], kind });
  }
  return out;
}

// split into lines, with the caret (a zero-width segment) at `cursor`;
// lines identical to last time come back as the same objects, so the view
// only redraws the lines that changed
export function toLines(
  text: string,
  language: string,
  cursor: number,
  previous: Line[] = [],
): Line[] {
  const lines: Line[] = [];
  let segs: Seg[] = [];
  let pos = 0;
  let placed = cursor < 0;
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
  for (const tok of tokenize(text, language)) {
    const parts = tok.text.split('\n');
    for (let i = 0; i < parts.length; i++) {
      if (i > 0) {
        if (!placed && pos === cursor) caret();
        endLine();
        pos += 1;
      }
      const part = parts[i];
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
  return lines;
}
