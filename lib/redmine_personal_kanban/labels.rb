# frozen_string_literal: true

module RedminePersonalKanban
  # カードのラベルの設定（設計メモ 4.34）。ラベルは、チケットのカスタムフィールド（キー・バリューリスト、複数選択）の値。
  # 全体設定の label_field_ids（フィールドの ID の配列）と label_colors（値の ID → 色）を使う。
  # どちらもサーバーで検証せずに保存されるので、ここで形を確かめる。
  module Labels
    FIELD_FORMAT = 'enumeration'
    # 色を決めていない値の色。決め忘れに気付けるよう、自動の色は付けない。
    UNSET_COLOR = '#e0e0e0'

    # 札 1 枚。color は #rrggbb。
    Label = Struct.new(:name, :color) do
      def style
        "background-color: #{color}; color: #{text_color}"
      end

      # 札の要素の属性。長い名前は CSS で省くので、title で全体を出す。
      def html_options
        { class: 'personal-kanban-label', style: style, title: name }
      end

      # 黒と白のうち、背景とのコントラスト比（WCAG 2）が高いほう。
      def text_color
        1.05 / (luminance + 0.05) > (luminance + 0.05) / 0.05 ? '#fff' : '#000'
      end

      private

      def luminance
        red, green, blue = color.scan(/\h{2}/).map do |hex|
          value = hex.hex / 255.0
          value <= 0.03928 ? value / 12.92 : ((value + 0.055) / 1.055)**2.4
        end
        (0.2126 * red) + (0.7152 * green) + (0.0722 * blue)
      end
    end

    module_function

    # ラベルにするフィールド。カスタムフィールドの並び順。消えたフィールドや、使えない形のフィールドは飛ばす。
    def fields
      ids = selected_ids
      ids.empty? ? [] : enumeration_fields.where(id: ids, multiple: true).to_a
    end

    # 設定画面に出すフィールド。選んだ後で「複数選択」を外したものは、保存で色が消えないように残す。
    def selectable_fields
      enumeration_fields.where(multiple: true).or(enumeration_fields.where(id: selected_ids)).to_a
    end

    def selected_ids
      Array(settings['label_field_ids']).map(&:to_s).grep(/\A\d+\z/).map(&:to_i)
    end

    # 値（CustomFieldEnumeration）の札。
    def label(enumeration)
      Label.new(enumeration.name, configured_color(enumeration) || UNSET_COLOR)
    end

    def configured_color(enumeration)
      colors = settings['label_colors']
      color = colors[enumeration.id.to_s] if colors.is_a?(Hash)
      color if color.is_a?(String) && color.match?(StatusColors::FORMAT)
    end

    def settings
      Setting.plugin_redmine_personal_kanban
    end
    private_class_method :settings

    def enumeration_fields
      IssueCustomField.where(field_format: FIELD_FORMAT).sorted.preload(:enumerations)
    end
    private_class_method :enumeration_fields
  end
end
