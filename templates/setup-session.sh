#!/usr/bin/env bash
# セッション用セットアップ（worktree 作成時に Orca が自動実行する）
# Orca のリポジトリ設定には、次の1行を登録する（リポジトリごとに必要なのはこれだけ）。
#   mkdir -p .orca && curl -fsSL https://raw.githubusercontent.com/shiki-01/orca-setup/main/templates/setup-session.sh -o .orca/setup.sh && bash .orca/setup.sh
#
# CLI・方針・subagent・コマンドはマシン単位（deploy-machine.sh）で配置し、ここでは
#   1. マシン単位の配置が古い（24時間以上前）か未実施なら、deploy-machine.sh を実行する
#   2. .orca/ を git 管理外にする（.gitignore ではなく info/exclude。コミット差分を出さない）
#   3. 他の worktree で進行中の状態ファイル（.orca/handoff.md）を取り込む
#   4. 入口ファイルの正本（AGENTS.md、無ければ CLAUDE.md）を参照するだけの CLAUDE.md / GEMINI.md を、無ければ用意する
# だけを行う。プロジェクト固有の方針は AGENTS.md に書いて、リポジトリへコミットする。
set -euo pipefail

cd "$(dirname "$0")/.."
export PATH="$HOME/.local/bin:$PATH"
REF="${ORCA_REF:-main}"
STAMP="${XDG_STATE_HOME:-$HOME/.local/state}/orca/deployed"

# 1. マシン単位の配置（1日1回まで）
if [ -z "$(find "$STAMP" -mmin -1440 2>/dev/null)" ] || ! grep -q 'orca-policy:start' "$HOME/.claude/CLAUDE.md" 2>/dev/null; then
  if curl -fsSL --retry 3 --connect-timeout 15 --max-time 60 \
      "https://raw.githubusercontent.com/shiki-01/orca-setup/$REF/scripts/deploy-machine.sh" -o "$(dirname "$0")/deploy-machine.sh"; then
    ORCA_QUIET=1 ORCA_REF="$REF" bash "$(dirname "$0")/deploy-machine.sh" && { mkdir -p "$(dirname "$STAMP")"; touch "$STAMP"; }
    rm -f "$(dirname "$0")/deploy-machine.sh"
  else
    echo "[setup] deploy-machine.sh を取得できませんでした。既存の配置で続けます" >&2
  fi
fi

# 2. git 管理外の指定
EXCLUDE="$(git rev-parse --path-format=absolute --git-path info/exclude)"
mkdir -p "$(dirname "$EXCLUDE")"
touch "$EXCLUDE"
add_exclude() { grep -qx "$1" "$EXCLUDE" || echo "$1" >> "$EXCLUDE"; }
add_exclude '/.orca/'

# 2b. 状態ファイルの取り込み（他の worktree で進んでいる計画があれば、この worktree にも用意する）
command -v orca-sync >/dev/null 2>&1 && orca-sync --quiet || true

# 3. 入口ファイル（正本を1つ決め、他の CLI 用は参照だけを生成する）
#    正本は AGENTS.md。無ければ既存の CLAUDE.md を正本とし、agy 用の GEMINI.md だけを生成する
if [ -f AGENTS.md ]; then MAIN=AGENTS.md; elif [ -f CLAUDE.md ]; then MAIN=CLAUDE.md; else MAIN=""; fi
if [ -n "$MAIN" ]; then
  for f in CLAUDE.md GEMINI.md; do
    [ "$f" = "$MAIN" ] && continue
    if [ ! -e "$f" ]; then
      printf '@%s\n' "$MAIN" > "$f"
      add_exclude "/$f"
    fi
  done
fi

for c in claude agy orca-sync; do
  command -v "$c" >/dev/null 2>&1 || echo "[setup] $c が見つかりません（deploy-machine.sh の実行結果を確認してください）" >&2
done
echo "[setup] 完了しました"
