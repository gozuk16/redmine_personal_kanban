# TODO

## フェーズ0: 設計（ブランチ `design/initial`）
- [x] git init（設計用ブランチ `design/initial` で開始）
- [x] 設計メモ草案 `docs/superpowers/specs/2026-12-09-personal-kanban-design.md`
- [x] ユーザーへの質問（Q1〜Q9）に回答をもらう（Q4 はプロジェクトごと、他は推奨案）
- [x] Q4 に合わせて設計メモを第2版に改訂（ボードとプロジェクト階層、並び順をボード単位に）
- [x] 追加の質問 U1・U2 に回答をもらい（どちらも推奨案）、設計メモを確定版にする
- [x] 設計メモの点検（サブエージェントによる builder check）。指摘2件: 既定の絞り込み（U3 としてユーザーに質問）、6.0 の扱い（6.x の最新でよいと指示済み）
- [x] 未確認点をソースで確認（子孫プロジェクトを常に含める方法、6.x の JS/CSS の読み込み方）
- [x] 実装計画の草案 `docs/superpowers/plans/2026-12-10-personal-kanban.md`（ブランチ `docs/implementation-plan`）
- [x] docs/implementation-plan の push と PR #2 作成、サブエージェントのレビュー指摘（10件、いずれも軽微）を反映
- [x] PR #2 のマージ（マージコミット a7c8518）
- [x] U3 の回答（既定「すべて」+ 終了済みは表示範囲で絞る。既定は直近 7 日。週の始まりを設定可）を受けて設計メモと実装計画を確定
- [x] 追加回答（表示範囲は「直近 N 日」と「今週」、週の始まりはボードごと、「今週と先週」は不要）を反映
- [x] GitHub リポジトリ作成（public）と main の初回 push（README.md・LICENSE のみ）
- [x] design/initial を main の上に rebase
- [x] design/initial の push と PR #1 作成
- [x] サブエージェントのレビュー指摘（9件）を設計メモに反映
- [x] PR #1 のマージ（マージコミット方式）

## フェーズ1: 開発環境（設計確定後）
- [x] OrbStack をインストール（brew install --cask orbstack、2.2.5。エンジン起動確認済み）
- [x] OrbStack の初期設定（ユーザー実施。非対話シェルでは /Applications/OrbStack.app/Contents/MacOS/xbin を PATH に足す）
- [x] イメージ取得: redmine:5.1（5.1.12）、redmine:6（6.1.7）、postgres:16
- [x] docker-compose（Redmine 5.1.12 / 6.1.7 + PostgreSQL 16。ポート 3051 / 3061）（ブランチ `chore/dev-env`）
- [x] Makefile（help / build / up / down / logs / ps / test / test-r5 / test-r6 / lint / console-r5 / console-r6 / clean-db）
- [x] プラグイン雛形（init.rb、権限、メニュー、ルート、表示だけのコントローラ、JS/CSS、機能テスト3件）。マイグレーションは Task 2 で作る
- [x] 5.1 と 6.x の両方で、プラグインの読み込みと JS/CSS の読み込みをブラウザで確認
- [x] chore/dev-env の push と PR #3 作成、サブエージェントのレビュー指摘（must-fix なし、nice-to-have 10件のうち8件）を反映
- [x] PR #3 のマージ（マージコミット a6f8c69）
- [ ] 開発環境で files/ と public/plugin_assets をボリュームに残す（添付ファイルを扱うようになったら）

## フェーズ2: 実装（設計確定後に詳細化）
### Task 2: ボード設定のモデルと祖先からの解決（ブランチ `feature/board-model`）
- [x] 失敗するテストを書く（`PersonalKanbanBoard` と `ClosedRange`）
- [x] マイグレーション、`PersonalKanbanBoard`（検証、`for_project`、`build_for`、`resolve_lane`）、`ClosedRange`
- [x] 既定の枠テンプレートの名前をロケールに置く（全体設定は Task 4 で足す）
- [x] Makefile: テストのたびにテストDBを作り直す（プラグインのマイグレーションの記録が消える問題）
- [x] make test（5.1・6.x）と make lint を通す
- [x] サブエージェントのコードレビューと指摘の反映（直すべき2件: 壊れた lanes で例外、空振りの検証テスト。任意のうち4件: lanes の読み直しの抑制、project の存在検証、closed_range_days の上限 3650、テストの追加）
- [x] push と PR 作成（ユーザー承認済み）
- [x] PR #4 のマージ（マージコミット ec6ecd9）
- Task 4 への申し送り（レビューの任意指摘）
  - テンプレートから作る新しいボードの「終了済みの置き場」の初期値を「クローズ（DONE）」にする（ユーザー決定 2026-12-10。今は空で、既定の枠に入る）
  - テンプレートの検証（枠の数が列数の2倍と合わないとき）
  - 枠の検証エラーを具体的な文言にする（今は :invalid と :taken）
  - ボードの同時作成による RecordNotUnique の扱い

### Task 3: 位置のモデル、並べ替えの順序計算、後始末（ブランチ `feature/positions`）
- [x] 失敗するテストを書く（`Reorder`、`PersonalKanbanPosition.move!`、後始末）
- [x] マイグレーション、`Reorder.call`、`PersonalKanbanPosition.move!`、後始末のパッチ
- [x] make test（5.1・6.x、2回続けて）と make lint を通す
- [x] サブエージェントのコードレビューと指摘の反映（直すべき指摘なし。任意8件のうち5件を反映、1件を Task 6 へ申し送り）
- [x] push と PR 作成（ユーザー承認済み）
- [x] PR #5 のマージ（マージコミット 7931f1e）
- Task 7 への申し送り（Task 4 のレビューの任意指摘）
  - 全体設定のステータスの色は、サーバー側で検証していない（空文字も保存される）。カードに使うときは `/\A#\h{6}\z/` に合う値だけを使い、それ以外は既定の色にする
- Task 6 への申し送り（レビューの任意指摘）
  - 並べ替え API で `visible_ids` を整数に直す（文字列のままだと `move!` が ArgumentError になる）
  - `visible_ids` の各 ID が、移動先の枠に見えているカード（見えるチケットで、表示中のプロジェクトの配下）であることを確かめる。別の枠のカードが混ざると、そのカードも移動先へ移るため

### Task 4: ボード設定の画面（ブランチ `feature/board-settings`）
- [x] 失敗するテストを書く（ボード設定の更新・削除・権限、設定タブ、テンプレートの正規化、全体設定）
- [x] コントローラ、フォーム、設定タブのパッチ、全体設定の画面
- [x] Task 2 からの申し送り: 終了済みの置き場の初期値を「クローズ（DONE）」、テンプレートの検証、枠の検証エラーの文言、同時作成の扱い
- [x] make test（5.1・6.x、2回続けて）と make lint を通す
- [x] サブエージェントのコードレビューと指摘の反映（直すべき2件: 見えない祖先のプロジェクト名、計画・設計メモの更新。任意11件のうち9件を反映、1件を Task 7 へ申し送り、1件は対応不要）
- [x] 見えない祖先のボードの扱いをユーザーに確認する（推奨案で確定。設計メモ 4.2 に追記）
- [x] Playwright で 5.1 と 6.x の画面を確かめる
- [x] 開発環境に確認用のプロジェクト（親 pk-demo・子 pk-demo-child）を用意し、確認手順をまとめる
- [x] push と PR #6 作成（ユーザー承認済み）
- [x] PR #6 のマージ（マージコミット 26da45f）

### Task 5: ボードの表示（ブランチ `feature/board-view`）
- [x] BoardView の失敗するテストを書く（Review Focus 1・3: 複数値のユーザー型カスタムフィールド、消えた枠の位置）
- [x] BoardView を書いて通す
- [x] コントローラの失敗するテストを書く（Review Focus 4: 子プロジェクトで祖先のボードの並び、保存済みクエリ、表示項目、501 件の警告、終了済みの表示範囲）
- [x] コントローラとビュー（行・枠・カード、行フィールドの選択、使っているボードの表示、ボード未設定）
- [x] make test（5.1・6.x、2回続けて）と make lint を通す
- [x] サブエージェントのコードレビューと指摘の反映（直すべき2件: 見えないカスタムフィールドの値で行が分かれる、「クリア」で終了済みが消える。任意4件もすべて反映）
- [x] Playwright で 5.1 と 6.x のボード画面を確かめ、スクリーンショットを残す
- [x] 確認用データ（pk-demo / pk-demo-child）にチケットを用意する（`docker/seed_demo.rb`。何度実行しても同じ状態になる）
- [ ] push と PR 作成（ユーザーの承認後）
- [ ] PR のマージ

- [x] ボード設定（プロジェクトごと: 列数・枠名・既定の枠・終了済みの置き場・終了済みの表示範囲・週の始まり）と、最も近い祖先のボードを使う規則
- [x] 全体設定（ステータス色・既定の枠テンプレート）の画面（色をカードに使うのは Task 7）
- [x] 位置テーブルとモデル
- [x] IssueQuery を使ったボード表示（行フィールド選択含む）
- [ ] ドラッグアンドドロップと並べ替え API
- [ ] 権限とプロジェクトモジュール
- [ ] テスト（モデル・コントローラ・ブラウザ確認）
- [ ] README
