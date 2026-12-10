# frozen_string_literal: true

module RedminePersonalKanban
  # 枠は N 列 × 2 段で、上段の左から右、次に下段の左から右の順に並べる。
  module LaneGrid
    ROWS = 2

    module_function

    # 列数を from から to に変える。各段の右端を削るか、右端にブロックの値を足す。
    def reshape(items, from:, to:, &filler)
      items.each_slice(from).first(ROWS).flat_map do |row|
        row.first(to) + Array.new([to - row.size, 0].max) { filler.call }
      end
    end
  end
end
