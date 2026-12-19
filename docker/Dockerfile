# 開発・テスト用の Redmine イメージ。公式イメージに development / test グループの gem を足す。
ARG REDMINE_TAG=6.1.7
FROM redmine:${REDMINE_TAG}

RUN apt-get update \
 && apt-get install -y --no-install-recommends build-essential libpq-dev libyaml-dev git \
 && rm -rf /var/lib/apt/lists/*

# Redmine の Gemfile は config/database.yml を読んで DB アダプタの gem を選ぶ。
COPY database.yml config/database.yml
RUN bundle config unset without \
 && bundle install --jobs 4

COPY start.sh /usr/local/bin/pk-start
RUN chmod +x /usr/local/bin/pk-start
