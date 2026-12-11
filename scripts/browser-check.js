#!/usr/bin/env node
/*
 * 可选浏览器冒烟测试（不属于运行时依赖）。
 *
 * 准备：
 *   mkdir -p /tmp/datafix-e2e && cd /tmp/datafix-e2e
 *   npm init -y && npm i playwright
 *   npx playwright install chromium
 *
 * 运行（在 DataFix 目录）：
 *   NODE_PATH=/tmp/datafix-e2e/node_modules node scripts/browser-check.js
 *   可选：DATAFIX_URL=http://127.0.0.1:18474 SHOT_DIR=/tmp/datafix-shots
 *
 * 检查：四个页面无控制台错误/失败请求/外部请求/非 GET 请求；
 *       MyData 导入 CSV、SheetCompare 双文件差异、anonymizer Pyodide 就绪与 Service Worker。
 */
const { chromium } = require("playwright");
const fs = require("fs");
const os = require("os");
const path = require("path");

const BASE = (process.env.DATAFIX_URL || "http://127.0.0.1:18474").replace(/\/$/, "");
const SHOT_DIR = process.env.SHOT_DIR || path.join(os.tmpdir(), "datafix-shots");
const TMP = fs.mkdtempSync(path.join(os.tmpdir(), "datafix-e2e-"));
fs.mkdirSync(SHOT_DIR, { recursive: true });

const csvA = "id,name,amount\n1,Alice,100\n2,Bob,200\n";
const csvB = "id,name,amount\n1,Alice,100\n2,Bobby,250\n3,Carol,300\n";
const fileA = path.join(TMP, "a.csv");
const fileB = path.join(TMP, "b.csv");
fs.writeFileSync(fileA, csvA);
fs.writeFileSync(fileB, csvB);

async function open(browser, label) {
  const page = await browser.newPage({ viewport: { width: 1360, height: 900 } });
  const log = { label, consoleErrors: [], pageErrors: [], failed: [], external: [], nonGet: [] };
  page.on("console", (m) => { if (m.type() === "error") log.consoleErrors.push(m.text()); });
  page.on("pageerror", (e) => log.pageErrors.push(String(e)));
  page.on("requestfailed", (r) => log.failed.push(`${r.method()} ${r.url()} :: ${r.failure()?.errorText}`));
  page.on("request", (r) => {
    try {
      if (new URL(r.url()).origin !== new URL(BASE).origin) log.external.push(`${r.method()} ${r.url()}`);
    } catch {}
    if (r.method() !== "GET") log.nonGet.push(`${r.method()} ${r.url()}`);
  });
  return { page, log };
}

(async () => {
  const browser = await chromium.launch();
  const logs = [];

  {
    const { page, log } = await open(browser, "landing");
    await page.goto(`${BASE}/`, { waitUntil: "load", timeout: 30000 });
    await page.waitForSelector("text=DataFix", { timeout: 10000 });
    if ((await page.locator("article.card").count()) !== 3) log.pageErrors.push("首页卡片数量不是 3");
    await page.screenshot({ path: path.join(SHOT_DIR, "landing.png"), fullPage: true });
    logs.push(log);
    await page.close();
  }

  {
    const { page, log } = await open(browser, "mydata");
    await page.goto(`${BASE}/mydata/`, { waitUntil: "load", timeout: 60000 });
    await page.waitForFunction(() => document.body.innerText.includes("MyData"), null, { timeout: 30000 });
    await page.locator('input[type="file"]').first().setInputFiles([fileA]);
    await page.waitForFunction(() => document.body.innerText.includes("Alice"), null, { timeout: 30000 });
    let body = await page.evaluate(() => document.body.innerText);
    if (!body.includes("Bob")) log.pageErrors.push("MyData 未显示 Bob 行");
    // 真实 XLSX 导入（xlsx 已在构建时覆盖为 0.20.3）
    await page.locator('input[type="file"]').first().setInputFiles([path.join(__dirname, "fixtures", "sample.xlsx")]);
    await page.waitForFunction(() => document.body.innerText.includes("赵六"), null, { timeout: 30000 });
    body = await page.evaluate(() => document.body.innerText);
    if (!body.includes("Sun Qi") || !body.includes("123.45")) log.pageErrors.push("MyData 未正确解析 XLSX");
    await page.screenshot({ path: path.join(SHOT_DIR, "mydata.png"), fullPage: true });
    logs.push(log);
    await page.close();
  }

  {
    const { page, log } = await open(browser, "sheetcompare");
    await page.goto(`${BASE}/sheetcompare/`, { waitUntil: "load", timeout: 60000 });
    await page.waitForFunction(() => document.body.innerText.includes("SheetCompare"), null, { timeout: 30000 });
    const inputs = page.locator('input[type="file"]');
    if ((await inputs.count()) < 2) log.pageErrors.push("SheetCompare 文件输入数量异常");
    await inputs.nth(0).setInputFiles([fileA]);
    await inputs.nth(1).setInputFiles([fileB]);
    await page.waitForFunction(() => document.body.innerText.includes("Bobby"), null, { timeout: 30000 });
    const body = await page.evaluate(() => document.body.innerText);
    if (!body.includes("Carol")) log.pageErrors.push("SheetCompare 未显示新增行 Carol");
    await page.screenshot({ path: path.join(SHOT_DIR, "sheetcompare.png"), fullPage: true });
    logs.push(log);
    await page.close();
  }

  {
    const { page, log } = await open(browser, "anonymizer");
    await page.goto(`${BASE}/anonymizer/`, { waitUntil: "load", timeout: 60000 });
    await page.waitForFunction(
      () => document.querySelector("#status")?.textContent?.includes("Ready."),
      null,
      { timeout: 300000 }
    );
    const sw = await page.evaluate(async () =>
      "serviceWorker" in navigator ? (await navigator.serviceWorker.getRegistrations()).length : -1
    );
    if (sw < 1) log.pageErrors.push("Service Worker 未注册");
    console.log(`anonymizer: ${await page.locator("#status").innerText()}（SW: ${sw}）`);
    await page.screenshot({ path: path.join(SHOT_DIR, "anonymizer.png"), fullPage: true });
    logs.push(log);
    await page.close();
  }

  await browser.close();
  fs.rmSync(TMP, { recursive: true, force: true });

  let failed = 0;
  for (const log of logs) {
    const issues = [];
    if (log.consoleErrors.length) issues.push(`console: ${JSON.stringify(log.consoleErrors)}`);
    if (log.pageErrors.length) issues.push(`page: ${JSON.stringify(log.pageErrors)}`);
    if (log.failed.length) issues.push(`failed: ${JSON.stringify(log.failed)}`);
    if (log.external.length) issues.push(`external: ${JSON.stringify(log.external)}`);
    if (log.nonGet.length) issues.push(`non-GET: ${JSON.stringify(log.nonGet)}`);
    if (issues.length) {
      failed++;
      console.log(`[FAIL] ${log.label}`);
      for (const i of issues) console.log("  - " + i);
    } else {
      console.log(`[ok] ${log.label}`);
    }
  }
  console.log(failed ? `浏览器冒烟失败：${failed} 个页面` : "浏览器冒烟通过");
  process.exit(failed ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(2); });
