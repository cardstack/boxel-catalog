import {
  makeMinimalPng,
  realmConfigCardJSON,
} from '@cardstack/host/tests/helpers';

export const authorCardSource = `
  import { field, contains, linksTo, CardDef } from 'https://cardstack.com/base/card-api';
  import StringField from 'https://cardstack.com/base/string';


  export class AuthorCompany extends CardDef {
    static displayName = 'AuthorCompany';
    @field name = contains(StringField);
    @field address = contains(StringField);
    @field city = contains(StringField);
    @field state = contains(StringField);
    @field zip = contains(StringField);
  }

  export class Author extends CardDef {
    static displayName = 'Author';
    @field firstName = contains(StringField);
    @field lastName = contains(StringField);
    @field cardTitle = contains(StringField, {
      computeVia: function (this: Author) {
        return [this.firstName, this.lastName].filter(Boolean).join(' ');
      },
    });
    @field company = linksTo(AuthorCompany);
  }
`;

export const blogPostCardSource = `
  import { field, contains, CardDef, linksTo } from 'https://cardstack.com/base/card-api';
  import StringField from 'https://cardstack.com/base/string';
  import { Author } from '../author/author';

  export class BlogPost extends CardDef {
    static displayName = 'BlogPost';
    @field cardTitle = contains(StringField);
    @field content = contains(StringField);
    @field author = linksTo(Author);
  }
`;

export const photoPostCardSource = `
  import { field, contains, linksTo, CardDef, ImageDef } from 'https://cardstack.com/base/card-api';
  import StringField from 'https://cardstack.com/base/string';

  export class PhotoPost extends CardDef {
    static displayName = 'PhotoPost';
    @field cardTitle = contains(StringField);
    @field photo = linksTo(() => ImageDef);
  }
`;

export const contactLinkFieldSource = `
  import { field, contains, FieldDef } from 'https://cardstack.com/base/card-api';
  import StringField from 'https://cardstack.com/base/string';

  export class ContactLink extends FieldDef {
    static displayName = 'ContactLink';
    @field label = contains(StringField);
    @field url = contains(StringField);
    @field type = contains(StringField);
  }
`;

export const appCardSource = `
  import { CardDef } from 'https://cardstack.com/base/card-api';

  export class AppCard extends CardDef {
    static displayName = 'App Card';
    static prefersWideFormat = true;
  }
`;

export const blogAppCardSource = `
  import { field, contains, containsMany } from 'https://cardstack.com/base/card-api';
  import StringField from 'https://cardstack.com/base/string';
  import { AppCard } from '../app-card';
  import { BlogPost } from '../blog-post/blog-post';

  export class BlogApp extends AppCard {
    static displayName = 'Blog App';
    @field cardTitle = contains(StringField);
    @field posts = containsMany(BlogPost);
  }
`;

export const cardWithUnrecognisedImports = `
  import { field, CardDef, linksTo } from 'https://cardstack.com/base/card-api';
  // External import that should be ignored by sanitizeDeps
  import { Chess as _ChessJS } from 'https://cdn.jsdelivr.net/npm/chess.js/+esm';
  import { Author } from './author/author';

  export class UnrecognisedImports extends CardDef {
    static displayName = 'Unrecognised Imports';
    @field author = linksTo(Author);
  }
`;

export function makeMockCatalogContents(
  mockCatalogURL: string,
  catalogRealmURL: string,
): Record<string, any> {
  const authorCompanyExampleId = `${mockCatalogURL}author/AuthorCompany/example`;
  const authorSpecId = `${mockCatalogURL}Spec/author`;
  const authorExampleId = `${mockCatalogURL}author/Author/example`;
  const calculatorTagId = `${mockCatalogURL}Tag/calculator`;
  const writingCategoryId = `${mockCatalogURL}Category/writing`;
  const mitLicenseId = `${mockCatalogURL}License/mit`;
  const publisherId = `${mockCatalogURL}Publisher/boxel-publisher`;
  const pirateSkillId = `${mockCatalogURL}Skill/pirate-speak`;
  const unknownSpecId = `${mockCatalogURL}Spec/unknown-no-type`;
  const authorListingId = `${mockCatalogURL}Listing/author`;

  return {
    'author/author.gts': authorCardSource,
    'blog-post/blog-post.gts': blogPostCardSource,
    'photo-post/photo-post.gts': photoPostCardSource,
    'photo-post/photo.png': makeMinimalPng(),
    'photo-post/PhotoPost/example.json': {
      data: {
        type: 'card',
        attributes: {
          cardTitle: 'Photo Post',
        },
        relationships: {
          // relative links.self mirrors the on-disk shape of catalog content;
          // it must resolve inside the install directory after copying
          photo: {
            links: { self: '../photo.png' },
            data: {
              type: 'file-meta',
              id: `${mockCatalogURL}photo-post/photo.png`,
            },
          },
        },
        meta: {
          adoptsFrom: {
            module: `${mockCatalogURL}photo-post/photo-post`,
            name: 'PhotoPost',
          },
        },
      },
    },
    'Spec/photo-post.json': {
      data: {
        type: 'card',
        attributes: {
          ref: {
            name: 'PhotoPost',
            module: `${mockCatalogURL}photo-post/photo-post`,
          },
        },
        specType: 'card',
        containedExamples: [],
        cardTitle: 'PhotoPost',
        cardDescription: 'Spec for PhotoPost card',
        meta: {
          adoptsFrom: {
            module: 'https://cardstack.com/base/spec',
            name: 'Spec',
          },
        },
      },
    },
    'Listing/photo-post.json': {
      data: {
        type: 'card',
        attributes: {
          name: 'Photo Post',
          cardTitle: 'Photo Post', // hardcoding title otherwise test will be flaky when waiting for a computed
        },
        relationships: {
          'specs.0': {
            links: {
              self: `${mockCatalogURL}Spec/photo-post`,
            },
          },
          'examples.0': {
            links: {
              self: `${mockCatalogURL}photo-post/PhotoPost/example`,
            },
          },
        },
        meta: {
          adoptsFrom: {
            module: `${catalogRealmURL}catalog-app/listing/listing`,
            name: 'CardListing',
          },
        },
      },
    },
    'fields/contact-link/contact-link.gts': contactLinkFieldSource,
    'app-card.gts': appCardSource,
    'blog-app/blog-app.gts': blogAppCardSource,
    'card-with-unrecognised-imports.gts': cardWithUnrecognisedImports,
    'theme/theme-example.json': {
      data: {
        type: 'card',
        attributes: {
          cssVariables:
            ':root { --background: #ffffff; } .dark { --background: #000000; }',
          cssImports: [],
          cardInfo: {
            cardTitle: 'Sample Theme',
            cardDescription: 'A sample theme for testing remix.',
            cardThumbnailURL: null,
            notes: null,
          },
        },
        meta: {
          adoptsFrom: {
            module: 'https://cardstack.com/base/card-api',
            name: 'Theme',
          },
        },
      },
    },
    'ThemeListing/cardstack-theme.json': {
      data: {
        meta: {
          adoptsFrom: {
            name: 'ThemeListing',
            module: `${catalogRealmURL}catalog-app/listing/listing`,
          },
        },
        type: 'card',
        attributes: {
          name: 'Cardstack Theme',
          summary: 'Cardstack base theme listing.',
        },
        relationships: {
          specs: {
            links: {
              self: null,
            },
          },
          skills: {
            links: {
              self: null,
            },
          },
          tags: {
            links: {
              self: null,
            },
          },
          license: {
            links: {
              self: null,
            },
          },
          publisher: {
            links: {
              self: null,
            },
          },
          'examples.0': {
            links: {
              self: '../theme/theme-example',
            },
          },
          categories: {
            links: {
              self: null,
            },
          },
        },
      },
    },
    'author/Author/example.json': {
      data: {
        type: 'card',
        attributes: {
          firstName: 'Mike',
          lastName: 'Dane',
          summary: 'Author',
        },
        relationships: {
          company: {
            links: {
              self: authorCompanyExampleId,
            },
          },
        },
        meta: {
          adoptsFrom: {
            module: `${mockCatalogURL}author/author`,
            name: 'Author',
          },
        },
      },
    },
    'author/AuthorCompany/example.json': {
      data: {
        type: 'card',
        attributes: {
          name: 'Cardstack Labs',
          address: '123 Main St',
          city: 'Portland',
          state: 'OR',
          zip: '97205',
        },
        meta: {
          adoptsFrom: {
            module: `${mockCatalogURL}author/author`,
            name: 'AuthorCompany',
          },
        },
      },
    },
    'UnrecognisedImports/example.json': {
      data: {
        type: 'card',
        attributes: {},
        meta: {
          adoptsFrom: {
            module: `${mockCatalogURL}card-with-unrecognised-imports`,
            name: 'UnrecognisedImports',
          },
        },
      },
    },
    'blog-post/BlogPost/example.json': {
      data: {
        type: 'card',
        attributes: {
          cardTitle: 'Blog Post',
          content: 'Blog Post Content',
        },
        relationships: {
          author: {
            links: {
              self: authorExampleId,
            },
          },
        },
        meta: {
          adoptsFrom: {
            module: `${mockCatalogURL}blog-post/blog-post`,
            name: 'BlogPost',
          },
        },
      },
    },
    'blog-app/BlogApp/example.json': {
      data: {
        type: 'card',
        attributes: {
          cardTitle: 'My Blog App',
        },
        meta: {
          adoptsFrom: {
            module: `${mockCatalogURL}blog-app/blog-app`,
            name: 'BlogApp',
          },
        },
      },
    },
    'Spec/author.json': {
      data: {
        type: 'card',
        attributes: {
          readMe: 'This is the author spec readme',
          ref: {
            name: 'Author',
            module: `${mockCatalogURL}author/author`,
          },
        },
        specType: 'card',
        containedExamples: [],
        cardTitle: 'Author',
        cardDescription: 'Spec for Author card',
        meta: {
          adoptsFrom: {
            module: 'https://cardstack.com/base/spec',
            name: 'Spec',
          },
        },
      },
    },
    'Spec/contact-link.json': {
      data: {
        type: 'card',
        attributes: {
          ref: {
            name: 'ContactLink',
            module: `${mockCatalogURL}fields/contact-link/contact-link`,
          },
        },
        specType: 'field',
        containedExamples: [],
        cardTitle: 'ContactLink',
        cardDescription: 'Spec for ContactLink field',
        meta: {
          adoptsFrom: {
            module: 'https://cardstack.com/base/spec',
            name: 'Spec',
          },
        },
      },
    },
    'Spec/unknown-no-type.json': {
      data: {
        type: 'card',
        attributes: {
          readMe: 'Spec without specType to trigger unknown grouping',
          ref: {
            name: 'UnknownNoType',
            module: `${mockCatalogURL}unknown/unknown-no-type`,
          },
        },
        // intentionally omitting specType so it falls into 'unknown'
        containedExamples: [],
        cardTitle: 'UnknownNoType',
        cardDescription: 'Spec lacking specType',
        meta: {
          adoptsFrom: {
            module: 'https://cardstack.com/base/spec',
            name: 'Spec',
          },
        },
      },
    },
    'Listing/author.json': {
      data: {
        type: 'card',
        attributes: {
          name: 'Author',
          cardTitle: 'Author', // hardcoding title otherwise test will be flaky when waiting for a computed
          summary: 'A card for representing an author.',
        },
        relationships: {
          'specs.0': {
            links: {
              self: authorSpecId,
            },
          },
          'examples.0': {
            links: {
              self: authorExampleId,
            },
          },
          'tags.0': {
            links: {
              self: calculatorTagId,
            },
          },
          'categories.0': {
            links: {
              self: writingCategoryId,
            },
          },
          license: {
            links: {
              self: mitLicenseId,
            },
          },
          publisher: {
            links: {
              self: publisherId,
            },
          },
        },
        meta: {
          adoptsFrom: {
            module: `${catalogRealmURL}catalog-app/listing/listing`,
            name: 'CardListing',
          },
        },
      },
    },
    'Listing/blog-post.json': {
      data: {
        type: 'card',
        attributes: {
          name: 'Blog Post',
          cardTitle: 'Blog Post',
        },
        relationships: {
          'examples.0': {
            links: {
              self: `${mockCatalogURL}blog-post/BlogPost/example`,
            },
          },
        },
        meta: {
          adoptsFrom: {
            module: `${catalogRealmURL}catalog-app/listing/listing`,
            name: 'CardListing',
          },
        },
      },
    },
    'Publisher/boxel-publisher.json': {
      data: {
        type: 'card',
        attributes: {
          name: 'Boxel Publishing',
        },
        meta: {
          adoptsFrom: {
            module: `${catalogRealmURL}catalog-app/listing/publisher`,
            name: 'Publisher',
          },
        },
      },
    },
    'License/mit.json': {
      data: {
        type: 'card',
        attributes: {
          name: 'MIT License',
          content: 'MIT License',
        },
        meta: {
          adoptsFrom: {
            module: `${catalogRealmURL}catalog-app/listing/license`,
            name: 'License',
          },
        },
      },
    },
    'Image/person-1.png': makeMinimalPng(),
    'Image/person-2.png': makeMinimalPng(2, 2),
    'Image/person-3.png': makeMinimalPng(3, 3),
    'Listing/person.json': {
      data: {
        type: 'card',
        attributes: {
          name: 'Person',
          cardTitle: 'Person', // hardcoding title otherwise test will be flaky when waiting for a computed
        },
        relationships: {
          'tags.0': {
            links: {
              self: calculatorTagId,
            },
          },
          'images.0': {
            links: { self: `${mockCatalogURL}Image/person-1.png` },
            data: {
              type: 'file-meta',
              id: `${mockCatalogURL}Image/person-1.png`,
            },
          },
          'images.1': {
            links: { self: `${mockCatalogURL}Image/person-2.png` },
            data: {
              type: 'file-meta',
              id: `${mockCatalogURL}Image/person-2.png`,
            },
          },
          'images.2': {
            links: { self: `${mockCatalogURL}Image/person-3.png` },
            data: {
              type: 'file-meta',
              id: `${mockCatalogURL}Image/person-3.png`,
            },
          },
        },
        meta: {
          adoptsFrom: {
            module: `${catalogRealmURL}catalog-app/listing/listing`,
            name: 'CardListing',
          },
        },
      },
    },
    // An `ftyp` box alone: enough to index as an MP4, with no stream to decode.
    'Video/person.mp4': new Uint8Array([
      0, 0, 0, 16, 0x66, 0x74, 0x79, 0x70, 0x69, 0x73, 0x6f, 0x6d, 0, 0, 0, 0,
    ]),
    'Listing/person-video.json': {
      data: {
        type: 'card',
        attributes: {
          name: 'Person Video',
          cardTitle: 'Person Video',
        },
        relationships: {
          'images.0': {
            links: { self: `${mockCatalogURL}Image/person-1.png` },
            data: {
              type: 'file-meta',
              id: `${mockCatalogURL}Image/person-1.png`,
            },
          },
          video: {
            links: { self: `${mockCatalogURL}Video/person.mp4` },
            data: {
              type: 'file-meta',
              id: `${mockCatalogURL}Video/person.mp4`,
            },
          },
        },
        meta: {
          adoptsFrom: {
            module: `${catalogRealmURL}catalog-app/listing/listing`,
            name: 'CardListing',
          },
        },
      },
    },
    'Listing/unknown-only.json': {
      data: {
        type: 'card',
        attributes: {},
        relationships: {
          'specs.0': {
            links: {
              self: unknownSpecId,
            },
          },
        },
        meta: {
          adoptsFrom: {
            module: `${catalogRealmURL}catalog-app/listing/listing`,
            name: 'CardListing',
          },
        },
      },
    },
    'AppListing/blog-app.json': {
      data: {
        type: 'card',
        attributes: {
          name: 'Blog App',
          cardTitle: 'Blog App', // hardcoding title otherwise test will be flaky when waiting for a computed
        },
        meta: {
          adoptsFrom: {
            module: `${catalogRealmURL}catalog-app/listing/listing`,
            name: 'AppListing',
          },
        },
      },
    },
    'Listing/empty.json': {
      data: {
        type: 'card',
        attributes: {
          name: 'Empty',
          cardTitle: 'Empty', // hardcoding title otherwise test will be flaky when waiting for a computed
        },
        meta: {
          adoptsFrom: {
            module: `${catalogRealmURL}catalog-app/listing/listing`,
            name: 'CardListing',
          },
        },
      },
    },
    'SkillListing/pirate-skill.json': {
      data: {
        type: 'card',
        attributes: {
          name: 'Pirate Skill',
          cardTitle: 'Pirate Skill', // hardcoding title otherwise test will be flaky when waiting for a computed
        },
        relationships: {
          'skills.0': {
            links: {
              self: pirateSkillId,
            },
          },
          'categories.0': {
            links: {
              self: writingCategoryId,
            },
          },
        },
        meta: {
          adoptsFrom: {
            module: `${catalogRealmURL}catalog-app/listing/listing`,
            name: 'SkillListing',
          },
        },
      },
    },
    'Category/writing.json': {
      data: {
        type: 'card',
        attributes: {
          name: 'Writing',
        },
        meta: {
          adoptsFrom: {
            module: `${catalogRealmURL}catalog-app/listing/category`,
            name: 'Category',
          },
        },
      },
    },
    'Listing/incomplete-skill.json': {
      data: {
        type: 'card',
        attributes: {
          name: 'Incomplete Skill',
          cardTitle: 'Incomplete Skill', // hardcoding title otherwise test will be flaky when waiting for a computed
        },
        meta: {
          adoptsFrom: {
            module: `${catalogRealmURL}catalog-app/listing/listing`,
            name: 'SkillListing',
          },
        },
      },
    },
    'Skill/pirate-speak.json': {
      data: {
        type: 'card',
        attributes: {
          cardTitle: 'Talk Like a Pirate',
          name: 'Pirate Speak',
        },
        meta: {
          adoptsFrom: {
            module: 'https://cardstack.com/base/skill',
            name: 'Skill',
          },
        },
      },
    },
    'Tag/calculator.json': {
      data: {
        type: 'card',
        attributes: {
          name: 'Calculator',
        },
        meta: {
          adoptsFrom: {
            module: `${catalogRealmURL}catalog-app/listing/tag`,
            name: 'Tag',
          },
        },
      },
    },
    'Tag/game.json': {
      data: {
        type: 'card',
        attributes: {
          name: 'Game',
        },
        meta: {
          adoptsFrom: {
            module: `${catalogRealmURL}catalog-app/listing/tag`,
            name: 'Tag',
          },
        },
      },
    },
    'FieldListing/contact-link.json': {
      data: {
        type: 'card',
        attributes: {
          name: 'Contact Link',
          cardTitle: 'Contact Link', // hardcoding title otherwise test will be flaky when waiting for a computed
          summary:
            'A field for creating and managing contact links such as email, phone, or other web links.',
        },
        relationships: {
          'specs.0': {
            links: {
              self: `${mockCatalogURL}Spec/contact-link`,
            },
          },
        },
        meta: {
          adoptsFrom: {
            module: `${catalogRealmURL}catalog-app/listing/listing`,
            name: 'FieldListing',
          },
        },
      },
    },
    'index.json': {
      data: {
        type: 'card',
        attributes: {},
        relationships: {
          'startHere.0': {
            links: {
              self: authorListingId,
            },
          },
        },
        meta: {
          adoptsFrom: {
            module: `${catalogRealmURL}catalog-app/catalog`,
            name: 'Catalog',
          },
        },
      },
    },
    '.realm.json': {
      name: 'Cardstack Catalog',
      backgroundURL:
        'https://i.postimg.cc/VNvHH93M/pawel-czerwinski-Ly-ZLa-A5jti-Y-unsplash.jpg',
      iconURL: 'https://i.postimg.cc/L8yXRvws/icon.png',
    },
  };
}

// Listings whose links the install / use commands must tolerate. Kept out of
// makeMockCatalogContents so the browse gallery's listing count is unaffected.
export function makeLinkEdgeCaseListingContents(
  mockCatalogURL: string,
  catalogRealmURL: string,
): Record<string, any> {
  const authorSpecId = `${mockCatalogURL}Spec/author`;
  const authorExampleId = `${mockCatalogURL}author/Author/example`;
  const brokenSpecId = `${mockCatalogURL}Spec/does-not-exist`;

  return {
    // A field spec whose ref is a base-realm def, so installing it plans no
    // module copy.
    'Spec/base-string.json': {
      data: {
        type: 'card',
        attributes: {
          readMe: 'Spec for a base-realm field',
          ref: {
            name: 'default',
            module: 'https://cardstack.com/base/string',
          },
          specType: 'field',
          containedExamples: [],
          cardTitle: 'String',
        },
        meta: {
          adoptsFrom: {
            module: 'https://cardstack.com/base/spec',
            name: 'Spec',
          },
        },
      },
    },
    'Listing/base-spec-only.json': {
      data: {
        type: 'card',
        attributes: {
          name: 'Base Spec Only',
          cardTitle: 'Base Spec Only', // hardcoding title otherwise test will be flaky when waiting for a computed
        },
        relationships: {
          'specs.0': {
            links: {
              self: `${mockCatalogURL}Spec/base-string`,
            },
          },
        },
        meta: {
          adoptsFrom: {
            module: `${catalogRealmURL}catalog-app/listing/listing`,
            name: 'FieldListing',
          },
        },
      },
    },
    // One spec link resolves and one points at a card that does not exist.
    'Listing/broken-spec.json': {
      data: {
        type: 'card',
        attributes: {
          name: 'Broken Spec',
          cardTitle: 'Broken Spec', // hardcoding title otherwise test will be flaky when waiting for a computed
        },
        relationships: {
          'specs.0': {
            links: {
              self: authorSpecId,
            },
          },
          'specs.1': {
            links: {
              self: brokenSpecId,
            },
          },
          'examples.0': {
            links: {
              self: authorExampleId,
            },
          },
        },
        meta: {
          adoptsFrom: {
            module: `${catalogRealmURL}catalog-app/listing/listing`,
            name: 'CardListing',
          },
        },
      },
    },
  };
}

export function makeDestinationRealmContents(): Record<
  string,
  string | Record<string, unknown>
> {
  return {
    'index.json': {
      data: {
        type: 'card',
        meta: {
          adoptsFrom: {
            module: 'https://cardstack.com/base/cards-grid',
            name: 'CardsGrid',
          },
        },
      },
    },
    'realm.json': realmConfigCardJSON({
      name: 'Test Workspace B',
      backgroundURL:
        'https://i.postimg.cc/VNvHH93M/pawel-czerwinski-Ly-ZLa-A5jti-Y-unsplash.jpg',
      iconURL: 'https://i.postimg.cc/L8yXRvws/icon.png',
    }),
  };
}
