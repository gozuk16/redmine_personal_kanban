# frozen_string_literal: true

module PersonalKanbanHelper
  # カードに常に出す項目。表示項目で選ばれていても、ほかの項目と並べて出さない。
  CARD_FIXED_COLUMNS = %i[id subject status].freeze

  def personal_kanban_card_columns(query)
    query.inline_columns.reject { |column| CARD_FIXED_COLUMNS.include?(column.name) }
  end

  def personal_kanban_row_name(principal)
    principal ? principal.name : l(:label_personal_kanban_unassigned)
  end

  # 6.x はアイコンを SVG のスプライトで描く。5.1 には sprite_icon がないので文字だけにする。
  def personal_kanban_icon(icon, label = nil, **)
    respond_to?(:sprite_icon) ? sprite_icon(icon, label, **) : label.to_s
  end
end
