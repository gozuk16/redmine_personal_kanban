# frozen_string_literal: true

module RedminePersonalKanban
  # 行のグループ（設計メモ 4.24）。ボード画面で、選んだグループのメンバーの行（とグループ自身の行）だけを残す。
  # 値は "none"（絞らない）かグループの ID。既定値のたどる順: 表示中のプロジェクト → 祖先 → 全体設定 → 絞らない。
  # 見つかったグループが使えなければ（消した、組み込みのグループなど）、さらにたどらずに絞らない。
  module RowGroup
    extend Redmine::I18n

    NONE = 'none'
    FORMAT = /\A(?:none|\d+)\z/

    # value: "none" かグループの ID。origin: :project・:global・:default。project: origin が :project のときのプロジェクト。
    Resolution = Struct.new(:value, :origin, :project)

    module_function

    # [[表示名, 値], ...]。「絞らない」と、組み込みのグループ（匿名ユーザー・非メンバー）を除く、見る人に見えるグループ。
    # 見えるかは本体の担当者の選択肢と同じ（Principal.visible。ロールの「表示できるユーザー」）。
    def options
      [[l(:label_personal_kanban_row_group_none), NONE]] +
        usable_groups.sorted.map { |group| [group.name, group.id.to_s] }
    end

    # 値が使えるグループなら、そのグループ。「絞らない」や使えない値（見えないグループを含む）なら nil。
    def find(value)
      return unless value.is_a?(String) && value.match?(/\A\d+\z/)

      usable_groups.find_by(id: value)
    end

    def usable_groups
      Group.givable.visible
    end

    # URL に指定がないときに、表示中のプロジェクトで使うグループ。絞らないなら nil。
    def default_for(project)
      find(resolve(project).value)
    end

    def resolve(project)
      from_projects(project.self_and_ancestors) || resolve_global
    end

    # 自分の設定を外したときに使う値（設定画面の「親の設定を使う」）。
    def resolve_parent(project)
      from_projects(project.ancestors) || resolve_global
    end

    def resolve_global
      value = Setting.plugin_redmine_personal_kanban['row_group']
      return Resolution.new(NONE, :default, nil) unless value.is_a?(String) && value.match?(FORMAT)

      Resolution.new(value, :global, nil)
    end

    # 値を選択肢として使えるか（「絞らない」か、使えるグループ）。
    def usable?(value)
      value == NONE || !find(value).nil?
    end

    # 設定画面に出す名前。使えないグループは「（使えないグループ）」とする。
    def caption(value)
      options.rassoc(value)&.first || l(:label_personal_kanban_row_group_unusable)
    end

    # 設定画面の「親の設定を使う」の説明。見られない祖先の名前は出さない。
    def source_text(resolution)
      group = caption(resolution.value)
      if resolution.origin == :project
        l(:text_personal_kanban_row_field_from_project, project: BoardSource.name_for(resolution.project), field: group)
      else
        l(:text_personal_kanban_row_field_from_source,
          source: l(:"label_personal_kanban_row_group_#{resolution.origin}"), field: group)
      end
    end

    # 全体設定の画面の選択肢。保存したグループが使えなくなっていたら、黙って置き換わらないよう残す。
    def global_select_options
      value = resolve_global.value
      usable?(value) ? options : options + [[l(:label_personal_kanban_row_group_unusable), value]]
    end

    # チケットを取ってくる段階（SQL）で絞る条件（PR 10）。絞らないなら nil。上限の件数を、絞った後の件数にするため。
    # 行の組み立て（BoardView）の絞り込みと同じ範囲を取る。複数の値を持つチケットのメンバーでない値の行は、BoardView で隠す。
    # 担当者の行: 担当者がメンバーかグループ自身（本体のフィルター「担当者のグループ」と同じ判定）。
    # カスタムフィールドの行: 値のどれかがメンバーの ID で、見る人がそのチケットでフィールドを見られること
    # （本体のカスタムフィールドのフィルターと同じく visibility_by_project_condition。トラッカーとプロジェクトで
    # 使えないフィールドの値も除く）。
    def issue_conditions(group, row_field, user)
      return unless group

      if row_field == RowField::DEFAULT
        ids = (group.user_ids + [group.id]).map { |id| Integer(id) }
        return "#{Issue.table_name}.assigned_to_id IN (#{ids.join(',')})"
      end

      field = IssueCustomField.find_by(id: row_field.to_s.delete_prefix('cf_'), field_format: 'user')
      field ? custom_field_conditions(field, group.user_ids, user) : '1=0'
    end

    # 値は文字列なので、ID も文字列にして比べる（CAST しないので、PostgreSQL と MySQL で同じに動く）。
    def custom_field_conditions(field, user_ids, user)
      return '1=0' if user_ids.empty?

      values = user_ids.map { |id| Issue.connection.quote(Integer(id).to_s) }.join(',')
      "EXISTS (SELECT 1 FROM #{CustomValue.table_name} cv WHERE cv.customized_type = 'Issue' " \
        "AND cv.customized_id = #{Issue.table_name}.id AND cv.custom_field_id = #{Integer(field.id)} " \
        "AND cv.value IN (#{values})) AND (#{field.visibility_by_project_condition(nil, user)})"
    end

    # 形の壊れた値（検証を通らずに入ったもの）は、設定がないものとして飛ばし、さらに上をたどる。
    def from_projects(scope)
      setting = PersonalKanbanProjectSetting.joins(:project).includes(:project)
                                            .where(project_id: scope.select(:id)).where.not(row_group: nil)
                                            .order('projects.lft DESC').to_a
                                            .find { |candidate| candidate.row_group.match?(FORMAT) }
      Resolution.new(setting.row_group, :project, setting.project) if setting
    end
    private_class_method :from_projects, :usable_groups, :custom_field_conditions
  end
end
