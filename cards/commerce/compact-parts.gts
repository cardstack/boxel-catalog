// Helpers the commerce, crm and procurement fitted views share.

export interface CompactTag {
  label: string;
  tone?: 'neutral' | 'primary' | 'info' | 'success' | 'warning' | 'danger';
}

// A defined value for args typed without undefined; Pret UI renders '' as its empty placeholder.
export function orEmpty<T>(x: T | null | undefined): T | '' {
  return x ?? '';
}

// Takes only a Date: DateField holds local midnight, but `new Date('2026-08-25')`
// is UTC midnight, which shows the day before west of UTC.
export function fmtDate(d?: Date | null, year = true): string {
  if (!d || Number.isNaN(d.getTime())) return '';
  return new Intl.DateTimeFormat('en-US', {
    month: 'short',
    day: 'numeric',
    year: year ? 'numeric' : undefined,
  }).format(d);
}
