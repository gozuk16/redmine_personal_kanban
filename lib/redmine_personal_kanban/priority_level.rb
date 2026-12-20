# frozen_string_literal: true

module RedminePersonalKanban
  # カードのフッターに出す優先度のアイコンの段階（設計メモ 4.18）。
  # 優先度は管理画面で追加・削除・並べ替え・既定の変更ができるので、優先度の名前や ID ではなく、本体が並び順と
  # 既定から付ける position_name（IssuePriority.compute_position_names）で決める。
  # 既定の優先度がなければ本体が真ん中を既定とみなし、優先度が1つなら default だけになる。
  # 名前が空か想定外なら nil（アイコンを出さない）。
  module PriorityLevel
    module_function

    # 無効にした優先度は nil。本体は有効な優先度の名前しか計算し直さないので、無効にする前の名前が残っているため。
    def for(priority)
      of(priority.position_name) if priority&.active?
    end

    # :low・:high・:highest か nil（通常）。
    def of(position_name)
      case position_name
      when 'lowest', /\Alow\d+\z/ then :low
      when /\Ahigh\d+\z/ then :high
      when 'highest' then :highest
      end
    end
  end
end
