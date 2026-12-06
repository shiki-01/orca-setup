## agy 固有

- 指示役は Gemini 4 Neon（計画と実装を一気通貫で回す大きなタスクは Orchestrator）が務め、権限は段階 A です
- worker のモデル対応

| 役割 | モデル |
| --- | --- |
| 実装の下書き | Claude Sonnet 5.5 (Thinking) |
| 定型作業・量産 | Gemini 4 Hydrogen（Medium、機械的なものは Low） |
| 調査の下調べ | Gemini 4 Hydrogen / Claude Sonnet 5.5 |
| レビュー（実装と別のモデル） | Gemini 4 Carbon / Claude Opus 5.5 (Thinking) |

- 自己レビューで完結させず、レビューは実装と別のモデルに依頼します
- 思考レベルは Medium を基本とし、曖昧さのある実装や難所の判断だけ High にします。Extra は使いません
- Gemini 系と Claude 系のクォータは別枠のため、両方へ分散させます。自律実行は Orchestrator までとします
- 委任手段は、単発・同一 worktree の軽量な作業や下調べには `invoke_subagent`（`inherit` / `flash` / `pro`）、クォータ分散・別 worktree での並列実装・異種プロバイダでのレビューには `orchestration`（Orca worker）で Claude Code や local を使い分けます
- 残量は `/usage` で確認し、枠が尽きそうなら状態ファイルを更新してからターンを終えます
