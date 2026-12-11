# 验收记录（内部 POC）

- 验收日期：2026-12-11（UTC）
- 环境：Linux x86_64，3.6 GB 内存，Docker 29.1.3，Docker Compose 2.40.3，Node 22.22.1
- 访问方式：`127.0.0.1:18474`（仅回环；未开放公网、未配置 TLS/鉴权）
- 证据截图：`docs/evidence/`（landing / mydata CSV / mydata XLSX / sheetcompare / anonymizer）

## 1. 实测结果

| 步骤 | 命令 | 结果 |
| --- | --- | --- |
| 源码固定 | `bash deploy.sh fetch` | 3 个仓库检出到 `SOURCES.lock` 指定提交；`HEAD` 校验通过后去 `.git` |
| 构建 | `bash deploy.sh build` | `site/` 16 MiB、132 个文件；MyData 单文件 786,387 字节；许可证文件 83 个 |
| 静态验收 | `bash deploy.sh verify` | **42/42 通过**（提交摘要、产物、体积、外链、遥测、许可证、compose/脚本语法） |
| 启动 | `bash deploy.sh up` | 镜像构建成功；容器 `healthy` |
| HTTP 验收 | `bash deploy.sh smoke` | **33/33 通过**（入口、CSP、Worker/SW CSP、缓存、MIME、gzip、POST 405、版本隐藏、无 Cookie） |
| 资源占用 | `docker stats --no-stream` | 空闲约 **3.6 MiB / 256 MiB**，CPU 0.76%，3 个进程 |
| 容器加固 | `docker inspect` | `User=101`、`ReadonlyRootfs=true`、`CapDrop=ALL`、`NanoCpus=0.5`、`PidsLimit=64` |
| 浏览器冒烟 | `scripts/browser-check.js`（Playwright + Chromium 160 headless） | **4/4 页面通过**；MyData CSV + XLSX 导入、SheetCompare 差异、anonymizer Pyodide 就绪；无控制台错误/失败请求/外部请求/非 GET |

浏览器冒烟覆盖：

- 首页：3 个工具卡片正常渲染。
- MyData：导入 CSV 后正确显示 `Alice` / `Bob` 两行与 3 列；导入真实 `.xlsx` 后正确显示 `赵六` / `Sun Qi`、`123.45`。
- SheetCompare：上传 A/B 两版 CSV，自动识别主键 `id`，显示 1 新增（Carol）、1 修改（Bob → Bobby / 200 → 250）。
- anonymizer：Pyodide 在 CSP 下初始化成功，状态为 `Ready. You can disconnect from the internet.`；Service Worker 注册 1 个；本地 openpyxl 安装与离线缓存校验通过。
- 全过程未观察到跨源请求、非 GET 请求或 CSP 报错。

## 2. 对照选型文档的发布门槛

| # | 文档要求 | 状态 | 证据 / 缺口 |
| --- | --- | --- | --- |
| 1 | 锁定版本 | ✅ 完成 | `SOURCES.lock`（提交）、`pins.env`（镜像 digest、xlsx SHA-256）、npm lockfile |
| 2 | 依赖许可及漏洞扫描 | ⚠️ 部分 | 许可证已收集；生产依赖 0 漏洞（SheetCompare）与 0 运行时漏洞（MyData，xlsx 覆盖后）；构建期 Vite/source-map-js 公告未修复，见 `AUDIT.md` |
| 3 | 第三方声明 | ✅ 完成 | `/licenses/` + 构建生成的 `THIRD_PARTY_NOTICES.txt` + `deps/` |
| 4 | 无密钥或客户文件入库 | ✅ 完成 | `.gitignore`、无持久卷、无 `.env` 入库；服务端不保存文件 |
| 5 | 验证无文件上传 | ⚠️ 部分 | 服务端仅 GET/HEAD、POST 405、`client_max_body_size 64k`；浏览器抓包未发现外部/非 GET 请求；未做完整网络代理审计 |
| 6 | 无第三方遥测 | ✅ 完成 | 静态扫描 + 代码审查 + 浏览器网络事件（无跨源请求） |
| 7 | CSP（含 Worker） | ✅ 完成 | 每个 location 独立 CSP；`worker.js`/`sw.js` 单独下发；HTTP 验收覆盖 |
| 8 | 文件大小限制 | ⚠️ 部分 | 服务端请求体 64k；客户端导入文件大小上限未审查/未配置 |
| 9 | 恶意 XLSX/CSV 防护 | ❌ 未完成 | 仅升级/审查依赖；无 ZIP 炸弹、超大表、异常样本回归 |
| 10 | 公式注入防护 | ❌ 未验证 | 未测试导出 CSV/HTML 的公式前缀转义；真实发布前必须验证 |
| 11 | 隐藏工作表及元数据残留 | ❌ 未验证 | 未做样本检查 |
| 12 | 脱敏映射单独保存 | ✅ 完成 | 上游设计：映射密钥单独文件、不进入 `masked.zip`；首页明确提示 |
| 13 | 不宣称假名化等于匿名化 | ✅ 完成 | 首页“使用前须知”、README、AUDIT 均明确 |
| 14 | 对账仿真数据验证 | ❌ 未完成 | SheetCompare 仅单主键 CSV/TSV；重复键、分批收货、单位/金额精度未实现/未验证 |
| 15 | CPU/内存与浏览器峰值检查 | ⚠️ 部分 | 容器 0.5 CPU/256 MB、空闲 3.6 MiB；未压测，未测大文件浏览器峰值 |
| 16 | 部署可行性/健康检查/回滚 | ✅ 完成 | `up` 健康检查、33 项 HTTP 验收、无持久卷回滚路径、文档见 README §8 |
| 17 | Cloudflare Pages / GitHub 私有仓库 / 监控 | ❌ 未配置 | 当前仅服务器本机构建与内网访问；无公网发布流水线、无可选监控 |
| 18 | 低关注度项目先审查 | ✅ 完成 | `AUDIT.md`：网络调用、遥测、依赖、许可证、Worker CSP、Service Worker 均已静态审查 |
| 19 | 许可合规（MIT/Apache/NOTICE/MPL） | ✅ 完成 | 上游 LICENSE 全文、Pyodide MPL-2.0 与源码地址、依赖 LICENSE/NOTICE 归档；未修改上游源码 |
| 20 | 商标合规 | ✅ 完成 | 首页与声明注明无隶属关系；未使用上游商标作为品牌 |

## 3. 发布前必须补齐

1. 用真实/仿真数据回归 MyData 的 XLSX 导出与复杂工作簿（大文件、公式、隐藏工作表、宏、异常 ZIP），以及公式注入转义。
2. 对 SheetCompare 实现采购对账规则（组合键、分批收货汇总、单位/金额精度、重复键策略），并用仿真数据验证。
3. 为客户端导入增加文件大小/行数上限与明确错误提示。
4. 压测容器与浏览器峰值，补充监控与告警。
5. 公网发布需增加 TLS、鉴权/限流、独立域名拆分（消除同源耦合），并配置 Cloudflare Pages 或等价发布通道。
6. 若保留构建期依赖或升级 Vite，重新跑 `npm audit` 与浏览器回归。

## 4. 复现命令

```bash
cd /root/zhou_sp/fuwei_sp1/DataFix
bash deploy.sh fetch && bash deploy.sh build
bash deploy.sh up
bash deploy.sh smoke
bash deploy.sh status

# 可选：浏览器冒烟（需另行安装 playwright，不进入运行时镜像）
mkdir -p /tmp/datafix-e2e && cd /tmp/datafix-e2e && npm init -y && npm i playwright
npx playwright install chromium
cd /root/zhou_sp/fuwei_sp1/DataFix
NODE_PATH=/tmp/datafix-e2e/node_modules node scripts/browser-check.js
```
