// Little feedback sounds made with Web Audio — no audio files to load, so
// they work offline and play instantly. Call them from a tap or click:
// browsers (iPads especially) only allow sound to start from a user gesture.

let ctx: AudioContext | undefined;

function audio(): AudioContext | undefined {
  try {
    if (typeof window === 'undefined') return undefined;
    const Ctor =
      window.AudioContext ??
      (window as unknown as { webkitAudioContext?: typeof AudioContext })
        .webkitAudioContext;
    if (!Ctor) return undefined;
    ctx ??= new Ctor();
    if (ctx.state === 'suspended') ctx.resume().catch(() => {});
    return ctx;
  } catch {
    return undefined;
  }
}

function tone(
  c: AudioContext,
  out: AudioNode,
  {
    freq,
    at,
    length,
    volume,
    type = 'sine',
    glideTo,
  }: {
    freq: number;
    at: number;
    length: number;
    volume: number;
    type?: OscillatorType;
    glideTo?: number;
  },
) {
  const osc = c.createOscillator();
  const env = c.createGain();
  osc.type = type;
  osc.frequency.setValueAtTime(freq, at);
  if (glideTo) osc.frequency.exponentialRampToValueAtTime(glideTo, at + length);
  env.gain.setValueAtTime(0.0001, at);
  env.gain.exponentialRampToValueAtTime(volume, at + 0.012);
  env.gain.exponentialRampToValueAtTime(0.0001, at + length);
  osc.connect(env).connect(out);
  osc.start(at);
  osc.stop(at + length + 0.05);
}

function finished(ms: number) {
  return new Promise<void>((resolve) => setTimeout(resolve, ms));
}

// A bright two-note "ding-ding" (G5 then C6) with a soft bell shimmer.
export function playDing(): Promise<void> {
  const c = audio();
  if (!c) return Promise.resolve();
  const out = c.createGain();
  out.gain.value = 0.9;
  out.connect(c.destination);
  const t = c.currentTime + 0.02;
  for (const [freq, delay] of [
    [784, 0],
    [1046.5, 0.12],
  ]) {
    tone(c, out, { freq, at: t + delay, length: 0.7, volume: 0.32 });
    tone(c, out, { freq: freq * 2, at: t + delay, length: 0.35, volume: 0.08 });
    tone(c, out, {
      freq: freq * 3.01,
      at: t + delay,
      length: 0.18,
      volume: 0.03,
    });
  }
  return finished(450);
}

// A gentle "uh-oh": two soft falling notes. Friendly, never a buzzer — the
// child should feel invited to try again, not told off.
export function playWrong(): Promise<void> {
  const c = audio();
  if (!c) return Promise.resolve();
  const out = c.createGain();
  out.gain.value = 0.9;
  const soften = c.createBiquadFilter();
  soften.type = 'lowpass';
  soften.frequency.value = 1400;
  soften.connect(c.destination);
  out.connect(soften);
  const t = c.currentTime + 0.02;
  tone(c, out, {
    freq: 392,
    at: t,
    length: 0.2,
    volume: 0.22,
    type: 'triangle',
  });
  tone(c, out, {
    freq: 311,
    at: t + 0.2,
    length: 0.34,
    volume: 0.22,
    type: 'triangle',
    glideTo: 262,
  });
  return finished(560);
}
