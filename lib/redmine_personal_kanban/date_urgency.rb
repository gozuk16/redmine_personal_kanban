# frozen_string_literal: true

module RedminePersonalKanban
  # カードの開始日・期日の色（設計メモ 4.15）。日付と今日の関係を :eve（前日）・:today（当日）・:past（過ぎた）で返す。
  # 「前日」は、今日の翌日から次の稼働日まで（本体の休業日の設定。金曜に見た土日月の日付）。
  # 終了済みのチケットには付けない。開始日は、過ぎたら未着手（トラッカーの既定のステータス）のときだけ :past。
  # 休業日の読み込みを覚えておくので、1回の表示ごとに作る。
  class DateUrgency
    include Redmine::Utils::DateCalculation

    COLUMNS = %i[start_date due_date].freeze

    def initialize(today)
      @today = today
    end

    def state(issue, column)
      date = COLUMNS.include?(column) && !issue.closed? && issue.public_send(column)
      return unless date

      relation(date, column, issue)
    end

    private

    def relation(date, column, issue)
      if date < @today
        :past if column == :due_date || not_started?(issue)
      elsif date == @today
        :today
      elsif date <= next_working_date(@today + 1)
        :eve
      end
    end

    def not_started?(issue)
      issue.tracker && issue.status_id == issue.tracker.default_status_id
    end
  end
end
