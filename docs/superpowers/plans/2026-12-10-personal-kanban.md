# パーソナルカンバン 実装計画

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** ユーザーごとの行 × 2段の枠にチケットを置き、ドラッグアンドドロップで「実際にやる順番」に並べて保存する Redmine プラグインを作る。

**Architecture:** プロジェクトごとのボード設定（`PersonalKanbanBoard`）と、ボード × 行のユーザー × チケットの位置（`PersonalKanbanPosition`）の2テーブルを持つ。表示は本体の IssueQuery で絞り込んだチケットを、純粋な Ruby クラス（`BoardView`）で行と枠に振り分けて描画する。並べ替えの順序計算も純粋関数（`Reorder`）に切り出し、コントローラは権限確認と保存だけを行う。

**Tech Stack:** Redmine 5.1 / 6.x（Rails 6.1 / 7.2）、PostgreSQL 16、本体同梱の jQuery UI sortable、Minitest（Redmine のプラグインテスト）、RuboCop、Docker Compose（OrbStack）、Playwright（ブラウザ確認）。

**Spec:** `docs/superpowers/specs/2026-12-09-personal-kanban-design.md`

> 状態: 確定（2026-12-10）。

## Global Constraints

- 対象: Redmine 5.1 と 6.x の最新（イメージ `redmine:5.1` と `redmine:6`。2026-12-10 時点で 5.1.12 と 6.1.7）。すべてのテストを両方で通す（`make test` が両方を実行する）。
- プラグイン ID: `redmine_personal_kanban`。プロジェクトモジュール名: `personal_kanban`。
- 権限名: `view_personal_kanban` / `manage_own_personal_kanban` / `manage_others_personal_kanban` / `configure_personal_kanban`。
- 枠は N 列 × 2 段（N は 1〜8）。枠を動かしてもステータスは変えない。
- 外部の JS ライブラリを入れない。アセットは `assets/javascripts`・`assets/stylesheets` に置き、`plugin: 'redmine_personal_kanban'` 付きのヘルパーで読み込む（5.1 と 6.x で同じ書き方が使えることはソースで確認済み）。
- UI 文言は ja と en のロケールファイルに置く。既定の枠テンプレートは設計メモの例（次にやる／いまやってる（WIP）／クローズ（DONE）／差戻、バックログ／レビュー待ち／クローズ待ち／要調整）。
- 件数上限 500 件。
- `retrieve_query(IssueQuery, false)` を使い、チケット一覧のセッション上のクエリを上書きしない。

## Review Focus

1. 複数値のユーザー型カスタムフィールドで、1枚のチケットが2人の行に出る。片方の行で動かしても、もう片方の行の位置は変わらない → Task 5 と Task 6 にテストを置く。
2. フィルターで同じ枠の一部のカードを隠したまま並べ替える。隠れたカードの相対順は保たれる → Task 3（`Reorder`）にテストを置く。
3. ボード設定で枠を削除する、または列数を減らす。その枠にあったカードは既定の枠の末尾に出て、エラーにならない → Task 5 にテストを置く。
4. 子プロジェクトのタブを開く。祖先のボードが使われ、親のボードで並べた順と同じ順で、子のチケットだけが出る → Task 5 にテストを置く。
5. `manage_own_personal_kanban` だけを持つユーザーが、他人の `row_user_id` を付けて API を呼ぶ。403 になり、位置は変わらない → Task 6 にテストを置く。

---

## ファイル構成

```
init.rb                                   プラグイン登録、権限、メニュー、パッチの読み込み
config/routes.rb
config/locales/{ja,en}.yml
db/migrate/001_create_personal_kanban_boards.rb
db/migrate/002_create_personal_kanban_positions.rb
app/models/personal_kanban_board.rb       枠の構成、検証、祖先からのボード解決
app/models/personal_kanban_position.rb
app/controllers/personal_kanban_controller.rb            ボード表示（show）
app/controllers/personal_kanban_positions_controller.rb  並べ替え API（update）
app/controllers/personal_kanban_boards_controller.rb     ボード設定（update, destroy）
app/views/personal_kanban/show.html.erb, _row.html.erb, _card.html.erb
app/views/personal_kanban_boards/_form.html.erb          プロジェクト設定タブの中身
app/views/settings/_personal_kanban_settings.html.erb    全体設定（ステータス色、既定テンプレート）
lib/redmine_personal_kanban/reorder.rb       並べ替えの順序計算（純粋関数）
lib/redmine_personal_kanban/board_view.rb    チケットを行と枠に振り分ける（純粋な Ruby）
lib/redmine_personal_kanban/closed_range.rb  終了済みの表示範囲の開始時刻を求める（純粋関数）
lib/redmine_personal_kanban/closed_filter.rb ボード画面の「終了済みのチケット」の選択肢（キー・表示名・条件の一覧）
lib/redmine_personal_kanban/row_field.rb    「行にする項目」の選択肢（ボードの表示と並べ替え API で共用）
lib/redmine_personal_kanban/move.rb         並べ替え API の入力の形を確かめ、ID を整数に直す
lib/redmine_personal_kanban/patches/projects_helper_patch.rb  設定タブの追加
lib/redmine_personal_kanban/patches/cleanup_patch.rb          Issue/Principal/Project 削除時の後始末
assets/javascripts/personal_kanban.js
assets/stylesheets/personal_kanban.css
test/test_helper.rb, test/unit/*, test/functional/*
docker/Dockerfile, docker/database.yml, docker-compose.yml, Makefile, .rubocop.yml
```

---

### Task 1: 開発環境とプラグインの雛形

**Files:**
- Create: `docker/Dockerfile`（`ARG REDMINE_TAG`。test グループの gem を入れる）、`docker/database.yml`（development / test を PostgreSQL に向ける）、`docker-compose.yml`（`db`、`redmine5`、`redmine6`。ポートは使用中のものを避ける）、`Makefile`、`.rubocop.yml`
- Create: `init.rb`、`config/routes.rb`、`config/locales/{ja,en}.yml`、`app/controllers/personal_kanban_controller.rb`、`app/views/personal_kanban/show.html.erb`、`assets/javascripts/personal_kanban.js`、`assets/stylesheets/personal_kanban.css`
- Test: `test/test_helper.rb`、`test/functional/personal_kanban_controller_test.rb`

**Interfaces:**
- Produces: ルート `GET /projects/:project_id/personal_kanban` → `PersonalKanbanController#show`。モジュール `personal_kanban` と4つの権限。`make up / down / test / test-r5 / test-r6 / lint / console-r5 / console-r6 / logs`。

- [ ] **Step 1:** 失敗するテストを書く。`test "show は view_personal_kanban を持つメンバーに 200 を返す"`（fixtures の project 1 にモジュールを有効化、Manager ロールに権限付与、`assert_response :success`、`assert_select 'div#personal-kanban'`）と、`test "権限がなければ 403"`。
- [ ] **Step 2:** `make test` で、ルートがないので失敗することを確かめる。
- [ ] **Step 3:** `init.rb`、ルート、コントローラ（`before_action :find_project_by_project_id, :authorize`）、ビュー（`content_for :header_tags` で JS と CSS を読み込み、`div#personal-kanban` を出す）を書く。
- [ ] **Step 4:** `make test` が 5.1 と 6.x の両方で通ることを確かめる。`make lint` も通す。
- [ ] **Step 5:** `make up` で両方を起動し、ブラウザでボードのタブを開く。JS が読み込まれたこと（`window.PersonalKanban` が定義されている）と、CSS が効いていること（`#personal-kanban` の計算済みスタイル）を確かめる。
- [ ] **Step 6:** コミットする。

### Task 2: ボード設定のモデルと祖先からの解決

**Files:**
- Create: `db/migrate/001_create_personal_kanban_boards.rb`、`app/models/personal_kanban_board.rb`、`lib/redmine_personal_kanban/closed_range.rb`
- Test: `test/unit/personal_kanban_board_test.rb`

**Interfaces:**
- Produces:
  - テーブル `personal_kanban_boards(project_id integer NOT NULL UNIQUE, columns_count integer NOT NULL, lanes text NOT NULL, default_lane_key string NOT NULL, closed_lane_key string NULL, closed_range_mode string NOT NULL DEFAULT 'days', closed_range_days integer NOT NULL DEFAULT 7, week_start integer NOT NULL, timestamps)`。`closed_range_mode` は `days` / `this_week`。`week_start` は ISO の曜日番号 1〜7。`build_for` でテンプレートから作るときの初期値は `RedminePersonalKanban::BoardBuilder::DEFAULT_WEEK_START`（月曜 = 1。ユーザー決定 2026-12-12。当初は `ClosedRange.default_week_start` で Redmine の設定から取っていた）。
  - `lanes` は JSON 配列 `[{"key" => "a1b2c3d4", "name" => "次にやる"}, ...]`。長さは `columns_count * 2`。並びは上段の左から右、次に下段の左から右。
  - `PersonalKanbanBoard.for_project(project) -> PersonalKanbanBoard | nil`（`project.self_and_ancestors` を深い順にたどり、最初に見つかった設定を返す）。
  - `#lane_keys -> Array<String>`、`#lane?(key) -> Boolean`、`#resolve_lane(key, closed:) -> String`（存在しない key や nil なら、closed なら `closed_lane_key || default_lane_key`、そうでなければ `default_lane_key`）。
  - `PersonalKanbanBoard.build_for(project) -> PersonalKanbanBoard`（未保存）。引き継いでいた祖先のボードがあればその設定を複写し、キーは新しく振る。なければ全体設定のテンプレートから作る。キーは `SecureRandom.hex(4)` で、ボード内で重複したら振り直す。
  - `belongs_to :project`。プロジェクト削除時にボード設定を消す処理は、Task 3 の後始末のパッチ（`Project.after_destroy`）で足す。

- [ ] **Step 1:** 失敗するテストを書く。`for_project` について、自分の設定、親の設定、祖父母の設定（親も設定を持つなら親が優先）、どこにもない場合の nil。検証について、`columns_count` が 0 や 9 のとき無効、`lanes` の長さが合わないとき無効、`default_lane_key` が `lanes` にないとき無効、キーの重複で無効。`resolve_lane` について、存在しない key と closed の組み合わせ4通り。`closed_range_mode` が2値以外、`closed_range_days` が 1 未満、`week_start` が nil または 1〜7 以外のとき無効。
- [ ] **Step 1b:** `ClosedRange` の失敗するテストを書く（`test/unit/closed_range_test.rb`）。`RedminePersonalKanban::ClosedRange.start_date(mode:, days:, week_start:, today:) -> Date`。`days` は 7 で今日が 2026-12-10（木）なら 2026-12-04。`this_week` で週の始まりが月(1)なら 2026-12-07、水(3)なら 2026-12-09、木(4)なら 2026-12-10（今日が週の始まり）、金(5)なら 2026-12-04。~~`RedminePersonalKanban::ClosedRange.default_week_start -> Integer` は `Setting.start_of_week`、それが空なら `l(:general_first_day_of_week)` を整数にしたもの。~~（週の始まりの初期値を月曜に固定したため削除した。ユーザー決定 2026-12-12）開始時刻は呼び出し側で `User.current.time_zone` の 0 時にする。
- [ ] **Step 2:** `make test` で失敗を確かめる。
- [ ] **Step 3:** マイグレーションとモデルを書く。`lanes` は `serialize` を使わず、JSON 文字列を読み書きするアクセサにする（Rails 6.1 と 7.2 の `serialize` の引数の違いを避けるため）。
- [ ] **Step 4:** `make test` で通ることを確かめる。
- [ ] **Step 5:** コミットする。

### Task 3: 位置のモデル、並べ替えの順序計算、後始末

**Files:**
- Create: `db/migrate/002_create_personal_kanban_positions.rb`、`app/models/personal_kanban_position.rb`、`lib/redmine_personal_kanban/reorder.rb`、`lib/redmine_personal_kanban/patches/cleanup_patch.rb`
- Test: `test/unit/reorder_test.rb`、`test/unit/personal_kanban_position_test.rb`

**Interfaces:**
- Produces:
  - テーブル `personal_kanban_positions(board_project_id NOT NULL, user_id NOT NULL, issue_id NOT NULL, lane_key string NOT NULL, position integer NOT NULL, timestamps)`。一意インデックスは `(board_project_id, user_id, issue_id)`。取得用のインデックスは `(board_project_id, user_id, lane_key, position)`。
  - `RedminePersonalKanban::Reorder.call(lane_ids:, visible_ids:, moved_id:) -> Array<Integer>`。`lane_ids` は移動先の枠の現在の順（位置レコードのあるもの、`position` 順、隠れたカードを含む）。`visible_ids` はドロップ後に見えている順（`moved_id` を含む）。戻り値は移動先の枠の新しい全順序。手順は設計メモ 4.3 の 1〜4。
  - `PersonalKanbanPosition.move!(board:, user:, issue:, lane_key:, visible_ids:)`。トランザクション内で `Reorder` を呼び、移動先の枠の position を 1 から振り直す。
  - 後始末: Issue の削除で `issue_id`、Principal の削除で `user_id`、Project の削除でボード設定と `board_project_id` の位置レコードを消す。

- [ ] **Step 1:** `Reorder` の失敗するテストを書く。空の枠へ入れる。先頭へ入れる。末尾へ入れる。隠れたカード h を挟んだ並び `lane_ids=[a,h,b]`、`visible_ids=[b,m,a]`（m を b の直後へ）なら `[a,h,b,m]` になる（a と b の見かけの入れ替えはこの API の対象外。動かしたのは m だけ）。同じ枠の中で動かす（`lane_ids` に moved が含まれる）。位置レコードのない見えているカード u を末尾に足す。
- [ ] **Step 2:** `make test` で失敗を確かめる。
- [ ] **Step 3:** `Reorder.call` を書く。
- [ ] **Step 4:** `PersonalKanbanPosition.move!` のテストを書く。position が 1..n に振り直される。別の枠からの移動で `lane_key` が変わる。別のユーザーの行と別のボードの位置は変わらない。
- [ ] **Step 5:** 後始末のテストを書く。チケット削除、ユーザー削除、プロジェクト削除で該当レコードが消える。
- [ ] **Step 6:** `move!` と後始末のパッチを書き、`make test` で通ることを確かめる。
- [ ] **Step 7:** コミットする。

### Task 4: ボード設定の画面

**Files:**
- Create: `app/controllers/personal_kanban_boards_controller.rb`、`app/views/personal_kanban_boards/_form.html.erb`、`lib/redmine_personal_kanban/patches/projects_helper_patch.rb`、`app/views/settings/_personal_kanban_settings.html.erb`
- Modify: `config/routes.rb`（board のルート）、`init.rb`（`settings default: ..., partial: 'settings/personal_kanban_settings'`、`configure_personal_kanban` の対象アクション、パッチの読み込み）
- Test: `test/functional/personal_kanban_boards_controller_test.rb`

**Interfaces:**
- Consumes: `PersonalKanbanBoard`（Task 2）。
- Produces: プロジェクト設定のタブ `personal_kanban`（`configure_personal_kanban` を持つ場合だけ表示）。`PATCH /projects/:project_id/personal_kanban/board`（作成と更新）、`DELETE /projects/:project_id/personal_kanban/board`。全体設定 `Setting.plugin_redmine_personal_kanban` のキーは `status_colors`（status_id の文字列 => `#rrggbb`）と `default_template`（`{"columns_count" => 4, "lanes" => [names...], "default_lane_index" => 4, "closed_lane_index" => 2}`。`default_lane_index` は既定の枠の位置で、空なら先頭の枠。既定は「バックログ」の 4（`fix/drag-feedback` で追加。ユーザー決定 2026-12-12）。`closed_lane_index` は終了済みの置き場にする枠の位置で、空なら既定の枠と同じ。既定は「クローズ（DONE）」の 2）。保存された値は `RedminePersonalKanban::Template.normalize` で整えてから使う。

- [ ] **Step 1:** 失敗するテストを書く。設定がなければフォームにテンプレートの値が出る（表示範囲は「直近 7 日」、週の始まりは Redmine の設定から取った曜日）。表示範囲と週の始まりが保存される。祖先の設定を引き継いでいるときは、そのことと引き継ぎ元のプロジェクト名を表示する。更新で列数と名前が保存され、既存の枠のキーが保たれる。列数を減らすと末尾の列の枠が消える。削除のボタンに確認（`data-confirm`。並び順が消えることを示す文言）が付いている。削除で設定と位置レコードが消える。権限がなければ 403。
- [ ] **Step 2:** `make test` で失敗を確かめる。
- [ ] **Step 3:** コントローラ、フォーム、設定タブのパッチ、全体設定のビューを書く。列数を変えたときの枠の追加・削除は、フォームの JS ではなくサーバーで行う（保存後にフォームを再表示する）。
- [ ] **Step 4:** `make test` で通ることを確かめる。
- [ ] **Step 5:** コミットする。

### Task 5: ボードの表示

**Files:**
- Create: `lib/redmine_personal_kanban/board_view.rb`、`app/views/personal_kanban/_row.html.erb`、`app/views/personal_kanban/_card.html.erb`
- Modify: `app/controllers/personal_kanban_controller.rb`、`app/views/personal_kanban/show.html.erb`
- Test: `test/unit/board_view_test.rb`、`test/functional/personal_kanban_controller_test.rb`

**Interfaces:**
- Consumes: `PersonalKanbanBoard.for_project`、`#resolve_lane`、`PersonalKanbanPosition`。
- Produces:
  - `RedminePersonalKanban::BoardView.new(board:, issues:, row_field:, positions:, current_user:)`。`#rows -> Array<Row>`。`Row` は `principal`（nil なら未割り当て）、`sortable?`、`lanes -> Hash{lane_key => Array<Issue>}`。
  - `row_field` は `"assigned_to"` または `"cf_<id>"`。`PersonalKanbanController#row_field_options(project) -> Array<[label, value]>`。
  - 行の並び: ログインユーザー、それ以外の名前順、未割り当ての順。
  - 枠内の順: 位置レコードのあるカードを `position` 昇順（同じ `position` なら `issue_id` 昇順）、続いて位置レコードのないカードを `issue_id` 昇順。
- コントローラの手順:
  1. `retrieve_query(IssueQuery, false)` を呼ぶ。`query_id` も `set_filter` もなければ、ステータスのフィルターを `*` にする。
  1b. ステータスのフィルターに関係なく（ユーザー決定 2026-12-11）、パラメータ `closed_range` で選んだ `ClosedFilter` の条件を足す。既定の `board` は、ボード設定の表示範囲から `ClosedRange` で開始時刻を求め、`conditions: ["#{IssueStatus.table_name}.is_closed = ? OR #{Issue.table_name}.closed_on >= ?", false, 開始時刻]` を `issues` に渡す。
  2. `subproject_id` フィルターがなければ `@query.add_filter('subproject_id', '*')` を足す。
  3. `@query.issues(limit: 501)` を取る。501 件目があれば警告を出す。
  4. 位置レコードをまとめて読み込み、`BoardView` に渡す。
  5. ボードが解決できなければ「ボード未設定」と設定画面へのリンクを出す。

- [ ] **Step 1:** `BoardView` の失敗するテストを書く（Review Focus の 1・3 を含む）。担当者で行を作る。複数値のカスタムフィールドで2行に出る。空なら未割り当て行に出て `sortable?` が false になる。グループが1行になる。存在しない枠の位置は既定の枠の末尾になる。終了済みで位置がなければ終了済みの置き場に出る。
- [ ] **Step 2:** `make test` で失敗を確かめる。
- [ ] **Step 3:** `BoardView` を書いて通す。
- [ ] **Step 4:** コントローラの失敗するテストを書く（Review Focus の 4 を含む）。本体の設定でサブプロジェクトを表示しない場合も、子孫のチケットが出る。子プロジェクトで開くと祖先のボードと同じ並びで、子のチケットだけが出る。保存済みクエリ `query_id` が使える。カードに `c[]` で選んだ項目が出る。501 件以上で警告が出る。条件なしで開くと、未完了のチケットと、範囲内に終了したチケットが出て、範囲より前に終了したものは出ない。ステータスで「終了」や個別のステータスを選んでも、範囲より前に終了したものは出ない。「未完了」を選ぶと終了済みは出ない。保存済みクエリでも範囲で絞る。「終了済みのチケット」で「すべて」を選ぶと、範囲より前に終了したものも出る（ユーザー決定 2026-12-11）。週の始まりを水曜にしたボードで今日が水曜なら、前日（火曜）に終了したものは出ない。
- [ ] **Step 5:** コントローラとビューを書き、`make test` で通ることを確かめる。
- [ ] **Step 6:** コミットする。

### Task 6: 並べ替え API と権限

**Files:**
- Create: `app/controllers/personal_kanban_positions_controller.rb`、`lib/redmine_personal_kanban/move.rb`、`lib/redmine_personal_kanban/row_field.rb`
- Modify: `config/routes.rb`（positions のルート）、`init.rb`（`manage_own_personal_kanban` と `manage_others_personal_kanban` の対象アクション）、`app/controllers/personal_kanban_controller.rb`（行にする項目の選択肢を `RowField` に移す）
- Test: `test/functional/personal_kanban_positions_controller_test.rb`

**Interfaces:**
- Consumes: `PersonalKanbanPosition.move!`、`PersonalKanbanBoard.for_project`。
- Produces: `PATCH /projects/:project_id/personal_kanban/positions`。JSON の入力は `{row_user_id, lane_key, issue_id, visible_issue_ids: [], row_field}`。成功で 204、権限不足で 403、ボード未設定で 404、入力不正で 422（本文 `{"errors": [文言]}`）を返す。
  - `row_field` は計画になかった入力（Task 6 で追加）。ボード画面の「行にする項目」と同じ値（`assigned_to` か `cf_<id>`）で、省略すると `assigned_to`。カードがその行に出ているかを確かめるのに要る。
  - 権限: 行が自分か、自分が属するグループなら `manage_own_personal_kanban` か `manage_others_personal_kanban`。ほかの行は `manage_others_personal_kanban`（「他人の行も」なので、others だけで自分の行も並べ替えられる）。ログインしていなければ、本体の `require_login` が JSON の要求に 403 を返す（REST API を有効にしていないとき）。
  - 入力の検証（Task 3 のレビューからの申し送り）:
    - ID（`row_user_id`・`issue_id`・`visible_issue_ids` の各要素）は正の整数か、その10進表記の文字列だけを受け、整数に直す。integer の列に収まらない値も 422。`visible_issue_ids` は 1〜500 件の配列で、`issue_id` を含む。重複は1つにまとめる。
    - `visible_issue_ids` のチケットは、どれも見えていて（`Issue.visible`）、表示中のプロジェクトの配下にあること。
    - 画面と同じ振り分け（`BoardView`）で、`issue_id` は `row_user_id` の行のどこかに、ほかのカードは同じ行の移動先の枠（`lane_key`）に出ていること。別の枠のカードが混ざると、そのカードも移動先へ移るため。終了済みで位置のないカードは終了済みの置き場に、消えた枠の位置のカードは既定の枠にあるものとして見る。
    - 枠と行にする項目が、このボードで選べるものであること。行のユーザーが存在するユーザーかグループであること（未割り当て行は 422）。
    - 確認と保存は、同じボードのロック（`PersonalKanbanBoard.lock`）の中で行う。ロックの外で確かめると、その間に別の人が別の枠へ動かしたカードを、移動先の枠へ黙って戻してしまうため（レビュー指摘で変更）。確認に使うチケットは、`BoardView` が読む関連（status・project・tracker・custom_values）を先に読み込む。
    - 本体の CSRF 検査で落ちたときも 422 になるが、本文は空。入力不正の 422 は本文に `errors` がある（Task 7 で区別する）。

- [x] **Step 1:** 失敗するテストを書く（Review Focus の 5 を含む）。自分の行を並べ替えられる。own だけで他人の行なら 403。others を持てば他人の行も並べ替えられる。own で自分が属するグループの行を並べ替えられる。配下にないチケットなら 422。見えないチケットなら 422。存在しない枠なら 422。同じチケットの別の行の位置は変わらない。ID が整数でなければ 422。別の枠や別の行のカードが混ざれば 422。
- [x] **Step 2:** `make test` で失敗を確かめる。
- [x] **Step 3:** コントローラを書き、`make test` で通ることを確かめる。
- [x] **Step 4:** コミットする。

### Task 7: ドラッグアンドドロップとステータスの色

**Files:**
- Modify: `assets/javascripts/personal_kanban.js`、`assets/stylesheets/personal_kanban.css`、`app/views/personal_kanban/_card.html.erb`、`app/views/personal_kanban/show.html.erb`

**Interfaces:**
- Consumes: 並べ替え API（Task 6）、全体設定の `status_colors`（Task 4）。
- Produces: 同じ行の中で枠をまたいで `sortable({connectWith})` を使う。別の行へのドロップはできない。ドロップ時に API を呼び、失敗したら `sortable('cancel')` で元に戻し、エラーを `#flash_error` 相当の領域に出す（実装は `.flash.error.personal-kanban-error`）。ステータス色はカードの `style="--pk-status-color: #rrggbb"` で渡す。

  - 行の権限の判定は、並べ替え API とボード画面で共通の `RedminePersonalKanban::RowPermission.allowed?(user, project, row_user_id)` にする。ボード画面では、並べ替えられる行に `movable` クラスを付ける（Task 7 で追加）。
  - API の URL・行にする項目・エラーの文言は、行を囲む `.personal-kanban-board` の data 属性で JS に渡す。エラーは本体の flash と同じ見た目（`flash error`）で `#content` の先頭に出す。本体が出した `#flash_error` は消さないよう、自分のクラス `personal-kanban-error` を付ける（レビュー指摘で変更）。文言は、本文に `errors` があればその文言を、なければ（CSRF 検査の失敗、権限、通信の失敗）API の 422 と同じ文言 `error_personal_kanban_invalid_move` を出す。どちらも再読み込みを促す。
  - 別の行の上で離したカードが、途中で通った自分の行の枠に落ちるのを防ぐため、当初は `containment` でカードを行の外へ出さないようにした（Playwright の確認で見つけた）。これが下段へ動かせない不具合の原因の1つだったため、`fix/drag-feedback` で外し、行の外で離したら `sortable('cancel')` で戻すようにした。
  - 応答を待つ間は、その行のドラッグを止める。続けて動かすと、失敗したときに戻す位置がずれるため。
- [x] **Step 1:** 実装する。`sortable?` が false の行と、並べ替え権限のない行ではドラッグを無効にする。
- [x] **Step 2:** Playwright で 5.1 と 6.x の両方を確かめる。枠内の並べ替え、枠間の移動、再読み込み後に順序が保たれること、権限のない行で動かせないこと、API が失敗したときに元に戻ること（サーバーを止めて確かめる）、ステータスの色。
- [x] **Step 3:** `make lint` と `make test` を通してコミットする。

### Task 9: 右クリックのメニュー（設計メモ 4.10。ブランチ `feature/context-menu`）

**Files:**
- Modify: `app/views/personal_kanban/show.html.erb`、`app/views/personal_kanban/_card.html.erb`、`assets/stylesheets/personal_kanban.css`、`app/helpers/personal_kanban_helper.rb`（必要なら）
- Test: `test/functional/personal_kanban_controller_test.rb`

**Interfaces:**
- Consumes: 本体の `issues_context_menu_path`、`context_menu`、`link_to_context_menu`、`context_menu.js`（`.hascontextmenu`、form の `data-cm-url`、`ids[]`、`back_url`）。
- Produces: ボードを囲む `form[data-cm-url]` と `back_url` の隠しフィールド。カードの `hascontextmenu` のクラス、表示しない `ids[]`、ヘッダーの「…」ボタン。選択したカードの見た目。
- 行や枠を動かす JS（`personal_kanban.js`）は変えない。

- [ ] **Step 1:** 失敗するテストを書く。ボードが `data-cm-url` の form に入っている。`back_url` がボードの URL と条件を持つ。カードに `hascontextmenu` と `ids[]` と「…」ボタンがある。本体の context_menu の JS と CSS を読み込む。ボードがないときや、カードがないときは読み込まない。
- [ ] **Step 2:** `make test` で失敗を確かめる。
- [ ] **Step 3:** ビューと CSS を変えて通す。
- [ ] **Step 4:** `make test`・`make lint` を通し、Playwright で 5.1 と 6.x を確かめる（右クリック、「…」ボタン、メニューを出したあとの D&D、選択の見た目、メニューで変えたあとにボードへ戻ること）。
- [ ] **Step 5:** コミットする。

### Task 10: 既定のカスタムクエリ（設計メモ 4.11。ブランチ `feature/default-query`）

**Files:**
- Create: `db/migrate/003_add_default_query_id_to_personal_kanban_boards.rb`
- Modify: `app/models/personal_kanban_board.rb`（関連、検証、選べるクエリ、使えるクエリ）、`lib/redmine_personal_kanban/board_form.rb`、`lib/redmine_personal_kanban/board_builder.rb`（複写）、`app/controllers/personal_kanban_boards_controller.rb`（許可する値）、`app/views/personal_kanban_boards/_form.html.erb`、`app/controllers/personal_kanban_controller.rb`、`app/views/personal_kanban/show.html.erb`、`config/locales/{ja,en}.yml`
- Test: `test/unit/personal_kanban_board_test.rb`、`test/functional/personal_kanban_boards_controller_test.rb`、`test/functional/project_settings_personal_kanban_tab_test.rb`、`test/functional/personal_kanban_controller_test.rb`

**Interfaces:**
- `personal_kanban_boards.default_query_id`（integer、null 可）。
- `PersonalKanbanBoard.selectable_default_queries(project) -> ActiveRecord::Relation<IssueQuery>`: 公開（`VISIBILITY_PUBLIC`）で、全体か `project` のクエリ。名前順。
- `PersonalKanbanBoard#default_query_for(user) -> IssueQuery | nil`: 設定がなければ nil。選べるクエリに入っていて、`user` が見られるときだけ返す。
- `PersonalKanbanBoard#default_query_selectable? -> Boolean`: 設定したクエリが今も選べるか（設定画面の注意書きに使う。ユーザー決定 2026-12-16）。
- 検証: `default_query_id` が空か、`selectable_default_queries(project)` に入っていること。
- 複写（`BoardBuilder.copy_of`）: 複写元のクエリが全体のもの（`project_id` が nil）で選べるときだけ複写する。
- ボード画面: 何も指定せずに開いたとき（URL のパラメータが `row_field`・`closed_range` だけのとき。ユーザー決定 2026-12-16）に `default_query_for(User.current)` を使う。使ったら `@default_query` に入れ、見出しの下に名前を出す。ステータスを「すべて」にする既定は足さない。使えなければ注意書きを出し、今までの既定で開く。ステータスを「すべて」にする既定は、保存済みのクエリでなく、URL でステータスを指定していない（`f`・`fields`・短縮形の `status_id` がない）ときだけ足す。

- [ ] **Step 1:** モデルの失敗するテストを書く。選べるクエリ（全体の公開、自プロジェクトの公開、ほかのプロジェクト、非公開、ロール限定、時間記録のクエリ）、検証、`default_query_for`（削除、非公開に変更、見られない人）、複写（全体のクエリは複写、祖先のプロジェクトのクエリは空）。
- [ ] **Step 2:** 設定画面とコントローラの失敗するテストを書く。選択欄に選べるクエリだけが出る、保存できる、選べないクエリは検証エラー。ボード画面: 条件なしで既定のクエリのフィルターと表示項目を使い名前を出す、`set_filter=1` と `query_id` では使わない、使えないときは注意書きを出してステータス「すべて」で開く、子プロジェクトで親のボードを使うときも親のプロジェクトのクエリを使える。
- [ ] **Step 3:** `make test` で失敗を確かめ、マイグレーション・モデル・画面・コントローラを書いて通す。
- [ ] **Step 4:** `make test`・`make lint`、Playwright（設定タブの選択欄の表示と、既定のクエリを設定したボードの表示。データを変えるときは事前にユーザーに確認する）。
- [ ] **Step 5:** コミットする。

### Task 11: ROOT のチケット（設計メモ 4.13。ブランチ `feature/root-issue`）

**Files:**
- Create: `db/migrate/004_add_show_root_issue_to_personal_kanban_boards.rb`
- Modify: `app/models/personal_kanban_board.rb`、`lib/redmine_personal_kanban/board_form.rb`、`lib/redmine_personal_kanban/board_builder.rb`、`app/controllers/personal_kanban_boards_controller.rb`、`app/views/personal_kanban_boards/_form.html.erb`、`app/controllers/personal_kanban_controller.rb`（ROOT の一括読み込み）、`app/views/personal_kanban/_card.html.erb`、`assets/stylesheets/personal_kanban.css`、`config/locales/{ja,en}.yml`
- Test: `test/unit/personal_kanban_board_test.rb`、`test/functional/personal_kanban_controller_test.rb`、`test/functional/personal_kanban_boards_controller_test.rb`、`test/functional/project_settings_personal_kanban_tab_test.rb`

**Interfaces:**
- `personal_kanban_boards.show_root_issue`（boolean、null 不可、既定 true）。複写元の値を複写する。
- ボード画面: 表示するチケットのうち ROOT でないものの `root_id` を集め、`Issue.visible` で一度に読む（`{root_id => Issue}`）。カードには、見えた ROOT だけを件名の上に出す。

- [x] **Step 1:** 失敗するテストを書く。孫と直接の子のカードに ROOT が出る、ROOT 自身には出ない、見えない ROOT は出さない、設定で消せる、複写で値を引き継ぐ、チケットの数に比例してクエリが増えない。
- [x] **Step 2:** 実装して通す。`make test`・`make lint`、Playwright（Playwright は開発 DB へのマイグレーションの適用とコンテナの再起動の承認待ち）。
- [x] **Step 3:** コミットする。

### Task 12: コメントのサイドバー（設計メモ 4.12。ブランチ `feature/notes-sidebar`）

**Files:**
- Create: `app/controllers/personal_kanban_notes_controller.rb`、`app/views/personal_kanban_notes/show.html.erb`（部品）
- Modify: `config/routes.rb`、`init.rb`（`view_personal_kanban` の対象アクション）、`app/views/personal_kanban/show.html.erb`（サイドバーの置き場所と URL）、`assets/javascripts/personal_kanban.js`、`assets/stylesheets/personal_kanban.css`、`config/locales/{ja,en}.yml`
- Test: `test/functional/personal_kanban_notes_controller_test.rb`

**Interfaces:**
- `GET /projects/:project_id/personal_kanban/issues/:issue_id/notes`（HTML の部品）。権限は `view_personal_kanban`。チケットが見えないか、表示中のプロジェクトの配下になければ 404。
- 内容: `issue.visible_journals_with_index` のうち本文のあるものを新しい順に3件。作成者、日時、本文（`textilizable`）、チケット画面のコメントへのリンク、非公開の印。末尾に「すべて見る」。
- JS: 本体の選択の処理（document の click）が終わってから選択中のカードを数える。1枚ならそのチケットのコメントを読み込み、複数なら案内を出し、なければサイドバーの欄を隠す。読み込み中に別のカードを選んだら、古い応答は捨てる。

- [ ] **Step 1:** コントローラの失敗するテストを書く（3件の上限と順番、本文のないコメントを出さない、非公開のコメントの規則、権限と 404）。
- [ ] **Step 2:** 実装して通す。`make test`・`make lint`、Playwright（1枚・複数・選択なし、ドラッグとの関係）。
- [ ] **Step 3:** コミットする。

Task 10〜12 は、それぞれ別のブランチと PR にし、10 → 11 → 12 の順にマージする。10 と 11 はどちらもボードのテーブルと設定画面を変えるので、前の PR をマージしてから次を始める。

### Task 8: ドキュメントとリリース準備

**Files:**
- Modify: `README.md`（インストール、設定、権限、開発手順）、`CHANGELOG.md`、`TODO.md`

- [ ] **Step 1:** README を書く（jp-docs-writer サブエージェントを使う）。
- [ ] **Step 2:** `init.rb` の version を 0.1.0 にし、CHANGELOG に 0.1.0 を立てる。
- [ ] **Step 3:** コミットする。

---

## PR の分け方

GitHub Flow に従い、Task ごとにブランチと PR を分ける。Task 1 は `chore/dev-env`、それ以降は `feature/<task名>` とする。
