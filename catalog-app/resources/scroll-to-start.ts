// Scrolls the nearest scrolling ancestor so that `el` sits at its top.
// `scrollIntoView` would also scroll every ancestor outside it, including the
// app's panels with hidden overflow, which the user can't scroll back.
export function scrollToStart(el: Element): void {
  let scroller = el.parentElement;
  while (
    scroller &&
    !(
      /auto|scroll/.test(getComputedStyle(scroller).overflowY) &&
      scroller.scrollHeight > scroller.clientHeight
    )
  ) {
    scroller = scroller.parentElement;
  }
  let reduceMotion = window.matchMedia?.(
    '(prefers-reduced-motion: reduce)',
  ).matches;
  (scroller ?? window).scrollBy({
    top:
      el.getBoundingClientRect().top -
      (scroller?.getBoundingClientRect().top ?? 0),
    behavior: reduceMotion ? 'instant' : 'smooth',
  });
}
