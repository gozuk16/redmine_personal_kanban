# 開発用コマンド。docker が PATH にない非対話シェルでは、OrbStack に同梱の docker を使う。
DOCKER  ?= $(shell command -v docker 2>/dev/null || echo /Applications/OrbStack.app/Contents/MacOS/xbin/docker)
SHELL   := /bin/bash
COMPOSE := $(DOCKER) compose
PLUGIN  := redmine_personal_kanban
# テストDBは毎回作り直す。テストの実行でスキーマが読み込み直され、プラグインのマイグレーションの記録が消えるため。
# 2つ目の引数で compose のコマンドを変えられる（MySQL の構成は profile を付けて呼ぶ）。
RUN_TEST = $(or $(2),$(COMPOSE)) run --rm -e RAILS_ENV=test $(1) bash -c '\
	bin/rails db:drop db:create db:migrate redmine:plugins:migrate >/dev/null && \
	bin/rails redmine:plugins:test NAME=$(PLUGIN)'

.PHONY: help build up down logs ps test test-r5 test-r6 test-js test-mysql test-r513-mysql test-r6-mysql up-mysql down-mysql logs-mysql lint console-r5 console-r6 clean-db

help: ## コマンドの一覧
	@grep -E '^[a-zA-Z0-9_-]+:.*## ' $(MAKEFILE_LIST) | awk 'BEGIN{FS=":.*## "}{printf "  %-16s %s\n", $$1, $$2}'

build: ## 開発用イメージを作る（Redmine 5.1 と 6.x）
	$(COMPOSE) build

up: ## Redmine 5.1（http://localhost:3051）と 6.x（http://127.0.0.1:3061）を起動する
	$(COMPOSE) up -d --build

down: ## コンテナを止める（DB のデータは残す）
	$(COMPOSE) down

logs: ## ログを表示する
	$(COMPOSE) logs -f --tail=100

ps: ## コンテナの状態を表示する
	$(COMPOSE) ps

test: test-r5 test-r6 test-js ## プラグインのテストを 5.1 と 6.x の両方で実行し、JS のテストも実行する（5.1 が失敗しても続けるなら make -k test）

test-r5: ## Redmine 5.1 でテストを実行する
	$(call RUN_TEST,redmine5)

test-r6: ## Redmine 6.x でテストを実行する
	$(call RUN_TEST,redmine6)

test-js: ## JS のテスト（DOM に触れない部分）を Node（18 以上）の node --test で実行する
	node --test test/javascript/*_test.js

# MySQL で確かめる構成（docker-compose.yml の profile mysql）。PostgreSQL のコンテナとデータには触れない。
COMPOSE_MYSQL := $(COMPOSE) --profile mysql

test-mysql: test-r513-mysql test-r6-mysql ## プラグインのテストを MySQL 8.0 で実行する（Redmine 5.1.13 と 6.x）

test-r513-mysql: ## MySQL 8.0 + Redmine 5.1.13（Ruby 3.0.2）でテストを実行する
	$(COMPOSE_MYSQL) build redmine513-mysql
	$(call RUN_TEST,redmine513-mysql,$(COMPOSE_MYSQL))

test-r6-mysql: ## MySQL 8.0 + Redmine 6.x でテストを実行する
	$(COMPOSE_MYSQL) build redmine6-mysql
	$(call RUN_TEST,redmine6-mysql,$(COMPOSE_MYSQL))

up-mysql: ## MySQL 8.0 + Redmine 5.1.13 を production・unicorn で起動する（http://127.0.0.1:3513）
	$(COMPOSE_MYSQL) up -d --build mysql redmine513-mysql

down-mysql: ## MySQL の構成のコンテナを止める（コンテナは削除せず、MySQL のデータも残す）
	$(COMPOSE_MYSQL) stop mysql redmine513-mysql

logs-mysql: ## MySQL の構成の Redmine 5.1.13 のログを表示する
	$(COMPOSE_MYSQL) logs -f --tail=200 redmine513-mysql

lint: ## RuboCop を実行する（Redmine 6.x のイメージの RuboCop を使う）
	$(COMPOSE) run --rm --no-deps redmine6 bash -c 'cd plugins/$(PLUGIN) && bundle exec --gemfile=/usr/src/redmine/Gemfile rubocop --ignore-parent-exclusion'

console-r5: ## Redmine 5.1 の Rails コンソール
	$(COMPOSE) exec redmine5 bin/rails console

console-r6: ## Redmine 6.x の Rails コンソール
	$(COMPOSE) exec redmine6 bin/rails console

clean-db: ## コンテナと DB のデータを消す（確認あり）
	@read -p "DB のデータを消します。よろしいですか [y/N] " ans; \
	if [ "$$ans" = y ]; then $(COMPOSE) down -v; else echo "中止しました"; fi
