#!/usr/bin/env bash
# ローカル LLM（Ollama）のセットアップ（マシン単位、1回）
# 対象: RTX 3060 Ti（VRAM 8GB）級。モデルは1つ（local-9b）を指示役と judge で共用する。
#   14B 級は重みだけで 8GB を超え、指示役との入れ替えのたびに読み込み直しが発生するため使わない。
#
# 環境変数:
#   ORCA_LOCAL_BASE  元モデル（既定: qwen3.5:9b）
#   ORCA_LOCAL_CTX   文脈長（既定: 24576）。ollama ps の PROCESSOR が 100% GPU になる値まで下げる
set -euo pipefail

BASE="${ORCA_LOCAL_BASE:-qwen3.5:9b}"
CTX="${ORCA_LOCAL_CTX:-24576}"
MF_DIR="$HOME/.config/ollama/modelfiles"

command -v ollama >/dev/null 2>&1 || {
  echo "[ollama] 未導入です。Arch では 'sudo pacman -S ollama-cuda' で導入してから再実行してください" >&2
  exit 1
}

# 1. サーバーの環境変数（systemd 管理の場合のみ自動設定）
#    FLASH_ATTENTION + KV_CACHE_TYPE=q8_0 で文脈のメモリをおよそ半分にする
#    MAX_LOADED_MODELS=1 で VRAM の取り合いを防ぎ、KEEP_ALIVE で読み込み直しを減らす
ENV_LINES='Environment="OLLAMA_FLASH_ATTENTION=1"
Environment="OLLAMA_KV_CACHE_TYPE=q8_0"
Environment="OLLAMA_MAX_LOADED_MODELS=1"
Environment="OLLAMA_NUM_PARALLEL=1"
Environment="OLLAMA_KEEP_ALIVE=30m"'
if [ "$(ps -p 1 -o comm= 2>/dev/null)" = "systemd" ] && systemctl list-unit-files ollama.service >/dev/null 2>&1; then
  sudo mkdir -p /etc/systemd/system/ollama.service.d
  printf '[Service]\n%s\n' "$ENV_LINES" | sudo tee /etc/systemd/system/ollama.service.d/orca.conf >/dev/null
  sudo systemctl daemon-reload
  sudo systemctl enable --now ollama
  sudo systemctl restart ollama
  echo "[ollama] サーバーの環境変数を設定し、再起動しました"
  sleep 2
else
  echo "[ollama] systemd 管理ではないため、サーバー起動時に次の環境変数を設定してください:"
  echo "$ENV_LINES" | sed -E 's/^Environment="(.*)"$/  export \1/'
fi

# 2. モデルの作成（文脈長をモデルに固定する）
mkdir -p "$MF_DIR"
printf 'FROM %s\nPARAMETER num_ctx %s\n' "$BASE" "$CTX" > "$MF_DIR/local-9b"
ollama pull "$BASE"
ollama create local-9b -f "$MF_DIR/local-9b"
echo "[ollama] local-9b を作成しました（元: $BASE、num_ctx: $CTX）"

# opencode 側の文脈長も合わせる（ずれると圧縮の判断が狂う）
OC="$HOME/.config/opencode/opencode.json"
if [ -f "$OC" ] && command -v jq >/dev/null 2>&1; then
  jq --argjson c "$CTX" '.provider.ollama.models["local-9b"].limit.context = $c' "$OC" > "$OC.tmp" && mv "$OC.tmp" "$OC"
  echo "[ollama] opencode.json の文脈長を $CTX に合わせました"
fi

# 旧構成のモデルが残っていれば案内する
if ollama list 2>/dev/null | grep -qE '^(director-9b|judge-14b)'; then
  echo "[ollama] 旧構成のモデルが残っています。不要なら削除してください: ollama rm director-9b judge-14b"
fi

# 3. WSL のメモリ上限の確認（既定はホスト RAM の半分）
if grep -qi microsoft /proc/version 2>/dev/null; then
  mem_gb=$(( $(awk '/MemTotal/ { print $2 }' /proc/meminfo) / 1024 / 1024 ))
  echo "[wsl] WSL に割り当てられたメモリ: 約 ${mem_gb}GB"
  if [ "$mem_gb" -lt 11 ]; then
    echo "[wsl] 少ない可能性があります。Windows 側の %USERPROFILE%\\.wslconfig の [wsl2] に memory=12GB を設定し、wsl --shutdown で再起動してください"
  fi
fi

# 4. 確認
echo "[ollama] 読み込み確認中..."
ollama run local-9b "OK とだけ返答してください" >/dev/null 2>&1 || true
ollama ps
echo "[ollama] PROCESSOR が '100% GPU' でない場合は、ORCA_LOCAL_CTX を下げて再実行してください（例: ORCA_LOCAL_CTX=16384）"
