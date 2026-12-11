# 源码、依赖与许可证审查记录

- 审查日期：2026-12-11（UTC）
- 审查对象：`SOURCES.lock` 固定的三个上游提交，以及本项目构建脚本、Nginx 配置、容器运行时。
- 审查方式：静态阅读 + 关键字扫描 + `npm ci --ignore-scripts` + 构建产物检查 + `npm audit` + 基础浏览器 E2E（Playwright/Chromium：中英切换、指南与示例下载、MyData 示例 XLSX、SheetCompare 示例差异、anonymizer 就绪与一次真实脱敏）。**未执行**真实恶意文件样本、渗透测试或压测。

## 1. 固定版本

| 项目 | 提交 | 许可 | 说明 |
| --- | --- | --- | --- |
| MyData | `e789c79683db200c6fd45be81c7317d1eaa35501`（2026-09-18） | MIT | React + Vite 单文件构建；`xlsx` 由本项目安全覆盖 |
| anonymizer | `7a87b31c48404e47c3c0d480236bf48ac945d757`（2026-11-15） | Apache-2.0 | 纯静态；vendored Pyodide 21 MB；含 Service Worker |
| SheetCompare | `b0bdf946364a398079d29e5aef2c24fede6c8fc9`（2026-08-29） | MIT | React + Vite；构建期通过 `--base=/sheetcompare/` 适配子路径 |

运行时基础镜像：`nginxinc/nginx-unprivileged:stable-alpine3.24@sha256:f5116ed4…cdf03`（tag + digest 双重固定，与 PrintCost 项目同一摘要）。`xlsx`：`0.20.3`，SHA-256 `8dc73fc3b00203e72d176e85b50938627c7b086e607c682e8d3c22c02bb99fe8`。

## 2. 代码审查要点

### MyData（MIT）

- 入口为 React 单页；`src/main.jsx` 只依赖 `react`、`react-dom`、`lucide-react`、`xlsx`。
- 扫描 `fetch(` / `XMLHttpRequest` / `sendBeacon` / `WebSocket` / `new Worker`：**未发现**网络调用或 Worker；导入/导出全部在页面内通过 `xlsx` 与 `blob:` 下载完成。
- 构建为单 HTML（约 786 KB，gzip 约 246 KB），无外部子资源。
- 未发现遥测、广告、远程日志或第三方统计。
- 风险：上游依赖 `xlsx@0.18.5`（npm 版本）存在原型污染（GHSA-4r6h-8v6p-xvw6）与 ReDoS（GHSA-5pgg-2g8v-p4x9），npm 上无修复版本。本项目在构建时覆盖为 SheetJS 官方 `0.20.3`，见 §3。

### anonymizer（Apache-2.0）

- 纯静态站点，无后端；文件处理在 Web Worker 中通过 Pyodide 运行 vendored Python。
- `js/worker.js` 主动拦截跨源 `fetch`、禁用 `XMLHttpRequest`/`WebSocket`；文档与 Worker 均声明 CSP。上游 `_headers` 明确要求宿主为 `js/worker.js` 单独下发 CSP——本项目在 Nginx 中按精确路径实现。
- 外部 URL 仅出现在链接、canonical/OG 元数据与 JSON-LD 中，不构成子资源请求；Service Worker 仅缓存同源资源。
- 数据路径：`mapping.KEEP-PRIVATE.secretmap` 映射密钥单独下载，不进入 `masked.zip`；页面明确说明“假名化 ≠ 匿名化”。
- 注意：Pyodide 运行时约 21 MB，首次加载较慢；同源部署下 Service Worker 作用域仅 `/anonymizer/`。

### SheetCompare（MIT）

- React + TypeScript + PapaParse；差异计算在 Web Worker 中完成。`npm audit --omit=dev`：**0 漏洞**。
- 未发现网络请求、遥测或第三方统计；外部 URL 为页脚链接/说明文本。
- 功能边界：仅 CSV/TSV、单主键；不支持 XLSX、组合键、分批收货、单位与金额精度规则。不能把通用表格差异当作采购对账成品。
- 构建期依赖（Vite/Vitest/PostCSS 等）存在公告，但不进入 `site/`。

## 3. 依赖漏洞扫描（2026-12-11）

| 依赖范围 | 结果 | 处理 |
| --- | --- | --- |
| MyData 上游锁文件（`xlsx@0.18.5` + 构建工具） | 3 high：xlsx 两项、vite/source-map-js | xlsx 已在构建时覆盖到 0.20.3 |
| MyData 覆盖后（等价清单） | 2 high：`vite <=6.4.3`、`source-map-js <=1.2.1` | **仅构建期**（不随站点分发），接受并记录 |
| anonymizer | 无 npm 依赖；静态审查 + vendored 运行时校验 | 无变更 |
| SheetCompare 生产依赖 | 0 漏洞 | — |
| SheetCompare 全量（含 dev） | 含 vitest/tinypool/vite 等 Dev 公告 | **仅构建期**，不随站点分发 |

构建期公告的缓解：只在构建机/CI 执行 `npm ci` 与 `vite build`；不对外运行 `npm run dev`（Vite 开发服务器有跨源与文件读取类公告）；构建镜像不含 Node.js。

xlsx 覆盖说明：
- 只覆盖 `node_modules`，不改上游 `package.json`/`package-lock.json`，便于核对上游源码；
- 下载后强制 SHA-256 校验，失败即中止；
- 尚未对 MyData 的全部导入/导出路径做真实样本回归，**发布前必须补测**（大文件、公式、隐藏工作表、宏、异常 ZIP）。

## 4. 许可证与合规义务

| 组件 | 许可 | 义务/处理 |
| --- | --- | --- |
| MyData | MIT | 保留版权与许可全文（`/licenses/MyData-MIT.txt`） |
| anonymizer | Apache-2.0 | 保留许可全文；上游无 NOTICE；本项目未修改源码；分发页面保留上游链接 |
| SheetCompare | MIT | 保留版权与许可全文（`/licenses/SheetCompare-MIT.txt`） |
| Pyodide / micropip | MPL-2.0 | 以未修改的官方发行文件分发；提供许可证与源码地址（`/licenses/Pyodide-MPL-2.0.txt`、`https://github.com/pyodide/pyodide`） |
| openpyxl / et_xmlfile | MIT | wheel 内许可证已归档到 `/licenses/deps/` |
| JSZip | MIT 或 GPLv3（双许可） | 本项目按 MIT 使用并保留双许可证全文 |
| Geist / Geist Pixel 字体 | OFL-1.1 | 构建产物保留 `OFL.txt`，另归档到 `/licenses/deps/` |
| Nginx 基础镜像 | BSD-2-Clause | 保留许可证全文（`/licenses/NGINX-BSD-2-Clause.txt`） |
| npm 生产依赖 | 各自许可 | `collect-licenses.sh` 从 `package-lock.json` 生产依赖中复制 LICENSE/NOTICE 到 `/licenses/deps/<组件>@<版本>/` |

其他：
- `SOURCES.lock` 记录完整提交，便于满足 MIT/Apache-2.0 的源码可得性要求。
- 未使用上游名称/商标作为产品品牌；首页标注无隶属关系。
- 若未来修改 Apache-2.0 组件源码，需在修改文件中加入显著修改说明并保留 NOTICE（如有）。
- 本项目自身尚未选择开源许可证；如需公开仓库，应先确定许可策略。

## 5. 本项目对上游的改动

| 文件/步骤 | 改动 | 说明 |
| --- | --- | --- |
| `scripts/build-site.sh` | 构建时 `npm install --no-save` 覆盖 xlsx 到 0.20.3 | 不改上游源码与清单；仅运行时依赖替换 |
| `scripts/build-site.sh` | SheetCompare 构建加 `--base=/sheetcompare/` | 构建参数，不改源码 |
| 部署目录 | 将 anonymizer 从根路径迁到 `/anonymizer/` | 相对路径天然兼容；未改 HTML/JS |
| `landing/` | 新增中英对照门户、指南、语言切换与示例文件 | 不修改上游 UI；语言选择只写入 localStorage，无网络请求 |
| `scripts/build-samples.js` | 构建时由 CSV 生成 XLSX 示例 | 使用构建用 xlsx；示例全部为虚构数据 |
| Nginx | 为 Worker/Service Worker 下发 CSP | 落实上游 `_headers` 的要求 |

## 6. 残余风险（发布前必须处理）

1. **恶意文件防护未验证**：没有针对 ZIP 炸弹、超大工作表、公式注入、隐藏工作表、外部链接/宏、元数据残留的样本测试。
2. **xlsx 覆盖未完整回归**：0.20.3 已验证构建、页面加载、CSV 与基础 XLSX 导入；未覆盖导出、公式、隐藏表、宏与异常 ZIP。
3. **Cookie/存储**：三个应用同源；本部署不设置 cookie，但浏览器同源存储仍由各应用自行使用。
4. **同源隔离**：三个应用共享 origin，CSP 按路径区分；任一应用若被 XSS 突破，可访问同源其他路径的静态资源（无用户数据/鉴权）。公网产品应拆分独立域名。
5. **无鉴权/TLS/限流**：仅回环 + SSH 隧道；不要直接暴露端口。
6. **Service Worker 缓存**：升级后旧缓存可能短期存在；排障时需清除站点数据。
7. **构建期漏洞**：vite/source-map-js 公告未修复；构建机应隔离、仅按需运行。
8. **浏览器峰值未知**：未测大文件下的内存与 CPU；容器限制不限制客户端。
9. **监控缺失**：未部署可选监控；只有 Docker healthcheck 与日志轮转。
10. **GitHub Pages 响应头缺失**：Pages 不支持自定义响应头，文档层只有注入的 meta CSP；`anonymizer/js/worker.js` 与 `sw.js` 在 Pages 上没有独立 CSP，只剩 worker 内的跨源 fetch 拦截；也没有 `X-Frame-Options`、`Referrer-Policy`、`Cache-Control`、HSTS 控制。容器部署仍提供完整响应头。
11. **Pages MIME 依赖平台**：`pyodide.mjs`/`.wasm` 的 Content-Type 由 GitHub Pages 决定；线上验收必须确认动态 import 与 WebAssembly 加载成功（已在 Chromium 实测）。
12. **公开演示无访问控制**：任何访问者都可使用静态工具；无登录、限流或 WAF，不应处理真实敏感数据。
13. **Cloudflare Pages 未配置**：GitHub Actions + GitHub Pages 已配置；Cloudflare 仅为备选方案。

## 7. 复现审查

```bash
bash deploy.sh fetch     # 固定提交 + 摘要校验
bash deploy.sh build     # npm ci --ignore-scripts + 构建 + 许可证收集
bash deploy.sh verify    # 静态验收（摘要、外链、遥测、许可证、语法）

# 查看审计（构建机，需网络）
(cd vendor/mydata && npm audit --omit=dev)
(cd vendor/SheetCompare && npm audit --omit=dev)
```

审查结论：**可作为内网 POC 与 GitHub Pages 公开演示部署**；不满足公网商业发布门槛。理由与缺口见 `docs/ACCEPTANCE.md`。
