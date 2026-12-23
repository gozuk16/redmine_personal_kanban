# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# ボードに出すチケットの件数の上限（設計メモ 4.28）。全体設定の値を使い、空欄か範囲外なら既定の 500 件。
class IssueLimitTest < ActiveSupport::TestCase
  def issue_limit
    RedminePersonalKanban::IssueLimit
  end

  def test_default_is_five_hundred
    assert_equal 500, issue_limit.value
  end

  def test_global_setting_is_used
    ['100', '1200', '5000', ' 700 ', 300].each do |value|
      with_settings plugin_redmine_personal_kanban: { 'issue_limit' => value } do
        assert_equal value.to_i, issue_limit.value
      end
    end
  end

  def test_blank_or_unreadable_or_out_of_range_setting_means_default
    [nil, '', ' ', 'abc', '1.5', '99', '5001', '-1', ['500']].each do |value|
      with_settings plugin_redmine_personal_kanban: { 'issue_limit' => value } do
        assert_equal 500, issue_limit.value, value.inspect
      end
    end
  end

  def test_setting_is_read_through_the_controller
    with_settings plugin_redmine_personal_kanban: { 'issue_limit' => '800' } do
      assert_equal 800, PersonalKanbanController.issue_limit
    end
  end
end
