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
  let view = scroller?.getBoundingClientRect();
  // Rects are in on-screen pixels and scrolling is in layout pixels, which
  // differ inside a scaled element.
  let scale = scroller && view ? view.height / scroller.offsetHeight : 1;
  (scroller ?? window).scrollBy({
    top: (el.getBoundingClientRect().top - (view?.top ?? 0)) / scale,
    behavior: reduceMotion ? 'instant' : 'smooth',
  });
}
