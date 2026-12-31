// Text-to-speech helpers shared by the AAC cards, built on the browser's own
// speechSynthesis, so there are no keys to set up. Voices that run on the
// device come first: they work offline, and what they say never leaves it.

export interface SpeakOptions {
  rate?: number;
  pitch?: number;
  // For words a child typed: speak only with a voice on this device. With no
  // such voice nothing is said, because an online voice would send the text
  // to the company that runs it.
  onDeviceOnly?: boolean;
}

// A bright, friendly default: a little higher and a little slower than an
// adult reading voice, the way grown-ups talk during circle time.
const DEFAULT_PITCH = 1.3;
const DEFAULT_RATE = 0.88;

// Warm, natural-sounding voices, best first. The first one installed wins.
const PREFERRED_VOICES = ['Samantha', 'Karen', 'Moira', 'Tessa'];

type Voice = Pick<SpeechSynthesisVoice, 'name' | 'lang' | 'localService'>;

// The best English voice on the device. An online voice is only ever the last
// resort, and never for `onDeviceOnly` speech.
export function pickVoice<V extends Voice>(
  voices: V[],
  onDeviceOnly = false,
): V | undefined {
  const english = voices.filter((v) => /^en/i.test(v.lang));
  const local = english.filter((v) => v.localService);
  for (const name of PREFERRED_VOICES) {
    const match = local.find((v) => v.name.startsWith(name));
    if (match) return match;
  }
  const best = (list: V[]) =>
    list.find((v) => /^en[-_]US/i.test(v.lang)) ?? list[0];
  return best(local) ?? (onDeviceOnly ? undefined : best(english));
}

function synth(): SpeechSynthesis | undefined {
  try {
    return typeof window !== 'undefined' ? window.speechSynthesis : undefined;
  } catch {
    return undefined;
  }
}

function installedVoices(): SpeechSynthesisVoice[] {
  return synth()?.getVoices() ?? [];
}

// Whether a child's own words can be read aloud without leaving the device.
export function canSpeakPrivately(): boolean {
  return Boolean(pickVoice(installedVoices(), true));
}

function makeUtterance(text: string, options: SpeakOptions) {
  const utterance = new SpeechSynthesisUtterance(text);
  utterance.rate = options.rate ?? DEFAULT_RATE;
  utterance.pitch = options.pitch ?? DEFAULT_PITCH;
  const voice = pickVoice(installedVoices(), options.onDeviceOnly);
  if (voice) {
    utterance.voice = voice;
    utterance.lang = voice.lang;
  }
  return utterance;
}

export function stopSpeaking() {
  synth()?.cancel();
}

// Speaks `text` and resolves when the voice finishes (or fails). Any speech
// already playing is cut off first so taps never queue up behind each other.
export function speak(text: string, options: SpeakOptions = {}): Promise<void> {
  const s = synth();
  const phrase = text?.trim();
  if (!s || !phrase) {
    return Promise.resolve();
  }
  s.cancel();
  if (options.onDeviceOnly && !canSpeakPrivately()) return Promise.resolve();
  return new Promise((resolve) => {
    const utterance = makeUtterance(phrase, options);
    // Some engines never fire `end`; fall back to a length-based timer.
    const fallback = setTimeout(resolve, 900 + phrase.length * 120);
    const done = () => {
      clearTimeout(fallback);
      resolve();
    };
    utterance.onend = done;
    utterance.onerror = done;
    s.speak(utterance);
  });
}

// Speaks a whole line in one breath, so it flows like a sentence instead of
// a list of words, and reports which word is being said so it can light up.
// Uses the engine's word-boundary events where it has them, and estimates
// timing from word length where it does not (some iPad voices).
export function speakLine(
  words: string[],
  onWord: (wordIndex: number) => void,
  options: SpeakOptions = {},
): Promise<void> {
  const s = synth();
  const text = words.join(' ');
  if (!s || !text.trim()) return Promise.resolve();
  s.cancel();

  const starts: number[] = [];
  let at = 0;
  for (const w of words) {
    starts.push(at);
    at += w.length + 1;
  }
  const wordAt = (charIndex: number) => {
    let i = 0;
    while (i + 1 < starts.length && starts[i + 1] <= charIndex) i++;
    return i;
  };

  return new Promise((resolve) => {
    const utterance = makeUtterance(text, options);
    const rate = utterance.rate || 1;
    const timers: ReturnType<typeof setTimeout>[] = [];
    const clearTimers = () => timers.forEach((t) => clearTimeout(t));

    // Estimated timing: ~75ms per character at rate 1, plus a short pause
    // after punctuation. Cancelled as soon as real boundary events arrive.
    let elapsed = 0;
    words.forEach((w, i) => {
      timers.push(setTimeout(() => onWord(i), elapsed));
      elapsed += ((w.length + 1) * 75 + (/[,.!?]$/.test(w) ? 220 : 0)) / rate;
    });

    let sawBoundary = false;
    utterance.onboundary = (e: SpeechSynthesisEvent) => {
      if (e.name && e.name !== 'word') return;
      if (!sawBoundary) {
        sawBoundary = true;
        clearTimers();
      }
      onWord(wordAt(e.charIndex));
    };
    const fallback = setTimeout(done, elapsed + 1500);
    function done() {
      clearTimers();
      clearTimeout(fallback);
      resolve();
    }
    utterance.onend = done;
    utterance.onerror = done;
    s.speak(utterance);
  });
}

// Voices load asynchronously in Chrome; ask early so the list is ready.
try {
  synth()?.getVoices();
} catch {
  // speech not available; speak() quietly does nothing
}

export function normalizeWord(word: string): string {
  return (word ?? '')
    .toLowerCase()
    .replace(/[’]/g, "'")
    .replace(/[^a-z0-9' ]/g, '')
    .trim();
}
