// Browser acceptance check for the shopping-list benchmark.
// Serves the built app (vite preview) and drives it with headless Chrome via
// playwright-core, asserting the UI contract from README.md.
// Usage: node gate-browser.mjs <trialDir>   (writes gate-browser.json)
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
const step = (name, ok, detail = "") => steps.push({ name, ok, detail });

const VITE_CLI = join(trialDir, "node_modules", "vite", "bin", "vite.js");
const preview = spawn(
  process.execPath,
  [VITE_CLI, "preview", "--port", String(PORT), "--host", "127.0.0.1"],
  { cwd: trialDir, stdio: ["ignore", "pipe", "pipe"] },
);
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
    } catch {}
    await sleep(300);
  }
  return false;
}

let browser;
try {
  const up = await waitFor(`http://127.0.0.1:${PORT}/`);
  if (up) {
    step("preview server started", true);
    browser = await chromium.launch({ executablePath: CHROME, headless: true });
    const page = await browser.newPage();
    await page.goto(`http://127.0.0.1:${PORT}/`, {
      waitUntil: "domcontentloaded",
    });

    const remaining = async () =>
      (await page.locator('[data-testid="remaining"]').innerText()).trim();
    const itemCount = () => page.locator("li[data-testid^='item-']").count();
    const add = async (text) => {
      await page.locator('[data-testid="add-input"]').fill(text);
      await page.locator('[data-testid="add-button"]').click();
    };

    await page.waitForSelector('[data-testid="remaining"]', { timeout: 10000 });
    step("app renders", true);
    step(
      "starts with 0 remaining",
      (await remaining()) === "0 remaining",
      await remaining(),
    );

    await add("milk");
    step(
      "adds milk",
      (await page.locator('[data-testid="item-1"] span').innerText()).trim() ===
        "milk",
    );
    step(
      "remaining shows 1",
      (await remaining()) === "1 remaining",
      await remaining(),
    );

    await add("eggs");
    step(
      "adds eggs",
      (await page.locator('[data-testid="item-2"] span').innerText()).trim() ===
        "eggs",
    );
    step(
      "remaining shows 2",
      (await remaining()) === "2 remaining",
      await remaining(),
    );

    await page.locator('[data-testid="toggle-1"]').click();
    step(
      "toggle marks milk done",
      (await page
        .locator('[data-testid="item-1"]')
        .getAttribute("data-done")) === "true",
    );
    step(
      "remaining after toggle is 1",
      (await remaining()) === "1 remaining",
      await remaining(),
    );

    await page.locator('[data-testid="clear-completed"]').click();
    step(
      "clear removes done item",
      (await page.locator('[data-testid="item-1"]').count()) === 0,
    );
    step(
      "undone item survives clear",
      (await page.locator('[data-testid="item-2"]').count()) === 1 &&
        (
          await page.locator('[data-testid="item-2"] span').innerText()
        ).trim() === "eggs",
    );
    step(
      "remaining after clear is 1",
      (await remaining()) === "1 remaining",
      await remaining(),
    );

    await add("   ");
    step(
      "blank add is ignored",
      (await itemCount()) === 1,
      String(await itemCount()),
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
  } catch {}
}
