#!/usr/bin/env bash
# セッション用セットアップ（エージェント側）
# 配置先: 各リポジトリの .orca/setup.sh
# Orca のリポジトリ設定には、次の1行を登録する（取得して配置し、実行する）。
#   mkdir -p .orca && curl -fsSL https://raw.githubusercontent.com/shiki-01/orca-setup/main/templates/setup-session.sh -o .orca/setup.sh && bash .orca/setup.sh
# スクリプト自身も開始時に最新版を .orca/setup.sh へ配置し直すため、
# セットアップ完了時点では必ず .orca/setup.sh が存在する状態になる。
# 目的はプロジェクトの依存関係ではなく、エージェントのセットアップを
# セッション開始時点で完成させること。規約は docs/session-setup.md を参照。
# 参照する orca-setup と claude-agents は public のため、clone せず
# 必要なファイルを認証なしで直接取得する。
set -euo pipefail

cd "$(dirname "$0")/.."

export PATH="$HOME/.local/bin:$PATH"

# 0. 自身を .orca/setup.sh へ配置する（最新版と異なる場合のみ差し替える）
SELF_TMP="$(mktemp)"
if curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 120 https://raw.githubusercontent.com/shiki-01/orca-setup/main/templates/setup-session.sh -o "$SELF_TMP"; then
  mkdir -p .orca
  if cmp -s "$SELF_TMP" .orca/setup.sh 2>/dev/null; then
    rm -f "$SELF_TMP"
  else
    mv "$SELF_TMP" .orca/setup.sh
    echo "[setup] .orca/setup.sh を配置しました"
    # 差し替えた新版で残りの手順を実行するため、一度だけ再実行する
    if [ -z "${ORCA_SETUP_REEXEC:-}" ]; then
      export ORCA_SETUP_REEXEC=1
      exec bash .orca/setup.sh
    fi
  fi
else
  rm -f "$SELF_TMP"
fi

# 1. CLI の導入（導入済みであれば何もしない）
mkdir -p "$HOME/.local/bin"
command -v agy >/dev/null 2>&1 || curl -fsSL https://antigravity.google/cli/install.sh | bash
command -v claude >/dev/null 2>&1 || curl -fsSL https://claude.ai/install.sh | bash

# 2. 常駐方針の配置（取得した policy を両 CLI のグローバルファイルへ、冪等）
POLICY_TMP="$(mktemp)"
curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 120 https://raw.githubusercontent.com/shiki-01/orca-setup/main/policy/director.md -o "$POLICY_TMP"
deploy_policy() {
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
    cat "$POLICY_TMP"
    echo '<!-- orca-policy:end -->'
  } >> "$target"
}
deploy_policy "$HOME/.claude/CLAUDE.md"
deploy_policy "$HOME/.gemini/GEMINI.md"
rm -f "$POLICY_TMP"

# 3. subagent 定義の配置（無ければアーカイブから取得し、あれば触らない）
if [ ! -d .claude/agents ]; then
  TMP_DIR="$(mktemp -d)"
  curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 120 https://github.com/shiki-01/claude-agents/archive/refs/heads/main.tar.gz | tar -xz -C "$TMP_DIR"
  mkdir -p .claude
  cp -r "$TMP_DIR"/claude-agents-main/.claude/agents .claude/agents
  rm -rf "$TMP_DIR"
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

# 5. 配置したファイルの .gitignore 登録（既にあれば何もしない）
touch .gitignore
for entry in ".orca/" ".claude/agents/" "AGENTS.md" "CLAUDE.md"; do
  grep -qx "$entry" .gitignore || echo "$entry" >> .gitignore
done

echo "[setup] エージェントのセットアップが完了しました"
