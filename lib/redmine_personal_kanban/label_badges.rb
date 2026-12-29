# frozen_string_literal: true

module RedminePersonalKanban
  # ボード以外の画面（チケット一覧の列、詳細の属性欄など）の値を、カードと同じ札にする（設計メモ 4.36）。
  # ビューごとに 1 つ作り、ラベルの設定を 1 回だけ読む。値が見えるかと、どの行の値を出すかは、呼び出し元の本体が決める。
  class LabelBadges
    def initialize(view)
      @view = view
      @fields = Labels.fields.index_by(&:id)
    end

    def label_field?(field)
      @fields.key?(field.id)
    end

    # value_ids は値の ID（文字列）の配列。札は値の並び順に並べる。空の値と、消えた値の ID は出さない。札がなければ nil。
    def render(field, value_ids, issue)
      enumerations = @fields.fetch(field.id).enumerations.select { |value| value_ids.include?(value.id.to_s) }
      return if enumerations.empty?

      badges = enumerations.map { |value| badge(field, value, issue) }
      @view.tag.span(@view.safe_join(badges, ' '), class: 'personal-kanban-label-list')
    end

    private

    def badge(field, value, issue)
      label = Labels.label(value)
      @view.tag.span(field.url_pattern.present? ? link(field, value, issue) : label.name, **label.html_options)
    end

    # 「値に設定するリンクURL」のあるフィールドでは、本体が作るリンクを札の中に残す。
    def link(field, value, issue)
      field.format.formatted_value(@view, field, value.id.to_s, issue, true)
    end
  end
end
