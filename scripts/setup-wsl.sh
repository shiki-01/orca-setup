#!/usr/bin/env bash
# WSL (Arch Linux) 側のセットアップ
# 内容: エージェント CLI の導入、SSH ホスト方式の準備（sshd を Port 2222 で起動）
# 実行場所: WSL の Arch 内。通常ユーザーで実行し、必要な箇所だけ sudo を使う。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# WSL 環境の確認
if ! grep -qi microsoft /proc/version 2>/dev/null; then
  echo "警告: WSL 環境ではない可能性があります。このスクリプトは WSL (Arch) 用です。" >&2
fi

# 1. エージェント CLI の導入
bash "$SCRIPT_DIR/install-agents.sh"

# 1b. マシン単位の配置（常駐方針、subagent、orca-director、opencode の定義）
bash "$SCRIPT_DIR/deploy-machine.sh"

# 2. /etc/wsl.conf の systemd 有効化（SSH ホスト方式の前提）
if grep -q '^systemd=true' /etc/wsl.conf 2>/dev/null; then
  echo "[wsl.conf] systemd=true 設定済み"
else
  echo "[wsl.conf] systemd=true を追加します"
  printf '[boot]\nsystemd=true\n' | sudo tee -a /etc/wsl.conf >/dev/null
  echo "[wsl.conf] 反映には Windows 側で 'wsl --shutdown' が必要です。再起動後にこのスクリプトを再実行してください。"
fi

# 3. openssh の導入と sshd の設定（Port 2222、鍵認証のみ）
if ! command -v sshd >/dev/null 2>&1; then
  echo "[sshd] openssh を導入します"
  sudo pacman -S --needed --noconfirm openssh
fi
sudo ssh-keygen -A >/dev/null 2>&1 || true

sudo mkdir -p /etc/ssh/sshd_config.d
printf 'Port 2222\nPasswordAuthentication no\nPubkeyAuthentication yes\n' \
  | sudo tee /etc/ssh/sshd_config.d/orca.conf >/dev/null
echo "[sshd] Port 2222 / 鍵認証のみ に設定しました"

# 4. Windows 側の公開鍵を authorized_keys へ登録
mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
PUBKEY=""
for candidate in /mnt/c/Users/*/.ssh/id_ed25519.pub; do
  if [ -f "$candidate" ]; then PUBKEY="$candidate"; break; fi
done
if [ -n "$PUBKEY" ]; then
  touch "$HOME/.ssh/authorized_keys"
  if grep -q -F -f "$PUBKEY" "$HOME/.ssh/authorized_keys" 2>/dev/null; then
    echo "[sshd] 公開鍵は登録済みです ($PUBKEY)"
  else
    cat "$PUBKEY" >> "$HOME/.ssh/authorized_keys"
    echo "[sshd] 公開鍵を登録しました ($PUBKEY)"
  fi
  chmod 600 "$HOME/.ssh/authorized_keys"
else
  echo "[sshd] Windows 側の公開鍵 (id_ed25519.pub) が見つかりません。先に setup-windows.ps1 を実行してください。" >&2
fi

# 4b. ローカル LLM（Ollama）は別スクリプト。導入済みなら案内だけ出す
if command -v ollama >/dev/null 2>&1; then
  echo "[ollama] ローカル指示役を使う場合は scripts/setup-ollama.sh を実行してください"
fi

# 5. sshd の起動（systemd が有効な場合のみ）
if [ "$(ps -p 1 -o comm=)" = "systemd" ]; then
  sudo systemctl enable --now sshd
  echo "[sshd] 起動しました。Orca へ SSH ホスト (localhost:2222) として登録してください。"
else
  echo "[sshd] systemd が有効でないため起動していません。'wsl --shutdown' で再起動してから再実行してください。"
fi
