import GlimmerComponent from '@glimmer/component';
import { realmURL } from '@cardstack/runtime-common';
import { shareHref } from './routes';
import { APP_ROOT } from './realm-root';
import { SITE_ICON } from './site-icon';

// The link preview every Tactile page shares: its own title and line, and
// the shop's share picture, from the app's own assets folder. A link
// preview needs a real address, so the picture stays a file there.

const SHARE_IMAGE = 'assets/share-v1.jpg';
export const SITE_LINE =
  'Made-to-order ADA and office signs, 3D-printed with raised letters and real Braille, in your colors. Make one yours in a minute.';

interface Signature {
  Args: { model: any };
}

// A page's head extends this and overrides title and description; the
// template stays plain title, meta and link tags, as a head must.
export class ShareHead extends GlimmerComponent<Signature> {
  get title(): string {
    return `${this.args.model?.cardTitle ?? 'Signs'} · Tactile`;
  }
  get base(): string {
    let realm = this.args.model?.[realmURL]?.href;
    if (realm) return realm;
    let id = this.args.model?.id;
    return id ? new URL('../', id).href : '';
  }
  // the page's route where it has one, so a shared link is the readable address
  get url(): string {
    let id = this.args.model?.id;
    return id ? shareHref(this.base, id) : this.base;
  }
  get image() {
    return new URL(SHARE_IMAGE, APP_ROOT).href;
  }
  get icon() {
    return SITE_ICON;
  }
  get description(): string {
    return SITE_LINE;
  }
  get alt() {
    return 'Tactile signs: a conference room sign, restroom signs, an exit sign and a desk nameplate, with raised letters and Braille.';
  }

  <template>
    {{! template-lint-disable no-forbidden-elements }}
    <title>{{this.title}}</title>
    <meta name='description' content={{this.description}} />
    <meta property='og:type' content='website' />
    <meta property='og:site_name' content='Tactile' />
    <meta property='og:title' content={{this.title}} />
    <meta property='og:description' content={{this.description}} />
    <meta property='og:url' content={{this.url}} />
    <meta property='og:image' content={{this.image}} />
    <meta property='og:image:type' content='image/jpeg' />
    <meta property='og:image:width' content='1200' />
    <meta property='og:image:height' content='630' />
    <meta property='og:image:alt' content={{this.alt}} />
    <meta name='twitter:card' content='summary_large_image' />
    <meta name='twitter:title' content={{this.title}} />
    <meta name='twitter:description' content={{this.description}} />
    <meta name='twitter:image' content={{this.image}} />
    <meta name='twitter:image:alt' content={{this.alt}} />
    <meta name='theme-color' content='#f6f5f2' />
    <link rel='icon' type='image/svg+xml' href={{this.icon}} />
  </template>
}
