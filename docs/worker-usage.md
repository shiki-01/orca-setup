# worker の呼び出し方法

## 振り分けの基準

| 行き先 | 基準 |
| --- | --- |
| agy worker | 独立して進められる作業、量のある作業、並列化したい作業 |
| subagent | 親（Claude）の作業文脈に密着した、その場で終わる短い確認（チェック実行、軽い探索） |
| 親が自分で判断する | 計画、設計判断、差分レビュー、取り込み判断 |

## 呼び出し手順

1. 親（Claude Sonnet）がタスクを分解し、役割を決める
2. `templates/` から役割のテンプレートを選び、プレースホルダ（対象リポジトリ、タスク内容、受け入れ条件、参照資料）を埋める
3. 下記の対応表でモデルを指定し、agy worker を worktree で起動して指示文を渡す
   - Orca では Quick Commands の agent-prompt presets から選ぶ形でもよい（正本は claude-agents）
4. worker の報告を受け、親が差分レビューと取り込み判断を行う
5. 設計判断が必要になった作業は worker に続けさせず、親へ戻す

worker は独立したセッションのため、コンテキストは自動では共有されません。必要な情報は指示文に含めることが前提です。

## 役割と agy のモデルの対応表

| 役割 | agy のモデル | 備考 |
| --- | --- | --- |
| 計画・タスク分解（worker 側で計画が要る場合） | Gemini 4 Neon / Orchestrator | Orchestrator は計画 Neon + 実装 Hydrogen の分担実行 |
| 実装の下書き | Claude Sonnet 5.5 (Thinking) | コーディングの質が要る実装 |
| 定型作業・量産（置換、テスト追加、要約） | Gemini 4 Hydrogen（Medium、機械的なものは Low） | 最速・最安の層 |
| 調査の下調べ | Gemini 4 Hydrogen / Claude Sonnet 5.5 | 対象の性質で選ぶ |
| レビュー（agy 単体運用時、難所の第二意見） | Gemini 4 Carbon / Claude Opus 5.5 (Thinking) | 実装したモデルとは別のモデルを使う |
| 難所の判断（agy 単体運用時） | Gemini 4 Carbon（High）/ Claude Opus 5.5 | 消費が大きいため対象を絞る |

思考レベルの基準：Medium を基本とし、曖昧さのある実装だけ High に上げます。Extra は消費が跳ねるため常用しません。

## クォータの前提

- agy のクォータは Gemini 系と Claude 系で別枠です。両方の枠へ分散させます
- Google AI Pro では5時間ごとの枠があるため、作業を1日に分散させる方が回ります
- 上位モデルでの長時間の自律実行は枠を一気に消費します。自律実行は Orchestrator までを上限とします
- 残量は agy の `/usage` で確認します

## agy 単体運用（Claude Pro の週間枠が逼迫・到達した場合）

Claude が使えない間は、**Gemini 4 Neon が指示役を代行し、メインを回します**。切り替え時は `templates/director-neon.md` の指示文を Neon に渡します（Quick Commands のプリセットに登録しておく想定です）。この指示文には、タスク分解と worker への振り分け、レビューを実装と別モデルに依頼すること、設計判断を保留して引き継ぎメモに残すことが含まれます。

- 計画・指揮は Neon（計画を伴う場合は Orchestrator）、実装は Sonnet 5.5 と Hydrogen、レビューは実装と別モデル（Carbon / Opus 5.5）が担います
- agy 内の Claude 系モデルは Claude Pro とは別枠のため、Claude Pro が上限でも使用できます
- 進めてよい範囲：下書き PR の作成、CI 失敗の切り分け、調査、テスト追加、定型的な修正
- Claude の復帰まで止める範囲：設計判断が要る変更、本番への反映や push の判断
- 作業は worktree 単位で区切り、進捗と残件を引き継ぎメモとしてファイルに残します。Claude の復帰時に差分レビューと取り込み判断を再開します
