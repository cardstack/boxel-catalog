import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { action } from '@ember/object';
import { tracked } from '@glimmer/tracking';
import { Component, realmURL, Theme } from '@cardstack/base/card-api';
import {
  codeRef,
  rri,
  type Query,
  searchEntryWireQueryFromQuery,
  type SearchEntryWireQuery,
} from '@cardstack/runtime-common';
import { onClickOutside } from '../blog-defaults';
import { Button, BoxelInput } from '@cardstack/boxel-ui/components';
import { cn, eq, not } from '@cardstack/boxel-ui/helpers';
import { BlogSiteView } from './site-view';
import { BlogAppTemplate } from './admin-template';
import type { BlogApp } from '../blog-app';

// @ts-expect-error import.meta is valid ESM but TS detects .gts as CJS
const here: string = import.meta.url;

export class IsolatedPortal extends Component<typeof BlogApp> {
  get hasLinkedTheme(): boolean {
    return Boolean(this.args.model.cardInfo?.theme);
  }

  get themeSearchQuery(): SearchEntryWireQuery {
    return {
      ...searchEntryWireQueryFromQuery(this.themeQuery),
      realms: this.realmHrefs,
    };
  }
  get libraryPostsSearchQuery(): SearchEntryWireQuery {
    return {
      ...searchEntryWireQueryFromQuery(this.libraryPostsQuery),
      realms: this.realmHrefs,
    };
  }
  @tracked viewMode: 'site' | 'admin' = 'site';
  @tracked drawerOpen = false;
  @tracked searchQuery = '';
  @tracked private _pendingThemeUrl: string | undefined = undefined;

  @action toggleViewMode() {
    this.viewMode = this.viewMode === 'site' ? 'admin' : 'site';
  }

  @action toggleDrawer() {
    this.drawerOpen = !this.drawerOpen;
  }

  @action closeDrawer() {
    this.drawerOpen = false;
  }

  @action maybeCloseDrawer() {
    if (this.drawerOpen) this.drawerOpen = false;
  }

  @action onSearchInput(value: string) {
    this.searchQuery = value;
  }

  get themeQuery(): Query {
    return {
      filter: {
        type: {
          module: rri('@cardstack/base/style-reference'),
          name: 'default',
        },
      },
    };
  }

  private normalizeUrl(u: string | null | undefined): string {
    if (!u) return '';
    return String(u)
      .replace(/\.json$/, '')
      .replace(/\/$/, '');
  }

  get currentThemeUrl(): string {
    if (this._pendingThemeUrl !== undefined) {
      return this.normalizeUrl(this._pendingThemeUrl);
    }
    return this.normalizeUrl(this.args.model.cardInfo?.theme?.id);
  }

  isThemeSelected = (url: string | null | undefined): boolean => {
    return this.normalizeUrl(url) === this.currentThemeUrl;
  };

  // The host saves the card when its theme changes, so there's no save call.
  @action async setTheme(url: string | null) {
    const cardInfo = this.args.model.cardInfo;
    this._pendingThemeUrl = url ?? '';
    if (!url) {
      // A link's type has no null, though null is what clears it.
      if (cardInfo) cardInfo.theme = null as unknown as Theme;
      return;
    }
    const theme = await this.args.context?.store.get(url);
    // A theme picked while this one loaded replaces it.
    if (
      this.isDestroying ||
      this.isDestroyed ||
      this._pendingThemeUrl !== url
    ) {
      return;
    }
    if (!(theme instanceof Theme)) {
      // It didn't load as a theme, so the picker goes back to the linked one.
      this._pendingThemeUrl = undefined;
      return;
    }
    if (cardInfo) cardInfo.theme = theme;
  }

  @action onThemeRadioChange(url: string | null, event: Event) {
    if ((event.target as HTMLInputElement).checked) {
      this.setTheme(url);
    }
  }

  @action onLibraryDragStart(url: string, event: DragEvent) {
    if (event.dataTransfer) {
      event.dataTransfer.setData('text/uri-list', url);
      event.dataTransfer.setData('text/plain', url);
      event.dataTransfer.effectAllowed = 'copyMove';
    }
  }

  get realmHrefs(): string[] {
    const u = this.args.model[realmURL];
    return u ? [u.href] : [];
  }

  get libraryPostsQuery(): Query {
    const on = codeRef(here, '../blog-post', 'BlogPost');
    const sort = [{ on, by: 'publishDate', direction: 'desc' as const }];
    // Only this blog's posts: the ones whose `blog` field links to it.
    const ownPosts = { on, eq: { 'blog.id': this.args.model.id ?? null } };
    const q = this.searchQuery.trim();
    if (!q) {
      return { filter: ownPosts, sort };
    }
    return {
      filter: {
        every: [
          ownPosts,
          {
            any: [{ matches: q }, { contains: { cardTitle: q } }],
          },
        ],
      },
      sort,
    };
  }

  <template>
    <div
      class={{cn
        'portal'
        portal--admin=(eq this.viewMode 'admin')
        blog-default-theme=(not this.hasLinkedTheme)
      }}
    >
      <aside
        class='drawer {{if this.drawerOpen "is-open"}}'
        {{onClickOutside this.maybeCloseDrawer}}
      >
        <Button
          @size='auto'
          @kind='text-only'
          class='drawer-toggle'
          {{on 'click' this.toggleDrawer}}
          aria-label={{if this.drawerOpen 'Close library' 'Open library'}}
          aria-expanded='{{if this.drawerOpen "true" "false"}}'
        >
          {{#if this.drawerOpen}}✕{{else}}☰{{/if}}
        </Button>

        <div class='drawer-content'>
          <Button
            @size='auto'
            @kind='text-only'
            class='view-toggle'
            {{on 'click' this.toggleViewMode}}
          >
            {{#if (eq this.viewMode 'site')}}
              View admin
            {{else}}
              View site
            {{/if}}
          </Button>

          <section class='lib-section theme-section' aria-label='Theme picker'>
            <h3 class='lib-section-label'>Theme</h3>
            <p class='lib-section-hint'>Applies to the whole site and to any
              post that doesn't define its own.</p>
            <div class='theme-list' role='radiogroup' aria-label='Site theme'>
              <label
                class='theme-row theme-row--inherit
                  {{if (this.isThemeSelected "") "is-selected"}}'
              >
                <input
                  type='radio'
                  name='blog-site-theme'
                  class='theme-radio'
                  checked={{this.isThemeSelected ''}}
                  {{on 'change' (fn this.onThemeRadioChange null)}}
                />
                <span class='theme-row__text'>
                  <span class='theme-row__name'>No theme</span>
                  <span class='theme-row__desc'>Use built-in defaults</span>
                </span>
              </label>
              {{#let (component @context.searchResultsComponent) as |Search|}}
                <Search
                  @query={{this.themeSearchQuery}}
                  @displayContainer={{false}}
                  as |results|
                >
                  {{#each results.entries key='id' as |card|}}
                    <label
                      class='theme-row
                        {{if (this.isThemeSelected card.id) "is-selected"}}'
                    >
                      <input
                        type='radio'
                        name='blog-site-theme'
                        class='theme-radio'
                        checked={{this.isThemeSelected card.id}}
                        {{on 'change' (fn this.onThemeRadioChange card.id)}}
                      />
                      <span class='theme-preview'>
                        <card.component class='framed-card' />
                      </span>
                    </label>
                  {{else}}
                    {{#if results.isLoading}}
                      <div class='theme-loading'>Loading themes…</div>
                    {{/if}}
                  {{/each}}
                </Search>
              {{/let}}
            </div>
          </section>

          <section class='lib-section' aria-label='Post library'>
            <h3 class='lib-section-label'>All posts</h3>
            <p class='lib-section-hint'>Drag a card to place it</p>
            <BoxelInput
              @type='search'
              class='lib-search'
              aria-label='Search posts'
              @placeholder='Search posts…'
              @value={{this.searchQuery}}
              @onInput={{this.onSearchInput}}
            />
            <@context.searchResultsComponent
              @query={{this.libraryPostsSearchQuery}}
              @displayContainer={{false}}
              as |results|
            >
              {{#if results.entries.length}}
                <div class='lib-list'>
                  {{#each results.entries key='id' as |card|}}
                    <div
                      class='lib-card'
                      draggable='true'
                      {{on 'dragstart' (fn this.onLibraryDragStart card.id)}}
                      title='Drag {{card.id}}'
                    >
                      <card.component class='framed-card' />
                    </div>
                  {{/each}}
                </div>
              {{else if results.isLoading}}
                <div class='lib-loading'>Loading posts…</div>
              {{else}}
                <div class='lib-loading'>No posts found{{if
                    this.searchQuery
                    ' for this search'
                    ' — create one from Admin mode'
                  }}.</div>
              {{/if}}
            </@context.searchResultsComponent>
          </section>
        </div>
      </aside>

      <main class='portal-main'>
        {{#if (eq this.viewMode 'site')}}
          {{! @glint-expect-error sub-component reuses BlogApp Component sig but isn't a format-template, so it lacks fieldName }}
          <BlogSiteView
            @model={{@model}}
            @fields={{@fields}}
            @set={{@set}}
            @context={{@context}}
          />
        {{else}}
          {{! @glint-expect-error sub-component reuses BlogApp Component sig but isn't a format-template, so it lacks fieldName }}
          <BlogAppTemplate
            @model={{@model}}
            @fields={{@fields}}
            @set={{@set}}
            @context={{@context}}
            @createCard={{@createCard}}
          />
        {{/if}}
      </main>
    </div>
    <style scoped>
      /* Drawer floats over the page; no layout impact on .portal-main. */
      /* Text color when no theme is linked; a linked theme omits this class. */
      .blog-default-theme {
        color: var(--card-foreground);
      }

      .portal {
        position: relative;
        min-height: 100%;
        background-color: var(--card);
        color: var(--foreground);
      }
      .drawer {
        position: absolute;
        top: 0;
        left: 0;
        height: 100%;
        z-index: 200;
        width: 4rem;
        pointer-events: none;
      }
      .drawer.is-open {
        width: 20rem;
      }
      .drawer > * {
        pointer-events: auto;
      }
      /* The blog's masthead clears this button's inset and size
         (.site-header in site-view.gts). Change both together. */
      .drawer-toggle {
        position: sticky;
        top: 0.75rem;
        margin: 0.75rem;
        width: 2.5rem;
        height: 2.5rem;
        display: grid;
        place-items: center;
        background-color: var(--card);
        color: var(--card-foreground);
        border: none;
        border-radius: 50%;
        cursor: pointer;
        font-size: 1rem;
        box-shadow: 0 1px 3px
          color-mix(in oklch, var(--shadow-color) 18%, transparent);
        transition:
          background-color 0.15s,
          transform 0.1s;
      }
      .drawer-toggle:hover {
        background-color: var(--card);
        color: var(--card-foreground);
      }
      .drawer-toggle:active {
        transform: scale(0.94);
      }
      .drawer-content {
        display: none;
        position: sticky;
        top: 4rem;
        margin: 0 0.75rem 0.75rem;
        padding: var(--boxel-sp);
        flex-direction: column;
        gap: var(--boxel-sp);
        background-color: var(--card);
        color: var(--card-foreground);
        border: 1px solid var(--border);
        border-radius: 0.75rem;
        box-shadow: 0 8px 24px
          color-mix(in oklch, var(--shadow-color) 8%, transparent);
        max-height: calc(100vh - 5rem);
        overflow-y: auto;
      }
      .drawer.is-open .drawer-content {
        display: flex;
      }
      .portal-main {
        min-width: 0;
      }
      /* The admin layout fills the card and scrolls its own panes. */
      .portal--admin,
      .portal--admin .portal-main {
        height: 100%;
      }
      .view-toggle {
        display: inline-flex;
        align-items: center;
        justify-content: center;
        gap: 0.375rem;
        padding: 0.5625rem 1rem;
        background-color: var(--card);
        color: var(--card-foreground);
        border: none;
        border-radius: 62.4375rem;
        cursor: pointer;
        font:
          600 0.75rem/1 system-ui,
          -apple-system,
          sans-serif;
        letter-spacing: 0.5px;
        text-transform: uppercase;
        box-shadow: 0 1px 3px
          color-mix(in oklch, var(--shadow-color) 15%, transparent);
        transition:
          background-color 0.15s,
          transform 0.1s;
      }
      .view-toggle:hover {
        background-color: var(--card);
        color: var(--card-foreground);
      }
      .view-toggle:active {
        transform: scale(0.97);
      }

      .lib-section {
        display: flex;
        flex-direction: column;
        gap: 0.5rem;
      }
      .lib-section-label {
        font-size: 0.7rem;
        font-weight: 700;
        line-height: normal;
        letter-spacing: 0.15em;
        text-transform: uppercase;
        color: var(--foreground);
        margin: 0;
      }
      .lib-section-hint {
        margin: 0;
        font-size: 0.75rem;
        font-weight: 400;
        line-height: normal;
        color: var(--subtle-foreground);
      }

      .theme-section {
        padding-bottom: 0.75rem;
        border-bottom: 1px solid var(--boxel-300);
        margin-bottom: 0.25rem;
      }
      .theme-list {
        display: flex;
        flex-direction: column;
        gap: 0.5rem;
        margin-top: 0.25rem;
      }
      .theme-row {
        display: flex;
        align-items: center;
        gap: 0.625rem;
        padding: 0.5rem;
        background-color: var(--card);
        color: var(--card-foreground);
        border: 2px solid var(--boxel-300);
        border-radius: 0.625rem;
        cursor: pointer;
        transition:
          border-color 0.15s,
          box-shadow 0.15s;
      }
      .theme-row:hover {
        border-color: var(--boxel-500);
        box-shadow: 0 2px 8px
          color-mix(in oklch, var(--shadow-color) 6%, transparent);
      }
      .theme-row.is-selected {
        border-color: var(--primary);
        box-shadow: 0 0 0 2px
          color-mix(in oklch, var(--primary) 18%, transparent);
      }
      .theme-radio {
        flex-shrink: 0;
        width: 1.125rem;
        height: 1.125rem;
        margin: 0;
        accent-color: var(--primary);
        cursor: pointer;
      }
      .theme-preview {
        --_blog-portal-frame-radius: var(--boxel-border-radius-sm);
        flex: 1;
        min-width: 0;
        height: 6.875rem;
        border-radius: var(--_blog-portal-frame-radius);
        overflow: hidden;
        background-color: var(--card);
        color: var(--card-foreground);
        pointer-events: none;
        user-select: none;
      }
      .theme-preview :deep(*) {
        pointer-events: none !important;
      }
      .theme-row--inherit {
        padding: 0.75rem;
      }
      .theme-row__text {
        display: flex;
        flex-direction: column;
        gap: 2px;
      }
      .theme-row__name {
        font-size: 0.75rem;
        font-weight: 700;
        line-height: 1.2;
        color: var(--foreground);
      }
      .theme-row__desc {
        font-size: 0.6875rem;
        font-weight: 400;
        line-height: 1.3;
        color: var(--boxel-500);
      }
      .theme-loading {
        padding: 0.75rem;
        font-size: 0.6875rem;
        font-weight: 400;
        line-height: normal;
        color: var(--boxel-500);
        text-align: center;
      }
      .lib-loading {
        font-size: 0.75rem;
        font-weight: 600;
        line-height: 1;
        color: var(--boxel-500);
        padding: 0.5rem 0;
      }
      .lib-search {
        width: 100%;
        padding: 0.5rem 0.75rem;
        border: 1px solid var(--border);
        border-radius: 0.5rem;
        font-size: 0.9rem;
        font-weight: 500;
        line-height: 1;
        outline: none;
        transition: border-color 0.15s;
        box-sizing: border-box;
        background-color: var(--card);
        color: var(--foreground);
      }
      .lib-search:focus {
        border-color: var(--primary);
      }
      .lib-search::placeholder {
        color: var(--subtle-foreground);
      }
      .lib-list {
        display: flex;
        flex-direction: column;
        gap: 0.5rem;
      }
      .lib-card {
        --_blog-portal-frame-radius: var(--boxel-border-radius);
        height: 4.75rem;
        border-radius: var(--_blog-portal-frame-radius);
        overflow: hidden;
        box-shadow: var(--shadow-xs);
        cursor: grab;
        background-color: var(--card);
        color: var(--card-foreground);
        transition:
          box-shadow 0.15s,
          transform 0.08s;
      }
      /* A listed card's own container takes its frame's corner. */
      .framed-card {
        border-radius: var(--_blog-portal-frame-radius);
      }
      .lib-card:hover {
        box-shadow: var(--shadow-md);
      }
      .lib-card:active {
        cursor: grabbing;
        transform: scale(0.98);
      }
    </style>
  </template>
}
