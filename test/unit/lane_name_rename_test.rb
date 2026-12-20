# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)
require File.expand_path('../../db/migrate/006_rename_default_lane_names', __dir__)

# 0.1.x の枠の名前の初期値を書き換えるマイグレーション（ユーザー決定 2026-12-20）。
class LaneNameRenameTest < ActiveSupport::TestCase
  fixtures :projects

  OLD_JA = %w[次にやる いまやってる（WIP） クローズ（DONE） 差戻 バックログ レビュー待ち クローズ待ち 要調整].freeze
  NEW_JA = %w[次にやる いまやってる（WIP） 完了（DONE） 差戻 バックログ 作業待ち 完了待ち 要調整].freeze
  OLD_EN = ['Next', 'Doing (WIP)', 'Closed (DONE)', 'Sent back', 'Backlog', 'Awaiting review', 'Awaiting close',
            'Needs adjustment'].freeze
  NEW_EN = ['Next', 'Doing (WIP)', 'Done (DONE)', 'Sent back', 'Backlog', 'Awaiting work', 'Awaiting completion',
            'Needs adjustment'].freeze

  def teardown
    Setting.clear_cache
  end

  def create_board(project_id, names)
    lanes = names.each_with_index.map { |name, i| { 'key' => format('%08x', i), 'name' => name } }
    PersonalKanbanBoard.create!(project_id: project_id, columns_count: names.size / 2, lanes: lanes,
                                default_lane_key: (lanes[4] || lanes[0])['key'], closed_lane_key: lanes[2]['key'],
                                week_start: 1)
  end

  def lane_names(board)
    board.reload.lanes.pluck('name')
  end

  def migrate(direction)
    ActiveRecord::Migration.suppress_messages { RenameDefaultLaneNames.new.public_send(direction) }
  end

  def save_template(names)
    Setting.plugin_redmine_personal_kanban = { 'default_template' => { 'columns_count' => '4', 'lanes' => names,
                                                                       'default_lane_index' => '4',
                                                                       'closed_lane_index' => '2' },
                                               'status_colors' => { '1' => '#112233' } }
  end

  def template_lanes
    Setting.clear_cache
    Setting.plugin_redmine_personal_kanban['default_template']['lanes']
  end

  def test_up_renames_only_exact_old_default_names_of_boards
    ja = create_board(1, OLD_JA)
    en = create_board(2, OLD_EN)
    custom = create_board(3, ['レビュー待ち ', 'クローズ', '作業中', 'Awaiting Review'])

    migrate(:up)

    assert_equal NEW_JA, lane_names(ja)
    assert_equal NEW_EN, lane_names(en)
    assert_equal ['レビュー待ち ', 'クローズ', '作業中', 'Awaiting Review'], lane_names(custom)
  end

  def test_up_keeps_lane_keys_default_and_closed_lane_and_positions
    board = create_board(1, OLD_JA)
    keys = board.lane_keys
    PersonalKanbanPosition.create!(board_project_id: 1, user_id: 2, issue_id: 1, lane_key: keys[5], position: 1)

    migrate(:up)

    board.reload
    assert_equal keys, board.lane_keys
    assert_equal [keys[4], keys[2]], [board.default_lane_key, board.closed_lane_key]
    assert_equal keys[5], PersonalKanbanPosition.find_by(issue_id: 1).lane_key
  end

  def test_up_renames_saved_template_and_keeps_other_settings
    save_template(OLD_JA.first(4) + ['自分の枠'] + OLD_EN.last(3))

    migrate(:up)

    assert_equal NEW_JA.first(4) + ['自分の枠'] + NEW_EN.last(3), template_lanes
    settings = Setting.plugin_redmine_personal_kanban
    assert_equal '2', settings['default_template']['closed_lane_index']
    assert_equal({ '1' => '#112233' }, settings['status_colors'].to_h)
  end

  def test_up_does_not_save_settings_that_were_never_saved
    migrate(:up)

    assert_not Setting.exists?(name: 'plugin_redmine_personal_kanban')
  end

  def test_up_skips_template_and_boards_with_malformed_lanes
    Setting.plugin_redmine_personal_kanban = { 'default_template' => 'broken' }
    board = create_board(1, OLD_JA)
    board.update_column(:lanes, 'not json')

    migrate(:up)

    Setting.clear_cache
    assert_equal 'broken', Setting.plugin_redmine_personal_kanban['default_template']
    assert_equal 'not json', board.reload[:lanes]
  end

  def test_down_restores_old_names_of_exact_matches
    board = create_board(1, NEW_JA)
    save_template(NEW_EN)

    migrate(:down)

    assert_equal OLD_JA, lane_names(board)
    assert_equal OLD_EN, template_lanes
  end

  def test_up_then_down_is_round_trip
    board = create_board(1, OLD_JA)
    save_template(OLD_EN)

    migrate(:up)
    migrate(:down)

    assert_equal OLD_JA, lane_names(board)
    assert_equal OLD_EN, template_lanes
  end
end
