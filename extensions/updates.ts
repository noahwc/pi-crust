// pi-crust update notifier + changelog viewer — installed by pi-crust.
// On startup: compares every installed npm package against the registry's
// latest dist-tag and shows a one-line notice when updates exist. Pin-aware:
// reads the real installed version from node_modules, so pinned sources
// (npm:pkg@x.y.z) still surface newer releases.
// /updates [pkg]: full-screen pager, one outdated package per page — arrow
// keys scroll the release notes, ←/→ switch packages, u upgrades, q closes.
// (/changelog is taken by a pi builtin.)
//
// Typed structurally on purpose (see omlx.ts): pi injects the real API via
// jiti at runtime; no package.json/npm install needed for editor types.
type Theme = { fg(color: string, text: string): string };
type Tui = {
  terminal: { rows: number; columns: number };
  requestRender(): void;
};
type Ctx = {
  hasUI: boolean;
  ui: {
    notify(msg: string, level?: "info" | "warning" | "error"): void;
    custom<T>(
      factory: (
        tui: Tui,
        theme: Theme,
        keybindings: unknown,
        done: (result?: T) => void,
      ) => unknown,
    ): Promise<T | undefined>;
  };
};
type ExtensionAPI = {
  on(
    event: "session_start",
    handler: (event: { reason: string }, ctx: Ctx) => void | Promise<void>,
  ): void;
  registerCommand(
    name: string,
    cmd: {
      description: string;
      handler: (args: string | undefined, ctx: Ctx) => Promise<void>;
    },
  ): void;
  sendMessage(msg: {
    customType: string;
    content: string;
    display: boolean;
  }): void;
  exec(
    command: string,
    args: string[],
    options?: { timeout?: number },
  ): Promise<{ stdout: string; stderr: string; code: number }>;
};

declare const process: { env: Record<string, string | undefined> };
declare const require: (id: string) => unknown;

const fs = require("node:fs") as {
  readFileSync(p: string, enc: "utf8"): string;
  existsSync(p: string): boolean;
};
// pi-tui + markdown theme resolve through pi's module graph via jiti.
const tuiLib = require("@earendil-works/pi-tui") as {
  Markdown: new (
    text: string,
    paddingX: number,
    paddingY: number,
    theme: unknown,
  ) => { render(width: number): string[] };
  matchesKey(data: string, keyId: string): boolean;
  truncateToWidth(s: string, width: number, ellipsis?: string): string;
};
const { getMarkdownTheme } = require("@earendil-works/pi-coding-agent") as {
  getMarkdownTheme(): unknown;
};

const AGENT = `${process.env.HOME}/.pi/agent`;

type Outdated = { name: string; current: string; latest: string };

const getJSON = (
  url: string,
  timeoutMs: number,
  headers?: Record<string, string>,
): Promise<any> =>
  fetch(url, { headers, signal: AbortSignal.timeout(timeoutMs) }).then((r) =>
    r.json(),
  );

// true if a > b (numeric triplet compare; prerelease tags ignored)
export function newer(a: string, b: string): boolean {
  const pa = a.split(/[.-]/).map(Number);
  const pb = b.split(/[.-]/).map(Number);
  for (let i = 0; i < 3; i++) {
    const d = (pa[i] || 0) - (pb[i] || 0);
    if (d) return d > 0;
  }
  return false;
}

export function installedPackages(): Array<{ name: string; version: string }> {
  const s = JSON.parse(fs.readFileSync(`${AGENT}/settings.json`, "utf8"));
  const names: string[] = (s.packages ?? [])
    .map((x: string | { source: string }) =>
      typeof x === "string" ? x : x.source,
    )
    .filter((src: string) => src.startsWith("npm:"))
    .map((src: string) => src.slice(4).replace(/@[^@/]+$/, ""));
  const out: Array<{ name: string; version: string }> = [];
  for (const name of names) {
    const p = `${AGENT}/npm/node_modules/${name}/package.json`;
    if (!fs.existsSync(p)) continue;
    out.push({ name, version: JSON.parse(fs.readFileSync(p, "utf8")).version });
  }
  return out;
}

export async function latestOf(name: string): Promise<string | undefined> {
  try {
    const tags = await getJSON(
      `https://registry.npmjs.org/-/package/${encodeURIComponent(name)}/dist-tags`,
      4000,
    );
    return tags.latest;
  } catch {
    return undefined; // offline — stay silent
  }
}

export async function checkOutdated(): Promise<Outdated[]> {
  const results = await Promise.all(
    installedPackages().map(async ({ name, version }) => {
      const latest = await latestOf(name);
      return latest && newer(latest, version)
        ? { name, current: version, latest }
        : null;
    }),
  );
  return results.filter((r): r is Outdated => r !== null);
}

export async function changelogFor(o: Outdated): Promise<string> {
  const doc = await getJSON(
    `https://registry.npmjs.org/${encodeURIComponent(o.name)}`,
    8000,
  );
  const between = Object.keys(doc.versions ?? {})
    .filter((v) => newer(v, o.current) && !newer(v, o.latest)) // (current, latest]
    .sort((a, b) => (newer(a, b) ? -1 : 1));
  const dates: Record<string, string> = doc.time ?? {};

  // Release notes from GitHub releases, matched by tag suffix (handles
  // v1.2.3, 1.2.3, and monorepo pkg@1.2.3 tag styles).
  const notes: Record<string, string> = {};
  const repo = String(doc.repository?.url ?? "").match(
    /github\.com[/:]([^/]+)\/([^/.]+)/,
  );
  if (repo) {
    const rel = await getJSON(
      `https://api.github.com/repos/${repo[1]}/${repo[2]}/releases?per_page=100`,
      8000,
      { accept: "application/vnd.github+json", "user-agent": "pi-crust" },
    ).catch(() => null); // no notes — version list below still renders
    if (Array.isArray(rel))
      for (const r of rel)
        for (const v of between)
          if (String(r.tag_name ?? "").endsWith(v))
            notes[v] = String(r.body ?? "").trim();
  }

  const lines = [`## ${o.name} ${o.current} → ${o.latest}`];
  for (const v of between) {
    lines.push(`\n### ${v} (${(dates[v] ?? "").slice(0, 10)})`);
    lines.push(notes[v] || "_no release notes_");
  }
  if (!Object.keys(notes).length)
    lines.push(
      `\nNo GitHub release notes found — see https://www.npmjs.com/package/${o.name}?activeTab=versions`,
    );
  lines.push(
    `\nUpgrading here re-pins settings.json; also bump pi-crust's install.sh pin to ${o.latest}.`,
  );
  return lines.join("\n");
}

// Full-screen pager: owns the keyboard while open, so arrow keys scroll the
// changelog instead of fighting a select dialog. One instance pages every
// outdated package (←/→), so nothing flashes between pages.
export class ChangelogPager {
  private idx = 0;
  private scroll = 0;
  private status = "";
  private busy = false;
  private bodies: Array<{ render(width: number): string[] }>;

  onUpgrade?: (o: Outdated) => void;
  onClose?: () => void;

  constructor(
    private pages: Array<{ o: Outdated; md: string }>,
    private tui: Tui,
    private theme: Theme,
  ) {
    const mdTheme = getMarkdownTheme();
    this.bodies = pages.map((p) => new tuiLib.Markdown(p.md, 1, 0, mdTheme));
  }

  setStatus(s: string, busy: boolean): void {
    this.status = s;
    this.busy = busy;
    this.tui.requestRender();
  }

  private viewport(): number {
    return Math.max(5, this.tui.terminal.rows - 6);
  }

  private scrollBy(n: number): void {
    this.scroll = Math.max(0, this.scroll + n);
    this.tui.requestRender();
  }

  private goto(i: number): void {
    if (i < 0 || this.busy) return;
    if (i >= this.pages.length) {
      this.onClose?.();
      return;
    }
    this.idx = i;
    this.scroll = 0;
    this.tui.requestRender();
  }

  handleInput(data: string): void {
    const k = (id: string) => tuiLib.matchesKey(data, id);
    if (this.busy) return; // install running — hold the page
    if (k("escape") || data === "q") this.onClose?.();
    else if (k("up")) this.scrollBy(-1);
    else if (k("down")) this.scrollBy(1);
    else if (k("pageUp") || data === "b") this.scrollBy(-this.viewport());
    else if (k("pageDown") || k("space")) this.scrollBy(this.viewport());
    else if (k("home")) this.scrollBy(-Infinity);
    else if (k("left")) this.goto(this.idx - 1);
    else if (k("right") || k("enter")) this.goto(this.idx + 1);
    else if (data === "u") this.onUpgrade?.(this.pages[this.idx].o);
  }

  render(width: number): string[] {
    const { o } = this.pages[this.idx];
    const body = this.bodies[this.idx].render(width);
    const vp = this.viewport();
    const max = Math.max(0, body.length - vp);
    this.scroll = Math.min(this.scroll, max);
    const t = this.theme;
    const trunc = (s: string) => tuiLib.truncateToWidth(s, width - 1);

    const pos =
      this.pages.length > 1 ? ` (${this.idx + 1}/${this.pages.length})` : "";
    const pct =
      max === 0
        ? ""
        : ` · ${Math.round(((this.scroll + vp) / body.length) * 100)}%`;
    const hints = this.busy
      ? this.status
      : `${this.status ? `${this.status}  ·  ` : ""}↑↓ scroll · ←→ package · u upgrade · q close${pct}`;

    return [
      t.fg("accent", trunc(` ${o.name} ${o.current}→${o.latest}${pos}`)),
      t.fg("dim", "─".repeat(width)),
      ...body.slice(this.scroll, this.scroll + vp),
      t.fg("dim", "─".repeat(width)),
      t.fg("dim", trunc(` ${hints}`)),
    ];
  }
}

export default function (pi: ExtensionAPI) {
  let cached: Outdated[] | null = null;

  pi.on("session_start", (event, ctx) => {
    if (event.reason !== "startup") return;
    // Fire-and-forget so 22 registry fetches never delay boot.
    void checkOutdated()
      .then((list) => {
        cached = list;
        if (list.length && ctx.hasUI)
          ctx.ui.notify(
            `pi-crust: ${list.length} update(s): ${list
              .map((o) => `${o.name} ${o.current}→${o.latest}`)
              .join(", ")} — /updates to review`,
            "info",
          );
      })
      .catch(() => {});
  });

  // pi install re-pins settings.json to the exact version. npm's
  // min-release-age guard (see install.sh) rejects young exact pins with
  // ETARGET; the pin is the verified control, so bypass it once on failure.
  // Returns an error string, or undefined on success.
  const upgrade = async (o: Outdated): Promise<string | undefined> => {
    const spec = `npm:${o.name}@${o.latest}`;
    let r = await pi.exec("pi", ["install", spec], { timeout: 180000 });
    if (r.code !== 0)
      r = await pi.exec(
        "env",
        ["npm_config_min_release_age=0", "pi", "install", spec],
        { timeout: 180000 },
      );
    if (r.code !== 0)
      return `install failed — ${(r.stderr || r.stdout).trim().split("\n").pop()}`;
    cached = (cached ?? []).filter((c) => c.name !== o.name);
    return undefined;
  };

  pi.registerCommand("updates", {
    description:
      "Page release notes for outdated stack packages, upgrade or leave each (/updates [pkg])",
    handler: async (args, ctx) => {
      const arg = args?.trim();
      let list: Outdated[];
      if (arg) {
        const pkg = installedPackages().find(
          (p) => p.name === arg || p.name.endsWith(`/${arg}`),
        );
        if (!pkg) {
          ctx.ui.notify(`${arg}: not an installed stack package`, "warning");
          return;
        }
        const latest = await latestOf(pkg.name);
        if (!latest) {
          ctx.ui.notify(`${pkg.name}: registry unreachable`, "warning");
          return;
        }
        if (!newer(latest, pkg.version)) {
          ctx.ui.notify(`${pkg.name} ${pkg.version} is up to date`, "info");
          return;
        }
        list = [{ name: pkg.name, current: pkg.version, latest }];
      } else {
        cached ??= await checkOutdated();
        if (!cached.length) {
          ctx.ui.notify("All stack packages are up to date", "info");
          return;
        }
        list = [...cached];
      }

      // Prefetch every page up front so paging has no network gaps (the
      // editor would flash between dialogs while awaiting fetches).
      if (ctx.hasUI)
        ctx.ui.notify(`Fetching ${list.length} changelog(s)…`, "info");
      const pages = await Promise.all(
        list.map(async (o) => ({
          o,
          md: await changelogFor(o).catch(
            () =>
              `## ${o.name} ${o.current} → ${o.latest}\n\n_changelog fetch failed_`,
          ),
        })),
      );

      // Headless: dump pages into the session and stop. (No deliverAs: an
      // idle sendMessage appends immediately — "nextTurn" would queue it
      // invisibly until the next user prompt.)
      if (!ctx.hasUI) {
        for (const p of pages)
          pi.sendMessage({
            customType: "pi-crust-changelog",
            content: p.md,
            display: true,
          });
        return;
      }

      await ctx.ui.custom<void>((tui, theme, _kb, done) => {
        const pager = new ChangelogPager(pages, tui, theme);
        pager.onClose = () => done();
        pager.onUpgrade = (o) => {
          pager.setStatus(`Installing ${o.name}@${o.latest}…`, true);
          void upgrade(o).then((err) =>
            pager.setStatus(
              err
                ? `${o.name}: ${err}`
                : `${o.name}@${o.latest} installed — bump the install.sh pin; restart pi to load`,
              false,
            ),
          );
        };
        return pager;
      });
    },
  });
}
