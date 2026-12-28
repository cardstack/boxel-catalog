#!/usr/bin/env python3
"""Tests for check.py: one small listing per rule, built in a temporary catalog.

    python3 -I test_check.py
"""
import json, os, subprocess, sys, tempfile, unittest

CHECK = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'check.py')
LISTING = {'module': '@cardstack/catalog/catalog-app/listing/listing', 'name': 'CardListing'}


class CheckTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = self.tmp.name
        self.write('Category/tools.json', '{}')
        self.write('Tag/card.json', '{}')
        self.write('thing/helper.ts', 'export const help = 1;\n')
        self.write('thing/thing.gts', "export class Thing {}\n")
        self.card('thing/Thing/one.json', {'module': '../thing', 'name': 'Thing'})
        self.card('thing/Thing/two.json', {'module': '../thing', 'name': 'Thing'})
        self.spec('thing', '../thing', 'Thing')

    def tearDown(self):
        self.tmp.cleanup()

    def write(self, path, text):
        full = os.path.join(self.root, path)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, 'w') as f:
            f.write(text)

    def card(self, path, adopts, attributes=None, links=None):
        rel = {k: {'links': {'self': v}} for k, v in (links or {}).items()}
        self.write(path, json.dumps({'data': {'attributes': attributes or {}, 'relationships': rel,
                                              'meta': {'adoptsFrom': adopts}}}))

    def spec(self, name, module, export, spec_type='card'):
        self.card(f'thing/Spec/{name}.json', {'module': 'https://cardstack.com/base/spec', 'name': 'Spec'},
                  {'ref': {'module': module, 'name': export}, 'specType': spec_type,
                   'cardDescription': 'A thing.', 'readMe': '# Thing'})

    def listing(self, **links):
        """A listing with nothing to report, then `links` laid over it."""
        rel = {'specs.0': '../Spec/thing', 'examples.0': '../Thing/one', 'examples.1': '../Thing/two',
               'categories.0': '../../Category/tools', 'tags.0': '../../Tag/card',
               'images.0': '../thing.gts', 'cardInfo.cardThumbnail': '../thing.gts'}
        rel.update(links)
        self.card('thing/CardListing/thing.json', LISTING, {'name': 'Thing', 'summary': 'Keep a thing.'},
                  {k: v for k, v in rel.items() if v})

    def run_check(self, *args):
        """(exit code, 'LEVEL message' lines) of a run over `args`, or over every listing."""
        p = subprocess.run([sys.executable, '-I', CHECK, self.root, *args], capture_output=True, text=True)
        self.assertEqual(p.stderr, '')
        return p.returncode, [' '.join(l.split(None, 1)) for l in p.stdout.splitlines() if l.startswith('  ')]

    def lines(self, level):
        return [l for l in self.run_check()[1] if l.startswith(level)]

    def assertReports(self, level, text):
        found = self.lines(level)
        self.assertTrue(any(text in l for l in found), f'no {level} line with {text!r} in {found}')

    def test_complete_listing_passes(self):
        self.listing()
        code, out = self.run_check()
        self.assertEqual(code, 0)
        self.assertEqual([l for l in out if not l.startswith('info')], [])

    def test_listing_path_is_relative_to_the_root(self):
        self.listing()
        self.assertEqual(self.run_check('thing/CardListing/thing.json')[0], 0)
        self.assertEqual(self.run_check(os.path.join(self.root, 'thing/CardListing/thing.json'))[0], 0)

    def test_relative_import_of_an_uncopied_module_blocks(self):
        self.write('thing/thing.gts', "import { help } from './helper';\nexport class Thing {}\n")
        self.listing()
        self.assertEqual(self.run_check()[0], 1)
        self.assertReports('BLOCK', 'imports ./helper, but no linked spec copies thing/helper.ts')

    def test_relative_import_of_a_copied_module_passes(self):
        self.write('thing/thing.gts', "import { help } from './helper';\nexport class Thing {}\n")
        self.spec('helper', '../helper', 'help', None)
        self.listing(**{'specs.1': '../Spec/helper'})
        self.assertEqual(self.run_check()[0], 0)

    def test_dynamic_import_of_an_uncopied_module_blocks(self):
        self.write('thing/thing.gts', "export class Thing { load = () => import('./helper'); }\n")
        self.listing()
        self.assertReports('BLOCK', 'imports ./helper, but no linked spec copies thing/helper.ts')

    def test_type_only_and_commented_out_imports_are_ignored(self):
        self.write('thing/thing.gts', "import type { Help } from './helper';\n"
                                      "// import { help } from './helper';\n"
                                      "/* import { help } from './gone'; */\n"
                                      "import { CardDef } from 'https://cardstack.com/base/card-api'; // base\n"
                                      "export class Thing {}\n")
        self.listing()
        code, out = self.run_check()
        self.assertEqual(code, 0, out)
        self.assertIn('info imports from outside the catalog: @cardstack/base', out)

    def test_import_that_does_not_resolve_blocks(self):
        self.write('thing/thing.gts', "import { gone } from './gone';\nexport class Thing {}\n")
        self.listing()
        self.assertReports('BLOCK', 'import ./gone does not resolve')

    def test_catalog_address_import_warns(self):
        self.write('thing/thing.gts', "import { help } from '@cardstack/catalog/thing/helper';\nexport class Thing {}\n")
        self.listing()
        self.assertEqual(self.run_check()[0], 0)
        self.assertReports('WARN', 'imports @cardstack/catalog/thing/helper by its catalog address')

    def test_missing_export_blocks(self):
        self.spec('thing', '../thing', 'Other')
        self.listing()
        self.assertReports('BLOCK', 'thing/thing.gts does not export Other')

    def test_missing_spec_module_blocks(self):
        self.spec('thing', '../gone', 'Thing')
        self.listing()
        self.assertReports('BLOCK', 'module ../gone does not exist')

    def test_default_export_named_in_the_ref_warns(self):
        self.write('thing/thing.gts', "class Thing {}\nexport default Thing;\n")
        self.listing()
        self.assertEqual(self.run_check()[0], 0)
        self.assertReports('WARN', 'exports Thing only as default')

    def test_dead_link_blocks(self):
        self.listing(**{'examples.1': '../Thing/gone'})
        self.assertReports('BLOCK', 'examples: ../Thing/gone does not exist')

    def test_dead_link_inside_an_example_blocks(self):
        self.card('thing/Thing/two.json', {'module': '../thing', 'name': 'Thing'}, links={'owner': './gone'})
        self.listing()
        self.assertReports('BLOCK', 'owner links to ./gone, which does not exist')

    def test_absolute_link_blocks_where_install_copies(self):
        self.listing(**{'examples.1': 'https://example.com/Thing/two'})
        self.assertReports('BLOCK', 'examples: absolute URL https://example.com/Thing/two')

    def test_absolute_category_or_tag_link_warns(self):
        self.listing(**{'categories.0': 'https://example.com/Category/tools', 'tags.0': 'https://example.com/Tag/card'})
        self.assertEqual(self.run_check()[0], 0)
        self.assertReports('WARN', 'categories: absolute URL')
        self.assertReports('WARN', 'tags: absolute URL')

    def test_empty_listing_blocks(self):
        self.card('thing/CardListing/thing.json', LISTING)
        code, out = self.run_check()
        self.assertEqual(code, 1)
        for text in ('name is empty', 'summary is empty', 'no specs linked', 'no examples'):
            self.assertTrue(any(l.startswith('BLOCK') and text in l for l in out), text)

    def test_wrong_kind_of_spec_blocks(self):
        self.spec('thing', '../thing', 'Thing', 'field')
        self.listing()
        self.assertReports('BLOCK', 'CardListing links no card spec (has: field)')


if __name__ == '__main__':
    unittest.main()
