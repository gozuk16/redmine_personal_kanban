# frozen_string_literal: true

module RedminePersonalKanban
  # ボードを作ったときの配置（設計メモ 4.21。ユーザー決定 2026-12-20）。ボードのプロジェクトと子孫の未完了のチケットを、
  # 行にできるユーザー（担当者と、ユーザー型のチケットのカスタムフィールドの値）ごとに、規則で枠に置いて位置を書く。
  # 見る人の権限やフィルターは見ない。終了済みと、行のユーザーがいないチケットは書かない（表示の規則で置く）。
  # 進行中（InProgress）なら進行中チケットの枠に更新日の降順で、それ以外は新規チケットの枠に # の昇順で置く。
  # 進行中チケットの枠が空なら、進行中も新規チケットの枠に置き、# の昇順で並べる。
  module InitialPlacement
    BATCH_SIZE = 1000
    PRINCIPAL_TYPES = %w[User Group].freeze

    module_function

    # このボードの位置を消してから書き、書いた位置の数を返す。呼ぶ側のトランザクションの中で使う。
    def write!(board, batch_size: BATCH_SIZE)
      PersonalKanbanPosition.where(board_project_id: board.project_id).delete_all
      issues = open_issues(board)
      in_progress = InProgress.issue_ids(issues, board.in_progress_status_ids)
      rows = rows_for(board, issues, in_progress, row_principal_ids(issues))
      rows.each_slice(batch_size) { |slice| PersonalKanbanPosition.insert_all(slice) }
      rows.size
    end

    # このボードの位置をすべて消し、作ったときと同じ配置を書く。ボードをロックして、並べ替えと重ならないようにする。
    def replace!(board)
      PersonalKanbanPosition.transaction { write!(PersonalKanbanBoard.lock.find(board.id)) }
    end

    # 表示と同じく、アーカイブした（6.x は削除を予約した）プロジェクトのチケットは外す。
    # 進捗率をステータスで決める設定では done_ratio がステータスを読むので、ステータスも先に読む。
    def open_issues(board)
      projects = board.project.self_and_descendants.where.not(status: hidden_project_statuses)
      Issue.open.where(project_id: projects.select(:id)).preload(:status)
           .select(:id, :project_id, :tracker_id, :status_id, :done_ratio, :updated_on, :assigned_to_id).to_a
    end

    def hidden_project_statuses
      statuses = [Project::STATUS_ARCHIVED]
      statuses << Project::STATUS_SCHEDULED_FOR_DELETION if defined?(Project::STATUS_SCHEDULED_FOR_DELETION) # 6.x
      statuses
    end

    # {issue_id => [principal_id, ...]}。担当者と、ユーザー型のカスタムフィールドの値。いない利用者・グループは外す。
    def row_principal_ids(issues)
      ids_by_issue = candidate_principal_ids(issues)
      existing = existing_principal_ids(ids_by_issue.values.flatten)
      ids_by_issue.transform_values { |ids| ids.select { |id| existing.include?(id) }.uniq }
    end

    def candidate_principal_ids(issues)
      issues_by_id = issues.index_by(&:id)
      ids_by_issue = issues.to_h { |issue| [issue.id, [issue.assigned_to_id]] }
      fields = UserFields.new
      custom_values(ids_by_issue.keys, fields.ids).each do |issue_id, field_id, value|
        ids_by_issue[issue_id] << value.to_i if fields.enabled?(field_id, issues_by_id[issue_id])
      end
      ids_by_issue
    end

    def custom_values(issue_ids, field_ids)
      issue_ids.each_slice(BATCH_SIZE).flat_map do |slice|
        CustomValue.where(customized_type: 'Issue', customized_id: slice, custom_field_id: field_ids)
                   .where.not(value: [nil, '']).pluck(:customized_id, :custom_field_id, :value)
      end
    end

    # ユーザー型のチケットのカスタムフィールドと、それを使えるプロジェクトとトラッカー。表示の行（Issue#custom_field_value）と
    # 同じく、チケットのプロジェクトとトラッカーで有効なフィールドの値だけを使う（トラッカーを変えて残った値は使わない）。
    class UserFields
      def initialize
        @fields = IssueCustomField.where(field_format: 'user').preload(:projects, :trackers).to_h do |field|
          [field.id, { all: field.is_for_all?, projects: field.project_ids.to_set, trackers: field.tracker_ids.to_set }]
        end
      end

      def ids
        @fields.keys
      end

      def enabled?(field_id, issue)
        field = @fields[field_id]
        field[:trackers].include?(issue.tracker_id) && (field[:all] || field[:projects].include?(issue.project_id))
      end
    end

    def existing_principal_ids(ids)
      ids.compact.uniq.each_slice(BATCH_SIZE).with_object(Set.new) do |slice, found|
        found.merge(Principal.where(type: PRINCIPAL_TYPES, id: slice).pluck(:id))
      end
    end

    # Rails 6.1 の insert_all は時刻を入れないので、自分で入れる
    def rows_for(board, issues, in_progress, principal_ids)
      now = Time.current
      cards_by_row(board, issues, in_progress, principal_ids).flat_map do |(user_id, lane), row_issues|
        ordered(board, lane, row_issues).map.with_index(1) do |issue, position|
          { board_project_id: board.project_id, user_id: user_id, issue_id: issue.id, lane_key: lane,
            position: position, created_at: now, updated_at: now }
        end
      end
    end

    # {[user_id, lane_key] => [issue, ...]}
    def cards_by_row(board, issues, in_progress, principal_ids)
      issues.each_with_object(Hash.new { |hash, key| hash[key] = [] }) do |issue, rows|
        lane = board.rule_lane_key(closed: false, in_progress: in_progress.include?(issue.id))
        principal_ids[issue.id].each { |user_id| rows[[user_id, lane]] << issue }
      end
    end

    # 進行中チケットの枠は更新日の降順（同じなら # の昇順）、ほかは # の昇順
    def ordered(board, lane, issues)
      if lane == board.in_progress_lane_key && lane != board.default_lane_key
        issues.sort_by { |issue| [-issue.updated_on.to_f, issue.id] }
      else
        issues.sort_by(&:id)
      end
    end
  end
end
