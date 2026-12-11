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
 *   可选：DATAFIX_URL=https://qinggua123.github.io/DataFix SHOT_DIR=/tmp/datafix-shots
 *
 * 检查：
 *  - 中英对照切换与跨页记忆
 *  - 指南页、示例下载、截图加载
 *  - MyData 导入示例 XLSX
 *  - SheetCompare 对比示例 A/B（新增/删除/修改）
 *  - anonymizer 就绪、加载 employees.csv、勾选列并完成一次脱敏
 */
const { chromium } = require("playwright");
const fs = require("fs");
const os = require("os");
const path = require("path");

const BASE = (process.env.DATAFIX_URL || "http://127.0.0.1:18474").replace(/\/$/, "");
const SHOT_DIR = process.env.SHOT_DIR || path.join(os.tmpdir(), "datafix-shots");
const TMP = fs.mkdtempSync(path.join(os.tmpdir(), "datafix-e2e-"));
fs.mkdirSync(SHOT_DIR, { recursive: true });

async function open(context, label) {
  const page = await context.newPage();
  const log = { label, errors: [], failed: [], external: [], nonGet: [] };
  page.on("console", (m) => { if (m.type() === "error") log.errors.push(m.text()); });
  page.on("pageerror", (e) => log.errors.push(String(e)));
  page.on("requestfailed", (r) => log.failed.push(`${r.method()} ${r.url()} :: ${r.failure()?.errorText}`));
  page.on("request", (r) => {
    try {
      if (new URL(r.url()).origin !== new URL(BASE).origin) log.external.push(`${r.method()} ${r.url()}`);
    } catch {}
    if (r.method() !== "GET") log.nonGet.push(`${r.method()} ${r.url()}`);
  });
  return { page, log };
}

async function sample(page, name) {
  const res = await page.request.get(`${BASE}/samples/${name}`);
  if (!res.ok()) throw new Error(`sample ${name}: HTTP ${res.status()}`);
  const file = path.join(TMP, name);
  fs.writeFileSync(file, await res.body());
  return file;
}

async function expectVisible(locator, label, log) {
  if (!(await locator.isVisible())) log.errors.push(`${label} 应可见但不可见`);
}

async function expectHidden(locator, label, log) {
  if (await locator.isVisible()) log.errors.push(`${label} 应隐藏但可见`);
}

(async () => {
  const browser = await chromium.launch();
  const context = await browser.newContext({ viewport: { width: 1360, height: 900 } });
  const logs = [];

  // 1) 首页：中英对照切换
  {
    const { page, log } = await open(context, "landing");
    await page.goto(`${BASE}/`, { waitUntil: "load", timeout: 30000 });
    await page.waitForSelector("h1", { timeout: 10000 });
    if ((await page.locator("article.card").count()) !== 3) log.errors.push("首页卡片数量不是 3");

    await page.waitForFunction(() => document.documentElement.dataset.lang === "both");
    const zhLead = page.locator(".lead.lang-zh").first();
    const enLead = page.locator(".lead.lang-en").first();
    await expectVisible(zhLead, "默认中文段落", log);
    await expectVisible(enLead, "默认英文段落", log);

    await page.click('[data-set-lang="en"]');
    await page.waitForFunction(() => document.documentElement.dataset.lang === "en");
    await expectHidden(zhLead, "英文模式下的中文段落", log);
    await expectVisible(enLead, "英文模式下的英文段落", log);

    await page.click('[data-set-lang="zh"]');
    await page.waitForFunction(() => document.documentElement.dataset.lang === "zh");
    await expectVisible(zhLead, "中文模式下的中文段落", log);
    await expectHidden(enLead, "中文模式下的英文段落", log);

    await page.click('[data-set-lang="both"]');
    await page.waitForFunction(() => document.documentElement.dataset.lang === "both");
    await expectVisible(zhLead, "对照模式下的中文段落", log);
    await expectVisible(enLead, "对照模式下的英文段落", log);

    const guideHref = page.locator('a[href="guide/"]').first();
    if ((await guideHref.count()) === 0) log.errors.push("首页缺少使用指南链接");
    await page.screenshot({ path: path.join(SHOT_DIR, "landing.png"), fullPage: true });
    // 留下英文模式，验证下一页的 localStorage 记忆
    await page.click('[data-set-lang="en"]');
    await page.waitForFunction(() => document.documentElement.dataset.lang === "en");
    logs.push(log);
    await page.close();
  }

  // 2) 指南：语言记忆、截图、示例下载
  {
    const { page, log } = await open(context, "guide");
    await page.goto(`${BASE}/guide/`, { waitUntil: "load", timeout: 30000 });
    await page.waitForSelector("h1", { timeout: 10000 });
    await page.waitForFunction(() => document.documentElement.dataset.lang === "en");
    const body = await page.evaluate(() => document.body.innerText);
    for (const needle of ["WORKED EXAMPLES", "操作示例", "MyData", "Anonymizer", "SheetCompare"]) {
      if (!body.includes(needle)) log.errors.push(`指南缺少内容：${needle}`);
    }
    await page.click('[data-set-lang="both"]');
    await page.waitForFunction(() => document.documentElement.dataset.lang === "both");

    const imgs = page.locator("figure.shot img");
    const imgCount = await imgs.count();
    if (imgCount < 3) log.errors.push(`指南截图数量异常：${imgCount}`);
    for (let i = 0; i < imgCount; i++) {
      const ok = await imgs.nth(i).evaluate((el) => el.complete && el.naturalWidth > 0);
      if (!ok) log.errors.push(`指南截图未加载：${await imgs.nth(i).getAttribute("src")}`);
    }
    for (const name of ["sales.xlsx", "sales.csv", "employees.csv", "employees.xlsx", "orders-before.csv", "orders-after.csv"]) {
      const res = await page.request.get(`${BASE}/samples/${name}`);
      if (!res.ok()) log.errors.push(`示例下载失败 ${name}: HTTP ${res.status()}`);
    }
    await page.screenshot({ path: path.join(SHOT_DIR, "guide.png"), fullPage: true });
    logs.push(log);
    await page.close();
  }

  // 3) MyData：导入示例 XLSX
  {
    const { page, log } = await open(context, "mydata");
    await page.goto(`${BASE}/mydata/`, { waitUntil: "load", timeout: 60000 });
    await page.waitForFunction(() => document.body.innerText.includes("MyData"), null, { timeout: 30000 });
    const xlsx = await sample(page, "sales.xlsx");
    await page.locator('input[type="file"]').first().setInputFiles([xlsx]);
    await page.waitForFunction(() => document.body.innerText.includes("SO-1004"), null, { timeout: 30000 });
    const body = await page.evaluate(() => document.body.innerText);
    if (!body.includes("East")) log.errors.push("MyData 未显示 East 区域");
    await page.screenshot({ path: path.join(SHOT_DIR, "mydata.png"), fullPage: true });
    logs.push(log);
    await page.close();
  }

  // 4) SheetCompare：示例两版差异
  {
    const { page, log } = await open(context, "sheetcompare");
    await page.goto(`${BASE}/sheetcompare/`, { waitUntil: "load", timeout: 60000 });
    await page.waitForFunction(() => document.body.innerText.includes("SheetCompare"), null, { timeout: 30000 });
    const before = await sample(page, "orders-before.csv");
    const after = await sample(page, "orders-after.csv");
    const inputs = page.locator('input[type="file"]');
    if ((await inputs.count()) < 2) log.errors.push("SheetCompare 文件输入数量异常");
    await inputs.nth(0).setInputFiles([before]);
    await inputs.nth(1).setInputFiles([after]);
    await page.waitForFunction(() => document.body.innerText.includes("PO-1005"), null, { timeout: 30000 });
    const body = await page.evaluate(() => document.body.innerText);
    for (const needle of ["PO-1004", "PO-1002", "Added", "Removed", "Changed"]) {
      if (!body.includes(needle)) log.errors.push(`SheetCompare 结果缺少：${needle}`);
    }
    await page.screenshot({ path: path.join(SHOT_DIR, "sheetcompare.png"), fullPage: true });
    logs.push(log);
    await page.close();
  }

  // 5) anonymizer：就绪 + 对 employees.csv 完成一次脱敏
  {
    const { page, log } = await open(context, "anonymizer");
    await page.goto(`${BASE}/anonymizer/`, { waitUntil: "load", timeout: 60000 });
    await page.waitForFunction(
      () => document.querySelector("#status")?.textContent?.includes("Ready."),
      null,
      { timeout: 300000 }
    );
    const sw = await page.evaluate(async () =>
      "serviceWorker" in navigator ? (await navigator.serviceWorker.getRegistrations()).length : -1
    );
    if (sw < 1) log.errors.push("Service Worker 未注册");

    const csv = await sample(page, "employees.csv");
    await page.locator("#fileInput").setInputFiles([csv]);
    await page.waitForSelector("#run:not([hidden])", { timeout: 60000 });
    const boxes = page.locator('#preview input[type="checkbox"]');
    const count = await boxes.count();
    if (count < 1) log.errors.push("anonymizer 预览没有列复选框");
    let ticked = 0;
    for (let i = 0; i < count; i++) {
      const box = boxes.nth(i);
      const label = await box.evaluate((el) => (el.closest("li")?.innerText || "").trim());
      const target = /^(name|email|department)\b/i.test(label);
      if (target) {
        await box.check();
        ticked++;
      } else if (await box.isChecked()) {
        await box.uncheck();
      }
    }
    if (ticked < 2) log.errors.push(`anonymizer 只勾选到 ${ticked} 个目标列`);

    await page.click("#maskBtn");
    await page.waitForSelector("#maskedZipDownload:not([hidden])", { timeout: 180000 });
    const zipHref = await page.locator("#maskedZipDownload").getAttribute("href");
    const keyVisible = await page.locator("#mappingDownload").isVisible();
    if (!zipHref || !zipHref.startsWith("blob:")) log.errors.push("未生成 masked.zip 下载链接");
    if (!keyVisible) log.errors.push("未生成映射密钥下载链接");
    console.log(`anonymizer: Ready，SW=${sw}，已勾选 ${ticked} 列并生成 masked.zip`);
    await page.screenshot({ path: path.join(SHOT_DIR, "anonymizer.png"), fullPage: true });
    logs.push(log);
    await page.close();
  }

  await context.close();
  await browser.close();
  fs.rmSync(TMP, { recursive: true, force: true });

  let failed = 0;
  for (const log of logs) {
    const issues = [];
    if (log.errors.length) issues.push(`errors: ${JSON.stringify(log.errors)}`);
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
