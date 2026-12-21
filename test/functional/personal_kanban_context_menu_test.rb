# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# カードのメニュー（設計メモ 4.26）。本体のコンテキストメニューの先頭に、フックで項目を足す。
class PersonalKanbanContextMenuTest < Redmine::ControllerTest
  tests ContextMenusController

  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles, :groups_users,
           :enabled_modules, :trackers, :projects_trackers, :issue_statuses, :issue_categories,
           :enumerations, :issues, :versions, :workflows, :custom_fields, :custom_fields_projects,
           :custom_fields_trackers, :custom_values

  def setup
    @project = Project.find(1)
    @project.enable_module!(:personal_kanban)
    Role.find(1).add_permission!(:view_personal_kanban, :manage_own_personal_kanban)
    @request.session[:user_id] = 2 # jsmith: project 1 の Manager
    @board = PersonalKanbanBoard.create!(
      project: @project, columns_count: 2,
      lanes: %w[next wip done back].map { |key| { 'key' => key, 'name' => "枠#{key}" } },
      default_lane_key: 'next', closed_lane_key: 'done', week_start: 1
    )
  end

  # ボードの form が送る値。JS が、押したカードの行・枠と、そのカードが枠の一番上・一番下にあるかを書く。
  def board_fields(**overrides)
    { project_id: @project.id, row_user_id: 2, lane_key: 'wip', at_top: '', at_bottom: '' }.merge(overrides)
  end

  def open_menu(ids: [1], personal_kanban: board_fields)
    params = { ids: ids, back_url: '/projects/ecookbook/personal_kanban' }
    params[:personal_kanban] = personal_kanban if personal_kanban
    post :issues, params: params
    assert_response :success
  end

  def assert_no_card_menu
    assert_select '.personal-kanban-move', 0
  end

  def test_card_menu_comes_first_with_top_bottom_and_lanes
    open_menu

    assert_select 'ul:first-of-type > li:nth-child(1) > a.personal-kanban-move[data-move=top]',
                  text: ::I18n.t(:label_personal_kanban_move_to_top)
    assert_select 'ul:first-of-type > li:nth-child(2) > a.personal-kanban-move[data-move=bottom]',
                  text: ::I18n.t(:label_personal_kanban_move_to_bottom)
    assert_select 'ul:first-of-type > li:nth-child(3).folder.personal-kanban-move-lanes' do
      assert_select '> a.submenu', text: ::I18n.t(:label_personal_kanban_move_to_lane)
      assert_select 'ul a.personal-kanban-move[data-move=lane]', 3
      assert_select 'ul a.personal-kanban-move[data-move=lane][data-lane-key=next]', text: '枠next'
      assert_select 'ul a.personal-kanban-move[data-move=lane][data-lane-key=done]', text: '枠done'
      # 今の枠は、本体のステータスの今の値と同じく、印を付けて押せなくする
      assert_select 'ul a.disabled', text: '枠wip'
    end
    assert_select 'a.personal-kanban-move:not(.disabled)', 5
    # 6.x は本体の項目と同じく SVG のアイコンを付ける。5.1 はアイコンなし
    if Redmine::VERSION::MAJOR >= 6
      assert_select 'a.personal-kanban-move[data-move=top] svg use[href$=?]', '#icon--angle-up'
      assert_select 'a.personal-kanban-move[data-move=bottom] svg use[href$=?]', '#icon--angle-down'
    else
      assert_select 'a.personal-kanban-move svg', 0
    end
  end

  # 本体のメニューから開いたとき（ボードの form の値がないとき）は出さない。
  def test_no_card_menu_outside_board
    open_menu(personal_kanban: nil)

    assert_no_card_menu
  end

  # 同じ行・同じ枠の複数のカード（JS が確かめてから値を書く）。
  def test_card_menu_for_several_cards
    open_menu(ids: [1, 3])

    assert_select 'a.personal-kanban-move[data-move=top]', 1
  end

  def test_top_and_bottom_are_disabled_at_the_ends
    open_menu(personal_kanban: board_fields(at_top: '1', at_bottom: '1'))

    assert_select 'a.personal-kanban-move.disabled', text: ::I18n.t(:label_personal_kanban_move_to_top)
    assert_select 'a.personal-kanban-move.disabled', text: ::I18n.t(:label_personal_kanban_move_to_bottom)
  end

  def test_no_card_menu_when_row_cannot_be_moved
    open_menu(personal_kanban: board_fields(row_user_id: 3)) # dlopper の行。manage_own だけでは並べ替えられない

    assert_no_card_menu
  end

  def test_card_menu_on_others_row_with_manage_others
    Role.find(1).add_permission!(:manage_others_personal_kanban)

    open_menu(personal_kanban: board_fields(row_user_id: 3))

    assert_select 'a.personal-kanban-move[data-move=top]', 1
  end

  # 行と枠を JS が決められないとき（行や枠をまたいだ選択、未割り当ての行）は、値を空で送る。
  def test_no_card_menu_without_row_or_lane
    open_menu(personal_kanban: board_fields(row_user_id: ''))
    assert_no_card_menu

    open_menu(personal_kanban: board_fields(lane_key: ''))
    assert_no_card_menu
  end

  def test_no_card_menu_for_unknown_lane
    open_menu(personal_kanban: board_fields(lane_key: 'gone'))

    assert_no_card_menu
  end

  def test_no_card_menu_without_view_permission
    Role.find(1).remove_permission!(:view_personal_kanban)

    open_menu

    assert_no_card_menu
  end

  def test_no_card_menu_without_board
    @board.destroy

    open_menu

    assert_no_card_menu
  end

  def test_no_card_menu_for_malformed_values
    open_menu(personal_kanban: 'x')
    assert_no_card_menu

    open_menu(personal_kanban: board_fields(project_id: 'ecookbook'))
    assert_no_card_menu
  end

  # 知らないキーは捨てる（unpermitted parameters を例外にする設定でも、項目は出る）
  def test_unknown_field_is_ignored
    with_unpermitted_parameters_raised do
      open_menu(personal_kanban: board_fields(extra: 'x'))
    end

    assert_select 'a.personal-kanban-move[data-move=top]', 1
  end

  def with_unpermitted_parameters_raised
    before = ActionController::Parameters.action_on_unpermitted_parameters
    ActionController::Parameters.action_on_unpermitted_parameters = :raise
    yield
  ensure
    ActionController::Parameters.action_on_unpermitted_parameters = before
  end

  # 祖先のボード設定を使う子プロジェクトのボードでは、祖先のボードの枠を出す。
  def test_child_project_uses_ancestor_board_lanes
    child = Project.find(3) # subproject1
    child.enable_module!(:personal_kanban)
    Member.create!(principal: User.find(2), project: child, role_ids: [1])

    open_menu(ids: [5], personal_kanban: board_fields(project_id: child.id))

    assert_select 'a.personal-kanban-move[data-lane-key=next]', text: '枠next'
  end
end
