# kodi-podman

Kodi plugin development environment using Podman. Runs [Kodi](https://kodi.tv/) in a container with a browser-accessible UI via noVNC.

Based on [fhriley/kodi-headless-novnc](https://github.com/fhriley/kodi-headless-novnc).

## Prerequisites

- Podman
- Make

## Quickstart

```bash
make up     # pull and start Kodi
```

Open http://localhost:8000 in your browser to access the Kodi UI.

### Kodi version

Defaults to `Omega`. Override with the `KODI_VERSION` environment variable:

```bash
KODI_VERSION=Piers make up
```

Available versions:

| Version | Name     | Release Date        | Python |
|---------|----------|---------------------|--------|
| 22      | Piers    | Alpha (pre-release) | 3.10   |
| 21      | Omega    | April 2024          | 3.10   |
| 20      | Nexus    | January 2023        | 3.10   |
| 19      | Matrix   | February 2021       | 3.6    |

## Developing addons

1. Place your addon source directory alongside the Makefile:

```
kodi-podman/
├── Makefile
├── plugin.video.myaddon/
│   ├── addon.xml
│   └── main.py
└── kodi_data/
```

2. Add it to the `ADDONS` variable in the Makefile:

```makefile
ADDONS := plugin.video.myaddon
```

3. Run `make restart` to pick it up.

Your addon source is bind-mounted directly into Kodi's addon directory. For most addon types (video plugins, script addons), Python code changes take effect on the next invocation without restarting. Service addons and `addon.xml` changes require `make restart`.

Use `make addon-log` to tail `kodi.log` for debugging output.

## All commands

Run `make` or `make help` to see available commands.
