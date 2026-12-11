#!/usr/bin/env bash
# DataFix 部署入口。默认只绑定 127.0.0.1，通过 SSH 隧道访问。
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

# 只解析 .env 中与部署相关的两个键，避免执行任意内容。
if [[ -f "$ROOT/.env" ]]; then
  while IFS='=' read -r key value; do
    key="${key%%[[:space:]]*}"
    value="${value%$'\r'}"
    case "$key" in
      DATAFIX_BIND|DATAFIX_PORT) export "$key=$value" ;;
    esac
  done < "$ROOT/.env"
fi

# shellcheck disable=SC1091
source "$ROOT/pins.env"
export NGINX_IMAGE

HOST_BIND="${DATAFIX_BIND:-127.0.0.1}"
HOST_PORT="${DATAFIX_PORT:-18474}"
CONTAINER="datafix-web"
SITE="$ROOT/site"

log() { printf '[datafix] %s\n' "$*"; }
die() { printf '[datafix] ERROR: %s\n' "$*" >&2; exit 1; }

require_docker() {
  command -v docker >/dev/null 2>&1 || die "未找到 docker"
  docker info >/dev/null 2>&1 || die "Docker 守护进程不可用（检查权限或服务状态）"
  docker compose version >/dev/null 2>&1 || die "需要 Docker Compose v2（docker compose）"
}

base_url() {
  if [[ "$HOST_BIND" == "0.0.0.0" || "$HOST_BIND" == "::" ]]; then
    printf 'http://127.0.0.1:%s' "$HOST_PORT"
  else
    printf 'http://%s:%s' "$HOST_BIND" "$HOST_PORT"
  fi
}

print_access() {
  local url; url="$(base_url)"
  cat <<EOF

  DATA FIX 已启动
  ------------------------------------------------------------
  本机地址（服务器上） : $url
  健康检查             : $url/healthz
  工具入口             : $url/         （MyData / Anonymizer / SheetCompare）
  构建信息             : $url/BUILD-INFO.txt

  在本地电脑另开终端，建立 SSH 隧道：
    ssh -N -L 127.0.0.1:${HOST_PORT}:127.0.0.1:${HOST_PORT} <用户名>@<服务器IP>
  然后浏览器打开：http://127.0.0.1:${HOST_PORT}
  （无需开放云安全组；不要将端口直接暴露到公网）

EOF
}

cmd_help() {
  cat <<EOF
DataFix 部署脚本

用法: bash deploy.sh <命令> [参数]

  fetch      按 SOURCES.lock 拉取并校验三个上游项目源码
  build      拉取（如缺失）+ 构建静态站点 + 静态校验
  verify     仅做静态校验（源码摘要、文件、CSP、外链、许可证）
  up         构建镜像并启动容器，等待健康检查通过
  smoke      对运行中的容器做 HTTP 验收（可传 base URL）
  status     查看容器状态与资源占用
  logs       跟踪容器日志
  down       停止并移除本项目的容器
  config     输出 docker compose 实际配置
  preview    无 Docker 预览（Python 静态服务器，无安全响应头）
  clean      删除 site/ 与 .build/（保留 vendor/）

环境变量（也可写入 .env）:
  DATAFIX_BIND   监听地址，默认 127.0.0.1
  DATAFIX_PORT   监听端口，默认 18474

默认端口 18474，避开本机已有项目（如 PrintCost 的 18473）。
EOF
}

cmd_fetch() {
  bash "$ROOT/scripts/fetch-sources.sh"
}

cmd_build() {
  bash "$ROOT/scripts/fetch-sources.sh"
  bash "$ROOT/scripts/build-site.sh"
  bash "$ROOT/scripts/verify.sh"
}

cmd_verify() {
  bash "$ROOT/scripts/verify.sh"
}

cmd_up() {
  require_docker
  if [[ ! -f "$SITE/index.html" || ! -f "$SITE/BUILD-INFO.txt" ]]; then
    log "未找到 site/ 构建产物，先执行 fetch + build"
    cmd_build
  fi

  log "构建镜像并启动容器（绑定 ${HOST_BIND}:${HOST_PORT} -> 8080）"
  if ! docker compose up -d --build --wait; then
    docker compose ps >&2 || true
    docker compose logs --tail=80 >&2 || true
    die "容器启动失败"
  fi

  # --wait 已等待健康检查；再确认一次，避免旧版 compose 行为差异。
  local i state
  for i in $(seq 1 30); do
    state="$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "$CONTAINER" 2>/dev/null || echo missing)"
    [[ "$state" == "healthy" ]] && break
    sleep 1
  done
  [[ "$state" == "healthy" ]] || die "健康检查未通过（状态：$state），查看：bash deploy.sh logs"

  print_access
  log "执行 HTTP 验收"
  DATAFIX_PORT="$HOST_PORT" DATAFIX_BIND="$HOST_BIND" bash "$ROOT/scripts/smoke.sh" "$(base_url)"
}

cmd_down() {
  require_docker
  docker compose down --remove-orphans
  log "已停止"
}

cmd_status() {
  require_docker
  docker compose ps
  echo
  docker stats --no-stream "$CONTAINER" 2>/dev/null || true
  echo
  docker inspect -f 'health={{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}} restarts={{.RestartCount}}' "$CONTAINER" 2>/dev/null || true
}

cmd_logs() {
  require_docker
  docker compose logs -f --tail=100
}

cmd_config() {
  require_docker
  docker compose config
}

cmd_smoke() {
  bash "$ROOT/scripts/smoke.sh" "${1:-$(base_url)}"
}

cmd_preview() {
  command -v python3 >/dev/null 2>&1 || die "未找到 python3"
  [[ -f "$SITE/index.html" ]] || die "未找到 site/，请先执行 bash deploy.sh build"
  log "预览模式仅用于本机检查，不提供 CSP/缓存/方法限制等 Nginx 头"
  log "绑定 ${HOST_BIND}:${HOST_PORT}；Ctrl+C 停止"
  exec python3 -m http.server "$HOST_PORT" --bind "$HOST_BIND" --directory "$SITE"
}

cmd_clean() {
  rm -rf "$SITE" "$ROOT/.build"
  log "已删除 site/ 与 .build/"
}

case "${1:-help}" in
  fetch) cmd_fetch ;;
  build) cmd_build ;;
  verify) cmd_verify ;;
  up) cmd_up ;;
  smoke) shift; cmd_smoke "${1:-}" ;;
  status) cmd_status ;;
  logs) cmd_logs ;;
  down) cmd_down ;;
  config) cmd_config ;;
  preview) cmd_preview ;;
  clean) cmd_clean ;;
  help|-h|--help) cmd_help ;;
  *) cmd_help; die "未知命令：$1" ;;
esac
