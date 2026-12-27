# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# カードのラベルの設定（設計メモ 4.34）。全体設定の値は検証されずに保存されるので、壊れた値も渡して確かめる。
class LabelsTest < ActiveSupport::TestCase
  fixtures :custom_fields, :trackers

  def teardown
    Setting.clear_cache
  end

  def labels
    RedminePersonalKanban::Labels
  end

  def label_field(name, multiple: true)
    IssueCustomField.create!(name: name, field_format: 'enumeration', multiple: multiple, is_for_all: true)
  end

  def configure(**settings)
    Setting.plugin_redmine_personal_kanban = settings.stringify_keys
  end

  def test_no_fields_without_setting
    label_field('分類')

    [{}, { label_field_ids: nil }, { label_field_ids: [''] }, { label_field_ids: 'x' }].each do |settings|
      configure(**settings)

      assert_empty labels.fields
    end
  end

  # 並びは、設定した順ではなくカスタムフィールドの順。消えた ID と、ラベルにできないフィールドは飛ばす
  def test_fields_are_in_custom_field_order_and_unusable_ones_are_skipped
    first = label_field('分類')
    second = label_field('部署')
    single = label_field('単一', multiple: false)
    deleted = label_field('消した')
    list = IssueCustomField.find(1) # リスト形式
    configure(label_field_ids: ['', second.id, first.id, single.id, deleted.id, list.id, 'x', nil].map(&:to_s))
    deleted.destroy

    assert_equal [first, second], labels.fields
  end

  # 選んだ後で「複数選択」を外したフィールドは、設定の保存で色が消えないよう、設定画面には残す
  def test_selectable_fields_keep_selected_single_value_field
    multiple = label_field('分類')
    single = label_field('単一', multiple: false)

    configure
    assert_equal [multiple], labels.selectable_fields

    configure(label_field_ids: [single.id.to_s])
    assert_equal [multiple, single], labels.selectable_fields
  end

  def test_color_is_used_only_in_valid_format
    field = label_field('分類')
    value = field.enumerations.create!(name: '急ぎ')

    { '#c02020' => '#c02020', '#C02020' => '#C02020', '' => '#e0e0e0', 'red' => '#e0e0e0', '#fff' => '#e0e0e0',
      "#c02020\n" => '#e0e0e0', '#c02020;x:y' => '#e0e0e0', ['#c02020'] => '#e0e0e0' }.each do |saved, color|
      configure(label_colors: { value.id.to_s => saved })

      assert_equal color, labels.label(value).color, saved.inspect
    end
    configure(label_colors: 'x')
    assert_equal '#e0e0e0', labels.label(value).color
    configure
    assert_equal '#e0e0e0', labels.label(value).color
  end

  def test_text_color_is_black_or_white_with_higher_contrast
    { '#000000' => '#fff', '#c02020' => '#fff', '#507aaa' => '#000', '#ffffff' => '#000', '#ffe066' => '#000',
      '#e0e0e0' => '#000', '#FFFFFF' => '#000' }.each do |background, text|
      assert_equal text, labels::Label.new('急ぎ', background).text_color, background
    end
  end

  # どの背景でも、文字とのコントラスト比が 4.5 以上（WCAG 2 の AA）
  def test_text_color_has_enough_contrast_on_any_background
    (0..255).step(15).to_a.repeated_permutation(3) do |rgb|
      label = labels::Label.new('急ぎ', "##{rgb.map { |value| value.to_s(16).rjust(2, '0') }.join}")
      text = label.text_color == '#000' ? 0.0 : 1.0
      dark, light = [luminance(rgb), text].minmax

      assert_operator (light + 0.05) / (dark + 0.05), :>=, 4.5, label.color
    end
  end

  def luminance(rgb)
    rgb.map { |value| value / 255.0 }
       .map { |value| value <= 0.03928 ? value / 12.92 : ((value + 0.055) / 1.055)**2.4 }
       .zip([0.2126, 0.7152, 0.0722]).sum { |value, weight| value * weight }
  end
end
