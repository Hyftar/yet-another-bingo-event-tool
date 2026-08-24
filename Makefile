.PHONY: setup
setup: deps assets create-db ## Initial project setup (deps + assets + database)

.PHONY: deps
deps: ## Install project dependencies
	mix deps.get

.PHONY: assets
assets: ## Install the tailwind/esbuild binaries and build the bundles
	mix assets.setup
	mix assets.build

.PHONY: boot-db
boot-db:
	@docker compose up db -d

.PHONY: stop-db
stop-db: ## Stop the dev database
	@echo "Stopping database..."
	@docker compose down db
	@echo "Database stopped!"

.PHONY: create-db
create-db: boot-db ## Create the local database
	@mix ecto.create
	@echo "Running migrations..."
	@mix ecto.migrate
	@echo "Running seeds..."
	@mix run priv/repo/seeds.exs

.PHONY: drop-db ## Drop the local database
drop-db: boot-db
	@echo "Dropping database..."
	@mix ecto.drop
	@echo "Database dropped!"

.PHONY: reset-db ## Reset the local database
reset-db: drop-db create-db

.PHONY: deploy
deploy:
	docker compose build
	docker stack deploy -c docker-compose.yml --resolve-image never yabet

.PHONY: start
start: start-server ## Boot the database and start dev server

.PHONY: migrate
migrate: boot-db ## Run the database migrations (after booting the database if necessary)
	mix ecto.migrate

.PHONY: start-server
start-server: ## Start the development server
	iex --sname yabet --cookie livebook_cookie -S mix phx.server

.PHONY: deploy-start
deploy-start: ## Migrate then boot the release (run inside the container)
	/app/bin/migrate
	exec /app/bin/yabet start

.PHONY: i18n-sync
i18n-sync: ## Extract and merge command combined for gettext
	mix gettext.extract
	mix gettext.merge priv/gettext --locale fr
	mix gettext.merge priv/gettext --locale en

.PHONY: test
test: ## Run tests
	MIX_ENV=test mix test

.PHONY: test-watch
test-watch: ## Run tests in watch mode
	MIX_ENV=test mix test.watch

.PHONY: format
format: ## Format code
	mix format
	mix credo --strict
	cd assets && npx eslint --fix .

.PHONY: check-for-warnings
check-for-warnings: ## Check for warnings in the codebase
	rm -rf _build/dev/lib/yabet/
	mix compile --warnings-as-errors
