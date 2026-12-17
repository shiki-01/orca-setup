#!/usr/bin/env bash
# マシン単位の配置（環境ごとに1回。方針を更新したら再実行する。冪等）
#
# 配置内容:
#   常駐方針   policy/core.md + claude.md → ~/.claude/CLAUDE.md（マーカーブロック）
#              policy/core.md + agy.md    → ~/.gemini/GEMINI.md（マーカーブロック）
#   subagent   claude-agents の .claude/agents → ~/.claude/agents/（無いファイルだけ追加）
#   CLI        claude / agy が無ければ公式インストーラーで導入
#   コマンド   orca-director / orca-sync / orca-sync-hook / loop-director → ~/.local/bin/、状態ファイルの雛形 → ~/.local/share/orca/
#   opencode   director-local / judge → ~/.config/opencode/agents/（上書き）
#              opencode.json → 無ければ配置、あれば jq でモデル設定だけ差し替え
#   フック     Claude: ~/.claude/settings.json に Stop フックと orca-sync の許可を追記
#              agy: ~/.gemini/antigravity-cli/hooks.json と ~/.gemini/config/hooks.json に Stop / PostInvocation
#
# clone から実行しても、curl | bash で実行してもよい。後者は ORCA_REF（既定: main）の版を取得する。
#   curl -fsSL https://raw.githubusercontent.com/shiki-01/orca-setup/main/scripts/deploy-machine.sh | bash
set -euo pipefail

REF="${ORCA_REF:-main}"
RAW="https://raw.githubusercontent.com/shiki-01/orca-setup/$REF"
REPO_DIR=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
  REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  [ -f "$REPO_DIR/policy/core.md" ] || REPO_DIR=""
fi
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/orca"
DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/orca"
OC_DIR="$HOME/.config/opencode"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

log() { [ -n "${ORCA_QUIET:-}" ] || echo "[deploy] $*"; }

# 正本の取得（clone 内なら手元のファイル、無ければ raw URL）
src() {
  local path="$1" out="$WORK/$(echo "$1" | tr '/' '_')"
  if [ -n "$REPO_DIR" ]; then
    cp "$REPO_DIR/$path" "$out"
  else
    curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 60 "$RAW/$path" -o "$out"
  fi
  echo "$out"
}

# 内容が違う場合だけ置き換える
install_file() {
  local from="$1" to="$2" mode="${3:-644}"
  mkdir -p "$(dirname "$to")"
  if ! cmp -s "$from" "$to" 2>/dev/null; then
    install -m "$mode" "$from" "$to"
    log "更新: $to"
  fi
}

deploy_policy() {
  local target="$1"; shift
  local body="$WORK/policy_body" next="$WORK/policy_next"
  cat "$@" > "$body"
  mkdir -p "$(dirname "$target")"
  touch "$target"
  {
    awk '
      /<!-- orca-policy:start -->/ { skip = 1; next }
      /<!-- orca-policy:end -->/   { skip = 0; next }
      skip == 0 { print }
    ' "$target"
    echo '<!-- orca-policy:start -->'
    cat "$body"
    echo '<!-- orca-policy:end -->'
  } > "$next"
  install_file "$next" "$target"
}

# 並列の worktree 作成から同時に呼ばれても壊れないよう、配置全体を排他にする
# flockはmacOS標準に無いため、無い環境ではmkdirによるロックで代替する
mkdir -p "$STATE_DIR"
if command -v flock >/dev/null 2>&1; then
  exec 9>"$STATE_DIR/deploy.lock"
  flock 9
else
  LOCK_DIR="$STATE_DIR/deploy.lock.d"
  while ! mkdir "$LOCK_DIR" 2>/dev/null; do sleep 1; done
  trap 'rm -rf "$WORK" "$LOCK_DIR"' EXIT
fi

# 0. CLI の導入（無いものだけ。ログインは対話操作のため手動。ORCA_NO_INSTALL=1 で省略）
if [ -z "${ORCA_NO_INSTALL:-}" ]; then
  export PATH="$HOME/.local/bin:$PATH"
  command -v claude >/dev/null 2>&1 || { log "claude を導入します"; curl -fsSL https://claude.ai/install.sh | bash || log "claude の導入に失敗しました"; }
  command -v agy >/dev/null 2>&1 || { log "agy を導入します"; curl -fsSL https://antigravity.google/cli/install.sh | bash || log "agy の導入に失敗しました"; }
fi

# 1. 常駐方針
CORE="$(src policy/core.md)"
deploy_policy "$HOME/.claude/CLAUDE.md" "$CORE" "$(src policy/claude.md)"
deploy_policy "$HOME/.gemini/GEMINI.md" "$CORE" "$(src policy/agy.md)"

# 2. Claude の subagent（利用者が手を入れている可能性があるため、無いファイルだけ追加）
if curl -fsSL --retry 3 --connect-timeout 15 --max-time 120 \
    https://github.com/shiki-01/claude-agents/archive/refs/heads/main.tar.gz | tar -xz -C "$WORK" 2>/dev/null; then
  mkdir -p "$HOME/.claude/agents"
  for f in "$WORK"/claude-agents-main/.claude/agents/*; do
    [ -e "$f" ] || continue
    dest="$HOME/.claude/agents/$(basename "$f")"
    [ -e "$dest" ] || { cp -r "$f" "$dest"; log "追加: $dest"; }
  done
else
  log "claude-agents を取得できなかったため、subagent の配置を飛ばしました"
fi

# 3. コマンドと雛形
install_file "$(src scripts/orca-director.sh)" "$HOME/.local/bin/orca-director" 755
install_file "$(src scripts/loop-director.sh)" "$HOME/.local/bin/loop-director" 755
install_file "$(src scripts/orca-sync.sh)" "$HOME/.local/bin/orca-sync" 755
install_file "$(src scripts/orca-sync-hook.sh)" "$HOME/.local/bin/orca-sync-hook" 755
# 旧版が配置した自己更新付きのスクリプトは使わないため削除する
for old in loop-director.sh orca-director.sh; do
  [ -f "$HOME/.local/bin/$old" ] && { rm -f "$HOME/.local/bin/$old"; log "旧版を削除: ~/.local/bin/$old"; }
done
install_file "$(src templates/handoff.md)" "$DATA_DIR/handoff.md"

# 3b. フック（jq がある場合のみ。既存の設定は保持して追記する）
#   応答やセッションの終了時に orca-sync-hook を呼び、状態ファイルを正本へ退避する
#   （.orca が無いリポジトリでは何もしない）
HOOK="$HOME/.local/bin/orca-sync-hook"
if command -v jq >/dev/null 2>&1; then
  # Claude Code: ~/.claude/settings.json の Stop フックと、orca-sync の実行許可
  CS="$HOME/.claude/settings.json"
  [ -f "$CS" ] || echo '{}' > "$CS"
  jq --arg cmd "$HOOK stop" '
    .permissions.allow = ((.permissions.allow // []) + ["Bash(orca-sync:*)"] | unique)
    | .hooks.Stop = ([.hooks.Stop[]? | select(([.hooks[]?.command] | map(test("orca-sync")) | any) | not)]
                     + [{ "hooks": [{ "type": "command", "command": $cmd }] }])
  ' "$CS" > "$WORK/settings.json"
  install_file "$WORK/settings.json" "$CS"

  # agy: hooks.json の "orca-sync" フックセット（Stop と PostInvocation）
  #   読み込み先が版によって異なるとの情報があるため、既知の2か所へ同じ内容を置く
  for AH in "$HOME/.gemini/antigravity-cli/hooks.json" "$HOME/.gemini/config/hooks.json"; do
    mkdir -p "$(dirname "$AH")"
    [ -s "$AH" ] || echo '{}' > "$AH"
    jq --arg stop "$HOOK stop" --arg post "$HOOK post" '
      .["orca-sync"] = {
        "Stop":           [{ "hooks": [{ "type": "command", "command": $stop, "timeout": 30 }] }],
        "PostInvocation": [{ "hooks": [{ "type": "command", "command": $post, "timeout": 30 }] }]
      }
    ' "$AH" > "$WORK/agy-hooks.json" && install_file "$WORK/agy-hooks.json" "$AH"
  done
else
  log "jq が無いため、フック（Claude / agy）と orca-sync の許可の設定を飛ばしました"
fi

# 4. opencode（エージェント定義はこのリポジトリが正本のため上書きする）
install_file "$(src templates/agents/director-local.md)" "$OC_DIR/agents/director-local.md"
install_file "$(src templates/agents/judge.md)" "$OC_DIR/agents/judge.md"
OC_TPL="$(src templates/opencode.json)"
if [ ! -f "$OC_DIR/opencode.json" ]; then
  install_file "$OC_TPL" "$OC_DIR/opencode.json"
elif command -v jq >/dev/null 2>&1; then
  # 既存設定で調整された文脈長は保持する
  jq --slurpfile t "$OC_TPL" '
    (.provider.magnitude.models["hf:unsloth/Qwen3.6-35B-A3B-MTP-GGUF/Qwen3.6-35B-A3B-UD-Q4_K_XL.gguf"].limit.context // null) as $ctx
    | . * ($t[0] | {compaction, agent, default_agent, model})
    | .provider.magnitude = $t[0].provider.magnitude
    | if $ctx then .provider.magnitude.models["hf:unsloth/Qwen3.6-35B-A3B-MTP-GGUF/Qwen3.6-35B-A3B-UD-Q4_K_XL.gguf"].limit.context = $ctx else . end
  ' "$OC_DIR/opencode.json" > "$WORK/opencode.json"
  install_file "$WORK/opencode.json" "$OC_DIR/opencode.json"
else
  log "既存の opencode.json があり jq が無いため、モデル設定は手動で templates/opencode.json に合わせてください"
fi

case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) log "~/.local/bin が PATH にありません。シェルの設定に追加してください" ;;
esac
log "完了しました"
