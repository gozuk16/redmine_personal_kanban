# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# 選んだカードの親子と関連するチケット（設計メモ 4.31）
class RelatedIssuesTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles, :enabled_modules,
           :trackers, :projects_trackers, :issue_statuses, :enumerations, :issues

  def setup
    @user = User.find(2) # jsmith: project 1・2・5 のメンバー
    @grandparent = generate
    @parent = generate(parent_issue_id: @grandparent.id)
    @issue = generate(parent_issue_id: @parent.id)
    @child = generate(parent_issue_id: @issue.id)
    @grandchild = generate(parent_issue_id: @child.id)
  end

  def generate(attributes = {})
    Issue.generate!({ project_id: 1 }.merge(attributes))
  end

  def relate(from, to, type = IssueRelation::TYPE_RELATES)
    IssueRelation.create!(issue_from: from, issue_to: to, relation_type: type)
  end

  def hide(issue)
    issue.update_columns(is_private: true, author_id: 1, assigned_to_id: nil)
  end

  def related(issue = @issue)
    RedminePersonalKanban::RelatedIssues.for_issue(issue.reload, @user).map { |item| [item.kind, item.issue.id] }
  end

  # 見る人の権限の読み込みを数えないよう、1 度読んでから数える
  def query_count
    read = -> { RedminePersonalKanban::RelatedIssues.for_issue(@issue.reload, @user) }
    read.call
    sql = []
    counter = ->(*, payload) { sql << payload[:sql] if payload[:sql].match?(/FROM\W+issue(s|_relations|_statuses)\W/i) }
    ActiveSupport::Notifications.subscribed(counter, 'sql.active_record', &read)
    sql.size - 1 # @issue.reload の分
  end

  def test_family_from_top_of_tree
    assert_equal [[:ancestor, @grandparent.id], [:parent, @parent.id], [:child, @child.id],
                  [:descendant, @grandchild.id]], related
  end

  def test_siblings_and_other_branches_are_not_included
    sibling = generate(parent_issue_id: @parent.id)
    nephew = generate(parent_issue_id: sibling.id)

    assert_empty related.map(&:last) & [sibling.id, nephew.id]
  end

  def test_issue_without_relatives
    assert_empty related(generate)
  end

  def test_relations_in_both_directions_after_family
    blocked = generate
    blocker = generate
    relate(@issue, blocked, IssueRelation::TYPE_BLOCKS)
    relate(blocker, @issue, IssueRelation::TYPE_BLOCKS)

    items = RedminePersonalKanban::RelatedIssues.for_issue(@issue.reload, @user)

    assert_equal [false] * 2, items.last(2).map(&:family?)
    assert_equal({ blocked.id => :label_blocks, blocker.id => :label_blocked_by },
                 items.last(2).to_h { |item| [item.issue.id, item.relation.label_for(@issue)] })
  end

  # 見えない親を飛ばしても、見える祖先の種類は「祖先」のまま（「親」にしない）
  def test_invisible_issues_are_skipped
    other = generate
    relate(@issue, other)
    Role.find(1).update!(issues_visibility: 'default')
    [@parent, @child, other].each { |issue| hide(issue) }

    assert_equal [[:ancestor, @grandparent.id], [:descendant, @grandchild.id]], related
  end

  def test_visible_issues_of_other_projects_are_included
    with_settings cross_project_issue_relations: '1' do
      other = generate(project_id: 2)
      relate(@issue, other)

      assert_includes related, [:relation, other.id]
    end
  end

  # 親子とそのステータス、関連、関連の相手とそのステータスの 5 回。件数が増えても増えない
  def test_number_of_queries_does_not_depend_on_number_of_issues
    relate(@issue, generate)
    few = query_count
    3.times do
      generate(parent_issue_id: @issue.id)
      relate(@issue, generate)
    end

    assert_equal [5, 5], [few, query_count]
  end
end
