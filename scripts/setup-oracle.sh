#!/usr/bin/env bash
# Oracle Cloud (instance-orca, Ubuntu 24.04) 側のセットアップ
# 内容: 基本パッケージ、Tailscale、エージェント CLI の導入
# ログインと Orca Server の設定は対話操作のため手動で行う（末尾の案内参照）。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# 1. 基本パッケージ
sudo apt-get update
sudo apt-get install -y curl git

# 2. Tailscale
if command -v tailscale >/dev/null 2>&1; then
  echo "[tailscale] 導入済み"
else
  echo "[tailscale] 導入します"
  curl -fsSL https://tailscale.com/install.sh | sh
fi
echo "[tailscale] 未接続の場合は 'sudo tailscale up' を実行し、ブラウザで認証してください。"
tailscale status 2>/dev/null | head -n 3 || true

# 3. エージェント CLI の導入
bash "$SCRIPT_DIR/install-agents.sh"

# 3b. マシン単位の配置（常駐方針、subagent、orca-director、opencode の定義）
bash "$SCRIPT_DIR/deploy-machine.sh"

cat <<'EOF'

残りの手順は手動で行ってください（docs/setup-oracle.md 参照）。
  1. agy と claude のログインを完了させる
  2. Orca Cloud (Relay) へサインインする
  3. Orca Server を起動し、クライアントから Tailscale 経由で接続できることを確認する
  4. Agent Permissions を Manual に設定する
  5. Quick Commands の agent-prompt presets を登録する（正本は claude-agents）
EOF
