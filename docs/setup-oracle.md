# 移行手順（Oracle Cloud）

Windows ローカルで確立した運用を、Oracle Cloud の Orca Server へ移行する手順です。
運用方針（`policy/`）、セッション用セットアップ、状態ファイルの扱いは環境に依存しないため変更しません。変わるのは配置と接続だけです。

## 移行先の仕様（確定済み）

- インスタンス名：`instance-orca`
- シェイプ：VM.Standard.A1.Flex 2 OCPU / 12GB（Always Free の A1 枠の全量）
- イメージ：Ubuntu 24.04 Minimal aarch64
- ブートボリューム：120GB
- ネットワーク：新規 VCN `vcn-orca`、接続は Tailscale 経由のみ
- 既存の `instance-moodle`（aitapp relay 等）には触れない
- Oracle は課金せず Free Tier のまま

現状：インスタンス作成は容量不足のため未完了で、毎日 9:00 にコンソールから作成を試行しています。作成でき次第、以下の手順に進みます。

## 手順

基本パッケージ、Tailscale、エージェント CLI の導入、マシン単位の配置は `scripts/setup-oracle.sh` で実行できます（内部で `scripts/deploy-machine.sh` を呼びます）。ログイン、Orca Cloud へのサインイン、Orca Server の設定は対話操作のため手動です。完了後は `scripts/verify.sh` で導入状態を確認します。

`deploy-machine.sh` は、`claude` と `agy` が無ければ公式インストーラーで導入し、`orca-sync` を `~/.local/bin/` へ配置します。また `~/.claude/settings.json` に、応答ごとに状態ファイルを正本へ退避する Stop フックと `Bash(orca-sync:*)` の許可を、agy の `~/.gemini/antigravity-cli/hooks.json` と `~/.gemini/config/hooks.json` に Stop / PostInvocation フックを追記します（既存の設定は保持されます。jq が必要です）。CLI の導入を省略する場合は `ORCA_NO_INSTALL=1` を付けます。

### 1. インスタンスの初期設定

1. Tailscale を導入し、自分の tailnet へ参加させる
2. SSH 接続は Tailscale 経由のみとする

### 2. エージェント CLI の導入とログイン

1. Claude Code と agy を導入する（導入方法は `setup-windows.md` の手順2と同一。配置先は Linux ネイティブのホーム以下）
2. 各 CLI を単体起動し、ログインを完了させる
   - agy は Google OAuth でログインする
   - Claude は Claude Pro のアカウントでログインする
3. Orca Cloud（Relay）へサインインする。イベントトリガーを使う場合に必要で、アカウントはアプリ側のサインイン時に作成される

### 3. Orca Server の配置

1. Orca Server をインスタンス上で起動する
2. クライアント（Windows 側 Orca）から Tailscale 経由で接続できることを確認する
3. Agent Permissions を Manual に設定する
4. Quick Commands に「orca 開始: <依頼>」「orca 再開」を登録する（プロジェクトスコープ）

### 4. 設定の移植チェックリスト

Windows ローカルからそのまま持ち込むもの：

- [ ] Quick Commands のプリセット（「orca 開始」「orca 再開」の2つ）
- [ ] 対象リポジトリの登録
- [ ] リポジトリ設定の起点の1行（[session-setup.md](session-setup.md) 参照）
- [ ] 既定シェルの方針（移行先は Linux ネイティブのため、WSL 前提の設定は不要になる）

### 5. 移行後の確認

- [ ] Claude と agy が起動できる
- [ ] `orca-director status` で claude と agy が「利用可能」に含まれる
- [ ] agy の `/usage` で Pro のモデルが選べる
- [ ] 試験用の worktree で `orca-director --task "<短い依頼>"` を実行し、指示役が計画を作って `.orca/handoff.md` に書く
- [ ] 新しい worktree で「orca 再開」を送ると、別 worktree の計画が引き継がれる
- [ ] Windows ローカル側の運用と並行できる期間を置き、問題がなければ移行先をメインにする
