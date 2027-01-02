# kit/plot — Observable Plot 0.6.17, vendored

A wider entry than Pretui's lean `plot/` (which lacks `ruleX`, `text`, `lineX`, `tickX` and `dodgeY`).
Same recipe, so it can replace Pretui's entry upstream:

    export { plot, dot, ruleX, ruleY, text, line, lineY, lineX, axisX, axisY, gridX, gridY, frame,
             areaY, barX, barY, rectY, tickX, cell, binX, dodgeY } from '@observablehq/plot';
    esbuild lean.js --bundle --format=esm --minify --line-limit=500 --legal-comments=none --outfile=bundle.ts

Licences ship beside it: `LICENSE` (Plot, ISC), `LICENSE.d3` (ISC), `LICENSE.interval-tree-1d` (MIT),
`LICENSE.isoformat` (ISC). Importing is DOM-free; `plot()` needs `document`.


`index.ts` is the typed entry the charts import; `bundle.ts` is the build output.
