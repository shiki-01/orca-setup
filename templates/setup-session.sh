#!/usr/bin/env bash
# セッション用セットアップの雛形
# 配置先: 各リポジトリの .orca/setup.sh
# Orca のリポジトリ設定には "bash .orca/setup.sh" の呼び出しだけを登録する。
# 規約は orca-setup の docs/session-setup.md を参照。
# 使うスタックのブロックだけを有効化すること。
set -euo pipefail

cd "$(dirname "$0")/.."

# --- Node (bun) ---
# bun install --frozen-lockfile
# [ -f .env ] || cp .env.example .env
# bun run codegen

# --- Node (pnpm) ---
# pnpm install --frozen-lockfile

# --- Go ---
# go mod download

# --- Rust ---
# cargo fetch

# --- Python (uv) ---
# uv sync

echo "[setup] worktree のセットアップが完了しました"
