#!/usr/bin/env bash
# orca-sync — 状態ファイル（.orca/handoff.md）を、リポジトリの全 worktree 間で同期する
#
# 正本は git の共通ディレクトリ（<common-dir>/orca/handoff.md）に1つだけ置く。
# 全 worktree の .orca/handoff.md と正本のうち、更新時刻が最も新しいものを正本と
# 現在の worktree へ配る。worktree を新しく作っても、別の worktree で指示役を交代しても、
# 最新の状態から始められる。
#
# 使い方:
#   orca-sync [--quiet]                 同期のみ（worktree 作成時・Claude の Stop フックから呼ばれる）
#   orca-sync --claim <provider> [--new] [--force]
#       指示役として着任する。同期したうえで、ヘッダの available: / director: を書き、
#       着任を記録する。別の worktree で別の指示役が直近に更新していれば警告して終了コード 3
#       --new: complete の計画を保管して新しい状態ファイルにする（in_progress の計画があれば終了コード 4）
#
# 環境変数:
#   ORCA_ACTIVE_WINDOW  二重着任とみなす間隔（分、既定 10）
#   ORCA_PROVIDER_ORDER, ORCA_AGY_CMD, ORCA_OLLAMA_URL  available: の判定（orca-director と共通）
set -uo pipefail

# OS判定（macOSはBSD系コマンド、LinuxはGNU系。挙動が違う箇所だけ切り替える）
case "$(uname -s)" in Darwin) IS_MAC=1 ;; *) IS_MAC=0 ;; esac

QUIET=0
CLAIM=""
NEW=0
FORCE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --quiet) QUIET=1; shift ;;
    --claim) CLAIM="${2:-}"; shift 2 ;;
    --new) NEW=1; shift ;;
    --force) FORCE=1; shift ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "orca-sync: 不明な引数です: $1" >&2; exit 1 ;;
  esac
done

say() { [ "$QUIET" -eq 1 ] || echo "[orca-sync] $*"; }

ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || { [ "$QUIET" -eq 1 ] && exit 0; echo "orca-sync: git リポジトリ内で実行してください" >&2; exit 1; }
COMMON="$(git rev-parse --path-format=absolute --git-common-dir)"
CANON_DIR="$COMMON/orca"
CANON="$CANON_DIR/handoff.md"
ACTIVE="$CANON_DIR/active"
LOCAL="$ROOT/.orca/handoff.md"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/orca"
EXHAUSTED_FILE="$STATE_DIR/exhausted"
TEMPLATE="${XDG_DATA_HOME:-$HOME/.local/share}/orca/handoff.md"

# .orca/ は git 管理外（info/exclude は全 worktree で共有される）
EXCLUDE="$(git rev-parse --path-format=absolute --git-path info/exclude)"
mkdir -p "$(dirname "$EXCLUDE")" "$CANON_DIR" "$ROOT/.orca"
touch "$EXCLUDE"
grep -qx '/.orca/' "$EXCLUDE" || echo '/.orca/' >> "$EXCLUDE"

mtime() {
  if [ "$IS_MAC" -eq 1 ]; then stat -f %m "$1" 2>/dev/null || echo 0
  else stat -c %Y "$1" 2>/dev/null || echo 0; fi
}
# 同じ秒内の更新を取り違えないよう、比較はナノ秒で行う
# macOSのdateは%Nが使えないため、statの小数秒付き更新時刻から組み立てる
mtime_ns() {
  if [ "$IS_MAC" -eq 1 ]; then
    stat -f %Fm "$1" 2>/dev/null | awk -F. '{ printf "%s%09d", $1, substr($2 "000000000", 1, 9) }'
  else
    date -r "$1" +%s%N 2>/dev/null || echo 0
  fi
}
# sedの-iはmacOS（BSD sed）では空の拡張子指定が要る
sed_i() {
  if [ "$IS_MAC" -eq 1 ]; then sed -i '' "$@"; else sed -i "$@"; fi
}

# 1. 最新の状態ファイルを探す（正本 + 全 worktree）
newest=""; newest_t=0
consider() {
  local f="$1" t
  [ -f "$f" ] || return 0
  t="$(mtime_ns "$f")"
  if [ "$t" -gt "$newest_t" ]; then newest="$f"; newest_t="$t"; fi
}
consider "$CANON"
while IFS= read -r wt; do
  consider "$wt/.orca/handoff.md"
done < <(git worktree list --porcelain | sed -n 's/^worktree //p')

# 2. 正本と現在の worktree へ配る（更新時刻ごと複製し、比較を崩さない）
if [ -n "$newest" ]; then
  [ "$newest" = "$CANON" ] || cmp -s "$newest" "$CANON" || { cp -p "$newest" "$CANON"; say "正本を更新しました（元: ${newest}）"; }
  [ "$newest" = "$LOCAL" ] || cmp -s "$newest" "$LOCAL" || { cp -p "$newest" "$LOCAL"; say "最新の状態ファイルを取り込みました"; }
fi

[ -n "$CLAIM" ] || exit 0

# --- ここから着任（--claim） ---
case "$CLAIM" in claude|agy|local) ;; *) echo "orca-sync: provider は claude / agy / local のいずれかです" >&2; exit 1 ;; esac

status_value() { head -n 1 "$LOCAL" 2>/dev/null | sed -n 's/^status:[[:space:]]*//p' | tr -d '[:space:]'; }
has_plan() { grep -qE '^- \[[ x]\] S[0-9]+' "$LOCAL" 2>/dev/null; }

new_handoff() {
  if [ -f "$TEMPLATE" ]; then cp "$TEMPLATE" "$LOCAL"
  else printf 'status: in_progress\navailable:\ndirector:\n\n# 目的\n\n# 計画\n\n# 未決の判断\n\n# 稼働中の worker\n\n# 履歴\n\n# 次の作業\n' > "$LOCAL"
  fi
}

# 二重着任の確認（別の worktree・別の指示役が直近に更新していないか）
if [ "$FORCE" -ne 1 ] && [ -f "$ACTIVE" ]; then
  read -r a_provider a_root _ < "$ACTIVE"
  a_file="$a_root/.orca/handoff.md"
  window=$(( ${ORCA_ACTIVE_WINDOW:-10} * 60 ))
  if { [ "$a_provider" != "$CLAIM" ] || [ "$a_root" != "$ROOT" ]; } && [ -f "$a_file" ] \
      && [ $(( $(date +%s) - $(mtime "$a_file") )) -lt "$window" ] && [ "$(status_value)" = "in_progress" ]; then
    echo "orca-sync: 警告: $a_provider が $a_root で直近 ${ORCA_ACTIVE_WINDOW:-10} 分以内に状態を更新しています。前の指示役が止まっていることを人間に確認してください（確認後は --force）" >&2
    exit 3
  fi
fi

if [ "$NEW" -eq 1 ]; then
  if [ -f "$LOCAL" ] && has_plan; then
    if [ "$(status_value)" != "complete" ] && [ "$FORCE" -ne 1 ]; then
      echo "orca-sync: 未完了（$(status_value)）の計画があります。破棄して新しく始めるかを人間に確認してください（確認後は --force）" >&2
      exit 4
    fi
    mkdir -p "$CANON_DIR/archive"
    cp -p "$LOCAL" "$CANON_DIR/archive/handoff-$(date +%Y%m%d-%H%M%S).md"
    say "前の計画を保管しました: $CANON_DIR/archive/"
  fi
  new_handoff
fi
[ -f "$LOCAL" ] || new_handoff

# available: の判定
is_exhausted() {
  local now until
  [ -f "$EXHAUSTED_FILE" ] || return 1
  now="$(date +%s)"
  until="$(awk -v p="$1" '$1 == p { print $2 }' "$EXHAUSTED_FILE" | tail -n 1)"
  [ -n "$until" ] && [ "$until" -gt "$now" ]
}
avail=""
for p in ${ORCA_PROVIDER_ORDER:-claude agy local}; do
  is_exhausted "$p" && continue
  case "$p" in
    claude) command -v claude >/dev/null 2>&1 || continue ;;
    agy) command -v "${ORCA_AGY_CMD:-agy}" >/dev/null 2>&1 || continue ;;
    local) command -v opencode >/dev/null 2>&1 && curl -fsS --max-time 3 "${ORCA_OLLAMA_URL:-http://localhost:11434}/api/tags" >/dev/null 2>&1 || continue ;;
  esac
  avail="$avail $p"
done
avail="${avail# }"
case " $avail " in *" $CLAIM "*) ;; *) avail="$CLAIM${avail:+ $avail}" ;; esac

set_header() {
  if head -n 3 "$LOCAL" | grep -q "^$1:"; then
    sed_i "1,3s|^$1:.*|$1: $2|" "$LOCAL"
  else
    # BSD sedのaコマンドは1行形式を受け付けないため、先頭行の後へ差し込む形で書く
    { head -n 1 "$LOCAL"; echo "$1: $2"; tail -n +2 "$LOCAL"; } > "$LOCAL.tmp" && mv "$LOCAL.tmp" "$LOCAL"
  fi
}
tier="A"; [ "$CLAIM" = "local" ] && tier="B"
[ "$(status_value)" = "needs_human" ] && [ "$tier" = "A" ] && sed_i '1s/^status:.*/status: in_progress/' "$LOCAL"
set_header available "$avail"
set_header director "$CLAIM (段階 $tier) $(date '+%Y-%m-%d %H:%M')"
cp -p "$LOCAL" "$CANON"
echo "$CLAIM $ROOT $(date +%s)" > "$ACTIVE"

head -n 3 "$LOCAL"
say "着任しました（${CLAIM}）。状態ファイル: .orca/handoff.md"
