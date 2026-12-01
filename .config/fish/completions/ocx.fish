# ~/.config/fish/completions/ocx.fish

function __fish_ocx_subcommands
    printf "%s\n" add-dir new resume shell exec mcp-sync ls list stop rm docs doc run help
end

function __fish_ocx_needs_subcommand
    set -l cmd (commandline -opc)
    set -e cmd[1]
    set -l skip 0
    for arg in $cmd
        if test $skip -eq 1
            set skip 0
            continue
        end
        switch "$arg"
            case --
                return 1
            case -w --workspace -m --model -s --session --prompt --agent --log-level
                set skip 1
            case '-*'
                continue
            case '*'
                if contains -- "$arg" (__fish_ocx_subcommands)
                    return 1
                end
        end
    end
    return 0
end

function __fish_ocx_using_subcommand
    set -l cmd (commandline -opc)
    set -e cmd[1]
    set -l skip 0
    for arg in $cmd
        if test $skip -eq 1
            set skip 0
            continue
        end
        switch "$arg"
            case --
                return 1
            case -w --workspace -m --model -s --session --prompt --agent --log-level
                set skip 1
            case '-*'
                continue
            case '*'
                if contains -- "$arg" (__fish_ocx_subcommands)
                    contains -- "$arg" $argv
                    return $status
                end
                return 1
        end
    end
    return 1
end

# List all sandboxes with status + workspace descriptions
function __fish_ocx_sandboxes
    if not type -q sbx
        return
    end
    sbx ls 2>/dev/null | awk '
        $1 != "" && $1 != "SANDBOX" {
            ws = $(NF-1)
            for (i = 2; i <= NF; i++) {
                if ($i ~ /^(~\/|\/)/) {
                    ws = $i
                    break
                }
            }
            sub(/,+$/, "", ws)
            printf "%s\t%s · %s\n", $1, $4, ws
        }
    '
end

# List only running sandboxes (for 'ocx stop')
function __fish_ocx_running_sandboxes
    if not type -q sbx
        return
    end
    sbx ls 2>/dev/null | awk '
        $1 != "" && $1 != "SANDBOX" && $4 == "running" {
            printf "%s\trunning · %s\n", $1, $(NF-1)
        }
    '
end

# Complete directories as well as :ro / :rw mount suffixes when a trailing colon is typed
function __fish_ocx_ws_dirs
    set -l tok (commandline -ct)
    if string match -qr '^.+:(r|ro|rw)?$' -- "$tok"
        set -l base (string replace -r ':(r|ro|rw)?$' '' -- "$tok")
        printf "%s:ro\tRead-only workspace mount\n" "$base"
        printf "%s:rw\tRead-write workspace mount\n" "$base"
    else
        __fish_complete_directories "$tok" "Workspace directory"
    end
end

# Disable default file completions unless explicitly requested
complete -c ocx -f

# --- Top-level ocx subcommands ---
complete -c ocx -n '__fish_ocx_needs_subcommand' -a 'add-dir'  -d 'Add directory mount(s) to current sandbox (preserves chats)'
complete -c ocx -n '__fish_ocx_needs_subcommand' -a 'new'      -d 'Force creating a clean sandbox'
complete -c ocx -n '__fish_ocx_needs_subcommand' -a 'resume'   -d 'Resume an existing sandbox'
complete -c ocx -n '__fish_ocx_needs_subcommand' -a 'shell'    -d 'Open an interactive sh shell inside a sandbox'
complete -c ocx -n '__fish_ocx_needs_subcommand' -a 'exec'     -d 'Run a raw CLI command inside the sandbox'
complete -c ocx -n '__fish_ocx_needs_subcommand' -a 'run'      -d 'Run a one-off headless OpenCode prompt'
complete -c ocx -n '__fish_ocx_needs_subcommand' -a 'mcp-sync' -d 'Sync servers.json to host and sandbox'
complete -c ocx -n '__fish_ocx_needs_subcommand' -a 'ls'       -d 'List all sbx sandboxes'
complete -c ocx -n '__fish_ocx_needs_subcommand' -a 'list'     -d 'List all sbx sandboxes'
complete -c ocx -n '__fish_ocx_needs_subcommand' -a 'stop'     -d 'Stop a sandbox (or all running if omitted)'
complete -c ocx -n '__fish_ocx_needs_subcommand' -a 'rm'       -d 'Stop and remove a sandbox'
complete -c ocx -n '__fish_ocx_needs_subcommand' -a 'docs'     -d 'Render README.md from config directory'
complete -c ocx -n '__fish_ocx_needs_subcommand' -a 'help'     -d 'Show ocx usage help'

# --- Workspace mount flags (-w / --workspace) on default launch and 'ocx new' ---
complete -c ocx -n '__fish_ocx_needs_subcommand; or __fish_ocx_using_subcommand new' \
    -s w -l workspace -x -a '(__fish_ocx_ws_dirs)' -d 'Mount extra workspace directory[:ro]'

# --- Positional directory completions for 'ocx add-dir' ---
complete -c ocx -n '__fish_ocx_using_subcommand add-dir' \
    -x -a '(__fish_ocx_ws_dirs)'

# --- Common OpenCode flags forwarded on default launch, 'new', 'resume', and 'add-dir' ---
set -l __ocx_tui_cond '__fish_ocx_needs_subcommand; or __fish_ocx_using_subcommand new resume add-dir'
complete -c ocx -n "$__ocx_tui_cond" -s c -l continue  -d 'Continue the last OpenCode session'
complete -c ocx -n "$__ocx_tui_cond" -s s -l session   -x -d 'Session ID to continue'
complete -c ocx -n "$__ocx_tui_cond" -l fork           -d 'Fork session when continuing'
complete -c ocx -n "$__ocx_tui_cond" -s m -l model     -x -d 'Model to use (provider/model)'
complete -c ocx -n "$__ocx_tui_cond" -l prompt         -x -d 'Initial prompt to run in TUI'
complete -c ocx -n "$__ocx_tui_cond" -l agent          -x -d 'OpenCode agent to use'
complete -c ocx -n "$__ocx_tui_cond" -l log-level      -x -a 'DEBUG INFO WARN ERROR' -d 'OpenCode log level'
complete -c ocx -n '__fish_ocx_needs_subcommand' -s h -l help -d 'Show ocx help'

# --- Sandbox name completions for lifecycle commands ---
complete -c ocx -n '__fish_ocx_using_subcommand resume shell rm' \
    -x -a '(__fish_ocx_sandboxes)'

complete -c ocx -n '__fish_ocx_using_subcommand stop' \
    -x -a '(__fish_ocx_running_sandboxes)'

# --- 'ocx mcp-sync' flags and optional target sandbox ---
complete -c ocx -n '__fish_ocx_using_subcommand mcp-sync' -s f -l force -d 'Re-register remote MCPs and re-trigger OAuth'
complete -c ocx -n '__fish_ocx_using_subcommand mcp-sync' -x -a '(__fish_ocx_sandboxes)'

# --- 'ocx exec' command & argument passthrough ---
complete -c ocx -n '__fish_ocx_using_subcommand exec' -a '(__fish_complete_subcommand --fcs-skip=2)'