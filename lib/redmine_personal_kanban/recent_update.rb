# frozen_string_literal: true

module RedminePersonalKanban
  # 今日・昨日に更新されたチケットの印（設計メモ 4.30）。チケットごとに :today・:yesterday か nil を返す。
  # 更新日時と、そのチケット自身の作業時間の日付（spent_on）のうち、新しいほうで決める。
  # 見る人のタイムゾーンの暦で決める（昨日は暦の前日で、稼働日は見ない）。未来の更新日時（時計のずれ）は今日。
  # 作業時間は、見る人が見られるもの（本体の TimeEntry.visible）のうち、日付が昨日か今日で 0 時間より多いものだけ。
  # 今日と作業時間を 1 回だけ求めるので、1 回の表示ごとに作る。
  class RecentUpdate
    # 作業時間を読むときの IN 句の大きさ（表示件数の上限は 5,000 件）
    BATCH_SIZE = 1000

    def initialize(user, issue_ids = [], batch_size: BATCH_SIZE)
      @user = user
      @today = user.today
      @spent_on = latest_spent_on(issue_ids, batch_size)
    end

    def state(issue)
      date = [updated_date(issue.updated_on), spent_on(issue)].compact.max
      return unless date

      if date >= @today
        :today
      elsif date == @today - 1
        :yesterday
      end
    end

    # 昨日・今日の作業時間のうち、いちばん新しい日付。なければ nil。
    def spent_on(issue)
      @spent_on[issue.id]
    end

    # 印を決めた作業時間の日付。作業時間の日付が更新日（未来なら今日）より前で、印を決めていなければ nil。
    def marking_spent_on(issue)
      spent_on = spent_on(issue)
      updated = updated_date(issue.updated_on)
      spent_on if spent_on && (updated.nil? || spent_on >= [updated, @today].min)
    end

    private

    def updated_date(updated_on)
      updated_on && @user.convert_time_to_user_timezone(updated_on).to_date
    end

    # {チケットの ID => 昨日・今日の作業時間のいちばん新しい日付}。spent_on は日付なので、タイムゾーンでは動かさない。
    def latest_spent_on(issue_ids, batch_size)
      issue_ids.each_slice(batch_size).with_object({}) do |slice, dates|
        dates.merge!(TimeEntry.visible(@user)
                              .where(issue_id: slice, spent_on: (@today - 1)..@today)
                              .where("#{TimeEntry.table_name}.hours > 0")
                              .group(:issue_id).maximum(:spent_on))
      end
    end
  end
end
