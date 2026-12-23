# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# 管理 → プラグイン → パーソナルカンバンの設定（全体設定）。
class PersonalKanbanPluginSettingsTest < Redmine::ControllerTest
  tests SettingsController

  fixtures :users, :email_addresses, :issue_statuses, :projects, :trackers, :projects_trackers,
           :custom_fields, :custom_fields_projects, :custom_fields_trackers

  def setup
    @request.session[:user_id] = 1 # admin
  end

  # 保存したテストのあと、DB は巻き戻るが設定のキャッシュは残るため（5.1 で次のテストが古い値を読む）。
  def teardown
    Setting.clear_cache
  end

  def test_plugin_author
    assert_equal 'Kenichiro Gozu', Redmine::Plugin.find(:redmine_personal_kanban).author
  end

  def test_settings_page_shows_template_and_status_colors
    get :plugin, params: { id: 'redmine_personal_kanban' }

    assert_response :success
    assert_select 'select[name=?] option[selected][value=?]', 'settings[default_template][columns_count]', '4'
    assert_select 'input[name=?]', 'settings[default_template][lanes][]', 8
    assert_select 'select[name=?] option[selected]', 'settings[default_template][closed_lane_index]',
                  text: 'Done (DONE)'
    assert_select 'select[name=?] option', 'settings[default_template][default_lane_index]', 8
    assert_select 'select[name=?] option[selected]', 'settings[default_template][default_lane_index]',
                  text: 'Backlog'
    assert_select 'input[name=?]', 'settings[status_colors][1]'
  end

  # 空欄のときに使う既定の色を、欄の薄い文字と色見本で見せる
  def test_settings_page_shows_default_status_colors
    defaults = RedminePersonalKanban::StatusColors.defaults(IssueStatus.sorted.to_a)

    get :plugin, params: { id: 'redmine_personal_kanban' }

    IssueStatus.sorted.each do |status|
      assert_select 'input[name=?][placeholder=?]', "settings[status_colors][#{status.id}]", defaults[status.id]
      assert_select "#settings_status_colors_#{status.id} + .personal-kanban-status-color-sample[style=?]",
                    "background-color: #{defaults[status.id]}"
    end
  end

  def test_saved_template_is_used_by_settings_page
    post :plugin, params: { id: 'redmine_personal_kanban', settings: {
      default_template: { columns_count: '1', lanes: %w[やる 済み], default_lane_index: '1', closed_lane_index: '1' },
      status_colors: { '1' => '#123456' }
    } }
    get :plugin, params: { id: 'redmine_personal_kanban' }

    assert_select 'input[name=?][value=?]', 'settings[default_template][lanes][]', '済み'
    assert_select 'select[name=?] option[selected]', 'settings[default_template][default_lane_index]', text: '済み'
    assert_select 'input[name=?][value=?]', 'settings[status_colors][1]', '#123456'
    assert_select '#settings_status_colors_1 + .personal-kanban-status-color-sample[style=?]',
                  'background-color: #123456'
  end

  # --- カードの項目（設計メモ 4.14） ---

  def test_settings_page_uses_core_default_card_columns_by_default
    with_settings issue_list_default_columns: %w[tracker priority] do
      get :plugin, params: { id: 'redmine_personal_kanban' }
    end

    assert_select 'input[type=radio][name=?][value=default][checked]', 'settings[card_columns_mode]'
    assert_select 'input[type=radio][name=?][value=custom]:not([checked])', 'settings[card_columns_mode]'
    assert_select 'select#available_settings_card_columns option[value=due_date]'
    assert_select 'select#available_settings_card_columns option[value=subject]', 0
    # ボードには常にプロジェクトがあるので、本体の既定に「プロジェクト」を足さない
    assert_select 'select#selected_settings_card_columns[name=?]', 'settings[card_columns][]' do
      assert_select 'option', 2
      assert_select 'option[value=tracker] + option[value=priority]'
    end
  end

  def test_saved_card_columns_are_shown
    post :plugin, params: { id: 'redmine_personal_kanban', settings: {
      card_columns_mode: 'custom', card_columns: %w[due_date tracker]
    } }
    get :plugin, params: { id: 'redmine_personal_kanban' }

    assert_select 'input[type=radio][name=?][value=custom][checked]', 'settings[card_columns_mode]'
    assert_select 'select#selected_settings_card_columns option[value=due_date] + option[value=tracker]'
    assert_equal %w[due_date tracker], RedminePersonalKanban::CardColumns.resolve(Project.find(1)).names
  end

  # --- 進行中チケットの枠と、進行中とみなすステータス（設計メモ 4.20） ---

  def test_settings_page_shows_in_progress_lane_and_statuses
    IssueStatus.find(2).update!(name: '進行中')

    get :plugin, params: { id: 'redmine_personal_kanban' }

    assert_select 'label[for=settings_default_template_default_lane_index]', text: 'Lane for new issues'
    assert_select 'select[name=?] option[selected]', 'settings[default_template][in_progress_lane_index]',
                  text: 'Doing (WIP)'
    assert_select 'select[name=?] option[value=""]', 'settings[default_template][in_progress_lane_index]',
                  text: 'Same as the lane for new issues'
    assert_select 'input[type=hidden][name=?][value=""]', 'settings[default_template][in_progress_status_ids][]', 1
    assert_select 'input[type=checkbox][name=?]', 'settings[default_template][in_progress_status_ids][]', 4
    assert_select 'input[type=checkbox][name=?][value="2"][checked]',
                  'settings[default_template][in_progress_status_ids][]'
  end

  def test_saved_in_progress_lane_and_statuses_are_shown
    post :plugin, params: { id: 'redmine_personal_kanban', settings: {
      default_template: { columns_count: '1', lanes: %w[やる 済み], in_progress_lane_index: '1',
                          in_progress_status_ids: ['', '3'] }
    } }
    get :plugin, params: { id: 'redmine_personal_kanban' }

    assert_select 'select[name=?] option[selected]', 'settings[default_template][in_progress_lane_index]', text: '済み'
    assert_select 'input[type=checkbox][name=?][checked]', 'settings[default_template][in_progress_status_ids][]', 1
    assert_select 'input[type=checkbox][name=?][value="3"][checked]',
                  'settings[default_template][in_progress_status_ids][]'
  end

  # --- 並び順（設計メモ 4.22） ---

  def test_settings_page_shows_sort_orders_with_defaults
    get :plugin, params: { id: 'redmine_personal_kanban' }

    { 'default_sort_order' => '# ascending', 'in_progress_sort_order' => 'Updated descending',
      'closed_sort_order' => 'Updated descending' }.each do |role, selected|
      name = "settings[default_template][#{role}]"
      assert_select 'select[name=?] option', name, 4
      assert_select 'select[name=?] option[selected]', name, text: selected
    end
  end

  def test_saved_sort_orders_are_shown
    post :plugin, params: { id: 'redmine_personal_kanban', settings: {
      default_template: { columns_count: '1', lanes: %w[やる 済み], default_sort_order: 'updated_on_asc',
                          in_progress_sort_order: 'id_desc', closed_sort_order: 'id_asc' }
    } }
    get :plugin, params: { id: 'redmine_personal_kanban' }

    assert_select 'select[name=?] option[selected]', 'settings[default_template][default_sort_order]',
                  text: 'Updated ascending'
    assert_select 'select[name=?] option[selected]', 'settings[default_template][in_progress_sort_order]',
                  text: '# descending'
    assert_select 'select[name=?] option[selected]', 'settings[default_template][closed_sort_order]',
                  text: '# ascending'
  end

  # --- 行にする項目の既定値（設計メモ 4.23） ---

  def test_settings_page_shows_row_field_with_global_user_fields
    for_all = IssueCustomField.create!(name: 'Reviewer', field_format: 'user', is_for_all: true)
    IssueCustomField.create!(name: 'Partial', field_format: 'user', is_for_all: false)

    get :plugin, params: { id: 'redmine_personal_kanban' }

    assert_select 'select[name=?] option', 'settings[row_field]', 2
    assert_select 'select[name=?] option[selected][value=assigned_to]', 'settings[row_field]', text: 'Assignee'
    assert_select 'select[name=?] option[value=?]', 'settings[row_field]', "cf_#{for_all.id}", text: 'Reviewer'
  end

  def test_saved_row_field_is_shown
    field = IssueCustomField.create!(name: 'Reviewer', field_format: 'user', is_for_all: true)
    post :plugin, params: { id: 'redmine_personal_kanban', settings: { row_field: "cf_#{field.id}" } }
    get :plugin, params: { id: 'redmine_personal_kanban' }

    assert_select 'select[name=?] option[selected][value=?]', 'settings[row_field]', "cf_#{field.id}"
  end

  # 保存した項目が全体で使えなくなっても、黙って担当者に置き換わらないよう選択肢に残す
  def test_saved_row_field_not_usable_is_kept_as_option
    field = IssueCustomField.create!(name: 'Reviewer', field_format: 'user', is_for_all: true)
    post :plugin, params: { id: 'redmine_personal_kanban', settings: { row_field: "cf_#{field.id}" } }
    field.update!(is_for_all: false)
    get :plugin, params: { id: 'redmine_personal_kanban' }

    assert_select 'select[name=?] option[selected][value=?]', 'settings[row_field]', "cf_#{field.id}",
                  text: '(unusable field)'
  end

  # --- 行のグループ（設計メモ 4.24） ---

  def test_settings_page_shows_row_group
    get :plugin, params: { id: 'redmine_personal_kanban' }

    assert_select 'select[name=?] option', 'settings[row_group]', 3
    assert_select 'select[name=?] option[selected][value=none]', 'settings[row_group]', text: '(No filter)'
  end

  def test_saved_row_group_is_shown_and_deleted_one_is_kept_as_option
    post :plugin, params: { id: 'redmine_personal_kanban', settings: { row_group: '11' } }
    get :plugin, params: { id: 'redmine_personal_kanban' }
    assert_select 'select[name=?] option[selected][value="11"]', 'settings[row_group]', text: 'B Team'

    Group.find(11).destroy
    get :plugin, params: { id: 'redmine_personal_kanban' }
    assert_select 'select[name=?] option[selected][value="11"]', 'settings[row_group]', text: '(unusable group)'
  end

  def test_saving_row_group_none_and_group
    %w[none 10].each do |value|
      post :plugin, params: { id: 'redmine_personal_kanban', settings: { row_group: value } }

      assert_equal value, Setting.plugin_redmine_personal_kanban['row_group']
    end
  end

  # --- 件数の上限（設計メモ 4.28） ---

  def test_settings_page_shows_issue_limit_with_default_as_placeholder
    get :plugin, params: { id: 'redmine_personal_kanban' }

    assert_select 'input[type=number][name=?][min="100"][max="5000"][placeholder="500"]', 'settings[issue_limit]'
    assert_select 'input[name=?]:not([value])', 'settings[issue_limit]'
  end

  def test_saved_issue_limit_is_shown
    post :plugin, params: { id: 'redmine_personal_kanban', settings: { issue_limit: '1200' } }
    get :plugin, params: { id: 'redmine_personal_kanban' }

    assert_equal '1200', Setting.plugin_redmine_personal_kanban['issue_limit']
    assert_select 'input[name=?][value="1200"]', 'settings[issue_limit]'
  end
end
