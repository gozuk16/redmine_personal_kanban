# frozen_string_literal: true

module RedminePersonalKanban
  # 選んだカードのチケットの親子（祖先・親・子・子孫）と「関連するチケット」（設計メモ 4.31）。
  # 見る人が見られないチケットは入れない（番号も出さないため）。件数によらず、親子と関連をそれぞれまとめて読む。
  module RelatedIssues
    # kind: 祖先からの並びで :ancestor・:parent・:child・:descendant、関連は :relation。
    # relation: 関連のときだけ IssueRelation（関連の種類の名前に使う）。
    Item = Struct.new(:kind, :issue, :relation) do
      def family?
        kind != :relation
      end
    end

    module_function

    # 親子（木の上からの順）のあとに、関連（本体のチケット画面と同じ順）。
    def for_issue(issue, user)
      family(issue, user) + relations(issue, user)
    end

    def family(issue, user)
      issue.hierarchy.visible(user).where.not(id: issue.id).preload(:status).reorder(:lft)
           .map { |other| Item.new(family_kind(issue, other), other) }
    end

    def family_kind(issue, other)
      return other.id == issue.parent_id ? :parent : :ancestor if other.lft < issue.lft

      other.parent_id == issue.id ? :child : :descendant
    end

    # 本体の Issue#relations と other_issue は、相手のチケットを 1 件ずつ読むので使わない。
    def relations(issue, user)
      relations = relations_by_other_id(issue)
      others = Issue.visible(user).where(id: relations.map(&:first)).preload(:status).index_by(&:id)
      relations.filter_map { |id, relation| Item.new(:relation, others[id], relation) if others[id] }
    end

    # [[相手のチケットの ID, IssueRelation], ...]
    def relations_by_other_id(issue)
      IssueRelation.where(issue_from_id: issue.id).or(IssueRelation.where(issue_to_id: issue.id)).sort.map do |relation|
        [relation.issue_from_id == issue.id ? relation.issue_to_id : relation.issue_from_id, relation]
      end
    end
  end
end
