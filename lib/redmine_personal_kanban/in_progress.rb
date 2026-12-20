# frozen_string_literal: true

module RedminePersonalKanban
  # 進行中の判定（設計メモ 4.20。ユーザー決定 2026-12-20）。未完了のチケットのうち、次のどれかに当たるもの（OR）:
  # 進行中とみなすステータス、進捗率が 1〜99%、そのチケット自身に作業時間がある（子チケットの作業時間は数えない）。
  # 新規（トラッカーの既定のステータス）でも、ほかに当たれば進行中。
  # ボードを作ったときと置き直すときの置き場に使う。表示の置き場には使わない（ユーザー決定 Q-B の B2）。
  module InProgress
    # 進行中とみなすステータスの初期値は、名前にこれを含む未完了のステータス（大文字と小文字は区別しない）
    DEFAULT_NAME_PATTERNS = ['進行中', 'in progress'].freeze
    IN_PROGRESS_DONE_RATIOS = (1..99)
    # 作業時間を読むときの IN 句の大きさ（件数の多いプロジェクトでボードを作るとき）
    BATCH_SIZE = 1000

    module_function

    # 選べるステータス（未完了のもの）。終了のステータスのチケットは進行中にならないため、選ばせない。
    def status_options
      IssueStatus.where(is_closed: false).sorted.to_a
    end

    def default_status_ids
      status_options.select { |status| default_name?(status.name) }.map(&:id)
    end

    def default_name?(name)
      DEFAULT_NAME_PATTERNS.any? { |pattern| name.downcase.include?(pattern) }
    end

    # フォームや全体設定の値を、保存する ID の配列にする。nil（まだ選んだことがない）なら初期値。
    # 選べるステータスだけを、ステータスの並び順で残す。
    def normalize_status_ids(raw)
      return default_status_ids if raw.nil?
      return [] unless raw.is_a?(Array)

      ids = raw.filter_map { |value| value.to_i if value.to_s.match?(/\A\d+\z/) }
      status_options.map(&:id) & ids
    end

    # issues のうち進行中のチケットの ID（Set）。issues は id・status_id・done_ratio を読んだチケット（本体の設定で進捗率を
    # ステータスで決めるときは done_ratio がステータスを読むので、status も先に読んでおく）。
    # 終了かどうかはステータスの ID で見る（チケットごとにステータスを読まないため）。作業時間は 1,000 件ずつまとめて読む。
    def issue_ids(issues, status_ids, batch_size: BATCH_SIZE)
      closed_status_ids = IssueStatus.where(is_closed: true).pluck(:id).to_set
      open_issues = issues.reject { |issue| closed_status_ids.include?(issue.status_id) }
      logged = logged_issue_ids(open_issues.map(&:id), batch_size)
      open_issues.select { |issue| in_progress?(issue, status_ids, logged) }.to_set(&:id)
    end

    def in_progress?(issue, status_ids, logged_ids)
      status_ids.include?(issue.status_id) || IN_PROGRESS_DONE_RATIOS.cover?(issue.done_ratio.to_i) ||
        logged_ids.include?(issue.id)
    end

    def logged_issue_ids(ids, batch_size)
      ids.each_slice(batch_size).with_object(Set.new) do |slice, logged|
        logged.merge(TimeEntry.where(issue_id: slice).where('hours > 0').distinct.pluck(:issue_id))
      end
    end
  end
end
