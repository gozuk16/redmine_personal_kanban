# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

class TemplateTest < ActiveSupport::TestCase
  fixtures :projects, :issue_statuses

  def normalize(raw)
    ::I18n.with_locale(:ja) { RedminePersonalKanban::Template.normalize(raw) }
  end

  def builtin
    normalize(nil)
  end

  def test_builtin_template_has_closed_lane_on_done
    assert_equal 4, builtin['columns_count']
    assert_equal 8, builtin['lanes'].size
    assert_equal '完了（DONE）', builtin['lanes'][builtin['closed_lane_index']]
  end

  # 枠の名前の初期値（ユーザー決定 2026-12-20）。保存済みのボードと全体設定の名前は書き換えない
  def test_builtin_lane_names
    assert_equal %w[次にやる いまやってる（WIP） 完了（DONE） 差戻 バックログ 作業待ち 完了待ち 要調整], builtin['lanes']
    assert_equal ['Next', 'Doing (WIP)', 'Done (DONE)', 'Sent back', 'Backlog', 'Awaiting work', 'Awaiting completion',
                  'Needs adjustment'],
                 ::I18n.with_locale(:en) { RedminePersonalKanban::Template.normalize(nil)['lanes'] }
  end

  def test_builtin_template_has_default_lane_on_backlog
    assert_equal 'バックログ', builtin['lanes'][builtin['default_lane_index']]
  end

  def test_valid_template_is_kept
    raw = { 'columns_count' => '1', 'lanes' => %w[やる 済み], 'default_lane_index' => '0', 'closed_lane_index' => '1' }

    assert_equal({ 'columns_count' => 1, 'lanes' => %w[やる 済み], 'default_lane_index' => 0, 'closed_lane_index' => 1,
                   'in_progress_lane_index' => nil, 'in_progress_status_ids' => [],
                   'default_sort_order' => 'id_asc', 'in_progress_sort_order' => 'updated_on_desc',
                   'closed_sort_order' => 'updated_on_desc' },
                 normalize(raw))
  end

  def test_missing_default_lane_index_means_none
    raw = { 'columns_count' => '1', 'lanes' => %w[やる 済み] }

    assert_nil normalize(raw)['default_lane_index']
  end

  def test_blank_closed_lane_index_means_none
    raw = { 'columns_count' => '1', 'lanes' => %w[やる 済み], 'closed_lane_index' => '' }

    assert_nil normalize(raw)['closed_lane_index']
  end

  def test_changed_columns_count_reshapes_lanes_and_closed_lane
    # 保存前の画面は 2 列（上段 a b、下段 c d）。列数を 1 にして保存した。
    raw = { 'columns_count' => '1', 'lanes' => %w[a b c d], 'default_lane_index' => '0', 'closed_lane_index' => '2' }

    assert_equal({ 'columns_count' => 1, 'lanes' => %w[a c], 'default_lane_index' => 0, 'closed_lane_index' => 1,
                   'in_progress_lane_index' => nil, 'in_progress_status_ids' => [],
                   'default_sort_order' => 'id_asc', 'in_progress_sort_order' => 'updated_on_desc',
                   'closed_sort_order' => 'updated_on_desc' },
                 normalize(raw))
  end

  def test_more_columns_moves_default_lane_with_its_row
    # 保存前の画面は 1 列（上段 a、下段 b）。列数を 2 にして保存した。
    raw = { 'columns_count' => '2', 'lanes' => %w[a b], 'default_lane_index' => '1' }

    assert_equal 2, normalize(raw)['default_lane_index']
  end

  def test_invalid_default_lane_index_means_none
    ['', '9', 'abc', '-1'].each do |value|
      raw = { 'columns_count' => '1', 'lanes' => %w[a b], 'default_lane_index' => value }

      assert_nil normalize(raw)['default_lane_index'], value.inspect
    end
  end

  def test_default_lane_removed_by_fewer_columns_becomes_none
    raw = { 'columns_count' => '1', 'lanes' => %w[a b c d], 'default_lane_index' => '3' }

    assert_nil normalize(raw)['default_lane_index']
  end

  def test_closed_lane_removed_by_fewer_columns_becomes_none
    raw = { 'columns_count' => '1', 'lanes' => %w[a b c d], 'closed_lane_index' => '1' }

    assert_nil normalize(raw)['closed_lane_index']
  end

  def test_more_columns_adds_new_lanes
    raw = { 'columns_count' => '2', 'lanes' => %w[a b] }

    assert_equal %w[a 新しい枠 b 新しい枠], normalize(raw)['lanes']
  end

  def test_blank_names_become_new_lane_name
    raw = { 'columns_count' => '1', 'lanes' => ['a', ' '] }

    assert_equal %w[a 新しい枠], normalize(raw)['lanes']
  end

  def test_out_of_range_columns_count_keeps_lane_layout
    raw = { 'columns_count' => '9', 'lanes' => %w[a b] }

    assert_equal 1, normalize(raw)['columns_count']
  end

  def test_unreadable_template_falls_back_to_builtin
    [nil, '', 'x', [], { 'lanes' => 'x' }, { 'lanes' => %w[a b c] }, { 'lanes' => [] },
     { 'lanes' => Array.new(18, 'a') }].each do |raw|
      assert_equal builtin, normalize(raw), raw.inspect
    end
  end

  def test_board_built_from_template_uses_closed_lane
    with_settings plugin_redmine_personal_kanban: {
      'default_template' => { 'columns_count' => '1', 'lanes' => %w[やる 済み], 'closed_lane_index' => '1' }
    } do
      board = PersonalKanbanBoard.build_for(Project.find(1))

      assert_equal %w[やる 済み], board.lanes.pluck('name')
      assert_equal board.lane_keys[1], board.closed_lane_key
    end
  end

  def test_board_built_from_template_uses_default_lane
    with_settings plugin_redmine_personal_kanban: {
      'default_template' => { 'columns_count' => '1', 'lanes' => %w[やる 済み], 'default_lane_index' => '1' }
    } do
      board = PersonalKanbanBoard.build_for(Project.find(1))

      assert_equal board.lane_keys[1], board.default_lane_key
    end
  end

  def test_board_built_from_template_without_default_lane_uses_first_lane
    with_settings plugin_redmine_personal_kanban: {
      'default_template' => { 'columns_count' => '1', 'lanes' => %w[やる バックログ] }
    } do
      board = PersonalKanbanBoard.build_for(Project.find(1))

      assert_equal board.lane_keys[0], board.default_lane_key, '名前が「バックログ」でも、設定がなければ先頭'
    end
  end

  # --- 進行中チケットの枠と、進行中とみなすステータス（設計メモ 4.20） ---

  def test_builtin_template_has_in_progress_lane_on_doing
    assert_equal 'いまやってる（WIP）', builtin['lanes'][builtin['in_progress_lane_index']]
  end

  def test_builtin_in_progress_statuses_match_names
    IssueStatus.find(2).update!(name: '進行中')

    assert_equal [2], builtin['in_progress_status_ids']
  end

  # 進行中の枠ができる前に保存した全体設定は、進行中の枠を「新規チケットの枠と同じ」にし、ステータスは名前で選ぶ
  def test_template_saved_before_in_progress_lane_has_none
    IssueStatus.find(2).update!(name: 'In Progress')
    template = normalize('columns_count' => '1', 'lanes' => %w[a b], 'default_lane_index' => '0')

    assert_nil template['in_progress_lane_index']
    assert_equal [2], template['in_progress_status_ids']
  end

  def test_saved_in_progress_lane_and_statuses_are_kept
    template = normalize('columns_count' => '1', 'lanes' => %w[a b], 'in_progress_lane_index' => '1',
                         'in_progress_status_ids' => ['', '4', '2'])

    assert_equal 1, template['in_progress_lane_index']
    assert_equal [2, 4], template['in_progress_status_ids']
  end

  # 全部外して保存したら、名前で選び直さない
  def test_saved_empty_in_progress_statuses_stay_empty
    IssueStatus.find(2).update!(name: '進行中')
    template = normalize('columns_count' => '1', 'lanes' => %w[a b], 'in_progress_status_ids' => [''])

    assert_equal [], template['in_progress_status_ids']
  end

  def test_in_progress_lane_follows_column_change_and_is_dropped_when_removed
    moved = normalize('columns_count' => '2', 'lanes' => %w[a b], 'in_progress_lane_index' => '1')
    removed = normalize('columns_count' => '1', 'lanes' => %w[a b c d], 'in_progress_lane_index' => '1')

    assert_equal 'b', moved['lanes'][moved['in_progress_lane_index']]
    assert_nil removed['in_progress_lane_index']
  end

  def test_board_built_from_template_uses_in_progress_lane_and_statuses
    with_settings plugin_redmine_personal_kanban: {
      'default_template' => { 'columns_count' => '1', 'lanes' => %w[やる 済み], 'in_progress_lane_index' => '1',
                              'in_progress_status_ids' => %w[2 3] }
    } do
      board = PersonalKanbanBoard.build_for(Project.find(1))

      assert_equal board.lane_keys[1], board.in_progress_lane_key
      assert_equal [2, 3], board.in_progress_status_ids
    end
  end

  def test_board_built_from_builtin_template_uses_doing_lane
    board = ::I18n.with_locale(:ja) { PersonalKanbanBoard.build_for(Project.find(1)) }

    assert_equal 'いまやってる（WIP）', board.lanes.find { |lane| lane['key'] == board.in_progress_lane_key }['name']
  end

  # --- 並び順（設計メモ 4.22） ---

  def test_builtin_template_has_default_sort_orders
    assert_equal %w[id_asc updated_on_desc updated_on_desc],
                 builtin.values_at('default_sort_order', 'in_progress_sort_order', 'closed_sort_order')
  end

  def test_saved_sort_orders_are_kept_and_unknown_or_missing_fall_back_to_default
    template = normalize('columns_count' => '1', 'lanes' => %w[a b], 'default_sort_order' => 'updated_on_asc',
                         'in_progress_sort_order' => 'id_desc', 'closed_sort_order' => 'nope')

    assert_equal %w[updated_on_asc id_desc updated_on_desc],
                 template.values_at('default_sort_order', 'in_progress_sort_order', 'closed_sort_order')
  end

  def test_board_built_from_template_uses_sort_orders
    with_settings plugin_redmine_personal_kanban: {
      'default_template' => { 'columns_count' => '1', 'lanes' => %w[やる 済み], 'default_sort_order' => 'id_desc',
                              'in_progress_sort_order' => 'id_asc', 'closed_sort_order' => 'updated_on_asc' }
    } do
      board = PersonalKanbanBoard.build_for(Project.find(1))

      assert_equal %w[id_desc id_asc updated_on_asc],
                   [board.default_sort_order, board.in_progress_sort_order, board.closed_sort_order]
    end
  end
end
