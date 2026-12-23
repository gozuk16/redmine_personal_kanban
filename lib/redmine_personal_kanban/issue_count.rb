# frozen_string_literal: true

module RedminePersonalKanban
  # 検索結果の件数（設計メモ 4.29）。[ボードの条件で絞った件数（上限で切る前）, フィルターだけの件数] を返す。
  # 上限に収まっていれば、取った ID の数がそのまま件数。超えたときだけ数え直す。
  # フィルターだけの件数は本体の issue_count（チケットの一覧と同じ数え方）で、ボードの条件があるときだけ数える。
  module IssueCount
    def self.counts(query, conditions, ids, over_limit:)
      board = over_limit ? query.base_scope.where(conditions).count : ids.size
      [board, conditions ? query.issue_count : board]
    end
  end
end
