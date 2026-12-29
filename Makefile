# Where the stack runs, for the targets that act on the deployed app.
DEPLOY_CONTEXT ?= subcipher-server
export DEPLOY_CONTEXT
REMOTE = docker --context $(DEPLOY_CONTEXT)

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

.PHONY: create-admin
create-admin: ## Create the first admin of the deployed app, asking for a username and password
	@container=$$($(REMOTE) ps -q -f name=yabet_app -f status=running | head -n 1); \
	if [ -z "$$container" ]; then \
		echo "No running yabet_app container on $(DEPLOY_CONTEXT). Is the stack deployed?"; \
		exit 1; \
	fi; \
	printf "Username: "; read -r ADMIN_USERNAME; \
	trap 'stty echo' EXIT; stty -echo; \
	printf "Password (8 characters or more): "; read -r ADMIN_PASSWORD; echo; \
	export ADMIN_USERNAME ADMIN_PASSWORD; \
	$(REMOTE) exec -e ADMIN_USERNAME -e ADMIN_PASSWORD "$$container" /app/bin/yabet eval 'Yabet.Release.create_admin()'

.PHONY: start
start: start-server ## Boot the database and start dev server

.PHONY: migrate
migrate: boot-db ## Run the database migrations (after booting the database if necessary)
	mix ecto.migrate

.PHONY: start-server
start-server: ## Start the development server
	iex --sname yabet --cookie livebook_cookie -S mix phx.server

.PHONY: dispatch-day-summary
dispatch-day-summary: ## Post the daily standings now instead of waiting for the 00:00 cron
	@container=$$($(REMOTE) ps -q -f name=yabet_app -f status=running | head -n 1); \
	if [ -z "$$container" ]; then \
		echo "No running yabet_app container on $(DEPLOY_CONTEXT). Is the stack deployed?"; \
		exit 1; \
	fi; \
	$(REMOTE) exec "$$container" /app/bin/yabet rpc \
		'{:ok, job} = Oban.insert(Yabet.Workers.DaySummaryDispatchWorker.new(%{})); IO.puts("Enqueued DaySummaryDispatchWorker as job " <> to_string(job.id))'

.PHONY: dispatch-team-summary
dispatch-team-summary: ## Post a single team's daily standings now, picking the team from a prompt
	@container=$$($(REMOTE) ps -q -f name=yabet_app -f status=running | head -n 1); \
	if [ -z "$$container" ]; then \
		echo "No running yabet_app container on $(DEPLOY_CONTEXT). Is the stack deployed?"; \
		exit 1; \
	fi; \
	teams=$$($(REMOTE) exec "$$container" /app/bin/yabet rpc \
		'import Ecto.Query; Yabet.Repo.all(from(t in Yabet.Schemas.Team, order_by: t.team_name, select: {t.id, t.team_name, t.webhook_url})) |> Enum.each(fn {id, name, url} -> IO.puts(Enum.join([to_string(id), name, if(is_binary(url) and url != "", do: "yes", else: "no")], "\t")) end)'); \
	if [ -z "$$teams" ]; then \
		echo "No teams found."; \
		exit 1; \
	fi; \
	echo "Available teams:"; \
	echo "$$teams" | awk -F'\t' '{ line = sprintf("  %-6s %-32s %s", $$1, $$2, ($$3 == "yes" ? "" : "(no webhook)")); sub(/ +$$/, "", line); print line }'; \
	printf "Team id to dispatch for: "; \
	read -r choice; \
	entry=$$(echo "$$teams" | awk -F'\t' -v id="$$choice" '$$1 == id { print; exit }'); \
	if [ -z "$$entry" ]; then \
		echo "No team with id \"$$choice\"."; \
		exit 1; \
	fi; \
	if [ "$$(printf '%s' "$$entry" | cut -f3)" != "yes" ]; then \
		echo "That team has no webhook_url, so its summary has nowhere to go. Set one first."; \
		exit 1; \
	fi; \
	team_id=$$(printf '%s' "$$entry" | cut -f1); \
	echo "Dispatching the daily summary for $$(printf '%s' "$$entry" | cut -f2) ..."; \
	$(REMOTE) exec "$$container" /app/bin/yabet rpc \
		"{:ok, job} = Oban.insert(Yabet.Workers.DaySummaryWorker.new(%{team_id: $$team_id})); IO.puts(\"Enqueued DaySummaryWorker for team $$team_id as job \" <> to_string(job.id))"

.PHONY: import-items
import-items: ## Refresh the OSRS item list from the wiki on the deployed app. In dev, use `mix yabet.import_items`
	@container=$$($(REMOTE) ps -q -f name=yabet_app -f status=running | head -n 1); \
	if [ -z "$$container" ]; then \
		echo "No running yabet_app container on $(DEPLOY_CONTEXT). Is the stack deployed?"; \
		exit 1; \
	fi; \
	$(REMOTE) exec "$$container" /app/bin/yabet rpc 'Yabet.Release.import_items()'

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
