# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# ラベルの保存の行のロック（設計メモ 4.34）。別々の接続から同じチケットを同時に変えるので、トランザクションの外で動かし、
# 作ったものは自分で消す。
class LabelSaverConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles, :groups_users, :trackers,
           :projects_trackers, :enabled_modules, :issue_statuses, :enumerations, :issues, :workflows, :custom_fields,
           :custom_fields_projects, :custom_fields_trackers, :custom_values, :journals, :journal_details

  VALUES = 8

  def setup
    skip if sqlite?
    @field = IssueCustomField.create!(name: '分類', field_format: 'enumeration', multiple: true, is_for_all: true,
                                      trackers: Tracker.all)
    VALUES.times { |index| @field.enumerations.create!(name: "値#{index}", position: index + 1) }
    @field.reload
    @journal_id = Journal.maximum(:id)
  end

  def teardown
    return unless @field

    Journal.where('id > ?', @journal_id).destroy_all
    @field.destroy
  end

  def saver(add: [], remove: [])
    change = RedminePersonalKanban::LabelChange.new(issue_ids: [1], field_id: @field.id, add: add, remove: remove)
    RedminePersonalKanban::LabelSaver.new(user: User.find(2), project: Project.find(1),
                                          field: IssueCustomField.find(@field.id), change: change)
  end

  def value_ids
    values = CustomValue.where(customized_type: 'Issue', customized_id: 1, custom_field_id: @field.id)
    values.pluck(:value).map(&:to_i).sort
  end

  def in_threads(count)
    threads = Array.new(count) do |index|
      Thread.new { ActiveRecord::Base.connection_pool.with_connection { yield index } }
    end
    threads.map(&:value)
  end

  # 同時に別々のラベルを付けても、どれも消えない
  def test_concurrent_changes_keep_all_labels
    ids = @field.enumerations.map(&:id)
    with_settings notified_events: [] do
      saver.save(1) # クラスを読み込んでおく
      results = ids.each_slice(4).flat_map do |slice|
        in_threads(slice.size) { |index| saver(add: [slice[index]]).save(1).status }
      end
      assert_equal [:changed] * VALUES, results
    end

    assert_equal ids.sort, value_ids
  end

  # 行をロックし、signal に知らせてから、少し待って保存する
  def slow_save_by_other(value_id, signal)
    Issue.transaction do
      issue = Issue.lock.find(1)
      signal << true
      sleep 0.5
      issue.init_journal(User.find(3))
      issue.custom_field_values = { @field.id.to_s => [value_id.to_s] }
      issue.save!
    end
  end

  # ほかの人の保存が終わるのを待ち、その後の値に足す。待つ前の値で上書きしない（MySQL の REPEATABLE READ を含む）
  def test_waits_for_other_save_and_reads_its_result
    first, second = @field.enumerations.first(2).map(&:id)
    locked = Queue.new
    with_settings notified_events: [] do
      saver.save(1)
      other = Thread.new do
        ActiveRecord::Base.connection_pool.with_connection { slow_save_by_other(first, locked) }
      end
      locked.pop
      result = ActiveRecord::Base.connection_pool.with_connection { saver(add: [second]).save(1) }
      other.join
      assert_equal :changed, result.status
    end

    assert_equal [first, second].sort, value_ids
  end
end
