# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)
require 'minitest/mock'

class PersonalKanbanBoardTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles, :enabled_modules, :issue_statuses

  # project 1 > 5 > 6、project 1 > 3
  def create_board(project_id, **attrs)
    PersonalKanbanBoard.create!(valid_attributes(project_id).merge(attrs))
  end

  def valid_attributes(project_id)
    {
      project_id: project_id,
      columns_count: 1,
      lanes: [{ 'key' => 'k1', 'name' => '次にやる' }, { 'key' => 'k2', 'name' => 'クローズ' }],
      default_lane_key: 'k1',
      closed_lane_key: 'k2',
      week_start: 1
    }
  end

  def board(**attrs)
    PersonalKanbanBoard.new(valid_attributes(1).merge(attrs))
  end

  # --- for_project ---

  def test_for_project_returns_own_board
    own = create_board(5)
    create_board(1)

    assert_equal own, PersonalKanbanBoard.for_project(Project.find(5))
  end

  def test_for_project_returns_parent_board
    parent = create_board(1)

    assert_equal parent, PersonalKanbanBoard.for_project(Project.find(3))
  end

  def test_for_project_returns_grandparent_board
    grandparent = create_board(1)

    assert_equal grandparent, PersonalKanbanBoard.for_project(Project.find(6))
  end

  def test_for_project_prefers_nearest_ancestor
    create_board(1)
    parent = create_board(5)

    assert_equal parent, PersonalKanbanBoard.for_project(Project.find(6))
  end

  def test_for_project_ignores_sibling_and_descendant_boards
    create_board(3)
    create_board(6)

    assert_nil PersonalKanbanBoard.for_project(Project.find(5))
  end

  def test_for_project_returns_nil_without_any_board
    create_board(2)

    assert_nil PersonalKanbanBoard.for_project(Project.find(6))
  end

  # --- 検証 ---

  def assert_invalid_on(attribute, record)
    assert_not record.valid?
    assert_predicate record.errors[attribute], :present?, "#{attribute} の検証で無効になるはず: #{record.errors.full_messages}"
  end

  def eight_column_lanes
    (1..16).map { |i| { 'key' => "k#{i}", 'name' => "枠#{i}" } }
  end

  def test_valid_attributes_are_valid
    assert_predicate board, :valid?
  end

  def test_columns_count_must_be_between_one_and_eight
    assert_invalid_on :columns_count, board(columns_count: 0)
    assert_invalid_on :columns_count, board(columns_count: 9)
    assert_predicate board(columns_count: 8, lanes: eight_column_lanes), :valid?
  end

  def test_lanes_length_must_be_twice_columns_count
    assert_invalid_on :lanes, board(columns_count: 2)
  end

  def test_lane_keys_must_be_unique
    lanes = [{ 'key' => 'k1', 'name' => 'a' }, { 'key' => 'k1', 'name' => 'b' }]

    assert_invalid_on :lanes, board(lanes: lanes, closed_lane_key: nil)
  end

  def test_lane_names_must_be_present
    lanes = [{ 'key' => 'k1', 'name' => 'a' }, { 'key' => 'k2', 'name' => ' ' }]

    assert_invalid_on :lanes, board(lanes: lanes)
  end

  def test_lane_keys_must_be_present
    lanes = [{ 'key' => 'k1', 'name' => 'a' }, { 'key' => '', 'name' => 'b' }]

    assert_invalid_on :lanes, board(lanes: lanes, closed_lane_key: nil)
  end

  def test_broken_lanes_are_invalid_without_raising
    ['not json', '{"a":1}', '[1,2]', '"str"', '123', 'null', '[null,null]', '[{"key":1,"name":"a"},{}]'].each do |raw|
      record = board
      record[:lanes] = raw

      assert_invalid_on :lanes, record
      assert_equal [], record.lane_keys
      assert_equal 'k1', record.resolve_lane('k1', closed: false)
    end
  end

  def test_non_array_lanes_assignment_is_invalid_without_raising
    assert_invalid_on :lanes, board(lanes: '[{"key":"k1","name":"a"}]')
    assert_invalid_on :lanes, board(lanes: { 'key' => 'k1' })
  end

  def test_lanes_are_frozen
    assert_raises(FrozenError) { board.lanes << { 'key' => 'k3', 'name' => 'c' } }
  end

  def test_default_lane_key_must_be_a_lane
    assert_invalid_on :default_lane_key, board(default_lane_key: 'nope')
  end

  def test_closed_lane_key_must_be_a_lane_when_given
    assert_invalid_on :closed_lane_key, board(closed_lane_key: 'nope')
    assert_predicate board(closed_lane_key: nil), :valid?
  end

  def test_closed_range_mode_must_be_days_or_this_week
    assert_predicate board(closed_range_mode: 'this_week'), :valid?
    assert_invalid_on :closed_range_mode, board(closed_range_mode: 'last_week')
  end

  def test_closed_range_days_must_be_within_range
    assert_invalid_on :closed_range_days, board(closed_range_days: 0)
    assert_invalid_on :closed_range_days, board(closed_range_days: 3651)
    assert_predicate board(closed_range_days: 1), :valid?
    assert_predicate board(closed_range_days: 3650), :valid?
  end

  def test_week_start_must_be_iso_weekday
    assert_invalid_on :week_start, board(week_start: nil)
    assert_invalid_on :week_start, board(week_start: 0)
    assert_invalid_on :week_start, board(week_start: 8)
    assert_predicate board(week_start: 7), :valid?
  end

  def test_project_must_exist
    assert_invalid_on :project, board(project_id: nil)
    assert_invalid_on :project, board(project_id: 99_999)
  end

  def test_project_must_be_unique
    create_board(1)

    assert_invalid_on :project_id, board
  end

  def test_closed_range_defaults
    b = PersonalKanbanBoard.new

    assert_equal 'days', b.closed_range_mode
    assert_equal 7, b.closed_range_days
  end

  # --- 枠 ---

  def test_lanes_round_trip_through_database
    saved = create_board(1)

    assert_equal %w[k1 k2], PersonalKanbanBoard.find(saved.id).lane_keys
    assert_equal '次にやる', PersonalKanbanBoard.find(saved.id).lanes.first['name']
  end

  def test_lane_predicate
    assert board.lane?('k2')
    assert_not board.lane?('nope')
    assert_not board.lane?(nil)
  end

  def test_resolve_lane_keeps_existing_key
    assert_equal 'k1', board.resolve_lane('k1', closed: false)
    assert_equal 'k1', board.resolve_lane('k1', closed: true)
  end

  def test_resolve_lane_sends_missing_open_issue_to_default_lane
    assert_equal 'k1', board.resolve_lane('gone', closed: false)
    assert_equal 'k1', board.resolve_lane(nil, closed: false)
  end

  def test_resolve_lane_sends_missing_closed_issue_to_closed_lane
    assert_equal 'k2', board.resolve_lane('gone', closed: true)
    assert_equal 'k2', board.resolve_lane(nil, closed: true)
  end

  def test_resolve_lane_falls_back_to_default_lane_without_closed_lane
    assert_equal 'k1', board(closed_lane_key: nil).resolve_lane(nil, closed: true)
    assert_equal 'k1', board(closed_lane_key: '').resolve_lane(nil, closed: true)
  end

  # --- フォームの値の反映 ---

  def two_column_board
    PersonalKanbanBoard.new(
      project_id: 1, columns_count: 2, week_start: 1, default_lane_key: 'aaaaaaa1', closed_lane_key: 'aaaaaaa4',
      lanes: %w[aaaaaaa1 aaaaaaa2 aaaaaaa3 aaaaaaa4].map { |k| { 'key' => k, 'name' => k } }
    )
  end

  def form(**attrs)
    {
      'columns_count' => '2',
      'lanes' => %w[a b c d].each_with_index.map { |name, i| { 'key' => "aaaaaaa#{i + 1}", 'name' => name } },
      'default_lane_key' => 'aaaaaaa1', 'closed_lane_key' => 'aaaaaaa4',
      'closed_range_mode' => 'this_week', 'closed_range_days' => '3', 'week_start' => '3'
    }.merge(attrs.transform_keys(&:to_s))
  end

  def test_apply_form_sets_values
    b = two_column_board
    b.apply_form(form)

    assert_equal %w[a b c d], b.lanes.pluck('name')
    assert_equal %w[aaaaaaa1 aaaaaaa2 aaaaaaa3 aaaaaaa4], b.lane_keys
    assert_equal ['aaaaaaa1', 'aaaaaaa4', 'this_week', 3, 3],
                 [b.default_lane_key, b.closed_lane_key, b.closed_range_mode, b.closed_range_days, b.week_start]
    assert_predicate b, :valid?
  end

  def test_apply_form_with_fewer_columns_drops_right_lanes
    b = two_column_board
    b.apply_form(form(columns_count: '1'))

    assert_equal %w[aaaaaaa1 aaaaaaa3], b.lane_keys
    assert_nil b.closed_lane_key, '消えた枠を指していた終了済みの置き場は「既定の枠と同じ」に戻す'
    assert_predicate b, :valid?
  end

  def test_apply_form_moves_default_lane_to_first_when_removed
    b = two_column_board
    b.apply_form(form(columns_count: '1', default_lane_key: 'aaaaaaa2'))

    assert_equal 'aaaaaaa1', b.default_lane_key
  end

  def test_apply_form_with_more_columns_adds_new_lanes
    b = two_column_board
    ::I18n.with_locale(:ja) { b.apply_form(form(columns_count: '3')) }

    assert_equal %w[a b 新しい枠 c d 新しい枠], b.lanes.pluck('name')
    assert_equal %w[aaaaaaa1 aaaaaaa2 aaaaaaa3 aaaaaaa4], b.lane_keys.values_at(0, 1, 3, 4)
    assert_predicate b, :valid?
  end

  def test_apply_form_replaces_malformed_or_duplicate_keys
    lanes = [%w[aaaaaaa1 a], ['<x>', 'b'], %w[aaaaaaa1 c], ['', 'd']].map { |k, n| { 'key' => k, 'name' => n } }
    b = two_column_board
    b.apply_form(form(lanes: lanes))

    assert_equal 'aaaaaaa1', b.lane_keys.first
    assert(b.lane_keys.drop(1).all? { |k| k.match?(/\A\h{8}\z/) && k != 'aaaaaaa1' })
    assert_predicate b, :valid?
  end

  def test_apply_form_accepts_lanes_as_indexed_hash
    b = two_column_board
    indexed = form['lanes'].each_with_index.to_h { |lane, i| [i.to_s, lane] }
    b.apply_form(form(lanes: indexed))

    assert_equal %w[a b c d], b.lanes.pluck('name')
  end

  def test_apply_form_keeps_days_when_blank_for_this_week
    b = two_column_board
    b.closed_range_days = 5
    b.apply_form(form(closed_range_mode: 'this_week', closed_range_days: ''))

    assert_equal 5, b.closed_range_days
    assert_predicate b, :valid?
  end

  def test_apply_form_rejects_blank_days_for_recent_days
    b = two_column_board
    b.apply_form(form(closed_range_mode: 'days', closed_range_days: ''))

    assert_invalid_on :closed_range_days, b
  end

  def test_lane_names_must_not_be_too_long
    lanes = [{ 'key' => 'k1', 'name' => 'a' * 50 }, { 'key' => 'k2', 'name' => 'b' * 51 }]

    assert_invalid_on :lanes, board(lanes: lanes)
  end

  def test_apply_form_keeps_invalid_columns_count_for_validation
    b = two_column_board
    b.apply_form(form(columns_count: '9'))

    assert_invalid_on :columns_count, b
  end

  def test_apply_form_keeps_blank_name_for_validation
    lanes = form['lanes'].dup
    lanes[1] = { 'key' => 'aaaaaaa2', 'name' => ' ' }
    b = two_column_board
    b.apply_form(form(lanes: lanes))

    assert_invalid_on :lanes, b
  end

  def test_lane_error_messages_are_specific
    ::I18n.with_locale(:ja) do
      b = board(columns_count: 2)
      b.valid?
      assert_includes b.errors.full_messages, '枠 の数は列数の2倍にしてください'

      b = board(lanes: [{ 'key' => 'k1', 'name' => 'a' }, { 'key' => 'k2', 'name' => '' }])
      b.valid?
      assert_includes b.errors.full_messages, '枠 の名前をすべて入力してください'
    end
  end

  # --- build_for ---

  def test_build_for_uses_template_without_ancestor_board
    built = with_settings(start_of_week: '3') { PersonalKanbanBoard.build_for(Project.find(1)) }

    assert_predicate built, :new_record?
    assert_equal 1, built.project_id
    assert_equal 4, built.columns_count
    assert_equal 8, built.lanes.size
    assert_equal built.lane_keys[4], built.default_lane_key, '既定のテンプレートの既定の枠は「バックログ」'
    assert_equal built.lane_keys[2], built.closed_lane_key, '既定のテンプレートの終了済みの置き場は「完了（DONE）」'
    assert_equal 'days', built.closed_range_mode
    assert_equal 7, built.closed_range_days
    assert_equal 1, built.week_start, 'Redmine の週の開始曜日に関係なく月曜（ユーザー決定 2026-12-12）'
    assert_predicate built, :valid?
  end

  def test_build_for_copies_inherited_board_with_new_keys
    parent = create_board(1, closed_range_mode: 'this_week', closed_range_days: 3, week_start: 3)

    built = PersonalKanbanBoard.build_for(Project.find(6))

    assert_equal 6, built.project_id
    assert_equal 1, built.columns_count
    assert_equal(parent.lanes.pluck('name'), built.lanes.pluck('name'))
    assert_empty built.lane_keys & parent.lane_keys
    assert_equal built.lane_keys[0], built.default_lane_key
    assert_equal built.lane_keys[1], built.closed_lane_key
    assert_equal 'this_week', built.closed_range_mode
    assert_equal 3, built.closed_range_days
    assert_equal 3, built.week_start
    assert_predicate built, :valid?
  end

  def test_build_for_copies_nearest_ancestor_board
    create_board(1)
    nearest = create_board(5, lanes: [{ 'key' => 'p1', 'name' => '親' }, { 'key' => 'p2', 'name' => '親2' }],
                              default_lane_key: 'p2', closed_lane_key: nil)

    built = PersonalKanbanBoard.build_for(Project.find(6))

    assert_equal(nearest.lanes.pluck('name'), built.lanes.pluck('name'))
    assert_equal built.lane_keys[1], built.default_lane_key
    assert_nil built.closed_lane_key
    assert_predicate built, :valid?
  end

  def test_build_for_regenerates_duplicate_keys
    hexes = %w[aaaaaaaa aaaaaaaa bbbbbbbb] + (1..6).map { |i| format('%08d', i) }
    built = SecureRandom.stub(:hex, ->(_n) { hexes.shift }) { PersonalKanbanBoard.build_for(Project.find(1)) }

    assert_equal %w[aaaaaaaa bbbbbbbb], built.lane_keys.first(2)
    assert_equal built.lane_keys.uniq, built.lane_keys
  end

  def test_build_for_generates_unique_keys
    built = PersonalKanbanBoard.build_for(Project.find(1))

    assert_equal built.lane_keys.uniq, built.lane_keys
    assert(built.lane_keys.all? { |k| k.match?(/\A\h{8}\z/) })
  end

  # --- 既定のクエリ（設計メモ 4.11） ---

  def issue_query(name, project_id: 1, visibility: IssueQuery::VISIBILITY_PUBLIC, **attrs)
    IssueQuery.create!(name: name, project_id: project_id, visibility: visibility, user_id: 2, **attrs)
  end

  def test_selectable_default_queries_are_public_issue_queries_of_all_projects_or_the_project
    selectable = [issue_query('全体', project_id: nil), issue_query('自分のプロジェクト')]
    others = [issue_query('ほかのプロジェクト', project_id: 2),
              issue_query('非公開', visibility: IssueQuery::VISIBILITY_PRIVATE),
              issue_query('ロール限定', visibility: IssueQuery::VISIBILITY_ROLES, role_ids: [1]),
              TimeEntryQuery.create!(name: '時間記録', project_id: 1, visibility: IssueQuery::VISIBILITY_PUBLIC,
                                     user_id: 2)]

    # 本体の fixtures の公開クエリも入りうるので、ここで作ったものだけを見る
    ids = PersonalKanbanBoard.selectable_default_queries(Project.find(1)).ids
    selectable.each { |query| assert_includes ids, query.id, query.name }
    others.each { |query| assert_not_includes ids, query.id, query.name }
  end

  def test_default_query_may_be_blank
    assert board(default_query_id: nil).valid?
    assert board(default_query_id: '').valid?
  end

  def test_default_query_must_be_selectable
    assert board(default_query_id: issue_query('全体', project_id: nil).id).valid?
    assert board(default_query_id: issue_query('自分のプロジェクト').id).valid?

    [issue_query('ほかのプロジェクト', project_id: 2).id,
     issue_query('非公開', visibility: IssueQuery::VISIBILITY_PRIVATE).id, 0].each do |id|
      invalid = board(default_query_id: id)
      assert_not invalid.valid?, "query #{id}"
      assert invalid.errors.added?(:default_query_id, :inclusion)
    end
  end

  def test_default_query_for_returns_usable_query
    query = issue_query('自分のプロジェクト')
    target = create_board(1, default_query_id: query.id)

    assert_equal query, target.default_query_for(User.find(2))
  end

  def test_default_query_for_without_setting
    target = create_board(1)

    assert_nil target.default_query_for(User.find(2))
  end

  def test_default_query_is_unusable_after_deleted_or_made_private
    deleted = issue_query('削除する')
    target = create_board(1, default_query_id: deleted.id)
    deleted.destroy

    assert_nil target.default_query_for(User.find(2))

    private_query = issue_query('非公開にする')
    target.update!(default_query_id: private_query.id)
    private_query.update!(visibility: IssueQuery::VISIBILITY_PRIVATE)

    assert_nil target.default_query_for(User.find(2))
  end

  # project 2 は非公開のプロジェクト。匿名ユーザーはチケットを見られないので、そのクエリも見られない。
  def test_default_query_is_unusable_for_user_who_cannot_see_it
    query = issue_query('非公開のプロジェクト', project_id: 2)
    target = create_board(2, default_query_id: query.id)

    assert_equal query, target.default_query_for(User.find(1)) # admin
    assert_nil target.default_query_for(User.anonymous)
  end

  def test_build_for_copies_global_default_query
    query = issue_query('全体', project_id: nil)
    create_board(1, default_query_id: query.id)

    assert_equal query.id, PersonalKanbanBoard.build_for(Project.find(5)).default_query_id
  end

  def test_build_for_does_not_copy_default_query_of_ancestor_project
    create_board(1, default_query_id: issue_query('親のプロジェクト').id)

    built = PersonalKanbanBoard.build_for(Project.find(5))

    assert_nil built.default_query_id
    assert built.valid?
  end

  def test_build_for_template_has_no_default_query
    assert_nil PersonalKanbanBoard.build_for(Project.find(1)).default_query_id
  end

  def test_apply_form_sets_default_query
    query = issue_query('全体', project_id: nil)
    target = two_column_board

    target.apply_form(form(default_query_id: query.id.to_s))
    assert_equal query.id, target.default_query_id

    target.apply_form(form(default_query_id: ''))
    assert_nil target.default_query_id
  end

  # 設定画面の注意書き（ユーザー決定 2026-12-16）。見る人の権限には関係なく、選べる規則だけを見る。
  def test_default_query_selectable
    query = issue_query('自分のプロジェクト')
    target = create_board(1, default_query_id: query.id)

    assert target.default_query_selectable?
    query.update!(visibility: IssueQuery::VISIBILITY_PRIVATE)
    assert_not target.default_query_selectable?
    assert create_board(5).default_query_selectable? # 設定なし
  end

  # --- ROOT のチケット（設計メモ 4.13） ---

  def test_show_root_issue_defaults_to_true
    assert board.show_root_issue
    assert PersonalKanbanBoard.build_for(Project.find(1)).show_root_issue # テンプレートから作るとき
  end

  def test_build_for_copies_show_root_issue
    create_board(1, show_root_issue: false)

    assert_not PersonalKanbanBoard.build_for(Project.find(5)).show_root_issue
  end

  def test_apply_form_sets_show_root_issue
    target = two_column_board

    target.apply_form(form(show_root_issue: '0'))
    assert_not target.show_root_issue

    target.apply_form(form(show_root_issue: '1'))
    assert target.show_root_issue
  end

  # 作り込んだリクエストで空が送られても、保存で例外にせず検証で無効にする
  def test_show_root_issue_must_be_true_or_false
    invalid = board(show_root_issue: '')

    assert_not invalid.valid?
    assert invalid.errors.of_kind?(:show_root_issue, :inclusion)
  end

  # 送られなければ今の値を残す
  def test_apply_form_without_show_root_issue_keeps_value
    target = two_column_board
    target.show_root_issue = false

    target.apply_form(form)

    assert_not target.show_root_issue
  end

  # --- 親子をまとめる（設計メモ 4.32） ---

  def test_group_family_defaults_to_true
    assert board.group_family
    assert PersonalKanbanBoard.build_for(Project.find(1)).group_family # テンプレートから作るとき
  end

  def test_build_for_copies_group_family
    create_board(1, group_family: false)

    assert_not PersonalKanbanBoard.build_for(Project.find(5)).group_family
  end

  def test_apply_form_sets_group_family
    target = two_column_board

    target.apply_form(form(group_family: '0'))
    assert_not target.group_family

    target.apply_form(form(group_family: '1'))
    assert target.group_family
  end

  # 作り込んだリクエストで空が送られても、保存で例外にせず検証で無効にする
  def test_group_family_must_be_true_or_false
    invalid = board(group_family: '')

    assert_not invalid.valid?
    assert invalid.errors.of_kind?(:group_family, :inclusion)
  end

  # 送られなければ今の値を残す
  def test_apply_form_without_group_family_keeps_value
    target = two_column_board
    target.group_family = false

    target.apply_form(form)

    assert_not target.group_family
  end

  # --- 進行中チケットの枠と、進行中とみなすステータス（設計メモ 4.20） ---

  def test_in_progress_lane_key_must_be_a_lane_when_given
    assert_predicate board(in_progress_lane_key: nil), :valid?
    assert_predicate board(in_progress_lane_key: 'k1'), :valid?
    assert_invalid_on :in_progress_lane_key, board(in_progress_lane_key: 'nope')
  end

  def test_in_progress_status_ids_round_trip_and_default_to_empty
    created = create_board(1, in_progress_status_ids: [2, 4])

    assert_equal [2, 4], PersonalKanbanBoard.find(created.id).in_progress_status_ids
    assert_equal [], board.in_progress_status_ids
  end

  def test_in_progress_status_ids_must_be_integers
    ['["x"]', '{broken'].each do |raw|
      broken = board
      broken[:in_progress_status_ids] = raw
      assert_invalid_on :in_progress_status_ids, broken
    end
  end

  def test_rule_lane_key
    b = board(lanes: %w[k1 k2 k3].map { |k| { 'key' => k, 'name' => k } }, closed_lane_key: 'k2',
              in_progress_lane_key: 'k3')

    assert_equal 'k1', b.rule_lane_key(closed: false, in_progress: false)
    assert_equal 'k3', b.rule_lane_key(closed: false, in_progress: true)
    assert_equal 'k2', b.rule_lane_key(closed: true, in_progress: true)
  end

  def test_rule_lane_key_falls_back_to_new_issue_lane
    b = board(closed_lane_key: nil, in_progress_lane_key: nil)

    assert_equal 'k1', b.rule_lane_key(closed: false, in_progress: true)
    assert_equal 'k1', b.rule_lane_key(closed: true, in_progress: false)
  end

  def test_apply_form_sets_in_progress_lane_and_statuses
    b = two_column_board
    b.apply_form(form(in_progress_lane_key: 'aaaaaaa2', in_progress_status_ids: ['', '4', '2', '5']))

    assert_equal 'aaaaaaa2', b.in_progress_lane_key
    assert_equal [2, 4], b.in_progress_status_ids, '終了のステータス（5）と空の値は外す'
    assert_predicate b, :valid?
  end

  def test_apply_form_with_unknown_or_blank_in_progress_lane_means_same_as_new_issue_lane
    b = two_column_board
    b.apply_form(form(in_progress_lane_key: 'zzzzzzzz'))
    assert_nil b.in_progress_lane_key

    b.apply_form(form(in_progress_lane_key: ''))
    assert_nil b.in_progress_lane_key
  end

  def test_apply_form_drops_in_progress_lane_removed_by_fewer_columns
    b = two_column_board
    b.apply_form(form(columns_count: '1', in_progress_lane_key: 'aaaaaaa2'))

    assert_nil b.in_progress_lane_key
  end

  def test_apply_form_without_in_progress_statuses_keeps_value
    b = two_column_board
    b.in_progress_status_ids = [2]
    b.apply_form(form)

    assert_equal [2], b.in_progress_status_ids
  end

  def test_build_for_copies_in_progress_lane_and_statuses
    lanes = [{ 'key' => 'k1', 'name' => 'a' }, { 'key' => 'k2', 'name' => 'b' }, { 'key' => 'k3', 'name' => 'c' },
             { 'key' => 'k4', 'name' => 'd' }]
    create_board(1, columns_count: 2, lanes: lanes, in_progress_lane_key: 'k3', in_progress_status_ids: [2])

    built = PersonalKanbanBoard.build_for(Project.find(6))

    assert_equal built.lane_keys[2], built.in_progress_lane_key
    assert_equal [2], built.in_progress_status_ids
    assert_predicate built, :valid?
  end

  def test_build_for_copies_blank_in_progress_lane
    create_board(1)

    assert_nil PersonalKanbanBoard.build_for(Project.find(6)).in_progress_lane_key
  end

  # --- 並び順（設計メモ 4.22） ---

  def test_sort_orders_default_to_id_asc_and_updated_on_desc
    created = create_board(1)

    assert_equal %w[id_asc updated_on_desc updated_on_desc],
                 [created.default_sort_order, created.in_progress_sort_order, created.closed_sort_order]
  end

  def test_sort_orders_must_be_known
    %i[default_sort_order in_progress_sort_order closed_sort_order].each do |attr|
      assert_invalid_on attr, board(attr => 'title_asc')
      assert_invalid_on attr, board(attr => nil)
    end
  end

  def test_apply_form_sets_sort_orders
    b = two_column_board
    b.apply_form(form(default_sort_order: 'updated_on_asc', in_progress_sort_order: 'id_desc',
                      closed_sort_order: 'id_asc'))

    assert_equal %w[updated_on_asc id_desc id_asc],
                 [b.default_sort_order, b.in_progress_sort_order, b.closed_sort_order]
    assert_predicate b, :valid?
  end

  def test_build_for_copies_sort_orders
    create_board(1, default_sort_order: 'id_desc', in_progress_sort_order: 'updated_on_asc',
                    closed_sort_order: 'id_asc')

    built = PersonalKanbanBoard.build_for(Project.find(5))

    assert_equal %w[id_desc updated_on_asc id_asc],
                 [built.default_sort_order, built.in_progress_sort_order, built.closed_sort_order]
  end

  def test_apply_form_keeps_sort_orders_when_not_posted
    b = two_column_board
    b.default_sort_order = 'id_desc'
    b.apply_form(form)

    assert_equal 'id_desc', b.default_sort_order
  end
end
