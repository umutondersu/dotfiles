# `ocx` — OpenCode Sandbox & MCP Orchestrator

`ocx` (`~/.config/fish/functions/ocx.fish`, with completions in `~/.config/fish/completions/ocx.fish`) is a configuration-driven Fish wrapper around `sbx` that launches OpenCode inside isolated Docker Sandboxes while managing global configuration, CLI/TUI theme settings, truecolor terminal rendering, host clipboard integration, host-mounted XDG persistence, multi-repository workspace mounts, Markdown slash commands/instructions, and host-bridged MCP servers without cluttering your dotfiles or repositories.

## Architecture

1. **Kit Base Config Merge (`$SBX_MCP_DIR/opencode.json` + `/etc/opencode/devex-config.jsonc`)**
   Compacts `$SBX_MCP_DIR/opencode.json` with `jq`, strips JSONC comments from the kit's `/etc/opencode/devex-config.jsonc`, deep-merges both into `/home/agent/.config/opencode/opencode.json` inside the container, and points `OPENCODE_CONFIG=/home/agent/.config/opencode/opencode.json` at the merged file. This preserves the kit's built-in LiteLLM gateway providers and internal MCP endpoints (`Onyx`, `Principles`, `Jira`, `Confluence`, `ITDoc`) while applying your `"disabled": false` toggles and permission overrides—and keeping the kit's managed `/etc/opencode/opencode.jsonc` enterprise policies enforced.
2. **Automatic `mcp-gateway` Injection (`$SBX_MCP_DIR/servers.json`)**
   Whenever `servers.json` defines at least one enabled host-bridged MCP server, `ocx` automatically injects `"mcp-gateway"` (`http://mcp-gateway.docker.internal/mcp`) into the merged `/home/agent/.config/opencode/opencode.json` so OpenCode discovers your host-managed MCPs without hardcoding gateway details in `opencode.json`.
3. **Host-Mounted XDG Persistence (`~/.local/state/ocx/<workspace>/`)**
   Each primary workspace gets an isolated host runtime directory mounted into the sandbox at the identical path with `XDG_CACHE_HOME`, `XDG_DATA_HOME`, and `XDG_STATE_HOME` pointed at its `cache/`, `data/`, and `state/` subfolders. OpenCode SQLite chat sessions, TUI state, and Tree-sitter syntax caches persist automatically across `ocx rm`, `ocx new`, and `ocx add-dir` while keeping `$SBX_MCP_DIR` clean for version-controlled dotfiles.
4. **Global CLI/TUI Config & Markdown Assets (`cli.json`, `AGENTS.md`, `commands/`, `skills/`)**
   Syncs `cli.json` into `/home/agent/.config/opencode/cli.json` (and seeds `$XDG_STATE_HOME/opencode/kv.json` on the host) alongside optional global `AGENTS.md`, `commands/*.md` slash commands, and `skills/` into `/home/agent/.config/opencode/` on every sandbox start or resume.
5. **Truecolor & Host Clipboard Integration**
   Automatically enforces `sbx settings set clipboard.textCopy true` on the host (enabling `sbx-clipboard-write` / `xclip` copying to the macOS clipboard) and forwards `COLORTERM=truecolor` and `TERM=xterm-256color` into `sbx run` and `sbx exec` sessions.
6. **Multi-Workspace Expansion (`ocx add-dir` / `-w`)**
   Supports mounting additional repositories at creation time or adding directories later. Extra mounts are tracked on the host in `~/.local/state/ocx/<workspace>/workspaces`; adding a directory recreates the container with the combined mount list while preserving all chats and state on the host XDG volume.

## Directory Layout

Configuration directory: `~/.config/sbx-mcp` (customizable via `SBX_MCP_DIR`).
Runtime state directory: `~/.local/state/ocx` (customizable via `OCX_STATE_DIR` or `XDG_STATE_HOME`).

```text
~/.config/sbx-mcp/               # Portable, version-controlled dotfiles
├── README.md                    # Documentation
├── opencode.json                # Global OpenCode permissions & kit MCP toggles
├── cli.json                     # Global OpenCode CLI/TUI settings (e.g. theme)
├── servers.json                 # Declarative host MCP server definitions
├── AGENTS.md                    # (Optional) Global agent instructions synced to ~/.config/opencode/
├── commands/                    # (Optional) Global Markdown slash commands (/command-name)
└── skills/                      # (Optional) Global custom skills synced to ~/.config/opencode/

~/.local/state/ocx/              # Host-mounted XDG runtime persistence (outside dotfiles)
└── <workspace-slug>/
    ├── workspaces               # Tracked extra -w / add-dir mount paths
    ├── cache/                   # XDG_CACHE_HOME (Tree-sitter WASM grammars, caches)
    ├── data/                    # XDG_DATA_HOME (OpenCode SQLite sessions & chat history)
    └── state/                   # XDG_STATE_HOME (OpenCode kv.json & UI state)
```

## Environment Variables

| Variable | Required | Default | Purpose |
| :--- | :--- | :--- | :--- |
| `SBX_OPENCODE_KIT` | Yes | — | Pinned sandbox kit reference passed to `sbx run` (e.g. `.../v3/devex-opencode:0.5.2`) |
| `SBX_MCP_DIR` | No | `~/.config/sbx-mcp` | Directory containing `opencode.json`, `cli.json`, `servers.json`, and optional Markdown assets |
| `OCX_STATE_DIR` | No | `$XDG_STATE_HOME/ocx` or `~/.local/state/ocx` | Host root directory for per-workspace XDG persistence |
| `AZURE_DEVOPS_EXT_PAT` | For ADO MCP | — | Expanded into `ADO_MCP_AUTH_TOKEN` during `ocx mcp-sync` |
| `JIRA_URL` | For Jira MCP | — | Internal Jira base URL (if using custom Docker Jira MCP) |
| `JIRA_TOKEN` | For Jira MCP | — | Expanded into `JIRA_PERSONAL_TOKEN` during `ocx mcp-sync` |

## Commands

### Running OpenCode

| Command | Description |
| :--- | :--- |
| `ocx` | Resume the most specific sandbox matching `$PWD` (or a parent directory), or create a new one with `--static-mcp`, host XDG mounts, merged `opencode.json`, and `cli.json` synced before launch |
| `ocx -w <dir[:ro]> [-c]` | Mount extra workspace directory(ies). Recreates an existing sandbox with combined mounts while preserving sessions via host XDG storage |
| `ocx --prompt "<prompt>"` | Launch OpenCode TUI with an initial prompt |
| `ocx [opencode-args...]` | Forward flags or subcommands directly to `opencode` (e.g., `ocx -c`, `ocx models`) |
| `ocx run <prompt...>` | Run a one-off headless prompt inside the sandbox sharing the workspace's XDG session state |
| `ocx -- <args...>` | Escape hatch to force passing arguments directly to `opencode` |

### Sandbox & Workspace Lifecycle

| Command | Description |
| :--- | :--- |
| `ocx add-dir <dir[:ro]>... [args...]` | Add one or more directory mounts to the current sandbox while preserving chats and state (pass `-c` to immediately resume the last session) |
| `ocx new [-w <dir[:ro]>...] [args...]` | Force creation of a fresh sandbox container (reuses host XDG session history unless `~/.local/state/ocx/<slug>` is cleared) |
| `ocx resume [name] [args...]` | Resume an existing sandbox (opens an interactive `fzf`/numbered picker if `name` is omitted) |
| `ocx shell [name]` | Open an interactive `sh` shell inside a sandbox with `OPENCODE_CONFIG`, `XDG_*`, and `COLORTERM` configured |
| `ocx exec <cmd...>` | Execute a raw CLI command inside the workspace sandbox |
| `ocx ls` / `ocx list` | List all `sbx` sandboxes and their mounted workspaces |
| `ocx stop [name]` | Stop a specific sandbox, or all running sandboxes if `name` is omitted |
| `ocx rm [name]` | Stop and force-remove a sandbox container (host XDG sessions in `~/.local/state/ocx/` remain intact) |

### MCP & Docs

| Command | Description |
| :--- | :--- |
| `ocx mcp-sync [--force] [sbx]` | Reconcile `servers.json` against `sbx mcp`, removing disabled/deleted servers, registering new/updated ones, and loading them into the active sandbox (`--force` re-triggers OAuth on `remote` servers) |
| `ocx docs` | Render `$SBX_MCP_DIR/README.md` in the terminal (via `glow`, `bat`, or `cat`) |
| `ocx -h` / `ocx --help` | Display CLI usage summary and active configuration paths |

## Multi-Workspace Mounts (`PATH[:TARGET][:ro]`)

Extra workspace paths passed via `-w` / `--workspace` or `ocx add-dir` resolve relative paths and `~` to canonical host paths and pass positional workspace arguments to `sbx run`:

* **Read-write sibling repo:** `ocx add-dir ../mailout-api`
* **Read-only reference repo + continue last chat:** `ocx add-dir ../mailout-config:ro -c`
* **Custom container target path:** `ocx -w ~/datasets/fixtures:/workspace/fixtures:ro`

Previously mounted extra workspaces are saved in `~/.local/state/ocx/<workspace-slug>/workspaces`, so subsequent `ocx add-dir` calls append to existing mounts (and re-specifying a path updates its `:ro` / read-write mode in-place).

## Configuration Reference

### `opencode.json`

Merged on top of `/etc/opencode/devex-config.jsonc` into `/home/agent/.config/opencode/opencode.json`. Use it to define global permissions (such as read-only Git commands and blocking Azure DevOps PR comment writes) and toggle kit-bundled MCP servers under `mcp.servers`:

```json
{
    "$schema": "[https://opencode.ai/config.json](https://opencode.ai/config.json)",
    "permission": {
        "bash": {
            "git show": "allow",
            "git show *": "allow",
            "git log": "allow",
            "git log *": "allow",
            "git remote": "allow",
            "git remote *": "allow",
            "git status": "allow",
            "git status *": "allow",
            "git diff *": "allow",
            "git branch *": "allow",
            "git remote -v *": "allow",
            "git merge-base *": "allow"
        },
        "*repo*pull_request_thread_write*": "deny",
        "*repo*create_pull_request_thread*": "deny",
        "*repo*reply_to_comment*": "deny",
        "*repo*resolve_comment*": "deny"
    },
    "mcp": {
        "servers": {
            "Confluence": {
                "disabled": false
            },
            "ITDoc": {
                "disabled": false
            },
            "Jira": {
                "disabled": false
            },
            "Onyx": {
                "disabled": false
            },
            "Principles": {
                "disabled": false
            },
            "gitlab": {
                "disabled": true
            }
        }
    }
}
```

### `cli.json`

Defines terminal client settings (such as theme) synced automatically into `~/.config/opencode/cli.json` and seeded into `$XDG_STATE_HOME/opencode/kv.json`:

```json
{
  "theme": {
    "name": "tokyonight",
    "mode": "system"
  }
}
```

### `servers.json`

Defines host-bridged MCP servers managed by `sbx mcp` and exposed to OpenCode via `mcp-gateway` (automatically injected into the container's merged `opencode.json` whenever at least one server is enabled):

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
    },
    "enabled": false
  }
  ```

* **`remote`** — Registers a hosted HTTP/SSE MCP server (preserves OAuth tokens across syncs unless `--force` is passed):

  ```json
  "notion": {
    "type": "remote",
    "url": "[https://mcp.notion.com/mcp](https://mcp.notion.com/mcp)",
    "enabled": false
  }
  ```

Set `"enabled": false` on any entry to temporarily
