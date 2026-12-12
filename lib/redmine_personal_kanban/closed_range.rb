# frozen_string_literal: true

module RedminePersonalKanban
  # 終了済みのチケットを表示する範囲の開始日（設計メモ 4.4）。
  module ClosedRange
    MODES = %w[days this_week].freeze

    module_function

    # week_start は ISO の曜日番号（月=1〜日=7）。
    def start_date(mode:, days:, week_start:, today:)
      case mode
      when 'days' then today - (days - 1)
      when 'this_week' then today - ((today.cwday - week_start) % 7)
      else raise ArgumentError, "unknown closed range mode: #{mode.inspect}"
      end
    end
  end
end
