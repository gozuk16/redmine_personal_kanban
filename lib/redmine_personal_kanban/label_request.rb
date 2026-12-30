# frozen_string_literal: true

module RedminePersonalKanban
  # ラベルの付け外しの API に共通の処理（設計メモ 4.34・4.36）。入力を確かめ、1 枚ずつ保存し、保存できなかった理由の文を作る。
  # @project があれば（ボード）、その配下のチケットだけを変える。なければ（チケット一覧など）、見えるチケットなら変える。
  module LabelRequest
    private

    def parse_change
      @change = LabelChange.parse(params, max_cards: PersonalKanbanController.issue_limit)
      render_invalid unless @change
    end

    # ラベルにしたフィールドと、その値であること。どのチケットのプロジェクトでも見えないフィールドは、ないものと同じ応答にする。
    def find_field
      @field = Labels.fields.find { |field| field.id == @change.field_id }
      render_invalid unless @field && (@change.value_ids - @field.enumerations.map(&:id)).empty? && field_visible?
    end

    def field_visible?
      issues = Issue.visible.where(id: @change.issue_ids)
      issues = issues.where(project_id: @project.self_and_descendants.select(:id)) if @project
      Project.where(id: issues.distinct.pluck(:project_id)).any? do |project|
        @field.visible_by?(project, User.current)
      end
    end

    # {チケットの ID => LabelSaver::Result}
    def save_labels
      saver = LabelSaver.new(user: User.current, project: @project, field: @field, change: @change)
      @change.issue_ids.index_with { |id| saver.save(id) }
    end

    # 「5 枚中 4 枚を変更しました。」と、理由ごとの「#312: 期日を入力してください」。全部保存できたら nil。
    def error_text(results)
      failures = results.select { |_, result| result.status == :failed }
      [summary(results.values.map(&:status)), *reason_lines(failures)].join("\n") if failures.any?
    end

    def reason_lines(failures)
      failures.keys.group_by { |id| failures[id].reason }.map do |reason, ids|
        "#{ids.map { |id| "##{id}" }.join(', ')}: #{reason}"
      end
    end

    # 変える必要のなかったチケットがあれば、その数も書く（書かないと、数が合わないように見える）
    def summary(statuses)
      unchanged = statuses.count(:unchanged)
      key = @project ? 'error_personal_kanban_labels_partly_saved' : 'error_personal_kanban_labels_issues_partly_saved'
      key += '_with_unchanged' if unchanged.positive?
      l(key.to_sym, total: statuses.size, changed: statuses.count(:changed), unchanged: unchanged)
    end

    # 本文に errors を付けた 422（既定は、画面が古い）。並べ替え API と同じ形。
    def render_invalid(message = l(:error_personal_kanban_invalid_labels))
      render json: { errors: [message] }, status: 422
    end
  end
end
