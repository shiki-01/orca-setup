#!/usr/bin/env bash
# agy (Antigravity CLI) と Claude Code の導入（Linux / WSL 共通、冪等）
# 既に導入済みの場合はバージョン表示のみ行う。ログインは対話操作が必要なため、このスクリプトでは行わない。
set -euo pipefail

export PATH="$HOME/.local/bin:$PATH"

install_agy() {
  if command -v agy >/dev/null 2>&1; then
    echo "[agy] 導入済み: $(agy --version 2>/dev/null | head -n 1)"
  else
    echo "[agy] 導入します"
    curl -fsSL https://antigravity.google/cli/install.sh | bash
    echo "[agy] 導入完了: $(agy --version 2>/dev/null | head -n 1)"
  fi
}

install_claude() {
  if command -v claude >/dev/null 2>&1; then
    echo "[claude] 導入済み: $(claude --version 2>/dev/null | head -n 1)"
  else
    echo "[claude] 導入します"
    curl -fsSL https://claude.ai/install.sh | bash
    echo "[claude] 導入完了: $(claude --version 2>/dev/null | head -n 1)"
  fi
}

install_agy
install_claude

cat <<'EOF'

次のログインは対話操作のため手動で行ってください。
  1. agy を起動し、ブラウザの Google OAuth でサインインする（kishintorii@gmail.com）
     - ブラウザが開かない場合は、表示される認証 URL をホスト側のブラウザで開く
     - 完了後、agy 内で /usage を実行し、Pro のモデルが選べることを確認する
  2. claude を起動し、Claude Pro のアカウントでログインする
EOF
