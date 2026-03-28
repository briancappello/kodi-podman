# Kodi Plugin Development Environment
# Uses podman + fhriley/kodi-headless-novnc
#
# Addon Development:
#   Place addon source directories as siblings to this Makefile, e.g.:
#     ./plugin.video.myaddon/
#     ./script.service.myhelper/
#
#   List them in ADDONS and they'll be bind-mounted directly into Kodi's
#   addon directory. Edits to Python files take effect on next addon
#   invocation (no restart needed for most plugin types).
#
# Configuration:
#   Copy .env.example to .env and customize. Variables set in .env
#   override the defaults below.

-include .env

CONTAINER_NAME ?= kodi-dev
KODI_VERSION   ?= Omega
IMAGE          ?= docker.io/fhriley/kodi-headless-novnc:$(KODI_VERSION)
DATA_DIR       ?= ./kodi_data
TZ             ?= $(shell timedatectl show -p Timezone --value 2>/dev/null || echo UTC)

# List your addon directories here (relative to this Makefile)
# e.g.: ADDONS = plugin.video.myaddon script.service.myhelper
ADDONS ?=

# Ports
PORT_VNC    ?= 5900
PORT_NOVNC  ?= 8000
PORT_WEBUI  ?= 8080
PORT_WS     ?= 9090

# SELinux labels for volume mounts on Fedora/RHEL
# :Z = private (exclusive to one container) — fine for data dirs
# :z = shared (accessible from host and container) — needed for source dirs
VOLUME_OPT       := :Z
VOLUME_OPT_SHARED := :z,ro

# Build volume mount flags for each addon (shared + read-only so host git/editors work)
ADDON_MOUNTS := $(foreach addon,$(ADDONS),-v $(CURDIR)/$(addon):/data/.kodi/addons/$(addon)$(VOLUME_OPT_SHARED))

.PHONY: help up down restart logs shell ui status \
        deps enable install-addon addon-log list-addons \
        sync-ted dist \
        pull fix-config clean

.DEFAULT_GOAL := help

##@ Container

up: $(DATA_DIR) ## Start Kodi container
	@if podman ps --format '{{.Names}}' | grep -qw $(CONTAINER_NAME) 2>/dev/null; then \
		echo "Container already running. Use 'make restart' or 'make down' first."; \
	else \
		podman rm $(CONTAINER_NAME) 2>/dev/null; \
		podman run -d --init \
			--name $(CONTAINER_NAME) \
			-v $(DATA_DIR):/data$(VOLUME_OPT) \
			$(ADDON_MOUNTS) \
			-e TZ=$(TZ) \
			-e KODI_DB_HOST= \
			-e KODI_UID=$$(id -u) \
			-e KODI_GID=$$(id -g) \
			-p $(PORT_VNC):5900/tcp \
			-p $(PORT_NOVNC):8000/tcp \
			-p $(PORT_WEBUI):8080/tcp \
			-p $(PORT_WS):9090/tcp \
			$(IMAGE) && \
		echo "Kodi is starting..." && \
		echo "  UI (browser): http://localhost:$(PORT_NOVNC)" && \
		echo "  VNC:          localhost:$(PORT_VNC)" && \
		echo "  Web API:      http://localhost:$(PORT_WEBUI)" && \
		if [ -n "$(ADDONS)" ]; then \
			echo "  Addons:       $(ADDONS)"; \
		else \
			echo "  Addons:       (none - set ADDONS in .env)"; \
		fi; \
	fi
	@if [ -n "$(ADDONS)" ]; then \
		./enable-addons.sh $(CONTAINER_NAME) $(DATA_DIR)/.kodi/addons $(ADDONS); \
	fi

down: ## Stop and remove container
	-podman stop $(CONTAINER_NAME) 2>/dev/null
	-podman rm $(CONTAINER_NAME) 2>/dev/null

restart: down up ## Restart container

logs: ## Tail container logs
	podman logs -f $(CONTAINER_NAME)

shell: ## Open shell in running container
	podman exec -it $(CONTAINER_NAME) /bin/bash

status: ## Show container status
	@podman ps -a --filter name=$(CONTAINER_NAME) --format \
		"table {{.Names}}\t{{.Status}}\t{{.Ports}}"

##@ Addons

deps: $(DATA_DIR) ## Download addon dependencies from Kodi repo
	@if [ -z "$(ADDONS)" ]; then \
		echo "No addons configured. Set ADDONS in .env"; \
		exit 1; \
	fi
	podman unshare ./install-deps.sh $(DATA_DIR)/.kodi/addons $(KODI_VERSION) $(ADDONS)

enable: ## Enable addons and deps in running Kodi instance
	@if [ -z "$(ADDONS)" ]; then \
		echo "No addons configured. Set ADDONS in .env"; \
		exit 1; \
	fi
	./enable-addons.sh $(CONTAINER_NAME) $(DATA_DIR)/.kodi/addons $(ADDONS)

install-addon: ## Install addon for dev: make install-addon ID=plugin.video.example
	@if [ -z "$(ID)" ]; then \
		echo "Usage: make install-addon ID=<addon_id>"; \
		exit 1; \
	fi; \
	if [ ! -d "$(ID)" ]; then \
		echo "ERROR: directory ./$(ID) not found"; \
		exit 1; \
	fi; \
	if [ ! -f .env ]; then \
		cp .env.example .env; \
		sed -i 's/^# *ADDONS.*/ADDONS = $(ID)/' .env; \
		echo "Added $(ID) to .env ADDONS"; \
	elif grep -q '^ADDONS' .env; then \
		if echo "$(ADDONS)" | grep -qw "$(ID)"; then \
			echo "$(ID) is already in ADDONS"; \
		else \
			sed -i 's/^ADDONS.*=\(.*\)/ADDONS =\1 $(ID)/' .env; \
			echo "Added $(ID) to .env ADDONS"; \
		fi; \
	else \
		echo "ADDONS = $(ID)" >> .env; \
		echo "Added $(ID) to .env ADDONS"; \
	fi
	@echo "Installing dependencies ..."
	@podman unshare ./install-deps.sh $(DATA_DIR)/.kodi/addons $(KODI_VERSION) $(ID)
	@echo "Restarting Kodi ..."
	@$(MAKE) --no-print-directory restart

addon-log: ## Tail kodi log (useful for addon debugging)
	podman exec $(CONTAINER_NAME) tail -f /data/.kodi/temp/kodi.log

list-addons: ## List addons configured for bind-mount
	@if [ -n "$(ADDONS)" ]; then \
		for addon in $(ADDONS); do \
			if [ -d "$$addon" ]; then \
				echo "  $$addon (found)"; \
			else \
				echo "  $$addon (MISSING - directory not found)"; \
			fi; \
		done; \
	else \
		echo "No addons configured. Set ADDONS in Makefile."; \
	fi

##@ TED Catalog

TED_DB_DIR := $(DATA_DIR)/.kodi/userdata/addon_data/plugin.video.ted.talks

sync-ted: $(DATA_DIR) ## Sync full TED catalog + enrich all talks
	podman unshare mkdir -p $(TED_DB_DIR)
	podman unshare python3 plugin.video.ted.talks/sync_catalog.py $(TED_DB_DIR)/ted_catalog.db
	@echo "TED catalog synced to $(TED_DB_DIR)/ted_catalog.db"

##@ Distribution

DIST_DIR     := dist
ADDON_DIRS   := $(patsubst %/,%,$(wildcard plugin.*/))

dist: ## Build installable zip for each plugin.* addon
	@if [ -z "$(ADDON_DIRS)" ]; then \
		echo "No plugin.* directories found"; \
		exit 1; \
	fi
	@for addon_dir in $(ADDON_DIRS); do \
		if [ ! -f "$$addon_dir/addon.xml" ]; then \
			echo "Skipping $$addon_dir (no addon.xml)"; \
			continue; \
		fi; \
		addon_version=$$(grep '<addon ' "$$addon_dir/addon.xml" | sed 's/.*version="\([^"]*\)".*/\1/'); \
		echo "Building $$addon_dir v$$addon_version..."; \
		rm -rf $(DIST_DIR)/$$addon_dir; \
		mkdir -p $(DIST_DIR)/$$addon_dir; \
		if [ -f "$$addon_dir/.distignore" ]; then \
			rsync -a --exclude-from="$$addon_dir/.distignore" "$$addon_dir/" "$(DIST_DIR)/$$addon_dir/"; \
		else \
			rsync -a "$$addon_dir/" "$(DIST_DIR)/$$addon_dir/"; \
		fi; \
		find $(DIST_DIR)/$$addon_dir -name "*_test.py" -delete; \
		find $(DIST_DIR)/$$addon_dir -name "test_*.py" -delete; \
		find $(DIST_DIR)/$$addon_dir -name "__pycache__" -type d -exec rm -rf {} + 2>/dev/null || true; \
		find $(DIST_DIR)/$$addon_dir -name "*.pyc" -delete; \
		if [ -x "$$addon_dir/dist-hook.sh" ]; then \
			echo "  Running dist-hook.sh..."; \
			$$addon_dir/dist-hook.sh "$(DIST_DIR)/$$addon_dir" "$(DATA_DIR)"; \
		fi; \
		(cd $(DIST_DIR) && zip -qr "../$$addon_dir-$$addon_version.zip" "$$addon_dir"); \
		echo "Built $$addon_dir-$$addon_version.zip ($$(du -h $$addon_dir-$$addon_version.zip | cut -f1))"; \
	done
	@rm -rf $(DIST_DIR)

##@ Misc

help: ## Show this help
	@awk 'BEGIN {FS = ":.*?## "} \
		/^##@/ { printf "\n\033[1m%s\033[0m\n", substr($$0, 5) } \
		/^[a-zA-Z_-]+:.*?## / { printf "  \033[36m%-15s\033[0m %s\n", $$1, $$2 }' \
		$(MAKEFILE_LIST)

ui: ## Open Kodi UI in browser
	@xdg-open http://localhost:$(PORT_NOVNC) 2>/dev/null || \
		echo "Open http://localhost:$(PORT_NOVNC) in your browser"

pull: ## Pull latest image
	podman pull $(IMAGE)

fix-config: ## Remove MySQL config from advancedsettings.xml (use local SQLite)
	podman unshare sed -i '/<videodatabase>/,/<\/videodatabase>/d; /<musicdatabase>/,/<\/musicdatabase>/d' \
		$(DATA_DIR)/.kodi/userdata/advancedsettings.xml
	@echo "MySQL database config removed. Kodi will use local SQLite."
	@echo "Run 'make restart' to apply."

clean: down ## Remove container and all data (DESTRUCTIVE)
	@echo "This will delete all Kodi data in $(DATA_DIR)."
	@read -p "Are you sure? [y/N] " confirm && \
		[ "$$confirm" = "y" ] || [ "$$confirm" = "Y" ] && \
		rm -rf $(DATA_DIR) && echo "Cleaned." || echo "Aborted."

$(DATA_DIR):
	mkdir -p $(DATA_DIR)
