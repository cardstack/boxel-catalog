// SignalKey: the legend for Flywheel's one color. Compact (a row of the five levels) for headers,
// or full (levels plus the rubric for each kind of thing) for the "How to read the color" page.
import Component from '@glimmer/component';
import { SignalChip } from './signal-chip';
import { LEVELS, RUBRIC, type Signal } from './signal';

interface Signature {
  Args: { full?: boolean };
}

export class SignalKey extends Component<Signature> {
  get levels(): { sig: Signal; meaning: string }[] {
    return [
      ...LEVELS.map((l) => ({
        sig: { level: l.level, why: '' },
        meaning: l.meaning,
      })),
      { sig: { level: null, why: '' }, meaning: 'No data yet.' },
    ];
  }
  get rubric() {
    return RUBRIC;
  }
  <template>
    <div class='key {{if @full "full"}}'>
      <ul class='levels' aria-label='Signal levels'>
        {{#each this.levels as |l|}}
          <li><SignalChip @signal={{l.sig}} />{{#if @full}}<span
                class='m'
              >{{l.meaning}}</span>{{/if}}</li>
        {{/each}}
      </ul>
      {{#if @full}}
        <table class='rubric'>
          <thead><tr><th scope='col'>What</th><th scope='col'>How it scores</th></tr></thead>
          <tbody>
            {{#each this.rubric as |r|}}
              <tr><th scope='row'>{{r.what}}</th><td>{{r.rule}}</td></tr>
            {{/each}}
          </tbody>
        </table>
      {{/if}}
    </div>
    <style scoped>
      .levels {
        margin: 0;
        padding: 0;
        list-style: none;
        display: flex;
        flex-wrap: wrap;
        gap: 6px 10px;
      }
      .full .levels {
        display: grid;
        gap: 8px;
      }
      .full .levels li {
        display: grid;
        grid-template-columns: 110px minmax(0, 1fr);
        align-items: center;
        gap: 12px;
      }
      .m {
        font-size: 14px;
      }
      .rubric {
        margin-top: 20px;
        width: 100%;
        border-collapse: collapse;
        font-size: 14px;
      }
      .rubric th,
      .rubric td {
        text-align: left;
        vertical-align: top;
        padding: 10px 12px 10px 0;
        border-top: 1px solid var(--fw-line, #deddd7);
      }
      .rubric thead th {
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
        border-top: 0;
      }
      .rubric tbody th {
        white-space: nowrap;
        font-weight: 600;
        width: 150px;
      }
    </style>
  </template>
}
