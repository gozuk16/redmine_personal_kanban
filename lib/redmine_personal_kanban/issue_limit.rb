# frozen_string_literal: true

module RedminePersonalKanban
  # ボードに出すチケットの件数の上限（設計メモ 4.28）。全体設定の issue_limit を使う。
  # 空欄、整数でない値、範囲外の値なら既定の 500 件。
  module IssueLimit
    DEFAULT = 500
    RANGE = (100..5000)

    def self.range
      RANGE
    end

    def self.value
      text = Setting.plugin_redmine_personal_kanban['issue_limit'].to_s.strip
      return DEFAULT unless text.match?(/\A\d+\z/)

      range.cover?(text.to_i) ? text.to_i : DEFAULT
    end
  end
end
