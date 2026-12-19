import { CardDef, Component, field, contains } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';

export class MortgageCalculator extends CardDef {
  static displayName = 'Mortgage Calculator';
  @field headline = contains(StringField);
  @field defaultPrice = contains(NumberField);
  @field defaultDownPaymentPercent = contains(NumberField);
  @field defaultRate = contains(NumberField);
  @field defaultTenureYears = contains(NumberField);

  static isolated = class extends Component<typeof MortgageCalculator> {
    @tracked propertyPrice: number = this.args.model?.defaultPrice ?? 500000;
    @tracked downPercent: number =
      this.args.model?.defaultDownPaymentPercent ?? 20;
    @tracked interestRate: number = this.args.model?.defaultRate ?? 6.5;
    @tracked tenureYears: number = this.args.model?.defaultTenureYears ?? 30;

    get downPaymentAmount(): number {
      return Math.round(this.propertyPrice * (this.downPercent / 100));
    }

    get loanAmount(): number {
      return Math.max(0, this.propertyPrice - this.downPaymentAmount);
    }

    get monthlyPayment(): number {
      const p = this.loanAmount;
      if (p <= 0) return 0;
      const monthlyRate = this.interestRate / 100 / 12;
      const n = this.tenureYears * 12;
      if (monthlyRate === 0) return Math.round(p / n);
      const monthly =
        (p * (monthlyRate * Math.pow(1 + monthlyRate, n))) /
        (Math.pow(1 + monthlyRate, n) - 1);
      return Math.round(monthly);
    }

    get totalCost(): number {
      return this.monthlyPayment * this.tenureYears * 12;
    }

    get totalInterest(): number {
      return Math.max(0, this.totalCost - this.loanAmount);
    }

    get principalSharePercent(): number {
      if (this.totalCost <= 0) return 50;
      return Math.round((this.loanAmount / this.totalCost) * 100);
    }

    get interestSharePercent(): number {
      return Math.max(0, 100 - this.principalSharePercent);
    }

    get principalBarStyle(): string {
      return `width: ${this.principalSharePercent}%;`;
    }

    get interestBarStyle(): string {
      return `width: ${this.interestSharePercent}%;`;
    }

    get formattedPrice(): string {
      return '$' + this.propertyPrice.toLocaleString();
    }

    get formattedDownPayment(): string {
      return '$' + this.downPaymentAmount.toLocaleString();
    }

    get formattedLoanAmount(): string {
      return '$' + this.loanAmount.toLocaleString();
    }

    get formattedMonthlyPayment(): string {
      return '$' + this.monthlyPayment.toLocaleString();
    }

    get formattedTotalInterest(): string {
      return '$' + this.totalInterest.toLocaleString();
    }

    get formattedTotalCost(): string {
      return '$' + this.totalCost.toLocaleString();
    }

    adjustPrice = (delta: number) => {
      this.propertyPrice = Math.max(50000, this.propertyPrice + delta);
    };

    setDownPercent = (pct: number) => {
      this.downPercent = pct;
    };

    adjustRate = (delta: number) => {
      const updated = Math.round((this.interestRate + delta) * 100) / 100;
      this.interestRate = Math.max(0.25, Math.min(20, updated));
    };

    setTenure = (years: number) => {
      this.tenureYears = years;
    };

    <template>
      <article class='calc-stage'>
        <header class='calc-header'>
          <h1 class='calc-title'><@fields.headline /></h1>
          <div class='badge'>Interactive Mortgage Engine</div>
        </header>

        <main class='calc-body'>
          <section class='controls-pane'>
            <div class='control-card'>
              <div class='control-label'>
                <span>Property Price</span>
                <span class='control-val'>{{this.formattedPrice}}</span>
              </div>
              <div class='steppers'>
                <button
                  class='btn-step'
                  type='button'
                  {{on 'click' (fn this.adjustPrice -50000)}}
                >-50k</button>
                <button
                  class='btn-step'
                  type='button'
                  {{on 'click' (fn this.adjustPrice -10000)}}
                >-10k</button>
                <button
                  class='btn-step highlight'
                  type='button'
                  {{on 'click' (fn this.adjustPrice 10000)}}
                >+10k</button>
                <button
                  class='btn-step highlight'
                  type='button'
                  {{on 'click' (fn this.adjustPrice 50000)}}
                >+50k</button>
              </div>
            </div>

            <div class='control-card'>
              <div class='control-label'>
                <span>Down Payment ({{this.downPercent}}%)</span>
                <span class='control-val'>{{this.formattedDownPayment}}</span>
              </div>
              <div class='steppers'>
                <button
                  class='btn-step'
                  type='button'
                  {{on 'click' (fn this.setDownPercent 5)}}
                >5%</button>
                <button
                  class='btn-step'
                  type='button'
                  {{on 'click' (fn this.setDownPercent 10)}}
                >10%</button>
                <button
                  class='btn-step'
                  type='button'
                  {{on 'click' (fn this.setDownPercent 20)}}
                >20%</button>
                <button
                  class='btn-step'
                  type='button'
                  {{on 'click' (fn this.setDownPercent 30)}}
                >30%</button>
              </div>
            </div>

            <div class='control-row'>
              <div class='control-card half'>
                <div class='control-label'>
                  <span>Interest Rate</span>
                  <span class='control-val'>{{this.interestRate}}%</span>
                </div>
                <div class='steppers'>
                  <button
                    class='btn-step'
                    type='button'
                    {{on 'click' (fn this.adjustRate -0.5)}}
                  >-0.5%</button>
                  <button
                    class='btn-step'
                    type='button'
                    {{on 'click' (fn this.adjustRate -0.1)}}
                  >-0.1%</button>
                  <button
                    class='btn-step highlight'
                    type='button'
                    {{on 'click' (fn this.adjustRate 0.1)}}
                  >+0.1%</button>
                  <button
                    class='btn-step highlight'
                    type='button'
                    {{on 'click' (fn this.adjustRate 0.5)}}
                  >+0.5%</button>
                </div>
              </div>

              <div class='control-card half'>
                <div class='control-label'>
                  <span>Loan Tenure</span>
                  <span class='control-val'>{{this.tenureYears}} Years</span>
                </div>
                <div class='steppers'>
                  <button
                    class='btn-step'
                    type='button'
                    {{on 'click' (fn this.setTenure 15)}}
                  >15y</button>
                  <button
                    class='btn-step'
                    type='button'
                    {{on 'click' (fn this.setTenure 20)}}
                  >20y</button>
                  <button
                    class='btn-step'
                    type='button'
                    {{on 'click' (fn this.setTenure 25)}}
                  >25y</button>
                  <button
                    class='btn-step'
                    type='button'
                    {{on 'click' (fn this.setTenure 30)}}
                  >30y</button>
                </div>
              </div>
            </div>
          </section>

          <section class='output-pane'>
            <div class='payment-banner'>
              <span class='banner-caption'>Estimated Monthly Payment</span>
              <div class='banner-amount'>
                <span class='amount-num'>{{this.formattedMonthlyPayment}}</span>
                <span class='amount-freq'>/ month</span>
              </div>
            </div>

            <div class='breakdown-container'>
              <div class='bar-header'>
                <span>Principal: {{this.principalSharePercent}}%</span>
                <span>Interest: {{this.interestSharePercent}}%</span>
              </div>
              <div class='split-bar'>
                <div
                  class='bar-seg principal'
                  style={{this.principalBarStyle}}
                ></div>
                <div
                  class='bar-seg interest'
                  style={{this.interestBarStyle}}
                ></div>
              </div>
            </div>

            <div class='stats-grid'>
              <div class='stat-tile'>
                <span class='stat-name'>Loan Balance</span>
                <span class='stat-figure'>{{this.formattedLoanAmount}}</span>
              </div>
              <div class='stat-tile'>
                <span class='stat-name'>Down Payment</span>
                <span class='stat-figure'>{{this.formattedDownPayment}}</span>
              </div>
              <div class='stat-tile'>
                <span class='stat-name'>Total Interest</span>
                <span
                  class='stat-figure highlight-interest'
                >{{this.formattedTotalInterest}}</span>
              </div>
              <div class='stat-tile'>
                <span class='stat-name'>Total Repaid</span>
                <span class='stat-figure'>{{this.formattedTotalCost}}</span>
              </div>
            </div>
          </section>
        </main>
      </article>

      <style scoped>
        .calc-stage {
          box-sizing: border-box;
          height: 100%;
          width: 100%;
          display: flex;
          flex-direction: column;
          background: radial-gradient(
            circle at top right,
            #1e293b,
            #0f172a 70%
          );
          color: #f8fafc;
          padding: 2.5rem 3rem;
          font-family:
            system-ui,
            -apple-system,
            BlinkMacSystemFont,
            'Segoe UI',
            Roboto,
            sans-serif;
          overflow-y: auto;
        }

        .calc-header {
          display: flex;
          justify-content: space-between;
          align-items: center;
          margin-bottom: 2rem;
          border-bottom: 2px solid rgba(255, 255, 255, 0.1);
          padding-bottom: 1.25rem;
        }

        .calc-title {
          font-size: 2.25rem;
          font-weight: 800;
          margin: 0;
          letter-spacing: -0.025em;
          color: #ffffff;
        }

        .badge {
          font-size: 0.875rem;
          text-transform: uppercase;
          letter-spacing: 0.12em;
          font-weight: 700;
          padding: 0.4rem 0.9rem;
          background: rgba(56, 189, 248, 0.15);
          color: #38bdf8;
          border: 1px solid rgba(56, 189, 248, 0.4);
          border-radius: 9999px;
        }

        .calc-body {
          display: grid;
          grid-template-columns: 1.15fr 1fr;
          gap: 2.5rem;
          flex: 1;
          align-items: stretch;
        }

        .controls-pane {
          display: flex;
          flex-direction: column;
          gap: 1.25rem;
          justify-content: center;
        }

        .control-row {
          display: flex;
          gap: 1.25rem;
        }

        .control-card {
          background: rgba(255, 255, 255, 0.04);
          border: 1px solid rgba(255, 255, 255, 0.08);
          border-radius: 1rem;
          padding: 1.2rem 1.4rem;
          display: flex;
          flex-direction: column;
          gap: 0.9rem;
        }

        .control-card.half {
          flex: 1;
        }

        .control-label {
          display: flex;
          justify-content: space-between;
          align-items: baseline;
          font-size: 1rem;
          font-weight: 600;
          color: #94a3b8;
        }

        .control-val {
          font-size: 1.4rem;
          font-weight: 700;
          color: #38bdf8;
        }

        .steppers {
          display: grid;
          grid-auto-flow: column;
          gap: 0.5rem;
        }

        .btn-step {
          background: rgba(255, 255, 255, 0.08);
          color: #e2e8f0;
          border: 1px solid rgba(255, 255, 255, 0.12);
          padding: 0.75rem 0.5rem;
          font-size: 1.05rem;
          font-weight: 700;
          border-radius: 0.6rem;
          cursor: pointer;
          transition: all 0.15s ease;
        }

        .btn-step:hover {
          background: rgba(255, 255, 255, 0.2);
          color: #ffffff;
          transform: translateY(-1px);
        }

        .btn-step:active {
          transform: translateY(1px);
        }

        .btn-step.highlight {
          background: rgba(56, 189, 248, 0.18);
          border-color: rgba(56, 189, 248, 0.4);
          color: #7dd3fc;
        }

        .btn-step.highlight:hover {
          background: rgba(56, 189, 248, 0.35);
        }

        .output-pane {
          display: flex;
          flex-direction: column;
          gap: 1.5rem;
          justify-content: center;
          background: rgba(15, 23, 42, 0.6);
          border: 1px solid rgba(255, 255, 255, 0.12);
          border-radius: 1.25rem;
          padding: 2rem;
        }

        .payment-banner {
          text-align: center;
          padding: 1.5rem;
          background: linear-gradient(
            135deg,
            rgba(37, 99, 235, 0.25),
            rgba(56, 189, 248, 0.15)
          );
          border: 1px solid rgba(56, 189, 248, 0.3);
          border-radius: 1rem;
        }

        .banner-caption {
          display: block;
          font-size: 1.1rem;
          font-weight: 600;
          text-transform: uppercase;
          letter-spacing: 0.08em;
          color: #93c5fd;
          margin-bottom: 0.5rem;
        }

        .banner-amount {
          display: flex;
          align-items: baseline;
          justify-content: center;
          gap: 0.6rem;
        }

        .amount-num {
          font-size: 3.8rem;
          font-weight: 900;
          letter-spacing: -0.04em;
          color: #ffffff;
          text-shadow: 0 4px 20px rgba(56, 189, 248, 0.4);
        }

        .amount-freq {
          font-size: 1.25rem;
          font-weight: 600;
          color: #94a3b8;
        }

        .breakdown-container {
          display: flex;
          flex-direction: column;
          gap: 0.6rem;
        }

        .bar-header {
          display: flex;
          justify-content: space-between;
          font-size: 0.95rem;
          font-weight: 700;
          color: #cbd5e1;
        }

        .split-bar {
          height: 14px;
          background: rgba(255, 255, 255, 0.1);
          border-radius: 9999px;
          overflow: hidden;
          display: flex;
        }

        .bar-seg.principal {
          background: #38bdf8;
          transition: width 0.3s ease;
        }

        .bar-seg.interest {
          background: #f43f5e;
          transition: width 0.3s ease;
        }

        .stats-grid {
          display: grid;
          grid-template-columns: 1fr 1fr;
          gap: 1rem;
        }

        .stat-tile {
          background: rgba(255, 255, 255, 0.03);
          border: 1px solid rgba(255, 255, 255, 0.06);
          border-radius: 0.8rem;
          padding: 1rem 1.2rem;
          display: flex;
          flex-direction: column;
          gap: 0.3rem;
        }

        .stat-name {
          font-size: 0.875rem;
          font-weight: 600;
          color: #94a3b8;
          text-transform: uppercase;
          letter-spacing: 0.05em;
        }

        .stat-figure {
          font-size: 1.6rem;
          font-weight: 800;
          color: #f1f5f9;
        }

        .stat-figure.highlight-interest {
          color: #fb7185;
        }
      </style>
    </template>
  };

  static embedded = class extends Component<typeof MortgageCalculator> {
    <template>
      <div class='embed-box'>
        <h3><@fields.headline /></h3>
        <p class='embed-tag'>Quick Real Estate Loan Estimator</p>
      </div>
      <style scoped>
        .embed-box {
          padding: 1.5rem;
          background: #0f172a;
          color: #f8fafc;
          border-radius: 0.75rem;
          font-family: system-ui, sans-serif;
        }
        h3 {
          margin: 0 0 0.5rem;
          font-size: 1.5rem;
          font-weight: 800;
          color: #38bdf8;
        }
        .embed-tag {
          margin: 0;
          color: #94a3b8;
          font-size: 0.95rem;
        }
      </style>
    </template>
  };

  static fitted = class extends Component<typeof MortgageCalculator> {
    <template>
      <div class='fitted-box'>
        <span class='title'><@fields.headline /></span>
        <span class='desc'>Mortgage Calculator</span>
      </div>
      <style scoped>
        .fitted-box {
          height: 100%;
          box-sizing: border-box;
          display: flex;
          flex-direction: column;
          justify-content: center;
          padding: 1rem;
          background: #0f172a;
          color: #f8fafc;
          font-family: system-ui, sans-serif;
        }
        .title {
          font-size: 1.1rem;
          font-weight: bold;
          color: #38bdf8;
        }
        .desc {
          font-size: 0.85rem;
          color: #94a3b8;
        }
      </style>
    </template>
  };
}
