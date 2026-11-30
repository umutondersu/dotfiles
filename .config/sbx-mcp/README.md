# `ocx` — OpenCode Sandbox & MCP Orchestrator

`ocx` (`~/.config/fish/functions/ocx.fish`) is a configuration-driven Fish wrapper around `sbx` that launches OpenCode inside isolated sandboxes while managing global configuration and host-bridged MCP servers from a single portable directory.

## Architecture

1. **Global OpenCode Config (`$SBX_MCP_DIR/opencode.json`)**
   Compacted with `jq` and injected into every sandbox via `OPENCODE_CONFIG_CONTENT`—eliminating the need for per-repository `opencode.json` files.
2. **Declarative MCP Registry (`$SBX_MCP_DIR/servers.json`)**
   Single source of truth for MCP servers (`npm`, `docker`, and `remote`). Sensitive tokens stored in host environment variables (e.g., `$AZURE_DEVOPS_EXT_PAT`, `$JIRA_TOKEN`) are expanded dynamically at sync time without hardcoding secrets in config files or tool logic.
3. **Host Gateway Bridge (`mcp-gateway`)**
   MCP servers run on the host via `sbx mcp` (bypassing sandbox network and Node.js restrictions) and are exposed inside the sandbox at `[http://mcp-gateway.docker.internal/mcp](http://mcp-gateway.docker.internal/mcp)`.

## Directory Layout

Default directory: `~/.config/sbx-mcp` (customizable via `SBX_MCP_DIR`).

```text
~/.config/sbx-mcp/
├── README.md       # Documentation
├── opencode.json   # Global OpenCode settings, theme, and mcp-gateway enablement
└── servers.json    # Declarative MCP server definitions
```

## Environment Variables

| Variable | Required | Default | Purpose |
| :--- | :--- | :--- | :--- |
| `SBX_OPENCODE_KIT` | Yes | — | Sandbox image/kit passed to `sbx run` |
| `SBX_MCP_DIR` | No | `~/.config/sbx-mcp` | Directory containing `opencode.json` and `servers.json` |
| `AZURE_DEVOPS_EXT_PAT` | For ADO MCP | — | Expanded into `ADO_MCP_AUTH_TOKEN` during `ocx mcp-sync` |
| `JIRA_URL` | For Jira MCP | — | Internal Jira base URL (e.g., `[https://jira.schwarz](https://jira.schwarz)`) |
| `JIRA_TOKEN` | For Jira MCP | — | Expanded into `JIRA_PERSONAL_TOKEN` during `ocx mcp-sync` |

## Commands

### Running OpenCode

| Command | Description |
| :--- | :--- |
| `ocx` | Resume the sandbox matching the current or parent directory, or create a new one with `--static-mcp` pre-attached |
| `ocx --prompt "<prompt>"` | Launch OpenCode TUI with an initial prompt |
| `ocx [opencode-args...]` | Forward flags or subcommands directly to `opencode` (e.g., `ocx -c`, `ocx models`) |
| `ocx run <prompt...>` | Run a one-off headless prompt inside the sandbox without opening the TUI |
| `ocx -- <args...>` | Escape hatch to force passing arguments directly to `opencode` |

### Sandbox Lifecycle

| Command | Description |
| :--- | :--- |
| `ocx new [opencode-args...]` | Force creation of a brand-new sandbox for the current directory |
| `ocx resume [name] [args...]` | Resume an existing sandbox (opens an interactive picker if `name` is omitted) |
| `ocx shell [name]` | Open an interactive `sh` shell inside a sandbox |
| `ocx exec <cmd...>` | Execute a raw CLI command inside the workspace sandbox |
| `ocx ls` / `ocx list` | List all `sbx` sandboxes |
| `ocx stop [name]` | Stop a specific sandbox, or all running sandboxes if `name` is omitted |
| `ocx rm [name]` | Stop and force-remove a sandbox (opens picker if `name` is omitted) |

### MCP & Docs

| Command | Description |
| :--- | :--- |
| `ocx mcp-sync [--force] [sbx]` | Reconcile `servers.json` against `sbx mcp`, removing disabled/deleted servers, registering new/updated ones, and loading them into the active sandbox (`--force` re-triggers OAuth on `remote` servers) |
| `ocx docs` | Render `$SBX_MCP_DIR/README.md` in the terminal |
| `ocx -h` / `ocx --help` | Display CLI usage summary and active configuration paths |

## Configuration Reference

### `opencode.json`

Defines global OpenCode preferences and enables the `sbx` host gateway:

```json
{
  "$schema": "https://opencode.ai/config.json",
  "theme": "tokyonight",
  "mcp": {
    "mcp-gateway": {
      "type": "remote",
      "url": "http://mcp-gateway.docker.internal/mcp",
      "enabled": true
    }
  }
}
```

### `servers.json`

Supports three declarative server types:

* **`npm`** — Executes inside an ephemeral `node:22-alpine` container backed by the `sbx-npm-cache` Docker volume (no host Node.js installation required):
  ```json
  "azure-devops": {
    "type": "npm",
    "package": "@azure-devops/mcp",
    "env": {
      "ADO_MCP_AUTH_TOKEN": "$AZURE_DEVOPS_EXT_PAT"
    },
    "args": ["schwarzit-wiking", "--authentication", "envvar"]
  }
  ```

* **`docker`** — Runs a prebuilt MCP container image:
  ```json
  "jira": {
    "type": "docker",
    "image": "ghcr.io/sooperset/mcp-atlassian:latest",
    "env": {
      "JIRA_URL": "$JIRA_URL",
      "JIRA_PERSONAL_TOKEN": "$JIRA_TOKEN"
    }
  }
  ```

* **`remote`** — Registers a hosted HTTP/SSE MCP server (preserves OAuth tokens across syncs unless `--force` is passed):
  ```json
  "example-remote": {
    "type": "remote",
    "url": "https://example.com/mcp",
    "enabled": false
  }
  ```

Set `"enabled": false` on any entry to temporarily disable and unload it on the next `ocx mcp-sync`.

## Day-to-Day Workflows

* **Start working in a repository:** Run `ocx` inside the repo directory.
* **Add, edit, or disable an MCP server:** Update `$SBX_MCP_DIR/servers.json`, then run `ocx mcp-sync`.
* **Rotate an expired PAT:** Update the token variable in `~/.config/fish/config.fish` (or current shell), then run `ocx mcp-sync`.
* **Update OpenCode theme or settings:** Edit `$SBX_MCP_DIR/opencode.json`; changes take effect on the next `ocx` launch.