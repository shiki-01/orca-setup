#!/usr/bin/env bash
# 常駐方針 (policy/director.md) を各 CLI のグローバルコンテキストファイルへ配置する
# 配置先: ~/.claude/CLAUDE.md (Claude Code) と ~/.gemini/GEMINI.md (agy)
# 既存の内容は保持し、orca-policy のマーカーブロックだけを差し替える（冪等）。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
POLICY="$SCRIPT_DIR/../policy/director.md"

deploy() {
  local target="$1"
  mkdir -p "$(dirname "$target")"
  touch "$target"
  awk '
    /<!-- orca-policy:start -->/ { skip = 1; next }
    /<!-- orca-policy:end -->/   { skip = 0; next }
    skip == 0 { print }
  ' "$target" > "$target.tmp"
  mv "$target.tmp" "$target"
  {
    echo '<!-- orca-policy:start -->'
    cat "$POLICY"
    echo '<!-- orca-policy:end -->'
  } >> "$target"
  echo "[policy] 配置しました: $target"
}

deploy "$HOME/.claude/CLAUDE.md"
deploy "$HOME/.gemini/GEMINI.md"
