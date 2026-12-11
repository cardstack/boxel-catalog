import { modifier } from 'ember-modifier';

export const onClickOutside = modifier(
  (element: HTMLElement, [callback]: [() => void]) => {
    const handler = (event: MouseEvent) => {
      if (!element.contains(event.target as Node)) {
        callback();
      }
    };
    // defer registration so the click that opened the element doesn't
    // immediately close it
    const timer = setTimeout(() => {
      document.addEventListener('mousedown', handler);
    }, 0);
    return () => {
      clearTimeout(timer);
      document.removeEventListener('mousedown', handler);
    };
  },
);

export const formatDatetime = (
  datetime: Date,
  opts: Intl.DateTimeFormatOptions,
) => new Intl.DateTimeFormat('en-US', opts).format(datetime);

export function toISOString(datetime: Date): string {
  return datetime.toISOString();
}
