import GlimmerComponent from '@glimmer/component';
import {
  Component,
  contains,
  containsMany,
  field,
  linksToMany,
} from '@cardstack/base/card-api';
import ImageDef from '@cardstack/base/image-file-def';
import StringField from '@cardstack/base/string';
import BooleanField from '@cardstack/base/boolean';
import enumField from '@cardstack/base/enum';
import UserIcon from '@cardstack/boxel-icons/user';
import { chooseFile } from '@cardstack/runtime-common';
import { BniPerson, PhotoAdjuster } from './person';
import {
  PictureBoard,
  PicturePlacement,
  gridPlace,
  type Place,
} from './picture-board';

// the photo pieces moved to person.gts; slides still import them from here
export { PhotoFrame, Portrait } from './person';

// The chapter's contact spheres, in the order of its paper board (the funnel
// board colours them in this order too).
export const CONTACT_SPHERES = [
  'Property',
  'Construction',
  'Advertising & Marketing',
  'Professional Services',
  'Health & Wellness',
  'Finance & Investment',
  'Lifestyle & Leisure',
  'Event & F&B',
];

// A member of the chapter: a name that can go on anyone's funnel board, and
// everything their weekly 30-second presentation shows. The member fills this
// in once; the deck's member slide only displays it.
export class ReferralPartner extends BniPerson {
  static displayName = 'Referral Partner';
  static icon = UserIcon;

  @field contactSphere = contains(
    enumField(StringField, { options: CONTACT_SPHERES }),
  );
  @field classification = contains(StringField);
  @field company = contains(StringField);
  @field phone = contains(StringField);
  // what they sell, one line each (the deck shows three)
  @field offers = containsMany(StringField);
  // who they want to be introduced to, one line each
  @field lookingFor = containsMany(StringField);
  // logo and product pictures, files in photos/<member>/
  @field gallery = linksToMany(ImageDef);
  // where each gallery picture sits on the board, same order as gallery
  // ponytail: matched by position; removing a picture shifts later layouts
  @field galleryLayout = containsMany(PicturePlacement);
  // has left the chapter; kept for history, shown red on their tile
  @field archived = contains(BooleanField);

  static isolated = class Isolated extends Component<typeof this> {
    <template>
      <article class='partner'>
        <header>
          <PhotoAdjuster @model={{@model}} />
          <div>
            <p class='sphere'>{{@model.contactSphere}}</p>
            <h1>{{@model.name}}</h1>
            <p class='classification'>{{@model.classification}}{{#if
                @model.company
              }} · {{@model.company}}{{/if}}</p>
            {{#if @model.phone}}<p class='phone'>{{@model.phone}}</p>{{/if}}
          </div>
        </header>
        <div class='lists'>
          <section>
            <h2>Products / services</h2>
            {{#if @model.offers.length}}
              <ol>{{#each @model.offers as |o|}}<li>{{o}}</li>{{/each}}</ol>
            {{else}}
              <p class='empty'>Not filled in yet.</p>
            {{/if}}
          </section>
          <section>
            <h2>Referrals wanted</h2>
            {{#if @model.lookingFor.length}}
              <ol>{{#each @model.lookingFor as |o|}}<li>{{o}}</li>{{/each}}</ol>
            {{else}}
              <p class='empty'>Not filled in yet.</p>
            {{/if}}
          </section>
        </div>
        <section>
          <h2>Pictures</h2>
          <p class='empty'>Drag to move, pull a corner to resize.</p>
          <MemberPictureBoard
            class='gallery'
            @member={{@model}}
            @editable={{true}}
          />
        </section>
      </article>
      <style scoped>
        .partner {
          padding: var(--boxel-sp-xl);
          display: flex;
          flex-direction: column;
          gap: var(--boxel-sp-lg);
        }
        header {
          display: flex;
          align-items: center;
          gap: var(--boxel-sp-lg);
        }
        h1,
        h2,
        p,
        ol {
          margin: 0;
        }
        header {
          align-items: flex-start;
        }
        .sphere {
          font-size: var(--boxel-font-size-xs);
          font-weight: 700;
          letter-spacing: var(--boxel-lsp-xxl);
          text-transform: uppercase;
          color: var(--muted-foreground);
        }
        .classification,
        .phone,
        .empty {
          color: var(--muted-foreground);
        }
        .lists {
          display: grid;
          grid-template-columns: repeat(auto-fit, minmax(16rem, 1fr));
          gap: var(--boxel-sp-lg);
        }
        h2 {
          margin-bottom: var(--boxel-sp-xs);
          font-size: var(--boxel-font-size);
          color: var(--primary, var(--boxel-dark));
        }
        ol {
          padding-left: var(--boxel-sp-lg);
          line-height: var(--boxel-line-height);
        }
        .gallery {
          max-width: 36rem;
          background: var(--muted, var(--boxel-100));
          border-radius: var(--boxel-border-radius);
        }
      </style>
    </template>
  };

  // The sticker: name over classification, as on the paper board.
  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <div class='sticker'>
        <strong>{{@model.name}}</strong>
        <span>{{@model.classification}}</span>
      </div>
      <style scoped>
        .sticker {
          display: flex;
          flex-direction: column;
          padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
          text-align: center;
          line-height: 1.25;
        }
        strong {
          font-size: var(--boxel-font-size-sm);
        }
        span {
          font-size: var(--boxel-font-size-xs);
          color: var(--muted-foreground);
        }
      </style>
    </template>
  };

  static fitted = class Fitted extends Component<typeof this> {
    <template>
      <div class='sticker {{if @model.archived "archived"}}'>
        <strong>{{@model.name}}</strong>
        <span>{{@model.classification}}</span>
      </div>
      <style scoped>
        .sticker {
          height: 100%;
          display: flex;
          flex-direction: column;
          justify-content: center;
          padding: var(--boxel-sp-xs);
          text-align: center;
          line-height: 1.25;
          overflow: hidden;
        }
        strong {
          font-size: var(--boxel-font-size-sm);
          overflow: hidden;
          text-overflow: ellipsis;
          white-space: nowrap;
        }
        span {
          font-size: var(--boxel-font-size-xs);
          color: var(--muted-foreground);
          overflow: hidden;
          text-overflow: ellipsis;
          white-space: nowrap;
        }
        /* an archived member's tile is red */
        .archived {
          background: var(--destructive, var(--boxel-red));
          color: var(--destructive-foreground, var(--boxel-light));
        }
        .archived span {
          color: inherit;
          opacity: 0.85;
        }
      </style>
    </template>
  };
}
// touched for re-index

// The member's pictures on a board, arranged once and shown the same way on
// the member page and their 30-second slide.
export class MemberPictureBoard extends GlimmerComponent<{
  Element: HTMLDivElement;
  Args: {
    member?: Partial<Pick<ReferralPartner, 'gallery' | 'galleryLayout'>>;
    editable?: boolean;
  };
}> {
  get pictures() {
    // holes keep their place so each layout entry stays with its picture
    return (this.args.member?.gallery ?? []).map((p) => ({ url: p?.url }));
  }
  move = (index: number, place: Place) => {
    let m = this.args.member;
    if (!m) {
      return;
    }
    let count = m.gallery?.length ?? 0;
    let old = m.galleryLayout ?? [];
    // pin every picture where it is now, so only the moved one changes
    m.galleryLayout = Array.from(
      { length: Math.max(count, index + 1) },
      (_, k) =>
        k === index
          ? new PicturePlacement(place)
          : old[k]?.w
            ? old[k]
            : new PicturePlacement(gridPlace(k, count)),
    );
  };
  add = async () => {
    let m = this.args.member;
    let file = await chooseFile();
    if (m && file) {
      m.gallery = [...(m.gallery ?? []), file as ImageDef];
    }
  };
  <template>
    <PictureBoard
      @pictures={{this.pictures}}
      @layout={{@member.galleryLayout}}
      @editable={{@editable}}
      @onMove={{this.move}}
      @onAdd={{this.add}}
      ...attributes
    />
  </template>
}
