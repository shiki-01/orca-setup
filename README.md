# orca-setup

Orca をメインの開発環境として運用するための、セットアップ手順と運用方針をまとめたリポジトリです。
役割定義（エージェントへの指示文）の正本は [claude-agents](https://github.com/shiki-01/claude-agents) 側にあり、このリポジトリは「環境の作り方」と「Orca での回し方」を扱います。

## 運用の基本形

指示役（計画を持ち、worker に作業を振り分ける役）は、Claude、agy、ローカル（opencode）のどれでもなれます。使えるプロバイダの中から、`orca-director` が選んで起動します。

| 指示役 | 権限 | できること |
| --- | --- | --- |
| claude（Sonnet、判断が難しい場面は Opus） | 段階 A | 計画の作成と変更、設計判断、差分レビュー、取り込み判断 |
| agy（Gemini 4 Neon など） | 段階 A | 同上 |
| local（Magnitude の Qwen3.6-35B-A3B + opencode） | 段階 B | 既存の計画のステップ実行と、受け入れ条件との照合のみ |

- 役割の Bot 化は行いません。
- 担い手は次の2種です。worker の詳細な使い分けと agy のモデル対応は `policy/` の方針に書いています
  - agy worker: 実作業全般（独立した作業、量のある作業、並列化したい作業）
  - Claude の subagent: 軽微な確認や短い探索
- 常駐方針は `policy/core.md`（共通）に、`policy/claude.md`（Claude 用）または `policy/agy.md`（agy 用）を組み合わせて配置されます。配置は `scripts/deploy-machine.sh` が行います
- 状態の正本は、git の共通ディレクトリ（`<common-dir>/orca/handoff.md`）に1つだけ持ちます。各 worktree の `.orca/handoff.md`（git 管理外）は、`orca-sync` が正本と同期します。指示役が交代しても、この状態ファイルから引き継ぎます

## 環境

- 現在は Windows ローカル（GALLERIA）で運用しています。
- macOS でも運用できます。スクリプトは OS（macOS / Linux）を判定して、BSD 系と GNU 系で挙動が違う箇所（`stat`、`date`、`sed -i`、`readlink`、`flock`、`sha256sum`）を切り替えます。macOS では `jq` があるとフック設定まで行われます（無い場合は警告を出して飛ばします）。
- 将来は Oracle Cloud の `instance-orca` へ移行します。運用方法は環境に依存しないため、移行後も手順と方針はそのまま使います。

## 典型的な使い方

Orca のセッション内では、次の1行で指示役として始まります。

- `orca 開始: <依頼>` … 新しい計画を立てて始める
- `orca 再開` … 状態ファイルから再開する

ターミナルからは `orca-director` を使います。

### Orca デスクトップ版（GUI）での使い方

Orca のデスクトップ版では、ターミナルを使わずに次の手順で指示役を始められます。着任、状態の同期、二重着任の検知は `orca-sync` が自動で行います。worktree を指示役用に固定する必要はありません。

1. Orca で新しい worktree を作る（作成時に `setup-session.sh` が `orca-sync` を実行し、進行中の計画を取り込みます）
2. 任意の worktree で Claude か agy を起動する
3. Quick Commands の「`orca 開始: <依頼>`」（新しい計画）か「`orca 再開`」（状態ファイルから再開）を送る

指示役になったエージェントは、最初に `orca-sync --claim <自分>` を実行します（`orca 開始` のときは `--new` を付けます）。`orca-director` 経由で起動した場合は、この処理を省略します。

- **二重着任の警告**: 別の worktree・別の指示役が10分以内に状態を更新していると、警告を出して終了コード 3 で止まります。前の指示役が止まっていることを確認し、了承したうえで `--force` を付けて再実行します（エージェントが再実行します）
- **未完了の計画がある新規開始**: `orca 開始` で未完了（`in_progress` / `needs_human`）の計画があると、終了コード 4 で止まります。破棄してよいことを確認したうえで `--force` を付けて再実行します。complete の計画は `<common-dir>/orca/archive/` に保管してから新しく始まります
- **枠切れ時**: 止まったセッションとは別のエージェントを起動し、「`orca 再開`」を送ります。10分以内なら二重着任の警告が出るため、前のセッションが止まっていることを確認して了承します
- **ローカル指示役**: GUI からは起動できません。Orca のターミナルで `orca-director --provider local` を実行します。枠切れの交代はターミナルで `orca-director exhausted claude 5h && orca-director` を実行します
- **フックによる退避**: Claude は応答の終了時（Stop フック）、agy は応答ごと（PostInvocation、20秒に1回まで）とセッション終了時（Stop フック）に、`orca-sync-hook` が状態ファイルを正本へ退避します。agy のフックは、ワークスペースを信頼済みにしないと動かない場合があります。フックが動かない環境でも、次に `orca-sync` が走ったとき（次の着任、worktree 作成）に全 worktree から回収されます

### 新規開始

```bash
cd ~/work/my-repo
orca-director --task "ログイン画面のバリデーションを追加する"
```

`--task` を付けると、状態ファイルの計画を作るところから始まります。local は計画を作れないため、`--task` の新規開始では選ばれません（`--provider local` を指定すると失敗します）。新規開始は claude か agy で行い、`--provider claude` のように指定してもかまいません。

### 再開

```bash
orca-director
```

状態ファイルに計画があれば、使えるプロバイダの先頭（既定の順は claude、agy、local）で「orca 再開」として起動します。`orca-director status` で、利用可否と状態を確認できます。

### 交代（枠切れ時）

指示役の利用枠が尽きたら、その旨を記録して別のプロバイダで再開します。

```bash
orca-director exhausted claude 5h && orca-director
```

期間は `30m` / `5h` / `7d` で指定します（既定は 5h）。枠が戻ったら `orca-director restore claude` で記録を消します。

## 構成

- `policy/` — 常駐方針の正本です
  - `core.md`（共通）、`claude.md`（Claude 固有）、`agy.md`（agy 固有。worker のモデル対応表を含みます）
- `scripts/` — セットアップとプロバイダの起動スクリプト
  - `setup-windows.ps1`（Windows 側）、`setup-wsl.sh`（WSL 側）、`setup-oracle.sh`（Oracle 側）、`install-agents.sh`（CLI 導入、共通）
  - `deploy-machine.sh`（マシン単位の配置。CLI の導入、方針、subagent、コマンド、opencode 定義、Claude と agy のフック、orca-sync の許可）
  - `orca-sync.sh`（状態ファイルの同期と着任。`~/.local/bin/orca-sync` に配置されます）
  - `orca-sync-hook.sh`（Claude と agy のフックから orca-sync を呼ぶ入口。`~/.local/bin/orca-sync-hook` に配置されます）
  - `try-orca.sh`（使い捨ての試験用リポジトリで動作を確認する補助。手順は `docs/try-orca.md`）
  - `setup-magnitude.sh`（ローカル LLM の設定）
  - `orca-director.sh`（指示役の入口。`~/.local/bin/orca-director` に配置されます）
  - `loop-director.sh`（ローカル指示役のループ制御。`~/.local/bin/loop-director` に配置されます）
  - `verify.sh`（導入状態の確認）
  - ログインと Orca の GUI 設定は対話操作のためスクリプト対象外で、手順書にチェックリストとして残しています
- `docs/` — 手順書
  - `setup-windows.md`（Windows ローカル）、`setup-oracle.md`（Oracle Cloud への移行）
  - `session-setup.md`（worktree 作成時に自動実行されるセッション用セットアップの規約）
  - `local-director.md`（ローカル指示役の構成と手順）
- `templates/` — テンプレート類
  - `setup-session.sh`（セッション用セットアップの雛形）、`handoff.md`（状態ファイルの雛形）、`verify-prompt.md`（セットアップが効いているかを確認するプロンプト）
  - `agents/`（opencode 用の director-local、judge）、`opencode.json`（opencode の設定の正本）
  - worker への指示文（`worker-*.md`）は呼び出し用に整形したもので、本文の正本は claude-agents の `.claude/agents/` です
