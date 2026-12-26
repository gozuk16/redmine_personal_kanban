# frozen_string_literal: true

module RedminePersonalKanban
  # 設定画面のフォームの値を、ボード設定に反映する（保存はしない）。
  # 列数を変えたときは、各段の右端で枠を増減する。消えた枠を指していた新規チケットの枠は先頭の枠に、
  # 進行中チケットの枠と完了チケットの枠は「新規チケットの枠と同じ」に戻す。
  class BoardForm
    KEY_FORMAT = /\A\h{8}\z/
    SCALARS = (%w[closed_range_mode closed_range_days week_start default_query_id show_root_issue
                  group_family] +
               BoardSortOrders::ATTRIBUTES.map(&:to_s)).freeze

    def self.apply(board, attrs)
      new(board, attrs).apply
    end

    def initialize(board, attrs)
      @board = board
      @attrs = attrs
    end

    def apply
      columns = @attrs['columns_count'].to_i
      @board.columns_count = columns
      @board.lanes = reshape(posted_lanes, columns)
      apply_lane_roles
      apply_in_progress_status_ids
      @board.assign_attributes(scalars)
      @board
    end

    private

    def apply_lane_roles
      @board.default_lane_key = existing_lane(@attrs['default_lane_key']) || @board.lane_keys.first
      @board.in_progress_lane_key = existing_lane(@attrs['in_progress_lane_key'])
      @board.closed_lane_key = existing_lane(@attrs['closed_lane_key'])
    end

    # 送られていなければ今の値を残す。チェックを全部外すと、画面は空の値だけを送る。
    def apply_in_progress_status_ids
      return unless @attrs.key?('in_progress_status_ids')

      @board.in_progress_status_ids = InProgress.normalize_status_ids(Array(@attrs['in_progress_status_ids']))
    end

    # 「今週」のときは日数を使わないので、空なら今の値を残す。
    def scalars
      values = @attrs.slice(*SCALARS)
      if values['closed_range_mode'] == 'this_week' && values['closed_range_days'].blank?
        values.delete('closed_range_days')
      end
      values
    end

    def existing_lane(key)
      key if @board.lane?(key)
    end

    # キーの形が正しくないか重複していれば、新しいキーを振る。
    def posted_lanes
      seen = []
      lanes = raw_lanes.map do |lane|
        key = lane['key'].to_s
        key = nil if !key.match?(KEY_FORMAT) || seen.include?(key)
        seen << key
        { 'key' => key, 'name' => lane['name'].to_s.strip }
      end
      fill_missing_keys(lanes)
    end

    # lanes[0][key] のような番号付きの Hash でも、配列でも受ける。
    def raw_lanes
      raw = @attrs['lanes']
      raw = raw.sort_by { |index, _| index.to_i }.map(&:last) if raw.is_a?(Hash)
      Array(raw)
    end

    # 枠の数が列数の2倍に合わない値と、範囲外の列数は、そのまま検証で無効にする。
    def reshape(lanes, to)
      from = lanes.size / LaneGrid::ROWS
      range = PersonalKanbanBoard::COLUMNS_RANGE
      return lanes unless lanes.size.even? && range.cover?(from) && range.cover?(to)

      reshaped = LaneGrid.reshape(lanes, from: from, to: to) { { 'key' => nil, 'name' => Template.new_lane_name } }
      fill_missing_keys(reshaped)
    end

    def fill_missing_keys(lanes)
      taken = lanes.filter_map { |lane| lane['key'] }
      lanes.each { |lane| lane['key'] ||= BoardBuilder.generate_key(taken).tap { |key| taken << key } }
    end
  end
end
