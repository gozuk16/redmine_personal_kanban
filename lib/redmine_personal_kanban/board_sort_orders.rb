# frozen_string_literal: true

module RedminePersonalKanban
  # ボード設定の、枠の役割ごとの並び順（設計メモ 4.22）。PersonalKanbanBoard に入れる。
  module BoardSortOrders
    extend ActiveSupport::Concern

    ATTRIBUTES = SortOrder::ROLES.map { |role| SortOrder.attribute(role) }.freeze

    included do
      validates(*ATTRIBUTES, inclusion: { in: SortOrder::VALUES })
    end

    # 役割 role のカードを並べるときの sort_by の値
    def sort_key(issue, role)
      SortOrder.key(issue, role, self[SortOrder.attribute(role)])
    end
  end
end
