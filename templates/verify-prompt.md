# 検証用プロンプト

使い方：セットアップ済みの環境で新しいセッション（claude または agy）を開き、以下のプロンプトをそのまま送ります。常駐方針が読み込まれているか、環境が揃っているか、委任が実際に実行できるかを、セッション側の AI 自身に確認させます。

---

あなたはセットアップ検証担当です。以下の確認を順に実行し、結果を報告してください。確認のみを行い、ファイルの変更はしないでください。

## 1. 常駐方針の読み込み確認

セッション開始時に読み込まれた常駐方針（共通方針と、プロバイダ固有の方針）について、次を自分の言葉で簡潔に答えてください。

- 指示役になる条件（`orca 開始: <依頼>` と `orca 再開` の扱い）
- 状態ファイル（`.orca/handoff.md`）の場所と、先頭3行のヘッダの意味
- 判断の権限の段階（A と B）と、自分がどちらに当たるか
- worker と subagent の使い分けの基準
- 使えるプロバイダ（`available:`）に載っていないプロバイダへ委任しないこと
- agy のセッションの場合のみ：役割と agy のモデルの対応表

常駐方針が読み込まれていない場合は、その旨を明示してください。

## 2. 環境の確認

次を実行して結果を示してください。

- `claude --version` と `agy --version` の出力
- `~/.claude/CLAUDE.md` と `~/.gemini/GEMINI.md` に `orca-policy` のブロックが含まれているか
- `~/.claude/agents/` にある subagent 定義の一覧
- `orca-director status` の出力（利用可能なプロバイダ）
- `command -v orca-sync` で `orca-sync` が `~/.local/bin/` に存在するか
- `~/.claude/settings.json` に、`orca-sync-hook stop` を実行する Stop フックと、`Bash(orca-sync:*)` の許可が含まれているか（ファイルの内容を読むだけで、変更はしません）
- `~/.gemini/antigravity-cli/hooks.json` または `~/.gemini/config/hooks.json` に、`orca-sync` のフックセット（Stop / PostInvocation）が含まれているか
- このリポジトリの `AGENTS.md` が存在するか。存在する場合は `CLAUDE.md` と `GEMINI.md` が `@AGENTS.md` を参照しているか
- `.git/info/exclude` に `/.orca/` が含まれているか
- `.orca/setup.sh` と `.orca/handoff.md` が存在するか（`.orca/handoff.md` は `orca-director` の実行後に存在します）
- 状態ファイルの正本 `$(git rev-parse --git-common-dir)/orca/handoff.md` が存在するか。存在する場合は、先頭3行を `.orca/handoff.md` の先頭3行と比べ、同期されているかを確認します（`orca-sync` は実行せず、読むだけにします）
- `git status` に、`.orca/` や `CLAUDE.md` などの配置物による差分が出ていないか

## 3. 委任の実行確認

- Claude のセッションの場合：subagent を1つ起動し、このリポジトリの概要を3行で報告させてください（定義が実際に使えることの確認です）
- agy のセッションの場合：agy worker を1つ起動し、同じ報告をさせてください。起動できない場合は、理由を具体的に報告してください

クォータ節約のため、委任先に追加の作業はさせないでください。

## 報告の形

- 項目ごとに OK / NG を示す
- NG の項目は、原因と、直すために必要な操作を書く（方針の配置は `scripts/deploy-machine.sh`、起点の登録は `docs/session-setup.md` を参照）
- 最後に、セッションを開始した時点でエージェントのセットアップが完成していたかどうかを1行で結論づける
