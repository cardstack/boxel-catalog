import { modifier } from 'ember-modifier';

// Lets a published storefront page scroll as the document, so phone browsers
// collapse their address bar. Only acts under host mode (.host-mode-card).
// shortcut: reaches into host DOM to undo its fixed-height scroller, until CS-13688 lands; remove then.
const PROPS = ['overflow', 'height', 'max-height', 'scrollbar-gutter'] as const;

// When the host moves to another page without a page load, the new page sets
// these styles before the old page is torn down. So the styles are put back
// only when the last page using them goes, or the old page's teardown would
// lock the new page's scroll.
let active = 0;
const saved = new Map<HTMLElement, string[]>();

export const DocumentScroll = modifier((element: HTMLElement) => {
  if (!element.closest('.host-mode-card')) return;
  active++;
  for (let el = element.parentElement; el; el = el.parentElement) {
    if (!saved.has(el))
      saved.set(
        el,
        PROPS.map(
          (p) =>
            el!.style.getPropertyValue(p) +
            '|' +
            el!.style.getPropertyPriority(p),
        ),
      );
    el.style.setProperty('overflow', 'visible', 'important');
    el.style.setProperty('height', 'auto', 'important');
    el.style.setProperty('max-height', 'none', 'important');
  }
  // A modal <dialog> (Pret UI Drawer) doesn't lock scroll itself; the host's inner
  // scroller used to stay still behind it, so lock the now-scrolling document instead.
  let root = document.documentElement;
  // keep the scrollbar's space while locked, so the page doesn't shift sideways
  root.style.setProperty('scrollbar-gutter', 'stable', 'important');
  let lockWhileModal = () =>
    root.style.setProperty(
      'overflow',
      element.querySelector('dialog[open]:modal') ? 'hidden' : 'visible',
      'important',
    );
  // a page left with its drawer open must not leave the new page locked
  lockWhileModal();
  let observer = new MutationObserver(lockWhileModal);
  observer.observe(element, {
    subtree: true,
    childList: true,
    attributes: true,
    attributeFilter: ['open'],
  });
  return () => {
    observer.disconnect();
    active--;
    if (active > 0) return;
    for (let [el, styles] of saved) {
      PROPS.forEach((p, i) => {
        let [value, priority] = styles[i].split('|');
        if (value) el.style.setProperty(p, value, priority);
        else el.style.removeProperty(p);
      });
    }
    saved.clear();
  };
});
