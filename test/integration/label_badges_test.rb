# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# ボード以外の画面に出すラベルの札（設計メモ 4.36）。
class LabelBadgesTest < Redmine::IntegrationTest
  fixtures :projects, :users, :email_addresses, :user_preferences, :roles, :members, :member_roles, :groups_users,
           :trackers, :projects_trackers, :enabled_modules, :issue_statuses, :issue_categories, :enumerations,
           :issues, :issue_relations, :versions, :workflows, :journals, :journal_details, :queries, :time_entries,
           :custom_fields, :custom_fields_projects, :custom_fields_trackers, :custom_values, :watchers

  BADGE = '.personal-kanban-label'

  def setup
    @field = label_field('分類', %w[急ぎ 調査 顧客])
    @urgent, @research, @customer = @field.enumerations.to_a
    configure(@field, colors: { @urgent.id.to_s => '#c02020' })
    attach(1, @field, @customer.id, @urgent.id)
    log_user('jsmith', 'jsmith')
  end

  def teardown
    Setting.clear_cache
  end

  def label_field(name, values, **attrs)
    field = IssueCustomField.create!({ name: name, field_format: 'enumeration', multiple: true, is_for_all: true,
                                       trackers: Tracker.all }.merge(attrs))
    values.each_with_index { |value, index| field.enumerations.create!(name: value, position: index + 1) }
    field.reload
  end

  def configure(*fields, colors: {})
    Setting.plugin_redmine_personal_kanban = { 'label_field_ids' => fields.map { |field| field.id.to_s },
                                               'label_colors' => colors }
  end

  # 本体の検証を通さず、付いている値の行だけを作る（空の値・消えた値の行も作るため）
  def attach(issue_id, field, *values)
    values.each do |value|
      CustomValue.new(customized_type: 'Issue', customized_id: issue_id, custom_field: field, value: value.to_s)
                 .save!(validate: false)
    end
  end

  def column
    "cf_#{@field.id}"
  end

  def open_list(path = '/issues', **params)
    get path, params: { set_filter: 1, c: ['subject', column], sort: 'id' }.merge(params)
    assert_response :success
  end

  def cell(issue_id)
    "tr#issue-#{issue_id} td.#{column}"
  end

  def badge_names(scope)
    css_select("#{scope} #{BADGE}").map(&:text)
  end

  # 並びはカードと同じく値の並び順（付けた順ではない）。色を決めていない値は灰
  def test_list_shows_badges
    open_list

    assert_equal %w[急ぎ 顧客], badge_names(cell(1))
    assert_select "#{cell(1)} #{BADGE}[title=?][style=?]", '急ぎ', 'background-color: #c02020; color: #fff'
    assert_select "#{cell(1)} #{BADGE}[title=?][style=?]", '顧客', 'background-color: #e0e0e0; color: #000'
    assert_equal '急ぎ 顧客', css_select(cell(1)).text.strip
    assert_equal '', css_select(cell(2)).text.strip
  end

  def test_issue_page_shows_badges
    get '/issues/1'

    assert_response :success
    assert_equal %w[急ぎ 顧客], badge_names("div.attributes .#{column}.attribute .value")
  end

  def label_buttons
    css_select('.personal-kanban-label-edit button.personal-kanban-label-button')
  end

  def menu_states
    css_select('.personal-kanban-label-edit template .personal-kanban-label-item').to_h do |item|
      [item.at_css('.personal-kanban-label-name').text, item['aria-checked']]
    end
  end

  # 札の横のボタンと、ラベルだけのメニュー。JS が出すまで、ボタンは隠しておく。モジュールの有無は見ない
  def test_issue_page_has_label_button
    Project.find(1).disable_module!(:personal_kanban)
    get '/issues/1'

    title = ::I18n.t(:label_personal_kanban_edit_labels, field: '分類', locale: :en)
    assert_select "div.attributes .#{column} .value .personal-kanban-label-edit[data-issue-id='1']", 1 do
      assert_select 'button[type=button][hidden][title=?][aria-label=?]', title, title, 1
      assert_select 'template > .personal-kanban-label-menu[data-field-id=?][data-issue-ids=?][data-url=?]',
                    @field.id.to_s, '[1]', '/personal_kanban/labels'
      assert_select 'template a.personal-kanban-label-apply', 1
    end
    assert_equal({ '急ぎ' => 'true', '調査' => 'false', '顧客' => 'true' }, menu_states)
  end

  # 最初のラベルを付けられるよう、札がなくても出す。本体が空なら出さない、幅いっぱいのフィールドでも同じ
  def test_label_button_without_badges
    get '/issues/2'
    assert_equal 1, label_buttons.size
    assert_empty badge_names("div.#{column}.attribute")

    @field.update!(full_width_layout: '1')
    get '/issues/2'
    assert_equal 1, label_buttons.size
  end

  def test_label_button_for_each_label_field
    other = label_field('部署', %w[営業])
    text = label_field('ほか', %w[A])
    configure(@field, other)

    get '/issues/1'

    assert_equal [@field, other].map { |field| field.id.to_s }.sort,
                 css_select('template .personal-kanban-label-menu').map { |menu| menu['data-field-id'] }.sort
    assert_select ".cf_#{text.id} button", 0
  end

  # 変えられなければ、札だけを出す
  def test_no_label_button_without_edit_permission
    Role.find(1).remove_permission!(:edit_issues, :edit_own_issues)
    get '/issues/1'
    assert_empty label_buttons
    assert_equal %w[急ぎ 顧客], badge_names("div.#{column}.attribute")

    Role.find(1).add_permission!(:edit_issues)
    WorkflowPermission.create!(role_id: 1, tracker_id: 1, old_status_id: 1, field_name: @field.id.to_s,
                               rule: 'readonly')
    get '/issues/1'
    assert_empty label_buttons
  end

  def test_no_label_button_in_closed_project
    Project.find(1).close
    get '/issues/1'

    assert_response :success
    assert_empty label_buttons
    assert_equal %w[急ぎ 顧客], badge_names("div.#{column}.attribute")
  end

  def test_no_label_button_in_lists
    open_list

    assert_empty label_buttons
  end

  def test_full_width_field_shows_badges
    @field.update!(full_width_layout: '1')
    get '/issues/1'
    assert_equal %w[急ぎ 顧客], badge_names("div.#{column}.attribute")

    open_list
    assert_equal %w[急ぎ 顧客], badge_names('tr td.block_column')
  end

  def test_my_page_block_shows_badges
    user = User.find(2)
    Issue.find(1).update_columns(assigned_to_id: user.id)
    user.pref.my_page_layout = { 'top' => ['issuesassignedtome'] }
    user.pref.update_block_settings('issuesassignedtome', columns: ['subject', column])
    user.pref.save!

    get '/my/page'

    assert_response :success
    assert_equal %w[急ぎ 顧客], badge_names(cell(1))
  end

  # 6.x だけ、子チケットと関連するチケットの表の列を選べる
  def test_related_issue_tables_show_badges
    skip '5.1 は列を選べない' unless Setting.respond_to?(:related_issues_default_columns)

    Issue.find(1).update_columns(root_id: 2, parent_id: 2, lft: 2, rgt: 3)
    Issue.find(2).update_columns(root_id: 2, lft: 1, rgt: 4)
    IssueRelation.delete_all
    IssueRelation.create!(issue_from_id: 2, issue_to_id: 3, relation_type: 'relates')
    attach(3, @field, @research.id)

    with_settings related_issues_default_columns: ['status', column] do
      get '/issues/2'
    end

    assert_response :success
    assert_equal %w[急ぎ 顧客], badge_names('#issue_tree')
    assert_equal %w[調査], badge_names('#relations')
  end

  # ラベルは全体設定なので、プロジェクトのモジュールの有無で変えない
  def test_badges_do_not_depend_on_module
    [1, 3].each { |id| Project.find(id).disable_module!(:personal_kanban) }
    attach(5, @field, @research.id) # プロジェクト 3

    open_list

    assert_equal %w[急ぎ 顧客], badge_names(cell(1))
    assert_equal %w[調査], badge_names(cell(5))
  end

  def test_other_fields_and_unselected_label_fields_stay_text
    other = label_field('部署', %w[営業 開発])
    attach(1, other, *other.enumerations.map(&:id))
    open_list(c: ['subject', "cf_#{other.id}"])
    assert_select BADGE, 0
    assert_select "tr#issue-1 td.cf_#{other.id}", text: '営業, 開発'

    configure
    open_list
    assert_select BADGE, 0
    assert_select cell(1), text: '急ぎ, 顧客'
    assert_select 'link[href*=personal_kanban_labels]', 0
    get '/issues/1'
    assert_select BADGE, 0
  end

  def test_field_not_visible_to_user_is_not_shown
    @field.update!(visible: false, role_ids: [3]) # jsmith のロールではない

    open_list
    assert_select BADGE, 0
    get '/issues/1'
    assert_select BADGE, 0
    assert_select ".#{column}", 0
  end

  # 全部外したフィールドに残る空の値と、消えた値の ID は出さない
  def test_blank_and_deleted_values_are_skipped
    attach(2, @field, '')
    CustomFieldEnumeration.where(id: @urgent.id).delete_all

    open_list

    assert_equal %w[顧客], badge_names(cell(1))
    assert_equal '', css_select(cell(2)).text.strip
  end

  def test_value_names_are_escaped
    @urgent.update!(name: '<b>"x"</b>')

    open_list
    assert_equal ['<b>"x"</b>', '顧客'], badge_names(cell(1))
    get '/issues/1'
    assert_equal ['<b>"x"</b>', '顧客'], badge_names("div.#{column}.attribute")
    assert_equal 'true', menu_states['<b>"x"</b>']

    @field.update!(url_pattern: 'https://example.com/%value%')
    open_list
    assert_equal ['<b>"x"</b>', '顧客'], badge_names(cell(1))
    assert_select "#{cell(1)} #{BADGE} b", 0
  end

  # 値にリンクの URL を設定したフィールドでは、リンクを札の中に残す
  def test_link_of_value_is_kept_in_badge
    @field.update!(url_pattern: 'https://example.com/%value%?issue=%id%')

    open_list
    assert_select "#{cell(1)} #{BADGE} a", 2
    assert_select "#{cell(1)} #{BADGE} a[href^='https://example.com/'][href$='?issue=1']", text: '急ぎ'
    get '/issues/1'
    assert_select "div.#{column}.attribute #{BADGE} a[href$='?issue=1']", text: '顧客'
  end

  def test_stylesheet_is_loaded_when_label_field_is_selected
    Project.find(1).enable_module!(:personal_kanban)
    Role.find(1).add_permission!(:view_personal_kanban)

    ['/issues', '/issues/1', '/projects/ecookbook/personal_kanban'].each do |path|
      get path
      assert_response :success
      assert_select 'head link[rel=stylesheet][href*=personal_kanban_labels]', 1, path
    end
  end

  # 6.x ではファイル名の後にハッシュ、5.1 では URL にプラグイン名も入る
  def script_names
    scripts = css_select('head script[src*=personal_kanban]')
    scripts.map { |script| File.basename(script['src'])[/\Apersonal_kanban[a-z_]*/] }
  end

  # 一覧の付け外しの JS は、本体のメニューが出るほかのプラグインの画面でも要るので、画面を限らない。
  # ボードは自分の JS だけを、1 回ずつ読み込む
  def test_label_menu_scripts
    scripts = %w[personal_kanban_labels personal_kanban_label_menu personal_kanban_list_labels]
    ['/issues', '/issues/1'].each do |path|
      get path
      assert_equal scripts, script_names, path
    end

    Project.find(1).enable_module!(:personal_kanban)
    Role.find(1).add_permission!(:view_personal_kanban)
    get '/projects/ecookbook/personal_kanban'
    assert_equal script_names.uniq, script_names
    assert_includes script_names, 'personal_kanban_label_menu'
    assert_not_includes script_names, 'personal_kanban_list_labels'

    configure
    get '/issues'
    assert_empty script_names
  end

  # 画面の表と属性欄のほかは、文字のまま
  def test_csv_history_mail_and_pdf_stay_text
    open_list('/issues.csv', encoding: 'UTF-8')
    assert_includes response.body, '"急ぎ, 顧客"'
    assert_not_includes response.body, 'personal-kanban-label'

    put '/issues/1', params: { issue: { custom_field_values: { @field.id.to_s => [@research.id.to_s] } } }
    follow_redirect!
    assert_select '#history', text: /調査/
    assert_select "#history #{BADGE}", 0
    mail = Mailer.issue_edit(User.find(2), Journal.last)
    html = mail.html_part.body.decoded.force_encoding('UTF-8')
    assert_includes html, '調査'
    assert_not_includes html, 'personal-kanban-label'

    get '/issues/1.pdf'
    assert_response :success
    assert_equal 'application/pdf', response.media_type
  end

  # ガントは行の高さが決まっているので、文字のまま
  def test_gantt_columns_stay_text
    Issue.find(1).update_columns(start_date: User.current.today, due_date: User.current.today + 3)

    open_list('/projects/ecookbook/issues/gantt', draw_selected_columns: 1)

    assert_select ".gantt_#{column}"
    assert_match(/急ぎ, 顧客/, css_select(".gantt_#{column}").text)
    assert_select BADGE, 0
  end

  # 作業時間の一覧の「チケットのカスタムフィールド」の列は対象外
  def test_time_entry_list_stays_text
    TimeEntry.find(1).update_columns(issue_id: 1)

    get '/time_entries', params: { set_filter: 1, c: ["issue.#{column}"] }

    assert_response :success
    assert_select 'table.time-entries td', text: '急ぎ, 顧客'
    assert_select BADGE, 0
  end

  # 設定と値の名前はまとめて読む。札が増えてもクエリは増えない
  def test_queries_do_not_grow_with_badges
    open_list # 初回だけの読み込みを済ませる
    few = count_queries { open_list }
    Issue.where.not(id: 1).limit(8).each { |issue| attach(issue.id, @field, @urgent.id, @research.id) }

    many = count_queries { open_list }

    assert_operator css_select(BADGE).size, :>, 10
    assert_equal few, many
  end

  def count_queries(&block)
    count = 0
    callback = ->(*, payload) { count += 1 unless payload[:name] == 'SCHEMA' || payload[:cached] }
    ActiveSupport::Notifications.subscribed(callback, 'sql.active_record', &block)
    count
  end
end
