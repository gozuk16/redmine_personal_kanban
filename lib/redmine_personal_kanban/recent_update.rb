# frozen_string_literal: true

module RedminePersonalKanban
  # 今日・昨日に更新されたチケットの印（設計メモ 4.30）。チケットの更新日時を :today・:yesterday で返す。
  # 見る人のタイムゾーンの暦で決める（昨日は暦の前日で、稼働日は見ない）。未来の日時（時計のずれ）は今日。
  # 今日を 1 回だけ求めるので、1 回の表示ごとに作る。
  class RecentUpdate
    def initialize(user)
      @user = user
      @today = user.today
    end

    def state(updated_on)
      return unless updated_on

      date = @user.convert_time_to_user_timezone(updated_on).to_date
      if date >= @today
        :today
      elsif date == @today - 1
        :yesterday
      end
    end
  end
end
