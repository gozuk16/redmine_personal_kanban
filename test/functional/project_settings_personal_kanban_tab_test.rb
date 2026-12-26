# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# プロジェクト設定の「パーソナルカンバン」タブ。
class ProjectSettingsPersonalKanbanTabTest < Redmine::ControllerTest
  tests ProjectsController

  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :enabled_modules, :trackers, :projects_trackers, :issue_statuses, :issue_categories,
           :versions, :custom_fields, :custom_fields_projects, :custom_fields_trackers, :enumerations

  def setup
    [1, 5].each { |id| Project.find(id).enable_module!(:personal_kanban) }
    [1, 2].each { |id| Role.find(id).add_permission!(:configure_personal_kanban) }
    @request.session[:user_id] = 2 # jsmith: project 1 と子の project 5 のメンバー
  end

  def show_tab(project = 'ecookbook')
    get :settings, params: { id: project, tab: 'personal_kanban' }
  end

  def test_tab_shows_template_values_without_board
    with_settings start_of_week: '3' do
      show_tab
    end

    assert_response :success
    assert_select '#tab-personal_kanban'
    assert_select 'select[name=?] option[selected][value=?]', 'board[columns_count]', '4'
    assert_select 'input[name^=?][name$=?]', 'board[lanes]', '[name]', 8
    assert_select 'input[name=?][value=?]', 'board[lanes][2][name]', 'Done (DONE)'
    assert_select 'select[name=?] option[selected]', 'board[closed_lane_key]', text: 'Done (DONE)'
    assert_select 'input[type=radio][name=?][value=days][checked]', 'board[closed_range_mode]'
    assert_select 'input[name=?][value=?]', 'board[closed_range_days]', '7'
    assert_select 'select[name=?] option[selected]', 'board[default_lane_key]', text: 'Backlog'
    assert_select 'select[name=?] option[selected][value=?]', 'board[week_start]', '1'
    assert_select 'em.info', text: ::I18n.t(:text_personal_kanban_closed_range_hint)
    assert_select '#tab-content-personal_kanban a[data-method=delete]', 0
  end

  def test_tab_shows_inherited_board
    PersonalKanbanBoard.create!(project_id: 1, columns_count: 1, week_start: 1, default_lane_key: 'aaaaaaa1',
                                lanes: [{ 'key' => 'aaaaaaa1', 'name' => '親の枠' },
                                        { 'key' => 'aaaaaaa2', 'name' => '親の枠2' }])

    show_tab('private-child')

    assert_response :success
    assert_select '.personal-kanban-board-source', text: /eCookbook/
    assert_select 'input[name=?][value=?]', 'board[lanes][0][name]', '親の枠'
  end

  def test_tab_shows_delete_button_with_confirmation_for_own_board
    PersonalKanbanBoard.create!(project_id: 1, columns_count: 1, week_start: 1, default_lane_key: 'aaaaaaa1',
                                lanes: [{ 'key' => 'aaaaaaa1', 'name' => 'a' }, { 'key' => 'aaaaaaa2', 'name' => 'b' }])

    show_tab

    assert_select '#tab-content-personal_kanban a[data-method=delete][data-confirm]'
  end

  def test_tab_shows_own_board_with_ancestor
    [1, 5].each do |id|
      PersonalKanbanBoard.create!(
        project_id: id, columns_count: 1, week_start: 1, default_lane_key: 'aaaaaaa1',
        lanes: [{ 'key' => 'aaaaaaa1', 'name' => 'a' }, { 'key' => 'aaaaaaa2', 'name' => 'b' }]
      )
    end

    show_tab('private-child')

    assert_select '.personal-kanban-board-source', text: /eCookbook/
    assert_select '#tab-content-personal_kanban a[data-method=delete]'
  end

  def test_tab_escapes_project_and_lane_names
    Project.find(1).update_column(:name, '<b>parent</b>')
    PersonalKanbanBoard.create!(project_id: 1, columns_count: 1, week_start: 1, default_lane_key: 'aaaaaaa1',
                                lanes: [{ 'key' => 'aaaaaaa1', 'name' => '<i>lane</i>' },
                                        { 'key' => 'aaaaaaa2', 'name' => 'b' }])

    show_tab('private-child')

    assert_select '.personal-kanban-board-source', text: %r{<b>parent</b>}
    assert_select '.personal-kanban-board-source b', 0
    assert_select '#tab-content-personal_kanban i', 0
    assert_select 'option', text: '<i>lane</i>'
  end

  def test_tab_hides_name_of_ancestor_the_user_cannot_see
    parent = Project.generate!(name: 'Secret parent', is_public: false)
    child = Project.generate_with_parent!(parent, is_public: true)
    child.enable_module!(:personal_kanban)
    parent.enable_module!(:personal_kanban)
    Member.create!(principal: User.find(2), project: child, role_ids: [1])
    PersonalKanbanBoard.create!(project_id: parent.id, columns_count: 1, week_start: 1, default_lane_key: 'aaaaaaa1',
                                lanes: [{ 'key' => 'aaaaaaa1', 'name' => 'a' }, { 'key' => 'aaaaaaa2', 'name' => 'b' }])

    show_tab(child.identifier)

    assert_response :success
    assert_select '.personal-kanban-board-source', text: /a parent project/
    assert_select '.personal-kanban-board-source', text: /Secret parent/, count: 0
  end

  def test_tab_is_hidden_when_module_is_disabled
    Project.find(1).disable_module!(:personal_kanban)

    show_tab

    assert_select '#tab-personal_kanban', 0
  end

  def test_tab_is_hidden_without_permission
    Role.find(1).remove_permission!(:configure_personal_kanban)

    show_tab

    assert_select '#tab-personal_kanban', 0
  end

  def test_settings_page_opens_with_only_configure_permission
    Role.find(2).permissions.each { |p| Role.find(2).remove_permission!(p) }
    Role.find(2).add_permission!(:configure_personal_kanban)
    @request.session[:user_id] = 3 # dlopper: project 1 の Developer

    show_tab

    assert_response :success
    assert_select '#tab-personal_kanban'
  end

  # --- 既定のクエリ（設計メモ 4.11） ---

  def test_tab_lists_selectable_default_queries
    global = IssueQuery.create!(name: '全体', project_id: nil, visibility: IssueQuery::VISIBILITY_PUBLIC, user_id: 2)
    own = IssueQuery.create!(name: '自分', project_id: 1, visibility: IssueQuery::VISIBILITY_PUBLIC, user_id: 2)
    others = [
      IssueQuery.create!(name: 'ほか', project_id: 2, visibility: IssueQuery::VISIBILITY_PUBLIC, user_id: 2),
      IssueQuery.create!(name: '非公開', project_id: 1, visibility: IssueQuery::VISIBILITY_PRIVATE, user_id: 2)
    ]
    PersonalKanbanBoard.create!(project_id: 1, columns_count: 1, week_start: 1, default_lane_key: 'aaaaaaa1',
                                default_query_id: own.id,
                                lanes: [{ 'key' => 'aaaaaaa1', 'name' => 'a' }, { 'key' => 'aaaaaaa2', 'name' => 'b' }])

    show_tab

    assert_select 'select[name=?]', 'board[default_query_id]' do
      assert_select 'option[value=""]', text: ::I18n.t(:label_none)
      others.each { |query| assert_select 'option[value=?]', query.id.to_s, 0 }
      assert_select 'option[value=?]', global.id.to_s, text: '全体'
      assert_select 'option[selected][value=?]', own.id.to_s, text: '自分'
    end
  end

  # 選んでいたクエリが選べなくなっていたら、黙って空にせず注意書きを出す（ユーザー決定 2026-12-16）
  def test_tab_warns_when_default_query_is_no_longer_selectable
    query = IssueQuery.create!(name: '非公開にする', project_id: 1, visibility: IssueQuery::VISIBILITY_PUBLIC, user_id: 2)
    PersonalKanbanBoard.create!(project_id: 1, columns_count: 1, week_start: 1, default_lane_key: 'aaaaaaa1',
                                default_query_id: query.id,
                                lanes: [{ 'key' => 'aaaaaaa1', 'name' => 'a' }, { 'key' => 'aaaaaaa2', 'name' => 'b' }])
    show_tab
    assert_select '.personal-kanban-default-query-unselectable', 0

    query.update!(visibility: IssueQuery::VISIBILITY_PRIVATE)
    show_tab

    assert_select '.personal-kanban-default-query-unselectable'
    assert_select 'select[name=?] option[selected]', 'board[default_query_id]', 0
  end

  # --- ROOT のチケット（設計メモ 4.13） ---

  def test_tab_shows_show_root_issue_checked_by_default
    show_tab

    assert_select 'input[type=hidden][name=?][value="0"]', 'board[show_root_issue]'
    assert_select 'label[for=board_show_root_issue]', text: ::I18n.t(:field_show_root_issue)
    assert_select 'label.inline', text: ::I18n.t(:label_personal_kanban_show_root_issue) do
      assert_select 'input[type=checkbox][name=?][value="1"][checked]', 'board[show_root_issue]'
    end
  end

  def test_tab_shows_show_root_issue_unchecked
    PersonalKanbanBoard.create!(project_id: 1, columns_count: 1, week_start: 1, default_lane_key: 'aaaaaaa1',
                                show_root_issue: false,
                                lanes: [{ 'key' => 'aaaaaaa1', 'name' => 'a' }, { 'key' => 'aaaaaaa2', 'name' => 'b' }])

    show_tab

    assert_select 'input[type=checkbox][name=?]', 'board[show_root_issue]'
    assert_select 'input[type=checkbox][name=?][checked]', 'board[show_root_issue]', 0
  end

  # --- 親子をまとめる（設計メモ 4.32） ---

  def test_tab_shows_group_family_checked_by_default
    show_tab

    assert_select 'input[type=hidden][name=?][value="0"]', 'board[group_family]'
    assert_select 'label[for=board_group_family]', text: ::I18n.t(:field_group_family)
    assert_select 'label.inline', text: ::I18n.t(:label_personal_kanban_group_family) do
      assert_select 'input[type=checkbox][name=?][value="1"][checked]', 'board[group_family]'
    end
  end

  def test_tab_shows_group_family_unchecked
    PersonalKanbanBoard.create!(project_id: 1, columns_count: 1, week_start: 1, default_lane_key: 'aaaaaaa1',
                                group_family: false,
                                lanes: [{ 'key' => 'aaaaaaa1', 'name' => 'a' }, { 'key' => 'aaaaaaa2', 'name' => 'b' }])

    show_tab

    assert_select 'input[type=checkbox][name=?]', 'board[group_family]'
    assert_select 'input[type=checkbox][name=?][checked]', 'board[group_family]', 0
  end

  # --- カードの項目（設計メモ 4.14） ---

  def assert_source_text(text)
    assert_select '.personal-kanban-card-columns-source', text: /#{Regexp.escape(text)}/
  end

  def card_columns_form(&block)
    assert_select 'form#personal-kanban-card-columns-form[action=?]',
                  '/projects/ecookbook/personal_kanban/card_columns', &block
  end

  def test_tab_has_card_columns_form_separate_from_board_form
    show_tab

    assert_select '#personal-kanban-board-form select[name=?]', 'card_columns[]', 0
    card_columns_form do
      assert_select 'input[type=hidden][name=_method][value=patch]'
      assert_select 'input[type=radio][name=card_columns_mode][value=inherit][checked]'
      assert_select 'input[type=radio][name=card_columns_mode][value=custom]:not([checked])'
      assert_select 'select#available_card_columns option[value=due_date]'
      assert_select 'select#available_card_columns option[value=subject]', 0
      assert_select 'select#available_card_columns option[value=status]', 0
      assert_select 'select#selected_card_columns[name=?]', 'card_columns[]'
      assert_select 'input[type=submit]'
    end
  end

  # 設定がどこにもなければ、本体の「チケットの一覧で表示する項目」を使うと書き、右の一覧に入れておく
  def test_tab_describes_core_default_columns
    with_settings issue_list_default_columns: %w[tracker status subject priority] do
      show_tab
    end

    assert_source_text(::I18n.t(:field_priority))
    assert_source_text(::I18n.t(:label_personal_kanban_card_columns_core))
    assert_select 'select#selected_card_columns option', 2
    assert_select 'select#selected_card_columns option[value=tracker] + option[value=priority]'
  end

  def test_tab_describes_inherited_parent_columns
    PersonalKanbanProjectSetting.create!(project_id: 1, card_columns: %w[due_date])

    show_tab('private-child')

    assert_select 'input[type=radio][name=card_columns_mode][value=inherit][checked]'
    assert_select '.personal-kanban-card-columns-source', text: /eCookbook/
    assert_source_text(::I18n.t(:field_due_date))
    assert_select 'select#selected_card_columns option[value=due_date]'
  end

  def test_tab_shows_own_columns_checked_custom
    PersonalKanbanProjectSetting.create!(project_id: 1, card_columns: %w[due_date tracker])

    show_tab

    assert_select 'input[type=radio][name=card_columns_mode][value=custom][checked]'
    assert_select 'select#selected_card_columns option[value=due_date] + option[value=tracker]'
    assert_select 'select#available_card_columns option[value=due_date]', 0
  end

  def test_tab_shows_own_empty_columns_as_custom
    PersonalKanbanProjectSetting.create!(project_id: 1, card_columns: [])

    show_tab

    assert_select 'input[type=radio][name=card_columns_mode][value=custom][checked]'
    assert_select 'select#selected_card_columns option', 0
  end

  def test_tab_describes_global_columns_for_root_project
    with_settings plugin_redmine_personal_kanban: { 'card_columns_mode' => 'custom', 'card_columns' => %w[priority] } do
      show_tab
    end

    assert_source_text(::I18n.t(:label_personal_kanban_card_columns_global))
    assert_select 'select#selected_card_columns option[value=priority]'
  ensure
    Setting.clear_cache
  end

  def test_tab_does_not_show_name_of_hidden_ancestor_for_columns
    parent = Project.generate!(name: 'Secret parent', is_public: false)
    child = Project.generate_with_parent!(parent, is_public: true)
    child.enable_module!(:personal_kanban)
    Member.create!(principal: User.find(2), project: child, role_ids: [1])
    PersonalKanbanProjectSetting.create!(project_id: parent.id, card_columns: %w[tracker])

    show_tab(child.identifier)

    assert_select '.personal-kanban-card-columns-source', text: /Secret parent/, count: 0
    assert_source_text(::I18n.t(:label_personal_kanban_hidden_ancestor))
  end

  # --- 枠の役割の名前、進行中チケットの枠、進行中とみなすステータス（設計メモ 4.20） ---

  def test_tab_shows_lane_roles_and_in_progress_statuses_from_template
    IssueStatus.find(2).update!(name: 'In Progress')

    show_tab

    assert_response :success
    assert_select 'label[for=board_default_lane_key]', text: 'Lane for new issues'
    assert_select 'label[for=board_in_progress_lane_key]', text: 'Lane for in-progress issues'
    assert_select 'label[for=board_closed_lane_key]', text: 'Lane for closed issues'
    assert_select 'select[name=?] option[selected]', 'board[in_progress_lane_key]', text: 'Doing (WIP)'
    %w[board[in_progress_lane_key] board[closed_lane_key]].each do |name|
      assert_select 'select[name=?] option[value=""]', name, text: 'Same as the lane for new issues'
    end
    # 終了のステータス（5・6）は選べない。空の値は、全部外したときに送るため
    assert_select 'input[type=hidden][name=?][value=""]', 'board[in_progress_status_ids][]', 1
    assert_select 'input[type=checkbox][name=?]', 'board[in_progress_status_ids][]', 4
    assert_select 'input[type=checkbox][name=?][value="2"][checked]', 'board[in_progress_status_ids][]'
    assert_select 'input[type=checkbox][name=?][checked]', 'board[in_progress_status_ids][]', 1
    assert_select 'input[type=checkbox][name=?][value="5"]', 'board[in_progress_status_ids][]', 0
  end

  def test_tab_shows_saved_in_progress_lane_and_statuses
    PersonalKanbanBoard.create!(project_id: 1, columns_count: 1, week_start: 1, default_lane_key: 'aaaaaaa1',
                                in_progress_lane_key: 'aaaaaaa2', in_progress_status_ids: [3, 4],
                                lanes: [{ 'key' => 'aaaaaaa1', 'name' => 'a' }, { 'key' => 'aaaaaaa2', 'name' => 'b' }])

    show_tab

    assert_select 'select[name=?] option[selected]', 'board[in_progress_lane_key]', text: 'b'
    assert_select 'input[type=checkbox][name=?][checked]', 'board[in_progress_status_ids][]', 2
    assert_select 'input[type=checkbox][name=?][value="3"][checked]', 'board[in_progress_status_ids][]'
  end

  # --- 規則で置き直す（設計メモ 4.21） ---

  def test_tab_shows_replace_positions_button_with_confirmation_for_own_board
    PersonalKanbanBoard.create!(project_id: 1, columns_count: 1, week_start: 1, default_lane_key: 'aaaaaaa1',
                                lanes: [{ 'key' => 'aaaaaaa1', 'name' => 'a' }, { 'key' => 'aaaaaaa2', 'name' => 'b' }])

    show_tab

    assert_select '#tab-content-personal_kanban a[data-method=post][href=?][data-confirm]',
                  '/projects/ecookbook/personal_kanban/board/replace_positions', text: 'Place cards again by the rules'
  end

  def test_tab_hides_replace_positions_button_without_own_board
    show_tab

    assert_select '#tab-content-personal_kanban a[href$=?]', '/replace_positions', 0
  end

  # --- 並び順（設計メモ 4.22） ---

  def test_tab_shows_sort_orders_next_to_lane_roles
    show_tab

    { 'default' => '# ascending', 'in_progress' => 'Updated descending', 'closed' => 'Updated descending' }
      .each do |role, selected|
      assert_select "#board_#{role}_lane_key + select[name=?]", "board[#{role}_sort_order]"
      assert_select 'select[name=?] option[selected]', "board[#{role}_sort_order]", text: selected
    end
    { 'default' => 'new', 'in_progress' => 'in-progress', 'closed' => 'closed' }.each do |role, kind|
      assert_select 'select[name=?][aria-label=?]', "board[#{role}_sort_order]",
                    "Sort order of the Lane for #{kind} issues"
    end
  end

  # --- 行にする項目の既定値（設計メモ 4.23） ---

  def user_field(name = 'Reviewer', **attrs)
    IssueCustomField.create!({ name: name, field_format: 'user', is_for_all: true, trackers: Tracker.all }.merge(attrs))
  end

  def test_tab_shows_row_field_form_using_default
    field = user_field

    show_tab

    assert_select 'form#personal-kanban-row-field-form[action=?]', '/projects/ecookbook/personal_kanban/row_field' do
      assert_select 'input[type=radio][name=row_field_mode][value=inherit][checked]'
      assert_select 'select[name=row_field] option', 2
      assert_select "select[name=row_field] option[value='cf_#{field.id}']", text: 'Reviewer'
      assert_select '.personal-kanban-row-field-source', text: /Assignee/
      # 選択欄は「このプロジェクトで設定する」のすぐ後ろに、字下げの枠に入れて置く
      assert_select 'label.block:has(input[value=custom]) + .personal-kanban-row-field-selection ' \
                    '> select[name=row_field]'
    end
  end

  def test_tab_shows_inherited_row_field_of_parent
    field = user_field
    PersonalKanbanProjectSetting.create!(project_id: 1, row_field: "cf_#{field.id}")

    show_tab(Project.find(5).identifier)

    assert_select 'form#personal-kanban-row-field-form' do
      assert_select 'input[type=radio][name=row_field_mode][value=inherit][checked]'
      assert_select '.personal-kanban-row-field-source', text: /eCookbook.*Reviewer/
      assert_select "select[name=row_field] option[value='cf_#{field.id}'][selected]"
    end
  end

  def test_tab_shows_own_row_field
    field = user_field
    PersonalKanbanProjectSetting.create!(project_id: 1, row_field: "cf_#{field.id}")

    show_tab

    assert_select 'input[type=radio][name=row_field_mode][value=custom][checked]'
    assert_select "select[name=row_field] option[value='cf_#{field.id}'][selected]"
    assert_select '.personal-kanban-row-field-unusable', 0
  end

  def test_tab_warns_when_row_field_is_not_usable
    field = user_field(is_for_all: false, projects: [Project.find(2)])
    PersonalKanbanProjectSetting.create!(project_id: 1, row_field: "cf_#{field.id}")

    show_tab

    assert_select '.personal-kanban-row-field-unusable'
    assert_select '.personal-kanban-row-field-unusable', text: /Reviewer/, count: 0
  end

  # このプロジェクトで使えない（見えない）親の項目は、名前を出さない
  def test_tab_hides_name_of_inherited_field_not_usable_here
    field = user_field('Secret', is_for_all: false, projects: [Project.find(1)])
    PersonalKanbanProjectSetting.create!(project_id: 1, row_field: "cf_#{field.id}")

    show_tab(Project.find(5).identifier)

    assert_select '.personal-kanban-row-field-source', text: /\(unusable field\)/
    assert_select '.personal-kanban-row-field-source', text: /Secret/, count: 0
    assert_select '.personal-kanban-row-field-unusable'
  end

  # --- 行のグループ（設計メモ 4.24） ---

  def test_tab_shows_row_group_form
    show_tab

    assert_select 'form#personal-kanban-row-group-form[action=?]', '/projects/ecookbook/personal_kanban/row_group' do
      assert_select 'input[type=radio][name=row_group_mode][value=inherit][checked]'
      assert_select '.personal-kanban-row-group-source', text: /\(No filter\)/
      assert_select 'label.block:has(input[value=custom]) + .personal-kanban-row-group-selection ' \
                    '> select[name=row_group] option', 3
    end
  end

  def test_tab_shows_inherited_row_group_of_parent
    PersonalKanbanProjectSetting.create!(project_id: 1, row_group: '10')

    show_tab(Project.find(5).identifier)

    assert_select '.personal-kanban-row-group-source', text: /eCookbook.*A Team/
    assert_select 'select[name=row_group] option[selected][value="10"]'
  end

  def test_tab_warns_when_row_group_was_deleted
    PersonalKanbanProjectSetting.create!(project_id: 1, row_group: '99999')

    show_tab

    assert_select 'input[type=radio][name=row_group_mode][value=custom][checked]'
    assert_select '.personal-kanban-row-group-unusable'
  end
end
