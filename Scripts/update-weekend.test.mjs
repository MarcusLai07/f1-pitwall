// Checks update-weekend.mjs by running it against a small fake FIA site: no network, no poppler.
//
//   node --test Scripts/update-weekend.test.mjs
import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import { chmodSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import { delimiter, dirname, join } from "node:path";
import { after, before, test } from "node:test";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";

const SCRIPT = join(dirname(fileURLToPath(import.meta.url)), "update-weekend.mjs");
const INDEX = "/documents/championships/fia-formula-one-world-championship-14";
const SEASON = `${INDEX}/season/season-2026-1`;

// The FIA's site prints a document's title either as plain text or inside nested field divs,
// and one event's page can mix the two.
const plain = (title) => `\n\n  ${title}\n  `;
const nested = (title) =>
  `\n\n  <div class="field field-name-title-field field-type-text field-label-hidden"><div class="field-items"><div class="field-item even">${title}</div></div></div>\n  `;
const row = (file, title, stamp) => `
  <li class="document-row">  <a href="/system/files/decision-document/${file}.pdf" download target="_blank">
  <div class="file-type"><div class="pdf"></div></div>
  <div class="title">${title}</div>
<div class="panel-separator"></div>
  <div class="published">
  Published on <span  class="date-display-single">${stamp}</span> CET  </div>
  </a></li>`;

const PAGES = {
  [INDEX]: `<option value="${SEASON}">2026</option>`,
  [SEASON]: `<div class="event-title active">Example Grand Prix</div>
    ${row("classification", plain("Doc 5 - Final Race Classification"), "29.11.26 18:28")}
    ${row("speeding", nested("Doc 4 - Infringement - Car 99 - Pit Lane Speeding"), "28.11.26 16:00")}
    ${row("notes_v2", nested("Doc 3 - Race Director&#039;s Competition Notes V2"), "27.11.26 17:38")}
    ${row("pirelli_v2", nested("Doc 2 - Competition Notes - Pirelli Preview V2"), "27.11.26 13:21")}
    ${row("pirelli", nested("Doc 1 - Competition Notes - Pirelli Preview"), "25.11.26 10:00")}`,
  // Served as text: the fake pdftotext below prints a "PDF" as it is
  "/system/files/decision-document/pirelli_v2.pdf": `
  C1    A1W   A2W   A3W   A4W        C1
  C2    B1Y   B2Y   B3Y   B4Y        C2
  C3    D1R   D2R   D3R   D4R
`,
  "/system/files/decision-document/notes_v2.pdf": "1. Laps during Qualifying Session\n",
  "/system/files/decision-document/speeding.pdf": `
No / Driver   99 - Alex Example
Competitor    Example Racing
Session       Practice 1
Decision      The competitor is fined €300.
`,
};

const dir = mkdtempSync(join(tmpdir(), "weekend-test-"));
let server;

before(async () => {
  server = createServer((req, res) => {
    const body = PAGES[req.url];
    res.writeHead(body === undefined ? 404 : 200).end(body);
  });
  await new Promise((ready) => server.listen(0, "127.0.0.1", ready));
  writeFileSync(join(dir, "pdftotext"), '#!/bin/sh\ncat "$2"\n');
  chmodSync(join(dir, "pdftotext"), 0o755);
});
after(() => {
  server.close();
  rmSync(dir, { recursive: true });
});

/** Runs the script as the workflow does, and gives back the file it wrote */
async function run({ season = 2026, prev } = {}) {
  const out = join(dir, "out.json");
  const prevPath = join(dir, "prev.json");
  rmSync(out, { force: true });
  writeFileSync(prevPath, JSON.stringify(prev ?? {}, null, 1) + "\n");
  await promisify(execFile)(process.execPath, [SCRIPT, "--season", String(season), "--prev", prevPath, "--out", out], {
    env: { ...process.env, PITWALL_FIA_URL: `http://127.0.0.1:${server.address().port}`, PATH: dir + delimiter + process.env.PATH },
  });
  return readFileSync(out, "utf8");
}

test("reads a document's number and title from either markup, and the documents they name", async () => {
  const [event] = JSON.parse(await run()).events;

  assert.deepEqual(
    event.documents.map((d) => [d.num, d.title]),
    [
      [5, "Final Race Classification"],
      [4, "Infringement - Car 99 - Pit Lane Speeding"],
      [3, "Race Director's Competition Notes V2"],
      [2, "Competition Notes - Pirelli Preview V2"],
      [1, "Competition Notes - Pirelli Preview"],
    ]
  );
  assert.equal(event.tyres.doc.num, 2);
  assert.equal(event.notes.doc.num, 3);
  assert.deepEqual(event.stewards.map((s) => [s.num, s.driver, s.label]), [[4, "Alex Example", "€300 fine"]]);
});

test("corrects a title the last published file got wrong, without reading the document again", async () => {
  const prev = JSON.parse(await run());
  const [event] = prev.events;
  for (const part of [event.notes, event.tyres]) Object.assign(part.doc, { num: null, title: '<div class="field">' });
  event.notes.sections = ["Read last time"];
  event.tyres.q3 = "C9";

  const [again] = JSON.parse(await run({ prev })).events;

  assert.deepEqual([again.notes.doc.num, again.notes.doc.title], [3, "Race Director's Competition Notes V2"]);
  assert.deepEqual([again.tyres.doc.num, again.tyres.doc.title], [2, "Competition Notes - Pirelli Preview V2"]);
  assert.deepEqual(again.notes.sections, ["Read last time"]);
  assert.equal(again.tyres.q3, "C9");
});

test("keeps the last published file until the FIA lists the new season", async () => {
  const prev = { generatedAt: "2026-12-06T23:30:05.018Z", season: 2026, events: [{ name: "Example Grand Prix" }] };

  // The workflow compares the bytes to decide whether to publish
  assert.equal(await run({ season: 2027, prev }), JSON.stringify(prev, null, 1) + "\n");
});

// A red run is how the owner hears about it, so a page that can't be read must not look like "No change"
for (const [what, page] of [
  ["no events", "<p>New design</p>"],
  ["an event without documents", '<div class="event-title active">Example Grand Prix</div>'],
]) {
  test(`${what} on the season's page: fails in mid-season, keeps the last file before the first event`, async (t) => {
    const full = PAGES[SEASON];
    PAGES[SEASON] = page;
    t.after(() => (PAGES[SEASON] = full));

    await assert.rejects(run({ prev: { season: 2026, events: [{ name: "Example Grand Prix" }] } }));

    const lastSeason = { season: 2025, events: [{ name: "Example Grand Prix" }] };
    assert.equal(await run({ prev: lastSeason }), JSON.stringify(lastSeason, null, 1) + "\n");
  });
}

test("reads a stewards' document again when its PDF couldn't be read last time", async (t) => {
  const url = "/system/files/decision-document/speeding.pdf";
  const pdf = PAGES[url];
  delete PAGES[url];
  t.after(() => (PAGES[url] = pdf));
  const prev = JSON.parse(await run());
  PAGES[url] = pdf;

  const [event] = JSON.parse(await run({ prev })).events;

  assert.equal(event.stewards[0].label, "€300 fine");
});

test("fails when a published event no longer lists documents, and skips a new one that has none yet", async (t) => {
  const full = PAGES[SEASON];
  const older = `${SEASON}/event/Example%20Grand%20Prix`;
  PAGES[SEASON] = `<div class="event-title active">Newer Grand Prix</div><a class="event-title" href="${older}">Example Grand Prix</a>`;
  PAGES[older] = full;
  t.after(() => {
    PAGES[SEASON] = full;
    delete PAGES[older];
  });

  const prev = JSON.parse(await run());
  assert.deepEqual(prev.events.map((e) => e.name), ["Example Grand Prix"]);

  prev.events.unshift({ name: "Newer Grand Prix" });
  await assert.rejects(run({ prev }));
});

test("fails when a published event is no longer listed", async () => {
  const [event] = JSON.parse(await run()).events;

  await assert.rejects(run({ prev: { season: 2026, events: [event, { name: "Older Grand Prix" }] } }));
});
