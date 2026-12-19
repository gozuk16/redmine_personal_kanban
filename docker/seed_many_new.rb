# frozen_string_literal: true

# 状態が「新規」のチケットを足し、担当者（田中・鈴木・admin・グループ「カンバン班」）ごとに 10 件以上にする（開発環境専用）。
# 新規のチケットが多いときのボードの見え方を確かめるため。担当者なしも数件入れる。
#   docker compose exec -T redmine5 bin/rails runner plugins/redmine_personal_kanban/docker/seed_many_new.rb
#   docker compose exec -T redmine6 bin/rails runner plugins/redmine_personal_kanban/docker/seed_many_new.rb
#
# - 先に seed_demo.rb で pk-demo・pk-demo-child と田中・鈴木・グループ「カンバン班」を作っておく
# - 既存のチケットは変えず、消さない。同じプロジェクトに同じ題名のチケットがあれば足さないので、何度実行しても同じ件数のまま
#   （seed_demo.rb を実行し直すと、確認用プロジェクトのチケットごと消えるので、そのあとで実行し直す）

abort '開発環境（RAILS_ENV=development）でだけ実行できます' unless Rails.env.development?

parent = Project.find_by!(identifier: 'pk-demo')
child = Project.find_by!(identifier: 'pk-demo-child')
admin = User.find_by!(login: 'admin')
tanaka = User.find_by!(login: 'pk-tanaka')
suzuki = User.find_by!(login: 'pk-suzuki')
group = Group.find_by!(lastname: 'カンバン班')
trackers = Tracker.order(:position).to_a
priorities = IssuePriority.order(:position).to_a

# [プロジェクト, 担当者, 題名]。トラッカーと優先度は並びの順に巡らせてばらつかせる
rows = [
  [parent, tanaka, 'パスワード再設定のメールが届かない'],
  [parent, tanaka, '会員一覧にページ送りを入れる'],
  [parent, tanaka, '請求書の発行日を締め日に合わせる'],
  [parent, tanaka, 'エラー画面の文言をやさしくする'],
  [parent, tanaka, '検索結果の件数表示を直す'],
  [parent, suzuki, '売上集計の端数処理をそろえる'],
  [parent, suzuki, '通知の頻度を設定できるようにする'],
  [parent, suzuki, '問い合わせフォームの必須項目を見直す'],
  [parent, suzuki, 'ダッシュボードの読み込みが遅い'],
  [parent, admin, '本番のバックアップ手順を確認する'],
  [parent, admin, '利用規約の改定に合わせて画面を直す'],
  [parent, admin, 'アクセスログの保存期間を決める'],
  [parent, group, '電話対応のマニュアルを更新する'],
  [parent, group, '解約の問い合わせの返信テンプレートを作る'],
  [parent, nil, '新人向けの環境構築手順を書く'],
  [parent, nil, 'ログイン失敗が続いたときの扱いを決める'],
  [parent, nil, 'スマートフォンでの表示崩れを調べる'],
  [child, tanaka, '子: 一覧の並び替えにキーボードで操作できるようにする'],
  [child, tanaka, '子: 画像のアップロードで上限を超えたときの案内'],
  [child, suzuki, '子: 用語集に略語の項目を足す'],
  [child, suzuki, '子: 設定画面の説明文を見直す'],
  [child, admin, '子: 外部 API の認証方式を確認する'],
  [child, group, '子: 問い合わせの分類の一覧を作る'],
  [child, nil, '子: 担当者が決まっていない作業をまとめる'],
  [child, nil, '子: 古い連絡先の整理'],
  [child, tanaka, '子: 帳票の余白を直す'],
  # admin とグループを 10 件以上にする分
  [parent, admin, 'サーバーの証明書の期限を確認する'],
  [parent, admin, '権限ロールの見直しを進める'],
  [child, admin, '子: 管理画面の文言をそろえる'],
  [child, admin, '子: 監査ログの出力項目を決める'],
  [parent, group, '一次対応の振り分けルールを書く'],
  [parent, group, '休日の問い合わせの当番表を作る'],
  [parent, group, 'よくある質問の一覧を更新する'],
  [child, group, '子: 問い合わせの集計を月次にする'],
  [child, group, '子: 回答の文例を整理する'],
  [child, group, '子: 対応状況の共有会の議題を決める'],
  [parent, nil, '担当が決まっていない古い依頼を棚卸しする']
]

created = 0
rows.each.with_index do |(project, assignee, subject), index|
  next if Issue.exists?(project_id: project.id, subject: subject)

  tracker = trackers[index % trackers.size]
  tracker = project.trackers.first unless project.trackers.include?(tracker)
  Issue.create!(project: project, tracker: tracker, author: admin, subject: subject,
                priority: priorities[(index * 2) % priorities.size], assigned_to: assignee)
  created += 1
end

# 状態を指定しないので、トラッカーの既定のステータス（「新規」）になる
new_ids = trackers.map { |tracker| tracker.default_status.id }.uniq
scope = Issue.where(project_id: [parent.id, child.id], status_id: new_ids)
per = scope.group_by { |issue| issue.assigned_to&.name || '(担当者なし)' }.transform_values(&:size)
puts "担当者ごとの新規: #{per.inspect}"
puts "足したチケット: #{created} 件 / 既定のステータス #{IssueStatus.where(id: new_ids).pluck(:name).join('・')} のチケット" \
     "（pk-demo・pk-demo-child）: #{scope.count} 件"
