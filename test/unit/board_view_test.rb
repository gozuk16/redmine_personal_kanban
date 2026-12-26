# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

class BoardViewTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :groups_users, :members, :member_roles, :roles,
           :trackers, :projects_trackers, :issue_statuses, :issue_categories, :enumerations,
           :issues, :enabled_modules, :versions, :workflows, :custom_fields, :custom_fields_projects,
           :custom_fields_trackers, :custom_values

  # 上段: next / wip / done、下段: back / review / wait
  def setup
    @board = PersonalKanbanBoard.new(
      project_id: 1, columns_count: 3,
      lanes: %w[next wip done back review wait].map { |key| { 'key' => key, 'name' => key } },
      default_lane_key: 'next', closed_lane_key: 'done', week_start: 1
    )
    @jsmith = User.find(2)
    @dlopper = User.find(3)
  end

  def issue(id, assigned_to: nil, closed: false)
    Issue.find(id).tap do |issue|
      issue.assigned_to = assigned_to
      issue.status = IssueStatus.where(is_closed: closed).order(:id).first
    end
  end

  def position(user, issue, lane_key, position)
    PersonalKanbanPosition.new(board_project_id: 1, user_id: user.id, issue_id: issue.id,
                               lane_key: lane_key, position: position)
  end

  def view(issues, positions: [], row_field: 'assigned_to', current_user: @jsmith, row_group: nil)
    RedminePersonalKanban::BoardView.new(board: @board, issues: issues, row_field: row_field,
                                         positions: positions, current_user: current_user, row_group: row_group)
  end

  # { 行の principal（nil は未割り当て）=> { lane_key => [issue_id, ...] } }。空の枠は省く。
  def layout(board_view)
    board_view.rows.to_h do |row|
      [row.principal, row.lanes.reject { |_, issues| issues.empty? }.transform_values { |issues| issues.map(&:id) }]
    end
  end

  def user_field(multiple: true)
    IssueCustomField.create!(name: 'レビュアー', field_format: 'user', multiple: multiple, is_for_all: true,
                             trackers: Tracker.all)
  end

  # --- 行 ---

  def test_rows_by_assignee
    rows = layout(view([issue(1, assigned_to: @jsmith), issue(2, assigned_to: @dlopper)]))

    assert_equal({ @jsmith => { 'next' => [1] }, @dlopper => { 'next' => [2] } }, rows)
  end

  def test_issue_appears_in_each_row_of_multi_valued_user_field
    field = user_field
    reviewed = issue(1)
    reviewed.custom_field_values = { field.id => [@jsmith.id.to_s, @dlopper.id.to_s] }

    rows = layout(view([reviewed], row_field: "cf_#{field.id}"))

    assert_equal({ @jsmith => { 'next' => [1] }, @dlopper => { 'next' => [1] } }, rows)
  end

  def test_positions_are_independent_per_row
    field = user_field
    issues = [issue(1), issue(2)]
    issues.each { |i| i.custom_field_values = { field.id => [@jsmith.id.to_s, @dlopper.id.to_s] } }
    positions = [position(@jsmith, issues[0], 'wip', 1), position(@dlopper, issues[0], 'review', 1),
                 position(@dlopper, issues[1], 'review', 2)]

    rows = layout(view(issues, positions: positions, row_field: "cf_#{field.id}"))

    assert_equal({ 'wip' => [1], 'next' => [2] }, rows[@jsmith])
    assert_equal({ 'review' => [1, 2] }, rows[@dlopper])
  end

  def test_issue_without_value_goes_to_unassigned_row_that_is_not_sortable
    board_view = view([issue(1, assigned_to: @jsmith), issue(2)])
    unassigned = board_view.rows.last

    assert_nil unassigned.principal
    assert_not unassigned.sortable?
    assert board_view.rows.first.sortable?
    assert_equal [2], unassigned.lanes['next'].map(&:id)
  end

  def test_unassigned_row_ignores_positions
    unassigned = issue(2)
    positions = [PersonalKanbanPosition.new(board_project_id: 1, user_id: 0, issue_id: 2, lane_key: 'wip', position: 1)]

    assert_equal({ nil => { 'next' => [2] } }, layout(view([unassigned], positions: positions)))
  end

  def test_group_is_one_row
    group = Group.find(10)

    rows = layout(view([issue(1, assigned_to: group), issue(2, assigned_to: group)]))

    assert_equal({ group => { 'next' => [1, 2] } }, rows)
  end

  def test_row_order_is_current_user_then_names_then_unassigned
    admin = User.find(1) # Redmine Admin
    issues = [issue(1), issue(2, assigned_to: admin), issue(3, assigned_to: @jsmith), issue(5, assigned_to: @dlopper)]

    principals = view(issues, current_user: @jsmith).rows.map(&:principal)

    assert_equal [@jsmith, @dlopper, admin, nil], principals
  end

  def test_every_lane_is_present_even_when_empty
    row = view([issue(1, assigned_to: @jsmith)]).rows.first

    assert_equal @board.lane_keys, row.lanes.keys
  end

  # --- 枠と枠内の順 ---

  def test_positioned_cards_first_by_position_then_unpositioned_by_issue_id
    issues = [3, 1, 2, 5].map { |id| issue(id, assigned_to: @jsmith) }
    positions = [position(@jsmith, issues[0], 'next', 2), position(@jsmith, issues[3], 'next', 1)]

    assert_equal({ 'next' => [5, 3, 1, 2] }, layout(view(issues, positions: positions))[@jsmith])
  end

  def test_same_position_is_ordered_by_issue_id
    issues = [issue(3, assigned_to: @jsmith), issue(2, assigned_to: @jsmith)]
    positions = issues.map { |i| position(@jsmith, i, 'wip', 1) }

    assert_equal({ 'wip' => [2, 3] }, layout(view(issues, positions: positions))[@jsmith])
  end

  def test_position_in_removed_lane_goes_to_end_of_default_lane
    issues = [issue(1, assigned_to: @jsmith), issue(2, assigned_to: @jsmith), issue(3, assigned_to: @jsmith)]
    positions = [position(@jsmith, issues[0], 'gone', 1), position(@jsmith, issues[2], 'next', 1)]

    assert_equal({ 'next' => [3, 1, 2] }, layout(view(issues, positions: positions))[@jsmith])
  end

  def test_closed_issue_without_position_goes_to_closed_lane
    issues = [issue(1, assigned_to: @jsmith, closed: true), issue(2, assigned_to: @jsmith)]

    assert_equal({ 'done' => [1], 'next' => [2] }, layout(view(issues))[@jsmith])
  end

  def test_closed_issue_with_position_stays_in_its_lane
    closed = issue(1, assigned_to: @jsmith, closed: true)

    assert_equal({ 'wip' => [1] }, layout(view([closed], positions: [position(@jsmith, closed, 'wip', 1)]))[@jsmith])
  end

  def test_closed_issue_in_removed_lane_goes_to_closed_lane
    closed = issue(1, assigned_to: @jsmith, closed: true)

    assert_equal({ 'done' => [1] }, layout(view([closed], positions: [position(@jsmith, closed, 'gone', 1)]))[@jsmith])
  end

  def test_position_of_other_row_is_not_used
    mine = issue(1, assigned_to: @jsmith)

    assert_equal({ 'next' => [1] }, layout(view([mine], positions: [position(@dlopper, mine, 'wip', 1)]))[@jsmith])
  end

  # --- 行のグループ（設計メモ 4.24） ---

  # dlopper（3）と rhill（4）をメンバーにした選択用のグループ
  def selection_group
    Group.create!(lastname: '選択用').tap { |group| group.users << [@dlopper, User.find(4)] }
  end

  def test_row_group_keeps_rows_of_members_and_the_group_itself
    group = selection_group
    other_group = Group.find(10)
    issues = [issue(1, assigned_to: @dlopper), issue(2, assigned_to: @jsmith), issue(3, assigned_to: group),
              issue(5, assigned_to: other_group), issue(6), issue(7, assigned_to: User.find(4))]

    rows = view(issues, row_group: group).rows.map(&:principal)

    # 自分（jsmith）もメンバーでなければ隠す。ほかのグループと未割り当ての行も隠す（Q8-4・5・6 の A）
    assert_equal [@dlopper, User.find(4), group].sort_by(&:id), rows.sort_by(&:id)
  end

  def test_without_row_group_all_rows_are_shown
    issues = [issue(1, assigned_to: @dlopper), issue(2), issue(3, assigned_to: Group.find(10))]

    assert_equal 3, view(issues).rows.size
  end

  # 複数の値を持つチケットは、メンバーの行にだけ出る
  def test_multi_valued_issue_appears_only_in_member_rows
    group = selection_group
    field = user_field
    target = Issue.find(1).tap { |i| i.custom_field_values = { field.id => %w[2 3] } }
    target.save!

    layout = layout(view([target], row_field: "cf_#{field.id}", current_user: User.find(1), row_group: group))

    assert_equal({ @dlopper => { 'next' => [1] } }, layout)
  end

  # --- 同じ枠の親子（設計メモ 4.32） ---

  # 1 > 2 > 3 の木にした、同じ担当者のチケット。7 は関係ない。
  def family
    { 1 => [1, 6], 2 => [2, 5], 3 => [3, 4] }.map do |id, (lft, rgt)|
      issue(id, assigned_to: @jsmith).tap { |member| member.attributes = { root_id: 1, lft: lft, rgt: rgt } }
    end + [issue(7, assigned_to: @jsmith).tap { |other| other.attributes = { root_id: 7, lft: 1, rgt: 2 } }]
  end

  def family_positions(issues, ids_by_lane)
    by_id = issues.index_by(&:id)
    ids_by_lane.flat_map do |lane, ids|
      ids.each.with_index(1).map { |id, index| position(@jsmith, by_id[id], lane, index) }
    end
  end

  def test_families_are_grouped_in_a_lane
    issues = family
    positions = family_positions(issues, 'next' => [3, 1, 7, 2])

    assert_equal({ @jsmith => { 'next' => [1, 2, 3, 7] } }, layout(view(issues, positions: positions)))
  end

  # 別の枠にある子は、そのままの枠に出す
  def test_families_are_not_grouped_across_lanes
    issues = family
    positions = family_positions(issues, 'next' => [7, 1], 'wip' => [3, 2])

    assert_equal({ @jsmith => { 'next' => [7, 1], 'wip' => [2, 3] } }, layout(view(issues, positions: positions)))
  end

  def test_unplaced_child_is_shown_below_its_parent
    issues = family
    positions = family_positions(issues, 'next' => [1, 7])

    assert_equal [1, 2, 3, 7], layout(view(issues, positions: positions))[@jsmith]['next']
  end

  # まとめる前の順。画面は、親が出ていった枠をこの順からまとめ直す（1 が別の枠へ出ると、7, 2, 3 になる）
  def test_orders_are_positions_before_grouping
    issues = family
    row = view(issues, positions: family_positions(issues, 'next' => [1, 7, 2], 'wip' => [])).rows.first

    assert_equal [1, 2, 3, 7], row.lanes['next'].map(&:id)
    assert_equal({ 1 => 0, 7 => 1, 2 => 2, 3 => 3 }, row.orders)

    moved = view(issues, positions: family_positions(issues, 'next' => [7, 2], 'wip' => [1])).rows.first
    assert_equal [7, 2, 3], moved.lanes['next'].map(&:id)
  end

  def test_families_are_not_grouped_when_turned_off
    @board.group_family = false
    issues = family
    board_view = view(issues, positions: family_positions(issues, 'next' => [3, 1, 7, 2]))

    assert_equal [3, 1, 7, 2], layout(board_view)[@jsmith]['next']
    assert_equal [], board_view.families.ancestor_ids(3)
    assert_equal({}, board_view.rows.first.orders)
  end
end
