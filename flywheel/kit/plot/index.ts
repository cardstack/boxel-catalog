// The typed entry to the vendored Observable Plot 0.6.17 bundle beside it (see README.md).
// A wider entry than Pretui's lean one: adds ruleX, text, lineX, tickX and dodgeY.

import * as bundle from './bundle';

export type Mark = any;
export type MarkData =
  | readonly unknown[]
  | Iterable<unknown>
  | null
  | undefined;
export type MarkOptions = Record<string, any>;
type MarkFn = (
  dataOrOptions?: MarkData | MarkOptions,
  options?: MarkOptions,
) => Mark;
type Transform = (outputs?: MarkOptions, options?: MarkOptions) => MarkOptions;

interface PlotApi {
  areaY: MarkFn;
  axisX: MarkFn;
  axisY: MarkFn;
  barX: MarkFn;
  barY: MarkFn;
  cell: MarkFn;
  dot: MarkFn;
  frame: (options?: MarkOptions) => Mark;
  gridX: MarkFn;
  gridY: MarkFn;
  line: MarkFn;
  lineX: MarkFn;
  lineY: MarkFn;
  rectY: MarkFn;
  ruleX: MarkFn;
  ruleY: MarkFn;
  text: MarkFn;
  tickX: MarkFn;
  binX: Transform;
  dodgeY: (options?: MarkOptions) => MarkOptions;
  /** renders the figure; needs `document`, so call it from a modifier, never a getter */
  plot: (options?: MarkOptions) => SVGSVGElement | HTMLElement;
}

const api = bundle as unknown as PlotApi;

export const areaY = api.areaY;
export const axisX = api.axisX;
export const axisY = api.axisY;
export const barX = api.barX;
export const barY = api.barY;
export const cell = api.cell;
export const dot = api.dot;
export const frame = api.frame;
export const gridX = api.gridX;
export const gridY = api.gridY;
export const line = api.line;
export const lineX = api.lineX;
export const lineY = api.lineY;
export const rectY = api.rectY;
export const ruleX = api.ruleX;
export const ruleY = api.ruleY;
export const text = api.text;
export const tickX = api.tickX;
export const binX = api.binX;
export const dodgeY = api.dodgeY;
export const plot = api.plot;
