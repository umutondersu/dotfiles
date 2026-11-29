function ocx --description "Smart launcher and manager for sbx OpenCode sandboxes"
    # Helper to verify sbx daemon and kit configuration
    function __check_sbx
        if not type -q sbx; or not sbx ls >/dev/null 2>&1
            echo "Error: sbx is not installed or daemon is not running." >&2
            return 1
        end
        if test -z "$SBX_OPENCODE_KIT"
            echo "Error: SBX_OPENCODE_KIT is not set." >&2
            return 1
        end
    end

    # Helper to collect extra sbx run flags (uses --env=KEY so sbx never treats KEY as a workspace path)
    function __sbx_run_env_flags
        if set -q AZURE_DEVOPS_EXT_PAT; and test -n "$AZURE_DEVOPS_EXT_PAT"
            echo "--env=AZURE_DEVOPS_EXT_PAT"
        end
    end

    # Helper to prefix commands inside sbx exec with host env vars
    function __sbx_exec_env_prefix
        if set -q AZURE_DEVOPS_EXT_PAT; and test -n "$AZURE_DEVOPS_EXT_PAT"
            echo env
            echo "AZURE_DEVOPS_EXT_PAT=$AZURE_DEVOPS_EXT_PAT"
        end
    end

    # Helper to find an existing sandbox matching $PWD or any parent directory
    function __find_parent_sbx
        set -l cwd (pwd -P)
        set -l best_name ""
        set -l best_len 0

        for line in (sbx ls 2>/dev/null | awk '$1 != "" && $1 != "SANDBOX" {print $1 "\t" $(NF-1)}')
            set -l parts (string split \t -- $line)
            set -l name $parts[1]
            set -l ws $parts[2]

            # Expand leading ~ to $HOME and resolve real path without changing shell $PWD
            set ws (string replace -r '^~' "$HOME" -- "$ws")
            if test -d "$ws"
                set ws (fish -c 'builtin cd -- "$argv[1]" && pwd -P' -- "$ws")
            end

            if test "$cwd" = "$ws"; or string match -q "$ws/*" -- "$cwd"
                set -l len (string length -- "$ws")
                if test $len -gt $best_len
                    set best_len $len
                    set best_name $name
                end
            end
        end

        if test -n "$best_name"
            echo $best_name
            return 0
        end
        return 1
    end

    # Helper to pick a sandbox (uses fzf if available, otherwise numbered menu)
    function __pick_sbx
        set -l rows (sbx ls | awk '$1 != "" && $1 != "SANDBOX" {printf "%s\t(%s)  %s\n", $1, $4, $(NF-1)}')
        if test (count $rows) -eq 0
            echo "No existing sbx sandboxes found." >&2
            return 1
        end

        if type -q fzf
            set -l chosen (printf '%s\n' $rows | fzf --height=40% --reverse --prompt="Sandbox > " | awk -F'\t' '{print $1}')
            if test -n "$chosen"
                echo $chosen
            else
                return 130
            end
        else
            echo "Select sandbox:" >&2
            for i in (seq (count $rows))
                echo "  $i) $rows[$i]" >&2
            end
            read -l -P "Choice [1-"(count $rows)", default 1]: " choice
            if test $status -ne 0
                return 130
            end
            if test -z "$choice"
                set choice 1
            end
            if string match -qr '^[0-9]+$' -- "$choice"
                and test "$choice" -ge 1 -a "$choice" -le (count $rows)
                echo $rows[$choice] | awk -F'\t' '{print $1}'
            else
                echo "Invalid selection." >&2
                return 1
            end
        end
    end

    # Helper to resolve target sandbox for current/parent dir (or pick one) and ensure it is running
    function __ensure_running_sbx
        set -l target (__find_parent_sbx)
        if test -z "$target"
            set target (__pick_sbx); or return $status
        end

        set -l state (sbx ls 2>/dev/null | awk -v name="$target" '$1 == name {print $4}')
        if test "$state" != running
            echo "Starting sandbox: $target..." >&2
            set -l env_flags (__sbx_run_env_flags)
            sbx run --detach $env_flags --name $target >/dev/null 2>&1
        end
        echo $target
    end

    # Helper to run matching parent sandbox TUI or create a new one
    function __run_smart
        set -l parent_sbx (__find_parent_sbx)
        set -l env_flags (__sbx_run_env_flags)

        if test -n "$parent_sbx"
            echo "Resuming existing sandbox: $parent_sbx" >&2
            if test (count $argv) -gt 0
                sbx run --name $parent_sbx $env_flags -- $argv
            else
                sbx run --name $parent_sbx $env_flags
            end
        else
            if test (count $argv) -gt 0
                sbx run $env_flags "$SBX_OPENCODE_KIT" -- $argv
            else
                sbx run $env_flags "$SBX_OPENCODE_KIT"
            end
        end
    end

    switch "$argv[1]"
        case -h --help help
            echo "ocx — Smart launcher and manager for sbx OpenCode sandboxes"
            echo ""
            echo "OpenCode (runs inside current/parent sandbox, or creates one):"
            echo "  ocx                          Launch OpenCode TUI"
            echo "  ocx --prompt \"<prompt>\"      Launch OpenCode TUI with an initial prompt"
            echo "  ocx [opencode-args...]       Pass flags/subcommands directly to opencode (e.g. -c, models)"
            echo "  ocx run <prompt | flags...>  Run a one-off headless prompt without launching TUI"
            echo "  ocx -- <args...>             Force passing args to opencode (escape hatch)"
            echo ""
            echo "Sandbox Management (sbx lifecycle):"
            echo "  ocx new [opencode-args...]   Force creating a new sandbox for current dir"
            echo "  ocx resume [name] [args...]  Resume an existing sandbox (picker if omitted)"
            echo "  ocx shell [name]             Open an interactive shell inside a sandbox"
            echo "  ocx exec <cmd...>            Run a raw CLI command inside the sandbox"
            echo "  ocx ls, list                 List all sbx sandboxes"
            echo "  ocx stop [name]              Stop a sandbox (or all running sandboxes if omitted)"
            echo "  ocx rm [name]                Stop and remove a sandbox (picker if omitted)"
            echo ""
            echo "Other:"
            echo "  ocx -h, --help               Show this help message"
            echo "  SBX_OPENCODE_KIT             Required env var passed to 'sbx run'"
            echo "  AZURE_DEVOPS_EXT_PAT         Forwarded automatically into sandboxes if set"

        case --
            __check_sbx; or return 1
            __run_smart $argv[2..-1]

        case new
            __check_sbx; or return 1
            set -l env_flags (__sbx_run_env_flags)
            if test (count $argv) -gt 1
                sbx run $env_flags "$SBX_OPENCODE_KIT" -- $argv[2..-1]
            else
                sbx run $env_flags "$SBX_OPENCODE_KIT"
            end

        case resume
            set -l target "$argv[2]"
            set -l env_flags (__sbx_run_env_flags)
            if test -z "$target"
                set target (__pick_sbx); or return $status
                sbx run --name $target $env_flags
            else if test (count $argv) -gt 2
                sbx run --name $target $env_flags -- $argv[3..-1]
            else
                sbx run --name $target $env_flags
            end

        case run
            __check_sbx; or return 1
            if test (count $argv) -lt 2
                echo "Usage: ocx run <prompt...>" >&2
                return 1
            end
            set -l target (__ensure_running_sbx); or return $status
            set -l env_prefix (__sbx_exec_env_prefix)
            sbx exec -it $target $env_prefix opencode run $argv[2..-1]

        case exec
            __check_sbx; or return 1
            if test (count $argv) -lt 2
                echo "Usage: ocx exec <command...>" >&2
                return 1
            end
            set -l target (__ensure_running_sbx); or return $status
            set -l env_prefix (__sbx_exec_env_prefix)
            sbx exec -it $target $env_prefix $argv[2..-1]

        case shell
            set -l target "$argv[2]"
            if test -z "$target"
                set target (__pick_sbx); or return $status
            end
            set -l state (sbx ls 2>/dev/null | awk -v name="$target" '$1 == name {print $4}')
            if test "$state" != running
                echo "Starting sandbox: $target..." >&2
                set -l env_flags (__sbx_run_env_flags)
                sbx run --detach $env_flags --name $target >/dev/null 2>&1
            end
            set -l env_prefix (__sbx_exec_env_prefix)
            sbx exec -it $target $env_prefix sh

        case stop
            if test -n "$argv[2]"
                sbx stop $argv[2]
            else
                set -l running (sbx ls | awk '$1 != "" && $1 != "SANDBOX" && $4 == "running" {print $1}')
                if test (count $running) -eq 0
                    echo "No running sandboxes."
                else
                    for s in $running
                        echo "Stopping $s..."
                        sbx stop $s
                    end
                end
            end

        case rm
            set -l target "$argv[2]"
            if test -z "$target"
                set target (__pick_sbx); or return $status
            end
            sbx stop $target 2>/dev/null
            sbx rm --force $target

        case ls list
            sbx ls

        case '*'
            __check_sbx; or return 1
            __run_smart $argv
    end
end