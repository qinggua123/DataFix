# DataFix｜Excel / CSV 本地处理工具部署包

按 `DataFix_部署选型.html`（2026-12-11）落地的可执行部署：**一个静态前端底座 + 一个 Nginx 容器**，托管 MyData、anonymizer、SheetCompare 三个本地优先工具。无数据库、无后端 API、无生成式大模型、无第三方遥测。

> 当前状态：GitHub Pages 公开演示 + 内网 Nginx 容器。公开地址 **https://qinggua123.github.io/DataFix/**；容器仍只绑定 `127.0.0.1:18474`，通过 SSH 隧道访问。门户与使用指南支持**中文 / English / 中英对照**三种阅读模式，并提供可下载的示例数据与逐步操作示例。2026-12-11 已完成 65 项静态验收、38 项 HTTP 验收，以及首页、指南与三个工具的浏览器回归（含一次真实脱敏）。详见 [docs/ACCEPTANCE.md](docs/ACCEPTANCE.md)、`docs/evidence/`；源码审查与残余风险见 [docs/AUDIT.md](docs/AUDIT.md)。

## 1. 与选型文档的对应关系

| 选型文档条目 | 本部署的落地方式 |
| --- | --- |
| MyData：P0 静态试运行、候选公共底座 | 以固定提交构建为单文件页面，挂载在 `/mydata/` |
| anonymizer：P0 静态试运行、规则来源 | 原样静态托管在 `/anonymizer/`，保留 Pyodide、Service Worker 与 Worker CSP |
| SheetCompare：P1 原型备选 | 以固定提交构建，相对 `base=./`，同时兼容根路径与 Pages 子路径 |
| Daff / ExcelJS / PapaParse：P0 集成库，不单独部署 | SheetCompare 已内置 PapaParse；本 POC 不额外引入容器或服务 |
| GitHub 私有仓库 → 构建 → Cloudflare Pages / 云服务器验证 | GitHub 公开仓库 `qinggua123/DataFix` → Actions 构建 → GitHub Pages 项目站；另保留 Nginx/Docker 内网验证。Cloudflare Pages 未配置 |
| Nginx 静态服务（0.5 核、256 MB） | 单容器，`cpus=0.50`、`mem_limit=256m`，只读根文件系统 |
| 客户文件默认不上传 | 服务端仅 GET/HEAD、`client_max_body_size 64k`，页面无上传/遥测请求 |
| 锁定提交、依赖许可、CSP、文件限制、公式注入等发布门槛 | 固定 `SOURCES.lock` + 依赖许可证收集 + CSP/响应头 + 静态与 HTTP 验收；未完成项明确列出 |

## 2. 架构

```text
浏览器（本地处理文件）
  ├─ /mydata/        MyData 单文件构建（XLSX/CSV 浏览、筛选、编辑、导出）
  ├─ /anonymizer/    anonymizer（Pyodide Worker、假名化、映射密钥）
  └─ /sheetcompare/  SheetCompare（CSV/TSV 单主键差异）
        │  仅静态资源（GET/HEAD）
        ▼
Nginx（非 root、只读、0.5 CPU / 256 MB、127.0.0.1:18474）
        ▲
构建机：Node 20+ / npm，按 SOURCES.lock 拉取固定提交，产物写入 site/
        ├─ GitHub Actions → GitHub Pages（公开静态演示，无自定义响应头）
        └─ Docker/Nginx（内网，完整安全响应头）
```

- 三个应用同源部署，文件内容不经过服务器。
- 同源意味着三者共享浏览器同源边界；正式多租户/公网发布时应拆分独立域名（见 §10）。
- 服务端不保存任何客户数据；容器无持久卷。

## 3. 目录结构

```text
DataFix/
├── SOURCES.lock                  # 三个上游项目的固定提交与许可证
├── pins.env                      # Nginx 镜像 digest、xlsx 安全覆盖版本与 SHA-256
├── deploy.sh                     # 部署入口（fetch/build/up/smoke/...）
├── compose.yaml                  # 单容器、资源限制、只读、健康检查
├── Dockerfile                    # Nginx + site/ 静态产物
├── nginx/
│   ├── nginx.conf                # 只读根文件系统下的临时路径、gzip、方法限制
│   ├── conf.d/default.conf       # 路由、CSP、缓存、Worker CSP
│   └── snippets/security-headers.conf
├── .github/workflows/pages.yml   # GitHub Pages 构建与发布
├── landing/
│   ├── index.html                # 中英对照门户（默认“对照”模式）
│   ├── guide/index.html          # 操作示例、截图与界面中英对照
│   ├── lang.js                   # 语言切换（zh / en / both，localStorage 记忆）
│   └── style.css
├── samples/                      # 示例 CSV（构建时生成 XLSX）
├── licenses/                      # 上游与基础组件许可证全文
├── scripts/
│   ├── fetch-sources.sh          # 按提交号拉取、校验、去 .git
│   ├── build-site.sh             # npm ci + 构建 + 组装 site/
│   ├── collect-licenses.sh       # 生产依赖许可证与第三方声明
│   ├── verify.sh                 # 静态验收
│   ├── smoke.sh                  # HTTP 验收
│   ├── browser-check.js          # 可选 Playwright 浏览器冒烟
│   └── build-samples.js          # 示例 CSV -> XLSX
├── docs/
│   ├── AUDIT.md                  # 源码/依赖/许可证审查与残余风险
│   └── ACCEPTANCE.md             # 对照选型文档的验收清单
├── vendor/                       # 生成的固定源码快照（git 忽略）
└── site/                         # 生成的静态站点（git 忽略）
```

## 4. 前置条件

- Linux x86_64；Docker Engine 26+ 与 Docker Compose v2.20+（`up --wait`）。
- 构建机：Node.js 20+、npm、git、curl、sha256sum、python3（静态校验/无 Docker 预览）。
- 首次构建需要访问 GitHub、npm registry、SheetJS 官方 CDN 与 Docker Hub；运行期不需要外网。
- 2 核 4 GB 的规划内存：容器上限 256 MB，构建任务与系统共用剩余资源。内存/CPU 为预算值，不是压测结论。
- 浏览器（客户端）：Chromium/Edge 97+、Firefox 102+、Safari 16.4+（Pyodide 需要 `wasm-unsafe-eval` 与 WebAssembly；anonymizer 还需要 Service Worker）。

## 5. 快速部署

```bash
cd /root/zhou_sp/fuwei_sp1/DataFix

# 1) 拉取固定提交（校验失败会中止）
bash deploy.sh fetch

# 2) 构建 + 静态验收（产物在 site/）
bash deploy.sh build

# 3) 构建镜像并启动，等待健康检查并自动跑 HTTP 验收
bash deploy.sh up
```

在本地电脑另开终端（替换用户名与服务器 IP）：

```bash
ssh -N -L 127.0.0.1:18474:127.0.0.1:18474 <用户名>@<服务器IP>
```

浏览器打开 `http://127.0.0.1:18474`。不需要开放云安全组；不要将 18474 直接暴露公网。

端口/绑定地址可复制 `.env.example` 为 `.env` 后修改：

```bash
cp .env.example .env
# DATAFIX_PORT=18474
# DATAFIX_BIND=127.0.0.1
```

> 本机 18473 已被 PrintCost 占用，因此默认使用 **18474**。

## 6. 入口

| 路径 | 内容 |
| --- | --- |
| `/` | 工具索引与使用须知 |
| `/mydata/` | MyData：Excel/CSV 浏览、筛选、编辑、导出 |
| `/anonymizer/` | anonymizer：按列假名化，生成脱敏文件与本地映射密钥 |
| `/sheetcompare/` | SheetCompare：CSV/TSV 单主键差异比较（原型） |
| `/guide/` | 使用指南：三个工具的操作步骤、预期结果、截图、界面中英对照 |
| `/samples/` | 示例数据：sales / employees / orders-before / orders-after（CSV + XLSX） |
| `/licenses/` | 许可证与第三方声明 |
| `/BUILD-INFO.txt` | 构建时间、提交号、xlsx 覆盖摘要、文件数/体积 |
| `/healthz` | 容器健康检查（`ok`） |

GitHub Pages 地址为 `https://qinggua123.github.io/DataFix/`，各入口为 `/DataFix/mydata/`、`/DataFix/anonymizer/`、`/DataFix/sheetcompare/`、`/DataFix/guide/`、`/DataFix/samples/`、`/DataFix/licenses/`。站点内的链接全部使用相对路径，因此容器根路径与 Pages 子路径共用同一份构建产物。

## 7. 构建与安全细节

1. **源码固定**：`SOURCES.lock` 记录三个仓库的完整提交号；`fetch-sources.sh` 用浅拉取检出指定提交，校验 `HEAD` 后删除 `.git` 并在 `.source-sha` 留下标记。上游源码不做逻辑修改。
2. **安装脚本禁用**：`npm ci --ignore-scripts` 避免在构建机执行依赖的 postinstall。
3. **xlsx 安全覆盖**：MyData 上游锁定的 `xlsx@0.18.5` 存在已公开的原型污染与 ReDoS 漏洞且 npm 无修复版本。构建时下载 SheetJS 官方 `0.20.3`（固定 URL + SHA-256），仅用 `npm install --no-save` 覆盖 `node_modules`，不修改上游 `package.json`/`package-lock.json`。该覆盖属于本项目附加步骤，发布前仍需做功能回归（见 `docs/AUDIT.md`）。
4. **路径适配**：SheetCompare 通过 `vite build --base=./` 生成相对资源路径，同时适配容器根路径与 GitHub Pages 的 `/DataFix/` 子路径；MyData 为单文件构建；落地页、许可证页与所有工具入口均使用相对链接。
5. **许可证**：三个上游 LICENSE 全文、Pyodide（MPL-2.0）、Nginx（BSD-2-Clause）、JSZip、字体 OFL，以及从 `package-lock.json` 生产依赖与 Python wheel 中收集的 `LICENSE/NOTICE`，统一输出到 `/licenses/`；`THIRD_PARTY_NOTICES.txt` 由构建生成。
6. **响应头（每个 location 显式声明，避免 add_header 继承陷阱）**：
   - `X-Content-Type-Options: nosniff`、`X-Frame-Options: DENY`、`Referrer-Policy: no-referrer`、`Permissions-Policy`、COOP/CORP、`X-Robots-Tag: noindex, nofollow`。
   - MyData：`default-src 'none'`、`connect-src 'none'`、`script-src 'self' 'unsafe-inline'`、`style-src 'self' 'unsafe-inline'`（单文件构建内联所致；仍禁止任何远程脚本/连接）。
   - anonymizer：保留上游 `'self'` + `wasm-unsafe-eval` + `worker-src 'self'`；`js/worker.js` 与 `sw.js` 单独下发 CSP（Worker 不继承文档 CSP）。
   - SheetCompare：`default-src 'none'`、`connect-src 'none'`、`worker-src 'self'`。
7. **方法限制**：server 级只允许 `GET`/`HEAD`，其他方法返回 405；`client_max_body_size 64k`，服务端没有上传入口。
8. **缓存**：HTML 一律 `no-cache`；MyData/anonymizer 应用代码跟随 Service Worker 网络优先；仅 `anonymizer/vendor/` 与 `sheetcompare/assets/` 使用一年 `immutable`（文件带版本/哈希）。
9. **运行时加固**：非 root（uid 101）、只读根文件系统、`cap_drop: ALL`、`no-new-privileges`、tmpfs `/tmp`、`pids_limit: 64`、日志轮转、健康检查。
10. **无遥测**：静态验收会扫描遥测关键字与外部子资源；运行请求只有同源静态文件。
11. **Pages 适配**：构建产物带 `.nojekyll`（避免 Jekyll 处理）；由于 Pages 不支持自定义响应头，MyData、SheetCompare、门户、指南与许可证页额外注入等价的 `<meta http-equiv="Content-Security-Policy">`；`robots.txt` 允许索引。容器仍以 Nginx 响应头为准。
12. **中英对照与示例**：门户和指南复用 `landing/lang.js`，默认“中英对照”，可切换中文或英文并在页面间记住选择；门户提供三步示例与示例文件下载，指南给出完整步骤、预期结果、截图和按钮中英对照。示例数据全部为虚构数据，由 `scripts/build-samples.js` 在构建时生成 XLSX。

## 8. 验收与运维

```bash
bash deploy.sh verify    # 静态：摘要、产物、外链、遥测、许可证、compose/脚本语法
bash deploy.sh smoke     # HTTP：入口、CSP、Worker CSP、缓存、MIME、gzip、方法限制
bash deploy.sh status    # 容器状态 + 实时资源
bash deploy.sh logs      # 日志
bash deploy.sh down      # 停止（无持久数据）
bash deploy.sh config    # 实际 compose 配置
```

无 Docker 时可用 `bash deploy.sh preview` 做页面预览（仅 Python 静态服务器，**没有** CSP/方法限制，不能作为验收依据）。

可选的浏览器冒烟（Playwright 不属于运行时依赖，需在临时目录自行安装）：

```bash
mkdir -p /tmp/datafix-e2e && cd /tmp/datafix-e2e && npm init -y && npm i playwright
npx playwright install chromium
cd /root/zhou_sp/fuwei_sp1/DataFix
NODE_PATH=/tmp/datafix-e2e/node_modules node scripts/browser-check.js
```

检查项：五个页面（首页、指南、三个工具）无控制台错误/外部请求/非 GET 请求；中/英/对照切换与跨页记忆；指南截图与示例下载；MyData 导入示例 XLSX；SheetCompare 对比示例 A/B（新增/删除/修改）；anonymizer Pyodide 就绪、Service Worker，以及对 `employees.csv` 完成一次真实脱敏并生成 `masked.zip` 与密钥。截图默认写入 `/tmp/datafix-shots`。

### GitHub Pages（公开演示）

- 仓库：`https://github.com/qinggua123/DataFix`；站点：`https://qinggua123.github.io/DataFix/`。
- 发布：推送到 `main` 后，`.github/workflows/pages.yml` 自动执行 `fetch-sources.sh` → `build-site.sh` → `verify.sh` → 上传 `site/` → `deploy-pages`。也可在 Actions 页面手动 `workflow_dispatch`。
- Pages Source 已通过 API 设为 **GitHub Actions**（`build_type=workflow`）。
- 本机构建与线上构建使用同一脚本和同一组固定提交；线上产物额外带 `.nojekyll` 与 meta CSP。
- 回滚：回退 `main` 到上一个可部署提交并推送，或从 Actions 的历史运行重新部署；Pages 部署记录保留历史。
- **Pages 限制**：不下发 CSP/Cache-Control/HSTS 等自定义响应头，Worker/Service Worker 也没有独立 CSP（anonymizer 仍有代码级跨源拦截）；缓存由 GitHub 控制；不提供 SLA。详见 §10。

### 升级 / 回滚

1. 修改 `SOURCES.lock` 中的提交号（或 `pins.env` 中的镜像摘要/xlsx 版本）。
2. 重新执行 `bash deploy.sh build && bash deploy.sh up`。
3. 回滚：把提交号改回旧值后重新构建并 `up`；或保留旧 `site/` 目录与旧镜像 tag 直接启动。构建产物与源码快照均不进入运行时数据卷。

## 9. 合规要点

- MyData（MIT）、anonymizer（Apache-2.0）、SheetCompare（MIT）：保留版权与许可全文；本项目未修改上游源码。Apache-2.0 组件未附带上游 NOTICE 文件，构建声明中已注明。
- Pyodide/micropip 以未修改的官方发行文件分发，许可为 MPL-2.0，源码与版本信息见 `/licenses/` 与 `docs/AUDIT.md`。
- 不使用上游项目名称/商标作为本项目品牌；页面明确“与原项目无隶属关系”。
- 不宣称假名化等于匿名化；映射密钥留在客户端，丢失后令牌不可还原。
- 公开演示使用 GitHub Pages，需遵守 GitHub Pages 使用条款（静态托管，不作为主要商业 SaaS 后端）；Cloudflare Pages 未配置。内网容器部署不对外网开放。

## 10. 已知限制与未完成项

- **两种部署的边界不同**：GitHub Pages 是公开静态演示（HTTPS 由 GitHub 提供，无鉴权/限流）；Nginx 容器是内网验证（回环绑定 + SSH 隧道）。两者都不是生产级商业服务。
- **Pages 无法自定义响应头**：CSP、Cache-Control、X-Frame-Options、Referrer-Policy 等不会由 Pages 下发，只剩 HTML meta CSP；Service Worker/Worker 没有独立 CSP 响应头（anonymizer 的 worker 内仍有同源 fetch 拦截），详见 `docs/AUDIT.md`。
- **同源部署**：三个应用共享同源边界，正式产品应拆分独立域名并分别设置 CSP/隔离策略。
- **xlsx 覆盖需回归**：0.20.3 已通过构建、CSV 与基础 XLSX 导入冒烟，但未覆盖导出、公式、隐藏工作表、宏与异常 ZIP；如不接受非上游锁文件，可删除 `build-site.sh` 中的覆盖步骤，但会恢复已知高危漏洞。
- **构建期依赖公告**：Vite / launch-editor / source-map-js 的高危公告只影响构建机与开发服务器，不随 `site/` 分发；禁止在公网运行 `npm run dev`。
- **SheetCompare 仅为原型**：只支持 CSV/TSV 与单主键，不支持 XLSX、组合键、分批收货汇总、单位/金额精度规则；采购对账业务规则尚未实现。
- **anonymizer 的规则移植未开始**：本部署只做独立试运行，未与 MyData 合并为统一引擎。
- **浏览器 E2E 范围有限**：已完成 5 个页面的基础冒烟（中英切换、指南、示例下载、示例 XLSX、示例差异、一次真实脱敏），但未覆盖恶意文件、公式注入、隐藏工作表、元数据残留、Safari/Firefox 兼容性与复杂 XLSX 回归。
- **第三方工具界面为英文**：MyData、anonymizer、SheetCompare 的原生界面保持英文；门户与指南提供界面按钮的中文说明，不修改上游 UI。
- **未做压测/监控**：`docs/AUDIT.md` 中的资源数字是预算值；未部署可选监控。
- **Cloudflare Pages 未配置**：GitHub Actions + GitHub Pages 已配置；Cloudflare 仅作为文档中的备选。

## 11. 故障排查

| 现象 | 处理 |
| --- | --- |
| `up` 报端口占用 | 改 `.env` 的 `DATAFIX_PORT`，或确认 18474 未被其他项目使用：`ss -ltnp \| grep 18474` |
| 构建失败在 `git fetch` | 检查 GitHub 网络与 `SOURCES.lock` 提交是否存在；重试 `bash deploy.sh fetch` |
| 构建失败在 npm/SheetJS 下载 | 检查 registry 与 `https://cdn.sheetjs.com`；`XLSX_SHA256` 不匹配会直接中止 |
| 页面空白（anonymizer） | 检查 `/anonymizer/js/worker.js` 的 CSP 响应头与 `.wasm` 的 `Content-Type: application/wasm`；清空站点数据后重试 Service Worker |
| 容器 unhealthy | `bash deploy.sh logs`；确认 `/tmp` tmpfs 可写、nginx 配置语法 `docker compose logs` 中的错误 |
| 想彻底重来 | `bash deploy.sh down && bash deploy.sh clean && bash deploy.sh build && bash deploy.sh up` |
