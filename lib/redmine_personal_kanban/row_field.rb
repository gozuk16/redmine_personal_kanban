# frozen_string_literal: true

module RedminePersonalKanban
  # 行にする項目（設計メモ 4.5）。ボードの表示と並べ替え API で同じ選択肢を使う。
  module RowField
    extend Redmine::I18n

    DEFAULT = 'assigned_to'

    # [[表示名, 値], ...]。担当者と、このプロジェクトで使えるユーザー型のチケットのカスタムフィールド。
    def self.options(project, user = User.current)
      fields = project.all_issue_custom_fields.select do |field|
        field.field_format == 'user' && field.visible_by?(project, user)
      end
      [[l(:field_assigned_to), DEFAULT]] + fields.map { |field| [field.name, "cf_#{field.id}"] }
    end
  end
end
