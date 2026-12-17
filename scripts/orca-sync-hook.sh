#!/usr/bin/env bash
# orca-sync-hook — CLI のフックから orca-sync を呼ぶための薄い入口（Claude Code / agy 共通）
#
# 使い方（フック設定から呼ばれる）:
#   orca-sync-hook stop   … 応答・セッションの終了時。毎回同期する
#   orca-sync-hook post   … モデルの応答ごと（agy の PostInvocation）。20秒に1回までに間引く
#
# - 標準入力のフック情報（JSON）から作業ディレクトリを取り出す
#   Claude Code: .cwd / agy: .workspacePaths[0]。取れなければ現在のディレクトリ
# - .orca/ が無いリポジトリでは何もしない
# - フックの失敗で CLI の動作を止めないよう、常に "{}" を出力して終了コード 0 で終える
# OS判定（macOSはBSD系コマンド、LinuxはGNU系。挙動が違う箇所だけ切り替える）
case "$(uname -s)" in Darwin) IS_MAC=1 ;; *) IS_MAC=0 ;; esac
EVENT="${1:-stop}"
input="$(cat 2>/dev/null || true)"

dir=""
if [ -n "$input" ] && command -v jq >/dev/null 2>&1; then
  dir="$(printf '%s' "$input" | jq -r '(.cwd // .workspacePaths[0] // empty)' 2>/dev/null || true)"
fi
[ -n "$dir" ] && [ -d "$dir" ] && cd "$dir" 2>/dev/null

root="$(git rev-parse --show-toplevel 2>/dev/null || true)"
if [ -n "$root" ] && [ -d "$root/.orca" ] && command -v orca-sync >/dev/null 2>&1; then
  stamp="$root/.orca/.hook-sync"
  run=1
  if [ "$EVENT" = "post" ] && [ -f "$stamp" ]; then
    [ $(( $(date +%s) - $(if [ "$IS_MAC" -eq 1 ]; then stat -f %m "$stamp" 2>/dev/null || echo 0; else stat -c %Y "$stamp" 2>/dev/null || echo 0; fi) )) -lt 20 ] && run=0
  fi
  if [ "$run" -eq 1 ]; then
    (cd "$root" && orca-sync --quiet) >/dev/null 2>&1 || true
    touch "$stamp" 2>/dev/null || true
  fi
fi

echo '{}'
exit 0
