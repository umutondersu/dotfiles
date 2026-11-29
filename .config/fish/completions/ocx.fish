# Disable default file completions on ocx itself
complete -c ocx -f

# Helper functions for dynamic completion
function __ocx_sandboxes
    if type -q sbx
        sbx ls 2>/dev/null | awk '$1 != "" && $1 != "SANDBOX" {printf "%s\t%s (%s)\n", $1, $4, $(NF-1)}'
    end
end

function __ocx_running_sandboxes
    if type -q sbx
        sbx ls 2>/dev/null | awk '$1 != "" && $1 != "SANDBOX" && $4 == "running" {printf "%s\t%s\n", $1, $(NF-1)}'
    end
end

function __ocx_needs_command
    set -l tokens (commandline -pxc)
    test (count $tokens) -eq 1
end

# Match top-level opencode TUI flags, `ocx new ...`, and `ocx -- ...`
function __ocx_opencode_tui_args
    set -l tokens (commandline -pxc)
    set -l cur (commandline -ct)
    set -l subcommands new resume run exec shell ls list stop rm help

    if test (count $tokens) -eq 1
        # Only delegate on the first arg when typing a flag (keeps `ocx <Tab>` clean)
        if string match -q -- '-*' "$cur"; and test "$cur" != -h -a "$cur" != --help
            return 0
        end
        return 1
    end

    if test "$tokens[2]" = -- -o "$tokens[2]" = new
        if test (count $tokens) -gt 2
            string join ' ' -- $tokens[3..-1]
        end
        return 0
    end

    if not contains -- $tokens[2] $subcommands -h --help
        string join ' ' -- $tokens[2..-1]
        return 0
    end

    return 1
end

function __ocx_completing_opencode_tui
    __ocx_opencode_tui_args >/dev/null
end

# Match `ocx run ...`
function __ocx_opencode_run_args
    set -l tokens (commandline -pxc)
    if test (count $tokens) -ge 2 -a "$tokens[2]" = run
        if test (count $tokens) -gt 2
            string join ' ' -- $tokens[3..-1]
        end
        return 0
    end
    return 1
end

function __ocx_completing_opencode_run
    __ocx_opencode_run_args >/dev/null
end

# Subcommands & help (suggested as the first argument)
complete -c ocx -f -n __ocx_needs_command -s h -l help -d "Show ocx help message"
complete -c ocx -f -n __ocx_needs_command -a new -d "Force creating a new sandbox for current dir"
complete -c ocx -f -n __ocx_needs_command -a resume -d "Resume an existing sandbox"
complete -c ocx -f -n __ocx_needs_command -a run -d "Run a headless opencode prompt without TUI"
complete -c ocx -f -n __ocx_needs_command -a exec -d "Run a one-off CLI command inside the sandbox"
complete -c ocx -f -n __ocx_needs_command -a shell -d "Open an interactive shell inside a sandbox"
complete -c ocx -f -n __ocx_needs_command -a ls -d "List all sbx sandboxes"
complete -c ocx -f -n __ocx_needs_command -a list -d "List all sbx sandboxes"
complete -c ocx -f -n __ocx_needs_command -a stop -d "Stop running sandbox(es)"
complete -c ocx -f -n __ocx_needs_command -a rm -d "Stop and remove a sandbox"

# Sandbox name completions for resume, shell, and rm
complete -c ocx -f -n "__fish_seen_subcommand_from resume shell rm" -a "(__ocx_sandboxes)"

# Running sandbox name completions for stop
complete -c ocx -f -n "__fish_seen_subcommand_from stop" -a "(__ocx_running_sandboxes)"

# Delegate completions for TUI flags, `ocx new`, and `ocx --` to `opencode`
complete -c ocx -f -n __ocx_completing_opencode_tui -a "(
    set -l prefix (__ocx_opencode_tui_args)
    set -l cur (commandline -ct)
    if test -n \"\$prefix\"
        complete -C \"opencode \$prefix \$cur\"
    else
        complete -C \"opencode \$cur\"
    end
)"

# Delegate completions for `ocx run` to `opencode run`
complete -c ocx -f -n __ocx_completing_opencode_run -a "(
    set -l prefix (__ocx_opencode_run_args)
    set -l cur (commandline -ct)
    if test -n \"\$prefix\"
        complete -C \"opencode run \$prefix \$cur\"
    else
        complete -C \"opencode run \$cur\"
    end
)"