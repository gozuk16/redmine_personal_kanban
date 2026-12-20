# frozen_string_literal: true

module RedminePersonalKanban
  # カードの項目（設計メモ 4.14）。保存済みクエリの表示項目ではなく、プロジェクトごとの設定で決める。
  # たどる順: 表示中のプロジェクト → 祖先（近い順）→ 全体設定 → 本体の「チケットの一覧で表示する項目」。
  module CardColumns
    extend Redmine::I18n

    # カードに常に出す項目。設定では選ばせない。
    FIXED = %i[id subject status].freeze
    # カードのフッターに常に出す項目（設計メモ 4.18）。設定では選べるが、項目の行には出さない。
    FOOTER = %i[project tracker priority assigned_to].freeze
    GLOBAL_CUSTOM = 'custom'

    # names: 項目名（文字列）の配列。nil なら本体の既定。origin: :project・:global・:core。
    # project: origin が :project のとき、設定を持つプロジェクト。
    Resolution = Struct.new(:names, :origin, :project)

    # 本体の表示項目選択（render_query_columns_selection）に渡すクエリ。
    # 左の一覧を選べる項目だけにし、右の一覧に names を順に入れる。
    class SelectionQuery < SimpleDelegator
      def initialize(project, names)
        @available = CardColumns.selectable(project)
        @selected = Array(names).filter_map { |name| @available.find { |column| column.name.to_s == name.to_s } }
        super(IssueQuery.new(project: project))
      end

      def available_inline_columns
        @available
      end

      def columns
        @selected
      end
      alias inline_columns columns
    end

    module_function

    def resolve(project)
      from_projects(project.self_and_ancestors) || resolve_global
    end

    # 自分の設定を外したときに使う項目（設定画面の「親の設定を使う」）。
    def resolve_parent(project)
      from_projects(project.ancestors) || resolve_global
    end

    # プロジェクトの設定がないときに使う項目（全体設定か、本体の既定）。
    def resolve_global
      settings = Setting.plugin_redmine_personal_kanban
      names = settings['card_columns'] || []
      if settings['card_columns_mode'] == GLOBAL_CUSTOM && names.is_a?(Array)
        Resolution.new(names.map(&:to_s).compact_blank, :global, nil)
      else
        Resolution.new(nil, :core, nil)
      end
    end

    # 選べる項目（QueryColumn）。project が nil なら全体（すべてのカスタムフィールド）。
    def selectable(project)
      IssueQuery.new(project: project).available_inline_columns.reject { |column| FIXED.include?(column.name) }
    end

    # names を右の一覧に入れた、表示項目選択用のクエリ。names が nil なら本体の既定の項目。
    # 本体の IssueQuery#default_columns_names は、プロジェクトがないと「プロジェクト」を足す。
    # ボードには常にプロジェクトがあるので、全体設定の画面でも足さない。
    def selection_query(project, names)
      SelectionQuery.new(project, names || Setting.issue_list_default_columns)
    end

    # 項目名を、表示中のプロジェクトでの見出しにする（設定画面の説明）。使えない項目は飛ばす。
    def captions(project, names)
      selection_query(project, names).columns.map(&:caption)
    end

    # 設定画面の「親の設定を使う」の説明。どこの設定で、どの項目が出るか。見られない祖先の名前は出さない。
    def source_text(project, resolution)
      columns = captions(project, resolution.names).join(l(:label_personal_kanban_list_separator)).presence ||
                l(:label_none)
      if resolution.origin == :project
        l(:text_personal_kanban_card_columns_from_project,
          project: BoardSource.name_for(resolution.project), columns: columns)
      else
        l(:text_personal_kanban_card_columns_from_source,
          source: l(:"label_personal_kanban_card_columns_#{resolution.origin}"), columns: columns)
      end
    end

    # 選べる項目の名前だけを、順番を保って重複なく残す。
    def sanitize(names, project)
      allowed = selectable(project).map { |column| column.name.to_s }
      Array(names).map(&:to_s).uniq & allowed
    end

    # 形の壊れた値（検証を通らずに入ったもの）は、設定がないものとして飛ばし、さらに上をたどる。
    def from_projects(scope)
      setting = PersonalKanbanProjectSetting.joins(:project).includes(:project)
                                            .where(project_id: scope.select(:id))
                                            .where.not(card_columns: nil)
                                            .order('projects.lft DESC')
                                            .to_a.find(&:card_columns)
      Resolution.new(setting.card_columns, :project, setting.project) if setting
    end
    private_class_method :from_projects
  end
end
