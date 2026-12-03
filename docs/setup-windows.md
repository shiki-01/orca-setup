# セットアップ手順（Windows ローカル）

対象は Windows 実機（GALLERIA）での Orca ローカル実行です。

## スクリプトで実行する場合

大半の手順は `scripts/` のスクリプトで実行できます。順序は次の通りです。

1. Windows 側で `scripts/setup-windows.ps1` を実行する（Orca の導入確認、SSH 鍵の用意、Windows 側の常駐方針の配置）
2. WSL（Arch）側で `scripts/setup-wsl.sh` を実行する（CLI の導入、マシン単位の配置、sshd の設定）
3. ログイン（agy の Google OAuth、Claude のログイン）を手動で行う
4. ローカル指示役を使う場合は、WSL 側で `scripts/setup-ollama.sh` を実行する（[local-director.md](local-director.md) 参照）
5. `scripts/verify.sh` で導入状態を確認する
6. Orca の GUI 設定（Agent Permissions、既定シェル、Quick Commands の登録）を手動で行う

マシン単位の配置は `scripts/deploy-machine.sh` が行います（`setup-wsl.sh` から呼ばれます）。次の内容を配置します。

- CLI: `claude` と `agy` が無ければ公式インストーラーで導入します。ログインは対話操作のため手動です（`ORCA_NO_INSTALL=1` を付けると導入を省略します）
- 常駐方針: `~/.claude/CLAUDE.md` に `policy/core.md` と `policy/claude.md`、`~/.gemini/GEMINI.md` に `policy/core.md` と `policy/agy.md` を、マーカーブロックとして配置します。ブロック以外の既存の内容は保持され、再実行時はブロックだけが差し替わります
- subagent: `~/.claude/agents/` へ、無いファイルだけを追加します
- コマンド: `orca-director`、`loop-director`、`orca-sync` を `~/.local/bin/` へ配置します
- フックの設定: 状態ファイルを正本へ退避する `orca-sync-hook` を、Claude は `~/.claude/settings.json` の Stop フックに、agy は `~/.gemini/antigravity-cli/hooks.json` と `~/.gemini/config/hooks.json` の Stop / PostInvocation フックに登録します。あわせて Claude に `Bash(orca-sync:*)` の許可を追記します。既存の設定は保持されます（jq が必要です。無い場合は飛ばします）
- agy のフックは、ワークスペースを信頼済みにしないと動かない場合があります。agy の `/hooks` で `orca-sync` が表示されるかを確認してください
- opencode: `~/.config/opencode/` のエージェント定義を上書きし、`opencode.json` のモデル設定を差し替えます

方針を更新した場合は、WSL 側で `scripts/deploy-machine.sh` を再実行してください。Windows ネイティブの CLI 側の方針は、`scripts/setup-windows.ps1` を再実行して更新します。

以下の各節は、手動で実施する場合の詳細と、スクリプトが何をしているかの対応です。

## 1. Orca のインストールと初回設定

1. 公式サイト（onorca.dev/download）からデスクトップ版をインストールする
2. 初回起動時に既存設定の取り込みが提示されたら取り込む
3. **Settings → Agents → Agent Permissions を Manual に変更する**（既定は権限確認を省略する設定のため、最初に変更する）

## 2. エージェント CLI の導入と認証（WSL / Arch Linux 側）

### agy（Antigravity CLI）

1. 公式 install.sh で導入する（`~/.local/bin/agy` に配置される）
2. WSL 側で `agy` を単体起動し、ブラウザの Google OAuth でサインインする（Google AI Pro を契約しているアカウント）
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
2. リポジトリ設定（セッション開始時のスクリプト）に、[session-setup.md](session-setup.md) の起点の1行を登録する
3. Quick Commands に、次の2つのプリセットを登録する（プロジェクトスコープ）
   - `orca 開始: <依頼>`（新しい計画を立てて始める）
   - `orca 再開`（状態ファイルから再開する）

役割ごとの指示文（worker 向け）や、指示役代行用のプリセットは不要です。worker の振り分けは常駐方針（`policy/`）が担います。

## 5. 動作確認チェックリスト

- [ ] Claude と agy が Settings → Agents に表示される
- [ ] Agent Permissions が Manual
- [ ] 既定シェルが WSL（または SSH ホスト方式で WSL に接続できる）
- [ ] `orca-director status` で claude と agy が「利用可能」に含まれる
- [ ] agy の `/usage` で Pro のモデル（Neon、Carbon、Sonnet 5.5、Opus 5.5）が選べる
- [ ] Quick Commands に「orca 開始」「orca 再開」が登録されている
- [ ] 新しい worktree で「orca 再開」を送ると、別 worktree の計画が引き継がれる
- [ ] 試験用の worktree で `orca-director --task "<短い依頼>"` を実行し、指示役が計画を作って `.orca/handoff.md` に書く
- [ ] 上の実行後も `git status` に差分が出ない（`.orca/` が管理外になっている）
