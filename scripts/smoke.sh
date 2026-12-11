#!/usr/bin/env bash
# 对运行中的 DataFix 容器做 HTTP 验收。
# 用法: smoke.sh [base-url]
set -uo pipefail

BASE="${1:-http://127.0.0.1:18474}"
BASE="${BASE%/}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0
ok()  { PASS=$((PASS + 1)); printf '  ok   %s\n' "$*"; }
bad() { FAIL=$((FAIL + 1)); printf '  FAIL %s\n' "$*"; }

http() { # path outfile -> 设置 CODE / HEADERS / BODY
  local path="$1" out="$2"
  : > "$TMP/h"
  CODE="$(curl -sS -m 20 -o "$out" -D "$TMP/h" -w '%{http_code}' "$BASE$path" 2>"$TMP/e" || echo 000)"
  HEADERS="$TMP/h"
  BODY="$out"
}

expect_status() {
  local path="$1" want="$2" label="${3:-$1}"
  http "$path" "$TMP/b"
  if [[ "$CODE" == "$want" ]]; then ok "$label -> $CODE"; else bad "$label -> $CODE（期望 $want）"; fi
}

expect_body() {
  local path="$1" needle="$2" label="${3:-$1}"
  http "$path" "$TMP/b"
  if [[ "$CODE" == "200" ]] && grep -qF -- "$needle" "$BODY"; then
    ok "$label 内容包含 \"$needle\""
  else
    bad "$label 内容缺少 \"$needle\"（HTTP $CODE）"
  fi
}

expect_header() {
  local path="$1" name="$2" pattern="$3" label="${4:-$1}"
  http "$path" "$TMP/b"
  if grep -qiE "^${name}:[[:space:]]*.*${pattern}" "$HEADERS"; then
    ok "$label 响应头 $name 匹配 /$pattern/"
  else
    bad "$label 响应头 $name 未匹配 /$pattern/"
  fi
}

expect_no_header() {
  local path="$1" name="$2" pattern="$3" label="${4:-$1}"
  http "$path" "$TMP/b"
  if grep -qiE "^${name}:[[:space:]]*.*${pattern}" "$HEADERS"; then
    bad "$label 出现了不应存在的 $name /$pattern/"
  else
    ok "$label 未出现 $name /$pattern/"
  fi
}

printf 'DataFix HTTP 验收：%s\n' "$BASE"

# 可用性与内容
expect_status "/healthz" 200 "健康检查"
expect_body   "/healthz" "ok" "健康检查"
expect_status "/" 200 "首页"
expect_body   "/" "DataFix" "首页"
expect_status "/mydata/" 200 "MyData"
expect_body   "/mydata/" "MyData" "MyData"
expect_status "/anonymizer/" 200 "Anonymizer"
expect_body   "/anonymizer/" "Anonymizer" "Anonymizer"
expect_status "/sheetcompare/" 200 "SheetCompare"
expect_body   "/sheetcompare/" "SheetCompare" "SheetCompare"
expect_status "/licenses/" 200 "许可证索引"
expect_body   "/robots.txt" "Allow" "robots.txt"
expect_status "/guide/" 200 "使用指南 / Guide"
expect_body   "/guide/" "WORKED EXAMPLES" "使用指南 / Guide"
expect_body   "/guide/" "操作示例" "使用指南 / Guide"
expect_status "/samples/sales.xlsx" 200 "示例 sales.xlsx"
expect_status "/samples/orders-before.csv" 200 "示例 orders-before.csv"
expect_body   "/BUILD-INFO.txt" "mydata=" "构建信息"

# 安全响应头（以 MyData 为例）
expect_header "/mydata/" "Content-Security-Policy" "default-src 'none'" "MyData CSP"
expect_header "/mydata/" "Content-Security-Policy" "connect-src 'none'" "MyData CSP"
expect_header "/mydata/" "X-Content-Type-Options" "nosniff" "MyData"
expect_header "/mydata/" "X-Frame-Options" "DENY" "MyData"
expect_header "/mydata/" "Referrer-Policy" "no-referrer" "MyData"
expect_header "/mydata/" "X-Robots-Tag" "noindex" "MyData"
expect_no_header "/mydata/" "Server" "nginx/[0-9]" "版本隐藏"
expect_no_header "/mydata/" "Set-Cookie" "." "无 Cookie"
expect_header "/sheetcompare/" "Content-Security-Policy" "worker-src 'self'" "SheetCompare CSP"
expect_header "/" "Content-Security-Policy" "script-src 'self'" "首页 CSP"

# Worker / Service Worker 的独立 CSP
expect_header "/anonymizer/js/worker.js" "Content-Security-Policy" "wasm-unsafe-eval" "Worker CSP"
expect_header "/anonymizer/js/worker.js" "Content-Security-Policy" "connect-src 'self'" "Worker CSP"
expect_header "/anonymizer/sw.js" "Content-Security-Policy" "connect-src 'self'" "Service Worker CSP"
expect_header "/anonymizer/sw.js" "Cache-Control" "no-cache" "Service Worker 缓存策略"

# 方法限制
post_code="$(curl -sS -m 20 -o /dev/null -w '%{http_code}' -X POST "$BASE/" 2>/dev/null || echo 000)"
if [[ "$post_code" == "405" ]]; then
  ok "POST / 被拒绝 -> $post_code"
else
  bad "POST / 未被拒绝 -> $post_code（期望 405）"
fi

# 静态资源 MIME 与缓存
http "/anonymizer/vendor/pyodide/pyodide.asm.wasm" "$TMP/wasm"
if grep -qiE '^Content-Type:[[:space:]]*application/wasm' "$HEADERS"; then
  ok "Pyodide wasm MIME 正确"
else
  bad "Pyodide wasm MIME 不正确：$(grep -i '^Content-Type' "$HEADERS" | tr -d '\r')"
fi
expect_header "/anonymizer/vendor/pyodide/pyodide.asm.wasm" "Cache-Control" "immutable" "Pyodide 运行时缓存"

http "/anonymizer/vendor/pyodide/pyodide.mjs" "$TMP/mjs"
if grep -qiE '^Content-Type:[[:space:]]*application/javascript' "$HEADERS"; then
  ok "Pyodide .mjs MIME 正确（可被动态 import）"
else
  bad "Pyodide .mjs MIME 错误：$(grep -i '^Content-Type' "$HEADERS" | tr -d '\r')"
fi

http "/sheetcompare/" "$TMP/sc"
asset="$(grep -oE 'src="[^"]+\.js"' "$TMP/sc" | head -1 | sed 's/^src="//;s/"$//')"
case "$asset" in
  http*) asset_url="$asset" ;;
  /*)    asset_url="$asset" ;;
  "")    asset_url="" ;;
  *)     asset_url="/sheetcompare/${asset#./}" ;;
esac
if [[ -n "$asset_url" ]]; then
  expect_header "$asset_url" "Cache-Control" "immutable" "SheetCompare 构建资源缓存（$asset_url）"
else
  bad "未从 SheetCompare 首页解析到构建资源"
fi

# gzip
: > "$TMP/h"
curl -sS -m 20 -o /dev/null -D "$TMP/h" -H 'Accept-Encoding: gzip' "$BASE/mydata/" >/dev/null 2>&1 || true
if grep -qiE '^Content-Encoding:[[:space:]]*gzip' "$TMP/h"; then
  ok "gzip 已启用"
else
  bad "未检测到 gzip Content-Encoding"
fi

echo
if (( FAIL > 0 )); then
  printf '验收失败：%d 项通过，%d 项失败\n' "$PASS" "$FAIL"
  exit 1
fi
printf '验收通过：%d 项全部通过\n' "$PASS"
