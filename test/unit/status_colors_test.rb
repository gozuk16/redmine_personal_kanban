# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

class StatusColorsTest < ActiveSupport::TestCase
  fixtures :issue_statuses

  Status = Struct.new(:id, :is_closed) do
    alias_method :is_closed?, :is_closed
  end

  OPEN = RedminePersonalKanban::StatusColors::OPEN_COLORS
  CLOSED = RedminePersonalKanban::StatusColors::CLOSED_COLORS

  def resolve(statuses, settings = nil)
    RedminePersonalKanban::StatusColors.resolve(statuses, settings)
  end

  def test_defaults_start_with_first_open_color
    statuses = [Status.new(1, false)]

    assert_equal({ 1 => OPEN[0] }, RedminePersonalKanban::StatusColors.defaults(statuses))
  end

  # 未完了と終了がどう混ざって並んでいても、それぞれの中の順で色の列から取る
  def test_defaults_follow_order_within_open_and_closed_statuses
    statuses = [Status.new(1, false), Status.new(5, true), Status.new(2, false), Status.new(6, true),
                Status.new(3, false)]

    assert_equal({ 1 => OPEN[0], 5 => CLOSED[0], 2 => OPEN[1], 6 => CLOSED[1], 3 => OPEN[2] }, resolve(statuses))
  end

  def test_defaults_repeat_when_statuses_outnumber_colors
    statuses = (1..(OPEN.size + 1)).map { |id| Status.new(id, false) } +
               (101..(100 + CLOSED.size + 1)).map { |id| Status.new(id, true) }

    colors = resolve(statuses)

    assert_equal OPEN[0], colors[OPEN.size + 1]
    assert_equal CLOSED[0], colors[100 + CLOSED.size + 1]
  end

  def test_default_colors_are_distinct_and_well_formed
    assert_equal OPEN.size + CLOSED.size, (OPEN + CLOSED).uniq.size
    (OPEN + CLOSED).each { |color| assert_match RedminePersonalKanban::StatusColors::FORMAT, color }
  end

  def test_configured_color_overrides_default
    statuses = [Status.new(1, false), Status.new(2, false)]

    assert_equal({ 1 => OPEN[0], 2 => '#3366Cc' }, resolve(statuses, { '2' => '#3366Cc' }))
  end

  # 全体設定はサーバー側で検証していない。この形でない値は使わず、既定の色にする
  def test_malformed_configured_color_falls_back_to_default
    statuses = [Status.new(1, false)]

    ['red; background: url(x)', "#3366cc\n", '#fff', '', nil, 1].each do |color|
      assert_equal({ 1 => OPEN[0] }, resolve(statuses, { '1' => color }), "color: #{color.inspect}")
    end
  end

  def test_configured_colors_that_are_not_a_hash_are_ignored
    statuses = [Status.new(1, false)]

    assert_equal({ 1 => OPEN[0] }, resolve(statuses, ['#3366cc']))
    assert_equal({ 1 => OPEN[0] }, resolve(statuses, ''))
  end

  # Redmine の既定のデータの順（New, Assigned, Resolved, Feedback, Closed, Rejected）
  def test_issue_status_fixtures_get_one_color_each
    statuses = IssueStatus.sorted.to_a

    colors = resolve(statuses)

    assert_equal statuses.size, colors.values.uniq.size
    assert_equal OPEN[0], colors[1]
    assert_equal OPEN[1], colors[2]
    assert_equal CLOSED[0], colors[5]
  end
end
