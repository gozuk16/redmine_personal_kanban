# frozen_string_literal: true

module RedminePersonalKanban
  # 枠の役割（新規・進行中・完了）ごとの、並べていないカードの並び順（設計メモ 4.22）。
  # ボードを作ったときと「規則で置き直す」の位置の書き込みと、表示の並べていないカードに使う。
  # 1 つの枠が複数の役割を持つときは、役割の順（新規 → 進行中 → 完了）に並べ、その中をそれぞれの並び順にする。
  module SortOrder
    VALUES = %w[updated_on_asc updated_on_desc id_asc id_desc].freeze
    ROLES = %i[default in_progress closed].freeze
    DEFAULTS = { default: 'id_asc', in_progress: 'updated_on_desc', closed: 'updated_on_desc' }.freeze

    module_function

    def attribute(role)
      :"#{role}_sort_order"
    end

    # 読めない値なら、その役割の既定値
    def normalize(value, role)
      VALUES.include?(value) ? value : DEFAULTS.fetch(role)
    end

    # sort_by に渡す値。更新日が同じなら # の昇順。
    def key(issue, role, order)
      [ROLES.index(role), *order_key(issue, order)]
    end

    def order_key(issue, order)
      case order
      when 'updated_on_asc' then [issue.updated_on.to_f, issue.id]
      when 'updated_on_desc' then [-issue.updated_on.to_f, issue.id]
      when 'id_desc' then [-issue.id]
      else [issue.id]
      end
    end
  end
end
