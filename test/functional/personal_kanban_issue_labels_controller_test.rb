# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# ボード以外の画面からのラベルの付け外しの API（設計メモ 4.36）。1 枚ずつの保存の細かい条件は、同じ LabelSaver を使う
# PersonalKanbanLabelsControllerTest で確かめる。
class PersonalKanbanIssueLabelsControllerTest < Redmine::ControllerTest
  tests PersonalKanbanIssueLabelsController

  fixtures :projects, :users, :email_addresses, :user_preferences, :roles, :members, :member_roles, :groups_users,
           :enabled_modules, :trackers, :projects_trackers, :issue_statuses, :issue_categories,
           :enumerations, :issues, :journals, :journal_details, :versions, :workflows, :watchers,
           :custom_fields, :custom_fields_projects, :custom_fields_trackers, :custom_values

  # モジュールもボードもない
  def setup
    @role = Role.find(1)
    @request.session[:user_id] = 2 # jsmith: project 1 の Manager、project 2 の Developer
    @field = label_field('分類', %w[急ぎ 調査 顧客])
    @urgent, @research, @customer = @field.enumerations.to_a
    configure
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
    fields = [@field] if fields.empty?
    Setting.plugin_redmine_personal_kanban =
      { 'label_field_ids' => fields.map { |field| field.id.to_s }, 'label_colors' => {} }.merge(others)
  end

  def attach(issue_id, *values)
    values.each do |value|
      CustomValue.new(customized_type: 'Issue', customized_id: issue_id, custom_field: @field, value: value.id.to_s)
                 .save!(validate: false)
    end
  end

  def label_names(issue_id)
    ids = CustomValue.where(customized_type: 'Issue', customized_id: issue_id, custom_field_id: @field.id).pluck(:value)
    @field.enumerations.select { |value| ids.include?(value.id.to_s) }.map(&:name)
  end

  def change(**body)
    @request.content_type = 'application/json'
    @request.accept = 'application/json'
    patch :update, body: { field_id: @field.id, add_value_ids: [], remove_value_ids: [] }.merge(body).to_json
  end

  def json
    JSON.parse(response.body)
  end

  def assert_nothing_saved(&block)
    assert_no_difference(['Journal.count', 'CustomValue.count'], &block)
  end

  # プロジェクトをまたいで選んだチケットを変える。ほかのラベルは残る
  def test_changes_issues_of_several_projects
    assert_not Project.find(1).module_enabled?(:personal_kanban)
    attach(1, @urgent, @research)
    attach(4, @customer) # プロジェクト 2

    change(issue_ids: [1, 4], add_value_ids: [@customer.id], remove_value_ids: [@urgent.id])

    assert_response :success
    assert_equal({ 'error' => nil }, json)
    assert_equal %w[調査 顧客], label_names(1)
    assert_equal %w[顧客], label_names(4)
    assert_equal ::I18n.t(:notice_successful_update), flash[:notice]
  end

  def test_no_notice_when_nothing_changed
    attach(1, @urgent)

    assert_nothing_saved { change(issue_ids: [1], add_value_ids: [@urgent.id]) }

    assert_equal({ 'error' => nil }, json)
    assert_nil flash[:notice]
  end

  # 一覧では「件」で数える。見えないチケットとないチケットは、同じ理由
  def test_reports_issues_that_could_not_be_saved
    Issue.where(id: 3).update_all(is_private: true, author_id: 1, assigned_to_id: 1)
    @role.update!(issues_visibility: 'default')
    attach(2, @urgent)

    change(issue_ids: [1, 2, 3, 99_999], add_value_ids: [@urgent.id])

    assert_response :success
    assert_equal %w[急ぎ], label_names(1)
    assert_empty label_names(3)
    assert_nil flash[:notice]
    summary = ::I18n.t(:error_personal_kanban_labels_issues_partly_saved_with_unchanged,
                       total: 4, changed: 1, unchanged: 1)
    reason = ::I18n.t(:error_personal_kanban_labels_issue_not_visible)
    assert_equal [summary, "#3, #99999: #{reason}"], json['error'].split("\n")
  end

  def test_requires_permission_to_edit_each_issue
    Role.non_member.remove_permission!(:edit_issues, :edit_own_issues)

    change(issue_ids: [1, 5], add_value_ids: [@urgent.id]) # 5 はプロジェクト 3（メンバーでない）

    assert_equal %w[急ぎ], label_names(1)
    assert_empty label_names(5)
    summary = ::I18n.t(:error_personal_kanban_labels_issues_partly_saved, total: 2, changed: 1)
    reason = ::I18n.t(:error_personal_kanban_labels_not_editable)
    assert_equal [summary, "#5: #{reason}"], json['error'].split("\n")
  end

  def test_anonymous_without_permission_cannot_change
    @request.session[:user_id] = nil
    Role.anonymous.remove_permission!(:edit_issues, :edit_own_issues)

    assert_nothing_saved { change(issue_ids: [1], add_value_ids: [@urgent.id]) }
    assert_match ::I18n.t(:error_personal_kanban_labels_not_editable, locale: :en), json['error']

    with_settings(login_required: '1') do
      assert_nothing_saved { change(issue_ids: [1], add_value_ids: [@urgent.id]) }
      assert_response :forbidden
    end
  end

  def test_rejects_invalid_requests
    other = label_field('ほか', %w[A])
    valid = { issue_ids: [1], add_value_ids: [@urgent.id] }
    [{ field_id: other.id }, { add_value_ids: [other.enumerations.first.id] }, { add_value_ids: [] },
     { issue_ids: [] }, { issue_ids: '1' }, { issue_ids: ['x'] }, { issue_ids: [99_999] }].each do |invalid|
      assert_nothing_saved { change(**valid, **invalid) }
      assert_response 422
      assert_equal [::I18n.t(:error_personal_kanban_invalid_labels)], json['errors'], invalid.inspect
    end
  end

  # 見えないフィールドは、ラベルでないフィールドと同じ応答
  def test_invisible_field_is_rejected
    @field.update!(visible: false, role_ids: [3])

    assert_nothing_saved { change(issue_ids: [1], add_value_ids: [@urgent.id]) }

    assert_response 422
    assert_equal [::I18n.t(:error_personal_kanban_invalid_labels)], json['errors']
  end

  # 一覧では上限より多く選べることがあるので、画面が古いのとは別の理由を出す
  def test_too_many_issues
    configure(@field, 'issue_limit' => '100')

    assert_nothing_saved { change(issue_ids: (1..101).to_a, add_value_ids: [@urgent.id]) }

    assert_response 422
    assert_equal [::I18n.t(:error_personal_kanban_labels_too_many, count: 100)], json['errors']
  end

  def test_requires_csrf_token
    ActionController::Base.allow_forgery_protection = true

    assert_nothing_saved { change(issue_ids: [1], add_value_ids: [@urgent.id]) }

    assert_response 422
  ensure
    ActionController::Base.allow_forgery_protection = false
  end
end
