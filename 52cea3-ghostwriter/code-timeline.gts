// Ghostwriter: the timeline. Given the code before (optional) and the
// code after, it says exactly what is on screen at any moment, so playback
// can be paused, scrubbed or replayed and always lands on the same frame.
//
//   with code before: hold on it, delete the part that changes (fast), then
//   type the new part; the lines both share stay put.
//   without: type the whole file from an empty page.
//
// Typing is paced like a person: line breaks and braces take a beat longer,
// indentation flies by.

export type Phase = 'hold' | 'deleting' | 'typing' | 'done';
export type Frame = {
  text: string;
  // where the caret sits in `text`; -1 when finished
  cursor: number;
  phase: Phase;
};

const HOLD_SECONDS = 0.7;

function clamp(n: number, lo: number, hi: number) {
  return Math.max(lo, Math.min(hi, n));
}

export class Timeline {
  readonly duration: number;
  readonly holdSeconds: number;
  readonly deleteSeconds: number;
  readonly typeSeconds: number;
  private prefix: string;
  private suffix: string;
  private oldMid: string;
  private newMid: string;
  // cum[i]: the moment (s, from the start of typing) the i-th new character appears
  private cum: Float64Array;

  readonly before: string;
  readonly after: string;

  constructor(before: string, after: string, seconds: number) {
    const from = before ?? '';
    const to = after ?? '';
    this.before = from;
    this.after = to;
    let p = 0;
    let s = 0;
    if (from) {
      const max = Math.min(from.length, to.length);
      while (p < max && from[p] === to[p]) p++;
      // start the change at a whole line: it reads better
      p = p > 0 ? to.lastIndexOf('\n', p - 1) + 1 : 0;
      const room = Math.min(from.length, to.length) - p;
      while (s < room && from[from.length - 1 - s] === to[to.length - 1 - s])
        s++;
    }
    this.prefix = to.slice(0, p);
    this.suffix = s ? to.slice(to.length - s) : '';
    this.oldMid = from ? from.slice(p, from.length - s) : '';
    this.newMid = to.slice(p, to.length - s);

    this.holdSeconds = from ? HOLD_SECONDS : 0;
    this.deleteSeconds = this.oldMid.length
      ? Math.min(1.6, 0.3 + this.oldMid.length / 900)
      : 0;
    this.typeSeconds = Math.max(
      0.4,
      Number.isFinite(seconds) && seconds > 0 ? seconds : 8,
    );
    this.duration = this.holdSeconds + this.deleteSeconds + this.typeSeconds;

    // pacing: a weight per character, scaled to fill typeSeconds
    const n = this.newMid.length;
    const w = new Float64Array(n);
    let lineStart = true;
    let total = 0;
    for (let i = 0; i < n; i++) {
      const ch = this.newMid[i];
      let x = 1;
      if (ch === '\n') {
        x = 5;
        lineStart = true;
      } else if (lineStart && (ch === ' ' || ch === '\t')) {
        x = 0.12;
      } else {
        lineStart = false;
        if (ch === '{' || ch === '}' || ch === ';' || ch === '>') x = 2.2;
      }
      w[i] = x;
      total += x;
    }
    this.cum = new Float64Array(n);
    let acc = 0;
    for (let i = 0; i < n; i++) {
      acc += w[i];
      this.cum[i] = (acc / (total || 1)) * this.typeSeconds;
    }
  }

  // how many new characters are showing at `x` seconds into typing
  private typedAt(x: number) {
    let lo = 0;
    let hi = this.cum.length;
    while (lo < hi) {
      const mid = (lo + hi) >> 1;
      if (this.cum[mid] <= x) lo = mid + 1;
      else hi = mid;
    }
    return lo;
  }

  // how far through the typing `t` is, 0 to 1 (0 while holding or deleting)
  typed(t: number) {
    const start = this.holdSeconds + this.deleteSeconds;
    return clamp((t - start) / this.typeSeconds, 0, 1);
  }

  frame(tIn: number): Frame {
    const t = clamp(Number(tIn) || 0, 0, this.duration);
    const p = this.prefix.length;
    if (t >= this.duration)
      return { text: this.after ?? '', cursor: -1, phase: 'done' };
    if (t < this.holdSeconds) {
      return {
        text: this.before,
        cursor: p + this.oldMid.length,
        phase: 'hold',
      };
    }
    const d = t - this.holdSeconds;
    if (d < this.deleteSeconds) {
      const k = Math.floor(this.oldMid.length * (1 - d / this.deleteSeconds));
      return {
        text: this.prefix + this.oldMid.slice(0, k) + this.suffix,
        cursor: p + k,
        phase: 'deleting',
      };
    }
    const n = this.typedAt(d - this.deleteSeconds);
    return {
      text: this.prefix + this.newMid.slice(0, n) + this.suffix,
      cursor: p + n,
      phase: 'typing',
    };
  }
}
