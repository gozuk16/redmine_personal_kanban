# 開発用コマンド。docker が PATH にない非対話シェルでは、OrbStack に同梱の docker を使う。
DOCKER  ?= $(shell command -v docker 2>/dev/null || echo /Applications/OrbStack.app/Contents/MacOS/xbin/docker)
SHELL   := /bin/bash
COMPOSE := $(DOCKER) compose
PLUGIN  := redmine_personal_kanban
# テストDBは毎回作り直す。テストの実行でスキーマが読み込み直され、プラグインのマイグレーションの記録が消えるため。
RUN_TEST = $(COMPOSE) run --rm -e RAILS_ENV=test $(1) bash -c '\
	bin/rails db:drop db:create db:migrate redmine:plugins:migrate >/dev/null && \
	bin/rails redmine:plugins:test NAME=$(PLUGIN)'

.PHONY: help build up down logs ps test test-r5 test-r6 lint console-r5 console-r6 clean-db

help: ## コマンドの一覧
	@grep -E '^[a-zA-Z0-9_-]+:.*## ' $(MAKEFILE_LIST) | awk 'BEGIN{FS=":.*## "}{printf "  %-12s %s\n", $$1, $$2}'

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

test: test-r5 test-r6 ## プラグインのテストを 5.1 と 6.x の両方で実行する（5.1 が失敗しても 6.x を見るなら make -k test）

test-r5: ## Redmine 5.1 でテストを実行する
	$(call RUN_TEST,redmine5)

test-r6: ## Redmine 6.x でテストを実行する
	$(call RUN_TEST,redmine6)

lint: ## RuboCop を実行する（Redmine 6.x のイメージの RuboCop を使う）
	$(COMPOSE) run --rm --no-deps redmine6 bash -c 'cd plugins/$(PLUGIN) && bundle exec --gemfile=/usr/src/redmine/Gemfile rubocop --ignore-parent-exclusion'

console-r5: ## Redmine 5.1 の Rails コンソール
	$(COMPOSE) exec redmine5 bin/rails console

console-r6: ## Redmine 6.x の Rails コンソール
	$(COMPOSE) exec redmine6 bin/rails console

clean-db: ## コンテナと DB のデータを消す（確認あり）
	@read -p "DB のデータを消します。よろしいですか [y/N] " ans; \
	if [ "$$ans" = y ]; then $(COMPOSE) down -v; else echo "中止しました"; fi
