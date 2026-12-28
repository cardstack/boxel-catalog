// Card actions: what a card on the page can do, so another card (an AI host,
// a director) can operate it without knowing it in advance. A card's view
// registers itself with a title, a one-line status and its actions; anyone
// can list what's on the page, run an action, and hear the cards' events.
//
// Live only: actions act on what's playing now and aren't saved (unless the
// card's own action chooses to). The registry is one object on the page, so
// cards from different workspaces (each with its own copy of this file)
// still meet in it. Keep copies identical: live-band/card-actions.ts and
// tachie-stage/card-actions.ts.

export type ActionParam = {
  type: 'number' | 'string' | 'boolean';
  description?: string;
  enum?: string[];
  min?: number;
  max?: number;
};
export type CardAction = {
  name: string;
  description: string;
  params?: Record<string, ActionParam>;
  // for a person's remote control only: left out of what the AI is shown
  operator?: boolean;
  run: (args: Record<string, unknown>) => unknown | Promise<unknown>;
};
export type ActionCard = {
  // the card's id (its URL); one entry per card, the newest view wins
  id: string;
  title: string;
  // what sort of thing it is ("bass instrument", "band leader", "host")
  kind: string;
  status?: () => string;
  // the same as plain data, for a remote control or a dashboard (not for the AI)
  state?: () => Record<string, unknown>;
  actions: CardAction[];
};
export type CardEvent = {
  from: string;
  type: string;
  name?: string;
  detail?: unknown;
};
export type RunResult = { ok: boolean; error?: string; result?: unknown };

type Registry = {
  stacks: Map<string, ActionCard[]>;
  target: EventTarget;
};
const REG: Registry = ((globalThis as any).__boxelCardActions ??= {
  stacks: new Map(),
  target: new EventTarget(),
});

function changed() {
  REG.target.dispatchEvent(new CustomEvent('change'));
}

// check an action's arguments against what it declared; numbers are clamped
function clean(
  a: CardAction,
  args: Record<string, unknown> = {},
): Record<string, unknown> | string {
  const out: Record<string, unknown> = {};
  for (const [k, p] of Object.entries(a.params ?? {})) {
    const v = args[k];
    if (v == null) continue;
    if (p.type === 'number') {
      let n = Number(v);
      if (!Number.isFinite(n)) return `${k} should be a number`;
      if (p.min != null) n = Math.max(p.min, n);
      if (p.max != null) n = Math.min(p.max, n);
      out[k] = n;
    } else if (p.type === 'boolean') out[k] = v === true || v === 'true';
    else {
      const s = String(v);
      if (p.enum && !p.enum.includes(s))
        return `${k} must be one of ${p.enum.join(', ')}`;
      out[k] = s;
    }
  }
  return out;
}

export const cardActions = {
  // a view joins; the returned function leaves (only its own entry)
  register(card: ActionCard): () => void {
    const stack = REG.stacks.get(card.id) ?? [];
    REG.stacks.set(card.id, [...stack, card]);
    changed();
    return () => {
      const rest = (REG.stacks.get(card.id) ?? []).filter((c) => c !== card);
      if (rest.length) REG.stacks.set(card.id, rest);
      else REG.stacks.delete(card.id);
      changed();
    };
  },
  list(): ActionCard[] {
    return [...REG.stacks.values()].map((s) => s[s.length - 1]).filter(Boolean);
  },
  get(id: string): ActionCard | undefined {
    const s = REG.stacks.get(id);
    return s?.[s.length - 1];
  },
  // how many views of a card are on the page (2: it's open on a canvas and
  // beside it); only the newest one plays, directs and listens
  views(id: string): number {
    return REG.stacks.get(id)?.length ?? 0;
  },
  isLatest(card: ActionCard): boolean {
    return cardActions.get(card.id) === card;
  },
  async run(
    id: string,
    name: string,
    args?: Record<string, unknown>,
  ): Promise<RunResult> {
    const card = cardActions.get(id);
    if (!card) return { ok: false, error: `no card ${id} on the page` };
    const a = card.actions.find((x) => x.name === name);
    if (!a) return { ok: false, error: `${card.title} can't ${name}` };
    const c = clean(a, args);
    if (typeof c === 'string') return { ok: false, error: c };
    try {
      const result = await a.run(c);
      cardActions.emit({ from: id, type: 'action', name, detail: c });
      return { ok: true, result };
    } catch (e: any) {
      return { ok: false, error: e?.message ?? String(e) };
    }
  },
  // the list (or a card's status) changed
  onChange(fn: () => void): () => void {
    const h = () => fn();
    REG.target.addEventListener('change', h);
    return () => REG.target.removeEventListener('change', h);
  },
  // what cards say happened (a band's section, a cue, the song ending)
  emit(e: CardEvent) {
    REG.target.dispatchEvent(new CustomEvent('event', { detail: e }));
  },
  onEvent(fn: (e: CardEvent) => void): () => void {
    const h = (ev: Event) => fn((ev as CustomEvent).detail);
    REG.target.addEventListener('event', h);
    return () => REG.target.removeEventListener('event', h);
  },
  // the actions, described for a language model; handles stand in for ids
  describe(cards: ActionCard[]): string {
    return cards
      .map((c, i) => {
        const acts = c.actions
          .filter((a) => !a.operator)
          .map((a) => {
            const ps = Object.entries(a.params ?? {})
              .map(
                ([k, p]) =>
                  `${k}: ${p.enum ? p.enum.join('|') : p.type}${p.min != null || p.max != null ? ` ${p.min ?? ''}..${p.max ?? ''}` : ''}`,
              )
              .join(', ');
            return `    - ${a.name}(${ps}): ${a.description}`;
          })
          .join('\n');
        const st = c.status?.();
        return `- c${i + 1}: ${c.title} (${c.kind})${st ? `. Now: ${st}` : ''}\n${acts}`;
      })
      .join('\n');
  },
};
