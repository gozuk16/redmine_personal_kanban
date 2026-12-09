# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

class PersonalKanbanBoardTest < ActiveSupport::TestCase
  fixtures :projects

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

  def test_for_project_returns_nil_without_any_board
    create_board(2)

    assert_nil PersonalKanbanBoard.for_project(Project.find(6))
  end

  # --- 検証 ---

  def test_valid_attributes_are_valid
    assert_predicate board, :valid?
  end

  def test_columns_count_must_be_between_one_and_eight
    assert_not board(columns_count: 0, lanes: []).valid?
    lanes = (1..18).map { |i| { 'key' => "k#{i}", 'name' => "枠#{i}" } }
    assert_not board(columns_count: 9, lanes: lanes).valid?
  end

  def test_lanes_length_must_be_twice_columns_count
    assert_not board(columns_count: 2).valid?
  end

  def test_lane_keys_must_be_unique
    lanes = [{ 'key' => 'k1', 'name' => 'a' }, { 'key' => 'k1', 'name' => 'b' }]

    assert_not board(lanes: lanes, closed_lane_key: nil).valid?
  end

  def test_lane_names_must_be_present
    lanes = [{ 'key' => 'k1', 'name' => 'a' }, { 'key' => 'k2', 'name' => ' ' }]

    assert_not board(lanes: lanes).valid?
  end

  def test_lane_keys_must_be_present
    lanes = [{ 'key' => 'k1', 'name' => 'a' }, { 'key' => '', 'name' => 'b' }]

    assert_not board(lanes: lanes, closed_lane_key: nil).valid?
  end

  def test_default_lane_key_must_be_a_lane
    assert_not board(default_lane_key: 'nope').valid?
  end

  def test_closed_lane_key_must_be_a_lane_when_given
    assert_not board(closed_lane_key: 'nope').valid?
    assert_predicate board(closed_lane_key: nil), :valid?
  end

  def test_closed_range_mode_must_be_days_or_this_week
    assert_predicate board(closed_range_mode: 'this_week'), :valid?
    assert_not board(closed_range_mode: 'last_week').valid?
  end

  def test_closed_range_days_must_be_at_least_one
    assert_not board(closed_range_days: 0).valid?
    assert_predicate board(closed_range_days: 1), :valid?
  end

  def test_week_start_must_be_iso_weekday
    assert_not board(week_start: nil).valid?
    assert_not board(week_start: 0).valid?
    assert_not board(week_start: 8).valid?
    assert_predicate board(week_start: 7), :valid?
  end

  def test_project_must_be_unique
    create_board(1)

    assert_not board.valid?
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

  # --- build_for ---

  def test_build_for_uses_template_without_ancestor_board
    built = with_settings(start_of_week: '3') { PersonalKanbanBoard.build_for(Project.find(1)) }

    assert_predicate built, :new_record?
    assert_equal 1, built.project_id
    assert_equal 4, built.columns_count
    assert_equal 8, built.lanes.size
    assert_equal built.lane_keys.first, built.default_lane_key
    assert_equal 'days', built.closed_range_mode
    assert_equal 7, built.closed_range_days
    assert_equal 3, built.week_start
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

  def test_build_for_generates_unique_keys
    built = PersonalKanbanBoard.build_for(Project.find(1))

    assert_equal built.lane_keys.uniq, built.lane_keys
    assert(built.lane_keys.all? { |k| k.match?(/\A\h{8}\z/) })
  end
end
