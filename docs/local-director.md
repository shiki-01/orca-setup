# ローカル指示役（Magnitude + opencode）

Claude と agy の両方の利用枠が使えない場合の予備として、ローカルモデルで指示役を回すための構成です。前提として、進めるべき計画は既にあるものとします。ローカル指示役は、その計画のステップを順に実行し、受け入れ条件と照合する役割に限ります。計画の策定と設計判断は範囲外です（段階 B）。

2026-12-10 の検証で、ランタイムは Magnitude、モデルは Qwen3.6-35B-A3B（Unsloth MTP GGUF、UD-Q4_K_XL）に確定しました。llama.cpp は速度で約3分の1〜2分の1、Strata は VRAM 不足で起動不可のため不採用です。旧構成（Ollama + local-9b）は置き換え済みです。

## 構成

モデルは1つ（Qwen3.6-35B-A3B、UD-Q4_K_XL）だけを使い、指示役と judge で共用します。judge は別モデルによる独立判定ではなく、文脈を切り離した再判定として扱います。

| 役割 | 実体 | モデル | 文脈長 |
| --- | --- | --- | --- |
| 指示役（常時） | opencode の director-local エージェント（primary） | Qwen3.6-35B-A3B | 32768 |
| 判定（必要な場合のみ） | opencode の judge サブエージェント（subagent） | Qwen3.6-35B-A3B | 32768 |

- 対象は RTX 3060 Ti（VRAM 8GB）+ RAM 16GB 級です。生成中の使用量は VRAM 7633 MiB / 8192 MiB、RAM used 10Gi / 12Gi（WSL 上限 13GB、swap ほぼ未使用）でした
- VRAM の都合で worker は並列に動かせません。local の指示役は、ステップを1つずつ自分で実行します
- 推論はオフに固定します。推論あり（既定 high）では思考が収束せず、最終回答に到達しない場合があります。固定はモデル定義の `options.extraBody` に `reasoning_effort: "none"` を入れる形で行います（provider 単位の options に書いたカスタム項目は破棄されます）
- 速度の目安は、ページキャッシュが温まった状態で decode 10〜16 tok/s、TTFT 0.2〜1.9 秒です。起動直後やキャッシュが冷えた状態では 6〜12 tok/s 程度まで落ちます
- ハーネスは opencode に統一します（導入済みの版は 1.19.6 で、この構成は v1 形式で書いています。新形式の `providers` / `package` / `settings` / `body` は 1.19.6 では認識されません）

## 起動

`orca-director` の入口から起動します。事前に `magnitude serve` が起動していることが前提です。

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

## Magnitude の設定

`scripts/setup-magnitude.sh` で確認します（マシン単位、1回）。主な内容は次のとおりです。

- Magnitude CLI（CLI-only 版）の有無を確認する。`npm i -g @magnitudedev/cli` は旧コーディングエージェント用の廃止済みパッケージであり、推論エンジンではありません。導入は `curl -fsSL https://magnitude.dev/install.sh | sh` です
- WSL の場合は、割り当てメモリを確認する（13GB 未満なら `.wslconfig` の設定（`memory=13GB`）を案内します）
- `magnitude serve`（ポート 10100）の起動と、ブラウザアプリ（`magnitude app open`、または http://127.0.0.1:10100）でのモデル選択（Qwen3.6-35B-A3B、量子化 UD-Q4_K_XL）を案内します
- モデル ID は `hf:unsloth/Qwen3.6-35B-A3B-MTP-GGUF/Qwen3.6-35B-A3B-UD-Q4_K_XL.gguf` で、`curl http://127.0.0.1:10100/inference/v1/models` で確認できます
- モデルを読み込んだままの常駐は重いため、使う時に `magnitude serve` を起動し、終わったら止めるオンデマンド運用とします。他の GPU 利用とは競合します

## opencode 側の設定

- 設定の正本は `templates/opencode.json` です。provider（magnitude、OpenAI 互換エンドポイント `http://127.0.0.1:10100/inference/v1`）、既定モデル、モデル定義（`tool_call: true`、`reasoning: false`、`limit` は context 32768 / output 8192、推論オフ固定の extraBody）、`default_agent`（director-local）、組み込みエージェントの無効化（plan / general / explore を disable）、compaction（自動圧縮と古いツール出力の削除。reserved は 4096）を含みます
- カスタム provider のモデルは opencode が文脈長を推定できないため、`limit` の明示は必須です。未指定だと汎用既定値で扱われ、32K 文脈に対して圧縮の発動が遅れて溢れる可能性があります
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

以前の構成（Ollama + local-9b、およびそれ以前の director-9b / judge-14b の2モデル）は廃止しました。旧モデルが残っている場合は、不要であれば削除してください。

```bash
ollama rm local-9b director-9b judge-14b
```

## 確認手順

1. `magnitude status` が応答し、`curl http://127.0.0.1:10100/inference/v1/models` に Qwen3.6-35B-A3B のモデル ID がある
2. `opencode models` に `magnitude/hf:unsloth/Qwen3.6-35B-A3B-MTP-GGUF/Qwen3.6-35B-A3B-UD-Q4_K_XL.gguf` が出る
3. opencode のセッションが director-local で始まる
4. エージェントの切り替え一覧に plan が出ない
5. 推論を要する質問を投げ、思考ループに入らず結論が返る（推論オフ固定の実効確認）
6. `orca-director status` で、local が「利用可能」に含まれる（Magnitude 未起動の場合は含まれません）
