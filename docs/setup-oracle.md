# 移行手順（Oracle Cloud）

Windows ローカルで確立した運用を、Oracle Cloud の Orca Server へ移行する手順です。
運用方針、worker の呼び出し方法、モデル対応表は環境に依存しないため変更しません。変わるのは配置と接続だけです。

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

基本パッケージ、Tailscale、エージェント CLI の導入は `scripts/setup-oracle.sh` で実行できます。ログイン、Orca Cloud へのサインイン、Orca Server の設定は対話操作のため手動です。完了後は `scripts/verify.sh` で導入状態を確認します。

### 1. インスタンスの初期設定

1. Tailscale を導入し、自分の tailnet へ参加させる
2. SSH 接続は Tailscale 経由のみとする

### 2. エージェント CLI の導入とログイン

1. Claude Code と agy を導入する（導入方法は `setup-windows.md` の手順2と同一。配置先は Linux ネイティブのホーム以下）
2. 各 CLI を単体起動し、ログインを完了させる
   - agy は Google OAuth（kishintorii@gmail.com）
   - Claude は Claude Pro のアカウント
3. Orca Cloud（Relay）へサインインする。イベントトリガーを使う場合に必要で、アカウントはアプリ側のサインイン時に作成される

### 3. Orca Server の配置

1. Orca Server をインスタンス上で起動する
2. クライアント（Windows 側 Orca）から Tailscale 経由で接続できることを確認する
3. Agent Permissions を Manual に設定する

### 4. 設定の移植チェックリスト

Windows ローカルからそのまま持ち込むもの：

- [ ] Quick Commands の agent-prompt presets（役割ごとの指示文。正本は claude-agents）
- [ ] 対象リポジトリの登録
- [ ] 既定シェルの方針（移行先は Linux ネイティブのため、WSL 前提の設定は不要になる）

### 5. 移行後の確認

- [ ] Claude と agy が worker として起動できる
- [ ] agy の `/usage` で Pro のモデルが選べる
- [ ] 試験用の worktree で agy worker に短いタスクを実行させて差分が返る
- [ ] Windows ローカル側の運用と並行できる期間を置き、問題がなければ移行先をメインにする
