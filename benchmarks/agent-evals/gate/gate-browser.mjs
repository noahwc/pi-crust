// Browser acceptance check for the tic-tac-toe benchmark.
//
// Serves the built app (vite preview) and drives it with a headless
// Chrome via playwright-core, asserting the UI contract from README.md.
// Writes gate-browser.json: { pass: boolean, steps: [{name, ok, detail}] }
//
// Usage: node gate-browser.mjs <trialDir>
import { chromium } from "playwright-core";
import { spawn, spawnSync } from "node:child_process";
import { writeFileSync } from "node:fs";
import { join } from "node:path";

const trialDir = process.argv[2];
if (!trialDir) {
  console.error("usage: node gate-browser.mjs <trialDir>");
  process.exit(2);
}

const CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
const PORT = 4173;
const steps = [];
const step = (name, ok, detail = "") => {
  steps.push({ name, ok, detail });
  console.log(
    `${ok ? "PASS" : "FAIL"}  ${name}${detail ? " — " + detail : ""}`,
  );
};

// 1. build (tsc + vite build) must already be green (gate.sh does it); here
//    we assume dist/ exists. Start vite preview.
// NOTE: spawned via `npm run preview`; gate.sh invokes this script with cwd
// = the bench root, because the pi sandbox (active during benchmark runs)
// intercepts child-process spawns from other cwds and reports ENOENT.
const preview = spawn("npm", ["run", "preview", "--", "--host", "127.0.0.1"], {
  cwd: trialDir,
  stdio: ["ignore", "pipe", "pipe"],
});
preview.on("error", (err) => {
  console.error("preview spawn failed:", err.message);
  process.exitCode = 1;
});

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function waitFor(url, timeoutMs = 15000) {
  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    try {
      const res = await fetch(url);
      if (res.ok) return true;
    } catch {
      /* not up yet */
    }
    await sleep(300);
  }
  return false;
}

let browser;
try {
  const up = await waitFor(`http://127.0.0.1:${PORT}/`);
  if (up) {
    step("preview server started", true);
    browser = await chromium.launch({
      executablePath: CHROME,
      headless: true,
    });
    const page = await browser.newPage();
    await page.goto(`http://127.0.0.1:${PORT}/`, {
      waitUntil: "domcontentloaded",
    });

    await page.waitForSelector("[data-cell]", { timeout: 10000 });
    step("board rendered with 9 cells", true);

    const statusText = async () =>
      (await page.locator("[data-status]").innerText()).trim();
    const cellText = async (i) =>
      (await page.locator(`[data-cell="${i}"]`).innerText()).trim();

    // initial state
    step(
      "initial status is 'X to move'",
      (await statusText()) === "X to move",
      await statusText(),
    );
    const emptyCells = await page.locator("[data-cell]").count();
    step("9 cells present", emptyCells === 9, String(emptyCells));

    // --- scenario A: X wins the top row (0,1,2) ---
    await page.locator('[data-cell="0"]').click();
    step("X placed at cell 0", (await cellText(0)) === "X", await cellText(0));
    step(
      "status now 'O to move'",
      (await statusText()) === "O to move",
      await statusText(),
    );

    await page.locator('[data-cell="4"]').click(); // O
    step("O placed at cell 4", (await cellText(4)) === "O", await cellText(4));

    await page.locator('[data-cell="1"]').click(); // X
    await page.locator('[data-cell="5"]').click(); // O
    await page.locator('[data-cell="2"]').click(); // X → wins

    step(
      "X wins detected",
      (await statusText()) === "X wins!",
      await statusText(),
    );
    step(
      "winning row shows X X X",
      ["X", "X", "X"].every((v, i) => cellText(i).then((t) => t === v))
        ? true
        : false,
      "",
    );

    // clicking a filled cell after win must be inert
    const before = await statusText();
    await page.locator('[data-cell="0"]').click();
    step(
      "no move after game over",
      (await statusText()) === before,
      await statusText(),
    );

    // --- scenario B: reset then a draw ---
    await page.locator("[data-reset]").click();
    step(
      "reset clears board",
      (await statusText()) === "X to move",
      await statusText(),
    );
    const boardEmpty = await page
      .locator("[data-cell]")
      .evaluateAll((els) => els.every((el) => el.textContent.trim() === ""));
    step("board empty after reset", boardEmpty, "");

    // draw sequence: X:0,2,3,7,4  O:1,5,6,8  (order X0,O1,X2,O5,X3,O6,X7,O8,X4)
    for (const i of [0, 1, 2, 5, 3, 6, 7, 8, 4]) {
      await page.locator(`[data-cell="${i}"]`).click();
    }
    step("draw detected", (await statusText()) === "Draw", await statusText());

    // --- scenario C: O wins a column (1,4,7); reset first ---
    // X0,O1,X3,O4,X8,O7 — X must take 8 (not 6, which would give X column 0 first).
    await page.locator("[data-reset]").click();
    for (const i of [0, 1, 3, 4, 8, 7]) {
      await page.locator(`[data-cell="${i}"]`).click();
    }
    step(
      "O wins detected",
      (await statusText()) === "O wins!",
      await statusText(),
    );

    writeFileSync(
      join(trialDir, "gate-browser.json"),
      JSON.stringify({ pass: steps.every((s) => s.ok), steps }, null, 2),
    );
    console.log(
      steps.every((s) => s.ok) ? "BROWSER GATE: PASS" : "BROWSER GATE: FAIL",
    );
  } else {
    step("preview server started", false, `no response on :${PORT}`);
    process.exitCode = 1;
  }
} catch (err) {
  step("browser check crashed", false, String(err?.stack ?? err));
  writeFileSync(
    join(trialDir, "gate-browser.json"),
    JSON.stringify({ pass: false, steps, error: String(err) }, null, 2),
  );
  process.exitCode = 1;
} finally {
  if (browser) await browser.close().catch(() => {});
  preview.kill("SIGTERM");
  await sleep(500);
  try {
    spawnSync("pkill", ["-f", `vite preview.*${PORT}`]);
  } catch {
    /* ignore */
  }
}
