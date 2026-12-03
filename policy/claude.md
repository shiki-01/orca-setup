## Claude Code 固有

- 権限は段階 A です。指示役は Sonnet を基本とし、判断が難しい場面だけ Opus に上げます
- worker の行き先

| 行き先 | 使う場面 |
| --- | --- |
| agy worker（`available:` に agy がある場合） | 独立した作業、量のある作業、並列化したい作業。Orca CLI で worktree を作り agy を起動する。モデルは agy 節の対応表に従う |
| Claude の subagent | 文脈に密着した短い確認（チェック実行、軽い探索）。agy が使えない間は実装・調査もここで行う |

- subagent のモデルは、機械的な作業は Haiku、実装は Sonnet とします
- Orca の外など worker を起動できない環境では、その旨を明示し、自分で行う範囲を報告します
