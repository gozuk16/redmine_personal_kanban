# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# 優先度のアイコンの段階（設計メモ 4.18）。優先度は管理画面で追加・削除・並べ替え・既定の変更ができるので、
# 本体の IssuePriority.compute_position_names が付ける名前から決め、どの構成でも例外にしない。
class PriorityLevelTest < ActiveSupport::TestCase
  fixtures :enumerations

  def level(name)
    RedminePersonalKanban::PriorityLevel.of(name)
  end

  def test_names_from_core_are_mapped_to_levels
    assert_equal :low, level('lowest')
    assert_equal :low, level('low2')
    assert_equal :low, level('low10')
    assert_nil level('default')
    assert_equal :high, level('high2')
    assert_equal :high, level('high12')
    assert_equal :highest, level('highest')
  end

  # 名前がない（無効にした優先度や、計算の前の優先度）か、想定外の名前ならアイコンを出さない
  def test_blank_or_unknown_names_have_no_level
    [nil, '', 'low', 'high', 'lowx', 'high2x', 'Highest', ' highest', 1].each do |name|
      assert_nil level(name), name.inspect
    end
  end

  # --- 本体の計算で付く名前から、優先度の構成ごとの段階 ---

  def priorities
    IssuePriority.active.order(:position).to_a
  end

  def levels
    IssuePriority.compute_position_names
    priorities.map { |priority| level(priority.reload.position_name) }
  end

  # フィクスチャ: Low, Normal（既定）, High, Urgent, Immediate
  def test_fixture_priorities
    assert_equal [:low, nil, :high, :high, :highest], levels
  end

  # 既定の優先度がなければ、本体は真ん中を既定とみなす
  def test_without_default_priority
    IssuePriority.update_all(is_default: false)

    assert_equal [:low, :low, nil, :high, :highest], levels
  end

  def test_only_one_priority
    IssuePriority.where.not(id: 5).update_all(active: false)

    assert_equal [nil], levels
  end

  def test_default_is_highest
    IssuePriority.update_all(is_default: false)
    IssuePriority.find(8).update_column(:is_default, true)

    assert_equal [:low, :low, :low, :low, nil], levels
  end

  def test_default_is_lowest
    IssuePriority.update_all(is_default: false)
    IssuePriority.find(4).update_column(:is_default, true)

    assert_equal [nil, :high, :high, :high, :highest], levels
  end

  def test_two_priorities
    IssuePriority.where.not(id: [4, 5]).update_all(active: false)

    assert_equal [:low, nil], levels
  end

  # 無効にした優先度は計算し直されず、無効にする前の名前（ここでは highest）が残る。アイコンは出さない
  def test_inactive_priority_has_no_level_even_with_stale_name
    IssuePriority.find(8).update_column(:active, false)
    IssuePriority.compute_position_names

    assert_equal 'highest', IssuePriority.find(8).position_name
    assert_nil RedminePersonalKanban::PriorityLevel.for(IssuePriority.find(8))
    assert_equal :highest, RedminePersonalKanban::PriorityLevel.for(IssuePriority.find(7))
  end

  def test_priority_without_name_or_priority_itself_has_no_level
    assert_nil RedminePersonalKanban::PriorityLevel.for(IssuePriority.find(6).tap { |p| p.position_name = nil })
    assert_nil RedminePersonalKanban::PriorityLevel.for(nil)
  end
end
