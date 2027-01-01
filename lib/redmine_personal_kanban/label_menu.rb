# frozen_string_literal: true

module RedminePersonalKanban
  # カードのメニューとチケット一覧のメニューの「ラベル」、詳細の属性欄のボタンのメニュー（設計メモ 4.34・4.36）。選んだカード（チケット）の今の値から、フィールドごとに出す値を決める。
  # 並べ替えの項目（CardMenu）と違い、行や枠をまたいだ選択と、並べ替えられない行でも出す。
  # 保存するときに API がもう一度すべてを確かめるので、ここでは出してよいかだけを見る。
  class LabelMenu
    # state は aria-checked の値: true（全部に付いている）・mixed（一部だけ）・false（付いていない）
    Item = Struct.new(:id, :label, :state, :active)

    attr_reader :issue_ids, :groups

    # 出してよければ LabelMenu、だめなら nil。params は、一覧やボードの form が添える値（personal_kanban[...]）。
    # labels は、personal_kanban_label_menu.js がラベルを変えられるとき（部品を読めて、保存中でない）に書く印。
    # project_id はボードの form だけにある。なければ、チケット一覧など、ボード以外の画面（設計メモ 4.36）。
    def self.build(params, issues, user)
      return unless params.is_a?(ActionController::Parameters) && params[:labels] == '1'

      on_board = params.key?(:project_id)
      return if on_board && !board?(params[:project_id], user)

      menu = new(issues, user, on_board: on_board)
      menu if menu.groups.any?
    end

    def self.board?(project_id, user)
      project = CardMenu.viewable_project(project_id, user)
      project.present? && PersonalKanbanBoard.for_project(project).present?
    end
    private_class_method :board?

    # groups は [[フィールド, [Item, ...]], ...]
    def initialize(issues, user, on_board:)
      @on_board = on_board
      @issue_ids = issues.map(&:id)
      @card_labels = CardLabels.new(user, issues)
      changeable = @card_labels.fields.select do |field|
        issues.any? { |issue| LabelSaver.obstacle(issue, field, user).nil? }
      end
      @groups = changeable.map { |field| [field, items(field, issues)] }.reject { |_, items| items.empty? }
    end

    # フィールドの値（Item の配列）。変えられないフィールドなら nil
    def items_of(field)
      groups.assoc(field)&.last
    end

    def on_board?
      @on_board
    end

    # ラベルにするフィールドが 1 つなら、どのフィールドかを書かなくても分かる
    def single_field?
      @card_labels.fields.one?
    end

    private

    # フィールドを使えないカードは、付いているかどうかに数えない。
    # 無効にした値は新しく付けられないので、どれかに付いているときだけ出す。
    def items(field, issues)
      values = issues.filter_map { |issue| @card_labels.value_ids(field, issue) }
      field.enumerations.filter_map do |enumeration|
        state = state(enumeration.id.to_s, values)
        next if state == 'false' && !enumeration.active?

        Item.new(enumeration.id, Labels.label(enumeration), state, enumeration.active?)
      end
    end

    def state(id, values)
      return 'false' if values.none? { |ids| ids.include?(id) }

      values.all? { |ids| ids.include?(id) } ? 'true' : 'mixed'
    end
  end
end
