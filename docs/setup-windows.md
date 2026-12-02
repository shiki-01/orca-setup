# セットアップ手順（Windows ローカル）

対象は Windows 実機（GALLERIA）での Orca ローカル実行です。

## スクリプトで実行する場合

大半の手順は `scripts/` のスクリプトで実行できます。順序は次の通りです。

1. Windows 側で `scripts/setup-windows.ps1` を実行する（Orca の導入確認と SSH 鍵の用意）
2. WSL（Arch）側で `scripts/setup-wsl.sh` を実行する（CLI の導入、常駐方針の配置、sshd の設定）
3. ログイン（agy の Google OAuth、Claude のログイン）を手動で行う
4. `scripts/verify.sh` で導入状態を確認する
5. Orca の GUI 設定（Agent Permissions、既定シェル、プリセット登録）を手動で行う

常駐方針（`policy/director.md`）は、setup スクリプトが各 CLI のグローバルファイル（`~/.claude/CLAUDE.md` と `~/.gemini/GEMINI.md`）へマーカーブロックとして配置します。既存の内容は保持され、再実行時はブロックだけが差し替わります。方針を更新した場合は `scripts/deploy-policy.sh` を再実行してください。

以下の各節は、手動で実施する場合の詳細と、スクリプトが何をしているかの対応です。

## 1. Orca のインストールと初回設定

1. 公式サイト（onorca.dev/download）からデスクトップ版をインストールする
2. 初回起動時に既存設定の取り込みが提示されたら取り込む
3. **Settings → Agents → Agent Permissions を Manual に変更する**（既定は権限確認を省略する設定のため、最初に変更する）

## 2. エージェント CLI の導入と認証（WSL / Arch Linux 側）

### agy（Antigravity CLI）

1. 公式 install.sh で導入する（`~/.local/bin/agy` に配置される）
2. WSL 側で `agy` を単体起動し、ブラウザの Google OAuth でサインインする（アカウントは kishintorii@gmail.com、Google AI Pro 学割を契約済み）
   - ブラウザが自動で開かない場合は、ターミナルに表示される認証 URL を Windows 側のブラウザで開き、コードをターミナルへ貼る
   - 再ログインは `/logout` → `/login` で行う
3. `/usage` でプラン表示とモデル一覧を確認する（Pro のモデルが解放されていること）

### Claude

1. Claude Code を導入し、Claude Pro のアカウントでログインする
2. WSL 側で単体起動して認証が完了していることを確認する

## 3. Orca 側の確認

1. Orca を再起動し、Settings → Agents で Claude と agy が検出されていることを確認する
2. Agent Permissions が Manual であることを確認する
3. 既定シェルを WSL に設定する（PowerShell は Windows ネイティブ専用の作業にのみ使う）

### 既定シェルに WSL が出ない場合

原因は `wsl.exe --status` の検出失敗です。次の順で対処します。

1. Arch を起動した状態で Orca を再起動する
2. 解消しない場合は、リポジトリを `\\wsl.localhost\<distro>\home\<user>\<repo>` のパスで追加する（WSL リポジトリとして認識される。ファイル読み取りは 9P 経由で遅め）
3. 安定策は SSH ホスト方式です。Arch に openssh を導入し、sshd を Port 2222 で起動（`PasswordAuthentication no`）、Windows 側の ed25519 鍵を Arch の authorized_keys へ登録し、`/etc/wsl.conf` に systemd=true を設定したうえで、Orca へ SSH ホスト（localhost:2222）として登録する

## 4. リポジトリ登録とプリセット

1. 対象リポジトリを Add Repo で登録する
2. `docs/worker-usage.md` のモデル対応表に従い、役割ごとの指示文を Quick Commands の agent-prompt presets に登録する（プロジェクトスコープ）。あわせて、指示役代行の `templates/director-neon.md` もプリセットに登録する（agy 単体運用への切り替え用）
3. 指示文の正本は claude-agents の `.claude/agents/` とし、プリセットはそのコピーとして扱う。更新時は正本から貼り直す

## 5. 動作確認チェックリスト

- [ ] Claude と agy が Settings → Agents に表示される
- [ ] Agent Permissions が Manual
- [ ] 既定シェルが WSL（または SSH ホスト方式で WSL に接続できる）
- [ ] agy の `/usage` で Pro のモデル（Neon、Carbon、Sonnet 5.5、Opus 5.5）が選べる
- [ ] 試験用の worktree を作成し、agy worker に短いタスクを実行させて差分が返る
