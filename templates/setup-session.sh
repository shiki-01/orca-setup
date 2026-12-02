#!/usr/bin/env bash
# セッション用セットアップ（エージェント側）
# 配置先: 各リポジトリの .orca/setup.sh
# Orca のリポジトリ設定には "bash .orca/setup.sh" の呼び出しだけを登録する。
# 目的はプロジェクトの依存関係ではなく、エージェントのセットアップを
# セッション開始時点で完成させること。規約は docs/session-setup.md を参照。
set -euo pipefail

cd "$(dirname "$0")/.."

ORCA_SETUP="${ORCA_SETUP_DIR:-$HOME/orca-setup}"
CLAUDE_AGENTS="${CLAUDE_AGENTS_DIR:-$HOME/claude-agents}"

# 1. CLI の導入（導入済みであれば即終了する）
bash "$ORCA_SETUP/scripts/install-agents.sh"

# 2. 常駐方針の配置（~/.claude/CLAUDE.md と ~/.gemini/GEMINI.md、冪等）
bash "$ORCA_SETUP/scripts/deploy-policy.sh"

# 3. subagent 定義の配置（無ければ正本からコピーし、あれば触らない）
if [ ! -d .claude/agents ] && [ -d "$CLAUDE_AGENTS/.claude/agents" ]; then
  mkdir -p .claude
  cp -r "$CLAUDE_AGENTS/.claude/agents" .claude/agents
  echo "[setup] .claude/agents を配置しました"
fi

# 4. ワークスペースの入口ファイル（無ければ最小限を用意し、あれば触らない）
if [ ! -f AGENTS.md ]; then
  cat > AGENTS.md <<'EOF'
# 作業方針

運用方針は常駐方針（policy）に従うこと。プロジェクト固有の事情はここに追記する。
EOF
  echo "[setup] AGENTS.md を作成しました"
fi
[ -f CLAUDE.md ] || printf '@AGENTS.md\n' > CLAUDE.md

# 5. 配置したファイルのコミット（変更が無ければ何もしない）
for f in .claude/agents AGENTS.md CLAUDE.md; do
  [ -e "$f" ] && git add "$f"
done
if ! git diff --cached --quiet; then
  git commit -m "エージェント用セットアップファイルを配置" \
    -m "- .claude/agents、AGENTS.md、CLAUDE.md のうち不足分を配置" >/dev/null
  echo "[setup] 配置したファイルをコミットしました"
fi

echo "[setup] エージェントのセットアップが完了しました"
