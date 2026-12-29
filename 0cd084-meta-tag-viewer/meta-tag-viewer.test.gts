import { module, test } from 'qunit';

import { analyze, curlCommand, extractHead } from './meta-tag-viewer';

function page(html: string, extra: { url?: string; status?: number } = {}) {
  return analyze({
    url: extra.url ?? 'https://example.com/post',
    html,
    isHtml: true,
    contentType: 'text/html',
    hasSource: true,
    status: extra.status,
  });
}

const FULL = `
  <title>Post</title>
  <meta property="og:title" content="A post">
  <meta property="og:description" content="About it">
  <meta property="og:image" content="/img/cover.png">
  <meta name="twitter:card" content="summary_large_image">
`;

export function runTests() {
  module('Unit | meta tag viewer', function () {
    test('a complete page has no warnings and resolves a relative image', function (assert) {
      let a = page(FULL);
      assert.deepEqual(a.warnings, []);
      assert.strictEqual(a.title, 'A post');
      assert.strictEqual(a.image, 'https://example.com/img/cover.png');
      assert.true(
        a.findings.some((f) => f.text.includes('og:image is relative')),
        'the relative image is reported',
      );
      assert.true(
        a.findings.some((f) => f.text === 'Every key tag is present.'),
      );
    });

    test('a missing tag gets one "missing" row', function (assert) {
      let a = page('<title>Post</title>');
      assert.deepEqual(a.warnings, [
        'og:title',
        'og:image',
        'og:description',
        'twitter:card',
      ]);
      let rows = a.rows.filter((r) => r.key === 'og:title');
      assert.deepEqual(
        rows.map((r) => r.state),
        ['missing'],
      );
    });

    test('an empty tag gets one "empty" row and still counts as a warning', function (assert) {
      let a = page(FULL.replace('content="A post"', 'content=""'));
      let rows = a.rows.filter((r) => r.key === 'og:title');
      assert.deepEqual(
        rows.map((r) => r.state),
        ['empty'],
      );
      assert.deepEqual(a.warnings, ['og:title']);
    });

    test('two different values of a single-valued tag are a duplicate', function (assert) {
      let a = page(`${FULL}<meta property="og:title" content="Another">`);
      let row = a.rows.find((r) => r.key === 'og:title');
      assert.strictEqual(row?.state, 'duplicate');
      assert.strictEqual(row?.value, 'A post', 'the first value is shown');
    });

    test('repeatable tags are not duplicates', function (assert) {
      let a = page(`${FULL}
        <meta property="article:tag" content="one">
        <meta property="article:tag" content="two">
        <meta property="og:image" content="/img/second.png">
        <link rel="icon" href="/a.png"><link rel="icon" href="/b.png">`);
      for (let key of ['article:tag', 'og:image', 'icon']) {
        assert.strictEqual(a.rows.find((r) => r.key === key)?.state, 'ok', key);
      }
    });

    test('a title inside inline SVG is not a page title', function (assert) {
      let html = `<title>Post</title><body><svg><title>Close icon</title></svg></body>`;
      assert.strictEqual(extractHead(html), '<title>Post</title>');
      let a = page(html);
      assert.strictEqual(a.rows.find((r) => r.key === 'title')?.state, 'ok');
    });

    test('extractHead keeps only the tags a crawler reads', function (assert) {
      let head = extractHead(`
        <title>Post</title>
        <meta name="viewport" content="width=device-width">
        <meta property="og:title" content="A post">
        <link rel="stylesheet" href="/a.css">
        <link rel="canonical" href="https://example.com/post">
        <script>let x = 1;</script>`);
      assert.strictEqual(
        head,
        [
          '<title>Post</title>',
          '<meta property="og:title" content="A post">',
          '<link rel="canonical" href="https://example.com/post">',
        ].join('\n'),
      );
    });

    test('a non-HTML response reports raw bytes and no tags', function (assert) {
      let a = analyze({
        url: 'https://example.com/clip.mp4',
        html: '',
        isHtml: false,
        contentType: 'video/mp4',
        hasSource: true,
        status: 200,
      });
      assert.deepEqual(
        a.rows.map((r) => r.state),
        ['missing', 'missing', 'missing', 'missing', 'missing'],
      );
      assert.strictEqual(a.findings.length, 1);
      assert.true(a.findings[0].text.includes('raw video/mp4 bytes'));
    });

    test('an error status is a finding even when every tag is present', function (assert) {
      let a = page(FULL, { status: 404 });
      assert.strictEqual(a.findings[0].tone, 'danger');
      assert.true(a.findings[0].text.includes('404'));
      assert.false(
        page(FULL, { status: 200 }).findings.some((f) =>
          f.text.includes('answered'),
        ),
      );
    });

    test('the curl command single-quotes the URL so a shell expands nothing', function (assert) {
      let prefix = 'curl -sL -A "Twitterbot/1.0" -H "Accept: text/html" -- ';
      assert.strictEqual(
        curlCommand(' https://example.com/a?b=$(id)&c=`id`;"x" '),
        `${prefix}'https://example.com/a?b=$(id)&c=\`id\`;"x"'`,
      );
      assert.strictEqual(
        curlCommand("https://example.com/it's"),
        `${prefix}'https://example.com/it'\\''s'`,
        'a single quote is closed, escaped and reopened',
      );
      for (let notHttp of [undefined, '', '-o /tmp/x', 'javascript:alert(1)']) {
        assert.strictEqual(curlCommand(notHttp), `${prefix}'<url>'`);
      }
    });
  });
}
