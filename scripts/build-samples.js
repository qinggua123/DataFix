#!/usr/bin/env node
/* 生成站点示例文件：复制 CSV/TXT，并用构建用的 xlsx 生成 Excel 版本。 */
const XLSX = require("xlsx");
const fs = require("fs");
const path = require("path");

const [src, dest] = process.argv.slice(2);
if (!src || !dest) {
  console.error("usage: build-samples.js <src-dir> <dest-dir>");
  process.exit(2);
}
fs.mkdirSync(dest, { recursive: true });

for (const name of fs.readdirSync(src)) {
  if (!/\.(csv|txt)$/i.test(name)) continue;
  fs.copyFileSync(path.join(src, name), path.join(dest, name));
}

const excelSamples = [
  ["sales.csv", "Orders", "sales.xlsx"],
  ["employees.csv", "Employees", "employees.xlsx"],
];
for (const [csv, sheetName, out] of excelSamples) {
  const wb = XLSX.read(fs.readFileSync(path.join(src, csv), "utf8"), { type: "string" });
  const ws = wb.Sheets[wb.SheetNames[0]];
  ws["!cols"] = Object.keys(ws)
    .filter((k) => k[0] !== "!")
    .reduce((cols, k) => {
      const col = XLSX.utils.decode_col(k.replace(/\d+$/, ""));
      cols[col] = cols[col] || { wch: 10 };
      return cols;
    }, []);
  wb.SheetNames[0] = sheetName;
  wb.Sheets[sheetName] = ws;
  XLSX.writeFile(wb, path.join(dest, out));
  console.log(`[samples] ${out} (${XLSX.utils.sheet_to_json(ws).length} rows)`);
}
