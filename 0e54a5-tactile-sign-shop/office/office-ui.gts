import type { TemplateOnlyComponent } from '@ember/component/template-only';
import Component from '@glimmer/component';
import type { Format } from '@cardstack/base/card-api';
import { on } from '@ember/modifier';
import { eq } from '@cardstack/boxel-ui/helpers';
import { Stat } from '@cardstack/pretui/components/stat';
import { Chip } from '@cardstack/pretui/components/chip';
import { Panel as PretPanel } from '@cardstack/pretui/components/panel';
import { KeyValue } from '@cardstack/pretui/components/key-value';
import { SwatchChip } from '@cardstack/pretui/components/swatch-chip';
import { ORDER_STEPS, stepOf } from '../ada/order-status';

// The back office's shared page parts: office-home and orders build their
// pages from these, so the look lives in one place.

export type StatusTone = 'ok' | 'warn' | 'bad' | 'off';
export interface OfficeStat {
  label: string;
  tone: 'neutral' | 'info' | 'success' | 'warning' | 'danger';
  value: number | string;
  hint: string;
  roll?: boolean;
}

// @fill: the page takes the card's height and its one child (a Sidebar with
// @scroll='content') fills it, so the rail stays put while the content scrolls.
export const OfficePage: TemplateOnlyComponent<{
  Args: { fill?: boolean };
  Element: HTMLElement;
  Blocks: { default: [] };
}> = <template>
  <article
    class='office-page {{if @fill "fill"}}'
    ...attributes
  >{{yield}}</article>
  <style scoped>
    .office-page {
      container-type: inline-size;
      min-height: 100%;
      box-sizing: border-box;
      display: flex;
      flex-direction: column;
      gap: var(--boxel-sp-xs);
      padding: var(--boxel-sp-lg) var(--boxel-sp-sm);
      background-color: var(--muted);
      color: var(--foreground);
      font-size: var(--boxel-font-size-sm);
    }
    .fill {
      display: grid;
      grid-template-rows: minmax(0, 1fr);
      height: 100%;
      min-height: 0;
      padding: 0;
      /* the rail is a white panel against the grey content canvas */
      --pretui-sidebar-bg: var(--card);
    }
  </style>
</template>;

// Hand-written: Pret UI has the eyebrow voice only as a class inside its own
// components, no standalone Eyebrow component.
export const Eyebrow: TemplateOnlyComponent<{
  Element: HTMLSpanElement;
  Blocks: { default: [] };
}> = <template>
  <span class='eyebrow' ...attributes>{{yield}}</span>
  <style scoped>
    .eyebrow {
      font-family: var(--font-mono);
      font-size: var(--boxel-eyebrow-font-size);
      font-weight: var(--boxel-eyebrow-font-weight);
      line-height: var(--boxel-eyebrow-line-height);
      letter-spacing: var(--boxel-eyebrow-letter-spacing);
      text-transform: uppercase;
      color: var(--muted-foreground);
    }
  </style>
</template>;

export const PageHead: TemplateOnlyComponent<{
  Args: { eyebrow: string; title?: string };
  Blocks: { default: [] };
}> = <template>
  <header class='page-head'>
    <Eyebrow>{{@eyebrow}}</Eyebrow>
    <h1>{{@title}}</h1>
    <p>{{yield}}</p>
  </header>
  <style scoped>
    h1::before {
      content: '';
      display: block;
      width: 2.5rem;
      height: 0.1875rem;
      margin: var(--boxel-sp-4xs) 0 var(--boxel-sp-2xs);
      border-radius: var(--boxel-border-radius-xs);
      background-color: var(--info);
    }
    p {
      margin-top: var(--boxel-sp-4xs);
      color: var(--muted-foreground);
    }
  </style>
</template>;

// A dot and a word: the back office never shows status as a pill, so a
// plain Chip (no frame) in the tone the status means.
const CHIP_TONE: Record<string, 'success' | 'warning' | 'danger' | 'neutral'> =
  { ok: 'success', warn: 'warning', bad: 'danger', off: 'neutral' };
const chipTone = (tone: string) => CHIP_TONE[tone] ?? 'neutral';

// plain text by default; 'soft' adds a tinted pill, for a status staff have to act on
export const Status: TemplateOnlyComponent<{
  Args: { tone: StatusTone | string; appearance?: 'plain' | 'soft' };
  Element: HTMLSpanElement;
  Blocks: { default: [] };
}> = <template>
  <Chip
    class='status'
    @tone={{chipTone @tone}}
    @appearance={{if @appearance @appearance 'plain'}}
    ...attributes
  >{{yield}}</Chip>
  <style scoped>
    .status {
      min-width: 0;
    }
  </style>
</template>;

export const StatusLine: TemplateOnlyComponent<{
  Args: { label: string };
  Blocks: { default: [] };
}> = <template>
  <div class='status-line'>
    <Eyebrow>{{@label}}</Eyebrow>
    {{yield}}
  </div>
  <style scoped>
    .status-line {
      display: flex;
      flex-wrap: wrap;
      align-items: center;
      gap: var(--boxel-sp-4xs) var(--boxel-sp-lg);
      min-height: 2.5rem;
      border-block: 1px solid var(--border);
    }
  </style>
</template>;

export const StatGrid: TemplateOnlyComponent<{
  Args: { stats: OfficeStat[] };
}> = <template>
  <ul class='stats'>
    {{#each @stats as |s|}}
      <li class='stat'><Stat
          @label={{s.label}}
          @tone={{s.tone}}
          @value={{s.value}}
          @roll={{if (eq s.roll false) false true}}
          @hint={{s.hint}}
        /></li>
    {{/each}}
  </ul>
  <style scoped>
    .stats {
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(9rem, 1fr));
      gap: var(--boxel-sp-2xs);
      margin: 0;
      padding: 0;
      list-style: none;
    }
    .stat {
      display: grid;
      padding: var(--boxel-sp-2xs) var(--boxel-sp-sm);
      border: 1px solid var(--border);
      border-radius: var(--radius);
      background-color: var(--card);
      color: var(--card-foreground);
    }
  </style>
</template>;

export const Split: TemplateOnlyComponent<{ Blocks: { default: [] } }> =
  <template>
    <div class='split'>{{yield}}</div>
    <style scoped>
      .split {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(min(100%, 24rem), 1fr));
        gap: var(--boxel-sp-xs);
        align-items: start;
      }
    </style>
  </template>;

export const Panel: TemplateOnlyComponent<{
  Args: { title: string; meta?: string };
  Blocks: { default: [] };
}> = <template>
  <PretPanel class='panel' @variant='inspector' aria-label={{@title}}>
    <:header><div class='panel-head'><h2>{{@title}}</h2>{{#if @meta}}<span
            class='meta'
          >{{@meta}}</span>{{/if}}</div></:header>
    <:default>{{yield}}</:default>
  </PretPanel>
  <style scoped>
    .panel {
      min-width: 0;
    }
    .panel-head {
      display: flex;
      gap: var(--boxel-sp-2xs);
      align-items: baseline;
    }
    .panel h2 {
      font-size: var(--boxel-font-size-sm);
      font-weight: 800;
    }
    .meta {
      color: var(--muted-foreground);
      font-size: var(--boxel-font-size-xs);
    }
  </style>
</template>;
// A record's key and value rows, the same on every record page: the key in
// the eyebrow voice, the value beside it, and an optional note at the row's end
// (a status when it has a tone, else quiet text).
export interface Fact {
  key: string;
  value: string;
  mono?: boolean;
  note?: string;
  tone?: StatusTone;
  swatches?: string[];
}
export const Facts: TemplateOnlyComponent<{
  Args: { items: Fact[] };
  Element: HTMLDListElement;
}> = <template>
  <KeyValue
    class='facts'
    @items={{@items}}
    @labelStyle='eyebrow'
    @divided={{true}}
    ...attributes
  >
    <:value as |f|>
      <span class='fact'>
        {{#if f.swatches}}
          <span class='swatches'>{{#each f.swatches as |c|}}<SwatchChip
                @color={{c}}
                @shape='square'
              /><span class='mono'>{{c}}</span>{{/each}}</span>
        {{else}}
          <span class='fact-value {{if f.mono "mono"}}'>{{f.value}}</span>
        {{/if}}
        {{#if f.note}}{{#if f.tone}}<Status
              @tone={{f.tone}}
            >{{f.note}}</Status>{{else}}<span
              class='note'
            >{{f.note}}</span>{{/if}}{{/if}}
      </span>
    </:value>
  </KeyValue>
  <style scoped>
    .facts {
      padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
    }
    .fact {
      display: flex;
      flex-wrap: wrap;
      align-items: center;
      justify-content: space-between;
      gap: var(--boxel-sp-4xs) var(--boxel-sp-sm);
      min-width: 0;
    }
    .fact-value {
      min-width: 0;
      overflow-wrap: anywhere;
    }
    .swatches {
      display: inline-flex;
      flex-wrap: wrap;
      align-items: center;
      gap: var(--boxel-sp-3xs);
    }
    .mono {
      font-family: var(--font-mono);
      font-size: var(--boxel-font-size-xs);
      font-variant-numeric: tabular-nums;
    }
    .note {
      color: var(--muted-foreground);
      font-size: var(--boxel-font-size-xs);
    }
  </style>
</template>;

// The sign's picture on its muted stage: the shop's own drawing of the design,
// so a sign looks the same on every page.
export const SignStage: TemplateOnlyComponent<{
  Args: { src: string; alt: string };
  Element: HTMLDivElement;
}> = <template>
  <div class='sign-stage' ...attributes>{{#if @src}}<img
        class='sign-img'
        src={{@src}}
        alt={{@alt}}
      />{{/if}}</div>
  <style scoped>
    .sign-stage {
      display: grid;
      place-items: center;
      min-height: 11rem;
      padding: var(--boxel-sp) var(--boxel-sp-sm);
      background-color: var(--muted);
    }
    .sign-img {
      display: block;
      width: 100%;
      max-height: 18rem;
      object-fit: contain;
    }
  </style>
</template>;

// Opens a record in the host's stack on a plain click; a modified or middle
// click (or no host) stays a normal link.
export function openCard(
  viewCard: ((card: URL, format: Format) => void) | undefined,
  href: string,
  e: Event,
) {
  let event = e as MouseEvent;
  if (
    !viewCard ||
    !href ||
    event.metaKey ||
    event.ctrlKey ||
    event.shiftKey ||
    event.altKey ||
    event.button !== 0
  )
    return;
  event.preventDefault();
  viewCard(new URL(href), 'isolated');
}

// A record's name as a link whose hit area stretches over its whole row (the
// nearest positioned ancestor: the row sets `position: relative`). Controls in
// the row go inside RowAction so they sit above the stretched area.
export class RowLink extends Component<{
  Args: { href: string; viewCard?: (card: URL, format: Format) => void };
  Element: HTMLAnchorElement;
  Blocks: { default: [] };
}> {
  open = (event: Event) => openCard(this.args.viewCard, this.args.href, event);
  <template>
    <a
      class='row-link'
      href={{@href}}
      {{on 'click' this.open}}
      ...attributes
    >{{yield}}</a>
    <style scoped>
      .row-link {
        color: inherit;
        font-weight: 600;
        text-decoration: underline;
        text-decoration-color: var(--border);
        text-underline-offset: 0.2em;
      }
      .row-link::after {
        content: '';
        position: absolute;
        inset: 0;
      }
      .row-link:focus-visible {
        outline: none;
      }
      .row-link:focus-visible::after {
        outline: 2px solid var(--ring);
        outline-offset: -2px;
      }
      @media (hover: hover) {
        .row-link:hover {
          text-decoration-color: currentColor;
        }
        .row-link:hover::after {
          background-color: color-mix(
            in oklab,
            var(--foreground) 5%,
            transparent
          );
        }
      }
    </style>
  </template>
}

export const RowAction: TemplateOnlyComponent<{
  Element: HTMLSpanElement;
  Blocks: { default: [] };
}> = <template>
  <span class='row-action' ...attributes>{{yield}}</span>
  <style scoped>
    .row-action {
      position: relative;
      z-index: 1;
    }
  </style>
</template>;

// An order's step as a dot and its name, from the shop's own step list.
// shipped is done; proof ready waits on the shopper; the rest wait on staff.
const STEP_TONE: Record<string, StatusTone> = {
  shipped: 'ok',
  'proof ready': 'warn',
};
export const stepLabel = (status: string | null | undefined) =>
  ORDER_STEPS[stepOf(status || 'paid')].label;
export const stepTone = (status: string | null | undefined): StatusTone =>
  STEP_TONE[status || 'paid'] ?? 'off';

export const StepStatus: TemplateOnlyComponent<{
  Args: { status: string | null | undefined };
  Element: HTMLSpanElement;
}> = <template>
  <Status @tone={{stepTone @status}} ...attributes><span
      class='step-name'
    >{{stepLabel @status}}</span></Status>
  <style scoped>
    .step-name {
      min-width: 0;
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
    }
  </style>
</template>;
