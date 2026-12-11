#!/usr/bin/env bash
# 收集随站点分发的第三方许可证与声明，生成 site/licenses/ 内容。
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SITE="${1:?用法: collect-licenses.sh <site-dir>}"
LIC="$SITE/licenses"
DEPS="$LIC/deps"
VENDOR="$ROOT/vendor"
# shellcheck disable=SC1091
source "$ROOT/pins.env"

[[ -d "$SITE" ]] || { echo "[licenses] ERROR: 站点目录不存在：$SITE" >&2; exit 1; }
mkdir -p "$DEPS"

# 从 package-lock.json 读取生产依赖（排除 dev 标记），复制其许可证/声明文件。
collect_npm() {
  local app="$1"
  [[ -f "$app/package-lock.json" ]] || return 0
  node - "$app" "$DEPS" <<'NODE'
const fs = require("fs");
const path = require("path");
const [app, deps] = process.argv.slice(2);
const lock = JSON.parse(fs.readFileSync(path.join(app, "package-lock.json"), "utf8"));
const entries = lock.packages || {};
let copied = 0;
for (const [rel, meta] of Object.entries(entries)) {
  if (!rel || meta.dev || meta.link) continue;
  const dir = path.join(app, rel);
  const pkgFile = path.join(dir, "package.json");
  if (!fs.existsSync(pkgFile)) continue;
  let pkg;
  try { pkg = JSON.parse(fs.readFileSync(pkgFile, "utf8")); } catch { continue; }
  const name = pkg.name || rel.replace(/^node_modules\//, "");
  const ver = pkg.version || "0";
  const dest = path.join(deps, `${name.replace(/\//g, "_")}@${ver}`);
  fs.mkdirSync(dest, { recursive: true });
  for (const f of fs.readdirSync(dir)) {
    if (!/^(LICEN[CS]E|COPYING|NOTICE)/i.test(f)) continue;
    const src = path.join(dir, f);
    if (!fs.statSync(src).isFile()) continue;
    fs.copyFileSync(src, path.join(dest, f));
    copied++;
  }
}
console.log(`[licenses] ${path.basename(app)}: 已收集 ${copied} 个许可证文件`);
NODE
}

collect_npm "$VENDOR/mydata"
collect_npm "$VENDOR/SheetCompare"

# 匿名化工具随仓库分发的 Pyodide / openpyxl / et_xmlfile 等（wheel 内的许可证）。
for w in "$VENDOR"/anonymizer/vendor/wheels/*.whl; do
  [[ -f "$w" ]] || continue
  base="$(basename "$w" .whl)"
  dest="$DEPS/PyPI-${base}"
  mkdir -p "$dest"
  while IFS= read -r f; do
    unzip -p "$w" "$f" > "$dest/$(basename "$f")" 2>/dev/null || true
  done < <(unzip -Z1 "$w" | grep -iE '(^|/)(LICEN[CS]E|LICENCE|COPYING|NOTICE)' || true)
  unzip -p "$w" '*/METADATA' 2>/dev/null | sed -n '1,25p' > "$dest/METADATA.txt" || true
done

# 字体（Geist，OFL-1.1）在构建产物中已附带 OFL.txt，额外归档一份。
[[ -f "$SITE/sheetcompare/fonts/OFL.txt" ]] && cp "$SITE/sheetcompare/fonts/OFL.txt" "$DEPS/Geist-Fonts-OFL-1.1.txt"

# 声明正文
{
  echo "DataFix — 第三方组件与许可证声明"
  echo "生成时间（UTC）：$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo
  echo "一、上游应用（固定提交，未修改源码）"
  while IFS=$'\t' read -r name url sha license; do
    [[ -z "${name:-}" || "${name:0:1}" == "#" ]] && continue
    printf '  - %s（%s）\n    %s\n    commit %s\n' "$name" "$license" "$url" "$sha"
  done < "$ROOT/SOURCES.lock"
  echo
  echo "二、随站点分发的主要运行时组件"
  echo "  - React / React DOM        MIT"
  echo "  - Lucide React             ISC"
  echo "  - SheetJS (xlsx)           Apache-2.0（构建时固定为 $XLSX_VERSION）"
  echo "  - PapaParse                MIT"
  echo "  - Pyodide / micropip       MPL-2.0（官方发行文件，未修改；源码：https://github.com/pyodide/pyodide）"
  echo "  - openpyxl / et_xmlfile    MIT"
  echo "  - JSZip                    MIT 或 GPLv3（本项目按 MIT 使用）"
  echo "  - Geist / Geist Pixel 字体 OFL-1.1"
  echo "  - Nginx（容器基础镜像）    BSD-2-Clause"
  echo
  echo "三、仅构建期使用、不随站点分发"
  echo "  - Node.js、npm、Vite、TypeScript、Tailwind CSS、PostCSS、Vitest 及"
  echo "    其构建期依赖。相关公告见 docs/AUDIT.md。"
  echo
  echo "四、许可证全文"
  echo "  - 本目录下的 *.txt 为上游应用/基础组件许可证。"
  echo "  - deps/ 按 <组件>@<版本> 归档生产依赖的 LICENSE / NOTICE 文件。"
  echo "  - 上游应用的完整源码见 SOURCES.lock 中固定提交。"
  echo
  echo "五、使用限制"
  echo "  - 不将上游项目名称或商标用作本项目品牌。"
  echo "  - 修改后的分发（如有）需保留版权与许可全文；Apache-2.0 组件需标注修改。"
} > "$LIC/THIRD_PARTY_NOTICES.txt"

# 许可证索引页（无脚本，复用落地页样式）
{
  echo '<!doctype html>'
  echo '<html lang="zh-CN"><head><meta charset="utf-8">'
  echo '<meta name="viewport" content="width=device-width,initial-scale=1">'
  echo '<meta http-equiv="Content-Security-Policy" content="default-src '\''none'\''; style-src '\''self'\''; base-uri '\''none'\''">'
  echo '<title>DataFix｜第三方许可证</title>'
  echo '<link rel="stylesheet" href="../assets/landing.css">'
  echo '</head><body><main class="wrap">'
  echo '<p><a href="../">← 返回 DataFix</a></p>'
  echo '<h1>第三方许可证与声明</h1>'
  echo '<p>本站点分发的所有组件均为开源软件。完整声明见 <a href="THIRD_PARTY_NOTICES.txt">THIRD_PARTY_NOTICES.txt</a>，生产依赖的许可证文件位于 <a href="deps/">deps/</a>。</p>'
  echo '<h2>上游应用</h2><ul>'
  echo '<li>MyData — MIT — <a href="MyData-MIT.txt">许可证全文</a></li>'
  echo '<li>anonymizer — Apache-2.0 — <a href="Anonymizer-Apache-2.0.txt">许可证全文</a></li>'
  echo '<li>SheetCompare — MIT — <a href="SheetCompare-MIT.txt">许可证全文</a></li>'
  echo '</ul><h2>基础组件</h2><ul>'
  echo '<li>Pyodide — MPL-2.0 — <a href="Pyodide-MPL-2.0.txt">许可证全文</a></li>'
  echo '<li>JSZip — MIT / GPLv3 双许可 — <a href="JSZip-dual-MIT-GPLv3.txt">许可证全文</a></li>'
  echo '<li>Nginx — BSD-2-Clause — <a href="NGINX-BSD-2-Clause.txt">许可证全文</a></li>'
  echo '</ul>'
  echo '<p class="muted">构建信息：<a href="../BUILD-INFO.txt">BUILD-INFO.txt</a></p>'
  echo '</main></body></html>'
} > "$LIC/index.html"

# deps/ 索引：GitHub Pages 不提供目录列表，必须生成静态页。
{
  echo '<!doctype html>'
  echo '<html lang="zh-CN"><head><meta charset="utf-8">'
  echo '<meta name="viewport" content="width=device-width,initial-scale=1">'
  echo '<meta http-equiv="Content-Security-Policy" content="default-src '\''none'\''; style-src '\''self'\''; base-uri '\''none'\''">'
  echo '<title>DataFix｜依赖许可证</title>'
  echo '<link rel="stylesheet" href="../../assets/landing.css">'
  echo '</head><body><main class="wrap">'
  echo '<p><a href="../">← 许可证索引</a></p>'
  echo '<h1>依赖许可证文件</h1>'
  echo '<p class="muted">按 &lt;组件&gt;@&lt;版本&gt; 归档。共 '"$(find "$DEPS" -type f ! -name index.html | wc -l | tr -d ' ')"' 个文件。</p>'
  echo '<ul>'
  while IFS= read -r f; do
    rel="${f#$DEPS/}"
    printf '<li><a href="%s">%s</a></li>\n' "$rel" "$rel"
  done < <(find "$DEPS" -type f ! -name index.html | sort)
  echo '</ul></main></body></html>'
} > "$DEPS/index.html"

echo "[licenses] 已生成 $LIC"
