# ローカル指示役（Ollama + opencode）

Claude と agy の両方の利用枠が使えない場合の予備として、ローカルモデルで指示役を回すための構成です。前提として、進めるべき計画は既にあるものとします。ローカル指示役は、その計画のステップを順に実行し、受け入れ条件と照合する役割に限ります。計画の策定と設計判断は範囲外です（段階 B）。

## 構成

モデルは1つ（`local-9b`、元は Qwen3.5 9B）だけを使い、指示役と judge で共用します。

| 役割 | 実体 | モデル | 文脈長 |
| --- | --- | --- | --- |
| 指示役（常時） | opencode の director-local エージェント（primary） | local-9b | 24576 |
| 判定（必要な場合のみ） | opencode の judge サブエージェント（subagent） | local-9b | 24576 |

- 対象は RTX 3060 Ti（VRAM 8GB）級です。14B 級は重みだけで 8GB を超え、指示役と judge の切り替えのたびに読み込み直しが発生するため使いません
- VRAM の都合で worker は並列に動かせません。local の指示役は、ステップを1つずつ自分で実行します
- ハーネスは opencode に統一します

## 起動

`orca-director` の入口から起動します。

```bash
orca-director --provider local
```

`orca-director` の `--provider local` で起動すると、状態ファイル `.orca/handoff.md` を対象に `loop-director` が呼ばれます。`loop-director` は、状態行が `complete` か `needs_human` になるまで、次の手順を繰り返します。

1. opencode を **毎回新しいセッション**で起動する。会話を継ぎ足すと、毎回埋め込む状態ファイルが文脈に積み重なり、小さい文脈がすぐ埋まるためです。状態はすべて状態ファイルが持ちます
2. モデルが最終回答の末尾に報告した行を、スクリプトが状態ファイルへ反映する

モデルは状態ファイルを直接編集しません。報告は次の3種類の行で行い、反映はスクリプトが行います。

| 行 | 反映 |
| --- | --- |
| `DONE: S3` | ステップ S3 を完了（`[ ]` を `[x]` に）する |
| `NOTE: <1行>` | 履歴へ追記する |
| `STATUS: in_progress / complete / needs_human` | 状態行を更新する |

停止条件は次のとおりです。

- `complete`: 正常終了（終了コード 0）
- `needs_human`: 計画にない判断に当たった。「未決の判断」を確認し、解決するか claude / agy で再開する（終了コード 3）
- 無進捗が3回続いた（終了コード 2）
- 反復上限（既定 20 回）に到達した（終了コード 4）

## Ollama の設定

`scripts/setup-ollama.sh` で行います（マシン単位、1回）。主な内容は次のとおりです。

- サーバーの環境変数を設定する（systemd 管理の場合は drop-in で設定し、再起動します）
  - `OLLAMA_FLASH_ATTENTION=1` と `OLLAMA_KV_CACHE_TYPE=q8_0`: 文脈のメモリをおよそ半分にする
  - `OLLAMA_MAX_LOADED_MODELS=1`、`OLLAMA_NUM_PARALLEL=1`: VRAM の取り合いを防ぐ
  - `OLLAMA_KEEP_ALIVE=30m`: 読み込み直しを減らす
- `local-9b` を作成する。文脈長はモデルに固定する（Modelfile の `num_ctx`）
- WSL の場合は、割り当てメモリを確認する（11GB 未満なら `.wslconfig` の設定（`memory=12GB`）を案内します）

環境変数は次で変えられます。

- `ORCA_LOCAL_BASE`: 元モデル（既定: `qwen3.5:9b`）
- `ORCA_LOCAL_CTX`: 文脈長（既定: `24576`）

## opencode 側の設定

- 設定の正本は `templates/opencode.json` です。provider（ollama、OpenAI 互換エンドポイント）、既定モデル（`ollama/local-9b`）、`default_agent`（director-local）、組み込みエージェントの無効化（plan / general / explore を disable）、compaction（自動圧縮と古いツール出力の削除。reserved は 4096）を含みます
- エージェント定義は `templates/agents/director-local.md`（primary）と `templates/agents/judge.md`（subagent）です
- 配置は `scripts/deploy-machine.sh` が行います（エージェント定義は `~/.config/opencode/agents/` へ上書き、`opencode.json` は無ければ配置、あればモデル設定だけ差し替え）

### 制限の考え方

「judge 以外は呼ばない」は、プロンプトではなく権限設定で担保します。プロンプト（エージェント定義の本文）は判断の根拠であり、強制力は権限側が持ちます。

- director-local の `task` 権限は、judge のみ許可し、それ以外を deny にしています
- judge は `edit` / `bash` / `task` をすべて deny とし、渡された材料だけで判定します
- 組み込みの plan / general / explore は、`opencode.json` の `agent` で disable にします

## 段階 B の範囲

- 既存の計画のステップ実行と、受け入れ条件との照合のみを行います
- 計画にない判断（設計、計画の変更）が必要になったら、「未決の判断」に積み、`STATUS: needs_human` で止めます
- push、マージ、本番反映は行いません

## 旧構成からの移行

以前の構成（director-9b、judge-14b の2モデル）は廃止しました。`setup-ollama.sh` を実行すると、旧モデルが残っている場合に案内が出ます。不要であれば次で削除してください。

```bash
ollama rm director-9b judge-14b
```

## 確認手順

1. `ollama list` に `local-9b` がある
2. `ollama ps` で、local-9b を読み込んだ状態の PROCESSOR が `100% GPU` である
   - `setup-ollama.sh` は既定で、元モデルから画像認識用の部分を外した文字専用モデルを作ります。VRAM 8GB では Windows の画面表示に約 1.3GB を取られるため、画像認識付きの qwen3.5:9b（約 6.5GB）は収まらず、文字専用（約 5.7GB）で文脈長 24576 のまま `100% GPU` になることを確認しています。画像認識付きで作る場合は `ORCA_LOCAL_TEXT_ONLY=0` を付けます
   - qwen3.5 は文脈長を下げても使用量がほとんど減りません。`100% GPU` にならない場合は、文脈長よりも先に、他に VRAM を使っているもの（ブラウザのハードウェアアクセラレーション等）を確認してください
   - `100% GPU` でない場合は、CPU と GPU の分割が起きています。`ORCA_LOCAL_CTX` を下げて `setup-ollama.sh` を再実行してください（例: `ORCA_LOCAL_CTX=16384 bash scripts/setup-ollama.sh`）
   - setup-ollama.sh は `~/.config/opencode/opencode.json` の `limit.context` も同じ値に合わせます（jq が必要）。deploy-machine.sh を再実行しても、この値は保持されます
3. opencode のモデル選択に `Local Qwen3.5 9B` が出る
4. opencode のセッションが director-local で始まる
5. エージェントの切り替え一覧に plan が出ない
6. `orca-director status` で、local が「利用可能」に含まれる（Ollama 未起動の場合は含まれません）
