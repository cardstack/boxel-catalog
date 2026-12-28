import { htmlSafe } from '@ember/template';

import {
  AssetStatusField,
  WorkOrderStatusField,
} from '../maintenance-vocabulary';

// Labels are read from the status fields, the one place that names them.
const labels = (options: { value: string; label?: string }[]) =>
  Object.fromEntries(options.map((o) => [o.value, o.label ?? o.value]));

export const WO_STATUS_LABEL: Record<string, string> = labels(
  WorkOrderStatusField.statusOptions,
);

// Status dots use theme tokens only: waiting work reads hot, moving work green.
const WO_STATUS_DOT: Record<string, string> = {
  requested: 'var(--destructive)',
  'on-hold': 'var(--destructive)',
  'in-progress': 'var(--success)',
  approved: 'var(--info)',
  completed: 'var(--success)',
};

const ASSET_STATUS_DOT: Record<string, string> = {
  'in-service': 'var(--success)',
  'under-maintenance': 'var(--warning)',
  'out-of-service': 'var(--destructive)',
};

export const ASSET_STATUS_LABEL: Record<string, string> = labels(
  AssetStatusField.statusOptions,
);

export function dot(value: string | undefined) {
  return htmlSafe(`--dot: ${value || 'var(--muted-foreground)'}`);
}
export const woDot = (status?: string | null) =>
  dot(WO_STATUS_DOT[status ?? '']);
export const assetDot = (status?: string | null) =>
  dot(ASSET_STATUS_DOT[status ?? '']);
export const woLabel = (status?: string | null) =>
  WO_STATUS_LABEL[status ?? ''] ?? status ?? '—';
export const assetLabel = (status?: string | null) =>
  ASSET_STATUS_LABEL[status ?? ''] ?? status ?? '—';
