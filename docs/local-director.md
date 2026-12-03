# ローカル指示役フォールバック（Ollama + opencode）

Claude Pro と agy の両方の利用枠が使えない場合の予備として、ローカルモデルで指示役を回すための構成です。前提として、進めるべき計画は既にあるものとし、ローカル指示役は計画に沿って指示を出し、worker の報告を受け入れ条件と照合する役割に限ります。計画の策定と設計判断は範囲外です。

## 構成

| 役割 | 実体 | モデル | 文脈長 |
| --- | --- | --- | --- |
| 指示役（常時） | opencode の director-local エージェント | director-9b（Qwen3.5 9B） | 32768 |
| 判定（必要な場合のみ） | opencode の judge subagent | judge-14b（Qwen3 14B） | 16384 |

- ハーネスは opencode に統一します（導入済みの版は 1.19.6 で、この構成は v1 形式で書いています）
- judge は、セッション自体のモデル切替ではなく、director-local から呼び出す subagent としてのみ使います。subagent は新しい文脈で動き、渡した材料だけで判定する形になるため、16384 の上限と整合します
- 使うモデルはこの2つのみです。provider の設定に他のモデルは登録しません

## Ollama 側の設定（文脈長はモデルごとに固定）

文脈長はサーバー全体の環境変数ではなく、Modelfile でモデルごとに固定します。Modelfile の置き場所とファイル名は任意です。

```
mkdir -p ~/.config/ollama/modelfiles
printf 'FROM qwen3.5:9b\nPARAMETER num_ctx 32768\n' > ~/.config/ollama/modelfiles/director-9b
printf 'FROM qwen3:14b\nPARAMETER num_ctx 16384\n' > ~/.config/ollama/modelfiles/judge-14b
ollama create director-9b -f ~/.config/ollama/modelfiles/director-9b
ollama create judge-14b -f ~/.config/ollama/modelfiles/judge-14b
```

作成後の Modelfile は実行時に参照されません。再作成と変更時の控えとして保管します。

## opencode 側の設定

- 設定の正本は `templates/opencode.json` です。provider（ollama、OpenAI 互換エンドポイント）、既定モデル（`ollama/director-9b`）、`default_agent`（director-local）、組み込みエージェントの無効化（`agent` の plan / general / explore を disable）、compaction（自動圧縮と古いツール出力の削除。reserved は 4096）を含みます
- エージェント定義は `templates/agents/director-local.md`（primary）と `templates/agents/judge.md`（subagent）で、配置先は `~/.config/opencode/agents/` です

### 制限の考え方

「judge 以外は使わない」は、プロンプトではなく権限設定で担保します。プロンプト（エージェント定義の本文）は判断の根拠であり、強制力は権限側が持ちます。

- director-local の `task` 権限は、judge のみ許可し、それ以外を deny にしています。director-local が呼び出せる subagent は judge だけです
- judge は `edit` / `bash` / `task` をすべて deny とし、渡された材料だけで判定します
- 組み込みの plan / general / explore は、opencode.json の `agent` で disable にします
- provider に登録するモデルは director-9b と judge-14b の2つのみです

### 既存の opencode.json がある場合

ファイル自体は上書きしません。次の3項目を既存のファイルへ追加します。

```json
"default_agent": "director-local",
"compaction": { "auto": true, "prune": true, "reserved": 4096 },
"agent": {
  "plan": { "disable": true },
  "general": { "disable": true },
  "explore": { "disable": true }
}
```

追加後に opencode を再起動し、director-local でセッションが始まることを確認します。`default_agent` が効いていない場合は、起動時に `opencode --agent director-local` と指定します。

## 配置

マシン単位の配置は `scripts/deploy-opencode-agents.sh` で行います（環境ごとに1回）。

```
curl -fsSL https://raw.githubusercontent.com/shiki-01/orca-setup/main/scripts/deploy-opencode-agents.sh | bash
```

いずれのファイルも、無ければ用意し、あれば触りません。セッション用セットアップ（`templates/setup-session.sh`）への組み込みは未実施で、現時点ではこのスクリプトで配置します。

## 運用

- セッションは director-local（director-9b）で開始します
- worker の報告は受け入れ条件と照合し、判断が割れる場合のみ judge を呼びます。judge へ渡すのは、対象の報告と受け入れ条件だけです
- セッションの再開は `opencode -c`（直近のセッション）または `opencode session list` で ID を確認して `opencode -s <ID>` です
- 進捗と残件は引き継ぎメモに残し、Claude または agy の復帰時に、そのメモと差分から合流します

## 確認手順

1. `ollama list` に director-9b と judge-14b がある
2. 各モデルを読み込んだ状態の `ollama ps` で、CONTEXT が director-9b は 32768、judge-14b は 16384 である
3. opencode のモデル選択に Director Qwen3.5 9B と Judge Qwen3 14B が出る
4. opencode のセッションが director-local で始まる
5. エージェントの切り替え一覧に plan が出ない
