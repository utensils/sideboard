SHELL := /bin/bash

ENV_FILE := .env

# config/dev.exs and config/test.exs hardcode the server and credentials; only the
# database name varies per worktree. setup and teardown therefore cannot reach anything
# but a local Postgres, which is why there is no development-environment guard here.
ADMIN_URL := postgresql://postgres:postgres@localhost:5432/postgres

# Lowercase and reduce to [a-z0-9-]. Both a Postgres database name and a single DNS label
# have to survive this, and portless reads a dot as a subdomain boundary, so anything
# outside that set collapses to a hyphen rather than splitting the host.
#
# The subst is not cosmetic: git accepts an apostrophe in a branch name, which would
# otherwise close the quoted argument and hand the rest of the ref to the shell.
slugify = $(shell printf '%s' '$(subst ','\'',$(1))' | tr '[:upper:]' '[:lower:]' | sed -e 's/[^a-z0-9]\{1,\}/-/g' -e 's/^-\{1,\}//' -e 's/-\{1,\}$$//')

# The whole ref rather than its last segment. alice/1234-fix and bob/1234-fix share a leaf,
# and collapsing them onto one database and one hostname is the exact collision this file
# exists to prevent.
BRANCH_REF := $(shell git rev-parse --abbrev-ref HEAD 2>/dev/null)
NAME ?= $(BRANCH_REF)

# What the database is stamped with. Slugging is lossy by construction -- feature/foo and
# feature-foo both reduce to feature-foo -- and no reduction onto [a-z0-9-] avoids that.
# Rather than suffix every slash-bearing branch with a hash, keep the readable name and
# record the ref that claimed the database, so a collision is refused rather than silently
# shared. OWNER is the pre-slug value, which is what actually distinguishes the two.
OWNER ?= $(BRANCH_REF)

# The OTP app name, so sibling worktrees land on <branch>.sideboard.localhost instead of
# colliding on a bare <branch>.localhost with other projects' worktrees.
MIX_APP := $(shell sed -n 's/^[[:space:]]*app:[[:space:]]*:\([a-z0-9_]*\).*/\1/p' mix.exs 2>/dev/null | head -1)
APP ?= $(MIX_APP)

# override, because a command-line NAME= or APP= wins over a plain assignment and would
# otherwise reach a hostname, a database name and a psql argument unsanitized.
override NAME := $(call slugify,$(NAME))
override APP := $(or $(call slugify,$(APP)),sideboard)

# Unlike NAME this keeps slashes and dots, since those are exactly what distinguishes two
# refs that slugify alike. Quotes and backslashes go, so the value is safe to embed in the
# SQL string literal the stamp is written with.
override OWNER := $(shell printf '%s' '$(subst ','\'',$(OWNER))' | tr -d '"'"'"'"\\')

# Underscores rather than hyphens, so the names need no quoting in psql, Ecto or anywhere
# else they get typed. test.exs appends MIX_TEST_PARTITION to "sideboard_test", which is
# how the test database follows without touching test.exs.
DB_SUFFIX := _$(subst -,_,$(NAME))
DEV_DB := sideboard_dev$(DB_SUFFIX)
TEST_DB := sideboard_test$(DB_SUFFIX)

# Artifacts must come from a second origin (see SideboardWeb.UserContent). portless maps a
# name to one port, so run pins the app's port and aliases usercontent.<host> onto it;
# config/runtime.exs derives the same usercontent host from PORTLESS_URL.
HOST := $(NAME).$(APP)
USERCONTENT_HOST := usercontent.$(HOST)
SCHEME := https
APP_URL := $(SCHEME)://$(HOST).localhost

# Prefer the versions pinned in mise.toml; mise exec also loads .env through its [env]
# section. Without mise, whatever is on PATH is used and recipes source .env themselves.
MISE := $(shell command -v mise 2>/dev/null)
EXEC := $(if $(MISE),mise exec --,)

.DEFAULT_GOAL := help
.PHONY: help setup run teardown

help:
	@echo "Worktree targets (branch name -> $(NAME))"
	@echo
	@echo "  make setup      Point $(ENV_FILE) at $(DEV_DB) / $(TEST_DB), install, migrate, seed"
	@echo "  make run        Serve mix phx.server on $(APP_URL) via portless"
	@echo "  make teardown   Drop both databases, remove the routes and prune the hosts file"
	@echo
	@echo "Overrides: NAME=<slug> APP=<slug> SEED=skip FORCE=1"

# A read-only look at the stamp, used to fail before a long deps compile and to protect
# teardown. It is advisory only -- CLAIM_DB_OWNER is the actual gate, since only that one
# is atomic. A database with no stamp is unowned and gets adopted, so databases created
# before the stamp existed keep working.
DB_STAMP_PREFIX := sideboard-worktree:

define ASSERT_DB_OWNER
stamp="$$(psql '$(ADMIN_URL)' -tAc "select shobj_description(oid, 'pg_database') from pg_database where datname = '$(DEV_DB)'" 2>/dev/null || true)"; \
case "$$stamp" in \
  "") ;; \
  "$(DB_STAMP_PREFIX)$(OWNER)") ;; \
  "$(DB_STAMP_PREFIX)"*) \
    echo "$(1): $(DEV_DB) belongs to '$${stamp#$(DB_STAMP_PREFIX)}', but this worktree is '$(OWNER)'." >&2; \
    echo "    Both refs slugify to the same name. Pass a distinct one: $(1) NAME=my-worktree" >&2; \
    exit 1;; \
esac;
endef

# Reading the stamp and writing it have to be one step. Two colliding worktrees running
# setup at once would otherwise both see it unstamped, both migrate, and the later claim
# would silently take a database the other is already using. The advisory lock is held for
# the transaction, so the loser sees the winner's stamp instead of an empty one.
define CLAIM_DB_SQL
DO $$sb$$
DECLARE
  cur text;
  want text := '%s';
  target text := '%s';
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext('sideboard-worktree-claim:' || target));
  SELECT shobj_description(oid, 'pg_database') INTO cur FROM pg_database WHERE datname = target;
  IF cur IS NOT NULL AND cur <> want THEN
    RAISE EXCEPTION 'belongs to %%', substr(cur, length('$(DB_STAMP_PREFIX)') + 1);
  END IF;
  EXECUTE format('COMMENT ON DATABASE %%I IS %%L', target, want);
END
$$sb$$;
endef
export CLAIM_DB_SQL

define CLAIM_DB_OWNER
claim_sql="$$(printf "$$CLAIM_DB_SQL" '$(DB_STAMP_PREFIX)$(OWNER)' '$(DEV_DB)')"; \
if ! claim_err="$$(psql '$(ADMIN_URL)' -v ON_ERROR_STOP=1 -v VERBOSITY=terse -tAqc "$$claim_sql" 2>&1)"; then \
  echo "$(1): $(DEV_DB) $${claim_err##*ERROR:  }, but this worktree is '$(OWNER)'." >&2; \
  echo "    Both refs slugify to the same name. Pass a distinct one: $(1) NAME=my-worktree" >&2; \
  exit 1; \
fi;
endef

# The slug has to serve as a DNS label and, as "sideboard_test_<slug>", fit a 63-byte
# Postgres identifier. Truncating would silently reintroduce the collision the full ref
# was chosen to avoid, so refuse instead and let the caller pick a shorter NAME.
define REQUIRE_NAME
name='$(NAME)'; \
if [ -z "$$name" ] || [ "$$name" = "head" ]; then \
  echo "$(1): no usable branch name (detached HEAD?). Pass one: $(1) NAME=my-worktree" >&2; \
  exit 1; \
fi; \
if [ $${#name} -gt 48 ]; then \
  echo "$(1): slug '$$name' is $${#name} characters; '$(TEST_DB)' will not fit a 63-byte database name. Pass a shorter one: $(1) NAME=my-worktree" >&2; \
  exit 1; \
fi;
endef

define REQUIRE_PSQL
if ! command -v psql >/dev/null 2>&1; then \
  echo "$(1): psql not found. Install the Postgres client tools -- the database ownership check depends on it." >&2; \
  exit 1; \
fi;
endef

# Without mise nothing else loads .env, and a mix run against the shared sideboard_dev
# would be exactly the collision this file exists to prevent.
define LOAD_ENV
set -a; . './$(ENV_FILE)'; set +a;
endef

# Rewrites the two database variables in place and keeps every other line, so OAuth
# credentials carried over from the main worktree survive.
define SETUP_ENV_AWK
/^[ \t]*SIDEBOARD_DEV_DATABASE[ \t]*=/ { seen_dev = 1; print "SIDEBOARD_DEV_DATABASE=" dev; next }
/^[ \t]*MIX_TEST_PARTITION[ \t]*=/ { seen_test = 1; print "MIX_TEST_PARTITION=" suffix; next }
{ print }
END {
  if (!seen_dev) print "SIDEBOARD_DEV_DATABASE=" dev
  if (!seen_test) print "MIX_TEST_PARTITION=" suffix
}
endef
export SETUP_ENV_AWK

setup:
	@set -euo pipefail; \
	$(call REQUIRE_NAME,make setup) \
	if [ -n '$(MISE)' ]; then \
	  echo "==> Installing the toolchain pinned in mise.toml"; \
	  mise trust >/dev/null; \
	  mise install; \
	else \
	  echo "==> mise not found, using whatever erlang, elixir and node are on PATH"; \
	fi; \
	$(call REQUIRE_PSQL,make setup) \
	if ! psql '$(ADMIN_URL)' -tAc 'select 1' >/dev/null 2>&1; then \
	  echo "make setup: could not reach Postgres at $(ADMIN_URL). Is it running?" >&2; exit 1; \
	fi; \
	$(call ASSERT_DB_OWNER,make setup) \
	if [ ! -f '$(ENV_FILE)' ]; then \
	  main="$$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"; \
	  main="$${main:+$$(dirname "$$main")}"; \
	  if [ -n "$$main" ] && [ -f "$$main/$(ENV_FILE)" ] && [ "$$main" != "$$PWD" ]; then \
	    cp "$$main/$(ENV_FILE)" '$(ENV_FILE)'; \
	    echo "==> Seeded $(ENV_FILE) from the main worktree at $$main"; \
	  else \
	    : > '$(ENV_FILE)'; \
	  fi; \
	fi; \
	tmp="$$(mktemp)"; \
	trap 'rm -f "$$tmp"' EXIT; \
	cp '$(ENV_FILE)' '$(ENV_FILE).bak'; \
	awk -v dev='$(DEV_DB)' -v suffix='$(DB_SUFFIX)' "$$SETUP_ENV_AWK" '$(ENV_FILE)' > "$$tmp"; \
	cat "$$tmp" > '$(ENV_FILE)'; \
	echo "==> $(ENV_FILE) updated (backup at $(ENV_FILE).bak)"; \
	echo "      SIDEBOARD_DEV_DATABASE -> $(DEV_DB)"; \
	echo "      MIX_TEST_PARTITION     -> $(DB_SUFFIX) (tests use $(TEST_DB))"; \
	$(LOAD_ENV) \
	echo "==> Fetching dependencies"; \
	$(EXEC) mix deps.get; \
	echo "==> Creating $(DEV_DB)"; \
	$(EXEC) mix ecto.create --quiet; \
	$(call CLAIM_DB_OWNER,make setup) \
	echo "==> Migrating $(DEV_DB)"; \
	$(EXEC) mix ecto.migrate; \
	if [ "$${SEED:-}" = "skip" ]; then \
	  echo "==> Skipping seed (SEED=skip)"; \
	else \
	  echo "==> Seeding $(DEV_DB) (adds nothing if already seeded)"; \
	  $(EXEC) mix run priv/repo/seeds.exs; \
	fi; \
	echo "==> Installing asset tooling and editor packages"; \
	$(EXEC) mix assets.setup; \
	echo "==> Ready. 'make run' to serve on $(APP_URL)."; \
	echo "    Seeded login: dev@example.com / sideboard-dev"

teardown:
	@set -euo pipefail; \
	$(call REQUIRE_NAME,make teardown) \
	$(call REQUIRE_PSQL,make teardown) \
	if ! found="$$(psql '$(ADMIN_URL)' -tAc "select string_agg(datname, ' ') from pg_database where datname in ('$(DEV_DB)', '$(TEST_DB)')" 2>&1)"; then \
	  echo "make teardown: could not reach Postgres. $$found" >&2; exit 1; \
	fi; \
	if [ -z "$$found" ]; then \
	  echo "==> Neither $(DEV_DB) nor $(TEST_DB) exists, nothing to drop"; \
	else \
	  $(call ASSERT_DB_OWNER,make teardown) \
	  if [ "$${FORCE:-}" != "1" ]; then \
	    if [ ! -t 0 ]; then \
	      echo "make teardown: refusing to drop $$found without a terminal. Re-run with FORCE=1." >&2; exit 1; \
	    fi; \
	    read -r -p "Drop $$found and everything in them? [y/N] " reply; \
	    case "$$reply" in [yY]|[yY][eE][sS]) ;; *) echo "Aborted."; exit 1;; esac; \
	  fi; \
	  for db in $$found; do \
	    psql '$(ADMIN_URL)' -q -c "DROP DATABASE IF EXISTS \"$$db\" WITH (FORCE)"; \
	    echo "==> Dropped $$db"; \
	  done; \
	fi; \
	if $(EXEC) portless --version >/dev/null 2>&1; then \
	  $(EXEC) portless alias --remove '$(USERCONTENT_HOST)' >/dev/null 2>&1 || true; \
	  echo "==> Pruning stale portless entries from the hosts file (portless may ask for sudo)"; \
	  if ! { $(EXEC) portless hosts clean && $(EXEC) portless hosts sync; }; then \
	    echo "    Hosts file left as-is. Run 'portless hosts clean && portless hosts sync' by hand." >&2; \
	  fi; \
	else \
	  echo "==> portless not installed, leaving the hosts file alone"; \
	fi; \
	echo "==> $(ENV_FILE) still points at $(DEV_DB); 'make setup' recreates it, or restore $(ENV_FILE).bak."

# The port is derived from the slug so a restart usually lands where it was, and probed so
# a sibling worktree that hashed nearby is skipped. 4000 stays free for a plain
# mix phx.server. The usercontent alias is a static route, so it is removed on the way out
# rather than left pointing at a port some other worktree may take next.
run:
	@set -euo pipefail; \
	$(call REQUIRE_NAME,make run) \
	if ! $(EXEC) portless --version >/dev/null 2>&1; then \
	  echo "make run: portless not found. 'mise install' provides it from mise.toml, or 'npm install -g portless' (https://portless.sh)." >&2; \
	  exit 1; \
	fi; \
	if [ ! -f '$(ENV_FILE)' ]; then \
	  echo "make run: no $(ENV_FILE) here. Run 'make setup' first." >&2; exit 1; \
	fi; \
	$(LOAD_ENV) \
	port=$$(( 4001 + $$(printf '%s' '$(NAME)' | cksum | cut -d' ' -f1) % 999 )); \
	tries=0; \
	while lsof -nP -iTCP:"$$port" -sTCP:LISTEN >/dev/null 2>&1; do \
	  port=$$(( port >= 4999 ? 4001 : port + 1 )); \
	  tries=$$(( tries + 1 )); \
	  if [ "$$tries" -ge 999 ]; then echo "make run: no free port in 4001-4999." >&2; exit 1; fi; \
	done; \
	trap '$(EXEC) portless alias --remove "$(USERCONTENT_HOST)" >/dev/null 2>&1 || true' EXIT; \
	trap 'exit 130' INT TERM; \
	$(EXEC) portless alias '$(USERCONTENT_HOST)' "$$port" >/dev/null; \
	echo "==> $(APP_URL) and $(SCHEME)://$(USERCONTENT_HOST).localhost -> 127.0.0.1:$$port"; \
	$(EXEC) portless --app-port "$$port" '$(HOST)' mix phx.server
