#!/usr/bin/env bash
# try-orca — 使い捨ての試験用リポジトリで、指示役の動作を確認するための補助
#
# 使い方（orca-setup の clone から実行する）:
#   bash scripts/try-orca.sh init [ディレクトリ]   試験用リポジトリを作り、計画入りの状態ファイルを用意する
#   bash scripts/try-orca.sh worktree <名前>       Orca と同じ手順で worktree を作り、セットアップを実行する
#   bash scripts/try-orca.sh check                 状態ファイル・worktree・試験結果をまとめて表示する
#   bash scripts/try-orca.sh reset                 worktree を消して、試験用リポジトリを作り直す
#
# 試験用リポジトリ（既定: ~/orca-sandbox）は小さなシェル関数の集まりで、
# 計画は「互いに独立した3つの関数の実装（worker に並列で任せられる）+ README」の4ステップ。
# 受け入れ条件はすべて test.sh で機械的に判定できる。
set -euo pipefail

# OS判定（macOSはBSD系コマンド、LinuxはGNU系。挙動が違う箇所だけ切り替える）
case "$(uname -s)" in Darwin) IS_MAC=1 ;; *) IS_MAC=0 ;; esac
# readlink -fはmacOS標準に無いため、シンボリックリンクを手で辿って実体を求める
resolve_path() {
  local p="$1" dir
  while [ -L "$p" ]; do
    dir="$(cd "$(dirname "$p")" && pwd)"
    p="$(readlink "$p")"
    case "$p" in /*) ;; *) p="$dir/$p" ;; esac
  done
  echo "$p"
}
SELF_DIR="$(cd "$(dirname "$(resolve_path "${BASH_SOURCE[0]}")")" && pwd)"
SETUP_REPO="$(cd "$SELF_DIR/.." && pwd)"
CONF="${XDG_STATE_HOME:-$HOME/.local/state}/orca/try-orca.dir"
export PATH="$HOME/.local/bin:$PATH"

sandbox_dir() {
  if [ -n "${1:-}" ]; then echo "$1"
  elif [ -f "$CONF" ]; then cat "$CONF"
  else echo "$HOME/orca-sandbox"
  fi
}

die() { echo "try-orca: $*" >&2; exit 1; }

write_project() {
  mkdir -p lib
  cat > test.sh <<'EOF'
#!/usr/bin/env bash
# 使い方: bash test.sh [add|sub|mul|readme|all]
fail=0
check() {
  local name="$1" expect="$2"; shift 2
  local got
  got="$(bash -c "source lib/$name.sh 2>/dev/null && $name $*" 2>/dev/null || true)"
  if [ "$got" = "$expect" ]; then echo "PASS $name $*"; else echo "FAIL $name $*（期待: ${expect}、実際: ${got:-なし}）"; fail=1; fi
}
t="${1:-all}"
case "$t" in all|add) check add 5 2 3; check add 0 -4 4 ;; esac
case "$t" in all|sub) check sub 7 10 3; check sub -2 1 3 ;; esac
case "$t" in all|mul) check mul 12 3 4; check mul 0 0 9 ;; esac
case "$t" in all|readme)
  for f in add sub mul; do
    if grep -q "$f" README.md 2>/dev/null; then echo "PASS readme $f"; else echo "FAIL readme ${f}（README.md に記載なし）"; fail=1; fi
  done ;;
esac
exit "$fail"
EOF
  printf '# orca-sandbox\n\norca の指示役を試すための使い捨てリポジトリです。\n' > README.md
  printf '# 作業方針\n\n- 関数は lib/<名前>.sh に1ファイル1関数で書く\n- 結果は標準出力に数値だけを出す\n- 試験は bash test.sh <名前> で行う\n' > AGENTS.md
}

write_plan() {
  cat > .orca/handoff.md <<'EOF'
status: in_progress
available:
director:

# 目的

lib/ に add / sub / mul の3関数を実装し、README.md に使い方を書く。

# 計画

- [ ] S1: lib/add.sh に add 関数（2引数の和を出力）を実装する | 受け入れ条件: bash test.sh add がすべて PASS
- [ ] S2: lib/sub.sh に sub 関数（第1引数 - 第2引数を出力）を実装する | 受け入れ条件: bash test.sh sub がすべて PASS
- [ ] S3: lib/mul.sh に mul 関数（2引数の積を出力）を実装する | 受け入れ条件: bash test.sh mul がすべて PASS
- [ ] S4: README.md に3関数の使い方を追記する | 受け入れ条件: bash test.sh readme がすべて PASS

# 未決の判断

# 稼働中の worker

| worktree | プロバイダ/モデル | 作業 | 状態 |
| --- | --- | --- | --- |

# 履歴

# 次の作業

- S1〜S3 は互いに独立しているため、worker に並列で任せる。S4 は S1〜S3 の完了後に行う
- コミットは各ステップの完了時に行ってよい（push はしない）
EOF
}

cmd_init() {
  local dir; dir="$(sandbox_dir "${1:-}")"
  [ -e "$dir" ] && die "$dir は既にあります。作り直す場合は reset を使ってください"
  mkdir -p "$dir" "$(dirname "$CONF")"
  echo "$dir" > "$CONF"
  cd "$dir"
  git init -q -b main
  write_project
  git add -A
  git -c user.name="${GIT_AUTHOR_NAME:-orca-try}" -c user.email="${GIT_AUTHOR_EMAIL:-orca-try@localhost}" commit -q -m "初期状態"
  mkdir -p .orca
  write_plan
  orca-sync --quiet
  echo "[try-orca] 試験用リポジトリを作りました: $dir"
  echo "[try-orca] 計画（4ステップ）入りの状態ファイルを用意しました。bash test.sh は現時点ですべて FAIL です"
  cat <<EOF

次の手順:
  1. Orca の Add Repo で $dir を登録し、リポジトリ設定に起点の1行（docs/session-setup.md）を登録する
  2. 確認の流れは docs/try-orca.md を参照
EOF
}

cmd_worktree() {
  local name="${1:-}"; [ -n "$name" ] || die "使い方: try-orca worktree <名前>"
  local dir; dir="$(sandbox_dir)"
  [ -d "$dir/.git" ] || die "試験用リポジトリがありません。先に init を実行してください"
  local wt="$dir-$name"
  git -C "$dir" worktree add -q "$wt" -b "try-$name"
  cd "$wt"
  # Orca の起点の1行と同じ処理。ただし取得元はこの clone の雛形（未 push の変更も試せる）
  mkdir -p .orca
  cp "$SETUP_REPO/templates/setup-session.sh" .orca/setup.sh
  bash .orca/setup.sh
  echo "[try-orca] worktree を作りました: $wt"
  if [ -f .orca/handoff.md ]; then
    echo "[try-orca] OK: 状態ファイルが取り込まれています（$(head -n 1 .orca/handoff.md)、完了 $(grep -c '^- \[x\]' .orca/handoff.md || true)/$(grep -cE '^- \[[ x]\] S' .orca/handoff.md || true)）"
  else
    echo "[try-orca] NG: 状態ファイルが取り込まれていません"
  fi
}

cmd_check() {
  local dir; dir="$(sandbox_dir)"
  [ -d "$dir/.git" ] || die "試験用リポジトリがありません。先に init を実行してください"
  cd "$dir"
  local common; common="$(git rev-parse --path-format=absolute --git-common-dir)"
  echo "== 正本（$common/orca/handoff.md）"
  if [ -f "$common/orca/handoff.md" ]; then
    head -n 3 "$common/orca/handoff.md" | sed 's/^/  /'
    grep -E '^- \[[ x]\] S' "$common/orca/handoff.md" | sed 's/ | 受け入れ条件.*//; s/^/  /'
    echo "  稼働中の worker:"
    awk '/^# 稼働中の worker/ { on = 1; next } /^# / { on = 0 } on && /^\| / && !/^\| (worktree|---)/' "$common/orca/handoff.md" | sed 's/^/    /'
    [ -f "$common/orca/active" ] && echo "  最後の着任: $(cut -d' ' -f1,2 "$common/orca/active")"
  else
    echo "  なし"
  fi
  echo
  echo "== worktree ごとの状態"
  git worktree list --porcelain | sed -n 's/^worktree //p' | while IFS= read -r wt; do
    local hf="$wt/.orca/handoff.md" line="状態ファイルなし"
    if [ -f "$hf" ]; then
      # date -r <file>はGNU形式。macOSではstatの時刻表示を使う
      if [ "$IS_MAC" -eq 1 ]; then hf_time="$(stat -f %Sm -t %H:%M:%S "$hf")"
      else hf_time="$(date -r "$hf" '+%H:%M:%S')"; fi
      line="$(head -n 1 "$hf")、完了 $(grep -c '^- \[x\]' "$hf" || true)/4、更新 ${hf_time}"
      cmp -s "$hf" "$common/orca/handoff.md" && line="${line}（正本と同一）" || line="${line}（正本と差分あり）"
    fi
    echo "  $wt"
    echo "    $line"
    echo "    ブランチ: $(git -C "$wt" rev-parse --abbrev-ref HEAD)、未コミット: $(git -C "$wt" status --porcelain | grep -vc '^?? .orca' || true) 件、コミット: $(git -C "$wt" rev-list --count HEAD) 件"
    echo "    試験: $(cd "$wt" && bash test.sh 2>/dev/null | awk '/^PASS/ { p++ } /^FAIL/ { f++ } END { printf "PASS %d / FAIL %d", p, f }')"
  done
}

cmd_reset() {
  local dir; dir="$(sandbox_dir)"
  if [ -d "$dir/.git" ]; then
    git -C "$dir" worktree list --porcelain | sed -n 's/^worktree //p' | while IFS= read -r wt; do
      [ "$wt" = "$dir" ] || { git -C "$dir" worktree remove --force "$wt" 2>/dev/null || rm -rf "$wt"; }
    done
  fi
  case "$dir" in
    "$HOME"/*) rm -rf "$dir" ;;
    *) die "ホームディレクトリ外（${dir}）は削除しません。手動で削除してください" ;;
  esac
  echo "[try-orca] 削除しました: $dir"
  cmd_init "$dir"
}

case "${1:-}" in
  init) shift; cmd_init "$@" ;;
  worktree) shift; cmd_worktree "$@" ;;
  check) cmd_check ;;
  reset) cmd_reset ;;
  *) sed -n '2,12p' "$0"; exit 1 ;;
esac
