# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# カードのラベルの付け外しの API（設計メモ 4.34）。
class PersonalKanbanLabelsControllerTest < Redmine::ControllerTest
  tests PersonalKanbanLabelsController

  fixtures :projects, :users, :email_addresses, :user_preferences, :roles, :members, :member_roles, :groups_users,
           :enabled_modules, :trackers, :projects_trackers, :issue_statuses, :issue_categories,
           :enumerations, :issues, :journals, :journal_details, :versions, :workflows, :watchers,
           :custom_fields, :custom_fields_projects, :custom_fields_trackers, :custom_values

  def setup
    @project = Project.find(1) # ecookbook > subproject1(3)
    @project.enable_module!(:personal_kanban)
    @role = Role.find(1)
    @role.add_permission!(:view_personal_kanban)
    @request.session[:user_id] = 2 # jsmith: project 1 の Manager
    @board = PersonalKanbanBoard.create!(
      project: @project, columns_count: 2,
      lanes: %w[next wip done back].map { |key| { 'key' => key, 'name' => "枠#{key}" } },
      default_lane_key: 'next', closed_lane_key: 'done', week_start: 1
    )
    @field = label_field('分類', %w[急ぎ 調査 顧客])
    @urgent, @research, @customer = @field.enumerations.to_a
    configure(@field)
    ActionMailer::Base.deliveries.clear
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

  def configure(*fields, **others)
    Setting.plugin_redmine_personal_kanban =
      { 'label_field_ids' => fields.map { |field| field.id.to_s }, 'label_colors' => {} }.merge(others)
  end

  # 検証を通さず、値の行だけを作る
  def attach(issue_id, *values, field: @field)
    values.each do |value|
      CustomValue.new(customized_type: 'Issue', customized_id: issue_id, custom_field: field, value: value.id.to_s)
                 .save!(validate: false)
    end
  end

  def label_names(issue_id, field: @field)
    ids = CustomValue.where(customized_type: 'Issue', customized_id: issue_id, custom_field_id: field.id).pluck(:value)
    field.enumerations.select { |value| ids.include?(value.id.to_s) }.map(&:name)
  end

  def change(project: @project, **body)
    @request.content_type = 'application/json'
    @request.accept = 'application/json'
    patch :update, params: { project_id: project.identifier },
                   body: { field_id: @field.id, add_value_ids: [], remove_value_ids: [],
                           row_field: 'assigned_to' }.merge(body).to_json
  end

  def json
    JSON.parse(response.body)
  end

  def card(issue_id)
    json['cards'].find { |card| card['id'] == issue_id }
  end

  # チケットも履歴も変わらないこと
  def assert_untouched(*issue_ids)
    snapshot = lambda do
      [Issue.where(id: issue_ids).order(:id).map(&:attributes), Journal.where(journalized_id: issue_ids).count,
       CustomValue.where(customized_id: issue_ids).order(:id).map(&:attributes)]
    end
    before = snapshot.call
    yield
    assert_equal before, snapshot.call
  end

  def assert_rejected(**body)
    assert_untouched(1, 2, 3) { change(issue_ids: [1], add_value_ids: [@urgent.id], **body) }
    assert_response 422
    assert_equal [::I18n.t(:error_personal_kanban_invalid_labels)], json['errors']
  end

  # --- 付け外し ---

  def test_adds_and_removes_labels_keeping_others
    attach(1, @urgent, @research)
    attach(3, @customer)

    change(issue_ids: [1, 3], add_value_ids: [@customer.id], remove_value_ids: [@urgent.id])

    assert_response :success
    assert_nil json['error']
    assert_equal %w[調査 顧客], label_names(1)
    assert_equal %w[顧客], label_names(3)
  end

  def test_other_custom_fields_are_kept
    others = CustomValue.where(customized_type: 'Issue', customized_id: 3).where.not(custom_field_id: @field.id)
    before = others.pluck(:custom_field_id, :value)
    assert before.any?

    change(issue_ids: [3], add_value_ids: [@urgent.id])

    assert_equal before.to_set, (others.reload.pluck(:custom_field_id, :value) & before).to_set
    assert_equal %w[急ぎ], label_names(3)
  end

  # 画面を開いた後にほかの人が付けたラベルと、ほかの項目の変更は残る
  def test_changes_by_others_after_the_menu_was_opened_are_kept
    attach(1, @urgent)
    other = Issue.find(1)
    other.init_journal(User.find(3))
    other.subject = 'ほかの人が変えた件名'
    other.custom_field_values = { @field.id.to_s => [@urgent.id.to_s, @research.id.to_s] }
    other.save!

    change(issue_ids: [1], add_value_ids: [@customer.id])

    assert_equal %w[急ぎ 調査 顧客], label_names(1)
    assert_equal 'ほかの人が変えた件名', Issue.find(1).subject
  end

  # 子を保存すると、本体が親の優先度や日付を計算し直して親も保存することがある。その親も同じ要求で変えられる
  def test_parent_and_child_in_one_request
    child = Issue.generate!(project_id: 1, parent_issue_id: 1, author_id: 2)
    grandchild = Issue.generate!(project_id: 1, parent_issue_id: child.id, author_id: 2)
    attach(1, @research)

    [[grandchild.id, 1, child.id], [1, child.id, grandchild.id]].each_with_index do |ids, index|
      value = [@urgent, @customer][index]
      change(issue_ids: ids, add_value_ids: [value.id])
      assert_nil json['error']
    end

    assert_equal %w[急ぎ 調査 顧客], label_names(1)
    assert_equal %w[急ぎ 顧客], label_names(child.id)
    assert_equal %w[急ぎ 顧客], label_names(grandchild.id)
  end

  def test_removes_the_last_label
    attach(1, @urgent)

    change(issue_ids: [1], remove_value_ids: [@urgent.id])

    assert_empty label_names(1)
    assert_nil json['error']
    assert_no_match(/personal-kanban-labels/, card(1)['html'])
  end

  # 変わらないカードは、保存しないが、画面が古いかもしれないので今の表示を返す
  def test_unchanged_issue_is_not_saved
    attach(1, @urgent)

    assert_untouched(1) { change(issue_ids: [1], add_value_ids: [@urgent.id], remove_value_ids: [@research.id]) }

    assert_response :success
    assert_nil json['error']
    assert_match '急ぎ', card(1)['html']
    assert_empty ActionMailer::Base.deliveries
  end

  def test_same_request_twice_changes_once
    change(issue_ids: [1], add_value_ids: [@urgent.id])

    assert_untouched(1) { change(issue_ids: [1], add_value_ids: [@urgent.id]) }
  end

  def test_inactive_value_can_be_removed
    attach(1, @urgent, @research)
    @urgent.update!(active: false)

    change(issue_ids: [1], remove_value_ids: [@urgent.id])

    assert_equal %w[調査], label_names(1)
  end

  # 付いている無効の値は、ほかのラベルを足しても残る
  def test_inactive_value_is_kept_when_other_label_is_added
    attach(1, @urgent)
    @urgent.update!(active: false)

    change(issue_ids: [1], add_value_ids: [@research.id])

    assert_equal %w[急ぎ 調査], label_names(1)
  end

  def test_inactive_value_cannot_be_added
    @urgent.update!(active: false)

    assert_untouched(1) { change(issue_ids: [1], add_value_ids: [@urgent.id]) }

    assert_match(/#1: .*分類/, json['error'])
    assert_empty json['cards']
  end

  # --- 履歴と通知 ---

  def test_one_journal_with_one_detail_per_value
    attach(1, @urgent)

    assert_difference -> { Journal.where(journalized_id: 1).count }, 1 do
      change(issue_ids: [1], add_value_ids: [@research.id, @customer.id], remove_value_ids: [@urgent.id])
    end

    journal = Journal.where(journalized_id: 1).order(:id).last
    assert_equal 2, journal.user_id
    details = journal.details.map { |detail| [detail.property, detail.prop_key, detail.old_value, detail.value] }
    key = @field.id.to_s
    assert_equal [['cf', key, @urgent.id.to_s, nil], ['cf', key, nil, @research.id.to_s],
                  ['cf', key, nil, @customer.id.to_s]].to_set, details.to_set
  end

  # 通知は本体の編集と同じ。変えたカード 1 枚につき、宛先の 1 人あたり 1 通。変わらないカードは送らない
  def test_one_mail_per_changed_issue_and_recipient
    attach(3, @urgent)
    with_settings notified_events: %w[issue_updated] do
      change(issue_ids: [1, 2, 3], add_value_ids: [@urgent.id])
    end

    journals = Journal.where(journalized_id: [1, 2]).order(:id).last(2)
    assert_equal [1, 2], journals.map(&:journalized_id).sort
    recipients = journals.sum { |journal| (journal.notified_users | journal.notified_watchers).size }
    assert recipients.positive?
    assert_equal recipients, ActionMailer::Base.deliveries.size
  end

  # --- 一部だけ保存できない ---

  def test_saves_the_rest_when_some_issues_fail
    IssueCustomField.create!(name: '必須', field_format: 'string', is_for_all: true, is_required: true,
                             trackers: [Tracker.find(3)])
    Issue.where(id: 2).update_all(tracker_id: 3)

    change(issue_ids: [1, 2, 3], add_value_ids: [@urgent.id])

    assert_response :success
    assert_equal %w[急ぎ], label_names(1)
    assert_empty label_names(2)
    assert_equal %w[急ぎ], label_names(3)
    assert_equal([1, 3], json['cards'].map { |card| card['id'] }.sort)
    summary, reason = json['error'].split("\n")
    assert_equal ::I18n.t(:error_personal_kanban_labels_partly_saved, total: 3, changed: 2), summary
    assert_match(/\A#2: .*必須/, reason)
  end

  def test_required_label_field_cannot_be_emptied
    @field.update!(is_required: true)
    attach(1, @urgent)

    assert_untouched(1) { change(issue_ids: [1], remove_value_ids: [@urgent.id]) }

    assert_match(/#1: 分類/, json['error'])
  end

  # 変える必要のなかったカードがあれば、その枚数も書く（合わない数に見えるため）
  def test_error_counts_unchanged_issues
    attach(1, @urgent)
    Issue.where(id: 2).update_all(project_id: 2)

    change(issue_ids: [1, 2, 3], add_value_ids: [@urgent.id])

    expected = ::I18n.t(:error_personal_kanban_labels_partly_saved_with_unchanged, total: 3, changed: 1, unchanged: 1)
    assert_equal expected, json['error'].lines.first.chomp
  end

  # 同じ理由のカードは 1 行にまとめる
  def test_same_reasons_are_grouped
    @role.remove_permission!(:edit_issues, :edit_own_issues)

    assert_untouched(1, 2) { change(issue_ids: [1, 2], add_value_ids: [@urgent.id]) }

    assert_equal ["#1, #2: #{::I18n.t(:error_personal_kanban_labels_not_editable)}"], json['error'].lines[1..]
  end

  # 保存の間にほかの人の変更とぶつかったカードは、理由を出して、残りを保存する
  def test_conflict_is_reported
    Issue.any_instance.stubs(:save).raises(ActiveRecord::StaleObjectError)

    change(issue_ids: [1], add_value_ids: [@urgent.id])

    assert_response :success
    assert_match "#1: #{::I18n.t(:error_personal_kanban_labels_conflict)}", json['error']
  end

  # --- 権限と使えないフィールド ---

  def test_without_edit_permission
    @role.remove_permission!(:edit_issues, :edit_own_issues)

    assert_untouched(1) { change(issue_ids: [1], add_value_ids: [@urgent.id]) }

    assert_match "#1: #{::I18n.t(:error_personal_kanban_labels_not_editable)}", json['error']
  end

  def test_own_issue_with_edit_own_issues
    @role.remove_permission!(:edit_issues)
    @role.add_permission!(:edit_own_issues)
    Issue.where(id: 1).update_all(author_id: 2)
    Issue.where(id: 3).update_all(author_id: 3)

    change(issue_ids: [1, 3], add_value_ids: [@urgent.id])

    assert_equal %w[急ぎ], label_names(1)
    assert_empty label_names(3)
  end

  def test_read_only_field
    WorkflowPermission.create!(role_id: 1, tracker_id: 1, old_status_id: 1, field_name: @field.id.to_s,
                               rule: 'readonly')

    assert_untouched(1) { change(issue_ids: [1], add_value_ids: [@urgent.id]) }

    assert_match "#1: #{::I18n.t(:error_personal_kanban_labels_read_only)}", json['error']
  end

  def test_field_not_used_by_tracker
    @field.update!(tracker_ids: [2])

    assert_untouched(1) { change(issue_ids: [1], add_value_ids: [@urgent.id]) }

    assert_match "#1: #{::I18n.t(:error_personal_kanban_labels_unusable)}", json['error']
  end

  def test_field_not_used_by_project
    @field.update!(is_for_all: false, project_ids: [2])

    assert_untouched(1) { change(issue_ids: [1], add_value_ids: [@urgent.id]) }

    assert_match "#1: #{::I18n.t(:error_personal_kanban_labels_unusable)}", json['error']
  end

  def test_closed_project
    @project.close

    assert_untouched(1) { change(issue_ids: [1], add_value_ids: [@urgent.id]) }

    assert_response :success
    assert_match "#1: #{::I18n.t(:error_personal_kanban_labels_project_closed)}", json['error']
  end

  # 見えないフィールドは、ラベルでないフィールドや、ないフィールドと同じ応答
  def test_invisible_field_is_indistinguishable_from_unknown_field
    @field.update!(visible: false, role_ids: [3])

    assert_rejected
  end

  # 一部のプロジェクトでだけ見えるフィールドは、使えないときと同じ理由
  def test_field_invisible_in_one_project_looks_unusable
    @field.update!(visible: false, role_ids: [1])
    Member.create!(principal: User.find(2), project: Project.find(3), role_ids: [2])
    Role.find(2).add_permission!(:edit_issues)

    assert_untouched(5) { change(issue_ids: [1, 5], add_value_ids: [@urgent.id]) }

    assert_equal %w[急ぎ], label_names(1)
    assert_match "#5: #{::I18n.t(:error_personal_kanban_labels_unusable)}", json['error']
  end

  # ないチケット、見えないチケット、表示中のプロジェクトの外のチケットは、同じ理由
  def test_missing_invisible_and_outside_issues_look_the_same
    Issue.where(id: 3).update_all(is_private: true, author_id: 1, assigned_to_id: 1)
    @role.update!(issues_visibility: 'default')
    outside = 4 # onlinestore（jsmith はメンバー）
    assert Issue.find(outside).visible?(User.find(2))
    assert_not Issue.find(3).visible?(User.find(2))

    assert_untouched(3, outside) { change(issue_ids: [1, 3, outside, 99_999], add_value_ids: [@urgent.id]) }

    assert_equal %w[急ぎ], label_names(1)
    reason = ::I18n.t(:error_personal_kanban_labels_issue_not_found)
    assert_equal ["#3, #4, #99999: #{reason}"], json['error'].lines[1..]
    assert_equal([1], json['cards'].map { |card| card['id'] })
  end

  # 編集の権限は、表示中のプロジェクトではなく、チケットのプロジェクトで決まる
  def test_issue_of_child_project
    Role.non_member.remove_permission!(:edit_issues, :edit_own_issues)
    change(issue_ids: [5], add_value_ids: [@urgent.id])

    assert_response :success
    assert_match "#5: #{::I18n.t(:error_personal_kanban_labels_not_editable)}", json['error']

    Member.create!(principal: User.find(2), project: Project.find(3), role_ids: [1])
    change(issue_ids: [5], add_value_ids: [@urgent.id])

    assert_equal %w[急ぎ], label_names(5)
  end

  def test_without_view_permission
    @role.remove_permission!(:view_personal_kanban)

    assert_untouched(1) { change(issue_ids: [1], add_value_ids: [@urgent.id]) }

    assert_response 403
  end

  # 並べ替えの権限は見ない（順番ではなくチケットの変更なので）
  def test_manage_permission_is_not_needed
    assert_not User.find(2).allowed_to?(:manage_own_personal_kanban, @project)

    change(issue_ids: [1], add_value_ids: [@urgent.id])

    assert_equal %w[急ぎ], label_names(1)
  end

  def test_without_module
    @project.disable_module!(:personal_kanban)

    change(issue_ids: [1], add_value_ids: [@urgent.id])

    assert_response 403
  end

  def test_without_board
    @board.destroy

    assert_untouched(1) { change(issue_ids: [1], add_value_ids: [@urgent.id]) }

    assert_response 404
  end

  def test_requires_csrf_token
    ActionController::Base.allow_forgery_protection = true

    assert_untouched(1) { change(issue_ids: [1], add_value_ids: [@urgent.id]) }

    assert_response 422
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  # --- 入力 ---

  def test_rejects_field_that_is_not_a_label
    other = label_field('ほか', %w[A])

    assert_rejected(field_id: other.id, add_value_ids: [other.enumerations.first.id])
    assert_rejected(field_id: 99_999)
    assert_rejected(field_id: nil)
  end

  def test_rejects_values_of_other_fields
    other = label_field('ほか', %w[A])
    configure(@field, other)

    assert_rejected(add_value_ids: [@urgent.id, other.enumerations.first.id])
    assert_rejected(add_value_ids: [], remove_value_ids: [other.enumerations.first.id])
    assert_rejected(add_value_ids: [99_999])
  end

  def test_rejects_malformed_values
    assert_rejected(add_value_ids: [])
    assert_rejected(add_value_ids: 'x')
    assert_rejected(add_value_ids: ['x'])
    assert_rejected(remove_value_ids: nil)
    assert_rejected(remove_value_ids: [@urgent.id]) # 付けて外す
    assert_rejected(issue_ids: [])
    assert_rejected(issue_ids: '1')
    assert_rejected(issue_ids: [1, 'x'])
    assert_rejected(issue_ids: [{ id: 1 }])
  end

  def test_rejects_too_many_issues
    configure(@field, 'issue_limit' => '100')

    assert_rejected(issue_ids: (1..101).to_a)
    change(issue_ids: (1..100).to_a, add_value_ids: [@urgent.id])
    assert_response :success
  end

  # 同じチケットのカードが複数の行に出ていて、両方を選んだとき
  def test_duplicated_issue_ids_are_saved_once
    assert_difference -> { Journal.where(journalized_id: 1).count }, 1 do
      change(issue_ids: [1, 1], add_value_ids: [@urgent.id])
    end
    assert_nil json['error']
    assert_equal 1, json['cards'].size
  end

  # --- 差し替えるカード ---

  def test_returns_card_content
    with_settings plugin_redmine_personal_kanban: { 'label_field_ids' => [@field.id.to_s],
                                                    'label_colors' => { @urgent.id.to_s => '#c02020' } } do
      change(issue_ids: [1], add_value_ids: [@urgent.id])
    end

    issue = Issue.find(1)
    content = card(1)
    assert_equal ["status-#{issue.status_id}", "priority-#{issue.priority_id}", 'personal-kanban-updated-today'],
                 content['classes']
    assert_match(/--pk-status-color/, content['style'])
    html = Nokogiri::HTML.fragment(content['html'])
    assert_equal ['急ぎ'], html.css('.personal-kanban-label').map(&:text)
    assert_match '#c02020', html.at_css('.personal-kanban-label')['style']
    assert html.at_css('.personal-kanban-updated-badge')
    assert html.at_css('.js-contextmenu')
    assert_equal '1', html.at_css('input[name="ids[]"]')['value']
    assert_nil html.at_css('.personal-kanban-card') # 外側の要素は画面のものを残す
  end

  # カードの項目は、ボード画面と同じ設定で決まり、行にしている項目は出さない
  def test_card_content_uses_card_columns
    user_field = IssueCustomField.create!(name: '確認者', field_format: 'user', is_for_all: true, trackers: Tracker.all)
    CustomValue.new(customized_type: 'Issue', customized_id: 1, custom_field: user_field, value: '2')
               .save!(validate: false)
    configure(@field, 'card_columns_mode' => 'custom', 'card_columns' => ['updated_on', "cf_#{user_field.id}"])

    change(issue_ids: [1], add_value_ids: [@urgent.id])
    assert_match 'updated_on', card(1)['html']
    assert_match "cf_#{user_field.id}", card(1)['html']

    change(issue_ids: [1], add_value_ids: [@research.id], row_field: "cf_#{user_field.id}")
    assert_no_match(/cf_#{user_field.id}/, card(1)['html'])
  end

  # 終了済みのチケットも返す（ボードには終了済みのカードも出る）
  def test_closed_issue
    change(issue_ids: [8], add_value_ids: [@urgent.id])

    assert_equal %w[急ぎ], label_names(8)
    assert_includes card(8)['classes'], 'closed'
  end

  def test_names_are_escaped_in_card_html
    @urgent.update!(name: '<b>急ぎ</b>')

    change(issue_ids: [1], add_value_ids: [@urgent.id])

    assert_match '&lt;b&gt;急ぎ&lt;/b&gt;', card(1)['html']
    assert_no_match(/<b>/, card(1)['html'])
  end
end
