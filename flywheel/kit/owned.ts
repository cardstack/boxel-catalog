// Our own posts and their latest numbers, shared by Today, Performance and the campaign targets.
// A post is ours when Grok delivered it as `captureLabel: "owned"` or its author is one of our accounts.
// Its numbers are the latest PostReading if there is one, else what it was delivered with.
import type { FwData } from '../sections/context';
import type { PostSample, PostReading } from '../research';

export interface Metrics {
  views: number | null;
  likes: number;
  replies: number;
  reposts: number;
  quotes: number;
  saves: number;
  at: unknown;
}

const lower = (s: unknown) => String(s ?? '').toLowerCase();
export const time = (d: unknown) => (d ? new Date(d as any).getTime() : NaN);

export function median(xs: number[]): number | null {
  let v = xs.filter((x) => Number.isFinite(x)).sort((a, b) => a - b);
  if (!v.length) return null;
  let m = Math.floor(v.length / 2);
  return v.length % 2 ? v[m] : (v[m - 1] + v[m]) / 2;
}

export function ourHandles(fw: FwData): string[] {
  return fw.accounts.map((a) => lower(a.handle)).filter(Boolean);
}

export function ownedPosts(fw: FwData): PostSample[] {
  let ours = new Set(ourHandles(fw));
  return fw.samples
    .filter(
      (p) => p.captureLabel === 'owned' || ours.has(lower(p.authorHandle)),
    )
    .sort((a, b) => time(b.postedAt) - time(a.postedAt));
}

export function readingsOf(fw: FwData, p: PostSample): PostReading[] {
  return fw.readings
    .filter(
      (r) =>
        (r.post as any)?.id === p.id || (r.postId && r.postId === p.postId),
    )
    .sort((a, b) => time(a.capturedAt) - time(b.capturedAt));
}

export function metricsOf(fw: FwData, p: PostSample): Metrics {
  let r = readingsOf(fw, p).at(-1);
  let s: any = r ?? p;
  return {
    views: s.impressions ?? null,
    likes: s.likes ?? 0,
    replies: s.replies ?? 0,
    reposts: s.reposts ?? 0,
    quotes: s.quotes ?? 0,
    saves: s.bookmarks ?? 0,
    at: r ? r.capturedAt : p.capturedAt,
  };
}

/** The numeric status id in an x.com / twitter.com post URL. */
export const statusId = (url: unknown) =>
  /status(?:es)?\/(\d+)/.exec(String(url ?? ''))?.[1] ?? null;

/** Each account's median views over its own posts: the baseline a post's lift is measured against. */
export function accountMedians(fw: FwData): Map<string, number> {
  let by = new Map<string, number[]>();
  for (let p of ownedPosts(fw)) {
    let v = metricsOf(fw, p).views;
    if (v == null) continue;
    let h = lower(p.authorHandle);
    by.set(h, [...(by.get(h) ?? []), v]);
  }
  let out = new Map<string, number>();
  for (let [h, vs] of by) {
    let m = median(vs);
    if (m) out.set(h, m);
  }
  return out;
}
