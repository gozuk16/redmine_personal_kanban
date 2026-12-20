#!/usr/bin/env bash
# MySQL の Redmine 5.1.13 を production・unicorn で起動する。DB の準備、初期データ、管理者の設定をしてから起動する。
set -euo pipefail
cd /usr/src/redmine
export RAILS_ENV=production

[ -f config/initializers/secret_token.rb ] || bin/rake generate_secret_token
bin/rake db:create db:migrate redmine:plugins:migrate
if bin/rails runner 'exit(Tracker.exists? ? 0 : 1)'; then
  echo "初期データは投入済み"
else
  REDMINE_LANG=ja bin/rake redmine:load_default_data
fi

# 開発用の管理者: admin / admin1234（docker/start.sh と同じ）。
bin/rails runner '
  u = User.find_by!(login: "admin")
  u.password = u.password_confirmation = "admin1234"
  u.must_change_passwd = false
  u.save!
'

rm -f tmp/pids/unicorn.pid
exec bundle exec unicorn_rails -E production -l 0.0.0.0:3000
