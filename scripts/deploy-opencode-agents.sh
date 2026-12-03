#!/usr/bin/env bash
# opencode のエージェント定義と設定の配置（マシン単位、環境ごとに1回）
#
# 配置内容:
#   templates/agents/director-local.md → ~/.config/opencode/agents/director-local.md
#   templates/agents/judge.md          → ~/.config/opencode/agents/judge.md
#   templates/opencode.json            → ~/.config/opencode/opencode.json
#
# いずれも「無ければ用意する」が原則で、既存のファイルは上書きしない。
# opencode.json が既にある場合は、default_agent と agent（組み込みエージェントの
# 無効化）の追加が手動マージとして残る。手順は docs/local-director.md を参照。

set -euo pipefail

BASE_URL="https://raw.githubusercontent.com/shiki-01/orca-setup/main"
CONFIG_DIR="$HOME/.config/opencode"

fetch_if_absent() {
  local src="$1"
  local dest="$2"
  if [ -f "$dest" ]; then
    echo "[deploy-opencode] 既にあるため触りません: $dest"
    return 0
  fi
  mkdir -p "$(dirname "$dest")"
  curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 120 "$src" -o "$dest"
  echo "[deploy-opencode] 配置しました: $dest"
}

fetch_if_absent "$BASE_URL/templates/agents/director-local.md" "$CONFIG_DIR/agents/director-local.md"
fetch_if_absent "$BASE_URL/templates/agents/judge.md" "$CONFIG_DIR/agents/judge.md"
fetch_if_absent "$BASE_URL/templates/opencode.json" "$CONFIG_DIR/opencode.json"

echo "[deploy-opencode] opencode のエージェント定義の配置が完了しました"
