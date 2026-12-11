# 验收记录（公开演示 + 内网 POC）

- 验收日期：2026-12-11（UTC）
- 环境：Linux x86_64，3.6 GB 内存，Docker 29.1.3，Docker Compose 2.40.3，Node 22.22.1
- 公开站点：**https://qinggua123.github.io/DataFix/**（GitHub Pages，HTTPS）
- 内网站点：`127.0.0.1:18474`（仅回环；通过 SSH 隧道访问）
- 仓库：https://github.com/qinggua123/DataFix
- Pages 工作流运行：`48752635705`（`123807f`）、`48753219947`（`f2ce577`）与中英对照版 `48755552144`（`e1096fc`），均 **success**
- 证据截图：`docs/evidence/`（本机与 Pages 线上截图）

## 1. 本机与容器

| 步骤 | 命令 | 结果 |
| --- | --- | --- |
| 源码固定 | `bash deploy.sh fetch` | 3 个仓库检出到 `SOURCES.lock` 指定提交；`HEAD` 校验通过后去 `.git` |
| 构建 | `bash deploy.sh build` | `site/` 17 MiB、146 个文件；MyData 单文件 786,674 字节；依赖许可证文件 84 个；生成 7 个示例文件 |
| 静态验收 | `bash deploy.sh verify` | **65/65 通过**（提交摘要、产物、相对路径、meta CSP、外链、遥测、许可证、deps 索引、示例、指南、脚本语法） |
| 启动 | `bash deploy.sh up` | 镜像构建成功；容器 `healthy` |
| HTTP 验收 | `bash deploy.sh smoke` | **38/38 通过**（入口、指南、示例下载、CSP、Worker/SW CSP、缓存、MIME、gzip、POST 405、版本隐藏、无 Cookie） |
| 资源占用 | `docker stats --no-stream` | 空闲约 **3.5 MiB / 256 MiB**，3 个进程 |
| 容器加固 | `docker inspect` | `User=101`、`ReadonlyRootfs=true`、`CapDrop=ALL`、`NanoCpus=0.5`、`PidsLimit=64` |

## 2. GitHub Pages 发布

| 检查 | 结果 |
| --- | --- |
| 仓库与 Pages Source | `qinggua123/DataFix`；Pages `build_type=workflow`（API 已启用） |
| 工作流 | `.github/workflows/pages.yml`：`fetch` → `build` → `verify` → 上传 `site/` → `deploy-pages` |
| 运行结果 | run `48752635705`（`123807f`）、`48753219947`（`f2ce577`）、`48755552144`（`e1096fc`）均 **success** |
| 首页 | `200 text/html`；GitHub 自动 HTTPS + HSTS（`max-age=31556952`） |
| 工具入口 | `/DataFix/`、`/DataFix/guide/`、`/DataFix/mydata/`、`/DataFix/anonymizer/`、`/DataFix/sheetcompare/`、`/DataFix/samples/`、`/DataFix/licenses/` 均 `200` |
| 子路径资源 | 首页、SheetCompare、许可证页均使用相对路径；工作流额外检查无根绝对本地链接 |
| MIME | `pyodide.mjs` → `text/javascript`；`pyodide.asm.wasm` → `application/wasm`；`worker.js` → `application/javascript` |
| `.nojekyll` | 已包含在 Pages artifact 中 |
| 链接巡检 | 从 7 个入口（含指南与 deps 索引）抓取 **137 个同源资源**（含示例文件、截图、字体、Worker、WASM），**0 断链** |
| meta CSP | MyData、SheetCompare、首页、anonymizer、许可证页与 deps 索引均存在 `http-equiv="Content-Security-Policy"` |

## 3. 浏览器冒烟

使用 `scripts/browser-check.js`（Playwright + Chromium 160 headless），分别对容器与 Pages 运行。

| 目标 | 结果 |
| --- | --- |
| `http://127.0.0.1:18474` | **5/5 页面通过** |
| `https://qinggua123.github.io/DataFix` | **5/5 页面通过** |

覆盖内容：

- 首页：3 个工具卡片正常渲染；中文 / English / 中英对照三种模式切换正确，选择可跨页保留。
- 指南：三个工具的步骤、截图、界面中英对照与 6 个示例文件下载均正常。
- MyData：导入示例 `sales.xlsx` 后显示 `SO-1004`、`East` 等示例数据。
- SheetCompare：上传示例 `orders-before.csv` / `orders-after.csv`，主键 `order_id`，显示 1 新增（PO-1005）、1 删除（PO-1004）、1 修改（PO-1002：quantity 5→6、received_qty 3→6、status partial→closed）、2 未变。
- anonymizer：Pyodide 初始化成功（`Ready. You can disconnect from the internet.`），Service Worker 注册 1 个；导入 `employees.csv`，勾选 name / email / department 后完成一次真实脱敏，生成 `masked.zip` 与映射密钥下载链接。
- 两个目标全过程均无控制台错误、无失败请求、无跨源请求、无非 GET 请求、无 CSP 报错。

## 4. 对照选型文档的发布门槛

| # | 文档要求 | 状态 | 证据 / 缺口 |
| --- | --- | --- | --- |
| 1 | 锁定版本 | ✅ 完成 | `SOURCES.lock`（提交）、`pins.env`（镜像 digest、xlsx SHA-256）、npm lockfile |
| 2 | 依赖许可及漏洞扫描 | ⚠️ 部分 | 许可证已收集；生产依赖 0 漏洞（SheetCompare）与 0 运行时漏洞（MyData，xlsx 覆盖后）；构建期 Vite/source-map-js 公告未修复，见 `AUDIT.md` |
| 3 | 第三方声明 | ✅ 完成 | `/licenses/` + 构建生成的 `THIRD_PARTY_NOTICES.txt` + `deps/` |
| 4 | 无密钥或客户文件入库 | ✅ 完成 | `.gitignore`、无持久卷、无 `.env` 入库；服务端不保存文件 |
| 5 | 验证无文件上传 | ⚠️ 部分 | 容器：仅 GET/HEAD、POST 405、`client_max_body_size 64k`；Pages：静态托管无服务端上传接口。浏览器抓包未发现外部/非 GET 请求；未做完整网络代理审计 |
| 6 | 无第三方遥测 | ✅ 完成 | 静态扫描 + 代码审查 + 浏览器网络事件（无跨源请求） |
| 7 | CSP（含 Worker） | ⚠️ 部分 | 容器：每个 location 独立 CSP，Worker/SW 单独下发，HTTP 验收覆盖；Pages：仅 meta CSP，Worker/SW 无独立响应头（代码级同源拦截仍在） |
| 8 | 文件大小限制 | ⚠️ 部分 | 服务端请求体 64k；客户端导入文件大小上限未审查/未配置 |
| 9 | 恶意 XLSX/CSV 防护 | ❌ 未完成 | 仅升级/审查依赖；无 ZIP 炸弹、超大表、异常样本回归 |
| 10 | 公式注入防护 | ❌ 未验证 | 未测试导出 CSV/HTML 的公式前缀转义；真实发布前必须验证 |
| 11 | 隐藏工作表及元数据残留 | ❌ 未验证 | 未做样本检查 |
| 12 | 脱敏映射单独保存 | ✅ 完成 | 上游设计：映射密钥单独文件、不进入 `masked.zip`；首页明确提示 |
| 13 | 不宣称假名化等于匿名化 | ✅ 完成 | 首页“使用前须知”、README、AUDIT 均明确 |
| 14 | 对账仿真数据验证 | ❌ 未完成 | SheetCompare 仅单主键 CSV/TSV；重复键、分批收货、单位/金额精度未实现/未验证 |
| 15 | CPU/内存与浏览器峰值检查 | ⚠️ 部分 | 容器 0.5 CPU/256 MB、空闲约 3.5 MiB；未压测，未测大文件浏览器峰值 |
| 16 | 部署可行性/健康检查/回滚 | ✅ 完成 | 容器健康检查、33 项 HTTP 验收、Pages 工作流与历史部署回滚路径、文档见 README §8 |
| 17 | GitHub 发布流水线 | ✅ 完成 | GitHub Actions + GitHub Pages 已上线；Cloudflare Pages 未配置 |
| 18 | 监控 | ❌ 未配置 | 只有容器 healthcheck 与日志轮转；无外部监控/告警 |
| 19 | 低关注度项目先审查 | ✅ 完成 | `AUDIT.md`：网络调用、遥测、依赖、许可证、Worker CSP、Service Worker 均已静态审查 |
| 20 | 许可合规（MIT/Apache/NOTICE/MPL） | ✅ 完成 | 上游 LICENSE 全文、Pyodide MPL-2.0 与源码地址、依赖 LICENSE/NOTICE 归档；未修改上游源码 |
| 21 | 商标合规 | ✅ 完成 | 首页与声明注明无隶属关系；未使用上游商标作为品牌 |
| 22 | Pages 子路径/MIME 兼容 | ✅ 完成 | 相对链接、`base=./`、`.nojekyll`；线上验证 `.mjs`/`.wasm` MIME 与动态 import |
| 23 | 中英对照与操作示例 | ✅ 完成 | 中/英/对照三种模式、跨页记忆；指南含步骤、预期结果、截图、UI 对照；6 个示例文件；浏览器冒烟覆盖 |
| 24 | 示例数据可复现 | ✅ 完成 | `samples/*.csv` 为文本源，构建时生成 XLSX；全部为虚构数据 |

## 5. 发布前必须补齐

1. 用真实/仿真数据回归 MyData 的 XLSX 导出与复杂工作簿（大文件、公式、隐藏工作表、宏、异常 ZIP），以及公式注入转义。
2. 对 SheetCompare 实现采购对账规则（组合键、分批收货汇总、单位/金额精度、重复键策略），并用仿真数据验证。
3. 为客户端导入增加文件大小/行数上限与明确错误提示。
4. 压测容器与浏览器峰值，补充监控与告警。
5. GitHub Pages 已提供 HTTPS，但无鉴权/限流/WAF；若面向商业服务，应拆分独立域名并增加访问控制；内网容器继续保持回环绑定。
6. 若保留构建期依赖或升级 Vite，重新跑 `npm audit` 与浏览器回归。

## 6. 复现命令

```bash
cd /root/zhou_sp/fuwei_sp1/DataFix
bash deploy.sh fetch && bash deploy.sh build
bash deploy.sh up
bash deploy.sh smoke
bash deploy.sh status

# 浏览器冒烟（需另行安装 playwright，不进入运行时镜像）
mkdir -p /tmp/datafix-e2e && cd /tmp/datafix-e2e && npm init -y && npm i playwright
npx playwright install chromium
cd /root/zhou_sp/fuwei_sp1/DataFix
NODE_PATH=/tmp/datafix-e2e/node_modules node scripts/browser-check.js

# 对 GitHub Pages 运行同一套浏览器检查
DATAFIX_URL=https://qinggua123.github.io/DataFix \
  NODE_PATH=/tmp/datafix-e2e/node_modules node scripts/browser-check.js
```

GitHub Pages 发布：推送到 `main` 后由 `.github/workflows/pages.yml` 自动执行；也可在 Actions 页面手动 `workflow_dispatch`。
