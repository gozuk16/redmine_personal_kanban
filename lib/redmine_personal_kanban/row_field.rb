# frozen_string_literal: true

module RedminePersonalKanban
  # 行にする項目（設計メモ 4.5・4.23）。ボードの表示と並べ替え API で同じ選択肢を使う。
  # 既定値のたどる順: 表示中のプロジェクト → 祖先（近い順）→ 全体設定 → 担当者。
  # 見つかった項目が、表示中のプロジェクトで使えないか見る人に見えなければ、さらにたどらずに担当者にする（Q1 の A）。
  module RowField
    extend Redmine::I18n

    DEFAULT = 'assigned_to'
    FORMAT = /\A(?:assigned_to|cf_\d+)\z/

    # value: "assigned_to" か "cf_<id>"。origin: :project・:global・:default。
    # project: origin が :project のとき、設定を持つプロジェクト。
    Resolution = Struct.new(:value, :origin, :project)

    module_function

    # [[表示名, 値], ...]。担当者と、このプロジェクトで使えて user が見られるユーザー型のチケットのカスタムフィールド。
    def options(project, user = User.current)
      fields = project.all_issue_custom_fields.select do |field|
        field.field_format == 'user' && field.visible_by?(project, user)
      end
      [[l(:field_assigned_to), DEFAULT]] + fields.map { |field| [field.name, "cf_#{field.id}"] }
    end

    # 全体設定で選べる項目。担当者と、すべてのプロジェクトで使うユーザー型のチケットのカスタムフィールド。
    def global_options
      fields = IssueCustomField.where(field_format: 'user', is_for_all: true).sorted
      [[l(:field_assigned_to), DEFAULT]] + fields.map { |field| [field.name, "cf_#{field.id}"] }
    end

    # URL などで指定がないときに、表示中のプロジェクトで使う項目。
    def default_for(project, user = User.current)
      value = resolve(project).value
      options(project, user).rassoc(value) ? value : DEFAULT
    end

    def resolve(project)
      from_projects(project.self_and_ancestors) || resolve_global
    end

    # 自分の設定を外したときに使う項目（設定画面の「親の設定を使う」）。
    def resolve_parent(project)
      from_projects(project.ancestors) || resolve_global
    end

    # 全体設定の値。読めなければ担当者（origin は :default）。
    def resolve_global
      value = Setting.plugin_redmine_personal_kanban['row_field']
      return Resolution.new(DEFAULT, :default, nil) unless value.is_a?(String) && value.match?(FORMAT)

      Resolution.new(value, :global, nil)
    end

    # 設定画面に出す項目の名前。選べる項目（options）になければ、名前を出さずに「使えない項目」とする
    # （このプロジェクトで使えないか、設定する人に見えないフィールドの名前は出さない）。
    def caption(value, options)
      options.rassoc(value)&.first || l(:label_personal_kanban_row_field_unusable)
    end

    # 設定画面の「親の設定を使う」の説明。見られない祖先の名前は出さない。
    def source_text(resolution, options)
      field = caption(resolution.value, options)
      if resolution.origin == :project
        l(:text_personal_kanban_row_field_from_project, project: BoardSource.name_for(resolution.project), field: field)
      else
        l(:text_personal_kanban_row_field_from_source,
          source: l(:"label_personal_kanban_row_field_#{resolution.origin}"), field: field)
      end
    end

    # 全体設定の画面の選択肢。保存した項目が選べなくなっていたら（削除した、全体で使わなくしたなど）、
    # 黙って担当者に置き換わらないよう「使えない項目」として残す。
    def global_select_options
      value = resolve_global.value
      options = global_options
      options.rassoc(value) ? options : options + [[l(:label_personal_kanban_row_field_unusable), value]]
    end

    # 形の壊れた値（検証を通らずに入ったもの）は、設定がないものとして飛ばし、さらに上をたどる。
    def from_projects(scope)
      setting = PersonalKanbanProjectSetting.joins(:project).includes(:project)
                                            .where(project_id: scope.select(:id)).where.not(row_field: nil)
                                            .order('projects.lft DESC').to_a
                                            .find { |candidate| candidate.row_field.match?(FORMAT) }
      Resolution.new(setting.row_field, :project, setting.project) if setting
    end
    private_class_method :from_projects
  end
end
