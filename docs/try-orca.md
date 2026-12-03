# 試験用リポジトリでの動作確認

`scripts/try-orca.sh` で使い捨てのリポジトリを作り、次の3点を確認する手順です。

- A. worker への委任（指示役が worker を起動し、結果を取り込む）
- B. ローカル指示役が未完了のステップを実行する
- C. 新しい worktree の作成時に、状態ファイルが自動で取り込まれる

試験用リポジトリ（既定: `~/orca-sandbox`）には、互いに独立した3つの関数の実装と README の追記からなる、4ステップの計画が最初から入っています。受け入れ条件はすべて `bash test.sh` で機械的に判定できます。

## 準備

```bash
cd ~/Documents/orca-setup && git pull && bash scripts/deploy-machine.sh
```

```bash
bash scripts/try-orca.sh init
```

Orca の Add Repo で `~/orca-sandbox` を登録し、リポジトリ設定に起点の1行（[session-setup.md](session-setup.md)）を登録します。

途中経過と結果は、いつでも次で確認できます。

```bash
bash scripts/try-orca.sh check
```

正本の計画と稼働中の worker、worktree ごとの状態ファイル・コミット数・試験結果が一覧で出ます。

## C. 新しい worktree での自動セットアップ

先に行うと、A と B の途中でも同じ確認に使えます。

1. Orca の GUI で `~/orca-sandbox` に新しい worktree を作る
2. その worktree のターミナルで `cat .orca/handoff.md` を実行し、4ステップの計画が入っていることを確認する

GUI を使わずに同じ処理を試す場合は、次を実行します。この clone の `templates/setup-session.sh` を使うため、push 前の変更も試せます。

```bash
bash scripts/try-orca.sh worktree c1
```

確認できること:

- `[try-orca] OK: 状態ファイルが取り込まれています` と表示される
- `check` で、新しい worktree の状態ファイルが「正本と同一」になっている

## A. worker への委任

1. Orca で `~/orca-sandbox` の worktree を開き、Claude を起動して `orca 再開` を送る
2. 指示役が計画を読み、S1〜S3 を worker に振り分けるのを見る
   - agy が使えない間（`orca-director exhausted agy 5h` 済み）は、Claude の subagent が worker になります
   - agy が使える場合は、Orca CLI で worktree を作って agy worker を起動します
3. 作業中に別のターミナルで `check` を実行し、「稼働中の worker」に記録が増えることを確認する
4. 完了後の `check` で、次を確認する
   - 正本が `status: complete`、完了 4/4
   - 指示役の worktree の試験が `FAIL 0`
   - worker の worktree を使った場合は、その差分が指示役のブランチに取り込まれている

見るべき点:

- 指示役が S1〜S3 を自分で書かずに委任しているか（自分で書いた場合は、方針の委任の規則が効いていません）
- 受け入れ条件（`bash test.sh <名前>`）で照合してから `[x]` にしているか
- 1ステップごとに状態ファイルを更新しているか（作業中に `check` の更新時刻が進むか）

## B. ローカル指示役の実行

1. 試験用リポジトリを作り直す。A の途中で Claude を止め、続きをローカルに任せても構いません

   ```bash
   bash scripts/try-orca.sh reset
   ```

2. `~/orca-sandbox` で次を実行する

   ```bash
   cd ~/orca-sandbox && orca-director --provider local
   ```

3. 完了後の `check` で、次を確認する
   - 完了 4/4、`status: complete`
   - 試験が `FAIL 0`
   - 状態ファイルの「履歴」に `local` の行がある

見るべき点:

- 1ループで1ステップ以上が進むか（ループの回数と `[x]` の増え方）
- 受け入れ条件を満たさないまま `DONE:` を報告していないか（`check` の試験結果と完了数が一致するか）
- 無進捗で停止（終了コード 2）や、反復上限（終了コード 4）にならないか

## 後片付け

```bash
bash scripts/try-orca.sh reset
```

作り直さずに消す場合は、`~/orca-sandbox` と `~/orca-sandbox-*` を削除し、Orca からリポジトリの登録を外します。
