# orca-setup

Orca をメインの開発環境として運用するための、セットアップ手順と運用方針をまとめたリポジトリです。
役割定義（エージェントへの指示文）の正本は [claude-agents](https://github.com/shiki-01/claude-agents) 側にあり、このリポジトリは「環境の作り方」と「Orca での回し方」を扱います。

## 運用の基本形

指示役（計画を持ち、worker に作業を振り分ける役）は、Claude、agy、ローカル（opencode）のどれでもなれます。使えるプロバイダの中から、`orca-director` が選んで起動します。

| 指示役 | 権限 | できること |
| --- | --- | --- |
| claude（Sonnet、判断が難しい場面は Opus） | 段階 A | 計画の作成と変更、設計判断、差分レビュー、取り込み判断 |
| agy（Gemini 4 Neon など） | 段階 A | 同上 |
| local（Ollama の local-9b + opencode） | 段階 B | 既存の計画のステップ実行と、受け入れ条件との照合のみ |

- 役割の Bot 化は行いません。
- 担い手は次の2種です。worker の詳細な使い分けと agy のモデル対応は `policy/` の方針に書いています
  - agy worker: 実作業全般（独立した作業、量のある作業、並列化したい作業）
  - Claude の subagent: 軽微な確認や短い探索
- 常駐方針は `policy/core.md`（共通）に、`policy/claude.md`（Claude 用）または `policy/agy.md`（agy 用）を組み合わせて配置されます。配置は `scripts/deploy-machine.sh` が行います
- 状態は、リポジトリ直下の `.orca/handoff.md` に1つだけ持ちます（git 管理外）。指示役が交代しても、この状態ファイルから引き継ぎます

## 環境

- 現在は Windows ローカル（GALLERIA）で運用しています。
- 将来は Oracle Cloud の `instance-orca` へ移行します。運用方法は環境に依存しないため、移行後も手順と方針はそのまま使います。

## 典型的な使い方

Orca のセッション内では、次の1行で指示役として始まります。

- `orca 開始: <依頼>` … 新しい計画を立てて始める
- `orca 再開` … 状態ファイルから再開する

ターミナルからは `orca-director` を使います。

### 新規開始

```bash
cd ~/work/my-repo
orca-director --task "ログイン画面のバリデーションを追加する"
```

`--task` を付けると、状態ファイルの計画を作るところから始まります。local は計画を作れないため、`--task` では起動できません。新規開始は claude か agy で行い、`--provider claude` のように指定してください（`--provider` を省略すると、使えるプロバイダの先頭が選ばれるため、local になると失敗します）。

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
  - `deploy-machine.sh`（マシン単位の配置。方針、subagent、コマンド、opencode 定義）
  - `setup-ollama.sh`（ローカル LLM の設定）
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
