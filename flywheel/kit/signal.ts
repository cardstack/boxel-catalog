// Signal: Flywheel's one rubric for "how much should this get my attention?".
// Every rated thing (a post, a conversation, a format, a play, a read, an idea, an engager, a metric)
// gets a level 0–4 and the one-line reason. Color in the UI means signal and nothing else: the rest of
// the app is soft black and white. The levels run a spectrum, gold (weak) to violet (strong), with
// lightness falling as strength rises, so the order survives print and colorblindness.
//
//   4 Strong  strong, current evidence: act on it
//   3 Good    solid evidence: worth your time
//   2 Some    early or partial evidence
//   1 Weak    thin, contradicting, or below the norm
//   0 Noise   don't spend attention (bots, off-domain, gone)
//   null      unrated: no data yet

export type Level = 0 | 1 | 2 | 3 | 4;
export interface Signal {
  level: Level | null;
  /** One line a person can check: the numbers behind the level. */
  why: string;
}

export const LEVELS: { level: Level; name: string; meaning: string }[] = [
  { level: 4, name: 'Strong', meaning: 'Strong, current evidence. Act on it.' },
  { level: 3, name: 'Good', meaning: 'Solid evidence. Worth your time.' },
  { level: 2, name: 'Some', meaning: 'Early or partial evidence.' },
  {
    level: 1,
    name: 'Weak',
    meaning: 'Thin, contradicting, or below the norm.',
  },
  { level: 0, name: 'Noise', meaning: 'Don’t spend attention on it.' },
];
export const levelName = (l: Level | null) =>
  l == null ? 'Unrated' : LEVELS.find((x) => x.level === l)!.name;

const x = (n: number) => `${n >= 10 ? Math.round(n) : n.toFixed(1)}×`;
const S = (level: Level | null, why: string): Signal => ({ level, why });

/**
 * A research post (someone else's): lift over the author's own median, else views per follower.
 * Breakouts in the research run to hundreds of ×, so the bar is high.
 */
export function researchPost(p: {
  impressions?: number | null;
  authorMedianViews?: number | null;
  authorFollowers?: number | null;
  triage?: string | null;
}): Signal {
  if (p.triage === 'Ignored') return S(0, 'Ignored in triage');
  let v = p.impressions ?? null;
  if (v == null) return S(null, 'No view count');
  if (p.authorMedianViews) {
    let l = v / p.authorMedianViews;
    return S(
      l >= 30 ? 4 : l >= 10 ? 3 : l >= 3 ? 2 : 1,
      `${x(l)} the author’s usual`,
    );
  }
  if (p.authorFollowers) {
    let r = v / p.authorFollowers;
    return S(
      r >= 10 ? 3 : r >= 3 ? 2 : 1,
      `${x(r)} views per follower (no baseline)`,
    );
  }
  return S(null, 'No baseline');
}

/** One of our posts: views over the account's own median, and whether anyone saved or replied. */
export function ourPost(
  views: number | null,
  accountMedian: number | null,
  saves = 0,
  replies = 0,
): Signal {
  if (views == null || !accountMedian) return S(null, 'No baseline yet');
  let l = views / accountMedian;
  let held = saves + replies > 0;
  let level: Level = l >= 3 ? 4 : l >= 1.5 ? 3 : l >= 1 ? 2 : 1;
  if (level >= 3 && !held) level = (level - 1) as Level;
  return S(
    level,
    `${x(l)} the account’s usual${held ? '' : ', no saves or replies'}`,
  );
}

/** A conversation on Pulse: where it is in its life, its rank, and how much evidence it has. */
export function conversation(c: {
  stage?: string | null;
  rank?: number | null;
  evidenceCount?: number | null;
}): Signal {
  let s = c.stage ?? '';
  let n = c.evidenceCount ?? 0;
  let rank = c.rank ?? 99;
  if (s === 'Gone') return S(0, 'Gone');
  if (s === 'Fading')
    return S(1, `Fading${rank <= 3 ? `, still #${rank}` : ''}`);
  if (s === 'Peak' || s === 'Rising') {
    if (rank <= 3 && n >= 3) return S(4, `${s}, #${rank}, ${n} evidence posts`);
    if (rank <= 3)
      return S(
        3,
        `${s}, #${rank}, ${n ? `${n} evidence post${n === 1 ? '' : 's'}` : 'no evidence posts yet'}`,
      );
    return S(2, `${s}, outside the top 3`);
  }
  if (s === 'Emerging' || s === 'Watch')
    return S(2, `${s}${n ? `, ${n} evidence posts` : ''}`);
  return S(null, 'Not staged yet');
}

/** A format from the research: its median lift, weighed by how many posts it rests on. */
export function format(f: {
  liftMedian?: number | null;
  postsN?: number | null;
}): Signal {
  let l = f.liftMedian ?? null;
  let n = f.postsN ?? 0;
  if (l == null) return S(null, 'No lift measured');
  if (n >= 4)
    return S(
      l >= 30 ? 4 : l >= 10 ? 3 : 2,
      `${x(l)} median lift over ${n} posts`,
    );
  return S(
    l >= 10 ? 2 : 1,
    `${x(l)} median lift, only ${n} post${n === 1 ? '' : 's'}`,
  );
}

/** A play from the playbook: its verdict and how much evidence backs it. */
export function play(p: {
  verdict?: string | null;
  evidenceCount?: number | null;
}): Signal {
  let n = p.evidenceCount ?? 0;
  switch (p.verdict) {
    case 'Holds up':
      return S(n >= 5 ? 4 : 3, `Holds up${n ? `, ${n} evidence posts` : ''}`);
    case 'Always on':
      return S(3, 'Always on');
    case 'Challenged':
      return S(1, 'Challenged by newer data');
    case 'Parked':
      return S(0, 'Parked');
    case 'Untested':
      return S(null, 'Untested');
    default:
      return S(null, 'No verdict');
  }
}

/** A read (Interpretation): Claude's stated confidence. */
export function read(i: { confidence?: string | null }): Signal {
  return i.confidence === 'High'
    ? S(4, 'High confidence')
    : i.confidence === 'Medium'
      ? S(3, 'Medium confidence')
      : i.confidence === 'Low'
        ? S(2, 'Low confidence')
        : S(null, 'No confidence stated');
}

/** An idea: data-backed ideas (reads, our numbers, sweeps) outrank opinions (rambles, notes). */
export function idea(i: {
  status?: string | null;
  source?: string | null;
  heardFrom?: string | null;
}): Signal {
  if (i.status === 'Skipped') return S(0, 'Skipped');
  let from = `${i.heardFrom ?? ''} ${i.source ?? ''}`;
  if (/our posts|sweep|read|feed|grok/i.test(from))
    return S(3, 'Backed by data');
  if (/ramble|call|note/i.test(from)) return S(2, 'An opinion, not yet tested');
  return S(2, 'Unsourced');
}

/** Something that shipped (a PR, a skill, a realm experiment): its launch tier, as a proxy for how launchable it is. */
export function shipped(s: {
  tier?: number | null;
  status?: string | null;
}): Signal {
  if (s.status === 'Skipped') return S(0, 'Skipped in triage');
  switch (s.tier) {
    case 1:
      return S(4, 'Tier 1: a headline launch');
    case 2:
      return S(3, 'Tier 2: notable');
    case 3:
      return S(2, 'Tier 3: small, goes in a roll-up');
    default:
      return S(null, 'No tier yet');
  }
}

/** An account that engaged with our posts: a real person with reach is signal; a bot is noise. */
export function engager(verdict: string, followers: number | null): Signal {
  if (verdict === 'Likely bot') return S(0, 'Likely automated');
  if (verdict === 'Unclear') return S(1, 'Unclear: amplifies, never talks');
  return (followers ?? 0) >= 500
    ? S(4, `A real person, ${followers} followers`)
    : (followers ?? 0) >= 100
      ? S(3, 'A real person')
      : S(2, 'A real person, small reach');
}

/** A campaign metric against its target, given how much of the campaign has elapsed. */
export function pace(actual: number, target: number, elapsed: number): Signal {
  if (!target) return S(null, 'No target');
  let expected = target * Math.max(0.05, Math.min(1, elapsed));
  let r = actual / expected;
  return S(
    r >= 1.2 ? 4 : r >= 0.8 ? 3 : r >= 0.4 ? 2 : r > 0 ? 1 : 0,
    `${Math.round((actual / target) * 100)}% of target, ${Math.round(elapsed * 100)}% of the time gone`,
  );
}

/**
 * A creator we might pay: evidence of reach. Their typical views a post (the middle of their
 * measured range, on a log scale), discounted a level when engagement wasn't checked as organic.
 */
export function creator(c: {
  viewsLow?: number | null;
  viewsHigh?: number | null;
  followers?: number | null;
  engagementCheck?: string | null;
}): Signal {
  if (!c.viewsLow || !c.viewsHigh) return S(null, 'No views a post measured');
  let mid = Math.sqrt(c.viewsLow * c.viewsHigh);
  let level: Level = mid >= 50000 ? 4 : mid >= 15000 ? 3 : mid >= 5000 ? 2 : 1;
  let organic = /^looks organic/i.test(c.engagementCheck ?? '');
  if (!organic && level > 1) level = (level - 1) as Level;
  let k = (n: number) =>
    n >= 1000 ? `${Math.round(n / 1000)}K` : String(Math.round(n));
  return S(
    level,
    `About ${k(mid)} views a post${c.followers ? ` on ${k(c.followers)} followers` : ''}${organic ? '' : ', engagement not checked as organic'}`,
  );
}

/**
 * A post draft: rated by the evidence behind it, the strongest of its conversation's, play's and
 * format's signals. The reason names which one it came from.
 */
export function draft(
  parts: { from: string; signal: Signal | null | undefined }[],
): Signal {
  let rated = parts.filter(
    (p): p is { from: string; signal: Signal } => p.signal?.level != null,
  );
  if (!rated.length)
    return S(
      null,
      parts.length
        ? `Its ${parts.map((p) => p.from).join(', ')} ${parts.length === 1 ? 'is' : 'are'} unrated`
        : 'No conversation, play or format linked',
    );
  let best = rated.reduce((m, p) =>
    (p.signal.level ?? 0) > (m.signal.level ?? 0) ? p : m,
  );
  return S(best.signal.level, `From its ${best.from}: ${best.signal.why}`);
}

/**
 * The signal colors as plain strings, for Observable Plot (SVG fill attributes can't read CSS
 * variables). Read them from an element inside the themed card so dark mode follows.
 */
export function signalPalette(
  el: Element | null,
): Record<'0' | '1' | '2' | '3' | '4' | 'none', string> {
  let cs = el ? getComputedStyle(el) : null;
  let get = (name: string, fallback: string) =>
    cs?.getPropertyValue(name).trim() || fallback;
  return {
    '4': get('--sig-4', '#6142A8'),
    '3': get('--sig-3', '#2A86BA'),
    '2': get('--sig-2', '#47A86E'),
    '1': get('--sig-1', '#CFA22A'),
    '0': get('--fw-line-strong', '#D2D0C9'),
    none: get('--fw-line-strong', '#D2D0C9'),
  };
}
export const paletteKey = (l: Level | null | undefined) =>
  l == null ? 'none' : (String(l) as '0' | '1' | '2' | '3' | '4');

/** What each kind of thing scores on: the rubric, in words. Shown on the "How to read the color" page. */
export const RUBRIC: { what: string; rule: string }[] = [
  {
    what: 'Research posts',
    rule: 'Lift over the author’s own median: 30×+ Strong, 10×+ Good, 3×+ Some, under 3× Weak. Without a baseline, views per follower, capped at Good. Ignored in triage is Noise.',
  },
  {
    what: 'Our posts',
    rule: 'Views over the account’s own median: 3×+ Strong, 1.5×+ Good, at the median Some, below it Weak. No saves or replies drops a level.',
  },
  {
    what: 'Conversations',
    rule: 'Peak or Rising in the top 3 with 3+ evidence posts is Strong; in the top 3 with less, Good; outside it, Some. Emerging and Watch are Some, Fading Weak, Gone Noise.',
  },
  {
    what: 'Formats',
    rule: 'Median lift, weighed by how many posts it rests on: with 4+ posts, 30×+ Strong, 10×+ Good, else Some; with fewer, 10×+ is only Some, else Weak.',
  },
  {
    what: 'Plays',
    rule: 'Holds up is Good (Strong with 5+ evidence posts), Always on Good, Challenged Weak, Parked Noise, Untested unrated.',
  },
  {
    what: 'Reads',
    rule: 'Claude’s stated confidence: High Strong, Medium Good, Low Some.',
  },
  {
    what: 'Drafts',
    rule: 'The strongest of the evidence behind it: its conversation’s, play’s or format’s level, and the reason says which. Nothing linked or rated is unrated.',
  },
  {
    what: 'Ideas',
    rule: 'Backed by data (a read, our numbers, a sweep) is Good; an opinion (a ramble, a note) is Some; skipped is Noise.',
  },
  {
    what: 'Shipped items',
    rule: 'By launch tier, as a proxy for how launchable it is: tier 1 Strong, tier 2 Good, tier 3 Some. Skipped in triage is Noise; no tier yet is unrated. A day’s launch takes its shipped item’s rating.',
  },
  {
    what: 'Engagers',
    rule: 'A real person with 500+ followers Strong, 100+ Good, smaller Some; an amplifier that never talks Weak; likely automated Noise.',
  },
  {
    what: 'Creators',
    rule: 'Typical views a post (the middle of their measured range): 50K+ Strong, 15K+ Good, 5K+ Some, under 5K Weak. Engagement not checked as organic drops a level. No views measured is unrated.',
  },
  {
    what: 'Campaign metrics',
    rule: 'Actual against where the target should be by now: 120%+ of pace Strong, 80%+ Good, 40%+ Some, under that Weak, nothing yet Noise.',
  },
];
