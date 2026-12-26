# frozen_string_literal: true

module RedminePersonalKanban
  # 同じ枠の親子をまとめて並べる規則（設計メモ 4.32）。画面の personal_kanban_families.js と同じ規則にする。
  # 親は「同じ枠に出ているカードの中で、いちばん近い祖先」。間の親が枠になくても、その上の祖先の下に入る。
  # 祖先は渡されたチケットの中だけで、読み込み済みの root_id・lft・rgt から求める（SQL は出さない）。
  class Families
    def initialize(issues)
      @ancestor_ids = {}
      issues.select(&:root_id).group_by(&:root_id).each_value { |tree| collect_ancestors(tree) }
    end

    # 渡されたチケットの中の祖先。近い順。
    def ancestor_ids(id)
      @ancestor_ids.fetch(id, [])
    end

    # {チケットの ID => ids の中の親の ID}。親のないチケットは入れない。
    def parents(ids)
      members = ids.to_set
      ids.each_with_object({}) do |id, parents|
        parent = ancestor_ids(id).find { |ancestor| members.include?(ancestor) }
        parents[id] = parent if parent
      end
    end

    # 親のすぐ後ろに子孫を続けた並び。兄弟と、まとまりどうしの順は ids のまま。
    def arrange(ids)
      parents = parents(ids)
      children = ids.group_by { |id| parents[id] }
      walk = ->(id) { [id, *children.fetch(id, []).flat_map(&walk)] }
      children.fetch(nil, []).flat_map(&walk)
    end

    # {チケットの ID => ids の中の段}。まとまりの先頭は 0。
    def depths(ids)
      members = ids.to_set
      ids.index_with { |id| ancestor_ids(id).count { |ancestor| members.include?(ancestor) } }
    end

    private

    # 1 つの木のチケットを lft の順にたどり、まだ閉じていないもの（rgt が先にあるもの）を祖先とする。
    def collect_ancestors(tree)
      open = []
      tree.uniq.sort_by(&:lft).each do |issue|
        open.pop while open.any? && open.last.rgt < issue.lft
        @ancestor_ids[issue.id] = open.reverse.map(&:id)
        open.push(issue)
      end
    end
  end
end
