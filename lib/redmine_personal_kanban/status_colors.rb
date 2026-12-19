# frozen_string_literal: true

module RedminePersonalKanban
  # カードの左端に引く、ステータスごとの色（ユーザー決定 2026-12-19、案 A）。
  # 全体設定「ステータスの色」に正しい形の値があればそれを使い、なければ既定の色を使う。
  # 既定の色は、ステータスの並び順のまま未完了と終了に分け、それぞれの色の列から順に取る。
  # ステータスは Redmine 全体で共通なので、どのトラッカーでも同じステータスは同じ色になる。
  module StatusColors
    # 未完了: 灰（先頭は多くの環境で「新規」）、青、橙、紫、水色、黄土、桃、茶
    OPEN_COLORS = %w[#a0a0a0 #4a90d9 #e8913a #9b6dc6 #3fb8c4 #c9a227 #d870b0 #8c6d4f].freeze
    # 終了: 緑、濃い緑（灰の「新規」と紛れないよう、2色目は明るさをはっきり下げる）
    CLOSED_COLORS = %w[#6cb36c #3d7a4e].freeze
    # 全体設定の値はサーバー側で検証していない。この形の値だけを CSS に渡す。
    FORMAT = /\A#\h{6}\z/

    module_function

    # statuses は並び順のステータス。ステータス ID → 既定の色 の Hash を返す。
    def defaults(statuses)
      open, closed = statuses.partition { |status| !status.is_closed? }
      [[open, OPEN_COLORS], [closed, CLOSED_COLORS]].each_with_object({}) do |(group, palette), colors|
        group.each_with_index { |status, index| colors[status.id] = palette[index % palette.size] }
      end
    end

    # configured は全体設定の status_colors（ステータス ID の文字列 → 色）。ステータス ID → 色 の Hash を返す。
    def resolve(statuses, configured)
      configured = {} unless configured.is_a?(Hash)
      defaults(statuses).to_h do |id, default|
        color = configured[id.to_s]
        [id, color.is_a?(String) && color.match?(FORMAT) ? color : default]
      end
    end
  end
end
