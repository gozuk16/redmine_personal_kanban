# frozen_string_literal: true

# 確認用のデータを用意する（開発環境専用）。何度実行しても同じ状態になる。
#   docker compose exec -T redmine5 bin/rails runner plugins/redmine_personal_kanban/docker/seed_demo.rb
#   docker compose exec -T redmine6 bin/rails runner plugins/redmine_personal_kanban/docker/seed_demo.rb
#
# - 親 pk-demo「カンバン確認（親）」と子 pk-demo-child「カンバン確認（子）」（公開）
# - ユーザー pk-tanaka（田中）と pk-suzuki（鈴木）、グループ「カンバン班」。パスワードは demo12345
# - ユーザー型で複数値のカスタムフィールド「レビュアー」
# - 親のボード設定（全体設定のテンプレートから作る）と、確認用のチケット・並び順
# - ROOT のチケットを確かめる親・子・孫のチケット（r1 > r2 > r3。孫は子プロジェクト）
# - コメントのサイドバーを確かめるコメント（t3 に非公開を含む4件と変更履歴、t1 に1件）
# - admin の言語を日本語にし、グループへのチケットの割り当てを許可する
# 確認用プロジェクトのチケットとボード設定は、実行のたびに作り直す。

abort '開発環境（RAILS_ENV=development）でだけ実行できます' unless Rails.env.development?

def demo_project(identifier, name, parent = nil)
  project = Project.find_by(identifier: identifier) || Project.new(identifier: identifier)
  project.name = name
  project.is_public = true
  project.enabled_module_names = %w[issue_tracking personal_kanban]
  project.trackers = Tracker.all
  project.save!
  project.set_parent!(parent) if parent && project.parent_id != parent.id
  project
end

def demo_user(login, firstname, lastname)
  user = User.find_by(login: login) || User.new(login: login)
  user.firstname = firstname
  user.lastname = lastname
  user.mail = "#{login}@example.com"
  user.language = 'ja'
  user.password = user.password_confirmation = 'demo12345'
  user.status = User::STATUS_ACTIVE
  user.save!
  user
end

parent = demo_project('pk-demo', 'カンバン確認（親）')
child = demo_project('pk-demo-child', 'カンバン確認（子）', parent)
admin = User.find_by!(login: 'admin')
admin.update!(language: 'ja')
tanaka = demo_user('pk-tanaka', '太郎', '田中')
suzuki = demo_user('pk-suzuki', '花子', '鈴木')
group = Group.find_by(lastname: 'カンバン班') || Group.create!(lastname: 'カンバン班')
group.users = [tanaka]
Setting.issue_group_assignment = '1' # グループの行を確かめるため

# 権限: 開発者にボードの閲覧と自分の行の並べ替え、管理者にボード設定も
developer = Role.givable.order(:position).second || Role.givable.first
manager = Role.givable.order(:position).first
developer.add_permission!(:view_personal_kanban, :manage_own_personal_kanban)
manager.add_permission!(:view_personal_kanban, :manage_own_personal_kanban, :manage_others_personal_kanban,
                        :configure_personal_kanban)
[parent, child].each do |project|
  [[tanaka, developer], [suzuki, developer], [group, developer], [admin, manager]].each do |principal, role|
    member = Member.find_or_initialize_by(project: project, user_id: principal.id)
    member.role_ids = [role.id]
    member.save!
  end
end

reviewer = IssueCustomField.find_by(name: 'レビュアー') ||
           IssueCustomField.create!(name: 'レビュアー', field_format: 'user', multiple: true, is_for_all: true,
                                    trackers: Tracker.all)

# ボード設定と全体設定を初期状態に戻し、親のボードをテンプレートから作る
Setting.plugin_redmine_personal_kanban = { 'status_colors' => {}, 'default_template' => nil }
PersonalKanbanBoard.where(project_id: [parent.id, child.id]).destroy_all
board = I18n.with_locale(:ja) { PersonalKanbanBoard.build_for(parent) } # 枠の名前は日本語のテンプレートから
board.save!

# チケットを作り直す
Issue.where(project_id: [parent.id, child.id]).order(id: :desc).each(&:destroy)
closed_status = IssueStatus.where(is_closed: true).order(:position).first
today = Time.zone.now
issues = {}
[
  [:a1, parent, admin, 'ログイン画面の文言を直す'],
  [:a2, parent, admin, '月次レポートの集計を確認する'],
  [:t1, parent, tanaka, '請求書の PDF が崩れる'],
  [:t2, parent, tanaka, 'CSV 出力に部署名を足す'],
  [:t3, parent, tanaka, '検索の並び順を直す'],
  [:t4, parent, tanaka, 'リリース手順書を更新する', 2],
  [:t5, parent, tanaka, '古いログを消す', 20],
  [:s1, parent, suzuki, '通知メールの件名を変える'],
  [:s2, parent, suzuki, '権限の一覧を作る'],
  [:g1, parent, group, '問い合わせの一次対応'],
  [:u1, parent, nil, '誰か: テスト環境を作り直す'],
  [:c1, child, tanaka, '子: 画面の色を直す'],
  [:c2, child, tanaka, '子: API の仕様を確認する'],
  [:c3, child, suzuki, '子: 用語集を作る'],
  [:c4, child, nil, '子: 担当を決める'],
  [:r1, parent, admin, '請求の仕組みを新しくする（見積から入金の消し込みまでをまとめて見直す）'],
  [:r2, parent, tanaka, '請求書の画面を作る', nil, :r1],
  [:r3, child, suzuki, '子: 請求書の宛名の入力欄を足す', nil, :r2]
].each do |key, project, assignee, subject, closed_days_ago, parent_key|
  issue = Issue.new(project: project, tracker: project.trackers.first, author: admin, subject: subject,
                    assigned_to: assignee, priority: IssuePriority.default || IssuePriority.first)
  issue.parent_issue_id = issues[parent_key].id if parent_key
  issue.custom_field_values = { reviewer.id => [tanaka.id, suzuki.id].map(&:to_s) } if key == :s2
  issue.save!
  if closed_days_ago
    Issue.where(id: issue.id).update_all(status_id: closed_status.id, closed_on: today - closed_days_ago.days)
  end
  issues[key] = issue
end

# 田中の並び順: 「いまやってる」に t3 → t1、「次にやる」に c2 → t2
keys = board.lane_keys
[[tanaka, keys[1], %i[t3 t1]], [tanaka, keys[0], %i[c2 t2]]].each do |user, lane_key, order|
  order.each.with_index(1) do |key, position|
    PersonalKanbanPosition.create!(board_project_id: parent.id, user_id: user.id, issue_id: issues[key].id,
                                   lane_key: lane_key, position: position)
  end
end

# コメントのサイドバーを確かめるコメント（設計メモ 4.12）。t3 に本文のあるコメント4件（非公開2件）と変更履歴だけの1件、
# t1 に1件。開発者は非公開のコメントを見られるので、田中には t3 の新しい3件（5・4・3番目）が出る。
[
  [:t3, admin, '再現手順を確認しました。一覧と検索結果の両方で起きます。', 30],
  [:t3, tanaka, nil, 26],
  [:t3, tanaka, "並び順のキーを作成日時に変えます。\n\n* 一覧\n* 検索結果", 20],
  [:t3, suzuki, '顧客名は伏せて共有してください。', 10, true],
  [:t3, tanaka, 'メモ: 来週のリリースに入れる', 2, true],
  [:t1, suzuki, 'PDF のフォントを確認してください。', 5]
].each do |key, user, notes, hours_ago, private_notes|
  journal = Journal.create!(journalized: issues[key], user: user, notes: notes.to_s, private_notes: private_notes || false,
                            created_on: today - hours_ago.hours)
  next if notes

  JournalDetail.create!(journal: journal, property: 'attr', prop_key: 'done_ratio', old_value: '0', value: '30')
end

puts "親: #{parent.identifier}（id #{parent.id}）/ 子: #{child.identifier}（id #{child.id}）"
puts "ボード: #{PersonalKanbanBoard.where(project_id: [parent.id, child.id]).pluck(:project_id).inspect}"
puts "チケット: #{Issue.where(project_id: [parent.id, child.id]).count} 件 / 位置: " \
     "#{PersonalKanbanPosition.where(board_project_id: parent.id).count} 件"
