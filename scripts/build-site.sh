#!/usr/bin/env bash
# 在本机构建三个应用的静态产物，并组装到 site/。
# 构建只在部署机/CI 执行；运行时容器只包含 Nginx 与静态文件。
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

SITE="$ROOT/site"
VENDOR="$ROOT/vendor"
BUILD="$ROOT/.build"
# shellcheck disable=SC1091
source "$ROOT/pins.env"
export XLSX_VERSION

log() { printf '[build] %s\n' "$*"; }
die() { printf '[build] ERROR: %s\n' "$*" >&2; exit 1; }

command -v node >/dev/null 2>&1 || die "未找到 Node.js（需要 20+）"
command -v npm >/dev/null 2>&1 || die "未找到 npm"
command -v sha256sum >/dev/null 2>&1 || die "未找到 sha256sum"

NODE_MAJOR="$(node -p 'process.versions.node.split(".")[0]')"
(( NODE_MAJOR >= 20 )) || die "Node.js 版本过低：$(node -v)，需要 20+"

[[ -f "$VENDOR/mydata/package.json" && -f "$VENDOR/anonymizer/index.html" && -f "$VENDOR/SheetCompare/package.json" ]] \
  || die "vendor/ 不完整，请先执行 scripts/fetch-sources.sh"

rm -rf "$SITE" "$BUILD"
mkdir -p "$SITE"/{mydata,anonymizer,sheetcompare,guide,samples,assets/shots,licenses/deps} "$BUILD"

# ---------- MyData ----------
log "安装 MyData 依赖（npm ci，禁用安装脚本）"
( cd "$VENDOR/mydata" && npm ci --ignore-scripts --no-audit --no-fund )

log "覆盖 xlsx -> $XLSX_VERSION（固定 URL + SHA-256，不改上游清单）"
curl -fsSL --retry 3 --max-time 180 "$XLSX_URL" -o "$BUILD/xlsx-$XLSX_VERSION.tgz"
( cd "$BUILD" && printf '%s  %s\n' "$XLSX_SHA256" "xlsx-$XLSX_VERSION.tgz" | sha256sum -c - )
( cd "$VENDOR/mydata" && npm install --no-save --no-audit --no-fund "$BUILD/xlsx-$XLSX_VERSION.tgz" >/dev/null )
( cd "$VENDOR/mydata" && node -e '
  const p = require("./node_modules/xlsx/package.json");
  if (p.version !== process.env.XLSX_VERSION) {
    console.error("xlsx 版本覆盖失败：" + p.version);
    process.exit(1);
  }
' )

log "构建 MyData"
( cd "$VENDOR/mydata" && npm run build )

# ---------- SheetCompare ----------
log "安装 SheetCompare 依赖（npm ci，禁用安装脚本）"
( cd "$VENDOR/SheetCompare" && npm ci --ignore-scripts --no-audit --no-fund )

log "构建 SheetCompare（相对 base，兼容根路径与 Pages 子路径）"
( cd "$VENDOR/SheetCompare" && ./node_modules/.bin/tsc -b && ./node_modules/.bin/vite build --base=./ )

# ---------- 组装 ----------
log "组装 site/"
cp "$VENDOR/mydata/dist/index.html" "$SITE/mydata/index.html"
cp -a "$VENDOR/anonymizer"/{index.html,css,js,py,static,vendor,sw.js} "$SITE/anonymizer/"
cp -a "$VENDOR/SheetCompare/dist/." "$SITE/sheetcompare/"
cp "$ROOT/landing/index.html" "$SITE/index.html"
cp -a "$ROOT/landing/guide/." "$SITE/guide/"
cp "$ROOT/landing/style.css" "$SITE/assets/landing.css"
cp "$ROOT/landing/lang.js" "$SITE/assets/lang.js"
cp "$ROOT/docs/evidence/mydata.png" "$SITE/assets/shots/mydata.png"
cp "$ROOT/docs/evidence/sheetcompare.png" "$SITE/assets/shots/sheetcompare.png"
cp "$ROOT/docs/evidence/anonymizer.png" "$SITE/assets/shots/anonymizer.png"
( cd "$VENDOR/mydata" && NODE_PATH="$VENDOR/mydata/node_modules" node "$ROOT/scripts/build-samples.js" "$ROOT/samples" "$SITE/samples" )
printf 'User-agent: *\nAllow: /\n' > "$SITE/robots.txt"
touch "$SITE/.nojekyll"

# GitHub Pages 无法下发自定义响应头，因此把同等 CSP 写入 meta。
# 容器部署仍有 Nginx 响应头，两处策略一致（meta 中省略 frame-ancestors）。
MYDATA_CSP="default-src 'none'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; font-src 'self' data:; connect-src 'none'; worker-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'"
SC_CSP="default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' data:; font-src 'self'; connect-src 'none'; worker-src 'self'; manifest-src 'none'; object-src 'none'; media-src 'none'; base-uri 'none'; form-action 'none'"
python3 - "$SITE" "$MYDATA_CSP" "$SC_CSP" <<'PY'
import pathlib, sys
site = pathlib.Path(sys.argv[1])
mydata, sc = sys.argv[2], sys.argv[3]
def inject(path, policy):
    p = pathlib.Path(path)
    html = p.read_text("utf-8")
    tag = f'<meta http-equiv="Content-Security-Policy" content="{policy}">'
    if "http-equiv=\"Content-Security-Policy\"" in html:
        return
    html = html.replace("<head>", "<head>" + tag, 1)
    p.write_text(html, "utf-8")
inject(site / "mydata/index.html", mydata)
inject(site / "sheetcompare/index.html", sc)
PY

# 上游许可证 + 第三方声明
cp "$ROOT"/licenses/upstream/*.txt "$SITE/licenses/"
cp "$ROOT"/licenses/vendor/*.txt "$SITE/licenses/"
cp "$VENDOR/anonymizer/vendor/jszip/LICENSE.markdown" "$SITE/licenses/JSZip-LICENSE.markdown"
bash "$ROOT/scripts/collect-licenses.sh" "$SITE"

# ---------- 构建信息 ----------
MYDATA_SHA="$(cat "$VENDOR/mydata/.source-sha")"
ANON_SHA="$(cat "$VENDOR/anonymizer/.source-sha")"
SC_SHA="$(cat "$VENDOR/SheetCompare/.source-sha")"
{
  echo "DataFix static build"
  echo "built_at=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "node=$(node -v) npm=$(npm -v)"
  echo "mydata=$MYDATA_SHA"
  echo "anonymizer=$ANON_SHA"
  echo "sheetcompare=$SC_SHA"
  echo "xlsx=$XLSX_VERSION sha256=$XLSX_SHA256"
  echo "nginx_image=$NGINX_IMAGE"
  [[ -n "${PAGES_URL:-}" ]] && echo "pages_url=$PAGES_URL"
  echo "files=$(find "$SITE" -type f | wc -l | tr -d ' ')"
  echo "bytes=$(du -sb "$SITE" | cut -f1)"
} > "$SITE/BUILD-INFO.txt"

log "构建完成：$(du -sh "$SITE" | cut -f1)，$(find "$SITE" -type f | wc -l | tr -d ' ') 个文件"
