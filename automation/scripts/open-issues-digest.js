/* global realm */
// A Realm Runner script: the body of an async function, run with the
// automation surface's `realm` object. It reads a repository's open issues
// through the automation's one declared outside call, groups them by label,
// and writes the digest to a Markdown file in the workspace. Its params name
// the repository card to read and the file to write.

realm.progress.plan(['Fetch open issues', 'Group by label', 'Write digest']);

// "1 label", "3 labels": a task reads as a person would write it.
const count = (n, word) => `${n} ${n === 1 ? word : `${word}s`}`;

const {
  repository = 'automation/examples/GitHubRepository/boxel',
  reportPath = 'reports/open-issues.md',
} = realm.current?.automation?.params ?? {};

// GitHub answers 100 items a page. MAX_PAGES pages at up to 3 tries each fit
// the card's `callApiCalls`, and MAX_PAGES full pages fit its `responseBytes`.
const MAX_PAGES = 3;
const MAX_TRIES = 3;

// A `callApi` answers `{ path, operation, document }`, and `document` holds
// GitHub's response whatever its status. A 5xx is tried again at once, up to
// MAX_TRIES in all; any other answer is final.
async function fetchPage(page) {
  let document;
  for (let attempt = 1; attempt <= MAX_TRIES; attempt++) {
    ({ document } = await realm.operations.invoke(repository, 'openIssues', {
      page: String(page),
    }));
    if (document.status < 500) break;
  }
  const { status, headers, body } = document;
  if (status !== 200) {
    throw new Error(
      `GitHub answered ${status} for page ${page} of ${repository}'s open issues: ${body?.message ?? 'no message'}`,
    );
  }
  return { items: body, hasNext: /rel="next"/.test(headers?.link ?? '') };
}

realm.progress.milestone('Fetch open issues');
const items = [];
let more = false;
for (let page = 1; page <= MAX_PAGES; page++) {
  const { items: pageItems, hasNext } = await fetchPage(page);
  items.push(...pageItems);
  more = hasNext;
  if (!hasNext) break;
}
// GitHub lists pull requests as issues too; they carry a `pull_request` key.
const issues = items.filter((item) => !item.pull_request);
realm.progress.task(`Fetched ${count(issues.length, 'open issue')}`);
if (items.length > issues.length) {
  realm.progress.task(
    `Skipped ${count(items.length - issues.length, 'pull request')} GitHub listed as issues`,
  );
}
if (more) {
  realm.progress.task(
    `Stopped after ${count(MAX_PAGES, 'page')}; GitHub lists more open items`,
  );
}

realm.progress.milestone('Group by label');
const byLabel = new Map();
for (const issue of issues) {
  const labels = issue.labels.length
    ? issue.labels.map((l) => l.name)
    : ['unlabeled'];
  for (const label of labels) {
    byLabel.set(label, [...(byLabel.get(label) ?? []), issue]);
  }
}
realm.progress.task(`Grouped the issues under ${count(byLabel.size, 'label')}`);

realm.progress.milestone('Write digest');
const sections = [...byLabel.entries()]
  .sort(([a], [b]) => a.localeCompare(b))
  .map(([label, list]) =>
    [`## ${label}`, '', ...list.map((i) => `- #${i.number} ${i.title}`)].join(
      '\n',
    ),
  );
await realm.fs.writeText(
  reportPath,
  [
    `# Open issues in ${repository}`,
    '',
    ...(more
      ? [
          `From the first ${items.length} open items GitHub listed; GitHub lists more.`,
          '',
        ]
      : []),
    ...sections,
    '',
  ].join('\n'),
);
realm.progress.task(`Wrote the digest to ${reportPath}`);
