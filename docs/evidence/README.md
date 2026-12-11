# 验收截图

2026-12-11 由 `scripts/browser-check.js`（Playwright + Chromium headless）生成。

## 本机容器 `http://127.0.0.1:18474`

- `landing.png`：中英对照门户（默认“对照”模式）与三步操作示例。
- `guide.png`：使用指南（步骤、预期结果、截图、界面中英对照；整页较长）。
- `mydata.png`：MyData 导入示例 `sales.xlsx` 后的表格视图。
- `sheetcompare.png`：SheetCompare 对比示例采购订单（新增 / 删除 / 修改 / 未变）。
- `anonymizer.png`：anonymizer 对 `employees.csv` 完成脱敏，勾选 name / email / department，生成 `masked.zip` 与密钥。

## GitHub Pages `https://qinggua123.github.io/DataFix/`

- `pages-landing.png`：线上中英对照门户。
- `pages-guide.png`：线上使用指南。
- `pages-anonymizer.png`：线上 anonymizer 完成一次真实脱敏。

截图仅用于内部验收，不含真实客户数据。
