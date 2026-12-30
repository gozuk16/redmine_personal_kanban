# frozen_string_literal: true

module RedminePersonalKanban
  # ラベルの付け外しを、チケット 1 枚ずつ保存する（設計メモ 4.34）。
  # 本体は、変える権限のない値を黙って捨てて save を true にするので、保存の前に変えられるかを確かめる。
  class LabelSaver
    # status は :changed・:unchanged・:failed。reason は :failed のときの理由の文。
    Result = Struct.new(:status, :reason)

    # ほかの人の保存とぶつかった、または待ちきれなかった。もう一度押せば保存できる見込みがある。
    CONFLICTS = [ActiveRecord::StaleObjectError, ActiveRecord::Deadlocked, ActiveRecord::LockWaitTimeout].freeze

    # フィールドの値を変えられない理由（文言のキーの末尾）。変えられるなら nil。
    # 見えないフィールドは、使えないフィールドと同じ理由にする（あることが分からないように）。
    def self.obstacle(issue, field, user)
      return :unusable unless usable?(issue, field, user)
      return :project_closed if issue.project.closed?
      return :not_editable unless issue.attributes_editable?(user)

      :read_only unless issue.editable_custom_fields(user).include?(field)
    end

    def self.usable?(issue, field, user)
      issue.visible_custom_field_values(user).any? { |value| value.custom_field_id == field.id }
    end

    # project があれば、その配下のチケットだけを変える（ボード）。nil なら、見えるチケットをどれでも変える（チケット一覧など）。
    def initialize(user:, project:, field:, change:)
      @user = user
      @field = field
      @change = change
      @known_ids = field.enumerations.map(&:id)
      @project_ids = project&.self_and_descendants&.pluck(:id)
    end

    # 行をロックしてから読むので、同時に編集されても、ほかの人が付けたラベルは消えない。ロックは、トランザクションの
    # 最初の読み取りにする。MySQL（REPEATABLE READ）では、先にほかの読み取りをすると、待つ前の値が見えるため。
    def save(issue_id)
      Issue.transaction do
        issue = Issue.lock.find_by(id: issue_id)
        Issue.connection.clear_query_cache # 前のチケットの保存で読んだ、待つ前の値を使わない
        change(issue)
      end
    rescue *CONFLICTS
      failed(:conflict)
    end

    private

    def change(issue)
      # ないチケット、見えないチケット、表示中のプロジェクトの外のチケットを、同じ理由にする
      return failed(@project_ids ? :issue_not_found : :issue_not_visible) unless issue && in_scope?(issue)
      return failed(:unusable) unless self.class.usable?(issue, @field, @user)

      current = value_ids(issue)
      wanted = @change.apply_to(current)
      # 5.1 の本体は、変わらなくても save で更新日時を変えるので、保存しない
      return Result.new(:unchanged) if wanted.sort == current.sort

      obstacle = self.class.obstacle(issue, @field, @user)
      obstacle ? failed(obstacle) : save_values(issue, wanted)
    end

    def in_scope?(issue)
      (@project_ids.nil? || @project_ids.include?(issue.project_id)) && issue.visible?(@user)
    end

    # 付いている値。空の値と、消えた値の ID は除く。
    def value_ids(issue)
      Array(issue.custom_field_value(@field)).map(&:to_i) & @known_ids
    end

    def save_values(issue, ids)
      issue.init_journal(@user)
      # 全部外すときは、本体の編集画面と同じく空の値を送る
      values = ids.empty? ? [''] : ids.map(&:to_s)
      issue.send(:safe_attributes=, { 'custom_field_values' => { @field.id.to_s => values } }, @user)
      return Result.new(:changed) if issue.save

      Result.new(:failed, issue.errors.full_messages.join(', '))
    end

    def failed(reason)
      Result.new(:failed, I18n.t(:"error_personal_kanban_labels_#{reason}"))
    end
  end
end
