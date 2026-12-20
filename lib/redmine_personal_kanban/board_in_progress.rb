# frozen_string_literal: true

module RedminePersonalKanban
  # ボード設定の、進行中チケットの枠と進行中とみなすステータス（設計メモ 4.20）。PersonalKanbanBoard に入れる。
  # 進行中チケットの枠（in_progress_lane_key）がボードの枠かどうかは、ほかの枠と一緒に PersonalKanbanBoard で確かめる。
  module BoardInProgress
    extend ActiveSupport::Concern

    included do
      validate :validate_in_progress_status_ids
    end

    # 進行中とみなすステータスの ID。値がない、または形が壊れていれば空（壊れていれば検証で無効にする）。
    def in_progress_status_ids
      ids = parsed_in_progress_status_ids
      status_ids?(ids) ? ids : []
    end

    def in_progress_status_ids=(value)
      self[:in_progress_status_ids] = value&.to_json
    end

    # 規則で置くときの枠。ボードを作ったときと置き直すときに使う（表示の置き場は resolve_lane）。
    # 進行中チケットの枠と完了チケットの枠が空なら、新規チケットの枠に置く。
    def rule_lane_key(closed:, in_progress:)
      key = if closed then closed_lane_key
            elsif in_progress then in_progress_lane_key
            end
      key.presence || default_lane_key
    end

    private

    def validate_in_progress_status_ids
      ids = parsed_in_progress_status_ids
      errors.add(:in_progress_status_ids, :invalid) unless ids.nil? || status_ids?(ids)
    end

    def status_ids?(value)
      value.is_a?(Array) && value.all?(Integer)
    end

    # 値がなければ nil、壊れていれば :invalid
    def parsed_in_progress_status_ids
      raw = self[:in_progress_status_ids]
      return nil if raw.nil?

      JSON.parse(raw)
    rescue JSON::ParserError
      :invalid
    end
  end
end
