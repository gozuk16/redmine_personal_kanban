# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# カードに出すラベル（設計メモ 4.34）。
class CardLabelsTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles, :groups_users, :trackers,
           :projects_trackers, :enabled_modules, :issue_statuses, :enumerations, :issues, :custom_fields,
           :custom_fields_projects, :custom_fields_trackers, :custom_values

  def setup
    @field = label_field('分類', %w[急ぎ 調査 顧客])
    configure(@field)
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

  # 本体の検証を通さず、付いている値の行だけを作る（無効の値・空の値・使えないフィールドの行も作るため）
  def attach(issue_id, field, *names)
    names.each do |name|
      value = name.presence && field.enumerations.find_by!(name: name).id.to_s
      CustomValue.new(customized_type: 'Issue', customized_id: issue_id, custom_field: field, value: value || '')
                 .save!(validate: false)
    end
  end

  def names(issue_id, user: User.find(2), **options)
    issue = Issue.find(issue_id)
    RedminePersonalKanban::CardLabels.new(user, [issue], **options).for(issue).map(&:name)
  end

  # フィールドの順、その中は値の並び順（付けた順ではない）
  def test_labels_are_in_order_of_fields_and_values
    second = label_field('部署', %w[営業 開発])
    configure(second, @field)
    attach(1, second, '開発')
    attach(1, @field, '顧客', '急ぎ')

    assert_equal %w[急ぎ 顧客 開発], names(1)
    assert_empty names(2)
  end

  def test_label_has_configured_color
    urgent, research = @field.enumerations.to_a
    configure(@field, colors: { urgent.id.to_s => '#c02020', '999999' => '#123456' })
    attach(1, @field, urgent.name, research.name)
    issue = Issue.find(1)

    labels = RedminePersonalKanban::CardLabels.new(User.find(2), [issue]).for(issue)

    assert_equal %w[#c02020 #e0e0e0], labels.map(&:color)
  end

  def test_inactive_value_is_shown
    attach(1, @field, '急ぎ')
    @field.enumerations.first.update!(active: false)

    assert_equal %w[急ぎ], names(1)
  end

  # 全部外したフィールドには空文字の行が残る。消えた値の ID の行も飛ばす
  def test_blank_and_deleted_values_are_skipped
    attach(1, @field, '')
    attach(2, @field, '急ぎ', '調査')
    CustomFieldEnumeration.where(name: '急ぎ').delete_all

    assert_empty names(1)
    assert_equal %w[調査], names(2)
  end

  def test_field_not_used_by_tracker_is_skipped
    attach(1, @field, '急ぎ') # トラッカー 1
    attach(2, @field, '急ぎ') # トラッカー 2
    @field.update!(tracker_ids: [2])

    assert_empty names(1)
    assert_equal %w[急ぎ], names(2)
  end

  def test_field_not_used_in_project_is_skipped
    attach(1, @field, '急ぎ') # プロジェクト 1
    attach(5, @field, '急ぎ') # プロジェクト 3
    @field.update!(is_for_all: false, project_ids: [3])

    assert_empty names(1)
    assert_equal %w[急ぎ], names(5)
  end

  def test_field_not_visible_to_user_is_skipped
    attach(1, @field, '急ぎ')
    @field.update!(visible: false, role_ids: [1]) # Manager だけ

    assert_equal %w[急ぎ], names(1, user: User.find(2)) # Manager
    assert_empty names(1, user: User.find(3)) # Developer
    assert_equal %w[急ぎ], names(1, user: User.find(1)) # 管理者
    assert_empty names(1, user: User.anonymous)
  end

  # ボードには複数のプロジェクトのチケットが並ぶ。判定の結果を、別のプロジェクトのカードに使い回さない（描く順も問わない）
  def test_usability_is_decided_for_each_project
    managers_only = label_field('管理', %w[社外秘], visible: false, role_ids: [1]) # 利用者 2 はプロジェクト 1 だけ Manager
    project3_only = label_field('子だけ', %w[子], is_for_all: false, project_ids: [3])
    configure(managers_only, project3_only)
    issues = Issue.where(id: [1, 5]).order(:id).to_a # プロジェクト 1 と 3
    issues.each do |issue|
      attach(issue.id, managers_only, '社外秘')
      attach(issue.id, project3_only, '子')
    end

    [issues, issues.reverse].each do |ordered|
      labels = RedminePersonalKanban::CardLabels.new(User.find(2), ordered)

      assert_equal({ 1 => %w[社外秘], 5 => %w[子] },
                   ordered.to_h { |issue| [issue.id, labels.for(issue).map(&:name)] })
    end
  end

  # 同じカードに見えるフィールドと見えないフィールドがあれば、見えるほうだけを出す
  def test_visibility_is_decided_for_each_field
    hidden = label_field('秘密', %w[社外秘], visible: false, role_ids: [3])
    configure(@field, hidden)
    attach(1, @field, '急ぎ')
    attach(1, hidden, '社外秘')

    assert_equal %w[急ぎ], names(1)
  end

  def test_values_are_read_in_batches
    [1, 2, 3].each { |id| attach(id, @field, '調査') }
    issues = Issue.where(id: [1, 2, 3]).to_a
    labels = RedminePersonalKanban::CardLabels.new(User.find(2), issues, batch_size: 2)

    assert_equal [%w[調査]] * 3, (issues.map { |issue| labels.for(issue).map(&:name) })
  end

  # チケット以外（ユーザーなど）の同じ ID の値を混ぜない
  def test_values_of_other_types_are_ignored
    CustomValue.new(customized_type: 'Principal', customized_id: 1, custom_field: @field,
                    value: @field.enumerations.first.id.to_s).save!(validate: false)

    assert_empty names(1)
  end

  def test_no_queries_without_configured_fields
    configure
    issue = Issue.find(1)
    user = User.find(2)
    Setting.plugin_redmine_personal_kanban # 設定のキャッシュを作る
    queries = 0
    callback = ->(*) { queries += 1 }

    ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') do
      assert_empty RedminePersonalKanban::CardLabels.new(user, [issue]).for(issue)
    end

    assert_equal 0, queries
  end
end
