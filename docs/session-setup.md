# セッション用セットアップ（worktree 作成時の自動実行）

Orca が worktree を作成するたびに自動実行される、リポジトリ単位のスクリプトの規約です。マシン単位のセットアップ（`scripts/deploy-machine.sh`、環境ごとに1回）とは別物です。

このスクリプトの目的は、プロジェクトの依存関係の導入ではありません。**セッションが始まった時点で、常駐方針とリポジトリの入口ファイルが揃っている状態にすること**です。

## 処理内容（templates/setup-session.sh）

1. マシン単位の配置（条件付き）: 最後の配置から24時間以上経過しているか、`~/.claude/CLAUDE.md` に方針のブロックが無い場合に限り、`deploy-machine.sh` を raw URL から取得して実行します。成功したら時刻を記録します。取得や実行に失敗した場合は警告を出し、既存の配置のまま続けます。`deploy-machine.sh` は CLI の導入、`orca-sync` の配置、Claude（`~/.claude/settings.json`）と agy（`~/.gemini/antigravity-cli/hooks.json` ほか）へのフックの追記も行います（詳細は [setup-windows.md](setup-windows.md) 参照）
2. `.orca/` を git 管理外にする: `.gitignore` ではなく `info/exclude` へ `/.orca/` を追加します。全 worktree で共有され、コミット差分は出ません
3. 状態ファイルの取り込み: `orca-sync --quiet` を実行します。正本（`<common-dir>/orca/handoff.md`）と全 worktree の `.orca/handoff.md` のうち最も新しいものを正本と現在の worktree へ配るため、他の worktree で進行中の計画が、新しい worktree にも用意されます。`orca-sync` が無い場合は何もしません
4. 入口ファイルの用意: 正本を `AGENTS.md`（無ければ既存の `CLAUDE.md`）とし、`CLAUDE.md` / `GEMINI.md` のうち無いものを、正本を参照する1行（`@AGENTS.md` または `@CLAUDE.md`）で作成して `info/exclude` へ追加します。既存のファイルは触りません
5. CLI の確認: `claude`、`agy`、`orca-sync` が無ければ警告を出すだけです。導入は `deploy-machine.sh`（手順1）が行います

`.gitignore` は書き換えません。冪等であり、何回実行しても結果は同じです。

## 起点（Orca への登録）

Orca のリポジトリ設定（セッション開始時のスクリプト）には、次の1行を登録します。取得して `.orca/setup.sh` へ配置し、実行します。

```bash
mkdir -p .orca && curl -fsSL https://raw.githubusercontent.com/shiki-01/orca-setup/main/templates/setup-session.sh -o .orca/setup.sh && bash .orca/setup.sh
```

- 起点の行は毎回 `.orca/setup.sh` を取得し直すため、テンプレートの更新は次の worktree から反映されます
- リポジトリごとに登録するのはこの1行だけです

## AGENTS.md について

- `AGENTS.md` はプロジェクト固有の方針を書き、**リポジトリへコミットします**
- 以前は `.gitignore` に入れていたため、worktree の削除とともに消えていました。現在はコミット対象です
- `CLAUDE.md` と `GEMINI.md` は、`AGENTS.md` を参照するだけの生成物です。内容の正本は `AGENTS.md` にあり、CLI 側のファイルを直接編集しません
- 既に `CLAUDE.md` をコミットしているリポジトリは、そのまま `CLAUDE.md` を正本として使えます（`GEMINI.md` だけが `@CLAUDE.md` として生成されます）。Claude 専用の記述（subagent 名やスラッシュコマンド等）が多くなければ、`AGENTS.md` へ改名し、`CLAUDE.md` は削除して生成に任せる方が、どの CLI からも同じ内容で読めます

## 書き方の原則

- **冪等**: worktree は作り直されるため、何回実行されても同じ結果になるようにします
- **既存のファイルを上書きしない**: 配置は「無ければ用意する」が原則です。リポジトリ側で育てた定義や方針を、セッションのたびに初期化しないためです
- **対話操作を入れない**: 自動実行ではダイアログに答えられません。ログインは対象外で、マシン単位のセットアップで済ませます
- **失敗したら止まる**: `set -euo pipefail` を付けます（マシン配置の取得失敗だけは警告にして続けます）
- **短く保つ**: 重い処理は入れません。マシン配置は24時間に1回だけです

## 最終形（セットアップ完了時点の状態）

- Orca のリポジトリ設定に、起点の1行が登録されている
- worktree 内に `.orca/` があり、`info/exclude` で管理外になっている。状態ファイル `.orca/handoff.md` もここに置かれ、コミットされない。内容は `orca-sync` によって正本と同期される
- リポジトリに `AGENTS.md` があれば、`CLAUDE.md` と `GEMINI.md` が参照として存在し、どちらも `info/exclude` で管理外になっている
- グローバルファイル（`~/.claude/CLAUDE.md`、`~/.gemini/GEMINI.md`）に方針のブロックが入っている
- 結果として、配置物によって `git status` が汚れることはない

## 移行メモ（旧版からの変更）

旧版のセットアップは、`.orca/` `.claude/agents/` `AGENTS.md` `CLAUDE.md` を `.gitignore` に追加していました。新しい版ではこれらの行は不要で、手動で整理してかまいません。

- `.orca/` の行は削除してかまいません（管理外の指定は `info/exclude` へ移りました）
- `.claude/agents/` の行は削除してかまいません（subagent は `~/.claude/agents/` へマシン単位で配置されます）
- `AGENTS.md` の行は削除が必要です。残っていると、プロジェクト方針をコミットできません
- `CLAUDE.md` の行は削除してかまいません。`info/exclude` で管理されるため不要です

## 入れてはいけないもの

- プロジェクトの依存関係の導入やビルド（このスクリプトの目的ではありません）
- CLI の導入（このスクリプトは警告のみ行います。導入はマシン単位の配置が行います）
- ログインや認証が要る処理
- 本番への反映、デプロイ、push
- worktree の外を変更する処理（マシン単位の配置と、git 共通ディレクトリ配下の `orca/`（状態ファイルの正本）への同期を除く）
