#!/usr/bin/env bash
# loop-director.sh — ローカル指示役（opencode の director-local）を、状態ファイルの
# 状態行が complete / needs_human になるまで繰り返し起動するループ制御。
# 通常は orca-director --provider local から呼ばれる。
#
# - 毎回新しいセッションで起動する（-c で会話を継ぎ足すと、毎回埋め込む状態ファイルが
#   文脈に積み重なり、ローカルの小さい文脈がすぐ埋まるため）。状態は状態ファイルが持つ
# - モデルは状態ファイルを直接編集しない。最終回答の末尾の行で報告し、このスクリプトが反映する
#     DONE: S3            … ステップ S3 を完了（[ ] → [x]）
#     NOTE: <1行>         … 履歴へ追記
#     STATUS: <値>        … in_progress / complete / needs_human
#
# 使い方: loop-director.sh <状態ファイルのパス> [最大反復回数]
# 終了コード: 0 complete / 1 前提エラー / 2 無進捗 / 3 needs_human / 4 反復上限
set -u

# OS判定（macOSはBSD系コマンド、LinuxはGNU系。挙動が違う箇所だけ切り替える）
case "$(uname -s)" in Darwin) IS_MAC=1 ;; *) IS_MAC=0 ;; esac

# sedの-iはmacOS（BSD sed）では空の拡張子指定が要る
sed_i() {
  if [ "$IS_MAC" -eq 1 ]; then sed -i '' "$@"; else sed -i "$@"; fi
}
# sha256sumはmacOSに無いため、shasumで代替する
sha256() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$@"
  else shasum -a 256 "$@"; fi
}

MEMO="${1:-}"
MAX_LOOPS="${2:-20}"
NO_PROGRESS_LIMIT=3

if [ -z "$MEMO" ] || [ ! -f "$MEMO" ]; then
  echo "使い方: $0 <状態ファイルのパス> [最大反復回数]" >&2
  exit 1
fi
MEMO="$(cd "$(dirname "$MEMO")" && pwd)/$(basename "$MEMO")"
command -v opencode >/dev/null 2>&1 || { echo "opencode が見つかりません" >&2; exit 1; }

PROMPT_BASE="orca 再開（ループ制御）。状態ファイルの内容はこのプロンプト末尾に埋め込まれています。状態ファイルを自分で読み書きしないでください。リポジトリ外へはアクセスせず、worktree は作成しないでください。完了済み（[x]）のステップは再実施せず、未完了のステップを先頭から1つずつ進めてください。最終回答の末尾に、完了したステップごとに「DONE: S<番号>」、履歴に残す要点を「NOTE: <1行>」、最後の行に「STATUS: in_progress / complete / needs_human」のいずれかを出力してください。報告行は行頭から書き、太字などの装飾を付けないでください。前のループで既に済んでいて受け入れ条件を満たすステップも、DONE として報告してください。"

read_status() { head -n 1 "$MEMO" | sed -n 's/^status:[[:space:]]*//p' | tr -d '[:space:]'; }

set_status_line() {
  if head -n 1 "$MEMO" | grep -q '^status:'; then
    sed_i "1s/^status:.*/status: $1/" "$MEMO"
  else
    # BSD sedのiコマンドは1行形式を受け付けないため、先頭へ差し込む形で書く
    { echo "status: $1"; cat "$MEMO"; } > "$MEMO.tmp" && mv "$MEMO.tmp" "$MEMO"
  fi
}

mark_done() {
  # - [ ] S3: ... → - [x] S3: ...
  sed_i -E "s/^- \[ \] ($1)([: ])/- [x] \1\2/" "$MEMO"
}

add_note() {
  # 「# 履歴」見出しの直後へ追記する（新しい順）
  local line
  line="$(date '+%Y-%m-%d %H:%M') local $1"
  if grep -q '^# 履歴' "$MEMO"; then
    awk -v l="- $line" '{ print } /^# 履歴/ && !done { print ""; print l; done = 1 }' "$MEMO" \
      | awk 'NR == 1 || !(prev == "" && $0 == "") { print } { prev = $0 }' > "$MEMO.tmp" && mv "$MEMO.tmp" "$MEMO"
  else
    printf '\n# 履歴\n\n- %s\n' "$line" >> "$MEMO"
  fi
}

progress_fingerprint() {
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    { cat "$MEMO"; git status --porcelain; git diff; } | sha256 | cut -d' ' -f1
  else
    sha256 "$MEMO" | cut -d' ' -f1
  fi
}

case "$(read_status)" in
  complete) echo "状態行は既に complete です"; exit 0 ;;
  needs_human) echo "状態行は needs_human です。人間の判断が必要です" >&2; exit 3 ;;
esac

prev_fp="$(progress_fingerprint)"
no_progress=0
i=1
while [ "$i" -le "$MAX_LOOPS" ]; do
  echo "--- ループ $i / $MAX_LOOPS ---"
  run_prompt="$PROMPT_BASE

--- 状態ファイル ---
$(cat "$MEMO")
--- ここまで ---"
  log_tmp="$(mktemp)"
  snap="$(mktemp)"
  cp -p "$MEMO" "$snap"
  opencode run --agent director-local "$run_prompt" 2>&1 | tee "$log_tmp"

  # モデルが状態ファイルを直接編集していたら元に戻し、報告行だけを反映する
  if ! cmp -s "$snap" "$MEMO"; then
    cp -p "$snap" "$MEMO"
    echo "[loop] モデルが状態ファイルを直接編集したため元に戻し、報告行だけを反映します"
  fi
  rm -f "$snap"

  # 報告行の読み取り。小さいモデルは太字（**）やコード（`）、箇条書きの記号を付けることがあるため取り除く。
  # 「DONE: S1, S2」のように1行に複数並べた形も受け付ける
  # BSD sedは\x1bを解釈しないため、ESC文字そのものを埋め込む
  esc="$(printf '\033')"
  norm="$(sed -E "s/${esc}\[[0-9;]*[A-Za-z]//g; s/[*\`]//g; s/^[[:space:]>#-]+//" "$log_tmp")"
  rm -f "$log_tmp"
  while read -r step; do
    [ -n "$step" ] && mark_done "$step"
  done < <(printf '%s\n' "$norm" | grep -oE 'DONE:[[:space:]]*S[0-9]+([[:space:]]*[,、/][[:space:]]*S[0-9]+)*' | grep -oE 'S[0-9]+' | sort -u)
  while IFS= read -r note; do
    [ -n "$note" ] && add_note "$note"
  done < <(printf '%s\n' "$norm" | grep -E '^NOTE:' | sed -E 's/^NOTE:[[:space:]]*//')
  reported="$(printf '%s\n' "$norm" | grep -oE 'STATUS:[[:space:]]*(complete|needs_human|in_progress)' | tail -n 1 | sed -E 's/^STATUS:[[:space:]]*//')"

  # complete の報告でも未完了のステップが残っていれば受け付けない（DONE の報告漏れを次のループで補わせる）
  if [ "$reported" = "complete" ] && grep -qE '^- \[ \] S[0-9]+' "$MEMO"; then
    echo "[loop] complete の報告でしたが未完了のステップが残っているため、in_progress のまま続けます"
    add_note "complete と報告されたが、DONE の報告が無いステップが残っている"
    reported="in_progress"
  fi
  [ -n "$reported" ] && set_status_line "$reported"

  case "$(read_status)" in
    complete) echo "完了しました（ループ $i 回目）"; exit 0 ;;
    needs_human) echo "needs_human で停止しました。状態ファイルの「未決の判断」を確認してください" >&2; exit 3 ;;
  esac

  fp="$(progress_fingerprint)"
  if [ "$fp" = "$prev_fp" ]; then
    no_progress=$((no_progress + 1))
    echo "進捗なし（連続 $no_progress 回）"
    if [ "$no_progress" -ge "$NO_PROGRESS_LIMIT" ]; then
      echo "無進捗が続いたため停止します。状態ファイルと差分を確認してください" >&2
      exit 2
    fi
  else
    no_progress=0
    prev_fp="$fp"
  fi
  i=$((i + 1))
done

echo "反復上限（$MAX_LOOPS 回）に到達したため停止します。状態行: $(read_status)" >&2
exit 4
