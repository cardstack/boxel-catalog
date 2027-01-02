// Ghostwriter: a card that re-renders as its code changes.
//
//   <LiveCard @source= @moduleURL= @cardName= @like= @quiet= />
//
// Compiles the code in the browser, with the same packages Boxel compiles
// card code with, and draws the result. Nothing is written to a workspace and
// the card drawn is never saved. Code that doesn't compile (half a line, a
// missing bracket), or that crashes as it's drawn, leaves the last working
// version on screen.
import GlimmerComponent from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { modifier } from 'ember-modifier';
import { isCardDef } from '@cardstack/runtime-common';
import type { Loader } from '@cardstack/runtime-common';
import type { CardDef } from '@cardstack/base/card-api';
import type { ComponentLike } from '@glint/template';

// @ts-ignore tsc checks realm modules as CommonJS and rejects import.meta
const loader = (): Loader => import.meta.loader;

// ponytail: pinned by hand to the versions boxel's pnpm-lock.yaml has; move
// them when boxel moves, or drop this once the host offers cards a compiler
const PACKAGES = {
  babel: '@babel/standalone@7.29.7',
  contentTag: 'content-tag@4.2.0/standalone',
  templates: 'babel-plugin-ember-template-compilation@2.4.1/browser',
  templateCompiler: 'ember-source@6.10.1/ember-template-compiler/index.js',
  decorators: 'decorator-transforms@2.4.0',
  scopedCSS: 'glimmer-scoped-css@0.9.0/ast-transform',
};
// a plain browser import: the realm's loader only takes modules a realm serves
const importUrl = new Function('u', 'return import(u)') as (
  u: string,
) => Promise<any>;

type Compile = (source: string) => string;
let compiler: Promise<Compile> | undefined;
/** For tests: compile with `fn` until the returned function is called. */
export function compileWith(fn: Compile) {
  const before = compiler;
  compiler = Promise.resolve(fn);
  return () => {
    compiler = before;
  };
}
// a parse error, in a reader's words
function explain(e: any) {
  const text = String(e?.message ?? e).split('\n')[0];
  // the template compiler counts lines from the start of the template
  if (/Parse error on line \d+/.test(text))
    return 'The template doesn’t compile yet.';
  const line = /(?:Parse Error at \S*?:|\()(\d+):\d+/.exec(text)?.[1];
  return line ? `Line ${line} doesn’t compile yet.` : text;
}

// fetched the first time a live card is shown, then shared by all of them
function loadCompiler(): Promise<Compile> {
  compiler ??= Promise.all(
    Object.values(PACKAGES).map((p) => importUrl(`https://esm.sh/${p}`)),
  ).then(
    ([babel, contentTag, templates, templateCompiler, decorators, css]) => {
      const Babel = babel.default ?? babel;
      const plugins = [
        ['transform-typescript', { allowDeclareFields: true }],
        [decorators.default],
        [
          templates.default,
          {
            compiler: templateCompiler.default ?? templateCompiler,
            transforms: [css.generateScopedCSSPlugin({ noGlobal: true })],
          },
        ],
        importMetaPlugin,
        'transform-modules-commonjs',
      ];
      return (source: string) =>
        Babel.transform(
          new contentTag.Preprocessor().process(source, {
            filename: 'card.gts',
          }).code,
          {
            filename: 'card.gts',
            highlightCode: false,
            comments: false,
            plugins,
          },
        ).code as string;
    },
  );
  // a failed download is tried again next time, not remembered
  compiler.catch(() => (compiler = undefined));
  return compiler;
}

// `import.meta` and `import()` only work in a real module; point them at the
// `meta` the compiled function is given
function importMetaPlugin({ types: t }: any) {
  return {
    visitor: {
      MetaProperty(path: any) {
        path.replaceWith(t.identifier('__meta'));
      },
      CallExpression(path: any) {
        if (path.node.callee.type === 'Import')
          path.node.callee = t.memberExpression(
            t.identifier('__meta'),
            t.identifier('import'),
          );
      },
    },
  };
}

interface LiveModule {
  Card: typeof CardDef | undefined;
  name: string;
  exports: Record<string, any>;
}

export async function runCardCode(
  source: string,
  moduleURL: string,
  cardName: string,
): Promise<LiveModule> {
  const code = (await loadCompiler())(source);
  const resolve = (spec: string) =>
    /^\.{0,2}\//.test(spec)
      ? /^https?:/.test(moduleURL)
        ? new URL(spec, moduleURL).href
        : new URL(spec, `https://prefix.invalid/${moduleURL}`).pathname.slice(1)
      : spec;
  const load = (spec: string) => loader().import<any>(resolve(spec));
  const modules = new Map<string, any>();
  // scoped styles are imports too; the loader puts them on the page, as it
  // does for every card
  const specs = [...code.matchAll(/\brequire\("([^"]+)"\)/g)].map((m) => m[1]);
  // the text can name a module the code never asks for, as in a string, so one
  // that won't load only matters once it's required
  const failed = new Map<string, unknown>();
  await Promise.all(
    [...new Set(specs)].map(async (spec) => {
      try {
        modules.set(spec, await load(spec));
      } catch (e) {
        failed.set(spec, e);
      }
    }),
  );
  const exports: Record<string, any> = {};
  // interop: a default import reads `.default` only from a marked module
  const require = (spec: string) => {
    if (failed.has(spec)) throw failed.get(spec);
    const m = modules.get(spec);
    return m && 'default' in m && !m.__esModule
      ? new Proxy(m, {
          get: (o, k) => (k === '__esModule' ? true : Reflect.get(o, k)),
        })
      : m;
  };
  new Function('require', 'exports', '__meta', code)(require, exports, {
    url: moduleURL,
    loader: loader(),
    import: load,
  });
  const cards = Object.entries(exports).filter(([, v]) => isCardDef(v));
  const [name, Card] = cards.find(([k]) => k === cardName) ??
    cards.at(-1) ?? ['', undefined];
  return { Card, name, exports };
}

interface Wanted {
  source: string;
  moduleURL?: string;
  cardName?: string;
  like?: CardDef | null;
}

type Drawable = ComponentLike<{ Args: { format: string } }>;
let nextId = 0;

interface Signature {
  Args: {
    source: string;
    // where the code lives, so its relative imports resolve
    moduleURL?: string;
    // which exported card to draw; blank draws the last one
    cardName?: string;
    // a saved card of this type, to fill the live one with the same values
    like?: CardDef | null;
    // leave out what's wrong, while the code is typing itself
    quiet?: boolean;
  };
  Element: HTMLDivElement;
}

export class LiveCard extends GlimmerComponent<Signature> {
  @tracked private card: Drawable | null = null;
  // the last version that was drawn to the end
  private good: Drawable | null = null;
  @tracked private problem = '';
  @tracked private busy = true;
  // the live module's address, so the card's values can be read back into it
  private address = `https://ghostwriter.invalid/live-${++nextId}`;
  private wanted: Wanted | null = null;
  private running = false;

  // one compile at a time; anything typed meanwhile is picked up after it
  watch = modifier((_el: HTMLElement) => {
    // read here, so a change to any of them draws the card again
    const { source, moduleURL, cardName, like } = this.args;
    this.wanted = { source, moduleURL, cardName, like };
    if (!this.running) void this.run();
  });

  private async run() {
    this.running = true;
    await Promise.resolve();
    while (this.wanted !== null && !this.isDestroying) {
      const wanted = this.wanted;
      this.wanted = null;
      try {
        await this.update(wanted);
      } catch (e: any) {
        if (!this.isDestroying) this.problem = explain(e);
      }
      if (this.isDestroying) return;
      this.busy = false;
      // let the page draw and take input between versions
      await new Promise((r) => setTimeout(r, 120));
    }
    this.running = false;
  }

  private async update({ source, moduleURL, cardName, like }: Wanted) {
    if (!source.trim()) {
      this.card = this.good = null;
      this.problem = '';
      return;
    }
    const made = await runCardCode(
      source,
      moduleURL ?? this.address,
      cardName ?? '',
    );
    if (!made.Card) throw new Error('This code doesn’t export a card yet.');
    const instance = await this.instantiate(made, like);
    if (this.isDestroying) return;
    const api = await loader().import<any>('@cardstack/base/card-api');
    await this.draw(api.getComponent(instance));
  }

  // on the page after the card, so it only runs if the card drew to the end
  drawn = modifier((_el: HTMLElement, [card]: [Drawable]) => {
    this.good = card;
    this.settled?.();
  });
  private settled: (() => void) | undefined;
  // swap the new version in; if it crashes, put the last good one back
  private async draw(next: Drawable) {
    const last = this.good;
    let crash = '';
    const failed = (e: ErrorEvent | PromiseRejectionEvent) => {
      crash ||= String(
        ('reason' in e ? (e.reason?.message ?? e.reason) : e.message) ?? '',
      );
      setTimeout(() => this.settled?.());
    };
    window.addEventListener('error', failed);
    window.addEventListener('unhandledrejection', failed);
    await new Promise<void>((done) => {
      this.settled = done;
      // neither drawn nor failed: don't wait for ever
      setTimeout(done, 3000);
      this.card = next;
    });
    window.removeEventListener('error', failed);
    window.removeEventListener('unhandledrejection', failed);
    if (this.isDestroying) return;
    if (this.good === next) {
      this.problem = '';
      return;
    }
    this.card = last;
    throw new Error(
      `It crashed: ${crash.replace(/^Uncaught (Error: )?/, '') || 'the card never drew'}`,
    );
  }

  // the edited type, holding the values the linked card has
  private async instantiate(
    { Card, name, exports }: LiveModule,
    like: CardDef | null | undefined,
  ) {
    if (!like) return new (Card as any)();
    const api = await loader().import<any>('@cardstack/base/card-api');
    loader().shimModule(this.address, exports);
    const doc = api.serializeCard(like);
    const { id, ...data } = doc.data;
    data.meta = { adoptsFrom: { module: this.address, name } };
    return api.createFromSerialized(data, { data }, id);
  }

  get showsProblem() {
    return !!this.problem && !this.args.quiet;
  }

  <template>
    <div class='live' {{this.watch}} ...attributes>
      <div class='stage' data-ots-live>
        {{#if this.card}}
          <this.card @format='isolated' />
          <span hidden {{this.drawn this.card}}></span>
        {{else}}
          <p class='empty'>{{if
              this.busy
              'Getting the compiler ready…'
              'The card appears here as soon as the code compiles.'
            }}</p>
        {{/if}}
      </div>
      {{#if this.showsProblem}}
        <p class='problem' role='status' data-ots-problem>{{this.problem}}</p>
      {{/if}}
    </div>
    <style scoped>
      .live {
        height: 100%;
        display: grid;
        grid-template-rows: minmax(0, 1fr) auto;
      }
      .stage {
        overflow: auto;
      }
      .empty {
        height: 100%;
        display: grid;
        place-items: center;
        padding: var(--boxel-sp-lg);
        text-align: center;
      }
      .problem {
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
        font-size: var(--boxel-font-size-xs);
      }
    </style>
  </template>
}
