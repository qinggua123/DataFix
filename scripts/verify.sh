#!/usr/bin/env bash
# 静态验收：源码摘要、构建产物、许可证、外链与遥测扫描。
# 不依赖 Docker；HTTP 行为由 scripts/smoke.sh 验证。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
SITE="$ROOT/site"

PASS=0
FAIL=0
ok()  { PASS=$((PASS + 1)); printf '  ok   %s\n' "$*"; }
bad() { FAIL=$((FAIL + 1)); printf '  FAIL %s\n' "$*"; }

printf 'DataFix 静态验收\n'

# 1. 源码摘要
if [[ -s SOURCES.lock ]]; then
  while IFS=$'\t' read -r name url sha license; do
    [[ -z "${name:-}" || "${name:0:1}" == "#" ]] && continue
    marker="vendor/$name/.source-sha"
    if [[ -f "$marker" && "$(cat "$marker")" == "$sha" ]]; then
      ok "源码固定 $name@${sha:0:12}（$license）"
    else
      bad "源码摘要不符：$name（期望 ${sha:0:12}）"
    fi
  done < SOURCES.lock
else
  bad "缺少 SOURCES.lock"
fi

# 2. 构建产物
required=(
  "site/index.html"
  "site/guide/index.html"
  "site/assets/landing.css"
  "site/assets/lang.js"
  "site/assets/shots/mydata.png"
  "site/assets/shots/sheetcompare.png"
  "site/assets/shots/anonymizer.png"
  "site/samples/sales.xlsx"
  "site/samples/sales.csv"
  "site/samples/employees.csv"
  "site/samples/employees.xlsx"
  "site/samples/orders-before.csv"
  "site/samples/orders-after.csv"
  "site/robots.txt"
  "site/.nojekyll"
  "site/BUILD-INFO.txt"
  "site/mydata/index.html"
  "site/anonymizer/index.html"
  "site/anonymizer/sw.js"
  "site/anonymizer/js/worker.js"
  "site/anonymizer/vendor/pyodide/pyodide.asm.wasm"
  "site/anonymizer/vendor/pyodide/pyodide-lock.json"
  "site/sheetcompare/index.html"
  "site/licenses/index.html"
  "site/licenses/THIRD_PARTY_NOTICES.txt"
  "site/licenses/deps/index.html"
  "site/licenses/MyData-MIT.txt"
  "site/licenses/Anonymizer-Apache-2.0.txt"
  "site/licenses/SheetCompare-MIT.txt"
  "site/licenses/Pyodide-MPL-2.0.txt"
  "site/licenses/NGINX-BSD-2-Clause.txt"
)
for f in "${required[@]}"; do
  if [[ "$f" == "site/.nojekyll" ]]; then
    if [[ -e "$f" ]]; then ok "存在 $f"; else bad "缺少 $f"; fi
  elif [[ -s "$f" ]]; then
    ok "存在 $f"
  else
    bad "缺少或为空 $f"
  fi
done

if [[ -f site/mydata/index.html ]]; then
  bytes="$(stat -c %s site/mydata/index.html)"
  (( bytes > 700000 )) && ok "MyData 单文件构建 ${bytes} 字节" || bad "MyData 构建异常（${bytes} 字节）"
fi
if [[ -f site/BUILD-INFO.txt ]]; then
  while IFS=$'\t' read -r name _ sha _; do
    [[ -z "${name:-}" || "${name:0:1}" == "#" ]] && continue
    grep -q "^[a-z]*=$sha" site/BUILD-INFO.txt && ok "构建信息包含 $name 摘要" || bad "构建信息缺少 $name 摘要"
  done < SOURCES.lock
fi

size_kb="$(du -sk site | cut -f1)"
if (( size_kb < 40000 )); then ok "站点体积 ${size_kb} KiB（< 40 MiB）"; else bad "站点体积过大：${size_kb} KiB"; fi

# 3. 许可证数量
dep_count="$(find site/licenses/deps -type f 2>/dev/null | wc -l | tr -d ' ')"
(( dep_count >= 20 )) && ok "依赖许可证文件 ${dep_count} 个" || bad "依赖许可证文件过少：${dep_count}"

# 4. Pages 子路径适配：本地资源必须是相对路径；HTML 必须有 meta CSP
if grep -rEn '(src|href)="/(assets|mydata|anonymizer|sheetcompare|licenses|BUILD-INFO|robots)' site --include='*.html' >/dev/null 2>&1; then
  bad "发现根绝对路径（Pages 子路径会失效）：$(grep -rEn '(src|href)="/(assets|mydata|anonymizer|sheetcompare|licenses|BUILD-INFO|robots)' site --include='*.html' | head -3 | tr '\n' ' ')"
else
  ok "本地资源均为相对路径（兼容 Pages 子路径）"
fi
for f in site/index.html site/guide/index.html site/mydata/index.html site/sheetcompare/index.html site/anonymizer/index.html site/licenses/index.html site/licenses/deps/index.html; do
  if grep -qi 'http-equiv="Content-Security-Policy"' "$f"; then ok "meta CSP：$f"; else bad "缺少 meta CSP：$f"; fi
done

# 5. 外链子资源扫描（不检查 <a> 与 canonical 元数据）
if command -v python3 >/dev/null 2>&1; then
  if python3 - "$SITE" <<'PY'
import pathlib, re, sys
root = pathlib.Path(sys.argv[1])
tag_re = re.compile(r'<(script|link|img|iframe|source|video|audio|embed)\b[^>]*>', re.I)
attr_re = re.compile(r'\b(?:src|href)\s*=\s*["\']\s*(https?://[^"\']+)', re.I)
css_re = re.compile(r'url\(\s*["\']?\s*(https?://[^)"\']+)', re.I)
bad = []
for p in root.rglob('*'):
    if not p.is_file() or p.suffix.lower() not in {'.html', '.css', '.js', '.mjs'}:
        continue
    text = p.read_text('utf-8', 'ignore')
    for tag in tag_re.finditer(text):
        chunk = tag.group(0)
        if tag.group(1).lower() == 'link' and re.search(r'rel\s*=\s*["\'][^"\']*canonical', chunk, re.I):
            continue
        m = attr_re.search(chunk)
        if m:
            bad.append(f"{p.relative_to(root)}: {m.group(1)}")
    for m in css_re.finditer(text):
        bad.append(f"{p.relative_to(root)}: {m.group(1)}")
if bad:
    print("外部子资源引用：")
    for b in sorted(set(bad))[:20]:
        print("  -", b)
    sys.exit(1)
sys.exit(0)
PY
  then
    ok "未发现外部子资源引用"
  else
    bad "发现外部子资源引用"
  fi
else
  bad "未找到 python3，无法扫描外链"
fi

# 6. 遥测/统计脚本关键字（排除 vendored 运行时）
if grep -rIilE 'google-analytics|googletagmanager|gtag\(|plausible\.io|umami|sentry\.io|segment\.io|hotjar|posthog' site \
     --exclude-dir=vendor --exclude-dir=licenses >/dev/null 2>&1; then
  bad "发现疑似遥测关键字：$(grep -rIilE 'google-analytics|googletagmanager|gtag\(|plausible\.io|umami|sentry\.io|segment\.io|hotjar|posthog' site --exclude-dir=vendor --exclude-dir=licenses | tr '\n' ' ')"
else
  ok "未发现遥测/统计关键字"
fi

# 7. 站点中不应包含开发物料
if find site -name node_modules -o -name '*.map' -o -name '.env' | grep -q .; then
  bad "站点包含开发物料（node_modules/*.map/.env）"
else
  ok "站点不含开发物料"
fi

# 8. Nginx 配置静态检查与 compose 语法
for needle in "request_method !~ ^(GET|HEAD)$" "wasm-unsafe-eval" "connect-src 'none'" "X-Content-Type-Options"; do
  if grep -rqF -- "$needle" nginx/; then
    ok "nginx 配置包含：$needle"
  else
    bad "nginx 配置缺少：$needle"
  fi
done
if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
  if docker compose config -q >/dev/null 2>&1; then ok "docker compose 配置有效"; else bad "docker compose 配置无效"; fi
else
  ok "跳过 compose 校验（无 docker）"
fi

# 9. 脚本语法
for s in deploy.sh scripts/fetch-sources.sh scripts/build-site.sh scripts/collect-licenses.sh scripts/verify.sh scripts/smoke.sh; do
  if bash -n "$s"; then ok "语法通过 $s"; else bad "语法错误 $s"; fi
done
if command -v node >/dev/null 2>&1; then
  for js in scripts/browser-check.js scripts/build-samples.js landing/lang.js; do
    if node --check "$js" >/dev/null 2>&1; then ok "语法通过 $js"; else bad "语法错误 $js"; fi
  done
fi

echo
if (( FAIL > 0 )); then
  printf '静态验收失败：%d 项通过，%d 项失败\n' "$PASS" "$FAIL"
  exit 1
fi
printf '静态验收通过：%d 项全部通过\n' "$PASS"
