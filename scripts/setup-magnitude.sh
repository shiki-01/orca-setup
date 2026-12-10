#!/usr/bin/env bash
# ローカル LLM（Magnitude）のセットアップ確認（マシン単位、1回）
# 対象: RTX 3060 Ti（VRAM 8GB）+ RAM 16GB 級。モデルは1つ（Qwen3.6-35B-A3B、
# UD-Q4_K_XL）を指示役と judge で共用する。推論はオフ固定（opencode.json の
# extraBody）。詳細は docs/local-director.md を参照。
set -uo pipefail

MODEL_ID="hf:unsloth/Qwen3.6-35B-A3B-MTP-GGUF/Qwen3.6-35B-A3B-UD-Q4_K_XL.gguf"
BASE_URL="${ORCA_MAGNITUDE_URL:-http://127.0.0.1:10100}"

if ! command -v magnitude >/dev/null 2>&1; then
  echo "[magnitude] 未導入です。次のコマンドで CLI-only 版を導入してから再実行してください" >&2
  echo "  curl -fsSL https://magnitude.dev/install.sh | sh" >&2
  echo "[magnitude] npm の @magnitudedev/cli は旧コーディングエージェント用の廃止済みパッケージのため使わないでください" >&2
  exit 1
fi
echo "[magnitude] CLI あり: $(command -v magnitude)"

# WSL の場合は割り当てメモリを確認する（生成中の RAM 使用は used 10Gi / 12Gi）
if grep -qi microsoft /proc/version 2>/dev/null; then
  total_kb=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)
  if [ -n "$total_kb" ] && [ "$total_kb" -lt $((13 * 1024 * 1024)) ]; then
    echo "[magnitude] WSL の割り当てメモリが 13GB 未満です。.wslconfig に memory=13GB を設定し、WSL を再起動してください"
  else
    echo "[magnitude] WSL の割り当てメモリは 13GB 以上です"
  fi
fi

if ! curl -fsS --max-time 3 "$BASE_URL/inference/v1/models" >/dev/null 2>&1; then
  echo "[magnitude] サーバーが応答しません。次の手順で起動とモデル選択を行ってください"
  echo "  1. magnitude serve を起動する（ポート 10100）"
  echo "  2. ブラウザアプリ（magnitude app open、または http://127.0.0.1:10100）で Qwen3.6-35B-A3B（量子化 UD-Q4_K_XL）を選択し、ダウンロードと自動チューニングを完了させる"
  echo "  3. このスクリプトを再実行する"
  exit 1
fi

if curl -fsS --max-time 3 "$BASE_URL/inference/v1/models" 2>/dev/null | grep -q 'Qwen3.6-35B-A3B-UD-Q4_K_XL'; then
  echo "[magnitude] モデル応答あり: $MODEL_ID"
else
  echo "[magnitude] サーバーは応答していますが、対象モデルが見えません。ブラウザアプリで Qwen3.6-35B-A3B（UD-Q4_K_XL）の選択を確認してください" >&2
  exit 1
fi

echo "[magnitude] 確認完了。モデルを読み込んだままの常駐は重いため、使う時に magnitude serve を起動し、終わったら止める運用としてください"
