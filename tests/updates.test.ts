// Tests for extensions/updates.ts.
// Run: NODE_PATH=tests/stubs npx tsx --test tests/updates.test.ts
//
// updates.ts resolves @earendil-works/* through pi's module graph at runtime;
// here NODE_PATH points require() at tests/stubs instead. The stub matchesKey
// is identity, so handleInput() takes key ids ("up", "escape") directly.

import { mkdirSync, mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { describe, test } from "node:test";
import assert from "node:assert/strict";

// updates.ts reads HOME at module load — point it at a fixture tree first.
const HOME = mkdtempSync(join(tmpdir(), "pi-crust-updates-"));
process.env.HOME = HOME;
const AGENT = join(HOME, ".pi", "agent");
const pkgDir = (name: string) => join(AGENT, "npm", "node_modules", name);
mkdirSync(pkgDir("foo"), { recursive: true });
mkdirSync(pkgDir("@scope/bar"), { recursive: true });
writeFileSync(
  join(AGENT, "settings.json"),
  JSON.stringify({
    packages: [
      "npm:foo@1.0.0",
      { source: "npm:@scope/bar@2.0.0" },
      { source: "git:something/else" },
      "npm:not-installed@1.0.0",
    ],
  }),
);
writeFileSync(
  join(pkgDir("foo"), "package.json"),
  JSON.stringify({ name: "foo", version: "1.0.0" }),
);
writeFileSync(
  join(pkgDir("@scope/bar"), "package.json"),
  JSON.stringify({ name: "@scope/bar", version: "2.0.0" }),
);

// CJS require so HOME above is set before the module loads.
declare const require: (id: string) => any;
const updates = require("../extensions/updates.ts");
const { newer, installedPackages, latestOf, checkOutdated, changelogFor } =
  updates;
const ChangelogPager = updates.ChangelogPager;
const register = updates.default;

// --- fetch stubbing ------------------------------------------------------

type Route = (url: string) => unknown | undefined;
/** Install a fetch stub; routes return JSON bodies (first match wins). */
function stubFetch(...routes: Route[]) {
  (globalThis as any).fetch = async (url: string) => {
    for (const route of routes) {
      const body = route(url);
      if (body !== undefined) return { ok: true, json: async () => body };
    }
    throw new Error(`unstubbed fetch: ${url}`);
  };
}
const distTags = (tags: Record<string, string>) => (url: string) => {
  const m = url.match(/-\/package\/(.+)\/dist-tags$/);
  return m ? { latest: tags[decodeURIComponent(m[1])] } : undefined;
};

// --- newer ---------------------------------------------------------------

describe("newer", () => {
  test("compares numeric triplets", () => {
    assert.equal(newer("2.0.0", "1.9.9"), true);
    assert.equal(newer("1.10.0", "1.9.0"), true);
    assert.equal(newer("1.0.1", "1.0.0"), true);
    assert.equal(newer("1.0.0", "1.0.1"), false);
    assert.equal(newer("1.0.0", "1.0.0"), false);
  });
  test("ignores prerelease tags (documented behavior)", () => {
    assert.equal(newer("1.0.0", "1.0.0-beta.1"), false);
    assert.equal(newer("1.0.1-rc.1", "1.0.0"), true);
  });
});

// --- installedPackages ---------------------------------------------------

describe("installedPackages", () => {
  test("reads npm sources from settings.json, versions from node_modules", () => {
    assert.deepEqual(installedPackages(), [
      { name: "foo", version: "1.0.0" },
      { name: "@scope/bar", version: "2.0.0" },
    ]);
  });
});

// --- latestOf / checkOutdated --------------------------------------------

describe("latestOf", () => {
  test("returns the latest dist-tag", async () => {
    stubFetch(distTags({ foo: "1.2.0" }));
    assert.equal(await latestOf("foo"), "1.2.0");
  });
  test("returns undefined on HTTP error", async () => {
    (globalThis as any).fetch = async () => ({
      ok: false,
      json: async () => ({ error: "Not found" }),
    });
    assert.equal(await latestOf("foo"), undefined);
  });
  test("returns undefined offline", async () => {
    (globalThis as any).fetch = async () => {
      throw new Error("offline");
    };
    assert.equal(await latestOf("foo"), undefined);
  });
});

describe("checkOutdated", () => {
  test("lists only packages behind their dist-tag", async () => {
    stubFetch(distTags({ foo: "1.2.0", "@scope/bar": "2.0.0" }));
    assert.deepEqual(await checkOutdated(), [
      { name: "foo", current: "1.0.0", latest: "1.2.0" },
    ]);
  });
});

// --- changelogFor ---------------------------------------------------------

const registryDoc = {
  versions: {
    "0.9.0": {},
    "1.0.0": {},
    "1.1.0": {},
    "1.2.0": {},
    "2.0.0": {},
    "2.1.0": {}, // beyond latest — excluded
  },
  time: { "1.1.0": "2026-01-05T10:00:00Z", "2.0.0": "2026-03-01T09:00:00Z" },
  repository: { url: "git+https://github.com/me/repo.git" },
};
const longBody = "x".repeat(3000);
const releases = [
  { tag_name: "v2.0.0", body: longBody },
  { tag_name: "repo@1.2.0", body: "Patch notes" },
];
const registryRoute = (doc: unknown) => (url: string) =>
  /registry\.npmjs\.org\/foo$/.test(url) ? doc : undefined;
const releasesRoute = (rel: unknown) => (url: string) =>
  url.includes("api.github.com/repos/me/repo/releases") ? rel : undefined;
const outdatedFoo = { name: "foo", current: "1.0.0", latest: "2.0.0" };

describe("changelogFor", () => {
  test("lists every version in (current, latest], newest first, uncapped", async () => {
    stubFetch(registryRoute(registryDoc), releasesRoute(releases));
    const md = await changelogFor(outdatedFoo);
    const headings = [...md.matchAll(/^### ([\d.]+)/gm)].map((m) => m[1]);
    assert.deepEqual(headings, ["2.0.0", "1.2.0", "1.1.0"]);
    assert.ok(!md.includes("older version(s)"));
    assert.ok(md.includes("### 1.1.0 (2026-01-05)"));
  });
  test("matches GitHub release notes by tag suffix, bodies untruncated", async () => {
    stubFetch(registryRoute(registryDoc), releasesRoute(releases));
    const md = await changelogFor(outdatedFoo);
    assert.ok(md.includes(longBody)); // v-prefix tag, full 3000-char body
    assert.ok(md.includes("Patch notes")); // monorepo-style tag
    assert.ok(md.includes("_no release notes_")); // 1.1.0 has no release
    assert.ok(md.includes(`install.sh pin to 2.0.0`));
  });
  test("falls back to an npmjs link when no notes are found", async () => {
    stubFetch(registryRoute({ ...registryDoc, repository: undefined }));
    const md = await changelogFor(outdatedFoo);
    assert.ok(
      md.includes("https://www.npmjs.com/package/foo?activeTab=versions"),
    );
  });
});

// --- ChangelogPager --------------------------------------------------------

const mdOf = (n: number) =>
  Array.from({ length: n }, (_, i) => `line${i}`).join("\n");
// tui stub: rows 16 → viewport = max(5, 16 - 6) = 10
const makePager = (pages: Array<{ o: any; md: string }>) =>
  new ChangelogPager(
    pages,
    { terminal: { rows: 16, columns: 80 }, requestRender() {} },
    { fg: (_c: string, t: string) => t },
  );
const twoPages = () => [
  { o: outdatedFoo, md: mdOf(30) },
  { o: { name: "@scope/bar", current: "2.0.0", latest: "3.0.0" }, md: mdOf(3) },
];
const bodyOf = (lines: string[]) => lines.slice(2, -2);

describe("ChangelogPager", () => {
  test("renders header, separators, viewport-sized body, and hints", () => {
    const lines = makePager(twoPages()).render(80);
    assert.equal(lines[0], " foo 1.0.0→2.0.0 (1/2)");
    assert.deepEqual(
      bodyOf(lines),
      Array.from({ length: 10 }, (_, i) => `line${i}`),
    );
    assert.ok(lines.at(-1)!.includes("↑↓ scroll"));
    assert.ok(lines.at(-1)!.includes("33%")); // 10 of 30 lines visible
  });

  test("arrow keys scroll and clamp at both ends", () => {
    const pager = makePager(twoPages());
    pager.handleInput("up"); // clamped at top
    assert.equal(bodyOf(pager.render(80))[0], "line0");
    pager.handleInput("down");
    pager.handleInput("down");
    assert.equal(bodyOf(pager.render(80))[0], "line2");
    for (let i = 0; i < 99; i++) pager.handleInput("down");
    assert.equal(bodyOf(pager.render(80))[0], "line20"); // 30 - viewport
    pager.handleInput("home");
    assert.equal(bodyOf(pager.render(80))[0], "line0");
  });

  test("space/b page by a viewport", () => {
    const pager = makePager(twoPages());
    pager.handleInput("space");
    assert.equal(bodyOf(pager.render(80))[0], "line10");
    pager.handleInput("b");
    assert.equal(bodyOf(pager.render(80))[0], "line0");
  });

  test("left/right switch packages and reset scroll; right past last closes", () => {
    const pager = makePager(twoPages());
    let closed = false;
    pager.onClose = () => (closed = true);
    pager.handleInput("down");
    pager.handleInput("right");
    assert.equal(pager.render(80)[0], " @scope/bar 2.0.0→3.0.0 (2/2)");
    pager.handleInput("left");
    assert.equal(bodyOf(pager.render(80))[0], "line0"); // scroll was reset
    pager.handleInput("left"); // clamped at first page
    assert.equal(pager.render(80)[0], " foo 1.0.0→2.0.0 (1/2)");
    pager.handleInput("right");
    pager.handleInput("right");
    assert.equal(closed, true);
  });

  test("u fires onUpgrade for the current page", () => {
    const pager = makePager(twoPages());
    let upgraded: any;
    pager.onUpgrade = (o: any) => (upgraded = o);
    pager.handleInput("right");
    pager.handleInput("u");
    assert.equal(upgraded.name, "@scope/bar");
  });

  test("q and escape close; busy locks all input and shows only status", () => {
    const pager = makePager(twoPages());
    let closed = 0;
    pager.onClose = () => closed++;
    pager.handleInput("q");
    pager.handleInput("escape");
    assert.equal(closed, 2);
    pager.setStatus("Installing…", true);
    pager.handleInput("q");
    pager.handleInput("down");
    assert.equal(closed, 2); // still 2 — input held
    const lines = pager.render(80);
    assert.equal(lines.at(-1), " Installing…");
    assert.equal(bodyOf(lines)[0], "line0"); // no scroll happened
  });
});

// --- extension wiring -------------------------------------------------------

type Sent = { customType: string; content: string; display: boolean };
function makePi() {
  const calls = { exec: [] as string[][], sent: [] as Sent[] };
  let command: any;
  let sessionStart: any;
  const pi = {
    on: (_e: string, h: any) => (sessionStart = h),
    registerCommand: (_n: string, cmd: any) => (command = cmd),
    sendMessage: (msg: Sent) => calls.sent.push(msg),
    exec: async (cmd: string, args: string[]) => {
      calls.exec.push([cmd, ...args]);
      return { stdout: "", stderr: "", code: 0 };
    },
  };
  register(pi);
  return {
    calls,
    handler: () => command.handler,
    sessionStart: () => sessionStart,
  };
}
const notifyRecorder = () => {
  const notices: string[] = [];
  return { notices, notify: (m: string) => notices.push(m) };
};

describe("extension", () => {
  test("startup notice lists outdated packages", async () => {
    stubFetch(distTags({ foo: "1.2.0", "@scope/bar": "2.0.0" }));
    const { sessionStart } = makePi();
    const { notices, notify } = notifyRecorder();
    sessionStart()({ reason: "startup" }, { hasUI: true, ui: { notify } });
    await new Promise((r) => setTimeout(r, 0));
    assert.equal(notices.length, 1);
    assert.ok(notices[0].includes("foo 1.0.0→1.2.0"));
    assert.ok(notices[0].includes("/updates to review"));
  });

  test("headless /updates <pkg> dumps the changelog into the session", async () => {
    stubFetch(
      distTags({ foo: "2.0.0" }),
      registryRoute(registryDoc),
      releasesRoute(releases),
    );
    const { calls, handler } = makePi();
    const { notify } = notifyRecorder();
    await handler()("foo", { hasUI: false, ui: { notify } });
    assert.equal(calls.sent.length, 1);
    assert.ok(calls.sent[0].content.startsWith("## foo 1.0.0 → 2.0.0"));
  });

  test("/updates warns on unknown or up-to-date packages", async () => {
    stubFetch(distTags({ "@scope/bar": "2.0.0" }));
    const { handler } = makePi();
    const { notices, notify } = notifyRecorder();
    await handler()("nope", { hasUI: false, ui: { notify } });
    await handler()("bar", { hasUI: false, ui: { notify } }); // suffix match
    assert.ok(notices[0].includes("not an installed stack package"));
    assert.ok(notices[1].includes("is up to date"));
  });

  test("pager upgrade runs pi install, retries with min-release-age bypass", async () => {
    stubFetch(
      distTags({ foo: "2.0.0" }),
      registryRoute(registryDoc),
      releasesRoute(releases),
    );
    const { calls, handler } = makePi();
    const { notify } = notifyRecorder();
    let pager: any;
    const ctx = {
      hasUI: true,
      ui: {
        notify,
        custom: (factory: any) =>
          new Promise((resolve) => {
            pager = factory(
              { terminal: { rows: 16, columns: 80 }, requestRender() {} },
              { fg: (_c: string, t: string) => t },
              {},
              resolve,
            );
          }),
      },
    };
    const run = handler()("foo", ctx);
    await new Promise((r) => setTimeout(r, 0)); // let prefetch settle
    pager.handleInput("u");
    await new Promise((r) => setTimeout(r, 0)); // let exec settle
    assert.deepEqual(calls.exec, [["pi", "install", "npm:foo@2.0.0"]]);
    assert.ok(
      pager.render(80).at(-1)!.includes("installed — bump the install.sh pin"),
    );
    pager.handleInput("q");
    await run;
  });
});
