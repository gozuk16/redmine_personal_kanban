#!/usr/bin/env bash
# 開発用 Redmine の起動スクリプト。DB の準備、初期データの投入、管理者の設定をしてからサーバーを起動する。
set -euo pipefail
cd /usr/src/redmine

bin/rails db:create db:migrate redmine:plugins:migrate

if bin/rails runner 'exit(Tracker.exists? ? 0 : 1)'; then
  echo "初期データは投入済み"
else
  REDMINE_LANG=ja bin/rails redmine:load_default_data
fi

# 開発用の管理者: admin / admin1234（初回ログイン時のパスワード変更を求めない）。
# 起動のたびにこのパスワードに戻す。画面で変えたパスワードは次の起動で元に戻る。
bin/rails runner '
  u = User.find_by!(login: "admin")
  u.password = u.password_confirmation = "admin1234"
  u.must_change_passwd = false
  u.save!
'

rm -f tmp/pids/server.pid
exec bin/rails server -b 0.0.0.0 -p 3000
