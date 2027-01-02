// Engagement quality: who is behind the likes, replies and reposts on our posts.
// Grok only marshals profile facts; these rules turn the facts into named signals, and Claude's
// assessment (when set) overrides the rule's verdict. Every signal is a fact a person can check.

export interface EngagerFacts {
  handle?: string | null;
  accountCreatedAt?: Date | string | null;
  firstTouchAt?: Date | string | null;
  followers?: number | null;
  following?: number | null;
  postsCount?: number | null;
  verified?: boolean | null;
  defaultAvatar?: boolean | null;
  bio?: string | null;
  sampleReply?: string | null;
  assessment?: string | null;
}

export interface Signal {
  key: string;
  label: string;
  /** Risk signals point to automation; trust signals point to a person. */
  kind: 'risk' | 'trust';
}

export type Verdict = 'Person' | 'Unclear' | 'Likely bot';

const DAY = 864e5;
const GENERIC =
  /^(great|nice|amazing|awesome|cool|wow|love( it)?|so good|interesting|bullish|lfg|gm|fire|huge|insane)( (project|post|work|stuff|one|team|idea))?[\s!.]*$/i;
const EMOJI_ONLY = /^[\p{Extended_Pictographic}\p{Emoji_Component}\s!.]+$/u;
const PROMO =
  /(dm (me )?for|promo(tion)?s?\b|airdrop|giveaway|crypto signals|follow ?back|f4f|onlyfans|we buy|cashapp|paid partnership)/i;

const t = (d: Date | string | null | undefined) =>
  d ? new Date(d as any).getTime() : NaN;

export function signalsFor(e: EngagerFacts, now = new Date()): Signal[] {
  let out: Signal[] = [];
  let created = t(e.accountCreatedAt);
  let at = t(e.firstTouchAt);
  let ref = Number.isFinite(at) ? at : now.getTime();
  let ageDays = Number.isFinite(created)
    ? Math.max(1, (ref - created) / DAY)
    : null;
  let followers = e.followers ?? null;
  let following = e.following ?? null;

  if (ageDays != null && ageDays < 90)
    out.push({
      key: 'new',
      label: `account ${Math.round(ageDays)} days old`,
      kind: 'risk',
    });
  if (e.defaultAvatar)
    out.push({ key: 'avatar', label: 'default avatar', kind: 'risk' });
  if (followers != null && followers < 10)
    out.push({
      key: 'audience',
      label: `${followers} followers`,
      kind: 'risk',
    });
  if (
    followers != null &&
    following != null &&
    following >= 500 &&
    following >= 20 * Math.max(followers, 1)
  )
    out.push({
      key: 'ratio',
      label: `follows ${following.toLocaleString()}, followed by ${followers.toLocaleString()}`,
      kind: 'risk',
    });
  if (/\d{5,}$/.test(e.handle ?? ''))
    out.push({
      key: 'digits',
      label: 'handle ends in a long number',
      kind: 'risk',
    });
  if (ageDays != null && e.postsCount != null && e.postsCount / ageDays > 100)
    out.push({
      key: 'firehose',
      label: `${Math.round(e.postsCount / ageDays)} posts a day`,
      kind: 'risk',
    });
  let reply = (e.sampleReply ?? '')
    .replace(/https?:\/\/\S+/g, '')
    .replace(/@\w+/g, '')
    .trim();
  if (
    e.sampleReply != null &&
    (reply.split(/\s+/).filter(Boolean).length <= 2 ||
      GENERIC.test(reply) ||
      EMOJI_ONLY.test(reply))
  )
    out.push({ key: 'generic', label: 'generic reply', kind: 'risk' });
  if (PROMO.test(e.bio ?? ''))
    out.push({ key: 'promo', label: 'promo bio', kind: 'risk' });

  if (ageDays != null && ageDays > 730 && (followers ?? 0) >= 100)
    out.push({
      key: 'established',
      label: 'established account',
      kind: 'trust',
    });
  if (e.verified)
    out.push({ key: 'verified', label: 'verified', kind: 'trust' });
  return out;
}

/** The rule's verdict: three or more risk signals is likely a bot; none (or one with a trust signal) is a person. */
export function ruleVerdict(signals: Signal[]): Verdict {
  let risk = signals.filter((s) => s.kind === 'risk').length;
  let trust = signals.filter((s) => s.kind === 'trust').length;
  if (risk >= 3) return 'Likely bot';
  if (risk === 0 || (risk === 1 && trust > 0)) return 'Person';
  return 'Unclear';
}

/** Claude's assessment wins when it's set. */
export function verdictFor(e: EngagerFacts, now = new Date()): Verdict {
  let a = e.assessment;
  if (a === 'Person' || a === 'Unclear' || a === 'Likely bot') return a;
  return ruleVerdict(signalsFor(e, now));
}
