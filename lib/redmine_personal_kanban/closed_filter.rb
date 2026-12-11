# frozen_string_literal: true

module RedminePersonalKanban
  # ボード画面の「終了済みのチケット」の選択肢（設計メモ 4.5、ユーザー決定 2026-12-11）。
  # ステータスのフィルターとは別に常に効く。選択肢を足すときは OPTIONS に1つ加える。
  module ClosedFilter
    extend Redmine::I18n

    # label: ボード設定を受けて表示名を返す。conditions: IssueQuery#issues に渡す条件（絞らないなら nil）を返す。
    Option = Struct.new(:key, :label_proc, :conditions_proc, keyword_init: true) do
      def label(board)
        label_proc.call(board)
      end

      def conditions(board, user)
        conditions_proc.call(board, user)
      end
    end

    # 範囲の開始日の 0 時（ボードを見ているユーザーのタイムゾーン）。
    def self.range_start(board, user)
      date = ClosedRange.start_date(mode: board.closed_range_mode, days: board.closed_range_days,
                                    week_start: board.week_start, today: user.today)
      user.time_zone ? date.in_time_zone(user.time_zone) : date.to_time
    end

    def self.range_label(board)
      if board.closed_range_mode == 'this_week'
        l(:label_personal_kanban_closed_range_this_week, day: day_name(board.week_start.to_i % 7))
      else
        l(:label_personal_kanban_closed_range_days, count: board.closed_range_days)
      end
    end

    OPTIONS = [
      # 未完了のチケットと、ボード設定の表示範囲内に終了したチケット（既定）
      Option.new(
        key: 'board',
        label_proc: ->(board) { l(:label_personal_kanban_closed_range_board, range: range_label(board)) },
        conditions_proc: lambda do |board, user|
          ["#{IssueStatus.table_name}.is_closed = ? OR #{Issue.table_name}.closed_on >= ?",
           false, range_start(board, user)]
        end
      ),
      # 終了済みを範囲で絞らない
      Option.new(
        key: 'all',
        label_proc: ->(_board) { l(:label_personal_kanban_closed_range_all) },
        conditions_proc: ->(_board, _user) {}
      )
    ].freeze

    # 先頭の選択肢が既定。知らないキーなら既定を返す。
    def self.find(key)
      OPTIONS.find { |option| option.key == key } || OPTIONS.first
    end
  end
end
