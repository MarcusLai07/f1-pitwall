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
const row = (file, title, stamp, folder = "decision-document") => `
  <li class="document-row">  <a href="/system/files/${folder}/${file}.pdf" download target="_blank">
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

// After a race the FIA files some documents in another folder, under titles typed less evenly
const late = (file, title, stamp) => row(file, plain(title), stamp, "documents");

const USUAL = { ...PAGES };

/** Serves an event with these documents for one test; `pdfs` holds their text by file name */
function serveEvent(t, rows, pdfs = {}) {
  PAGES[SEASON] = `<div class="event-title active">Example Grand Prix</div>${rows.join("")}`;
  for (const [file, text] of Object.entries(pdfs)) PAGES[`/system/files/documents/${file}.pdf`] = text;
  t.after(() => {
    for (const url of Object.keys(PAGES)) delete PAGES[url];
    Object.assign(PAGES, USUAL);
  });
}

test("lists the documents the FIA files in its other folder", async (t) => {
  serveEvent(t, [
    late("points", "DOC 7 -Championship Points", "02.12.26 11:45"),
    row("classification", plain("Doc 6 - Final Race Classification"), "29.11.26 18:28"),
  ]);

  const [event] = JSON.parse(await run()).events;

  assert.deepEqual(event.documents.map((d) => [d.num, d.title, d.published]), [
    [7, "Championship Points", "2026-12-02T10:45:00.000Z"],
    [6, "Final Race Classification", "2026-11-29T17:28:00.000Z"],
  ]);
});

// A right of review is decided in a letter, not in the stewards' usual table
const rejected = `
From          The Stewards                                   Document     12
To            The Team Manager                               Date         02 December 2026
              Example Racing

The Stewards have received a petition from Example Racing for them to review, in accordance with
Article 14, the Decision as per Document no. 9.

The Stewards, having summoned (Documents 10 and 11) and heard the team representatives and the FIA
representatives, determine the following:

Decision 1: The petition of review is admissible.

Reason:
  1. The Stewards fined another competitor €5,000 in an earlier case, which is not a precedent.

  2. The absence of one criterion is, on its own, sufficient for the petition to be rejected.

Decision 2: The petition does not meet the standard required, namely there is not a
significant and relevant new element which was unavailable to the parties seeking the
review. The deposit is kept.

In accordance with Article 14.3, this Decision 2 is not appealable.
`;
const REVIEW = [
  late("review", "DOC 12 - Decision - Example Racing Right of Review (Document 9)", "02.12.26 09:15"),
  late("summons_fia", "DOC 11 -Summons - FIA - Right of Review (Document 9)", "01.12.26 11:45"),
  late("summons_car", "DOC 10 - Summons - Car 99 - Right of Review (Document 9)", "01.12.26 11:30"),
];

test("reads a right-of-review decision from its letter, with the car its summonses name", async (t) => {
  serveEvent(t, REVIEW, { review: rejected });

  const [event] = JSON.parse(await run()).events;

  assert.deepEqual(event.stewards, [
    {
      num: 12,
      title: "Decision - Example Racing Right of Review (Document 9)",
      url: event.documents[0].url,
      published: "2026-12-02T08:15:00.000Z",
      cars: ["99"],
      fact: "Example Racing Right of Review (Document 9)",
      decision:
        "The petition does not meet the standard required, namely there is not a significant and relevant new element which was unavailable to the parties seeking the review.",
      kind: "info",
      label: "Review rejected",
    },
  ]);
  assert.deepEqual(event.pending, []);
});

// An accepted review takes two letters. The second lays its decisions out differently, and its title
// doesn't mention the review.
const accepted = `
The Stewards, having examined the petitions, summoned and heard the team representatives (Documents
numbered 8 & 10, and 11) determine the following:

Decision 1: The petition of review is admissible.

Decision 2: There is a significant and relevant new element which was unavailable to the
Stewards at the time of the decision in Document 9, no hearing having been conducted.

Decision 3: The deposit is returned.

A request for a Right of Review may be rejected for other reasons.
`;
const rescinded = `
1. The Stewards, having received a petition for a Right of Review (Document 9), having summoned
     (Documents 10 and 11) representatives of the following parties:
     Example Racing, which asked that the penalty be rescinded.

 DECISION 1
 2. In relation to the penalty applied to Car 99 in Document 9, we determine that:
        a. The penalty be rescinded.
        b. The classification shall be amended.
`;

test("reads an accepted review, and the decision that then lifts the penalty", async (t) => {
  serveEvent(
    t,
    [
      late("lifted", "DOC 13 - Decision - Car 99", "03.12.26 14:15"),
      late("review", "DOC 12 - Decision - Example Racing Right of Review", "02.12.26 14:15"),
      ...REVIEW.slice(1),
      // Neither names the car: the letters cite one that isn't about the review, and not the other
      late("ordinary", "DOC 8 - Summons - Car 97 - Alleged unsafe release", "30.11.26 11:30"),
      late("earlier", "DOC 7 - Summons - Car 96 - Right of Review (Document 3)", "30.11.26 11:00"),
    ],
    { lifted: rescinded, review: accepted }
  );

  const [event] = JSON.parse(await run()).events;

  assert.deepEqual(event.stewards.map((s) => [s.num, s.cars, s.fact, s.kind, s.label]), [
    [13, ["99"], "Right of Review", "info", "Penalty rescinded"],
    [12, ["99"], "Example Racing Right of Review", "info", "Review accepted"],
  ]);
  assert.match(event.stewards[1].decision, /^There is a significant and relevant new element .* having been conducted\.$/);
});

// The FIA writes these letters by hand, and a wrong label would stay in the published file
const ASKED = "The petition requested that:\n     a. The penalty be rescinded.\n";
for (const [what, letter, label, decision] of [
  [
    "a refusal that repeats the test in full",
    "Decision 1: The petition does not meet the standard required, namely that there is a significant and relevant new element.",
    "Review rejected",
  ],
  [
    "a plain refusal, then the deposit",
    "Decision 1: There is not a significant and relevant new element.\n\nDecision 2: The deposit is retained.",
    "Review rejected",
    "There is not a significant and relevant new element.",
  ],
  [
    "a refusal of what the team asked for",
    `${ASKED}\nDecision 1: The petition is admissible.\n\n${ASKED}\nDecision 2: The petition is dismissed.`,
    "Review rejected",
  ],
  [
    "an accepted review with another request refused",
    "Decision 1: There is a significant and relevant new element.\n\nDecision 2: The request to suspend the penalty is denied.",
    "Review accepted",
    "There is a significant and relevant new element.",
  ],
  [
    "two petitions with different outcomes",
    "Decision 1: There is a significant and relevant new element.\n\nDecision 2: The petition on Document 8 is dismissed.",
    "Right of Review",
  ],
  [
    "a decision that numbers the document under review",
    "Decision 1: The petition to review Document No. 9 does not meet the standard required. The deposit is kept.",
    "Review rejected",
    "The petition to review Document No. 9 does not meet the standard required.",
  ],
  [
    "wording it doesn't know",
    "Decision 1: The Stewards are not satisfied that there is a significant and relevant new element.",
    "Right of Review",
  ],
]) {
  test(`labels a right-of-review letter: ${what}`, async (t) => {
    serveEvent(t, REVIEW, { review: `${letter}\n` });

    const [entry] = JSON.parse(await run()).events[0].stewards;

    assert.equal(entry.label, label);
    if (decision) assert.equal(entry.decision, decision);
  });
}

test("knows a review's letter by its petition when the title doesn't mention one", async (t) => {
  const deposit = "The Stewards received a petition for\nReview.\n\nDecision 1: The Deposit of €20,000 be returned to the Competitor.\n";
  serveEvent(t, [late("deposit", "DOC 12 - Decision - Car 99", "02.12.26 09:15")], { deposit });

  const [entry] = JSON.parse(await run()).events[0].stewards;

  assert.deepEqual([entry.kind, entry.label], ["info", "Right of Review"]); // not a €20k fine
});

test("reads an ordinary decision from its table, even when its reason mentions a right of review", async (t) => {
  const table = `
No / Driver   99 - Alex Example
Competitor    Example Racing
Session       Race
Fact          Car 99 left the track.
Decision      Drop of 3 grid positions.
Reason        Competitors may petition for a Right of Review.
`;
  serveEvent(t, [late("table", "DOC 12 - Infringement - Car 99 - Leaving the track", "02.12.26 09:15")], { table });

  const [event] = JSON.parse(await run()).events;

  assert.deepEqual(event.stewards.map((s) => [s.driver, s.kind, s.label]), [["Alex Example", "grid", "−3 grid places"]]);
  assert.deepEqual(event.nextRaceGrid.map((g) => [g.car, g.places]), [["99", 3]]);
});

test("keeps right-of-review summonses open until a document about the review answers them", async (t) => {
  const fine = "No / Driver   99 - Alex Example\nDecision      The competitor is fined €300.\n";
  const team = late("summons_team", "DOC 13 - Summons - Other Racing - Right of Review (Document 12)", "04.12.26 11:30");
  const open = async (rows, pdfs) => {
    serveEvent(t, rows, pdfs);
    return JSON.parse(await run()).events[0].pending.map((p) => p.num);
  };
  const summonses = REVIEW.slice(1);

  // A later decision about the same car isn't an answer, and nor is the review's other summons
  const unrelated = late("fine", "DOC 12 - Infringement - Car 99 - Pit Lane Speeding", "02.12.26 09:00");
  assert.deepEqual(await open([unrelated, ...summonses], { fine }), [11, 10]);

  // A decision answers the summonses before it, not the next review's
  assert.deepEqual(await open([team, ...REVIEW], { review: rejected }), [13]);
  const untitled = late("lifted", "DOC 12 - Decision - Car 99", "03.12.26 14:15");
  assert.deepEqual(await open([untitled, ...summonses], { lifted: rescinded }), []);

  const adjourned = late("adjourned", "DOC 14 - Hearing Adjournment - Other Racing - Right of Review", "05.12.26 09:00");
  assert.deepEqual(await open([adjourned, team]), [13]);
  const protest = "A Right of Review is a separate procedure.\n\nDecision 1: The protest is dismissed.\n";
  assert.deepEqual(await open([late("protest", "DOC 12 - Decision - Other Racing Protest", "02.12.26 09:00"), ...summonses], { protest }), [11, 10]);

  const withdrawal = late("withdrawal", "DOC 14 - Other Racing - Withdrawal Right of Review", "05.12.26 09:00");
  const ordinary = late("ordinary", "DOC 12 - Summons - Car 98 - Alleged unsafe release", "02.12.26 09:00");
  assert.deepEqual(await open([withdrawal, team, ordinary]), [12]);
});

test("reads a right-of-review decision once, and keeps its summonses closed after that", async (t) => {
  serveEvent(t, REVIEW, { review: rejected });
  const prev = JSON.parse(await run());
  delete PAGES["/system/files/documents/review.pdf"]; // reading it again would fail

  assert.deepEqual(JSON.parse(await run({ prev })), prev);
});

// Two drivers are summoned over one incident, and the decision's title and table name one of them
const collision = `
The Stewards, having received a report from the Technical Delegate (document 9), summoned (documents
11 & 12) and heard from the drivers and team representatives, determine the following:

No / Driver   99 - Alex Example
Competitor    Example Racing
Session       Race
Fact          Car 99 made contact with another car.
Decision      5 second time penalty.
Reason        Unlike the incident in document 10, the contact was avoidable.
`;

test("closes every summons a decision cites, and no other", async (t) => {
  serveEvent(
    t,
    [
      late("collision", "DOC 13 - Infringement - Car 99 - Causing a collision", "29.11.26 18:18"),
      late("summons_98", "DOC 12 - Summons - Car 98 - Alleged causing a collision", "29.11.26 16:09"),
      late("summons_99", "DOC 11 - Summons - Car 99 - Alleged causing a collision", "29.11.26 16:08"),
      late("summons_97", "DOC 10 - Summons - Car 97 - Alleged unsafe release", "29.11.26 15:40"),
      late("report", "DOC 9 - Car 96 - Technical report", "29.11.26 15:30"),
    ],
    { collision }
  );

  const first = JSON.parse(await run());
  const [event] = first.events;
  assert.deepEqual(event.pending.map((p) => p.num), [10]);
  // The penalised driver stays first: the app shows one name
  assert.deepEqual([event.stewards[0].car, event.stewards[0].cars], ["99", ["99", "98"]]);

  // Still closed once the decision is reused instead of read
  assert.deepEqual(JSON.parse(await run({ prev: first })), first);
});
