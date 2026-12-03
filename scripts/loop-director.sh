#!/usr/bin/env bash
# loop-director.sh — director-local のセッションを、引き継ぎメモの状態行が
# complete / needs_human になるまで自動で再開するループ制御。
# ターンが上限到達・エラー・モデル側の終了判断で終わっても、状態行が
# in_progress の間は同じセッションへ続行を送る。
# 起動時に、director-local のエージェント定義と自分自身を GitHub の最新版へ
# 自動で反映してから開始する（取得に失敗した場合は既存のファイルで続ける）。
#
# 使い方:
#   scripts/loop-director.sh <引き継ぎメモのパス> [最大反復回数]
#
# 終了コード:
#   0: complete に到達
#   1: 使い方・前提条件のエラー
#   2: 無進捗が続いたため停止（人間に報告する）
#   3: needs_human（人間の判断待ち）
#   4: 反復上限に到達

set -u

MEMO="${1:-}"
MAX_LOOPS="${2:-20}"
NO_PROGRESS_LIMIT=3

if [ -z "$MEMO" ] || [ ! -f "$MEMO" ]; then
  echo "使い方: $0 <引き継ぎメモのパス> [最大反復回数]" >&2
  exit 1
fi

# 引き継ぎメモは絶対パスで扱う。相対パスの解釈違い（~/.orca 等のリポジトリ外を
# 指してしまう）で外部アクセスになると、ヘッドレス実行では権限が自動拒否される
MEMO_ABS="$(cd "$(dirname "$MEMO")" && pwd)/$(basename "$MEMO")"
MEMO="$MEMO_ABS"
PROMPT="引き継ぎメモは $MEMO_ABS です。このファイルだけを状態管理の正本とし、TODO.md 等の別ファイルを新たに作って状態を管理しないでください。メモを読み、状態行を確認してください。メモで完了済みと記録された作業は再調査・再実施の対象にしません。「次の作業」に列挙された未完了の作業だけを進め、ターンを終える際は状態行と残ステップを $MEMO_ABS へ必ず更新してください。全ステップが完了したら状態行を complete に、自分で決めないことに当たったら needs_human にしてください。作業場所はカレントディレクトリ（リポジトリルート）のみとし、リポジトリ外（~/.orca 等）へはアクセスしないでください。worktree は新規作成しないでください。"

if ! command -v opencode >/dev/null 2>&1; then
  echo "opencode が見つかりません" >&2
  exit 1
fi

RAW_BASE="https://raw.githubusercontent.com/shiki-01/orca-setup/main"
AGENT_FILE="$HOME/.config/opencode/agents/director-local.md"

self_update() {
  # 自分自身の最新版があれば差し替えて1回だけ再実行する
  if [ "${LOOP_DIRECTOR_UPDATED:-0}" = "1" ]; then
    return 0
  fi
  if ! command -v curl >/dev/null 2>&1; then
    return 0
  fi
  local tmp
  tmp="$(mktemp)"
  if curl -fsSL "$RAW_BASE/scripts/loop-director.sh" -o "$tmp"; then
    if ! cmp -s "$tmp" "$0"; then
      cp "$tmp" "$0"
      chmod +x "$0" 2>/dev/null || true
      rm -f "$tmp"
      echo "loop-director.sh を最新版に更新しました。再実行します"
      LOOP_DIRECTOR_UPDATED=1 exec "$0" "$@"
    fi
  fi
  rm -f "$tmp"
}

update_agent_definition() {
  # 最新の director-local 定義を取得して反映する
  if ! command -v curl >/dev/null 2>&1; then
    echo "curl が無いため、director-local の定義を更新できません。既存の定義で続けます" >&2
    return 0
  fi
  local tmp
  tmp="$(mktemp)"
  if curl -fsSL "$RAW_BASE/templates/agents/director-local.md" -o "$tmp"; then
    mkdir -p "$(dirname "$AGENT_FILE")"
    if ! cmp -s "$tmp" "$AGENT_FILE" 2>/dev/null; then
      cp "$tmp" "$AGENT_FILE"
      echo "director-local の定義を最新版に更新しました"
    fi
  else
    echo "director-local の定義を取得できませんでした。既存の定義で続けます" >&2
  fi
  rm -f "$tmp"
}

self_update "$@"
update_agent_definition

read_status() {
  # 状態行は引き継ぎメモの先頭行。形式: status: in_progress
  head -n 1 "$MEMO" | sed -n 's/^status:[[:space:]]*//p' | tr -d '[:space:]'
}

progress_fingerprint() {
  # メモの内容と作業ツリーの状態から、進捗判定用の指紋を作る
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    { cat "$MEMO"; git status --porcelain; git diff; } | sha256sum | cut -d' ' -f1
  else
    sha256sum "$MEMO" | cut -d' ' -f1
  fi
}

status="$(read_status)"
case "$status" in
  complete)
    echo "状態行は既に complete です"
    exit 0
    ;;
  needs_human)
    echo "状態行は needs_human です。人間の判断が必要です" >&2
    exit 3
    ;;
esac

prev_fp="$(progress_fingerprint)"
no_progress=0
i=1
while [ "$i" -le "$MAX_LOOPS" ]; do
  echo "--- ループ $i / $MAX_LOOPS ---"
  if [ "$i" -eq 1 ]; then
    opencode run "$PROMPT"
  else
    opencode run -c "$PROMPT"
  fi

  status="$(read_status)"
  case "$status" in
    complete)
      echo "完了しました（ループ $i 回目）"
      exit 0
      ;;
    needs_human)
      echo "needs_human で停止しました。引き継ぎメモの理由を確認してください" >&2
      exit 3
      ;;
  esac

  fp="$(progress_fingerprint)"
  if [ "$fp" = "$prev_fp" ]; then
    no_progress=$((no_progress + 1))
    echo "進捗なし（連続 $no_progress 回）"
    if [ "$no_progress" -ge "$NO_PROGRESS_LIMIT" ]; then
      echo "無進捗が続いたため停止します。引き継ぎメモと差分の状態を確認してください" >&2
      exit 2
    fi
  else
    no_progress=0
    prev_fp="$fp"
  fi

  i=$((i + 1))
done

echo "反復上限（$MAX_LOOPS 回）に到達したため停止します。状態行: ${status:-未設定}" >&2
exit 4
