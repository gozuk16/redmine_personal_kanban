# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)
require File.expand_path('../../db/migrate/011_set_default_in_progress_lane', __dir__)

# 進行中チケットの枠が「ない」か「空」の全体設定のテンプレートとボードに、名前が「いまやってる（WIP）」か「Doing (WIP)」と
# 完全一致する枠がちょうど 1 つあれば、それを進行中の枠にするマイグレーション（ユーザー決定 2026-12-20。Q9-1・Q9-2 の A）。
class InProgressLaneDefaultTest < ActiveSupport::TestCase
  fixtures :projects

  JA = %w[次にやる いまやってる（WIP） 完了（DONE） 差戻 バックログ 作業待ち 完了待ち 要調整].freeze
  EN = ['Next', 'Doing (WIP)', 'Done (DONE)', 'Sent back', 'Backlog', 'Awaiting work', 'Awaiting completion',
        'Needs adjustment'].freeze

  def teardown
    Setting.clear_cache
  end

  def create_board(project_id, names, in_progress_index: nil)
    lanes = names.each_with_index.map { |name, i| { 'key' => format('%08x', i), 'name' => name } }
    PersonalKanbanBoard.create!(project_id: project_id, columns_count: names.size / 2, lanes: lanes,
                                default_lane_key: lanes[0]['key'], closed_lane_key: lanes[2]['key'],
                                in_progress_lane_key: in_progress_index && lanes[in_progress_index]['key'],
                                week_start: 1)
  end

  def in_progress_index(board)
    board.reload
    board.lane_keys.index(board.in_progress_lane_key)
  end

  def migrate(direction)
    ActiveRecord::Migration.suppress_messages { SetDefaultInProgressLane.new.public_send(direction) }
  end

  # in_progress: :missing ならキーを持たない（0.1.x で保存したもの）
  def save_template(names, in_progress: :missing)
    template = { 'columns_count' => (names.size / 2).to_s, 'lanes' => names, 'default_lane_index' => '4',
                 'closed_lane_index' => '2' }
    template['in_progress_lane_index'] = in_progress unless in_progress == :missing
    Setting.plugin_redmine_personal_kanban = { 'default_template' => template, 'status_colors' => { '1' => '#112233' } }
  end

  def saved_template
    Setting.clear_cache
    Setting.plugin_redmine_personal_kanban['default_template']
  end

  def test_up_sets_matching_lane_of_boards_without_in_progress_lane
    ja = create_board(1, JA)
    en = create_board(2, EN)

    migrate(:up)

    assert_equal 1, in_progress_index(ja)
    assert_equal 1, in_progress_index(en)
  end

  def test_up_treats_blank_in_progress_lane_as_empty
    board = create_board(1, JA)
    board.update_column(:in_progress_lane_key, '')

    migrate(:up)

    assert_equal 1, in_progress_index(board)
  end

  def test_up_keeps_boards_with_in_progress_lane
    board = create_board(1, JA, in_progress_index: 5)

    migrate(:up)

    assert_equal 5, in_progress_index(board)
  end

  def test_up_skips_boards_without_exactly_one_match
    none = create_board(1, ['次にやる', 'いまやってる', '完了', 'Doing(WIP)'])
    two = create_board(2, ['いまやってる（WIP）', 'Doing (WIP)', '完了', 'バックログ'])

    migrate(:up)

    assert_nil none.reload.in_progress_lane_key
    assert_nil two.reload.in_progress_lane_key
  end

  def test_up_does_not_touch_other_attributes_or_positions
    board = create_board(1, JA)
    PersonalKanbanPosition.create!(board_project_id: 1, user_id: 2, issue_id: 1, lane_key: board.lane_keys[5],
                                   position: 1)
    before = board.reload.attributes.except('in_progress_lane_key')

    migrate(:up)

    assert_equal before, board.reload.attributes.except('in_progress_lane_key')
    assert_equal board.lane_keys[5], PersonalKanbanPosition.find_by(issue_id: 1).lane_key
  end

  def test_up_skips_boards_with_malformed_lanes
    board = create_board(1, JA)
    board.update_column(:lanes, 'not json')

    migrate(:up)

    assert_nil board.reload[:in_progress_lane_key]
  end

  def test_up_sets_template_without_or_with_blank_in_progress_lane
    [:missing, '', nil].each do |value|
      save_template(EN, in_progress: value)

      migrate(:up)

      assert_equal '1', saved_template['in_progress_lane_index'], value.inspect
      assert_equal '2', saved_template['closed_lane_index']
      assert_equal({ '1' => '#112233' }, Setting.plugin_redmine_personal_kanban['status_colors'].to_h)
    end
  end

  def test_up_keeps_template_with_in_progress_lane
    save_template(JA, in_progress: '5')

    migrate(:up)

    assert_equal '5', saved_template['in_progress_lane_index']
  end

  def test_up_skips_template_without_exactly_one_match
    save_template(%w[次にやる いまやってる 完了 バックログ])
    migrate(:up)
    assert_not saved_template.key?('in_progress_lane_index')

    save_template(['いまやってる（WIP）', 'Doing (WIP)', '完了', 'バックログ'], in_progress: '')
    migrate(:up)
    assert_equal '', saved_template['in_progress_lane_index']
  end

  def test_up_does_not_save_settings_that_were_never_saved
    migrate(:up)

    assert_not Setting.exists?(name: 'plugin_redmine_personal_kanban')
  end

  def test_up_skips_malformed_template
    Setting.plugin_redmine_personal_kanban = { 'default_template' => 'broken' }

    migrate(:up)

    assert_equal 'broken', saved_template
  end

  # down は、進行中の枠が名前の一致するただ 1 つの枠なら空に戻す
  def test_down_clears_matching_in_progress_lane
    board = create_board(1, JA, in_progress_index: 1)
    other = create_board(2, JA, in_progress_index: 5)
    save_template(EN, in_progress: '1')

    migrate(:down)

    assert_nil board.reload.in_progress_lane_key
    assert_equal 5, in_progress_index(other)
    assert_equal '', saved_template['in_progress_lane_index']
  end

  def test_up_then_down_is_round_trip
    board = create_board(1, JA)
    save_template(JA)

    migrate(:up)
    migrate(:down)

    assert_nil board.reload.in_progress_lane_key
    assert saved_template['in_progress_lane_index'].blank?
  end

  # テンプレートの in_progress_lane_index は、生の lanes の添字。列数を変えて保存したテンプレートも、
  # 使うときに列数に合わせて写す（Template.normalize）
  def test_up_uses_raw_index_of_template_with_changed_columns_count
    save_template(JA)
    Setting.plugin_redmine_personal_kanban = Setting.plugin_redmine_personal_kanban.to_h.merge(
      'default_template' => saved_template.merge('columns_count' => '3')
    )

    migrate(:up)

    assert_equal '1', saved_template['in_progress_lane_index']
    normalized = RedminePersonalKanban::Template.normalize(saved_template)
    assert_equal 'いまやってる（WIP）', normalized['lanes'][normalized['in_progress_lane_index']]
  end

  def test_up_keeps_template_with_out_of_range_index
    save_template(JA, in_progress: '99')

    migrate(:up)

    assert_equal '99', saved_template['in_progress_lane_index']
  end

  def test_up_is_idempotent
    board = create_board(1, JA)
    save_template(EN)

    2.times { migrate(:up) }

    assert_equal 1, in_progress_index(board)
    assert_equal '1', saved_template['in_progress_lane_index']
  end

  # 一致する枠が新規チケットの枠でも、進行中の枠にする（同じ枠が 2 つの役割を持つのは許している）
  def test_up_sets_matching_lane_even_if_it_is_default_lane
    board = create_board(1, %w[いまやってる（WIP） 次にやる 完了 バックログ])

    migrate(:up)

    assert_equal board.default_lane_key, board.reload.in_progress_lane_key
    assert board.valid?
  end

  def test_down_keeps_boards_and_template_without_exactly_one_match
    two = %w[いまやってる（WIP） 完了 バックログ 次にやる]
    board = create_board(1, two + ['Doing (WIP)', 'a', 'b', 'c'], in_progress_index: 0)
    save_template(two + ['Doing (WIP)', 'a', 'b', 'c'], in_progress: '0')

    migrate(:down)

    assert_equal 0, in_progress_index(board)
    assert_equal '0', saved_template['in_progress_lane_index']
  end
end
