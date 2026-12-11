#!/usr/bin/env bash
# 按 SOURCES.lock 的提交号拉取三个上游项目的只读快照到 vendor/。
# 不做任何源码修改，仅保留工作树；校验通过后删除 .git 并写入 .source-sha。
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

SOURCES="$ROOT/SOURCES.lock"
VENDOR="$ROOT/vendor"

log() { printf '[fetch] %s\n' "$*"; }
die() { printf '[fetch] ERROR: %s\n' "$*" >&2; exit 1; }

command -v git >/dev/null 2>&1 || die "未找到 git"
[[ -f "$SOURCES" ]] || die "缺少 SOURCES.lock"

mkdir -p "$VENDOR"

while IFS=$'\t' read -r name url sha license; do
  [[ -z "${name:-}" || "${name:0:1}" == "#" ]] && continue
  [[ -n "${url:-}" && -n "${sha:-}" && -n "${license:-}" ]] || die "SOURCES.lock 格式错误：$name"

  dir="$VENDOR/$name"
  if [[ -f "$dir/.source-sha" && "$(cat "$dir/.source-sha")" == "$sha" ]]; then
    log "$name 已固定于 ${sha:0:12}"
    continue
  fi

  log "拉取 $name @ ${sha:0:12} ($license)"
  rm -rf "$dir"
  mkdir -p "$dir"
  git -C "$dir" init -q
  git -C "$dir" remote add origin "$url"
  if ! git -C "$dir" fetch -q --depth 1 origin "$sha"; then
    die "$name 拉取失败：$url @ $sha（检查网络或提交是否存在）"
  fi
  git -C "$dir" -c advice.detachedHead=false checkout -q FETCH_HEAD

  actual="$(git -C "$dir" rev-parse HEAD)"
  [[ "$actual" == "$sha" ]] || die "$name 提交不符：期望 $sha，实际 $actual"
  [[ -f "$dir/LICENSE" ]] || die "$name 缺少 LICENSE 文件"

  rm -rf "$dir/.git"
  printf '%s\n' "$sha" > "$dir/.source-sha"
  log "$name 校验通过"
done < "$SOURCES"

# 许可证必须在场，缺失时拒绝继续。
for f in licenses/upstream/MyData-MIT.txt \
         licenses/upstream/Anonymizer-Apache-2.0.txt \
         licenses/upstream/SheetCompare-MIT.txt; do
  [[ -s "$f" ]] || die "缺少许可证文件：$f"
done

log "全部源码已固定：$(printf '%s ' $(find "$VENDOR" -maxdepth 2 -name .source-sha -printf '%h\n' | xargs -r -n1 basename))"
