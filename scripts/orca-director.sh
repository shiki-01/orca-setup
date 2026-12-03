#!/usr/bin/env bash
# orca-director — 指示役をプロバイダ（claude / agy / local）を問わず起動・交代させる入口
#
# 使い方:
#   orca-director [--provider claude|agy|local] [--task "<依頼>"] [--force]
#       リポジトリ内で実行する。状態ファイル .orca/handoff.md を用意し、
#       使えるプロバイダから指示役を選んで起動する（--task があれば新規開始、無ければ再開）
#   orca-director exhausted <provider> [期間]   枠切れを記録する（期間: 30m / 5h / 7d、既定 5h）
#   orca-director restore <provider>            枠切れの記録を消す
#   orca-director status                        状態ファイルのヘッダと利用可否を表示する
#
# 環境変数:
#   ORCA_PROVIDER_ORDER  既定の選択順（既定: "claude agy local"）
#   ORCA_CLAUDE_MODEL    Claude の指示役モデル（既定: sonnet）
#   ORCA_AGY_CMD         agy の起動コマンド（既定: agy）
#   ORCA_AGY_PROMPT_ARG  1 にすると、初回入力を agy の引数として渡す（既定は画面に表示して手入力）
#   ORCA_OLLAMA_URL      ローカルの疎通確認先（既定: http://localhost:11434）
set -uo pipefail

ORDER="${ORCA_PROVIDER_ORDER:-claude agy local}"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/orca"
EXHAUSTED_FILE="$STATE_DIR/exhausted"
SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"

die() { echo "orca-director: $*" >&2; exit 1; }

to_seconds() {
  local v="$1"
  case "$v" in
    *m) echo $(( ${v%m} * 60 )) ;;
    *h) echo $(( ${v%h} * 3600 )) ;;
    *d) echo $(( ${v%d} * 86400 )) ;;
    *[0-9]) echo "$v" ;;
    *) die "期間の形式が不正です: $v（例: 30m / 5h / 7d）" ;;
  esac
}

is_exhausted() {
  local p="$1" now until
  [ -f "$EXHAUSTED_FILE" ] || return 1
  now="$(date +%s)"
  until="$(awk -v p="$p" '$1 == p { print $2 }' "$EXHAUSTED_FILE" | tail -n 1)"
  [ -n "$until" ] && [ "$until" -gt "$now" ]
}

set_exhausted() {
  local p="$1" until="${2:-}"
  mkdir -p "$STATE_DIR"
  touch "$EXHAUSTED_FILE"
  awk -v p="$p" '$1 != p' "$EXHAUSTED_FILE" > "$EXHAUSTED_FILE.tmp" && mv "$EXHAUSTED_FILE.tmp" "$EXHAUSTED_FILE"
  [ -n "$until" ] && echo "$p $until" >> "$EXHAUSTED_FILE"
  return 0
}

provider_ready() {
  local p="$1"
  is_exhausted "$p" && return 1
  case "$p" in
    claude) command -v claude >/dev/null 2>&1 ;;
    agy) command -v "${ORCA_AGY_CMD:-agy}" >/dev/null 2>&1 ;;
    local)
      command -v opencode >/dev/null 2>&1 \
        && curl -fsS --max-time 3 "${ORCA_OLLAMA_URL:-http://localhost:11434}/api/tags" >/dev/null 2>&1 ;;
    *) return 1 ;;
  esac
}

available_list() {
  local out="" p
  for p in $ORDER; do provider_ready "$p" && out="$out $p"; done
  echo "${out# }"
}

# --- サブコマンド（リポジトリ外でも使える） ---
case "${1:-}" in
  exhausted)
    [ -n "${2:-}" ] || die "使い方: orca-director exhausted <provider> [期間]"
    secs="$(to_seconds "${3:-5h}")"
    set_exhausted "$2" "$(( $(date +%s) + secs ))"
    echo "$2 を枠切れとして記録しました（$(date -d "@$(( $(date +%s) + secs ))" '+%m/%d %H:%M' 2>/dev/null) まで）"
    exit 0 ;;
  restore)
    [ -n "${2:-}" ] || die "使い方: orca-director restore <provider>"
    set_exhausted "$2"
    echo "$2 の枠切れ記録を消しました"
    exit 0 ;;
esac

# --- ここからリポジトリ内での処理 ---
ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || die "git リポジトリ内で実行してください"
cd "$ROOT" || die "リポジトリルートへ移動できません"
HANDOFF="$ROOT/.orca/handoff.md"
LOCK="$ROOT/.orca/director.lock"
BRANCH="$(git rev-parse --abbrev-ref HEAD 2>/dev/null | tr '/' '_')"
BACKUP="$(git rev-parse --path-format=absolute --git-common-dir)/orca/handoff-${BRANCH:-detached}.md"

ensure_handoff() {
  mkdir -p "$ROOT/.orca"
  # .orca/ は git 管理外にする（.gitignore ではなく info/exclude。全 worktree で共有され、コミット差分が出ない）
  local exclude
  exclude="$(git rev-parse --path-format=absolute --git-path info/exclude)"
  mkdir -p "$(dirname "$exclude")"
  touch "$exclude"
  grep -qx '/.orca/' "$exclude" || echo '/.orca/' >> "$exclude"

  if [ ! -f "$HANDOFF" ] && [ -f "$BACKUP" ]; then
    cp "$BACKUP" "$HANDOFF"
    echo "[orca] 退避していた状態ファイルを復元しました"
  fi
  if [ ! -f "$HANDOFF" ]; then
    if [ -f "$SCRIPT_DIR/../templates/handoff.md" ]; then
      cp "$SCRIPT_DIR/../templates/handoff.md" "$HANDOFF"
    elif [ -f "${XDG_DATA_HOME:-$HOME/.local/share}/orca/handoff.md" ]; then
      cp "${XDG_DATA_HOME:-$HOME/.local/share}/orca/handoff.md" "$HANDOFF"
    else
      printf 'status: in_progress\navailable:\ndirector:\n\n# 目的\n\n# 計画\n\n# 未決の判断\n\n# 稼働中の worker\n\n# 履歴\n\n# 次の作業\n' > "$HANDOFF"
    fi
  fi
}

set_header() {
  # $1: キー, $2: 値。先頭3行の中にあれば置換し、無ければ status の次へ挿入する
  local key="$1" val="$2"
  if head -n 3 "$HANDOFF" | grep -q "^$key:"; then
    sed -i "1,3s|^$key:.*|$key: $val|" "$HANDOFF"
  else
    sed -i "1a $key: $val" "$HANDOFF"
  fi
}

header() { head -n 3 "$HANDOFF"; }
status_value() { head -n 1 "$HANDOFF" | sed -n 's/^status:[[:space:]]*//p' | tr -d '[:space:]'; }
has_plan() { grep -qE '^- \[[ x]\] S[0-9]+' "$HANDOFF"; }

backup_handoff() {
  [ -f "$HANDOFF" ] || return 0
  mkdir -p "$(dirname "$BACKUP")"
  cp "$HANDOFF" "$BACKUP"
}

if [ "${1:-}" = "status" ]; then
  [ -f "$HANDOFF" ] && header || echo "状態ファイルはまだありません: $HANDOFF"
  echo "利用可能: $(available_list)"
  [ -f "$LOCK" ] && echo "使用中: $(cat "$LOCK")"
  exit 0
fi

PROVIDER=""
TASK=""
FORCE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --provider) PROVIDER="${2:-}"; shift 2 ;;
    --task) TASK="${2:-}"; shift 2 ;;
    --force) FORCE=1; shift ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) die "不明な引数です: $1" ;;
  esac
done

ensure_handoff

# 二重起動の防止（同じリポジトリで指示役は1つだけ）
if [ -f "$LOCK" ] && [ "$FORCE" -ne 1 ]; then
  read -r lock_pid lock_provider lock_host _ < "$LOCK"
  if [ "$lock_host" = "$(hostname)" ] && kill -0 "$lock_pid" 2>/dev/null; then
    die "別の指示役が動いています（$lock_provider, pid $lock_pid）。止めてから実行するか --force を付けてください"
  fi
fi

AVAILABLE="$(available_list)"
if [ -z "$PROVIDER" ]; then
  for p in $AVAILABLE; do PROVIDER="$p"; break; done
  [ -n "$PROVIDER" ] || die "使えるプロバイダがありません（orca-director status で確認してください）"
else
  provider_ready "$PROVIDER" || die "$PROVIDER は使えません（未導入、枠切れ記録あり、または Ollama 未起動）"
fi

if [ -n "$TASK" ]; then
  [ "$PROVIDER" = "local" ] && die "ローカルは計画を作れないため、--task での新規開始はできません（claude か agy で計画を作ってください）"
  sed -i '1s/^status:.*/status: in_progress/' "$HANDOFF"
  PROMPT="orca 開始: $TASK"
else
  has_plan || die "状態ファイルに計画がありません。--task \"<依頼>\" を付けて開始してください"
  case "$(status_value)" in
    complete) die "状態は complete です。新しい作業は --task で開始してください" ;;
    needs_human)
      [ "$PROVIDER" = "local" ] && die "needs_human のため、ローカルでは再開できません。「未決の判断」を解決するか、claude / agy で再開してください"
      sed -i '1s/^status:.*/status: in_progress/' "$HANDOFF" ;;
  esac
  PROMPT="orca 再開"
fi

TIER="A"; [ "$PROVIDER" = "local" ] && TIER="B"
set_header available "$AVAILABLE"
set_header director "$PROVIDER (段階 $TIER) $(date '+%Y-%m-%d %H:%M')"

echo "$$ $PROVIDER $(hostname) $(date +%s)" > "$LOCK"
cleanup() { rm -f "$LOCK"; backup_handoff; }
trap cleanup EXIT INT TERM

echo "[orca] 指示役: $PROVIDER / 利用可能: $AVAILABLE"
case "$PROVIDER" in
  claude)
    claude --model "${ORCA_CLAUDE_MODEL:-sonnet}" "$PROMPT"
    ;;
  agy)
    if [ "${ORCA_AGY_PROMPT_ARG:-0}" = "1" ]; then
      "${ORCA_AGY_CMD:-agy}" "$PROMPT"
    else
      echo "[orca] agy の起動後、最初に次の1行を入力してください:"
      echo "    $PROMPT"
      "${ORCA_AGY_CMD:-agy}"
    fi
    ;;
  local)
    LOOP="$SCRIPT_DIR/loop-director.sh"
    [ -x "$LOOP" ] || LOOP="$(command -v loop-director 2>/dev/null || true)"
    [ -n "$LOOP" ] || die "loop-director が見つかりません"
    bash "$LOOP" "$HANDOFF"
    ;;
esac
rc=$?

echo "[orca] 終了しました。状態: $(status_value)"
if [ "$(status_value)" = "in_progress" ]; then
  echo "[orca] 枠切れで止まった場合は、次で別のプロバイダへ交代できます:"
  echo "    orca-director exhausted $PROVIDER 5h && orca-director"
fi
exit "$rc"
