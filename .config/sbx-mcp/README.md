# `ocx` — OpenCode Sandbox & MCP Orchestrator

`ocx` (`~/.config/fish/functions/ocx.fish`) is a configuration-driven Fish wrapper around `sbx` that launches OpenCode inside isolated Docker Sandboxes while managing global configuration, CLI/TUI theme settings, host clipboard integration, multi-repository workspace mounts, and host-bridged MCP servers from a single portable directory.

## Architecture

1. **Global OpenCode Config (`$SBX_MCP_DIR/opencode.json`)**
   Compacted with `jq` and injected into every sandbox via `OPENCODE_CONFIG_CONTENT`—eliminating per-repository `opencode.json` files.
2. **Global CLI & TUI Config (`$SBX_MCP_DIR/cli.json`)**
   Synced into `/home/agent/.config/opencode/cli.json` (and seeded into `/home/agent/.local/state/opencode/kv.json` for older TUI state compatibility) whenever a sandbox is created, resumed, or started. Brand-new sandboxes initialize detached first so theme settings apply before OpenCode boots.
3. **Host Clipboard Integration (`clipboard.textCopy`)**
   Automatically verifies and enforces `sbx settings set clipboard.textCopy true` on the host so the sandbox's native `sbx-clipboard-write` (`xclip`) bridge copies selected text and OpenCode message blocks directly to the macOS clipboard.
4. **Multi-Workspace Expansion & Chat Migration**
   Supports mounting additional repositories at creation time or dynamically adding directories later (`ocx add-dir` or `ocx -w`). Because `sbx` binds filesystem mounts at sandbox creation, adding a directory to an existing sandbox automatically archives `/home/agent/.local/share/opencode` and `/home/agent/.local/state/opencode`, recreates the sandbox with all previous and new mounts, and restores all OpenCode SQLite sessions and chat history.
5. **Declarative MCP Registry (`$SBX_MCP_DIR/servers.json`) & Host Gateway (`mcp-gateway`)**
   Single source of truth for MCP servers (`npm`, `docker`, and `remote`). Sensitive host environment variables (e.g., `$AZURE_DEVOPS_EXT_PAT`, `$JIRA_TOKEN`) expand dynamically at sync time, and servers run on the host via `sbx mcp` exposed at `http://mcp-gateway.docker.internal/mcp`.

## Directory Layout

Default directory: `~/.config/sbx-mcp` (customizable via `SBX_MCP_DIR`).

```text
~/.config/sbx-mcp/
├── README.md       # Documentation
├── opencode.json   # Global OpenCode settings and MCP enablement
├── cli.json        # Global OpenCode CLI/TUI settings (e.g. theme)
└── servers.json    # Declarative MCP server definitions
```

## Environment Variables

| Variable | Required | Default | Purpose |
| :--- | :--- | :--- | :--- |
| `SBX_OPENCODE_KIT` | Yes | — | Sandbox image/kit passed to `sbx run` |
| `SBX_MCP_DIR` | No | `~/.config/sbx-mcp` | Directory containing `opencode.json`, `cli.json`, and `servers.json` |
| `AZURE_DEVOPS_EXT_PAT` | For ADO MCP | — | Expanded into `ADO_MCP_AUTH_TOKEN` during `ocx mcp-sync` |
| `JIRA_URL` | For Jira MCP | — | Internal Jira base URL (e.g., `https://jira.schwarz`) |
| `JIRA_TOKEN` | For Jira MCP | — | Expanded into `JIRA_PERSONAL_TOKEN` during `ocx mcp-sync` |

## Commands

### Running OpenCode

| Command | Description |
| :--- | :--- |
| `ocx` | Resume the most specific sandbox matching `$PWD` (or a parent directory), or create a new one with `--static-mcp` pre-attached and `cli.json` synced before launch |
| `ocx -w <dir[:ro]> [-c]` | Mount extra workspace directory(ies). If the sandbox already exists, migrates OpenCode chats & state into a recreated sandbox with the combined mounts |
| `ocx --prompt "<prompt>"` | Launch OpenCode TUI with an initial prompt |
| `ocx [opencode-args...]` | Forward flags or subcommands directly to `opencode` (e.g., `ocx -c`, `ocx models`) |
| `ocx run <prompt...>` | Run a one-off headless prompt inside the sandbox without opening the TUI |
| `ocx -- <args...>` | Escape hatch to force passing arguments directly to `opencode` |

### Sandbox & Workspace Lifecycle

| Command | Description |
| :--- | :--- |
| `ocx add-dir <dir[:ro]>... [args...]` | Add one or more directory mounts to the current sandbox while preserving OpenCode chats (pass `-c` to immediately resume the last session) |
| `ocx new [-w <dir[:ro]>...] [args...]` | Force creation of a clean sandbox (with optional extra workspace mounts, without chat migration) |
| `ocx resume [name] [args...]` | Resume an existing sandbox (opens an interactive `fzf`/numbered picker if `name` is omitted) |
| `ocx shell [name]` | Open an interactive `sh` shell inside a sandbox |
| `ocx exec <cmd...>` | Execute a raw CLI command inside the workspace sandbox |
| `ocx ls` / `ocx list` | List all `sbx` sandboxes and their mounted workspaces |
| `ocx stop [name]` | Stop a specific sandbox, or all running sandboxes if `name` is omitted |
| `ocx rm [name]` | Stop and force-remove a sandbox (opens picker if `name` is omitted) |

### MCP & Docs

| Command | Description |
| :--- | :--- |
| `ocx mcp-sync [--force] [sbx]` | Reconcile `servers.json` against `sbx mcp`, removing disabled/deleted servers, registering new/updated ones, and loading them into the active sandbox (`--force` re-triggers OAuth on `remote` servers) |
| `ocx docs` | Render `$SBX_MCP_DIR/README.md` in the terminal (via `glow`, `bat`, or `cat`) |
| `ocx -h` / `ocx --help` | Display CLI usage summary and active configuration paths |

## Multi-Workspace Mounts (`PATH[:TARGET][:ro]`)

Extra workspace paths passed via `-w` / `--workspace` or `ocx add-dir` resolve relative paths and `~` to canonical host paths and pass positional workspace mounts to `sbx run`:

* **Read-write sibling repo:** `ocx add-dir ../mailout-api`
* **Read-only reference repo + continue last chat:** `ocx add-dir ../mailout-config:ro -c`
* **Custom container target path:** `ocx -w ~/datasets/fixtures:/workspace/fixtures:ro`

Previously mounted extra workspaces are tracked inside `/home/agent/.local/share/opencode/ocx-workspaces`, so subsequent `ocx add-dir` calls append to existing mounts rather than replacing them. If sandbox recreation ever fails, the chat backup tarball is preserved under `/tmp/ocx-chat-backup.*.tar`.

## Configuration Reference

### `opencode.json`

Defines global OpenCode preferences and enables MCP servers over the `sbx` host gateway or built-in enterprise endpoints:

```json
{
  "$schema": "[https://opencode.ai/config.json](https://opencode.ai/config.json)",
  "mcp": {
    "mcp-gateway": {
      "enabled": true
    },
    "Onyx": {
      "enabled": true
    },
    "Principles": {
      "enabled": true
    }
  }
}
```

### `cli.json`

Defines terminal client settings (such as theme) synced automatically into `~/.config/opencode/cli.json` (and `~/.local/state/opencode/kv.json` when absent) inside every sandbox:

```json
{
  "theme": {
    "name": "tokyonight",
    "mode": "system"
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
    "url": "[https://example.com/mcp](https://example.com/mcp)",
    "enabled": false
  }
  ```

Set `"enabled": false` on any entry to temporarily disable and unload it on the next `ocx mcp-sync`.

## Day-to-Day Workflows

* **Start working in a repository:** Run `ocx` inside the repo directory.
* **Mount another repo mid-session without losing chats:** Exit OpenCode and run `ocx add-dir ../other-repo -c` (append `:ro` for read-only access).
* **Copy text from OpenCode to macOS clipboard:** Select text or click the copy icon inside OpenCode (`clipboard.textCopy` is automatically enabled on the host by `ocx`).
* **Add, edit, or disable an MCP server:** Update `$SBX_MCP_DIR/servers.json`, then run `ocx mcp-sync`.
* **Rotate an expired PAT:** Update the token variable in `~/.config/fish/config.fish` (or current shell), then run `ocx mcp-sync`.
* **Update OpenCode core or TUI settings:** Edit `$SBX_MCP_DIR/opencode.json` or `$SBX_MCP_DIR/cli.json`; changes apply automatically on the next `ocx` launch.
