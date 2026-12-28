# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

class PersonalKanbanControllerTest < Redmine::ControllerTest
  tests PersonalKanbanController

  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles, :groups_users,
           :enabled_modules, :trackers, :projects_trackers, :issue_statuses, :issue_categories,
           :enumerations, :issues, :versions, :workflows, :custom_fields, :custom_fields_projects,
           :custom_fields_trackers, :custom_values, :queries, :time_entries

  # 2026-12-09 は水曜日
  WEDNESDAY = Time.utc(2026, 12, 9, 12, 0, 0)

  def setup
    @project = Project.find(1) # ecookbook > subproject1(3)
    @project.enable_module!(:personal_kanban)
    Role.find(1).add_permission!(:view_personal_kanban)
    @request.session[:user_id] = 2 # jsmith: project 1 の Manager
  end

  # 日本語の利用者で開いたテストのあと、要求で切り替わった言語が、後に続く単体テストに残らないようにする
  def teardown
    ::I18n.locale = ::I18n.default_locale
  end

  def create_board(project = @project, **attrs)
    PersonalKanbanBoard.create!({
      project: project, columns_count: 2,
      lanes: %w[next wip done back].map { |key| { 'key' => key, 'name' => "枠#{key}" } },
      default_lane_key: 'next', closed_lane_key: 'done', week_start: 1
    }.merge(attrs))
  end

  def place(board, user_id, issue_id, lane_key, position)
    PersonalKanbanPosition.create!(board_project_id: board.project_id, user_id: user_id, issue_id: issue_id,
                                   lane_key: lane_key, position: position)
  end

  def show(project = @project, **params)
    get :show, params: { project_id: project.identifier }.merge(params)
  end

  # 画面に出たカードのチケット ID（画面の順）
  def card_ids(scope = '')
    css_select("#{scope} .personal-kanban-card").map { |card| card['data-issue-id'].to_i }
  end

  def lane_card_ids(user_id, lane_key)
    card_ids("[data-row-user-id='#{user_id}'] [data-lane-key='#{lane_key}']")
  end

  def close(issue_id, at)
    Issue.find(issue_id).update_columns(status_id: 5, closed_on: at) # 5: Closed
  end

  # --- 権限とメニュー ---

  def test_show_is_forbidden_without_permission
    Role.find(1).remove_permission!(:view_personal_kanban)

    show

    assert_response :forbidden
  end

  def test_show_redirects_anonymous_user_to_login
    @request.session[:user_id] = nil

    show

    assert_response :redirect
    assert_match %r{/login}, response.location
  end

  def test_project_menu_has_board_tab
    show

    assert_select '#main-menu a.personal-kanban.selected'
  end

  def test_show_is_forbidden_when_module_is_disabled
    @project.disable_module!(:personal_kanban)

    show

    assert_response :forbidden
  end

  # --- ボード未設定 ---

  def test_show_without_board_says_not_configured_and_links_to_settings
    Role.find(1).add_permission!(:configure_personal_kanban)

    show

    assert_response :success
    assert_select '#personal-kanban .personal-kanban-not-configured', text: /The board is not configured yet/
    assert_select '#personal-kanban a[href=?]', '/projects/ecookbook/settings/personal_kanban'
    assert_select '.personal-kanban-card', 0
  end

  def test_show_without_board_has_no_settings_link_without_configure_permission
    show

    assert_select '#personal-kanban .personal-kanban-not-configured'
    assert_select '#personal-kanban a[href=?]', '/projects/ecookbook/settings/personal_kanban', 0
  end

  # --- ボードの表示 ---

  def test_show_renders_rows_lanes_and_assets
    create_board

    show

    assert_response :success
    assert_select 'link[href*=?]', 'personal_kanban'
    assert_select 'script[src*=?]', 'personal_kanban'
    assert_select 'script[src*=?]', 'personal_kanban_detail'
    assert_select "[data-row-user-id='3'] .personal-kanban-row-name", text: 'Dave Lopper'
    assert_select "[data-row-user-id='3'] [data-lane-key]", 4
    assert_select "[data-row-user-id='3'] [data-lane-key='wip'] .personal-kanban-lane-name", text: '枠wip'
    assert_equal [2, 3], lane_card_ids(3, 'next')
    assert_select '.personal-kanban-row.unassigned .personal-kanban-row-name', text: 'Unassigned'
  end

  def test_card_shows_id_subject_and_status
    create_board

    show

    assert_select ".personal-kanban-card[data-issue-id='2']" do
      assert_select 'a[href=?]', '/issues/2', text: /#2/
      assert_select '.subject', text: /Add ingredients categories/
      assert_select '.status', text: 'Assigned'
    end
  end

  # --- 今日・昨日に更新されたチケットの印（設計メモ 4.30） ---

  # 東京の 2026-12-23（水）10:00。2: 今日、3: 昨日、5: おととい、8: 今日に終了
  def show_recent_updates
    User.find(2).pref.update!(time_zone: 'Tokyo')
    create_board
    travel_to(Time.utc(2026, 12, 23, 1, 0)) do
      Issue.where(id: 2).update_all(updated_on: Time.utc(2026, 12, 23, 0, 30))
      Issue.where(id: 3).update_all(updated_on: Time.utc(2026, 12, 22, 3, 0))
      Issue.where(id: 5).update_all(updated_on: Time.utc(2026, 12, 21, 3, 0))
      Issue.where(id: 8).update_all(updated_on: Time.utc(2026, 12, 22, 16, 0))
      show(closed_range: 'all')
    end
  end

  def test_card_updated_today_or_yesterday_has_badge_and_class
    show_recent_updates

    assert_select ".personal-kanban-card.personal-kanban-updated-today[data-issue-id='2']" do
      assert_select '.personal-kanban-card-header .issue-id + .personal-kanban-updated-badge',
                    text: 'Today'
      assert_select '.personal-kanban-updated-badge[title=?]', 'Updated: 12/23/2026 09:30 AM'
    end
    assert_select ".personal-kanban-card.personal-kanban-updated-yesterday[data-issue-id='3']" do
      assert_select '.personal-kanban-updated-badge', text: 'Yesterday'
    end
  end

  def test_card_updated_before_yesterday_has_no_mark
    show_recent_updates

    assert_select ".personal-kanban-card[data-issue-id='5']" do
      assert_select '.personal-kanban-updated-badge', 0
    end
    assert_select ".personal-kanban-card[data-issue-id='5'][class*='personal-kanban-updated']", 0
  end

  def test_closed_card_also_has_mark
    show_recent_updates

    assert_select ".personal-kanban-card.closed.personal-kanban-updated-today[data-issue-id='8']" do
      assert_select '.personal-kanban-updated-badge', text: 'Today'
    end
  end

  def test_updated_badge_is_in_japanese
    User.find(2).update!(language: 'ja')
    show_recent_updates

    assert_select ".personal-kanban-card[data-issue-id='2'] .personal-kanban-updated-badge", text: '今日'
    assert_select ".personal-kanban-card[data-issue-id='3'] .personal-kanban-updated-badge", text: '昨日'
  end

  # 作業時間の日付（spent_on）が今日・昨日のチケットにも印を付ける（設計メモ 4.30。ユーザー要望 2026-12-24）。
  # 1: 更新は古いが今日の作業時間がある、3: 昨日の更新と今日の作業時間、7: 昨日の作業時間だけ、
  # 2: 今日の更新と昨日の作業時間（印は更新日時で決まる）
  def show_recent_time_entries
    log_recent_time_entries
    show_recent_updates
  end

  def log_recent_time_entries
    # fixtures の更新日時は実際の今からの相対なので、おとといより前に固定する
    Issue.where(id: [1, 7]).update_all(updated_on: Time.utc(2026, 12, 1))
    TimeEntry.generate!(issue: Issue.find(1), spent_on: Date.new(2026, 12, 23), hours: 1)
    TimeEntry.generate!(issue: Issue.find(3), spent_on: Date.new(2026, 12, 23), hours: 1)
    TimeEntry.generate!(issue: Issue.find(7), spent_on: Date.new(2026, 12, 22), hours: 1)
    TimeEntry.generate!(issue: Issue.find(2), spent_on: Date.new(2026, 12, 22), hours: 1)
  end

  def test_card_with_time_entry_today_or_yesterday_has_badge
    show_recent_time_entries

    assert_select ".personal-kanban-card.personal-kanban-updated-today[data-issue-id='1']" do
      assert_select '.personal-kanban-updated-badge', text: 'Today' do |badge|
        assert_equal "Updated: 12/01/2026 09:00 AM\nTime logged on: 12/23/2026", badge.first['title']
      end
    end
    assert_select ".personal-kanban-card.personal-kanban-updated-today[data-issue-id='3']" do
      assert_select '.personal-kanban-updated-badge', text: 'Today'
    end
    assert_select ".personal-kanban-card.personal-kanban-updated-yesterday[data-issue-id='7']" do
      assert_select '.personal-kanban-updated-badge', text: 'Yesterday'
    end
  end

  # 更新日時で決まった印は、それより前の作業時間があっても、マウスを載せたときに作業時間の行を出さない
  def test_badge_title_omits_time_entry_that_does_not_decide_mark
    show_recent_time_entries

    assert_select ".personal-kanban-card[data-issue-id='2'] .personal-kanban-updated-badge[title=?]",
                  'Updated: 12/23/2026 09:30 AM'
  end

  def test_time_entry_mark_is_in_japanese
    User.find(2).update!(language: 'ja')
    show_recent_time_entries

    assert_select ".personal-kanban-card[data-issue-id='1'] .personal-kanban-updated-badge[title*=?]",
                  '作業時間の日付: 2026/12/23'
  end

  # 作業時間を見る権限がなければ、作業時間で印は付かない（作業時間があることが分からないように）
  def test_time_entry_does_not_mark_card_without_view_time_entries
    Role.find(1).remove_permission!(:view_time_entries)
    show_recent_time_entries

    assert_select ".personal-kanban-card[data-issue-id='1']"
    assert_select ".personal-kanban-card[data-issue-id='1'] .personal-kanban-updated-badge", 0
    assert_select ".personal-kanban-card.personal-kanban-updated-yesterday[data-issue-id='3']"
  end

  # 印のための作業時間はカードごとに読まず、1 回で読む（上限の 5,000 件でも BATCH_SIZE 件ずつ）。
  # 表示項目の作業時間（本体がまとめて読む）は数えないよう、spent_on を見るものだけを数える
  def test_time_entries_for_marks_are_read_at_once
    count = 0
    counter = lambda do |*, payload|
      count += 1 if payload[:sql].match?(/FROM\W+time_entries\W.*spent_on/im) && payload[:name] != 'SCHEMA'
    end
    log_recent_time_entries
    ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { show_recent_updates }

    assert_operator card_ids.size, :>, 3
    assert_equal 1, count
  end

  # --- カードの詳細のパネル（設計メモ 4.12・4.27） ---

  # 右端に重ねる固定のパネル。サイドバーの外に置き、6.x でサイドバーを折りたたんでも出せるようにする
  def test_board_has_detail_panel_outside_sidebar
    create_board

    show

    assert_select '#personal-kanban #personal-kanban-detail.personal-kanban-detail[hidden]' do |panel|
      assert_equal '/projects/ecookbook/personal_kanban/issues/__ISSUE_ID__/notes', panel.first['data-url']
      assert_equal 'Issue details', panel.first['aria-label']
      assert_select 'button.personal-kanban-detail-close[type=button][title=Close][aria-label=Close]'
      assert_select '.personal-kanban-detail-body:empty'
    end
    assert_select '#sidebar #personal-kanban-detail', 0
    assert_select '#sidebar h3', text: 'Custom queries'
  end

  # パネルは、カードのメニューと一括操作の form の外に置く（パネルの中のリンクを送らない）
  def test_detail_panel_is_outside_context_menu_form
    create_board

    show

    assert_select 'form[data-cm-url] #personal-kanban-detail', 0
  end

  def test_board_has_no_detail_panel_without_board
    show

    assert_select '#personal-kanban-detail', 0
  end

  # --- 右クリックのメニュー（設計メモ 4.10） ---

  def test_board_is_wrapped_in_context_menu_form_with_back_url
    create_board

    show(row_field: 'assigned_to')

    assert_select 'script[src*=?]', 'context_menu'
    assert_select 'link[href*=?]', 'context_menu'
    assert_select 'form[data-cm-url=?]', '/issues/context_menu' do
      assert_select '.personal-kanban-board'
      assert_select 'input[type=hidden][name=back_url]' do |inputs|
        assert_equal '/projects/ecookbook/personal_kanban?row_field=assigned_to', inputs.first['value']
      end
    end
  end

  # カードのメニュー（設計メモ 4.26）。行・枠と、一番上・一番下にあるかは、メニューを開くときに JS が書く。
  def test_context_menu_form_carries_card_menu_fields
    create_board

    show

    assert_select 'script[src*=?]', 'personal_kanban_card_move'
    assert_select 'form[data-cm-url]' do
      assert_select 'input[type=hidden][name=?][value=?]', 'personal_kanban[project_id]', @project.id.to_s
      %w[row_user_id lane_key at_top at_bottom].each do |name|
        assert_select 'input[type=hidden][name=?]:not([value])', "personal_kanban[#{name}]", 1
      end
    end
  end

  def test_card_has_context_menu_class_hidden_checkbox_and_actions_button
    create_board

    show

    assert_select ".personal-kanban-card.hascontextmenu[data-issue-id='2']" do
      assert_select "input[type=checkbox][name='ids[]'][value='2']", 1
      assert_select 'a.js-contextmenu', 1
    end
  end

  def test_back_url_keeps_query_conditions
    create_board
    conditions = { set_filter: '1', f: %w[status_id subproject_id], op: { status_id: '*', subproject_id: '*' },
                   row_field: 'assigned_to', closed_range: 'all' }

    show(**conditions)

    assert_select 'form[data-cm-url] input[name=back_url]' do |inputs|
      path, query = CGI.unescape(inputs.first['value']).split('?', 2)
      assert_equal '/projects/ecookbook/personal_kanban', path
      assert_equal Rack::Utils.parse_nested_query(conditions.to_query), Rack::Utils.parse_nested_query(query)
    end
  end

  # 並べ替えられない行（未割り当て行、権限のない行）のカードにも右クリックのメニューを出す
  def test_cards_in_rows_that_cannot_be_sorted_have_context_menu
    create_board

    show

    assert_select '.personal-kanban-row.movable', 0
    assert_select '.personal-kanban-row.unassigned .personal-kanban-card:not(.hascontextmenu)', 0
    assert_select '.personal-kanban-row.unassigned .personal-kanban-card.hascontextmenu'
    assert_select '.personal-kanban-card:not(.hascontextmenu)', 0
  end

  # 同じチケットが2つの行に出るときは、カードごとに ids[] を1つずつ持つ
  def test_issue_in_two_rows_has_a_checkbox_per_card
    create_board
    field = IssueCustomField.create!(name: 'レビュアー', field_format: 'user', multiple: true, is_for_all: true,
                                     trackers: Tracker.all)
    Issue.find(1).tap { |i| i.custom_field_values = { field.id => %w[2 3] } }.save!

    show(row_field: "cf_#{field.id}")

    %w[2 3].each do |user_id|
      assert_select "[data-row-user-id='#{user_id}'] .personal-kanban-card.hascontextmenu[data-issue-id='1']", 1 do
        assert_select "input[name='ids[]'][value='1']", 1
      end
    end
  end

  def test_context_menu_is_not_included_without_cards
    create_board

    show(set_filter: 1, f: ['subject'], op: { subject: '~' }, v: { subject: ['no-such-issue-subject'] })

    assert_select '.personal-kanban-card', 0
    assert_select 'script[src*=?]', 'context_menu', 0
    assert_select 'form[data-cm-url]', 0
  end

  def test_context_menu_is_not_included_without_board
    show

    assert_select 'script[src*=?]', 'context_menu', 0
  end

  def test_positions_order_cards_in_lane
    board = create_board
    place(board, 3, 3, 'wip', 1)
    place(board, 3, 2, 'wip', 2)

    show

    assert_equal [3, 2], lane_card_ids(3, 'wip')
    assert_empty lane_card_ids(3, 'next')
  end

  # --- 枠の折りたたみ（personal_kanban.js が折りたたむ。サーバーはボタンと設定を出す） ---

  def lane_toggle_selector(user_id, lane_key)
    "[data-row-user-id='#{user_id}'] [data-lane-key='#{lane_key}'] " \
      'header button.personal-kanban-lane-toggle[type=button]'
  end

  # 折りたたんでも隠れるカードがない枠（3件以下）では、ボタンを隠す
  def test_lane_toggle_is_hidden_when_lane_has_three_cards_or_less
    board = create_board
    place(board, 3, 1, 'next', 3)
    Issue.find(1).update_columns(assigned_to_id: 3)

    show

    assert_equal 3, lane_card_ids(3, 'next').size
    assert_select "#{lane_toggle_selector(3, 'next')}[hidden]", 1
    assert_select "#{lane_toggle_selector(3, 'wip')}[hidden]", 1
  end

  def test_lane_toggle_is_shown_when_lane_has_four_cards_or_more
    board = create_board
    Issue.where(id: [1, 7]).update_all(assigned_to_id: 3)
    [2, 3, 1, 7].each.with_index(1) { |issue_id, position| place(board, 3, issue_id, 'next', position) }

    show

    assert_equal [2, 3, 1, 7], lane_card_ids(3, 'next')
    assert_select "#{lane_toggle_selector(3, 'next')}:not([hidden])[aria-expanded=true]", 1
    assert_select "#{lane_toggle_selector(3, 'next')}[title=?]", 'Collapse'
  end

  def test_board_tells_script_how_to_collapse_lanes
    create_board

    show

    assert_select '.personal-kanban-board', 1 do |boards|
      board = boards.first
      # 枠ごとの開閉（設計メモ 4.19）と、読み替える古い形式（閉じた枠の一覧）の置き場
      assert_equal "redmine_personal_kanban.lane_states.#{@project.id}", board['data-lane-states-storage-key']
      assert_equal "redmine_personal_kanban.collapsed_lanes.#{@project.id}",
                   board['data-legacy-collapse-storage-key']
      assert_equal '3', board['data-collapsed-visible-cards']
      assert_equal 'Collapse', board['data-collapse-label']
      assert_equal 'Expand', board['data-expand-label']
      assert_match(/\A%\{count\} more\z/, board['data-more-cards-label']) # JS が %{count} を件数に置き換える
      assert_match(/\A%\{count\} cards\z/, board['data-drag-count-label']) # 同じく、枚数（「3 / 5」など）に置き換える
      assert_equal 'Drop to move to the top', board['data-palette-label']
    end
  end

  # 開閉の状態を決める部品を、画面の部品より先に読む
  def test_board_loads_lane_state_script_before_board_script
    create_board

    show

    sources = css_select('script[src]').map { |script| script['src'] }
    states = sources.index { |src| src.include?('personal_kanban_lane_states') }
    board = sources.index { |src| src.match?(%r{/personal_kanban(-[0-9a-f]+)?\.js}) }
    assert states, sources.inspect
    assert board, sources.inspect
    assert_operator states, :<, board
  end

  # --- カードの項目（設計メモ 4.14） ---

  def set_card_columns(project_id, names)
    PersonalKanbanProjectSetting.create!(project_id: project_id, card_columns: names)
  end

  # カードの項目の名前（画面の順）。行の見出しやフィルターの部品は含めない。
  def card_field_classes(issue_id)
    css_select(".personal-kanban-card[data-issue-id='#{issue_id}'] .personal-kanban-card-field").map do |field|
      (field['class'].split - ['personal-kanban-card-field']).first
    end
  end

  def test_card_shows_columns_of_project_setting_in_order
    set_card_columns(1, %w[author category])
    create_board

    show

    assert_equal %w[author], card_field_classes(2) # category は空なので出さない
    assert_select ".personal-kanban-card[data-issue-id='2'] .personal-kanban-card-field.author", text: /John Smith/
  end

  # 保存済みクエリに切り替えても、カードの項目は変わらない（ユーザー決定 2026-12-19）
  def test_card_columns_do_not_change_with_saved_query_or_c
    set_card_columns(1, %w[created_on])
    create_board
    query = public_query('表示項目つき', column_names: %i[subject author due_date])

    show(query_id: query.id)
    assert_equal %w[created_on], card_field_classes(2)

    show(set_filter: 1, f: ['status_id'], op: { 'status_id' => '*' }, c: %w[tracker due_date])
    assert_equal %w[created_on], card_field_classes(2)
  end

  def test_card_does_not_repeat_row_field
    set_card_columns(1, %w[assigned_to created_on])
    create_board

    show

    assert_select ".personal-kanban-card[data-issue-id='2'] .created_on"
    assert_select '.personal-kanban-card .assigned_to', 0
  end

  def test_child_project_uses_nearest_card_columns_setting
    set_card_columns(1, %w[author])
    create_board
    child = Project.find(3)
    child.enable_module!(:personal_kanban)
    @request.session[:user_id] = 1 # admin

    show(child)
    assert_equal %w[author], card_field_classes(5)

    set_card_columns(3, %w[created_on])
    show(child)
    assert_equal %w[created_on], card_field_classes(5)
  end

  def test_empty_card_columns_show_only_fixed_fields
    set_card_columns(1, [])
    create_board

    show

    assert_empty card_field_classes(2)
    assert_select ".personal-kanban-card[data-issue-id='2'] .subject"
  end

  def test_global_card_columns_are_used_without_project_setting
    create_board

    global = { 'card_columns_mode' => 'custom', 'card_columns' => %w[due_date author] }
    with_settings plugin_redmine_personal_kanban: global do
      show
    end

    assert_equal %w[due_date author], card_field_classes(1)
  ensure
    Setting.clear_cache
  end

  # どこにも設定がなければ、本体の「チケットの一覧で表示する項目」（クエリの表示項目ではない）
  def test_core_default_columns_are_used_without_any_setting
    create_board
    query = public_query('表示項目つき', column_names: %i[subject due_date])

    with_settings issue_list_default_columns: %w[author status subject created_on] do
      show(query_id: query.id)
    end

    assert_equal %w[author created_on], card_field_classes(2)
  end

  # 親の設定に、子で使えないカスタムフィールドがあれば黙って飛ばす
  def test_custom_field_unavailable_in_child_is_skipped
    field = IssueCustomField.create!(name: '親だけ', field_format: 'string', is_for_all: false,
                                     projects: [@project], trackers: Tracker.all)
    set_card_columns(1, ["cf_#{field.id}", 'created_on'])
    create_board
    child = Project.find(3)
    child.enable_module!(:personal_kanban)
    @request.session[:user_id] = 1 # admin

    show(child)

    assert_response :success
    assert_equal %w[created_on], card_field_classes(5)
  end

  # 作業時間のように、本体がまとめて読む項目もカードの項目に合わせて読む
  def test_spent_hours_in_card_columns_are_preloaded
    set_card_columns(1, %w[spent_hours])
    create_board

    show

    assert_select ".personal-kanban-card[data-issue-id='1'] .spent_hours"
  end

  # 進捗率は、本体のプログレスバーの右に数字も出す（ユーザー決定 2026-12-20）
  def test_done_ratio_shows_percentage_next_to_progress_bar
    set_card_columns(1, %w[done_ratio])
    create_board
    Issue.find(2).update_columns(done_ratio: 30)
    Issue.find(3).update_columns(done_ratio: 0)

    show

    assert_select ".personal-kanban-card[data-issue-id='2'] .done_ratio" do
      assert_select 'table.progress'
      assert_select 'p.percent', text: '30%'
    end
    assert_select ".personal-kanban-card[data-issue-id='3'] .done_ratio p.percent", text: '0%'
  end

  def test_board_has_no_columns_selection
    create_board

    show

    assert_select '#query_form select[name=?]', 'c[]', 0
    assert_select '#query_form #options', 0
  end

  # --- カードのフッター（設計メモ 4.18） ---

  def footer(issue_id)
    ".personal-kanban-card[data-issue-id='#{issue_id}'] .personal-kanban-card-footer"
  end

  def test_footer_shows_project_and_tracker_on_the_left
    create_board

    show

    assert_select "#{footer(2)} .personal-kanban-card-source" do
      assert_select '.project', text: 'eCookbook'
      assert_select '.tracker', text: 'Feature request'
    end
  end

  # プロジェクト・トラッカー・優先度・担当者は、カードの項目に入っていても項目の行には出さない
  def test_footer_fields_are_not_repeated_in_card_fields
    set_card_columns(1, %w[project tracker priority assigned_to author])
    create_board
    field = IssueCustomField.create!(name: 'レビュアー', field_format: 'user', is_for_all: true, trackers: Tracker.all)

    show(row_field: "cf_#{field.id}") # 行が担当者でなくても、担当者は項目の行に出さない

    assert_equal %w[author], card_field_classes(2)
    assert_select "#{footer(2)} .personal-kanban-assignee"
  end

  # 優先度のアイコン: 低い=下向き、通常=なし、高い=上向き、最高=二重の上向き。title は優先度の名前
  def test_footer_shows_priority_icon_by_position_name
    create_board
    { 1 => 4, 2 => 5, 3 => 6, 7 => 8 }.each do |issue_id, priority_id| # Low, Normal（既定）, High, Immediate
      Issue.find(issue_id).update_columns(priority_id: priority_id)
    end

    show

    assert_select "#{footer(1)} .personal-kanban-priority.personal-kanban-priority-low[title=?]", 'Low' do
      assert_select 'svg[aria-hidden=true] path', 3
    end
    assert_select "#{footer(2)} .personal-kanban-priority", 0
    assert_select "#{footer(3)} .personal-kanban-priority.personal-kanban-priority-high[title=?]", 'High'
    assert_select "#{footer(7)} .personal-kanban-priority.personal-kanban-priority-highest[title=?]", 'Immediate' do
      assert_select 'svg path', 2
    end
  end

  # 無効にした優先度（古い名前が残る）と、名前のない優先度にはアイコンを出さない
  def test_footer_has_no_priority_icon_for_inactive_or_unnamed_priority
    create_board
    IssuePriority.find(8).update_column(:active, false) # 名前は highest のまま
    IssuePriority.find(6).update_column(:position_name, nil)
    Issue.find(3).update_columns(priority_id: 8)
    Issue.find(7).update_columns(priority_id: 6)

    show

    assert_response :success
    assert_select "#{footer(3)} .personal-kanban-priority", 0
    assert_select "#{footer(7)} .personal-kanban-priority", 0
  end

  # 担当者が見つからない（削除されたなど）ときは、未割り当てと同じく何も出さない
  def test_footer_shows_nothing_for_missing_assignee
    create_board
    Issue.find(2).update_columns(assigned_to_id: 99_999)

    show

    assert_response :success
    assert_select "#{footer(2)} .personal-kanban-assignee", 0
  end

  # トラッカーで並べ替えても、トラッカーの先読みとぶつからない
  def test_board_can_be_sorted_by_tracker
    create_board

    show(sort: 'tracker,id', row_field: 'assigned_to')

    assert_response :success
    assert_select "#{footer(2)} .tracker", text: 'Feature request'
  end

  # Gravatar が OFF ならログイン名を文字で出し、マウスオーバーで名前を出す
  def test_footer_shows_login_of_assignee_without_gravatar
    create_board

    with_settings(gravatar_enabled: '0') { show }

    assert_select "#{footer(2)} .personal-kanban-assignee[title=?]", 'Dave Lopper', text: 'dlopper'
    assert_select "#{footer(2)} img", 0
  end

  # マウスオーバーの名前は「ユーザ名の表示形式」に従う
  def test_footer_assignee_title_follows_user_format
    create_board

    with_settings(gravatar_enabled: '0', user_format: 'lastname_comma_firstname') { show }

    assert_select "#{footer(2)} .personal-kanban-assignee[title=?]", 'Lopper, Dave'
  end

  # Gravatar が ON なら本体のアバター。メールのない利用者はログイン名にする
  def test_footer_shows_avatar_of_assignee_with_gravatar
    create_board
    Issue.find(3).update_columns(assigned_to_id: 2)
    EmailAddress.where(user_id: 2).delete_all

    with_settings(gravatar_enabled: '1') { show }

    assert_select "#{footer(2)} .personal-kanban-assignee[title=?]", 'Dave Lopper' do
      assert_select 'img.gravatar'
    end
    assert_select "#{footer(3)} .personal-kanban-assignee[title=?]", 'John Smith', text: 'jsmith'
    assert_select "#{footer(3)} img", 0
  end

  # グループはグループ名を文字で出し、未割り当てなら何も出さない（Gravatar が ON でも）
  def test_footer_shows_group_name_and_nothing_for_unassigned
    create_board
    Issue.find(3).update_columns(assigned_to_id: 10) # A Team
    Issue.find(1).update_columns(assigned_to_id: nil)

    with_settings(gravatar_enabled: '1', issue_group_assignment: '1') { show }

    assert_select "#{footer(3)} .personal-kanban-assignee[title=?]", 'A Team', text: 'A Team'
    assert_select "#{footer(3)} img", 0
    assert_select "#{footer(1)} .personal-kanban-assignee", 0
  end

  # 行にする項目が担当者でも、フッターに担当者を出す
  def test_footer_shows_assignee_even_when_rows_are_assignees
    create_board

    show(row_field: 'assigned_to')

    assert_select "#{footer(2)} .personal-kanban-assignee", text: 'dlopper'
  end

  # SQL のうち、トラッカー・利用者・メールアドレス・優先度・プロジェクトを読むものの数
  def count_footer_queries(&block)
    count = 0
    pattern = /FROM\W+(trackers|users|email_addresses|enumerations|projects)\W/i
    callback = ->(*, payload) { count += 1 if payload[:sql].match?(pattern) && payload[:name] != 'SCHEMA' }
    ActiveSupport::Notifications.subscribed(callback, 'sql.active_record', &block)
    count
  end

  # カードが増えても、フッターのためにトラッカー・担当者・メールアドレス・優先度・プロジェクトを読む回数は増えない
  def test_footer_does_not_query_per_card
    create_board
    with_settings(gravatar_enabled: '1') do
      show # 本体の「プロジェクトへ移動」は、2回目から最近使ったプロジェクトを読むので、数える前に1回開く
      before = count_footer_queries { show }
      cards = card_ids.size
      [[2, 2, 6], [3, 3, 8], [2, 1, 4]].each do |assignee_id, tracker_id, priority_id|
        Issue.generate!(project_id: 1, assigned_to_id: assignee_id, tracker_id: tracker_id, priority_id: priority_id)
      end
      after = count_footer_queries { show }

      assert_equal cards + 3, card_ids.size # 足したチケットがボードに出ている
      assert_equal before, after
    end
  end

  # --- ラベル（設計メモ 4.34） ---

  def label_field(name = '分類', values = %w[急ぎ 調査], **attrs)
    field = IssueCustomField.create!({ name: name, field_format: 'enumeration', multiple: true, is_for_all: true,
                                       trackers: Tracker.all }.merge(attrs))
    values.each_with_index { |value, index| field.enumerations.create!(name: value, position: index + 1) }
    field.reload
  end

  def attach_label(issue_id, field, *enumerations)
    enumerations.each do |enumeration|
      CustomValue.new(customized_type: 'Issue', customized_id: issue_id, custom_field: field,
                      value: enumeration.id.to_s).save!(validate: false)
    end
  end

  def with_labels(*fields, colors: {}, &block)
    with_settings(plugin_redmine_personal_kanban: { 'label_field_ids' => fields.map { |field| field.id.to_s },
                                                    'label_colors' => colors }, &block)
  end

  def test_labels_are_shown_between_subject_and_fields
    set_card_columns(1, %w[author])
    field = label_field
    urgent, research = field.enumerations.to_a
    attach_label(2, field, research, urgent)
    create_board

    with_labels(field, colors: { urgent.id.to_s => '#c02020' }) { show }

    assert_select '.personal-kanban-card[data-issue-id="2"] .subject + .personal-kanban-labels' do
      assert_select '.personal-kanban-label', 2
      assert_select '.personal-kanban-label:first-child[style=?][title=?]', 'background-color: #c02020; color: #fff',
                    '急ぎ', text: '急ぎ'
      assert_select '.personal-kanban-label:last-child[style=?]', 'background-color: #e0e0e0; color: #000',
                    text: '調査'
    end
    assert_select '.personal-kanban-card[data-issue-id="2"] .personal-kanban-labels + .personal-kanban-card-field'
    assert_select '.personal-kanban-labels', 1 # ラベルのないカードには、欄ごと出さない
  end

  def test_label_name_is_escaped
    field = label_field('分類', ['<b>"急ぎ"</b>'])
    attach_label(2, field, field.enumerations.first)
    create_board

    with_labels(field) { show }

    assert_select '.personal-kanban-label b', 0
    assert_select '.personal-kanban-label[title=?]', '<b>"急ぎ"</b>', text: '<b>"急ぎ"</b>'
  end

  # ラベルにしたフィールドは、カードの項目に入っていても項目の行には出さない。ラベルにしなければ、前と同じく出す
  def test_label_field_is_not_repeated_in_card_fields
    field = label_field
    set_card_columns(1, ['author', "cf_#{field.id}"])
    attach_label(2, field, field.enumerations.first)
    create_board

    with_labels(field) { show }
    assert_equal %w[author], card_field_classes(2)

    with_labels { show }
    assert_equal ['author', "cf_#{field.id}"], card_field_classes(2)
    assert_select '.personal-kanban-labels', 0
  end

  # 行にする項目がカスタムフィールドのとき、本体は見えないフィールドの値も一緒に読む。それを出さない
  def test_hidden_label_field_is_not_shown
    field = label_field('分類', %w[急ぎ], visible: false, role_ids: [3])
    reviewer = IssueCustomField.create!(name: 'レビュアー', field_format: 'user', is_for_all: true,
                                        trackers: Tracker.all)
    attach_label(2, field, field.enumerations.first)
    create_board

    with_labels(field) { show(row_field: "cf_#{reviewer.id}") }

    assert_includes card_ids, 2
    assert_select '.personal-kanban-labels', 0
    assert_not_includes response.body, '急ぎ'
  end

  # 本体の設定の読み込みは数えない。MySQL では更新日時が秒単位で、設定のキャッシュを読み直すかどうかがタイミングで変わるため
  def count_queries(&block)
    count = 0
    ignored = ['SCHEMA', 'TRANSACTION', 'Setting Load']
    callback = ->(*, payload) { count += 1 unless ignored.include?(payload[:name]) }
    ActiveSupport::Notifications.subscribed(callback, 'sql.active_record', &block)
    count
  end

  # カードとラベルが増えても、画面を開くクエリの回数は増えない
  def test_labels_do_not_query_per_card
    fields = [label_field, label_field('部署', %w[営業 開発], visible: false, role_ids: [1])]
    issue = Issue.find(2)
    fields.each { |field| attach_label(2, field, field.enumerations.first) }
    create_board
    with_labels(*fields) { show } # 本体の「プロジェクトへ移動」の分を先に済ませる
    before = with_labels(*fields) { count_queries { show } }
    cards = card_ids.size
    5.times do
      added = Issue.generate!(project_id: 1, assigned_to_id: issue.assigned_to_id, tracker_id: issue.tracker_id,
                              priority_id: issue.priority_id, author_id: issue.author_id)
      fields.each { |field| attach_label(added.id, field, *field.enumerations) }
    end
    after = with_labels(*fields) { count_queries { show } }

    assert_equal cards + 5, card_ids.size
    assert_select '.personal-kanban-label', 2 + (5 * 4)
    assert_equal before, after
  end

  # --- 開始日・期日、工数の1行化（設計メモ 4.17） ---

  def card_field(issue_id, css)
    ".personal-kanban-card[data-issue-id='#{issue_id}'] .personal-kanban-card-field#{css}"
  end

  # 開始日と期日が両方あれば「期間: 開始日〜期日」の1行にし、色と title は日付ごとに付ける
  def test_start_and_due_dates_are_combined_into_period
    set_card_columns(1, %w[start_date due_date])
    create_board
    Issue.find(2).update_columns(start_date: Date.new(2026, 12, 9), due_date: Date.new(2026, 12, 10))

    travel_to(WEDNESDAY) { show }

    assert_equal %w[start_date], card_field_classes(2)
    assert_select card_field(2, '.start_date.due_date'), 1 do |field|
      assert_select '.label', text: "#{::I18n.t(:label_personal_kanban_period)}:"
      assert_includes field.text, "12/09/2026#{::I18n.t(:label_personal_kanban_period_separator)}12/10/2026"
      assert_select 'span.personal-kanban-date-today[title=?]', ::I18n.t(:text_personal_kanban_start_date_today)
      assert_select 'span.personal-kanban-date-eve[title=?]', ::I18n.t(:text_personal_kanban_due_date_eve)
    end
  end

  # 期間の行でも、過ぎた期日の後ろだけに「！」を付ける
  def test_overdue_due_date_in_period_has_alert_icon_after_due_date_only
    set_card_columns(1, %w[start_date due_date])
    create_board
    Issue.find(2).update_columns(start_date: Date.new(2026, 11, 20), due_date: Date.new(2026, 12, 1), status_id: 2)

    travel_to(WEDNESDAY) { show }

    assert_select card_field(2, '.start_date.due_date') do
      assert_select 'span.personal-kanban-date-past', 1
      assert_select 'span.personal-kanban-date-past svg.personal-kanban-alert', 1
      assert_select 'svg', 1
    end
  end

  # 片方しかなければ、その日付だけを元のラベルで出す
  def test_single_date_keeps_own_label
    set_card_columns(1, %w[start_date due_date])
    create_board
    Issue.find(2).update_columns(start_date: nil, due_date: Date.new(2026, 12, 25))
    Issue.find(3).update_columns(start_date: Date.new(2026, 12, 25), due_date: nil)

    travel_to(WEDNESDAY) { show }

    assert_equal %w[due_date], card_field_classes(2)
    assert_select card_field(2, '.due_date .label'), text: 'Due date:'
    assert_equal %w[start_date], card_field_classes(3)
  end

  # まとめた行は、2つのうち先に来るほうの位置に出す（項目の並びが期日、開始日の順でも「開始日〜期日」）
  def test_combined_field_takes_position_of_first_column
    set_card_columns(1, %w[author due_date created_on start_date estimated_hours spent_hours])
    create_board
    Issue.find(2).update_columns(start_date: Date.new(2026, 12, 9), due_date: Date.new(2026, 12, 25))

    travel_to(WEDNESDAY) { show }

    assert_equal %w[author due_date created_on estimated_hours], card_field_classes(2)
    assert_select card_field(2, '.due_date.start_date') do |field|
      assert_includes field.text, "12/09/2026#{::I18n.t(:label_personal_kanban_period_separator)}12/25/2026"
    end
  end

  # 作業時間と予定工数は「予実: 154.25/200.00」（作業時間/予定工数）の1行にし、作業時間へのリンクを残す（時間は小数の表示形式で比べる）
  def test_spent_and_estimated_hours_are_combined
    set_card_columns(1, %w[estimated_hours spent_hours])
    create_board

    with_settings(timespan_format: 'decimal') { show }

    assert_select card_field(1, '.estimated_hours.spent_hours'), 1 do |field|
      assert_select '.label', text: "#{::I18n.t(:label_personal_kanban_hours)}:"
      assert_includes field.text, '154.25/200.00'
      assert_select 'a[href=?]', '/projects/ecookbook/time_entries?issue_id=1', text: '154.25'
    end
  end

  # 子チケットのないチケットの合計は合計でない値と同じなので、両方の組を出すときは合計の行を省く（ユーザー承認 2026-12-20）
  def test_total_hours_row_is_omitted_when_same_as_own_hours
    set_card_columns(1, %w[spent_hours estimated_hours total_spent_hours total_estimated_hours])
    create_board

    show

    assert_equal %w[spent_hours], card_field_classes(1)
  end

  # 子チケットがあり合計が違えば、合計の組は合計でない組とは別の1行で出す
  def test_total_hours_are_combined_into_separate_row_when_different
    set_card_columns(1, %w[spent_hours estimated_hours total_spent_hours total_estimated_hours])
    create_board
    Issue.generate!(project_id: 1, parent_issue_id: 3, estimated_hours: 2.0)

    with_settings(timespan_format: 'decimal') { show }

    assert_equal %w[spent_hours total_spent_hours], card_field_classes(3)
    assert_select card_field(3, '.total_spent_hours.total_estimated_hours') do |field|
      assert_select '.label', text: "#{::I18n.t(:label_personal_kanban_total_hours)}:"
      assert_includes field.text, '1.00/3.00'
    end
    assert_select card_field(3, '.spent_hours.estimated_hours') do |field|
      assert_includes field.text, '1.00/1.00'
    end
  end

  # 作業時間がなくても 0.00 を出すので1行になり、子チケットがなければ合計の行は省く
  def test_zero_spent_hours_are_combined_and_same_total_is_omitted
    set_card_columns(1, %w[spent_hours estimated_hours total_spent_hours total_estimated_hours])
    create_board
    Issue.find(2).update_columns(estimated_hours: 8)

    with_settings(timespan_format: 'decimal') { show }

    assert_equal %w[spent_hours], card_field_classes(2)
    assert_select card_field(2, '.spent_hours.estimated_hours') do |field|
      assert_includes field.text, '0.00/8.00'
      assert_select 'a', 0
    end
  end

  # 合計でない組が片方しか出ていなければ、合計の行は省かない
  def test_total_hours_row_is_kept_when_own_pair_is_incomplete
    set_card_columns(1, %w[spent_hours estimated_hours total_spent_hours total_estimated_hours])
    create_board
    Issue.find(1).update_columns(estimated_hours: nil)

    show

    assert_equal %w[spent_hours total_spent_hours], card_field_classes(1)
  end

  # 合計の組だけを出しているときは、値が合計でない値と同じでも省かない
  def test_total_hours_alone_are_shown
    set_card_columns(1, %w[total_spent_hours total_estimated_hours])
    create_board

    with_settings(timespan_format: 'decimal') { show }

    assert_select card_field(1, '.total_spent_hours.total_estimated_hours') do |field|
      assert_includes field.text, '154.25/200.00'
    end
  end

  # 予定工数がなければ、作業時間だけを元のラベルで出す
  def test_spent_hours_alone_keep_own_label
    set_card_columns(1, %w[spent_hours estimated_hours])
    create_board
    Issue.find(1).update_columns(estimated_hours: nil)

    show

    assert_equal %w[spent_hours], card_field_classes(1)
    assert_select card_field(1, '.spent_hours .label'), text: 'Spent time:'
  end

  # --- 開始日・期日の色（設計メモ 4.15） ---

  def date_value(issue_id, column)
    ".personal-kanban-card[data-issue-id='#{issue_id}'] .personal-kanban-card-field.#{column}"
  end

  # 値だけに色の class と title を付け、ラベルには付けない
  def test_due_date_and_start_date_values_get_urgency_class_and_title
    set_card_columns(1, %w[start_date due_date])
    create_board
    Issue.find(2).update_columns(start_date: Date.new(2026, 12, 9), due_date: Date.new(2026, 12, 10)) # 水・木

    travel_to(WEDNESDAY) { show }

    assert_select date_value(2, 'start_date') do
      assert_select '.label.personal-kanban-date-today', 0
      assert_select 'span.personal-kanban-date-today[title=?]', ::I18n.t(:text_personal_kanban_start_date_today),
                    text: '12/09/2026'
    end
    assert_select date_value(2, 'due_date') do
      assert_select 'span.personal-kanban-date-eve[title=?]', ::I18n.t(:text_personal_kanban_due_date_eve)
    end
  end

  def test_overdue_due_date_gets_past_class
    set_card_columns(1, %w[due_date])
    create_board
    Issue.find(2).update_columns(due_date: Date.new(2026, 12, 1))

    travel_to(WEDNESDAY) { show }

    assert_select "#{date_value(2, 'due_date')} span.personal-kanban-date-past[title=?]",
                  ::I18n.t(:text_personal_kanban_due_date_past)
  end

  def test_closed_issue_dates_are_not_colored
    set_card_columns(1, %w[due_date])
    create_board
    Issue.find(2).update_columns(due_date: Date.new(2026, 12, 1), status_id: 5, closed_on: WEDNESDAY - 1.hour)

    travel_to(WEDNESDAY) { show(closed_range: 'all') }

    assert_select date_value(2, 'due_date')
    assert_select "#{date_value(2, 'due_date')} [class^=personal-kanban-date-]", 0
  end

  # 開始日を過ぎても、着手済み（トラッカーの既定のステータスでない）なら色を付けない
  def test_passed_start_date_is_colored_only_when_not_started
    set_card_columns(1, %w[start_date])
    create_board
    Issue.find(2).update_columns(start_date: Date.new(2026, 12, 1), status_id: 2) # Assigned
    Issue.find(3).update_columns(start_date: Date.new(2026, 12, 1), status_id: Issue.find(3).tracker.default_status_id)

    travel_to(WEDNESDAY) { show }

    assert_select "#{date_value(2, 'start_date')} [class^=personal-kanban-date-]", 0
    assert_select "#{date_value(3, 'start_date')} span.personal-kanban-date-past[title=?]",
                  ::I18n.t(:text_personal_kanban_start_date_past)
  end

  # 金曜に見ると、土・日・月の期日が「前日」（本体の休業日の既定は土日）
  def test_eve_reaches_next_working_day_when_viewed_on_friday
    set_card_columns(1, %w[due_date])
    create_board
    Issue.find(2).update_columns(due_date: Date.new(2026, 12, 14)) # 月
    Issue.find(3).update_columns(due_date: Date.new(2026, 12, 15)) # 火

    with_settings(non_working_week_days: %w[6 7]) { travel_to(WEDNESDAY + 2.days) { show } }

    assert_select "#{date_value(2, 'due_date')} span.personal-kanban-date-eve"
    assert_select "#{date_value(3, 'due_date')} [class^=personal-kanban-date-]", 0
  end

  # 色が付いた期日（前日・当日）は、日付の後ろに時計のアイコンを出す（6.x は本体の time、5.1 は同梱の SVG）
  def test_due_date_on_eve_or_today_has_clock_icon
    set_card_columns(1, %w[due_date])
    create_board
    Issue.find(2).update_columns(due_date: Date.new(2026, 12, 9))
    Issue.find(3).update_columns(due_date: Date.new(2026, 12, 10))

    travel_to(WEDNESDAY) { show }

    assert_select "#{date_value(3, 'due_date')} span.personal-kanban-date-eve svg.personal-kanban-clock", 1
    assert_select "#{date_value(2, 'due_date')} span.personal-kanban-date-today" do
      assert_select 'svg.personal-kanban-clock[aria-hidden=true]', 1
      assert_select 'svg.personal-kanban-alert', 0
      if Redmine::VERSION::MAJOR >= 6
        assert_select 'svg.personal-kanban-clock use[href$=?]', '#icon--time'
      else
        assert_select 'svg.personal-kanban-clock path', 2
      end
    end
  end

  # 期日が過ぎたら、時計ではなく「！」のアイコンにする（ユーザー決定 2026-12-20。6.x は本体の alert-circle）
  def test_overdue_due_date_has_alert_icon_instead_of_clock
    set_card_columns(1, %w[due_date])
    create_board
    Issue.find(2).update_columns(due_date: Date.new(2026, 12, 1))

    travel_to(WEDNESDAY) { show }

    assert_select "#{date_value(2, 'due_date')} span.personal-kanban-date-past" do
      assert_select 'svg.personal-kanban-alert[aria-hidden=true]', 1
      assert_select 'svg.personal-kanban-clock', 0
      if Redmine::VERSION::MAJOR >= 6
        assert_select 'svg.personal-kanban-alert use[href$=?]', '#icon--alert-circle'
      else
        assert_select 'svg.personal-kanban-alert path', 3
      end
    end
  end

  # 開始日には、色が付いてもアイコンを出さない（過ぎた未着手でも）
  def test_start_date_has_no_icon
    set_card_columns(1, %w[start_date])
    create_board
    Issue.find(2).update_columns(start_date: Date.new(2026, 12, 9))
    Issue.find(3).update_columns(start_date: Date.new(2026, 12, 1), status_id: Issue.find(3).tracker.default_status_id)

    travel_to(WEDNESDAY) { show }

    assert_select "#{date_value(2, 'start_date')} span.personal-kanban-date-today"
    assert_select "#{date_value(3, 'start_date')} span.personal-kanban-date-past"
    assert_select "#{date_value(2, 'start_date')} svg", 0
    assert_select "#{date_value(3, 'start_date')} svg", 0
  end

  def test_uncolored_due_date_has_no_clock_icon
    set_card_columns(1, %w[due_date])
    create_board
    Issue.find(2).update_columns(due_date: Date.new(2026, 12, 25))

    travel_to(WEDNESDAY) { show }

    assert_select date_value(2, 'due_date')
    assert_select "#{date_value(2, 'due_date')} svg", 0
  end

  def test_dates_far_ahead_are_not_colored
    set_card_columns(1, %w[due_date])
    create_board
    Issue.find(2).update_columns(due_date: Date.new(2026, 12, 25))

    travel_to(WEDNESDAY) { show }

    assert_select "#{date_value(2, 'due_date')} [class^=personal-kanban-date-]", 0
  end

  def test_saved_query_can_be_used
    create_board
    query = IssueQuery.create!(name: '機能だけ', project: @project, visibility: IssueQuery::VISIBILITY_PUBLIC,
                               user_id: 2, filters: { 'tracker_id' => { operator: '=', values: ['2'] } })

    show(query_id: query.id)

    assert_response :success
    assert_equal [2], card_ids
  end

  def test_row_field_can_be_multi_valued_user_custom_field
    create_board
    field = IssueCustomField.create!(name: 'レビュアー', field_format: 'user', multiple: true, is_for_all: true,
                                     trackers: Tracker.all)
    Issue.find(1).tap { |i| i.custom_field_values = { field.id => %w[2 3] } }.save!

    show(row_field: "cf_#{field.id}")

    assert_select "select#row_field option[value='cf_#{field.id}'][selected]"
    assert_equal [1], lane_card_ids(2, 'next')
    assert_equal [1], lane_card_ids(3, 'next')
  end

  def test_row_field_value_is_hidden_where_user_cannot_see_the_field
    create_board
    field = IssueCustomField.create!(name: 'レビュアー', field_format: 'user', multiple: true, is_for_all: true,
                                     trackers: Tracker.all, visible: false, role_ids: [1])
    # ユーザー型の値に選べるのはチケットのプロジェクトのメンバーだけ。dlopper を subproject1 のメンバーにする。
    # （値が正しくないと、検証の有無が User.current で変わり、テストが実行順に依存する）
    Member.create!(principal: User.find(3), project: Project.find(3), role_ids: [2])
    [1, 5].each { |id| Issue.find(id).tap { |i| i.custom_field_values = { field.id => %w[3] } }.save! }

    # jsmith は project 1 の Manager。subproject1（issue 5）ではメンバーではない
    show(row_field: "cf_#{field.id}")

    assert_equal [1], lane_card_ids(3, 'next')
    assert_includes card_ids('.personal-kanban-row.unassigned'), 5
  end

  def test_unknown_row_field_falls_back_to_assignee
    create_board

    show(row_field: 'cf_99999')

    assert_response :success
    assert_select "select#row_field option[value='assigned_to'][selected]"
    assert_equal [2, 3], lane_card_ids(3, 'next')
  end

  def test_shows_warning_when_issues_exceed_limit
    create_board
    PersonalKanbanController.stubs(:issue_limit).returns(2)

    show

    assert_select '.personal-kanban-over-limit', text: /2/
    assert_equal 2, card_ids.size
  end

  # 上限は全体設定で変えられる（設計メモ 4.28）。設定の下限（100）より少ないチケットで確かめるため、
  # 範囲の判定だけを外して読む。
  def test_limit_from_global_setting_is_used_for_cards_and_warning
    create_board
    RedminePersonalKanban::IssueLimit.stubs(:range).returns(1..5000)

    with_settings plugin_redmine_personal_kanban: { 'issue_limit' => '2' } do
      show
    end

    assert_select '.personal-kanban-over-limit', text: /2/
    assert_equal 2, card_ids.size
  end

  # --- 検索結果の件数（設計メモ 4.29） ---

  def visible_issue_count
    Issue.visible(User.find(2)).where(project_id: @project.self_and_descendants.ids).count
  end

  # ボードの条件（フィルター・行のグループ・終了済みのチケット）で絞った件数と、フィルターだけの件数を出す
  def test_issue_count_shows_board_count_and_filter_only_count
    show_closed_on_wednesday

    assert_select '.personal-kanban-issue-count-board', text: card_ids.uniq.size.to_s
    assert_select '.personal-kanban-issue-count-filter', text: visible_issue_count.to_s
    assert_operator card_ids.uniq.size, :<, visible_issue_count
  end

  def test_issue_count_without_filter_only_count_when_counts_are_same
    show_closed_on_wednesday(closed_range: 'all')

    assert_select '.personal-kanban-issue-count-board', text: visible_issue_count.to_s
    assert_select '.personal-kanban-issue-count-filter', 0
  end

  # 上限を超えても、件数は上限で切る前の数
  def test_issue_count_is_counted_before_limit
    create_board
    PersonalKanbanController.stubs(:issue_limit).returns(2)

    show(closed_range: 'all')

    assert_select '.personal-kanban-over-limit'
    assert_equal 2, card_ids.uniq.size
    assert_select '.personal-kanban-issue-count-board', text: visible_issue_count.to_s
  end

  def test_issue_count_counts_issues_after_row_group
    create_board
    group = selection_group # dlopper（3）
    Issue.where(project_id: [1, 3]).update_all(assigned_to_id: 2)
    Issue.where(id: [1, 3]).update_all(assigned_to_id: 3)

    show(row_group: group.id.to_s, closed_range: 'all')

    assert_select '.personal-kanban-issue-count-board', text: '2'
    assert_select '.personal-kanban-issue-count-filter', text: visible_issue_count.to_s
  end

  # 区切りは本体のロケールの書式（5.1 の英語は区切りなし）
  def test_issue_count_is_formatted_with_delimiter_of_locale
    User.find(2).update!(language: 'ja')
    create_board
    RedminePersonalKanban::IssueCount.stubs(:counts).returns([12_345, 67_890])

    show

    assert_select '.personal-kanban-issue-count-board', text: '12,345'
    assert_select '.personal-kanban-issue-count-filter', text: '67,890'
  end

  def test_no_warning_within_limit
    create_board

    show

    assert_select '.personal-kanban-over-limit', 0
  end

  def test_query_of_issue_list_in_session_is_not_changed
    create_board
    filters = { 'tracker_id' => { operator: '=', values: ['2'] } }
    @request.session[:issue_query] = { project_id: @project.id, filters: filters }

    show(set_filter: 1, f: ['status_id'], op: { 'status_id' => '*' })

    assert_equal filters, session[:issue_query][:filters]
  end

  # --- プロジェクト階層（Review Focus 4） ---

  def test_includes_descendant_issues_even_when_subprojects_are_not_displayed
    create_board

    with_settings display_subprojects_issues: '0' do
      show
    end

    assert_includes card_ids, 5 # subproject1 のチケット
  end

  def test_child_project_uses_ancestor_board_order_with_only_child_issues
    board = create_board
    Issue.where(id: [5, 13]).update_all(assigned_to_id: 2)
    place(board, 2, 13, 'wip', 1)
    place(board, 2, 5, 'wip', 2)
    child = Project.find(3)
    child.enable_module!(:personal_kanban)
    @request.session[:user_id] = 1 # admin

    show
    parent_order = lane_card_ids(2, 'wip')
    show(child)

    assert_response :success
    assert_equal [13, 5], parent_order
    assert_equal [13, 5], lane_card_ids(2, 'wip')
    assert_not_includes card_ids, 1 # 親プロジェクトのチケット
    assert_select '.personal-kanban-board-source', text: 'This project uses the board settings of "eCookbook".'
  end

  def test_child_project_shows_card_of_removed_lane_in_default_lane
    board = create_board
    Issue.where(id: [5, 13]).update_all(assigned_to_id: 2)
    place(board, 2, 13, 'gone', 1)
    place(board, 2, 5, 'next', 1)
    Project.find(3).enable_module!(:personal_kanban)
    @request.session[:user_id] = 1 # admin

    show(Project.find(3))

    assert_response :success
    assert_equal [5, 13], lane_card_ids(2, 'next')
  end

  def test_own_board_does_not_show_source
    create_board

    show

    assert_select '.personal-kanban-board-source', 0
  end

  def test_child_with_hidden_ancestor_does_not_show_ancestor_name
    parent = Project.generate!(name: 'Secret parent', is_public: false)
    child = Project.generate_with_parent!(parent, is_public: true)
    child.enable_module!(:personal_kanban)
    Member.create!(principal: User.find(2), project: child, role_ids: [1])
    create_board(parent)

    show(child)

    assert_response :success
    assert_select '.personal-kanban-board-source', text: 'This project uses the board settings of a parent project.'
    assert_select 'body', text: /Secret parent/, count: 0
  end

  # --- 終了済みの表示範囲 ---

  def test_default_shows_open_and_recently_closed_issues
    create_board(closed_range_mode: 'days', closed_range_days: 7, closed_sort_order: 'id_asc')
    travel_to(WEDNESDAY) do
      close(11, Time.utc(2026, 12, 3, 0, 30)) # 直近 7 日（12/3 以降）に入る
      close(12, Time.utc(2026, 12, 2, 23, 30)) # 範囲より前
      close(8, Time.utc(2026, 12, 9, 1, 0))

      show
    end

    ids = card_ids
    assert_includes ids, 1
    assert_includes ids, 11
    assert_includes ids, 8
    assert_not_includes ids, 12
    assert_equal [8, 11], card_ids(".personal-kanban-row.unassigned [data-lane-key='done']")
  end

  def test_clear_link_shows_recently_closed_issues
    create_board(closed_range_mode: 'days', closed_range_days: 7)
    travel_to(WEDNESDAY) do
      close(11, Time.utc(2026, 12, 8))

      show(set_filter: 1)
    end

    assert_includes card_ids, 11
    assert_includes card_ids, 1
  end

  def test_closed_range_uses_time_zone_of_user
    User.find(2).pref.update!(time_zone: 'Tokyo')
    create_board(closed_range_mode: 'this_week', week_start: 3)
    travel_to(Time.utc(2026, 12, 8, 16, 0)) do # 東京では水曜 1:00
      close(11, Time.utc(2026, 12, 8, 14, 30)) # 東京では火曜 23:30
      close(12, Time.utc(2026, 12, 8, 15, 30)) # 東京では水曜 0:30

      show
    end

    assert_not_includes card_ids, 11
    assert_includes card_ids, 12
  end

  # 11: 範囲内（12/8）に終了、12: 範囲より前（11/1）に終了、1: 未完了。表示範囲は直近 7 日（12/3 以降）。
  def show_closed_on_wednesday(**params)
    create_board(closed_range_mode: 'days', closed_range_days: 7)
    travel_to(WEDNESDAY) do
      close(11, Time.utc(2026, 12, 8))
      close(12, Time.utc(2026, 11, 1))
      show(**params)
    end
  end

  def test_closed_status_filter_still_uses_board_range
    show_closed_on_wednesday(set_filter: 1, f: ['status_id'], op: { 'status_id' => 'c' })

    assert_includes card_ids, 11
    assert_not_includes card_ids, 12
    assert_not_includes card_ids, 1
  end

  def test_individual_status_filter_still_uses_board_range
    show_closed_on_wednesday(set_filter: 1, f: ['status_id'], op: { 'status_id' => '=' }, v: { 'status_id' => %w[1 5] })

    assert_includes card_ids, 1
    assert_includes card_ids, 11
    assert_not_includes card_ids, 12
  end

  def test_open_status_filter_shows_no_closed_issues
    show_closed_on_wednesday(set_filter: 1, f: ['status_id'], op: { 'status_id' => 'o' })

    assert_includes card_ids, 1
    assert_not_includes card_ids, 11
    assert_not_includes card_ids, 12
  end

  def test_saved_query_uses_board_range
    query = IssueQuery.create!(name: '終了だけ', project: @project, visibility: IssueQuery::VISIBILITY_PUBLIC,
                               user_id: 2, filters: { 'status_id' => { operator: 'c', values: [''] } })

    show_closed_on_wednesday(query_id: query.id)

    assert_includes card_ids, 11
    assert_not_includes card_ids, 12
  end

  def test_closed_range_all_shows_issues_closed_before_range
    show_closed_on_wednesday(set_filter: 1, f: ['status_id'], op: { 'status_id' => 'c' }, closed_range: 'all')

    assert_includes card_ids, 11
    assert_includes card_ids, 12
    assert_select "select#closed_range option[value='all'][selected]"
  end

  def test_closed_range_all_without_filters_shows_all_issues
    show_closed_on_wednesday(closed_range: 'all')

    assert_includes card_ids, 1
    assert_includes card_ids, 12
  end

  def test_closed_range_select_describes_board_range
    show_closed_on_wednesday

    assert_select 'label[for=closed_range]', text: 'Closed issues'
    assert_select "select#closed_range option[value='board'][selected]", text: 'Board range (last 7 days)'
    assert_select "select#closed_range option[value='all']", text: 'All'
  end

  def test_closed_range_select_describes_this_week
    create_board(closed_range_mode: 'this_week', week_start: 3)

    show

    assert_select "select#closed_range option[value='board']", text: 'Board range (this week, starting Wednesday)'
  end

  def test_unknown_closed_range_falls_back_to_board_range
    show_closed_on_wednesday(closed_range: 'everything')

    assert_select "select#closed_range option[value='board'][selected]"
    assert_not_includes card_ids, 12
  end

  def test_this_week_starting_wednesday_hides_issues_closed_on_tuesday
    create_board(closed_range_mode: 'this_week', week_start: 3)
    travel_to(WEDNESDAY) do
      assert_equal 3, Date.current.cwday
      close(11, Time.utc(2026, 12, 8, 23, 0)) # 火曜
      close(12, Time.utc(2026, 12, 9, 0, 30)) # 水曜

      show
    end

    assert_not_includes card_ids, 11
    assert_includes card_ids, 12
  end

  # --- ドラッグアンドドロップ（Task 7） ---

  def movable_row_ids
    css_select('.personal-kanban-row.movable').map { |row| row['data-row-user-id'].to_i }
  end

  def test_board_tells_script_where_to_save_and_which_row_field
    create_board

    show(row_field: 'assigned_to')

    assert_select '.personal-kanban-board[data-positions-url=?][data-row-field=?]',
                  '/projects/ecookbook/personal_kanban/positions', 'assigned_to'
    assert_select '.personal-kanban-board[data-error-message=?]', ::I18n.t(:error_personal_kanban_invalid_move)
  end

  def test_own_permission_makes_only_own_row_movable
    Role.find(1).add_permission!(:manage_own_personal_kanban)
    Issue.find(1).update_columns(assigned_to_id: 2)
    create_board

    show

    assert_equal [2], movable_row_ids
  end

  def test_own_permission_makes_row_of_own_group_movable
    Role.find(1).add_permission!(:manage_own_personal_kanban)
    group = Group.find(10)
    group.users << User.find(2)
    Issue.find(1).update_columns(assigned_to_id: group.id)
    create_board

    show

    assert_equal [group.id], movable_row_ids
  end

  def test_others_permission_makes_all_rows_but_unassigned_movable
    Role.find(1).add_permission!(:manage_others_personal_kanban)
    Issue.find(1).update_columns(assigned_to_id: 2)
    create_board

    show

    assert_equal [2, 3], movable_row_ids.sort
    assert_select '.personal-kanban-row.unassigned'
    assert_select '.personal-kanban-row.unassigned.movable', 0
  end

  def test_no_row_is_movable_without_manage_permission
    Issue.find(1).update_columns(assigned_to_id: 2)
    create_board

    show

    assert_empty movable_row_ids
  end

  def card_color_style(status_id)
    "--pk-status-color: #{RedminePersonalKanban::StatusColors.defaults(IssueStatus.sorted.to_a)[status_id]}"
  end

  def test_card_has_status_color_from_settings
    Issue.find(2).update_columns(status_id: 2)
    Issue.find(3).update_columns(status_id: 1)
    create_board

    with_settings plugin_redmine_personal_kanban: { 'status_colors' => { '2' => '#3366Cc' } } do
      show
    end

    assert_select ".personal-kanban-card[data-issue-id='2'][style=?]", '--pk-status-color: #3366Cc'
    assert_select ".personal-kanban-card[data-issue-id='3'][style=?]", card_color_style(1)
  end

  # 設定がなくても、ステータスごとに違う色になる（新規と進行中を見分けられる）
  def test_card_has_default_status_color_without_settings
    Issue.find(2).update_columns(status_id: 2)
    Issue.find(3).update_columns(status_id: 1)
    create_board

    show

    assert_select ".personal-kanban-card[data-issue-id='2'][style=?]", card_color_style(2)
    assert_select ".personal-kanban-card[data-issue-id='3'][style=?]", card_color_style(1)
    assert_not_equal card_color_style(1), card_color_style(2)
  end

  def test_card_ignores_malformed_status_color
    Issue.find(2).update_columns(status_id: 2)
    create_board

    ['red; background: url(x)', "#3366cc\n", '#fff', ''].each do |color|
      with_settings plugin_redmine_personal_kanban: { 'status_colors' => { '2' => color } } do
        show
      end

      assert_select ".personal-kanban-card[data-issue-id='2'][style='#{card_color_style(2)}']", 1,
                    "color: #{color.inspect}"
    end
  end

  def test_card_ignores_status_colors_that_are_not_a_hash
    Issue.find(2).update_columns(status_id: 2)
    create_board

    with_settings plugin_redmine_personal_kanban: { 'status_colors' => ['#3366cc'] } do
      show
    end

    assert_response :success
    assert_select ".personal-kanban-card[data-issue-id='2'][style=?]", card_color_style(2)
  end

  def test_no_row_is_movable_in_closed_project
    Role.find(1).add_permission!(:manage_others_personal_kanban)
    @project.update_column(:status, Project::STATUS_CLOSED)
    create_board

    show

    assert_response :success
    assert_empty movable_row_ids
  end

  # --- 既定のクエリ（設計メモ 4.11） ---

  def public_query(name, project: @project, **attrs)
    IssueQuery.create!(name: name, project: project, visibility: IssueQuery::VISIBILITY_PUBLIC, user_id: 2, **attrs)
  end

  def feature_query
    public_query('機能だけ', filters: { 'tracker_id' => { operator: '=', values: ['2'] } },
                         column_names: %i[subject priority])
  end

  def test_default_query_is_used_without_conditions
    query = feature_query
    create_board(default_query_id: query.id)

    show

    assert_response :success
    assert_equal [2], card_ids
    assert_select '.personal-kanban-default-query', text: /機能だけ/
    assert_select '#sidebar a.query.selected', text: '機能だけ'
    assert_select '.personal-kanban-default-query-unusable', 0
  end

  def test_default_query_is_not_used_when_cleared_or_another_query_is_chosen
    other = public_query('2番だけ', filters: { 'issue_id' => { operator: '=', values: ['3'] } })
    create_board(default_query_id: feature_query.id)

    show(set_filter: 1)
    cleared = card_ids
    assert_select '.personal-kanban-default-query', 0

    show(query_id: other.id)

    assert_operator cleared.size, :>, 1
    assert_equal [3], card_ids
    assert_select '.personal-kanban-default-query', 0
  end

  def test_unusable_default_query_shows_notice_and_opens_with_all_statuses
    query = feature_query
    create_board(default_query_id: query.id)
    show(set_filter: 1)
    expected = card_ids
    query.destroy

    show

    assert_response :success
    assert_select '.personal-kanban-default-query-unusable'
    assert_select '.personal-kanban-default-query', 0
    assert_equal expected.sort, card_ids.sort
  end

  def test_child_project_uses_default_query_of_ancestor_board
    query = public_query('5番だけ', filters: { 'issue_id' => { operator: '=', values: ['5'] } })
    create_board(default_query_id: query.id)
    child = Project.find(3)
    child.enable_module!(:personal_kanban)
    @request.session[:user_id] = 1 # admin

    show(child)

    assert_response :success
    assert_equal [5], card_ids
    assert_select '.personal-kanban-default-query', text: /5番だけ/
  end

  # URL で条件を指定して開いたときは、既定のクエリを使わない（ユーザー決定 2026-12-16）
  def test_url_conditions_take_precedence_over_default_query
    create_board(default_query_id: feature_query.id)

    [{ f: ['status_id'], op: { status_id: 'o' } }, { fields: ['status_id'], operators: { status_id: 'o' } },
     { status_id: 'o' }, { tracker_id: '1' }, { without_default: '1' }].each do |conditions|
      show(**conditions)

      assert_response :success
      assert_select '.personal-kanban-default-query', 0, conditions.inspect
      assert_not_equal [2], card_ids, conditions.inspect
    end
  end

  # ボード画面だけの選択（行にする項目、終了済みのチケット）は条件に数えない
  def test_default_query_is_used_with_only_board_options
    create_board(default_query_id: feature_query.id)

    show(row_field: 'assigned_to', closed_range: 'all')

    assert_select '.personal-kanban-default-query', text: /機能だけ/
    assert_equal [2], card_ids
  end

  # 表示項目（c[]）はボードでは効かないので、条件に数えない（設計メモ 4.14）
  def test_default_query_is_used_with_only_columns_in_url
    create_board(default_query_id: feature_query.id)

    show(c: %w[subject tracker])

    assert_select '.personal-kanban-default-query', text: /機能だけ/
    assert_equal [2], card_ids
  end

  # 既定のクエリはフィルターだけに使い、表示項目はカードの項目の設定で決める（ユーザー決定 2026-12-19）
  def test_default_query_does_not_decide_card_columns
    set_card_columns(1, %w[author])
    create_board(default_query_id: feature_query.id)

    show

    assert_equal [2], card_ids
    assert_equal %w[author], card_field_classes(2)
  end

  # 本体の短縮形でステータスを指定したら、ステータスを「すべて」にする既定を足さない
  def test_short_form_status_is_kept
    create_board

    show(status_id: 'c', closed_range: 'all')

    assert_select 'script', text: /addFilter\("status_id", "c"/ # フィルターは本体の JS が描く
    assert_select '.personal-kanban-card:not(.closed)', 0
  end

  # 既定のクエリのステータスのフィルターは、そのまま使う（ステータスを「すべて」にしない）
  def test_default_query_keeps_its_status_filter
    query = public_query('未完了だけ', filters: { 'status_id' => { operator: 'o', values: [''] } })
    create_board(default_query_id: query.id)
    show(set_filter: 1, closed_range: 'all')
    assert_select '.personal-kanban-card.closed' # クエリを使わなければ終了済みも出る

    show(closed_range: 'all')

    assert_select '.personal-kanban-default-query', text: /未完了だけ/
    assert_select 'script', text: /addFilter\("status_id", "o"/ # フィルターは本体の JS が描く
    assert_select '.personal-kanban-card.closed', 0
  end

  # 子プロジェクトだけのメンバーは、親のプロジェクトのクエリを見られないことがある（本体の Query#visible? と同じ）
  def test_child_project_member_without_access_to_board_project_gets_notice
    query = public_query('5番だけ', filters: { 'issue_id' => { operator: '=', values: ['5'] } })
    create_board(default_query_id: query.id)
    child = Project.find(3)
    child.enable_module!(:personal_kanban)
    Role.non_member.remove_permission!(:view_issues)
    Member.create!(principal: User.find(9), project: child, role_ids: [1])
    @request.session[:user_id] = 9

    show(child)

    assert_response :success
    assert_select '.personal-kanban-default-query', 0
    assert_select '.personal-kanban-default-query-unusable'
  end

  # --- ROOT のチケット（設計メモ 4.13） ---

  # root > child > grandchild（どれも project 1）
  def issue_tree(**root_attrs)
    root = Issue.generate!({ project_id: 1, subject: '最上位の親', assigned_to_id: 2 }.merge(root_attrs))
    child = Issue.generate!(project_id: 1, subject: '子', assigned_to_id: 2, parent_issue_id: root.id)
    grandchild = Issue.generate!(project_id: 1, subject: '孫', assigned_to_id: 2, parent_issue_id: child.id)
    [root, child, grandchild]
  end

  def root_link_selector(issue)
    ".personal-kanban-card[data-issue-id='#{issue.id}'] .personal-kanban-card-root"
  end

  def test_card_of_child_and_grandchild_shows_root_issue
    root, child, grandchild = issue_tree
    create_board

    show

    assert_response :success
    [child, grandchild].each do |issue|
      assert_select root_link_selector(issue), 1 do
        assert_select 'a[href=?]', "/issues/#{root.id}", text: "##{root.id} 最上位の親"
      end
    end
    assert_select root_link_selector(root), 0
    assert_select root_link_selector(Issue.find(2)), 0 # 親のないチケット
  end

  def test_root_issue_is_above_subject
    _, child, = issue_tree
    create_board

    show

    card = css_select(".personal-kanban-card[data-issue-id='#{child.id}']").first
    classes = card.css('.personal-kanban-card-root, .subject').map { |node| node['class'] }
    assert_equal %w[personal-kanban-card-root subject], classes
  end

  # 見えない ROOT は番号も出さない（決定 9）。dlopper は project 1 の Developer で、非公開のチケットは
  # 自分が作成者か担当者のものしか見られない。
  def test_invisible_root_issue_is_not_shown
    root, child, = issue_tree(is_private: true, assigned_to_id: nil)
    child.reload.update!(assigned_to_id: 3) # 孫の作成で lock_version が進んでいる
    create_board
    Role.find(2).add_permission!(:view_personal_kanban)
    @request.session[:user_id] = 3

    assert_not root.reload.visible?(User.find(3)) # 前提

    show

    assert_response :success
    assert_select ".personal-kanban-card[data-issue-id='#{child.id}']"
    assert_select ".personal-kanban-card[data-issue-id='#{root.id}']", 0
    assert_select '.personal-kanban-card-root', 0
    # 「&#39;」のような HTML の実体参照に当たらないよう、「#」の前が「&」でないものだけを数える
    assert_no_match(/(?<!&)##{root.id}\b/, response.body)
    assert_not_includes response.body, '最上位の親'
  end

  def test_root_issue_can_be_hidden_by_board_setting
    issue_tree
    create_board(show_root_issue: false)

    show

    assert_response :success
    assert_select '.personal-kanban-card-root', 0
  end

  # ボード画面を開いたときに、チケットのテーブルを読んだ回数。識別子の引用符は DB ごとに違うので問わない。
  def issue_select_count(&block)
    count = 0
    counter = lambda do |*, payload|
      count += 1 if payload[:sql].match?(/\ASELECT .*FROM [`"]?issues[`"]?\s/m) && payload[:name] != 'SCHEMA'
    end
    ActiveSupport::Notifications.subscribed(counter, 'sql.active_record', &block)
    count
  end

  def root_shown_card_ids
    css_select('.personal-kanban-card').select { |card| card.at_css('.personal-kanban-card-root') }
                                       .map { |card| card['data-issue-id'].to_i }
  end

  # ROOT はカードごとに読まず、まとめて 1 回で読む
  def test_root_issues_are_loaded_at_once
    board = create_board
    trees = [issue_tree]
    show # 初回だけのクエリを測定から外す
    few = issue_select_count { show }
    2.times { trees << issue_tree }
    many = issue_select_count { show }
    assert_equal trees.flat_map { |_, child, grandchild| [child.id, grandchild.id] }.sort, root_shown_card_ids.sort
    board.update!(show_root_issue: false)
    without_root = issue_select_count { show }

    assert_operator few, :>, 0
    assert_equal few, many
    assert_equal 1, many - without_root
  end

  # --- 同じ枠の親子（設計メモ 4.32） ---

  def test_family_cards_are_indented_below_their_parent
    root, child, grandchild = issue_tree
    great = Issue.generate!(project_id: 1, subject: '曾孫', assigned_to_id: 2, parent_issue_id: grandchild.id)
    fifth = Issue.generate!(project_id: 1, subject: '5 段目', assigned_to_id: 2, parent_issue_id: great.id)
    family = [root, child, grandchild, great, fifth]
    create_board

    show

    assert_response :success
    cards = family.map { |issue| css_select(".personal-kanban-card[data-issue-id='#{issue.id}']").first }
    assert_equal([nil, root.id.to_s, "#{child.id} #{root.id}"],
                 cards.first(3).map { |card| card['data-ancestor-ids'] })
    # 字下げは 3 段で止め、それより深いカードは 3 段目と同じにする
    three = %w[personal-kanban-nested personal-kanban-nested-deep personal-kanban-nested-deeper]
    assert_equal([[], three.first(1), three.first(2), three, three],
                 cards.map { |card| card['class'].split.grep(/nested/) })
    assert(cards.all? { |card| card['data-lane-order'] })
    ids = css_select('.personal-kanban-card').map { |card| card['data-issue-id'].to_i }
    assert_equal family.map(&:id), ids[ids.index(root.id), 5]
  end

  def test_family_cards_are_not_indented_when_turned_off
    issue_tree
    create_board(group_family: false)

    show

    assert_response :success
    assert_select '.personal-kanban-nested', 0
    assert_select '.personal-kanban-card[data-ancestor-ids]', 0
    assert_select '.personal-kanban-card[data-lane-order]', 0
  end

  # 見えない祖先は、番号も出さない
  def test_invisible_ancestor_is_not_in_card_attributes
    root, child, grandchild = issue_tree
    Issue.where(id: child.id).update_all(is_private: true, assigned_to_id: nil)
    Issue.where(id: [root.id, grandchild.id]).update_all(assigned_to_id: 3)
    create_board
    Role.find(2).add_permission!(:view_personal_kanban)
    @request.session[:user_id] = 3

    show

    card = css_select(".personal-kanban-card[data-issue-id='#{grandchild.id}']").first
    assert_equal root.id.to_s, card['data-ancestor-ids']
    assert_select ".personal-kanban-card[data-issue-id='#{child.id}']", 0
  end

  # 親子をまとめても、チケットを読む回数は増えない
  def test_grouping_families_reads_no_more_issues
    board = create_board
    issue_tree
    show # 初回だけのクエリを測定から外す
    grouped = issue_select_count { show }
    board.update!(group_family: false)

    assert_equal issue_select_count { show }, grouped
  end

  # --- 進行中チケットの枠（設計メモ 4.20） ---

  # 表示の置き場は変えない（ユーザー決定 Q-B の B2）。並べていない未完了のカードは、進行中でも新規チケットの枠に出る
  def test_unplaced_in_progress_issue_stays_in_new_issue_lane
    create_board(in_progress_lane_key: 'wip', in_progress_status_ids: [2])
    Issue.find(2).update_columns(status_id: 2, done_ratio: 50)

    show

    assert_includes lane_card_ids(3, 'next'), 2
    assert_empty lane_card_ids(3, 'wip')
  end

  # --- 並べていないカードの並び順（設計メモ 4.22） ---

  def test_unplaced_open_cards_follow_new_issue_sort_order
    create_board(default_sort_order: 'id_desc')

    show

    assert_equal [3, 2], lane_card_ids(3, 'next')
  end

  def test_unplaced_open_cards_can_follow_updated_on
    create_board(default_sort_order: 'updated_on_desc')
    Issue.find(2).update_columns(updated_on: 1.day.ago)
    Issue.find(3).update_columns(updated_on: 2.days.ago)

    show

    assert_equal [2, 3], lane_card_ids(3, 'next')
  end

  def test_unplaced_open_cards_can_follow_updated_on_ascending
    create_board(default_sort_order: 'updated_on_asc')
    Issue.find(2).update_columns(updated_on: 1.day.ago)
    Issue.find(3).update_columns(updated_on: 2.days.ago)

    show

    assert_equal [3, 2], lane_card_ids(3, 'next')
  end

  # 手で並べたカードは position の順のまま、並べていないカードはその後ろに並び順で
  def test_placed_cards_keep_their_order_before_unplaced_cards
    board = create_board(default_sort_order: 'id_desc')
    Issue.where(id: [1, 7]).update_all(assigned_to_id: 3)
    place(board, 3, 2, 'next', 1)

    show

    assert_equal [2, 7, 3, 1], lane_card_ids(3, 'next')
  end

  def test_unplaced_closed_cards_follow_closed_sort_order
    create_board(closed_range_mode: 'days', closed_range_days: 7, closed_sort_order: 'id_desc')
    travel_to(WEDNESDAY) do
      close(8, Time.utc(2026, 12, 9, 1, 0))
      close(11, Time.utc(2026, 12, 8))
      show
    end

    ids = card_ids(".personal-kanban-row.unassigned [data-lane-key='done']")
    assert_includes ids, 8
    assert_includes ids, 11
    assert_equal ids.sort.reverse, ids
  end

  def test_unplaced_closed_cards_can_follow_id_ascending
    create_board(closed_range_mode: 'days', closed_range_days: 7, closed_sort_order: 'id_asc')
    travel_to(WEDNESDAY) do
      close(11, Time.utc(2026, 12, 9, 1, 0))
      close(8, Time.utc(2026, 12, 8))
      Issue.find(8).update_columns(updated_on: Time.utc(2026, 12, 9, 2, 0)) # 更新日の順なら 8 が先
      show
    end

    ids = card_ids(".personal-kanban-row.unassigned [data-lane-key='done']")
    assert_equal [8, 11], ids & [8, 11]
    assert_equal ids.sort, ids
  end

  # 完了チケットの枠が「新規チケットの枠と同じ」なら、未完了を新規の並び順で並べ、その後ろに完了したものを完了の並び順で（Q2 の A）
  def test_closed_cards_follow_open_cards_when_closed_lane_is_new_issue_lane
    create_board(closed_lane_key: nil, closed_range_mode: 'days', closed_range_days: 7,
                 default_sort_order: 'id_asc', closed_sort_order: 'id_desc')
    travel_to(WEDNESDAY) do
      close(8, Time.utc(2026, 12, 9, 1, 0))
      close(11, Time.utc(2026, 12, 8))
      show
    end

    ids = card_ids(".personal-kanban-row.unassigned [data-lane-key='next']")
    closed_ids, open_ids = ids.partition { |id| Issue.find(id).closed? }
    assert_includes closed_ids, 8
    assert_includes closed_ids, 11
    assert_not_empty open_ids
    assert_equal open_ids.sort + closed_ids.sort.reverse, ids
  end

  # --- 行にする項目の既定値（設計メモ 4.23） ---

  def reviewer_field
    IssueCustomField.create!(name: 'レビュアー', field_format: 'user', multiple: true, is_for_all: true,
                             trackers: Tracker.all).tap do |field|
      Issue.find(1).tap { |i| i.custom_field_values = { field.id => %w[2] } }.save!
    end
  end

  def test_board_uses_row_field_of_project_setting
    create_board
    field = reviewer_field
    PersonalKanbanProjectSetting.create!(project_id: 1, row_field: "cf_#{field.id}")

    show

    assert_select "select#row_field option[value='cf_#{field.id}'][selected]"
    assert_equal [1], lane_card_ids(2, 'next')
    assert_select ".personal-kanban-board[data-row-field='cf_#{field.id}']"
  end

  def test_row_field_in_url_wins_over_setting
    create_board
    field = reviewer_field
    PersonalKanbanProjectSetting.create!(project_id: 1, row_field: "cf_#{field.id}")

    show(row_field: 'assigned_to')

    assert_select "select#row_field option[value='assigned_to'][selected]"
    assert_equal [2, 3], lane_card_ids(3, 'next')
  end

  def test_unknown_row_field_in_url_falls_back_to_setting
    create_board
    field = reviewer_field
    with_settings plugin_redmine_personal_kanban: { 'row_field' => "cf_#{field.id}" } do
      show(row_field: 'cf_99999')
    end

    assert_select "select#row_field option[value='cf_#{field.id}'][selected]"
  end

  def test_child_project_uses_row_field_of_ancestor
    create_board
    field = reviewer_field
    PersonalKanbanProjectSetting.create!(project_id: 1, row_field: "cf_#{field.id}")
    Project.find(3).enable_module!(:personal_kanban)
    @request.session[:user_id] = 1

    show(Project.find(3))

    assert_select "select#row_field option[value='cf_#{field.id}'][selected]"
  end

  # --- 行のグループ（設計メモ 4.24） ---

  # dlopper（3）だけをメンバーにした選択用のグループ
  def selection_group
    Group.create!(lastname: 'Selection').tap { |group| group.users << User.find(3) }
  end

  def row_ids
    css_select('.personal-kanban-row').map { |row| row['data-row-user-id'] }
  end

  def test_row_group_in_url_keeps_member_rows
    create_board
    group = selection_group

    show(row_group: group.id.to_s)

    assert_equal ['3'], row_ids
    assert_select "select#row_group option[value='#{group.id}'][selected]"
  end

  def test_row_group_select_has_none_and_groups
    create_board
    group = selection_group

    show

    assert_select 'select#row_group option[selected][value=none]', text: '(No filter)'
    assert_select "select#row_group option[value='#{group.id}']", text: 'Selection'
    assert_select 'select#row_group option[value="12"]', 0
    assert_includes row_ids, nil, '絞らなければ未割り当ての行も出る'
  end

  def test_board_uses_row_group_of_project_setting
    create_board
    group = selection_group
    PersonalKanbanProjectSetting.create!(project_id: 1, row_group: group.id.to_s)

    show

    assert_equal ['3'], row_ids
  end

  def test_none_in_url_wins_over_setting
    create_board
    group = selection_group
    PersonalKanbanProjectSetting.create!(project_id: 1, row_group: group.id.to_s)

    show(row_group: 'none')

    assert_includes row_ids, nil
    assert_select 'select#row_group option[selected][value=none]'
  end

  def test_unknown_row_group_in_url_falls_back_to_setting
    create_board
    group = selection_group
    PersonalKanbanProjectSetting.create!(project_id: 1, row_group: group.id.to_s)

    show(row_group: '12')

    assert_equal ['3'], row_ids
  end

  # 行のグループだけを URL に付けても、既定のクエリは使う（条件ではない）
  def test_row_group_is_not_a_query_condition
    query = IssueQuery.create!(name: '既定', project: @project, visibility: IssueQuery::VISIBILITY_PUBLIC,
                               filters: { 'tracker_id' => { operator: '=', values: ['2'] } })
    create_board(default_query_id: query.id)

    show(row_group: 'none')

    ids = card_ids.uniq
    assert_not_empty ids
    assert_equal [2], Issue.where(id: ids).distinct.pluck(:tracker_id), '既定のクエリ（トラッカー 2）で絞っている'
  end

  # ユーザーを見られる範囲が限られた人には、見えないグループを出さない（本体の担当者の選択肢と同じ）
  def test_row_group_hides_groups_invisible_to_viewer
    create_board
    group = selection_group
    PersonalKanbanProjectSetting.create!(project_id: 1, row_group: group.id.to_s)
    Role.update_all(users_visibility: 'members_of_visible_projects')

    show(row_group: group.id.to_s)

    assert_select "select#row_group option[value='#{group.id}']", 0
    assert_select 'select#row_group option[selected][value=none]'
    assert_includes row_ids, nil, '見えないグループの既定値と URL では絞らない'
  end

  def test_unreadable_row_group_values_in_url_are_ignored
    create_board
    [[''], { 'a' => '1' }, '', 'abc', '99999999999999999999'].each do |value|
      show(row_group: value)

      assert_response :success, value.inspect
      assert_includes row_ids, nil, value.inspect
    end
  end

  # 保存済みクエリに切り替えたときは、行のグループを既定値に戻す（Q8-7 の A）
  def test_switching_saved_query_resets_row_group_to_default
    create_board
    group = selection_group
    PersonalKanbanProjectSetting.create!(project_id: 1, row_group: group.id.to_s)
    query = IssueQuery.create!(name: '保存', project: @project, visibility: IssueQuery::VISIBILITY_PUBLIC)

    show(query_id: query.id)

    assert_equal ['3'], row_ids
    assert_select "select#row_group option[value='#{group.id}'][selected]"
  end

  def test_group_without_members_shows_no_data
    create_board
    group = Group.create!(lastname: 'Empty')

    show(row_group: group.id.to_s)

    assert_empty row_ids
    assert_select '.nodata'
  end

  # 上限は行のグループで絞った後の件数で数える（PR 10。チケットを取ってくる段階で絞る）
  def test_issue_limit_counts_issues_after_row_group
    create_board
    group = selection_group # dlopper（3）
    Issue.where(project_id: [1, 3]).update_all(assigned_to_id: 2)
    Issue.where(id: [1, 3]).update_all(assigned_to_id: 3)
    PersonalKanbanController.stubs(:issue_limit).returns(2)

    show(row_group: group.id.to_s, closed_range: 'all')

    assert_select '.personal-kanban-over-limit', 0
    assert_equal [1, 3], card_ids.uniq.sort
  end

  def test_over_limit_with_row_group_has_no_note_about_counting
    create_board
    group = selection_group
    Issue.where(project_id: [1, 3]).update_all(assigned_to_id: 3)
    PersonalKanbanController.stubs(:issue_limit).returns(2)

    show(row_group: group.id.to_s, closed_range: 'all')

    assert_select '.personal-kanban-over-limit'
    assert_select '.personal-kanban-over-limit', text: /Rows of group/, count: 0
  end

  # カスタムフィールドの行も、取ってくる段階で絞る。複数の値を持つチケットはメンバーの行にだけ出る
  def test_issue_limit_counts_issues_after_row_group_of_custom_field_rows
    create_board
    group = selection_group # dlopper（3）
    field = IssueCustomField.create!(name: 'Reviewer', field_format: 'user', multiple: true, is_for_all: true,
                                     trackers: Tracker.all, visible: true)
    { 1 => %w[3 2], 3 => %w[3], 5 => %w[2] }.each do |issue_id, values|
      values.each { |value| CustomValue.create!(customized: Issue.find(issue_id), custom_field: field, value: value) }
    end
    PersonalKanbanController.stubs(:issue_limit).returns(2)

    show(row_field: "cf_#{field.id}", row_group: group.id.to_s, closed_range: 'all')

    assert_select '.personal-kanban-over-limit', 0
    assert_equal ['3'], row_ids
    assert_equal [1, 3], card_ids.sort
  end

  # グループ自身に割り当てたチケットは、グループの行に出る
  def test_row_group_keeps_issues_assigned_to_the_group
    with_settings issue_group_assignment: '1' do
      create_board
      group = selection_group
      Issue.where(project_id: [1, 3]).update_all(assigned_to_id: 2)
      Issue.where(id: 1).update_all(assigned_to_id: group.id)
      PersonalKanbanController.stubs(:issue_limit).returns(1)

      show(row_group: group.id.to_s, closed_range: 'all')

      assert_select '.personal-kanban-over-limit', 0
      assert_equal [group.id.to_s], row_ids
      assert_equal [1], card_ids
    end
  end

  # 行のグループ・終了済みの範囲（既定のボード設定の範囲）・本体のフィルターは AND
  def test_row_group_closed_range_and_query_filter_are_combined
    group = selection_group # dlopper（3）
    Issue.where(project_id: [1, 3]).update_all(assigned_to_id: 2)
    Issue.where(id: [1, 2, 11, 12]).update_all(assigned_to_id: 3)
    tracker_id = Issue.find(1).tracker_id

    show_closed_on_wednesday(row_group: group.id.to_s, set_filter: 1, f: %w[status_id tracker_id],
                             op: { 'status_id' => '*', 'tracker_id' => '=' }, v: { 'tracker_id' => [tracker_id.to_s] })

    # 12 は範囲より前に終了。ほかはトラッカーで絞る
    expected = [1, 2, 11].select { |id| Issue.find(id).tracker_id == tracker_id }
    assert_includes expected, 11
    assert_equal expected, card_ids.sort
  end

  # 上限までに選ぶチケットは、行のグループで絞った中から、クエリの並び順で選ぶ（ID を先に取っても同じ順）
  def test_row_group_picks_issues_in_query_sort_order_within_limit
    create_board
    group = selection_group
    Issue.where(project_id: [1, 3]).update_all(assigned_to_id: 2)
    members = [1, 2, 3, 5, 7]
    Issue.where(id: members).update_all(assigned_to_id: 3)
    PersonalKanbanController.stubs(:issue_limit).returns(2)

    show(row_group: group.id.to_s, closed_range: 'all', sort: 'subject:desc,id')

    expected = Issue.where(id: members).order(subject: :desc, id: :asc).limit(2).pluck(:id)
    assert_select '.personal-kanban-over-limit'
    assert_equal expected.sort, card_ids.sort
  end

  # プロジェクトのメンバーでない人（公開プロジェクトの「非メンバー」のロール）が見ても、カスタムフィールドの行で絞れる
  def test_non_member_can_filter_custom_field_rows_by_row_group
    Role.non_member.add_permission!(:view_personal_kanban)
    create_board
    group = selection_group # dlopper（3）
    field = IssueCustomField.create!(name: 'Reviewer', field_format: 'user', multiple: true, is_for_all: true,
                                     trackers: Tracker.all, visible: true)
    { 1 => '3', 3 => '2' }.each do |issue_id, value|
      CustomValue.create!(customized: Issue.find(issue_id), custom_field: field, value: value)
    end
    @request.session[:user_id] = 7 # どのプロジェクトのメンバーでもない
    assert_not User.find(7).member_of?(@project)

    show(row_field: "cf_#{field.id}", row_group: group.id.to_s, closed_range: 'all')

    assert_select "select#row_field option[value='cf_#{field.id}'][selected]"
    assert_equal ['3'], row_ids
    assert_equal [1], card_ids
  end

  # --- 完了したチケットを完了の枠へまとめて移す（設計メモ 4.25） ---

  # 本体の右上のリンク（a.icon）と同じ形。6.x は SVG のアイコン、5.1 は CSS のアイコン（icon-move）。
  # 件数はリンクに出さず、確認の文言に出す。0 件のときは hidden で隠し、ドラッグで増えたら JS が出す。
  def test_collect_closed_link_tells_script_url_lane_and_messages
    Role.find(1).add_permission!(:manage_own_personal_kanban)
    Issue.find(1).update_columns(assigned_to_id: 2)
    create_board

    show

    assert_select '.contextual a.icon.icon-move.personal-kanban-collect-closed[href="#"][hidden]' do |links|
      link = links.first
      assert_equal '/projects/ecookbook/personal_kanban/collect_closed', link['data-url']
      assert_equal 'done', link['data-closed-lane-key']
      assert_equal ::I18n.t(:label_personal_kanban_collect_closed), link.text.strip
      assert_nil link['data-label']
      # %{count} は JS が件数に置き換える
      assert_equal ::I18n.t(:text_personal_kanban_collect_closed_confirmation, lane: '枠done', count: 5),
                   link['data-confirm-message'].sub(/%\{\w+\}/, '5')
      assert_equal ::I18n.t(:error_personal_kanban_invalid_collect_closed), link['data-error-message']
      if Redmine::VERSION::MAJOR >= 6
        assert_select 'svg use[href$=?]', '#icon--move', 1
      else
        assert_select 'svg', 0
      end
    end
    assert_select 'button.personal-kanban-collect-closed', 0
  end

  # 並べ替えられる行の、完了の枠の外にある終了済みのカードがあれば出す。完了の枠と、動かせない行のカードは数えない。
  def test_collect_closed_link_is_shown_with_closed_cards_outside_closed_lane_in_movable_rows
    Role.find(1).add_permission!(:manage_own_personal_kanban)
    Issue.where(id: [1, 8, 11, 12]).update_all(assigned_to_id: 2)
    Issue.where(id: [8, 11, 12]).update_all(closed_on: Time.current)
    board = create_board
    place(board, 2, 8, 'wip', 1)
    place(board, 2, 11, 'next', 1)
    place(board, 2, 12, 'done', 1)

    show(closed_range: 'all')

    assert_select 'a.personal-kanban-collect-closed:not([hidden])',
                  text: ::I18n.t(:label_personal_kanban_collect_closed)
  end

  def test_collect_closed_link_is_hidden_when_closed_cards_are_only_in_closed_lane
    Role.find(1).add_permission!(:manage_own_personal_kanban)
    Issue.where(id: [1, 12]).update_all(assigned_to_id: 2)
    Issue.where(id: 12).update_all(closed_on: Time.current)
    board = create_board
    place(board, 2, 12, 'done', 1)

    show(closed_range: 'all')

    assert_select 'a.personal-kanban-collect-closed[hidden]', 1
  end

  def test_collect_closed_link_is_absent_without_movable_row
    Issue.find(1).update_columns(assigned_to_id: 2)
    create_board

    show

    assert_select '.personal-kanban-collect-closed', 0
  end

  def test_collect_closed_link_is_absent_without_closed_lane
    Role.find(1).add_permission!(:manage_own_personal_kanban)
    Issue.find(1).update_columns(assigned_to_id: 2)
    create_board(closed_lane_key: '')

    show

    assert_select '.personal-kanban-collect-closed', 0
  end

  def test_collect_closed_link_is_absent_without_board
    Role.find(1).add_permission!(:manage_own_personal_kanban)

    show

    assert_select '.personal-kanban-collect-closed', 0
  end
end
