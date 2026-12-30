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

  # --- ラベル（設計メモ 4.34）---

  def label_field(name, values, **attrs)
    field = IssueCustomField.create!({ name: name, field_format: 'enumeration', multiple: true, is_for_all: true,
                                       trackers: Tracker.all }.merge(attrs))
    values.each_with_index { |value, index| field.enumerations.create!(name: value, position: index + 1) }
    field.reload
  end

  def attach(issue_id, field, *names)
    names.each do |name|
      CustomValue.new(customized_type: 'Issue', customized_id: issue_id, custom_field: field,
                      value: field.enumerations.find_by!(name: name).id.to_s).save!(validate: false)
    end
  end

  def with_labels(*fields, colors: {}, &block)
    with_settings(plugin_redmine_personal_kanban: { 'label_field_ids' => fields.map { |field| field.id.to_s },
                                                    'label_colors' => colors }, &block)
  end

  # labels は、JS がラベルのメニューを出してよいとき（部品を読めて、保存中でない）に書く印
  def open_label_menu(ids: [1], **fields)
    open_menu(ids: ids, personal_kanban: board_fields(labels: '1', **fields))
  end

  # {名前 => aria-checked}
  def label_states
    css_select('a.personal-kanban-label-item').to_h { |item| [item.text.strip, item['aria-checked']] }
  end

  def test_label_menu_shows_states
    field = label_field('分類', %w[全部 一部 なし])
    attach(1, field, '全部', '一部')
    attach(3, field, '全部')

    with_labels(field, colors: { field.enumerations.first.id.to_s => '#c02020' }) { open_label_menu(ids: [1, 3]) }

    assert_equal({ '全部' => 'true', '一部' => 'mixed', 'なし' => 'false' }, label_states)
    assert_select 'li.personal-kanban-label-menu[data-field-id=?]', field.id.to_s do
      assert_select '> a.submenu', text: ::I18n.t(:label_personal_kanban_label_menu)
      assert_select '.personal-kanban-label-swatch[style*=?]', '#c02020'
      assert_select 'a.personal-kanban-label-apply.disabled', text: ::I18n.t(:button_apply)
    end
    assert_equal [1, 3], JSON.parse(css_select('li.personal-kanban-label-menu').first['data-issue-ids']).sort
    # 「枠へ移動」の下、本体の項目の上
    assert_select 'ul:first-of-type > li:nth-child(4).personal-kanban-label-menu'
  end

  # 行や枠をまたいだ選択、未割り当ての行、並べ替えの権限のない行でも出す
  def test_label_menu_without_row_and_lane
    field = label_field('分類', %w[A])

    with_labels(field) { open_label_menu(row_user_id: '', lane_key: '') }

    assert_no_card_menu
    assert_select 'li.personal-kanban-label-menu', 1
  end

  def test_label_menu_per_field_when_several_fields_are_configured
    fields = [label_field('分類', %w[A]), label_field('部署', %w[B])]

    with_labels(*fields) { open_label_menu }

    assert_equal %w[分類 部署], css_select('li.personal-kanban-label-menu > a.submenu').map(&:text)
  end

  # 無効にした値は、選んだカードのどれかに付いているときだけ出す
  def test_label_menu_with_inactive_values
    field = label_field('分類', %w[A 無効1 無効2])
    attach(1, field, '無効1')
    field.enumerations.where(name: %w[無効1 無効2]).update_all(active: false)

    with_labels(field) { open_label_menu(ids: [1, 3]) }

    assert_equal %w[A 無効1], css_select('.personal-kanban-label-name').map(&:text)
    assert_select 'a.personal-kanban-label-item[data-inactive]', 1
  end

  # 出しても何もできないとき（権限なし・読み取り専用・使えない・見えない）は出さない
  def test_no_label_menu_when_nothing_can_be_changed
    field = label_field('分類', %w[A])
    with_labels(field) do
      field.update!(tracker_ids: [2])
      open_label_menu
      assert_select 'li.personal-kanban-label-menu', 0

      field.update!(tracker_ids: [1], visible: false, role_ids: [3])
      open_label_menu
      assert_select 'li.personal-kanban-label-menu', 0

      field.update!(visible: true)
      WorkflowPermission.create!(role_id: 1, tracker_id: 1, old_status_id: 1, field_name: field.id.to_s,
                                 rule: 'readonly')
      open_label_menu
      assert_select 'li.personal-kanban-label-menu', 0

      WorkflowPermission.delete_all
      Role.find(1).remove_permission!(:edit_issues, :edit_own_issues)
      open_label_menu
      assert_select 'li.personal-kanban-label-menu', 0
    end
  end

  # 一部のカードだけ変えられるときは出す（変えられないカードは、保存したときに理由を出す）
  def test_label_menu_when_some_issues_can_be_changed
    field = label_field('分類', %w[A], trackers: [Tracker.find(1)])
    attach(1, field, 'A')

    with_labels(field) { open_label_menu(ids: [1, 2]) } # 2 はトラッカー 2

    # フィールドを使えないカードは、数えない
    assert_equal({ 'A' => 'true' }, label_states)
  end

  def test_no_label_menu_without_mark_board_field_or_permission
    field = label_field('分類', %w[A])
    with_labels(field) do
      open_menu
      assert_select 'li.personal-kanban-label-menu', 0
      open_menu(personal_kanban: nil)
      assert_select 'li.personal-kanban-label-menu', 0
      open_menu(personal_kanban: { labels: '' })
      assert_select 'li.personal-kanban-label-menu', 0
      Role.find(1).remove_permission!(:view_personal_kanban)
      open_label_menu
      assert_select 'li.personal-kanban-label-menu', 0
    end
  end

  # --- ボード以外の画面（設計メモ 4.36）。JS が labels だけを添える ---

  # プロジェクトをまたいだ選択でも、モジュールとボードがなくても出す。並べ替えの項目は出さない
  def test_label_menu_outside_board
    @board.destroy
    @project.disable_module!(:personal_kanban)
    field = label_field('分類', %w[A B])
    attach(1, field, 'A', 'B')
    attach(4, field, 'A') # プロジェクト 2

    with_labels(field) { open_menu(ids: [1, 4], personal_kanban: { labels: '1' }) }

    assert_no_card_menu
    assert_equal({ 'A' => 'true', 'B' => 'mixed' }, label_states)
    assert_select 'ul:first-of-type > li:nth-child(1).personal-kanban-label-menu[data-url=?][data-error-message=?]',
                  '/personal_kanban/labels', ::I18n.t(:error_personal_kanban_labels_unknown)
  end

  def test_no_label_menu_outside_board_without_edit_permission
    Role.find(1).remove_permission!(:edit_issues, :edit_own_issues)
    field = label_field('分類', %w[A])

    with_labels(field) { open_menu(personal_kanban: { labels: '1' }) }

    assert_select 'li.personal-kanban-label-menu', 0
  end

  # ボードのメニューは、ボードの API を使う
  def test_board_label_menu_has_no_url
    field = label_field('分類', %w[A])

    with_labels(field) { open_label_menu }

    assert_select 'li.personal-kanban-label-menu:not([data-url])', 1
  end

  def test_no_label_menu_without_label_fields
    with_labels { open_label_menu }

    assert_select 'li.personal-kanban-label-menu', 0
  end

  def test_label_name_is_escaped_in_menu
    field = label_field('分類', ['<b>x</b>'])

    with_labels(field) { open_label_menu }

    assert_match '&lt;b&gt;x&lt;/b&gt;', response.body
    assert_no_match(/<b>x/, response.body)
  end
end
