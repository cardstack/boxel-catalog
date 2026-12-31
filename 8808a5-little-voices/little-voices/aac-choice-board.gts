import {
  CardDef,
  Component,
  field,
  contains,
  containsMany,
  linksTo,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import BooleanField from '@cardstack/base/boolean';
import enumField from '@cardstack/base/enum';
import { markDefinition } from '@cardstack/base/mark-definition';
import { ChoiceOptionField } from '@cardstack/catalog/fields/choice-option/choice-option-field';
import GlimmerComponent from '@glimmer/component';
import type Owner from '@ember/owner';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { Button } from '@cardstack/pretui/components/button';
import { IconButton } from '@cardstack/pretui/components/icon-button';
import { Textarea } from '@cardstack/pretui/components/textarea';
import ListChecksIcon from '@cardstack/boxel-icons/list-checks';
import Volume2Icon from '@cardstack/boxel-icons/volume-2';
import CheckIcon from '@cardstack/boxel-icons/check';
import {
  AacSymbol,
  PictureCredit,
  SymbolTile,
  symbolImage,
  symbolSpeech,
} from './aac-symbol';
import {
  canSpeakPrivately,
  speak,
  stopSpeaking,
  type SpeakOptions,
} from './speech';
import { playDing, playWrong } from './sounds';

const BLANK = '___';

// Who an activity's supports and questions are pitched at.
//   aac      — uses a communication device: big pictures, 2–3 picture choices
//   regular  — reading with picture cues: word cards, 3 choices
//   advanced — fluent reader: text only, vocabulary, rhyme, open writing
export const LEVELS = [
  { value: 'aac', label: 'AAC' },
  { value: 'regular', label: 'Regular' },
  { value: 'advanced', label: 'Advanced' },
];

export const LevelField = markDefinition(
  enumField(StringField, { options: LEVELS }),
);

export function levelLabel(value?: string) {
  return LEVELS.find((l) => l.value === value)?.label ?? 'All levels';
}

// One answer to pick from: a picture (link a symbol) or a word (fill in the
// label). Tick "is correct" on the right one; tick none for an opinion
// question ("What color is your pumpkin?").
export class AacChoiceField extends ChoiceOptionField {
  static displayName = 'AAC Choice';
  static icon = ListChecksIcon;

  @field symbol = linksTo(() => AacSymbol);

  static embedded = class Embedded extends Component<typeof ChoiceOptionField> {
    get text() {
      return choiceText(this.args.model as unknown as AacChoiceField);
    }
    <template>
      <span class='choice'>
        {{this.text}}
        {{#if @model.isCorrect}}
          <CheckIcon width='16' height='16' role='img' aria-label='correct' />
        {{/if}}
      </span>
      <style scoped>
        .choice {
          display: inline-flex;
          align-items: center;
          gap: var(--boxel-sp-4xs);
        }
      </style>
    </template>
  };
}

export function choiceText(choice?: AacChoiceField): string {
  return choice?.symbol?.label?.trim() || choice?.label?.trim() || '';
}

export function boardChoices(board?: AacChoiceBoard): AacChoiceField[] {
  return (board?.choices ?? []).filter((c) => c && choiceText(c));
}

function choiceSpeech(choice?: AacChoiceField): string {
  return choice?.symbol ? symbolSpeech(choice.symbol) : choiceText(choice);
}

interface PlayerSignature {
  Args: {
    board?: AacChoiceBoard;
    // Read the question aloud as soon as it appears (AAC and Regular).
    autoRead?: boolean;
    // Inside an activity the level is already chosen, so the tag is noise.
    hideLevel?: boolean;
  };
}

// A question, an optional sentence with one blank, and big choices: picture
// tiles, word buttons, or a writing box. With a right answer set, a wrong
// pick just fades out so the learner can try again — nothing is marked wrong.
export class ChoiceBoardPlayer extends GlimmerComponent<PlayerSignature> {
  @tracked picked: AacChoiceField | undefined;
  @tracked tried: AacChoiceField[] = [];
  @tracked written = '';
  @tracked status = '';

  // Speech that waits for a sound or a pause belongs to one turn. Anything
  // newer, or leaving the question, starts another turn, so it stays unsaid.
  private turn = 0;
  private autoReadTimer: ReturnType<typeof setTimeout> | undefined;

  constructor(owner: Owner, args: PlayerSignature['Args']) {
    super(owner, args);
    if (args.autoRead && args.board?.question) {
      this.autoReadTimer = setTimeout(this.askQuestion, 350);
    }
  }

  willDestroy() {
    super.willDestroy();
    this.newTurn();
  }

  private newTurn() {
    clearTimeout(this.autoReadTimer);
    return ++this.turn;
  }

  private async sayAfter(
    sound: () => Promise<void>,
    text: string,
    options?: SpeakOptions,
  ) {
    const turn = this.newTurn();
    stopSpeaking();
    await sound();
    if (turn === this.turn) speak(text, options);
  }

  get board() {
    return this.args.board;
  }

  get choices() {
    return boardChoices(this.board);
  }

  get pictureChoices() {
    return this.choices.filter((c) => c.symbol);
  }

  get wordChoices() {
    return this.choices.filter((c) => !c.symbol);
  }

  get isOpen() {
    return Boolean(this.board?.openEnded);
  }

  get hasAnswer() {
    return this.choices.some((c) => c.isCorrect);
  }

  get answeredRight() {
    return this.hasAnswer && Boolean(this.picked?.isCorrect);
  }

  get frameParts() {
    return (this.board?.sentenceFrame ?? '').split(BLANK);
  }

  // One answer fills one blank. A frame with several ("If you see a ___,
  // don't forget to ___!") is a prompt to write from, so its blanks stay.
  get fillsFrame() {
    return this.frameParts.length === 2;
  }

  get answerWord() {
    return this.isOpen ? this.written.trim() : choiceSpeech(this.picked);
  }

  get pickedImage() {
    return symbolImage(this.picked?.symbol);
  }

  get finishedSentence() {
    return this.fillsFrame
      ? this.frameParts.join(this.answerWord)
      : this.answerWord;
  }

  get levelText() {
    return levelLabel(this.board?.level);
  }

  askQuestion = () => {
    this.newTurn();
    speak(this.board?.question ?? '');
  };

  // Every good answer gets a ding: the right answer says "Yes!" and the
  // finished sentence; an opinion question (no wrong answer) dings too and
  // reads the child's sentence back. A wrong one gets a gentle uh-oh.
  pick = (choice: AacChoiceField) => {
    if (this.answeredRight || this.tried.includes(choice)) return;
    if (this.hasAnswer && !choice.isCorrect) {
      this.tried = [...this.tried, choice];
      this.status = `Not ${choiceText(choice)}. Try again!`;
      this.sayAfter(playWrong, 'Try again!');
      return;
    }
    this.picked = choice;
    this.status = '';
    this.sayAfter(
      playDing,
      `${this.answeredRight ? 'Yes! ' : ''}${this.finishedSentence}`,
      // On an open question the sentence holds what the child typed.
      { onDeviceOnly: this.isOpen },
    );
  };

  onWrite = (value: string) => {
    this.written = value;
    this.status = '';
  };

  // A child's own words are only ever read by a voice on this device.
  readWriting = () => {
    this.newTurn();
    if (!canSpeakPrivately()) {
      this.status =
        'This device has no built-in voice, so ask a grown-up to read it with you.';
      return;
    }
    speak(this.finishedSentence, { onDeviceOnly: true });
  };

  isTried = (choice: AacChoiceField) => this.tried.includes(choice);

  isPicked = (choice: AacChoiceField) => this.picked === choice;

  stateFor = (choice: AacChoiceField) => {
    if (this.isTried(choice)) return 'dimmed';
    if (!this.picked) return undefined;
    if (!this.isPicked(choice)) return 'dimmed';
    return this.answeredRight ? 'correct' : 'selected';
  };

  toneFor = (choice: AacChoiceField) => {
    if (!this.isPicked(choice)) return 'neutral';
    return this.answeredRight ? 'success' : 'primary';
  };

  <template>
    <section class='board' data-test-choice-board>
      <header class='question'>
        <IconButton
          @label='Read the question'
          @tone='primary'
          @appearance='accent'
          @shape='pill'
          class='ask'
          {{on 'click' this.askQuestion}}
        >
          <Volume2Icon width='22' height='22' aria-hidden='true' />
        </IconButton>
        <h3>{{@board.question}}</h3>
        {{#if @board.level}}
          {{#unless @hideLevel}}
            <span class='level-badge'>{{this.levelText}}</span>
          {{/unless}}
        {{/if}}
      </header>

      {{#if @board.sentenceFrame}}
        <p class='sentence' aria-live='polite' data-test-sentence>
          {{#each this.frameParts as |part i|}}
            {{#if i}}
              <span
                class='blank
                  {{if this.fillsFrame (if this.answerWord "filled")}}'
              >
                {{#if this.fillsFrame}}
                  {{#if this.pickedImage}}
                    <img src={{this.pickedImage}} alt='' />
                  {{/if}}
                  <span class='blank-word'>{{this.answerWord}}</span>
                {{/if}}
              </span>
            {{/if}}
            <span>{{part}}</span>
          {{/each}}
        </p>
      {{/if}}

      {{#if this.pictureChoices.length}}
        <div class='choices' role='group' aria-label={{@board.question}}>
          {{#each this.pictureChoices as |choice|}}
            <SymbolTile
              @symbol={{choice.symbol}}
              @size='l'
              @state={{this.stateFor choice}}
              @onActivate={{fn this.pick choice}}
              aria-disabled={{if (this.isTried choice) 'true'}}
              data-test-choice={{choice.symbol.label}}
            />
          {{/each}}
        </div>
      {{/if}}

      {{#if this.wordChoices.length}}
        <div class='choices' role='group' aria-label={{@board.question}}>
          {{#each this.wordChoices as |choice|}}
            <Button
              @appearance={{if (this.isPicked choice) 'accent' 'outlined'}}
              @tone={{this.toneFor choice}}
              @disabled={{this.isTried choice}}
              aria-pressed={{if (this.isPicked choice) 'true'}}
              class='word-choice'
              {{on 'click' (fn this.pick choice)}}
              data-test-choice={{choice.label}}
            >
              {{#if (this.isPicked choice)}}
                {{#if this.answeredRight}}
                  <CheckIcon width='22' height='22' aria-hidden='true' />
                {{/if}}
              {{/if}}
              {{choice.label}}
            </Button>
          {{/each}}
        </div>
      {{/if}}

      {{#if this.isOpen}}
        <div class='writing'>
          <Textarea
            @value={{this.written}}
            @onInput={{this.onWrite}}
            @placeholder='Write your answer here…'
            aria-label={{@board.question}}
            class='writing-box'
          />
          <Button
            @tone='primary'
            @appearance='outlined'
            class='read-back'
            {{on 'click' this.readWriting}}
            data-test-read-back
          >
            <Volume2Icon width='18' height='18' aria-hidden='true' />
            Read my answer
          </Button>
          <p class='note'>There's no wrong answer — share it with a grown-up!</p>
        </div>
      {{/if}}

      <div role='status' data-test-answer-status>
        {{#if this.answeredRight}}
          <p class='right'>
            <CheckIcon width='26' height='26' aria-hidden='true' />
            Yes! That's right.
          </p>
        {{else if this.status}}
          <p class='status'>{{this.status}}</p>
        {{/if}}
      </div>

      {{#unless this.choices.length}}
        {{#unless this.isOpen}}
          <p class='note'>Add picture or word choices, or make this an open
            question.</p>
        {{/unless}}
      {{/unless}}
    </section>
    <style scoped>
      .board {
        display: grid;
        gap: var(--boxel-sp);
        padding: var(--boxel-sp-lg);
        border-radius: var(--boxel-border-radius-2xl);
        background-color: var(--card);
        color: var(--card-foreground);
      }
      .question {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-sm);
      }
      .ask {
        --pretui-button-h: 3rem;
        flex: none;
      }
      h3 {
        flex: 1;
        min-width: 0;
        font-size: 1.6rem;
        font-weight: 700;
        line-height: 1.2;
      }
      .sentence {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-2xs);
        font-size: 1.8rem;
        font-weight: 800;
      }
      .blank {
        display: inline-grid;
        justify-items: center;
        min-width: 5.5rem;
        min-height: 1.3em;
        padding: var(--boxel-sp-4xs) var(--boxel-sp-2xs);
        border: 3px dashed var(--muted-foreground);
        border-radius: var(--boxel-border-radius-lg);
      }
      .blank.filled {
        border-style: solid;
        border-color: var(--primary-ink);
      }
      .blank img {
        height: 3.5rem;
        object-fit: contain;
      }
      .blank-word {
        min-height: 1.3em;
      }
      .choices {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp);
      }
      .level-badge {
        flex: none;
        padding: var(--boxel-sp-4xs) var(--boxel-sp-sm);
        border-radius: 999px;
        background-color: var(--muted);
        color: var(--foreground);
        font-size: var(--boxel-font-size-sm);
        font-weight: 700;
      }
      .word-choice {
        font-size: 1.5rem;
        --pretui-button-min-w: 8rem;
      }
      .writing {
        display: grid;
        gap: var(--boxel-sp-sm);
        justify-items: start;
      }
      .writing-box {
        width: 100%;
        font-size: var(--boxel-font-size-md);
      }
      .read-back {
        font-size: 1.1rem;
        --pretui-button-h: 2.75rem;
      }
      .note {
        color: var(--muted-foreground);
      }
      .status {
        font-size: var(--boxel-font-size-md);
        font-weight: 700;
      }
      .right {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-2xs);
        font-size: var(--boxel-font-size-lg);
        font-weight: 800;
        color: var(--success-ink);
      }
    </style>
  </template>
}

export class AacChoiceBoard extends CardDef {
  static displayName = 'AAC Question';
  static icon = ListChecksIcon;

  @field question = contains(StringField);
  // Which level sees this question in an activity; empty means every level.
  @field level = contains(LevelField);
  // Use ___ where the chosen word goes: "Pick a ___ pumpkin!"
  @field sentenceFrame = contains(StringField);
  // Pictures suit AAC and Regular; words suit Regular and Advanced.
  @field choices = containsMany(AacChoiceField);
  // A writing box instead of choices, for open-ended thinking questions.
  @field openEnded = contains(BooleanField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: AacChoiceBoard) {
      return (
        this.cardInfo?.name?.trim() ||
        this.question?.trim() ||
        `Untitled ${AacChoiceBoard.displayName}`
      );
    },
  });

  static isolated = class Isolated extends Component<typeof AacChoiceBoard> {
    get board() {
      return this.args.model as AacChoiceBoard;
    }
    get symbols() {
      return boardChoices(this.board).map((c) => c.symbol);
    }
    <template>
      <div class='page'>
        <ChoiceBoardPlayer @board={{this.board}} />
        <footer><PictureCredit @symbols={{this.symbols}} /></footer>
      </div>
      <style scoped>
        .page {
          display: grid;
          align-content: start;
          height: 100%;
          overflow-y: auto;
        }
        footer {
          padding: 0 var(--boxel-sp-lg) var(--boxel-sp-lg);
        }
      </style>
    </template>
  };

  static embedded = class Embedded extends Component<typeof AacChoiceBoard> {
    get board() {
      return this.args.model as AacChoiceBoard;
    }
    <template><ChoiceBoardPlayer @board={{this.board}} /></template>
  };

  static fitted = class Fitted extends Component<typeof AacChoiceBoard> {
    get choices() {
      return boardChoices(this.args.model as AacChoiceBoard).slice(0, 3);
    }
    get images() {
      return this.choices.map((c) => symbolImage(c.symbol)).filter(Boolean);
    }
    get words() {
      return this.choices.map(choiceText).join(' · ');
    }
    get levelText() {
      return levelLabel(this.args.model?.level);
    }
    <template>
      <div class='fit'>
        <div class='pics'>
          {{#each this.images as |src|}}<img src={{src}} alt='' />{{else}}
            <span class='words'>{{this.words}}</span>
          {{/each}}
        </div>
        <div class='title'><@fields.cardTitle /></div>
        <div class='lvl'>{{this.levelText}}</div>
      </div>
      <style scoped>
        .fit {
          width: 100%;
          height: 100%;
          display: grid;
          grid-template-rows: minmax(0, 1fr) auto auto;
          gap: var(--boxel-sp-4xs);
          padding: var(--boxel-sp-xs);
          background-color: var(--card);
          color: var(--card-foreground);
          overflow: hidden;
        }
        .pics {
          display: flex;
          gap: var(--boxel-sp-3xs);
          min-height: 0;
          align-items: center;
          justify-content: center;
          overflow: hidden;
        }
        /* Pictograms are black line art, so they always sit on white. */
        .pics img {
          min-width: 0;
          height: 100%;
          border-radius: var(--boxel-border-radius-sm);
          background-color: white;
          object-fit: contain;
        }
        .words {
          font-weight: 800;
          text-align: center;
          overflow: hidden;
        }
        .title {
          font-weight: 800;
          overflow: hidden;
          display: -webkit-box;
          -webkit-line-clamp: 2;
          -webkit-box-orient: vertical;
        }
        .lvl {
          font-size: var(--boxel-font-size-xs);
          font-weight: 700;
          color: var(--muted-foreground);
        }
        @container fitted-card (height <= 80px) {
          .fit {
            grid-template-rows: none;
            grid-template-columns: auto minmax(0, 1fr);
            align-items: center;
          }
          .pics {
            height: 2.25rem;
          }
          .lvl {
            display: none;
          }
        }
      </style>
    </template>
  };
}
