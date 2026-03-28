# kodi-podman

Kodi plugin development environment using Podman. Runs [Kodi](https://kodi.tv/) in a container with a browser-accessible UI via noVNC.

Based on [fhriley/kodi-headless-novnc](https://github.com/fhriley/kodi-headless-novnc).

## Prerequisites

- Podman
- Make
- Python 3.10+ (for host-side sync tools)
- [httpx](https://www.python-httpx.org/) (`pip install httpx`) for async catalog sync

## Quickstart

```bash
make up     # pull and start Kodi
```

Open http://localhost:8000 in your browser to access the Kodi UI.

## Configuration

Copy `.env.example` to `.env` and customize. Variables set in `.env` override the Makefile defaults.

```bash
cp .env.example .env
```

Key settings:

| Variable | Default | Description |
|----------|---------|-------------|
| `ADDONS` | *(empty)* | Space-separated list of addon directories to mount |
| `CONTAINER_NAME` | `kodi-dev` | Podman container name |
| `KODI_VERSION` | `Omega` | Kodi version / image tag |
| `PORT_NOVNC` | `8000` | Browser UI port |
| `PORT_VNC` | `5900` | VNC port |
| `PORT_WEBUI` | `8080` | Kodi JSON-RPC API port |
| `PORT_WS` | `9090` | WebSocket port |

## Developing addons

1. Place your addon source directory alongside the Makefile:

```
kodi-podman/
├── Makefile
├── .env
├── plugin.video.myaddon/
│   ├── addon.xml
│   └── default.py
└── kodi_data/
```

2. Register it:

```bash
make install-addon ID=plugin.video.myaddon
```

This adds the addon to `.env`, downloads its dependencies from the Kodi addon repository, and restarts the container with the addon bind-mounted.

3. Edit code, see changes immediately. Python code changes take effect on the next addon invocation without restarting. Service addons and `addon.xml` changes require `make restart`.

### How it works

- Addon source directories are **bind-mounted read-only** into the container at `/data/.kodi/addons/<addon_id>`. This prevents the container's entrypoint from changing file ownership while keeping your source accessible to both host tools and Kodi.
- Dependencies declared in `addon.xml` are downloaded from the [Kodi addon repository](https://mirrors.kodi.tv/addons/) into `kodi_data/` via `install-deps.sh`.
- On startup, `enable-addons.sh` waits for Kodi's JSON-RPC API and enables all addons and their dependencies (Kodi doesn't auto-enable manually placed addons).

### Addon distribution

```bash
make dist
```

Builds an installable `.zip` for each `plugin.*` directory. The zip excludes dev-only files listed in each addon's `.distignore`. Addon-specific build steps (like bundling a database) can be added via an executable `dist-hook.sh` in the addon directory.

Install the zip on a target Kodi instance via **Settings > Add-ons > Install from zip file**.

## Container commands

| Command | Description |
|---------|-------------|
| `make up` | Start the container (removes stale stopped containers) |
| `make down` | Stop and remove the container |
| `make restart` | Stop, remove, and recreate the container |
| `make logs` | Tail container logs |
| `make shell` | Open a shell inside the container |
| `make ui` | Open the noVNC UI in the default browser |
| `make status` | Show container status |

## Addon commands

| Command | Description |
|---------|-------------|
| `make install-addon ID=<id>` | Register addon, install deps, restart |
| `make deps` | Download addon dependencies from Kodi repo |
| `make enable` | Enable addons and deps in running Kodi |
| `make addon-log` | Tail Kodi log filtered for addon output |
| `make list-addons` | List installed addons via JSON-RPC |

## TED Talks addon commands

| Command | Description |
|---------|-------------|
| `make sync-ted` | Sync full TED catalog + enrich all talks (~3 min) |
| `make dist` | Build installable zip with bundled catalog |

## Kodi version compatibility

| Version | Name     | Release Date        | Python |
|---------|----------|---------------------|--------|
| 22      | Piers    | Alpha (pre-release) | 3.10   |
| 21      | Omega    | April 2024          | 3.10   |
| 20      | Nexus    | January 2023        | 3.10   |
| 19      | Matrix   | February 2021       | 3.6    |

Override the default version:

```bash
KODI_VERSION=Piers make up
```

## All commands

Run `make` or `make help` to see all available commands.
