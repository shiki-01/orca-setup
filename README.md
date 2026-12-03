# orca-setup

Orca をメインの開発環境として運用するための、セットアップ手順と運用方針をまとめたリポジトリです。
役割定義（エージェントへの指示文）の正本は [claude-agents](https://github.com/shiki-01/claude-agents) 側にあり、このリポジトリは「環境の作り方」と「Orca での回し方」を扱います。

## 運用の基本形

作業は次の3つに振り分けます。判断基準は、作業の独立性と量です。

| 担い手 | 役割 | 向く作業 |
| --- | --- | --- |
| Claude Sonnet（指示役） | 計画、タスク分解、指示文の作成、差分レビュー、取り込み判断。判断が難しい場面では Opus に上がる | 全体の指揮 |
| agy worker | 実作業全般 | 実装の下書き、調査、量のある作業、並列化したい作業 |
| subagent（Haiku 中心） | 軽微な確認 | チェック実行、軽い探索など、worker を開く固定費に見合わない短い作業 |

- worker の構成は Claude と agy の2種のみです。
- 役割の Bot 化は行いません。
- Claude Pro の週間枠が逼迫・到達した場合は、agy 単体運用に切り替えます（`docs/worker-usage.md` の「agy 単体運用」参照）。
- この運用方針は `policy/director.md` を正本とし、セットアップ時に各 CLI の常駐ファイル（Claude Code の `~/.claude/CLAUDE.md`、agy の `~/.gemini/GEMINI.md`）へ配置されます。新規セッションは、Sonnet でも Neon でも、開始時点で方針を認識した状態になります。

## 環境

- 現在は Windows ローカル（GALLERIA）で運用しています。
- 将来は Oracle Cloud の `instance-orca` へ移行します。運用方法は環境に依存しないため、移行後も手順と方針はそのまま使います。

## 構成

- `policy/` — 常駐方針の正本。`director.md` が指示役と worker の使い分けを定めます。読み手が Claude か agy かで役割が切り替わるよう、条件分岐の形で書かれています
- `scripts/` — セットアップスクリプト。`setup-windows.ps1`（Windows 側）、`setup-wsl.sh`（WSL 側）、`setup-oracle.sh`（Oracle 側）、`install-agents.sh`（CLI 導入、共通）、`deploy-policy.sh`（常駐方針の配置）、`deploy-opencode-agents.sh`（opencode のエージェント定義と設定の配置）、`verify.sh`（導入状態の確認）。ログインと Orca の GUI 設定は対話操作のためスクリプト対象外で、手順書にチェックリストとして残しています
- `docs/setup-windows.md` — Windows ローカルでのセットアップ手順
- `docs/setup-oracle.md` — Oracle Cloud への移行手順
- `docs/worker-usage.md` — worker の呼び出し方法、役割と agy のモデルの対応表、agy 単体運用の方針
- `docs/session-setup.md` — worktree 作成時に自動実行される、エージェント側のセッション用セットアップの規約
- `docs/local-director.md` — ローカルモデルによる指示役フォールバック（Ollama + opencode）の構成と手順
- `templates/` — worker への指示文テンプレート（役割ごと）。本文の正本は claude-agents の `.claude/agents/` で、ここには呼び出し用に整形したものを置きます。`director-neon.md` は指示役代行の詳細手順で、代行の発動条件自体は `policy/director.md` 側に含まれます。`setup-session.sh` はセッション用セットアップの雛形、`verify-prompt.md` はセットアップが効いているかをセッション側の AI に確認させるための検証用プロンプトです。`agents/` は opencode 用のエージェント定義（director-local、judge）で、`opencode.json` はその設定の正本です
