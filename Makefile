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

CONTAINER_NAME := kodi-dev
KODI_VERSION   ?= Omega
IMAGE          := docker.io/fhriley/kodi-headless-novnc:$(KODI_VERSION)
DATA_DIR       := ./kodi_data
TZ             := $(shell timedatectl show -p Timezone --value 2>/dev/null || echo UTC)

# List your addon directories here (relative to this Makefile)
# e.g.: ADDONS := plugin.video.myaddon script.service.myhelper
ADDONS :=

# Ports
PORT_VNC    := 5900
PORT_NOVNC  := 8000
PORT_WEBUI  := 8080
PORT_WS     := 9090

# SELinux: use :Z for private relabel on Fedora
VOLUME_OPT := :Z

# Build volume mount flags for each addon
ADDON_MOUNTS := $(foreach addon,$(ADDONS),-v $(CURDIR)/$(addon):/data/.kodi/addons/$(addon)$(VOLUME_OPT))

.PHONY: help up down restart logs shell ui status \
        install-addon addon-log list-addons \
        pull fix-config clean

.DEFAULT_GOAL := help

##@ Container

up: $(DATA_DIR) ## Start Kodi container
	@if podman container exists $(CONTAINER_NAME) 2>/dev/null; then \
		echo "Container already exists. Use 'make restart' or 'make down' first."; \
	else \
		podman run -d --init \
			--name $(CONTAINER_NAME) \
			-v $(DATA_DIR):/data$(VOLUME_OPT) \
			$(ADDON_MOUNTS) \
			-e TZ=$(TZ) \
			-e KODI_DB_HOST= \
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
			echo "  Addons:       (none - set ADDONS in Makefile)"; \
		fi; \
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

install-addon: ## Install addon by ID: make install-addon ID=plugin.video.example
	@if [ -z "$(ID)" ]; then \
		echo "Usage: make install-addon ID=<addon_id>"; \
		exit 1; \
	fi
	podman exec $(CONTAINER_NAME) install_addon "$(ID)"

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
