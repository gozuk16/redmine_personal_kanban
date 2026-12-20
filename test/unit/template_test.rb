# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

class TemplateTest < ActiveSupport::TestCase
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

    assert_equal({ 'columns_count' => 1, 'lanes' => %w[やる 済み], 'default_lane_index' => 0, 'closed_lane_index' => 1 },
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

    assert_equal({ 'columns_count' => 1, 'lanes' => %w[a c], 'default_lane_index' => 0, 'closed_lane_index' => 1 },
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
end
