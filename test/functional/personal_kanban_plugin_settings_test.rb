# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# 管理 → プラグイン → パーソナルカンバンの設定（全体設定）。
class PersonalKanbanPluginSettingsTest < Redmine::ControllerTest
  tests SettingsController

  fixtures :users, :email_addresses, :issue_statuses

  def setup
    @request.session[:user_id] = 1 # admin
  end

  # 保存したテストのあと、DB は巻き戻るが設定のキャッシュは残るため（5.1 で次のテストが古い値を読む）。
  def teardown
    Setting.clear_cache
  end

  def test_settings_page_shows_template_and_status_colors
    get :plugin, params: { id: 'redmine_personal_kanban' }

    assert_response :success
    assert_select 'select[name=?] option[selected][value=?]', 'settings[default_template][columns_count]', '4'
    assert_select 'input[name=?]', 'settings[default_template][lanes][]', 8
    assert_select 'select[name=?] option[selected]', 'settings[default_template][closed_lane_index]',
                  text: 'Closed (DONE)'
    assert_select 'select[name=?] option', 'settings[default_template][default_lane_index]', 8
    assert_select 'select[name=?] option[selected]', 'settings[default_template][default_lane_index]',
                  text: 'Backlog'
    assert_select 'input[name=?]', 'settings[status_colors][1]'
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
  end
end
