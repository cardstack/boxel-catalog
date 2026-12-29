import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { registerDestructor } from '@ember/destroyable';
import { Button } from '@cardstack/pretui/components/button';
import { Alert } from '@cardstack/pretui/components/alert';
import { AlertDialog } from '@cardstack/pretui/components/alert-dialog';

// A shopper's design on a page: never saved, saved, or saved then changed,
// plus the leave question. Shared by Make your own and the sign style pages.
// `current` is the design's fingerprint now; `write(asNew)` saves it (a new
// design id when asNew) and throws when the save fails.
export class DesignSave {
  @tracked savedHash = '';
  @tracked savedAt: string | null = null;
  @tracked saving = false;
  @tracked savingNew = false;
  @tracked error = '';
  @tracked leaveLink: HTMLAnchorElement | null = null;
  private leaving = false;

  private current: () => string;
  private write: (asNew: boolean) => Promise<void>;

  constructor(current: () => string, write: (asNew: boolean) => Promise<void>) {
    this.current = current;
    this.write = write;
  }

  get isSaved() {
    return !!this.savedHash && this.savedHash === this.current();
  }
  get unsaved() {
    return !!this.savedHash && this.savedHash !== this.current();
  }
  get status() {
    return this.isSaved && this.savedAt ? 'Saved. Find it under Account.' : '';
  }
  reset() {
    this.savedHash = '';
    this.savedAt = null;
    this.error = '';
  }

  save = async (asNew = false) => {
    if (this.saving) return;
    let hash = this.current();
    this.saving = true;
    this.savingNew = asNew === true;
    this.error = '';
    try {
      await this.write(asNew === true);
      this.savedAt = new Date().toISOString();
      this.savedHash = hash;
    } catch (e) {
      // the design stays on the page, so the shopper can try again
      console.error(e);
      this.savedAt = null;
      this.error =
        'Your design was not saved. Check your connection and try again.';
    } finally {
      this.saving = false;
      this.savingNew = false;
    }
  };
  saveAsNew = () => this.save(true);

  // closing or reloading gets the browser's own warning; in-page links ask first
  watch(destroyable: object) {
    globalThis.addEventListener?.('beforeunload', this.warnOnUnload);
    globalThis.document?.addEventListener('click', this.guardLinks, true);
    registerDestructor(destroyable, () => {
      globalThis.removeEventListener?.('beforeunload', this.warnOnUnload);
      globalThis.document?.removeEventListener('click', this.guardLinks, true);
    });
  }
  private warnOnUnload = (e: BeforeUnloadEvent) => {
    if (!this.unsaved || this.leaving) return;
    e.preventDefault();
    e.returnValue = '';
  };
  private guardLinks = (e: MouseEvent) => {
    if (
      !this.unsaved ||
      this.leaving ||
      e.defaultPrevented ||
      e.button !== 0 ||
      e.metaKey ||
      e.ctrlKey ||
      e.shiftKey ||
      e.altKey
    )
      return;
    let a = (e.target as Element | null)?.closest?.(
      'a[href]',
    ) as HTMLAnchorElement | null;
    if (
      !a ||
      a.target === '_blank' ||
      a.hasAttribute('download') ||
      a.getAttribute('href')?.startsWith('#')
    )
      return;
    e.preventDefault();
    e.stopPropagation();
    this.leaveLink = a;
  };
  stay = () => (this.leaveLink = null);
  setLeaveOpen = (open: boolean) => open || this.stay();
  leave = () => {
    let a = this.leaveLink;
    this.leaveLink = null;
    this.leaving = true;
    a?.click();
    // an in-app route change keeps this page alive: guard again shortly after
    setTimeout(() => (this.leaving = false), 2000);
  };
  saveAndLeave = async () => {
    await this.save();
    if (this.isSaved) this.leave();
  };
}

// self-check: saved only while the fingerprint matches what was saved
{
  let now = 'a';
  let s = new DesignSave(
    () => now,
    async () => {},
  );
  console.assert(!s.isSaved && !s.unsaved, 'DesignSave: never saved');
  s.savedHash = 'a';
  now = 'b';
  console.assert(!s.isSaved && s.unsaved, 'DesignSave: changed after save');
}

interface SaveRowSignature {
  Args: { save: DesignSave };
  Element: HTMLParagraphElement;
  Blocks: { default: [] };
}

// "Saved", or "Unsaved changes" with Save changes / Save as a new design, or "Save to my designs"
export class DesignSaveRow extends Component<SaveRowSignature> {
  get s() {
    return this.args.save;
  }
  get changesLabel() {
    return this.s.saving && !this.s.savingNew ? 'Saving…' : 'Save changes';
  }
  get newLabel() {
    return this.s.savingNew ? 'Saving…' : 'Save as a new design';
  }
  save = () => this.s.save();

  <template>
    <p class='save-row' ...attributes>
      {{yield}}
      {{! a visible label while saving, not a bare spinner: the button is too small for @busyLabel }}
      {{#if this.s.isSaved}}
        <span class='saved-mark'>Saved</span>
      {{else if this.s.unsaved}}
        <span class='strong'>Unsaved changes</span>
        <Button
          @appearance='outlined'
          @size='s'
          @disabled={{this.s.saving}}
          aria-busy={{if this.s.saving (if this.s.savingNew 'false' 'true')}}
          {{on 'click' this.save}}
        >{{this.changesLabel}}</Button>
        <Button
          @appearance='outlined'
          @size='s'
          @disabled={{this.s.saving}}
          aria-busy={{if this.s.savingNew 'true'}}
          {{on 'click' this.s.saveAsNew}}
        >{{this.newLabel}}</Button>
      {{else}}
        <Button
          @appearance='outlined'
          @size='s'
          @disabled={{this.s.saving}}
          aria-busy={{if this.s.saving 'true'}}
          {{on 'click' this.save}}
        >{{if this.s.saving 'Saving…' 'Save to my designs'}}</Button>
      {{/if}}
      <span class='sr' role='status'>{{this.s.status}}</span>
    </p>
    {{#if this.s.error}}<Alert @tone='danger' @title={{this.s.error}} />{{/if}}
    <style scoped>
      .save-row {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-xs);
        margin: 0;
        font-size: 0.8125rem;
        color: var(--muted-foreground);
      }
      .strong {
        font-weight: 600;
        color: var(--foreground);
      }
      .saved-mark {
        font-weight: 600;
      }
      .sr {
        position: absolute;
        width: 1px;
        height: 1px;
        overflow: hidden;
        clip-path: inset(50%);
      }
    </style>
  </template>
}

// Asked when a link would leave the page with unsaved changes
export class DesignLeaveDialog extends Component<{
  Args: { save: DesignSave };
}> {
  get open() {
    return !!this.args.save.leaveLink;
  }
  <template>
    <AlertDialog
      @open={{this.open}}
      @onOpenChange={{@save.setLeaveOpen}}
      @title='Save your changes before you leave?'
      @size='s'
    >
      <:default>
        You changed this design since you last saved it.
        {{#if @save.error}}<Alert
            @tone='danger'
            @title={{@save.error}}
          />{{/if}}
      </:default>
      <:footer as |_confirm cancel|>
        <div class='leave-actions'>
          <Button @appearance='outlined' {{on 'click' cancel}}>Stay on this page</Button>
          <Button @appearance='outlined' {{on 'click' @save.leave}}>Leave
            without saving</Button>
          <Button
            @appearance='accent'
            @disabled={{@save.saving}}
            aria-busy={{if @save.saving 'true'}}
            {{on 'click' @save.saveAndLeave}}
          >{{if @save.saving 'Saving…' 'Save and leave'}}</Button>
        </div>
      </:footer>
    </AlertDialog>
    <style scoped>
      .leave-actions {
        display: flex;
        flex-wrap: wrap;
        justify-content: flex-end;
        gap: var(--boxel-sp-xs);
        min-width: 0;
      }
    </style>
  </template>
}
