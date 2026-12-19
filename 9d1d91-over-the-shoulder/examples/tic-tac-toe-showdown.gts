import { CardDef, Component, field, contains } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';

const WINNING_LINES = [
  [0, 1, 2],
  [3, 4, 5],
  [6, 7, 8],
  [0, 3, 6],
  [1, 4, 7],
  [2, 5, 8],
  [0, 4, 8],
  [2, 4, 6],
];

export class TicTacToeShowdown extends CardDef {
  static displayName = 'Tic-Tac-Toe Showdown';
  @field headline = contains(StringField);
  @field playerXLabel = contains(StringField);
  @field playerOLabel = contains(StringField);

  static isolated = class extends Component<typeof TicTacToeShowdown> {
    @tracked board: string[] = ['', '', '', '', '', '', '', '', ''];
    @tracked currentPlayer: 'X' | 'O' = 'X';
    @tracked scoreX = 0;
    @tracked scoreO = 0;
    @tracked scoreTies = 0;
    @tracked winner: string | null = null;
    @tracked isTie = false;
    @tracked winningLine: number[] = [];

    get playerXName() {
      return this.args.model?.playerXLabel || 'Player X';
    }

    get playerOName() {
      return this.args.model?.playerOLabel || 'Player O';
    }

    get isGameOver() {
      return Boolean(this.winner) || this.isTie;
    }

    get statusText() {
      if (this.winner === 'X') return `${this.playerXName} Wins! 🎉`;
      if (this.winner === 'O') return `${this.playerOName} Wins! 🎉`;
      if (this.isTie) return "It's a Stalemate! 🤝";
      return this.currentPlayer === 'X'
        ? `${this.playerXName}'s Turn (X)`
        : `${this.playerOName}'s Turn (O)`;
    }

    get boardCells() {
      return this.board.map((symbol, index) => ({
        index,
        symbol,
        isWinning: this.winningLine.includes(index),
      }));
    }

    makeMove = (index: number) => {
      if (this.board[index] || this.isGameOver) return;

      const nextBoard = [...this.board];
      nextBoard[index] = this.currentPlayer;
      this.board = nextBoard;

      for (const line of WINNING_LINES) {
        const [a, b, c] = line;
        if (
          nextBoard[a] &&
          nextBoard[a] === nextBoard[b] &&
          nextBoard[a] === nextBoard[c]
        ) {
          this.winner = nextBoard[a];
          this.winningLine = line;
          if (this.winner === 'X') {
            this.scoreX += 1;
          } else {
            this.scoreO += 1;
          }
          return;
        }
      }

      if (nextBoard.every((cell) => cell !== '')) {
        this.isTie = true;
        this.scoreTies += 1;
        return;
      }

      this.currentPlayer = this.currentPlayer === 'X' ? 'O' : 'X';
    };

    nextRound = () => {
      this.board = ['', '', '', '', '', '', '', '', ''];
      this.winner = null;
      this.isTie = false;
      this.winningLine = [];
      this.currentPlayer = 'X';
    };

    resetScores = () => {
      this.scoreX = 0;
      this.scoreO = 0;
      this.scoreTies = 0;
      this.nextRound();
    };

    <template>
      <article class='game-container'>
        <header class='header'>
          <h1 class='title'>{{@model.headline}}</h1>
        </header>

        <section class='scoreboard'>
          <div class='score-card x-card'>
            <span class='player-name'>{{this.playerXName}}</span>
            <span class='badge x-badge'>X</span>
            <span class='score-num'>{{this.scoreX}}</span>
          </div>
          <div class='score-card tie-card'>
            <span class='player-name'>Ties</span>
            <span class='badge tie-badge'>=</span>
            <span class='score-num'>{{this.scoreTies}}</span>
          </div>
          <div class='score-card o-card'>
            <span class='player-name'>{{this.playerOName}}</span>
            <span class='badge o-badge'>O</span>
            <span class='score-num'>{{this.scoreO}}</span>
          </div>
        </section>

        <div class='status-bar'>
          <span class='status-indicator'>{{this.statusText}}</span>
        </div>

        <div class='board-wrapper'>
          <div class='board'>
            {{#each this.boardCells as |cell|}}
              <button
                type='button'
                class='cell {{cell.symbol}} {{if cell.isWinning "winning"}}'
                disabled={{cell.symbol}}
                {{on 'click' (fn this.makeMove cell.index)}}
              >
                {{cell.symbol}}
              </button>
            {{/each}}
          </div>
        </div>

        <footer class='actions'>
          <button
            type='button'
            class='btn play-again'
            {{on 'click' this.nextRound}}
          >
            {{#if this.isGameOver}}Next Round 🔄{{else}}Clear Board ↺{{/if}}
          </button>
          <button
            type='button'
            class='btn reset-score'
            {{on 'click' this.resetScores}}
          >
            Reset Match ⚔️
          </button>
        </footer>
      </article>

      <style scoped>
        .game-container {
          display: flex;
          flex-direction: column;
          align-items: center;
          justify-content: space-between;
          height: 100%;
          box-sizing: border-box;
          padding: 1.5rem;
          background: radial-gradient(
            circle at center,
            #1b203a 0%,
            #0c0e1a 100%
          );
          color: #ffffff;
          font-family:
            system-ui,
            -apple-system,
            BlinkMacSystemFont,
            'Segoe UI',
            Roboto,
            sans-serif;
          user-select: none;
        }

        .header {
          margin-bottom: 0.5rem;
        }

        .title {
          font-size: 2.2rem;
          font-weight: 900;
          letter-spacing: 0.1em;
          text-transform: uppercase;
          margin: 0;
          text-align: center;
          background: linear-gradient(90deg, #ff4b72, #ffd15c, #00e5ff);
          -webkit-background-clip: text;
          -webkit-text-fill-color: transparent;
          filter: drop-shadow(0 2px 8px rgba(0, 0, 0, 0.4));
        }

        .scoreboard {
          display: flex;
          gap: 1rem;
          width: 100%;
          max-width: 480px;
          justify-content: center;
          margin-bottom: 0.5rem;
        }

        .score-card {
          flex: 1;
          background: rgba(255, 255, 255, 0.06);
          border: 2px solid rgba(255, 255, 255, 0.1);
          border-radius: 12px;
          padding: 0.5rem 0.75rem;
          display: flex;
          flex-direction: column;
          align-items: center;
          backdrop-filter: blur(8px);
        }

        .x-card {
          border-color: rgba(255, 75, 114, 0.4);
        }
        .o-card {
          border-color: rgba(0, 229, 255, 0.4);
        }
        .tie-card {
          border-color: rgba(255, 255, 255, 0.15);
        }

        .player-name {
          font-size: 0.85rem;
          font-weight: 600;
          text-transform: uppercase;
          letter-spacing: 0.05em;
          opacity: 0.8;
          white-space: nowrap;
          overflow: hidden;
          text-overflow: ellipsis;
          max-width: 110px;
        }

        .badge {
          font-size: 1.1rem;
          font-weight: 900;
          margin: 0.1rem 0;
        }

        .x-badge {
          color: #ff4b72;
        }
        .o-badge {
          color: #00e5ff;
        }
        .tie-badge {
          color: #a4b0be;
        }

        .score-num {
          font-size: 1.6rem;
          font-weight: 900;
        }

        .status-bar {
          min-height: 2.2rem;
          display: flex;
          align-items: center;
          justify-content: center;
          margin-bottom: 0.75rem;
        }

        .status-indicator {
          font-size: 1.25rem;
          font-weight: 700;
          background: rgba(255, 255, 255, 0.12);
          padding: 0.35rem 1.25rem;
          border-radius: 9999px;
          color: #f1f2f6;
          border: 1px solid rgba(255, 255, 255, 0.2);
          box-shadow: 0 4px 15px rgba(0, 0, 0, 0.3);
        }

        .board-wrapper {
          display: flex;
          justify-content: center;
          align-items: center;
          flex-grow: 1;
          max-height: 380px;
        }

        .board {
          display: grid;
          grid-template-columns: repeat(3, 1fr);
          grid-gap: 12px;
          width: 320px;
          height: 320px;
          background: rgba(255, 255, 255, 0.04);
          padding: 12px;
          border-radius: 18px;
          border: 2px solid rgba(255, 255, 255, 0.1);
          box-shadow: 0 10px 30px rgba(0, 0, 0, 0.6);
        }

        .cell {
          background: #232946;
          border: none;
          border-radius: 12px;
          font-size: 3.5rem;
          font-weight: 900;
          cursor: pointer;
          display: flex;
          align-items: center;
          justify-content: center;
          transition: all 0.15s ease-in-out;
          box-shadow:
            inset 0 2px 4px rgba(255, 255, 255, 0.08),
            0 4px 8px rgba(0, 0, 0, 0.4);
        }

        .cell:hover:not(:disabled) {
          background: #2e355b;
          transform: translateY(-2px);
        }

        .cell:active:not(:disabled) {
          transform: scale(0.96);
        }

        .cell.X {
          color: #ff4b72;
          text-shadow: 0 0 16px rgba(255, 75, 114, 0.6);
          cursor: default;
        }

        .cell.O {
          color: #00e5ff;
          text-shadow: 0 0 16px rgba(0, 229, 255, 0.6);
          cursor: default;
        }

        .cell.winning {
          background: #ffd15c;
          color: #121420;
          text-shadow: none;
          animation: pulse 1s infinite alternate;
        }

        @keyframes pulse {
          from {
            transform: scale(1);
          }
          to {
            transform: scale(1.05);
          }
        }

        .actions {
          display: flex;
          gap: 1rem;
          margin-top: 1rem;
        }

        .btn {
          font-family: inherit;
          font-size: 1rem;
          font-weight: 700;
          padding: 0.65rem 1.4rem;
          border-radius: 10px;
          border: none;
          cursor: pointer;
          transition:
            background 0.15s,
            transform 0.1s;
        }

        .play-again {
          background: #ffd15c;
          color: #121420;
        }

        .play-again:hover {
          background: #ffdb7d;
          transform: translateY(-2px);
        }

        .reset-score {
          background: rgba(255, 255, 255, 0.12);
          color: #ffffff;
          border: 1px solid rgba(255, 255, 255, 0.2);
        }

        .reset-score:hover {
          background: rgba(255, 255, 255, 0.2);
          transform: translateY(-2px);
        }

        .btn:active {
          transform: scale(0.96);
        }
      </style>
    </template>
  };

  static embedded = this.isolated;

  static fitted = class extends Component<typeof TicTacToeShowdown> {
    <template>
      <article class='fitted-card'>
        <h2 class='fitted-title'>{{@model.headline}}</h2>
        <div class='mini-grid'>
          <div class='mini-cell'>X</div>
          <div class='mini-cell'>O</div>
          <div class='mini-cell'>X</div>
          <div class='mini-cell'>O</div>
          <div class='mini-cell highlight'>X</div>
          <div class='mini-cell'>O</div>
          <div class='mini-cell'></div>
          <div class='mini-cell'></div>
          <div class='mini-cell'></div>
        </div>
        <span class='fitted-sub'>2-Player Arcade</span>
      </article>
      <style scoped>
        .fitted-card {
          height: 100%;
          box-sizing: border-box;
          display: flex;
          flex-direction: column;
          align-items: center;
          justify-content: center;
          background: #151828;
          color: #fff;
          padding: 1rem;
          font-family: system-ui, sans-serif;
          gap: 0.5rem;
        }
        .fitted-title {
          font-size: 1.1rem;
          font-weight: 800;
          margin: 0;
          text-align: center;
          color: #ffd15c;
        }
        .mini-grid {
          display: grid;
          grid-template-columns: repeat(3, 24px);
          grid-gap: 4px;
        }
        .mini-cell {
          width: 24px;
          height: 24px;
          background: #242b47;
          border-radius: 4px;
          display: flex;
          align-items: center;
          justify-content: center;
          font-size: 0.75rem;
          font-weight: 800;
          color: #a4b0be;
        }
        .mini-cell.highlight {
          background: #ff4b72;
          color: #fff;
        }
        .fitted-sub {
          font-size: 0.8rem;
          opacity: 0.7;
          font-weight: 600;
        }
      </style>
    </template>
  };
}
