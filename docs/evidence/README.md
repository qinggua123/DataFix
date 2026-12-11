# 验收截图

2026-12-11 由 `scripts/browser-check.js`（Playwright + Chromium headless）生成。

## 本机容器 `http://127.0.0.1:18474`

- `landing.png`：工具索引页。
- `mydata.png`：MyData 导入 CSV（Alice / Bob）。
- `mydata-xlsx.png`：MyData 导入真实 XLSX（赵六 / Sun Qi，xlsx 覆盖为 0.20.3）。
- `sheetcompare.png`：SheetCompare 双文件差异（新增 Carol、修改 Bob→Bobby）。
- `anonymizer.png`：anonymizer Pyodide 就绪、Service Worker 注册、离线缓存校验。

## GitHub Pages `https://qinggua123.github.io/DataFix/`

- `pages-landing.png`：线上首页（相对链接与子路径）。
- `pages-anonymizer.png`：线上 anonymizer Pyodide 就绪。

截图仅用于内部验收，不含真实客户数据。
