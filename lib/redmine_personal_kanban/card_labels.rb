# frozen_string_literal: true

module RedminePersonalKanban
  # ボードのカードに出すラベル（設計メモ 4.34）。1 回の表示ごとに作り、チケットの値をまとめて読む。
  # 本体の issue.custom_field_value は、見えないフィールドの値も返すので使わない。
  class CardLabels
    # 値を読むときの IN 句の大きさ（表示件数の上限は 5,000 件）
    BATCH_SIZE = 1000

    attr_reader :fields

    def initialize(user, issues, batch_size: BATCH_SIZE)
      @user = user
      @fields = Labels.fields
      @values = @fields.empty? ? {} : read_values(issues.map(&:id), batch_size)
      @usable = {}
    end

    # チケットに付いているラベル（Labels::Label）。フィールドの順、その中は値の並び順。
    # 無効にした値も出す。空の値の行（全部外したときに残る）と、消えた値の ID は、当てはまる値がないので出ない。
    def for(issue)
      @fields.flat_map do |field|
        values = @values[[issue.id, field.id]]
        values && usable?(field, issue) ? labels_of(field).values_at(*(labels_of(field).keys & values)) : []
      end
    end

    # チケットに付いている値の ID（文字列）の配列。フィールドを使えないか、見る人に見えなければ nil。
    # 値がなければ空の配列。空の値や消えた値の ID も、そのまま入る。
    def value_ids(field, issue)
      @values.fetch([issue.id, field.id], []) if usable?(field, issue)
    end

    # カードの項目の行に出さない項目の名前（:cf_<ID>）
    def column_names
      @fields.map { |field| :"cf_#{field.id}" }
    end

    private

    # {[チケットの ID, フィールドの ID] => 値の ID（文字列）の配列}
    def read_values(issue_ids, batch_size)
      rows = issue_ids.each_slice(batch_size).flat_map do |slice|
        CustomValue.where(customized_type: 'Issue', customized_id: slice, custom_field_id: @fields.map(&:id))
                   .pluck(:customized_id, :custom_field_id, :value)
      end
      rows.each_with_object({}) { |(issue_id, field_id, value), values| (values[[issue_id, field_id]] ||= []) << value }
    end

    # {値の ID（文字列） => 札}。値の並び順。
    def labels_of(field)
      @labels ||= @fields.to_h { |f| [f.id, f.enumerations.to_h { |value| [value.id.to_s, Labels.label(value)] }] }
      @labels[field.id]
    end

    def usable?(field, issue)
      field.tracker_ids.include?(issue.tracker_id) && usable_in_project?(field, issue.project)
    end

    # プロジェクトでフィールドが使え、見る人に見えるか。
    def usable_in_project?(field, project)
      @usable.fetch([field.id, project.id]) do |key|
        @usable[key] = (field.is_for_all? || field.project_ids.include?(project.id)) &&
                       field.visible_by?(project, @user)
      end
    end
  end
end
