# TODO

## フェーズ0: 設計（ブランチ `design/initial`）
- [x] git init（設計用ブランチ `design/initial` で開始）
- [x] 設計メモ草案 `docs/superpowers/specs/2026-12-09-personal-kanban-design.md`
- [ ] ユーザーへの質問（Q1〜Q9）の回答を受けて設計を確定
- [ ] 設計メモのレビュー（サブエージェントによる builder check）
- [ ] 実装計画の作成（superpowers:writing-plans）
- [ ] GitHub リポジトリ作成・push・PR（**ユーザー承認後**）

## フェーズ1: 開発環境（設計確定後）
- [ ] コンテナランタイムの用意（Q8 の回答次第）
- [ ] docker-compose（Redmine 5.1 / 6.x + DB）
- [ ] Makefile（up / down / test / lint / console）
- [ ] プラグイン雛形（init.rb, routes, migration）

## フェーズ2: 実装（設計確定後に詳細化）
- [ ] 枠の全体設定（列数・枠名・既定の枠・ステータス色）
- [ ] 位置テーブルとモデル
- [ ] IssueQuery を使ったボード表示（行フィールド選択含む）
- [ ] ドラッグアンドドロップと並べ替え API
- [ ] 権限とプロジェクトモジュール
- [ ] テスト（モデル・コントローラ・ブラウザ確認）
- [ ] README
