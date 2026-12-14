# `ocx` — OpenCode Sandbox & MCP Orchestrator

`ocx` (`~/.config/fish/functions/ocx.fish`, with completions in `~/.config/fish/completions/ocx.fish`) is a configuration-driven Fish wrapper around `sbx` that launches OpenCode inside isolated Docker Sandboxes while managing global configuration, CLI/TUI theme settings, truecolor terminal rendering, host clipboard integration, host-mounted XDG persistence, multi-repository workspace mounts, and host-bridged MCP servers from a single portable directory.

## Architecture

1. **Global OpenCode Config (`$SBX_MCP_DIR/opencode.json`)**
   Compacted with `jq` and injected into every sandbox via `OPENCODE_CONFIG_CONTENT`—eliminating per-repository `opencode.json` files.
2. **Global CLI & TUI Config (`$SBX_MCP_DIR/cli.json`)**
   Synced into `/home/agent/.config/opencode/cli.json` (and seeded into `$XDG_STATE_HOME/opencode/kv.json` on the host) whenever a sandbox is created, resumed, or started. Brand-new sandboxes initialize detached first so theme settings apply before OpenCode boots.
3. **Host-Mounted XDG Persistence (`$SBX_MCP_DIR/.sbx/<workspace>/`)**
   Each primary workspace gets an isolated host directory mounted into the sandbox at the identical path with `XDG_CACHE_HOME`, `XDG_DATA_HOME`, and `XDG_STATE_HOME` pointed at its `cache/`, `data/`, and `state/` subfolders. OpenCode SQLite chat sessions, TUI state, and Tree-sitter syntax caches persist automatically across `ocx rm`, `ocx new`, and `ocx add-dir` without SQLite lock collisions between parallel sandboxes.
4. **Truecolor & Host Clipboard Integration**
   Automatically enforces `sbx settings set clipboard.textCopy true` on the host (enabling `sbx-clipboard-write` / `xclip` copying to the macOS clipboard) and forwards `COLORTERM=truecolor` and `TERM=xterm-256color` into `sbx run` and `sbx exec` sessions.
5. **Multi-Workspace Expansion (`ocx add-dir` / `-w`)**
   Supports mounting additional repositories at creation time or adding directories later. Extra mounts are tracked on the host in `$SBX_MCP_DIR/.sbx/<workspace>/workspaces`; adding a directory recreates the container with the combined mount list while preserving all chats and state on the host XDG volume.
6. **Declarative MCP Registry (`$SBX_MCP_DIR/servers.json`)**
   Single source of truth for host-bridged MCP servers (`npm`, `docker`, and `remote`). Sensitive host environment variables (e.g., `$AZURE_DEVOPS_EXT_PAT`, `$JIRA_TOKEN`) expand dynamically at sync time, and servers are attached via `--static-mcp` on creation or loaded dynamically via `ocx mcp-sync`.

## Directory Layout

Default directory: `~/.config/sbx-mcp` (customizable via `SBX_MCP_DIR`).

```text
~/.config/sbx-mcp/
├── README.md                    # Documentation
├── opencode.json                # Global OpenCode settings, permissions, and MCP toggles
├── cli.json                     # Global OpenCode CLI/TUI settings (e.g. theme)
├── servers.json                 # Declarative host MCP server definitions
└── .sbx/                        # Host-mounted XDG persistence per workspace (gitignored)
    └── <workspace-slug>/
        ├── workspaces           # Tracked extra -w mount paths
        ├── cache/               # XDG_CACHE_HOME (Tree-sitter WASM grammars, caches)
        ├── data/                # XDG_DATA_HOME (OpenCode SQLite sessions & chat history)
        └── state/               # XDG_STATE_HOME (OpenCode kv.json & UI state)