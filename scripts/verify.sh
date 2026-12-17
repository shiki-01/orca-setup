#!/usr/bin/env bash
# セットアップ後の確認（macOS / Linux / WSL 共通）
# 自動で確認できる項目を表示し、手動確認が必要な項目を案内する。
set -uo pipefail

export PATH="$HOME/.local/bin:$PATH"
FAIL=0

check_cmd() {
  local name="$1"
  if command -v "$name" >/dev/null 2>&1; then
    echo "OK   $name: $("$name" --version 2>/dev/null | head -n 1)"
  else
    echo "NG   $name: 未導入"
    FAIL=1
  fi
}

check_cmd agy
check_cmd claude
for c in orca-director orca-sync orca-sync-hook; do
  if command -v "$c" >/dev/null 2>&1; then echo "OK   $c: $(command -v "$c")"; else echo "NG   $c: 未配置（scripts/deploy-machine.sh を実行してください）"; FAIL=1; fi
done

# 常駐方針の配置確認
for target in "$HOME/.claude/CLAUDE.md" "$HOME/.gemini/GEMINI.md"; do
  if grep -q '<!-- orca-policy:start -->' "$target" 2>/dev/null; then
    echo "OK   policy: 配置済み ($target)"
  else
    echo "NG   policy: 未配置 ($target)。scripts/deploy-machine.sh を実行してください"
    FAIL=1
  fi
done

# ローカル指示役（任意）
if command -v magnitude >/dev/null 2>&1; then
  if curl -fsS --max-time 3 "http://127.0.0.1:10100/inference/v1/models" 2>/dev/null | grep -q 'Qwen3.6-35B-A3B-UD-Q4_K_XL'; then
    echo "OK   magnitude: Qwen3.6-35B-A3B 応答あり"
  else
    echo "--   magnitude: 未起動またはモデル未選択（ローカル指示役を使う場合は magnitude serve を起動し、scripts/setup-magnitude.sh を確認してください）"
  fi
fi

# WSL の場合のみ、SSH ホスト方式の sshd (Port 2222) を確認する
if grep -qi microsoft /proc/version 2>/dev/null; then
  if ss -tln 2>/dev/null | grep -q ':2222'; then
    echo "OK   sshd: Port 2222 で待受中"
  else
    echo "--   sshd: Port 2222 で待受していません（SSH ホスト方式で Orca に接続する場合のみ必要。setup-wsl.sh の再実行か WSL の再起動で起動します）"
  fi
fi

cat <<'EOF'

手動確認の項目:
  [ ] agy の /usage で Pro のモデル（Neon、Carbon、Sonnet 5.5、Opus 5.5）が選べる
  [ ] Orca の Settings -> Agents で Claude と agy が検出されている
  [ ] Agent Permissions が Manual になっている
  [ ] Orca のリポジトリ設定に setup-session.sh の起点の1行が登録されている
  [ ] 試験用の worktree で agy worker に短いタスクを実行させて差分が返る
EOF

exit "$FAIL"
