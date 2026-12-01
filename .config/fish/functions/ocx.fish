function ocx --description "Smart launcher and manager for sbx OpenCode sandboxes"
    # Helper to verify sbx daemon, host settings, and kit configuration
    function __check_sbx
        if not type -q sbx; or not sbx ls >/dev/null 2>&1
            echo "Error: sbx is not installed or daemon is not running." >&2
            return 1
        end
        if test -z "$SBX_OPENCODE_KIT"
            echo "Error: SBX_OPENCODE_KIT is not set." >&2
            return 1
        end
        if test (sbx settings get clipboard.textCopy 2>/dev/null) != true
            sbx settings set clipboard.textCopy true >/dev/null 2>&1
        end
    end

    # Helper to resolve the sbx-mcp config directory (defaults to ~/.config/sbx-mcp)
    function __sbx_mcp_dir
        if set -q SBX_MCP_DIR; and test -n "$SBX_MCP_DIR"
            string replace -r '/+$' '' -- "$SBX_MCP_DIR"
        else
            echo "$HOME/.config/sbx-mcp"
        end
    end

    # Helper to read compacted global OpenCode config JSON from $SBX_MCP_DIR/opencode.json
    function __sbx_opencode_config_content
        set -l global_cfg (__sbx_mcp_dir)"/opencode.json"
        if test -f "$global_cfg"; and type -q jq
            jq -c . "$global_cfg" 2>/dev/null
        end
    end

    # Helper to sync $SBX_MCP_DIR/cli.json (and kv.json fallback) into a sandbox
    function __sbx_sync_cli_config --argument-names target
        if test -z "$target"
            return 0
        end
        set -l cli_cfg (__sbx_mcp_dir)"/cli.json"
        if test -f "$cli_cfg"; and type -q jq
            set -l compacted (jq -c . "$cli_cfg" 2>/dev/null)
            set -l theme_name (jq -r '.theme.name // .theme // empty' "$cli_cfg" 2>/dev/null)
            if test -n "$compacted"
                sbx exec "$target" sh -c '
                    mkdir -p ~/.config/opencode ~/.local/state/opencode
                    printf "%s\n" "$1" > ~/.config/opencode/cli.json
                    if [ -n "$2" ] && [ ! -f ~/.local/state/opencode/kv.json ]; then
                        printf "{\"theme\":\"%s\"}\n" "$2" > ~/.local/state/opencode/kv.json
                    fi
                ' _ "$compacted" "$theme_name" </dev/null >/dev/null 2>&1
            end
        end
    end

    # Helper to save extra workspace specs inside the sandbox for future expansions
    function __sbx_save_workspaces --argument-names target
        set -l specs $argv[2..-1]
        if test -z "$target" -o (count $specs) -eq 0
            return 0
        end
        set -l payload (string join \n -- $specs)
        sbx exec "$target" sh -c '
            mkdir -p ~/.local/share/opencode
            printf "%s\n" "$1" > ~/.local/share/opencode/ocx-workspaces
        ' _ "$payload" </dev/null >/dev/null 2>&1
    end

    # Helper to read previously saved extra workspace specs from a running sandbox
    function __sbx_load_workspaces --argument-names target
        if test -z "$target"
            return 0
        end
        sbx exec "$target" sh -c '
            if [ -f ~/.local/share/opencode/ocx-workspaces ]; then
                cat ~/.local/share/opencode/ocx-workspaces
            fi
        ' </dev/null 2>/dev/null | string match -rv '^\s*$'
    end

    # Helper to backup OpenCode chats & state from a running sandbox to a host tarball
    function __sbx_backup_chats --argument-names target archive_path
        sbx exec "$target" sh -c '
            cd "$HOME" || exit 1
            paths=""
            [ -d .local/share/opencode ] && paths="$paths .local/share/opencode"
            [ -d .local/state/opencode ] && paths="$paths .local/state/opencode"
            if [ -n "$paths" ]; then
                tar -cf - $paths 2>/dev/null
            fi
        ' </dev/null >"$archive_path" 2>/dev/null
    end

    # Helper to restore OpenCode chats & state from a host tarball into a running sandbox
    function __sbx_restore_chats --argument-names target archive_path
        if test -s "$archive_path"
            sbx exec -i "$target" sh -c 'cd "$HOME" && tar -xf - 2>/dev/null' <"$archive_path" >/dev/null 2>&1
        end
    end

    # Helper to collect extra sbx run flags
    function __sbx_run_env_flags
        set -l cfg_json (__sbx_opencode_config_content)
        if test -n "$cfg_json"
            echo "--env=OPENCODE_CONFIG_CONTENT=$cfg_json"
        end
    end

    # Helper to normalize PATH[:TARGET][:ro] specs for 'sbx run' positional workspace arguments
    function __resolve_ws_spec --argument-names spec
        set -l path_part "$spec"
        set -l ro_suffix ""
        if string match -qr ':ro$' -- "$path_part"
            set ro_suffix ":ro"
            set path_part (string replace -r ':ro$' '' -- "$path_part")
        else if string match -qr ':rw$' -- "$path_part"
            set path_part (string replace -r ':rw$' '' -- "$path_part")
        end

        set -l target_suffix ""
        if string match -qr ':/.*$' -- "$path_part"
            set target_suffix (string match -r ':/.*$' -- "$path_part")[1]
            set path_part (string replace -r ':/.*$' '' -- "$path_part")
        end

        set path_part (string replace -r '^~' "$HOME" -- "$path_part")
        if test -d "$path_part"
            set path_part (fish -c 'builtin cd -- "$argv[1]" && pwd -P' -- "$path_part")
        else if test -e "$path_part"
            set -l dir_part (fish -c 'builtin cd -- (dirname -- "$argv[1]") && pwd -P' -- "$path_part")
            set path_part "$dir_part/"(basename -- "$path_part")
        else
            echo "Error: Workspace path does not exist: $path_part" >&2
            return 1
        end
        echo "$path_part$target_suffix$ro_suffix"
    end

    # Helper to deduplicate workspace specs (keeping latest mode/target if re-specified)
    function __merge_ws_specs
        set -l merged_paths
        set -l merged_specs
        for spec in $argv
            set -l p (string replace -r '(:ro|:/.*)$' '' -- "$spec")
            set -l idx (contains -i -- "$p" $merged_paths)
            if test -n "$idx"
                set merged_specs[$idx] "$spec"
            else
                set -a merged_paths "$p"
                set -a merged_specs "$spec"
            end
        end
        if test (count $merged_specs) -gt 0
            printf '%s\n' $merged_specs
        end
    end

    # Helper to read enabled MCP server names from $SBX_MCP_DIR/servers.json
    function __sbx_desired_mcps
        set -l cfg (__sbx_mcp_dir)"/servers.json"
        if test -f "$cfg"; and type -q jq
            jq -r 'to_entries[] | select(.value.enabled != false) | .key' "$cfg"
        end
    end

    # Helper to emit --static-mcp=... flags when creating a brand-new sandbox
    function __sbx_static_mcp_flags
        set -l desired (__sbx_desired_mcps)
        if test (count $desired) -gt 0
            set -l registered (sbx mcp ls </dev/null 2>/dev/null | awk 'NR > 1 && $1 != "" && $1 !~ /^(NAME|MCP|No)$/ {print $1}')
            set -l ready
            for m in $desired
                if contains -- "$m" $registered
                    set -a ready "$m"
                end
            end
            if test (count $ready) -gt 0
                echo "--static-mcp="(string join ',' -- $ready)
            end
        end
    end

    # Helper to prefix commands inside sbx exec with host env vars
    function __sbx_exec_env_prefix
        set -l cfg_json (__sbx_opencode_config_content)
        if test -n "$cfg_json"
            echo env
            echo "OPENCODE_CONFIG_CONTENT=$cfg_json"
        end
    end

    # Helper to find an existing sandbox matching $PWD or any parent directory (returns "name\tworkspace")
    function __find_parent_sbx_info
        set -l cwd (pwd -P)
        set -l best_name ""
        set -l best_ws ""
        set -l best_len 0

        for line in (sbx ls 2>/dev/null | awk '
            $1 != "" && $1 != "SANDBOX" {
                ws = $(NF-1)
                for (i = 2; i <= NF; i++) {
                    if ($i ~ /^(~\/|\/)/) {
                        ws = $i
                        break
                    }
                }
                sub(/,+$/, "", ws)
                print $1 "\t" ws
            }
        ')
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
                    set best_ws $ws
                end
            end
        end

        if test -n "$best_name"
            printf "%s\t%s\n" "$best_name" "$best_ws"
            return 0
        end
        return 1
    end

    function __find_parent_sbx
        set -l info (__find_parent_sbx_info); or return 1
        echo (string split \t -- "$info")[1]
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
        __sbx_sync_cli_config "$target"
        echo $target
    end

    # Helper to parse -w / --workspace flags using switch (avoids POSIX test flag collisions)
    function __parse_ws_and_oc_args
        set -l i 1
        set -l argc (count $argv)
        while test $i -le $argc
            set -l arg "$argv[$i]"
            switch "$arg"
                case --
                    if test $i -lt $argc
                        for rem in $argv[(math $i + 1)..$argc]
                            echo "OC:$rem"
                        end
                    end
                    break
                case -w --workspace
                    set i (math $i + 1)
                    if test $i -gt $argc
                        echo "Error: $arg requires a directory path." >&2
                        return 1
                    end
                    set -l resolved (__resolve_ws_spec "$argv[$i]"); or return 1
                    echo "WS:$resolved"
                case '--workspace=*'
                    set -l val (string replace -- '--workspace=' '' "$arg")
                    set -l resolved (__resolve_ws_spec "$val"); or return 1
                    echo "WS:$resolved"
                case '-w*'
                    set -l val (string sub -s 3 -- "$arg")
                    set -l resolved (__resolve_ws_spec "$val"); or return 1
                    echo "WS:$resolved"
                case '*'
                    echo "OC:$arg"
            end
            set i (math $i + 1)
        end
    end

    # Helper to create a brand-new sandbox detached, sync cli.json, and attach TUI
    function __create_and_run_sbx
        set -l parsed (__parse_ws_and_oc_args $argv); or return 1
        set -l extra_specs
        set -l oc_args
        for item in $parsed
            if string match -q 'WS:*' -- "$item"
                set -a extra_specs (string sub -s 4 -- "$item")
            else if string match -q 'OC:*' -- "$item"
                set -a oc_args (string sub -s 4 -- "$item")
            end
        end

        set extra_specs (__merge_ws_specs $extra_specs)
        set -l ws_positional
        if test (count $extra_specs) -gt 0
            set ws_positional (pwd -P) $extra_specs
        end

        set -l env_flags (__sbx_run_env_flags)
        set -l mcp_flags (__sbx_static_mcp_flags)

        sbx run --detach $env_flags $mcp_flags "$SBX_OPENCODE_KIT" $ws_positional >/dev/null
        set -l new_sbx (__find_parent_sbx)

        if test -n "$new_sbx"
            __sbx_save_workspaces "$new_sbx" $extra_specs
            __sbx_sync_cli_config "$new_sbx"
            if test (count $oc_args) -gt 0
                sbx run --name $new_sbx $env_flags -- $oc_args
            else
                sbx run --name $new_sbx $env_flags
            end
        else
            if test (count $oc_args) -gt 0
                sbx run $env_flags $mcp_flags "$SBX_OPENCODE_KIT" $ws_positional -- $oc_args
            else
                sbx run $env_flags $mcp_flags "$SBX_OPENCODE_KIT" $ws_positional
            end
        end
    end

    # Helper to recreate an existing sandbox with additional workspace mounts while migrating chats
    function __recreate_with_workspaces --argument-names target primary_ws
        set -l rest $argv[3..-1]
        set -l new_specs
        set -l oc_args
        for item in $rest
            if string match -q 'WS:*' -- "$item"
                set -a new_specs (string sub -s 4 -- "$item")
            else if string match -q 'OC:*' -- "$item"
                set -a oc_args (string sub -s 4 -- "$item")
            end
        end

        set -l env_flags (__sbx_run_env_flags)
        set -l state (sbx ls 2>/dev/null | awk -v name="$target" '$1 == name {print $4}')
        if test "$state" != running
            echo "Starting $target to read chats & workspace state..." >&2
            sbx run --detach $env_flags --name "$target" >/dev/null 2>&1
        end

        set -l prev_specs (__sbx_load_workspaces "$target")
        set -l merged_specs (__merge_ws_specs $prev_specs $new_specs)

        # Exclude primary_ws from extra positional mounts
        set -l final_specs
        for s in $merged_specs
            set -l p (string replace -r '(:ro|:/.*)$' '' -- "$s")
            if test "$p" != "$primary_ws"
                set -a final_specs "$s"
            end
        end

        set -l backup_tar (mktemp /tmp/ocx-chat-backup.XXXXXX.tar)
        echo "Migrating OpenCode chats & adding workspace mounts to '$target'..." >&2
        __sbx_backup_chats "$target" "$backup_tar"

        sbx stop "$target" >/dev/null 2>&1
        sbx rm --force "$target" >/dev/null 2>&1

        set -l mcp_flags (__sbx_static_mcp_flags)

        # Recreate from primary_ws with positional workspace paths after $SBX_OPENCODE_KIT
        if not fish -c 'builtin cd -- "$argv[1]" && sbx run --detach $argv[2..-1] >/dev/null' -- "$primary_ws" $env_flags $mcp_flags "$SBX_OPENCODE_KIT" "$primary_ws" $final_specs
            echo "Error: Failed to recreate sandbox. Chat backup preserved at: $backup_tar" >&2
            return 1
        end

        set -l recreated (__find_parent_sbx)
        if test -n "$recreated"
            __sbx_restore_chats "$recreated" "$backup_tar"
            rm -f "$backup_tar"
            __sbx_save_workspaces "$recreated" $final_specs
            __sbx_sync_cli_config "$recreated"
            echo "Ready: $recreated (extra mounts: "(string join ", " -- $final_specs)")" >&2
            if test (count $oc_args) -gt 0
                sbx run --name "$recreated" $env_flags -- $oc_args
            else
                sbx run --name "$recreated" $env_flags
            end
        else
            echo "Error: Could not find recreated sandbox. Chat backup preserved at: $backup_tar" >&2
            return 1
        end
    end

    # Helper to run matching parent sandbox TUI, expand its workspaces if -w passed, or create a new one
    function __run_smart
        set -l parsed (__parse_ws_and_oc_args $argv); or return 1
        set -l ws_items
        set -l oc_args
        for item in $parsed
            if string match -q 'WS:*' -- "$item"
                set -a ws_items "$item"
            else if string match -q 'OC:*' -- "$item"
                set -a oc_args (string sub -s 4 -- "$item")
            end
        end

        set -l parent_info (__find_parent_sbx_info)
        set -l env_flags (__sbx_run_env_flags)

        if test -n "$parent_info"
            set -l parts (string split \t -- "$parent_info")
            set -l parent_sbx "$parts[1]"
            set -l primary_ws "$parts[2]"

            if test (count $ws_items) -gt 0
                __recreate_with_workspaces "$parent_sbx" "$primary_ws" $parsed
            else
                echo "Resuming existing sandbox: $parent_sbx" >&2
                __sbx_sync_cli_config "$parent_sbx"
                if test (count $oc_args) -gt 0
                    sbx run --name "$parent_sbx" $env_flags -- $oc_args
                else
                    sbx run --name "$parent_sbx" $env_flags
                end
            end
        else
            __create_and_run_sbx $argv
        end
    end

    switch "$argv[1]"
        case -h --help help
            set -l mcp_dir (__sbx_mcp_dir)
            echo "ocx — Smart launcher and manager for sbx OpenCode sandboxes"
            echo ""
            echo "OpenCode (runs inside current/parent sandbox, or creates one):"
            echo "  ocx                          Launch OpenCode TUI"
            echo "  ocx -w <dir[:ro]> [-c]       Mount extra dir(s) (migrates chats if sandbox exists)"
            echo "  ocx --prompt \"<prompt>\"      Launch OpenCode TUI with an initial prompt"
            echo "  ocx [opencode-args...]       Pass flags/subcommands directly to opencode (e.g. -c, models)"
            echo "  ocx run <prompt | flags...>  Run a one-off headless prompt without launching TUI"
            echo "  ocx -- <args...>             Force passing args to opencode (escape hatch)"
            echo ""
            echo "Sandbox & MCP Management (sbx lifecycle):"
            echo "  ocx add-dir <dir[:ro]>...    Add directory mount(s) to current sandbox (preserves chats)"
            echo "  ocx new [-w <dir[:ro]>...]   Force creating a clean sandbox (no chat migration)"
            echo "  ocx resume [name] [args...]  Resume an existing sandbox (picker if omitted)"
            echo "  ocx shell [name]             Open an interactive shell inside a sandbox"
            echo "  ocx exec <cmd...>            Run a raw CLI command inside the sandbox"
            echo "  ocx mcp-sync [--force] [sbx] Sync servers.json to host & sandbox"
            echo "  ocx ls, list                 List all sbx sandboxes"
            echo "  ocx stop [name]              Stop a sandbox (or all running sandboxes if omitted)"
            echo "  ocx rm [name]                Stop and remove a sandbox (picker if omitted)"
            echo "  ocx docs                     Render README.md from config directory"
            echo ""
            echo "Environment & Configuration:"
            echo "  SBX_OPENCODE_KIT             Required env var passed to 'sbx run'"
            echo "  SBX_MCP_DIR                  Config directory (current: $mcp_dir)"
            echo "  $mcp_dir/opencode.json       Global OpenCode config injected into sandboxes"
            echo "  $mcp_dir/cli.json            Global OpenCode CLI/TUI config synced into sandboxes"
            echo "  $mcp_dir/servers.json        Declarative MCP server definitions"

        case --
            __check_sbx; or return 1
            __run_smart -- $argv[2..-1]

        case add-dir
            __check_sbx; or return 1
            if test (count $argv) -lt 2
                echo "Usage: ocx add-dir <dir[:ro]>... [opencode-args...]" >&2
                return 1
            end
            set -l smart_args
            set -l has_dir 0
            for a in $argv[2..-1]
                switch "$a"
                    case '-*'
                        set -a smart_args "$a"
                    case '*'
                        set -a smart_args -w "$a"
                        set has_dir 1
                end
            end
            if test $has_dir -eq 0
                echo "Usage: ocx add-dir <dir[:ro]>... [opencode-args...]" >&2
                return 1
            end
            __run_smart $smart_args

        case new
            __check_sbx; or return 1
            __create_and_run_sbx $argv[2..-1]

        case resume
            __check_sbx; or return 1
            set -l target "$argv[2]"
            set -l env_flags (__sbx_run_env_flags)
            if test -z "$target"
                set target (__pick_sbx); or return $status
            end
            __sbx_sync_cli_config "$target"
            if test (count $argv) -gt 2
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

        case mcp-sync
            if not type -q sbx; or not sbx ls >/dev/null 2>&1
                echo "Error: sbx is not installed or daemon is not running." >&2
                return 1
            end
            if not type -q jq
                echo "Error: jq is required for 'ocx mcp-sync'." >&2
                return 1
            end

            set -l cfg (__sbx_mcp_dir)"/servers.json"
            if not test -f "$cfg"
                echo "Error: Missing $cfg" >&2
                return 1
            end

            set -l force 0
            set -l target (__find_parent_sbx)
            for arg in $argv[2..-1]
                switch "$arg"
                    case --force -f
                        set force 1
                    case '*'
                        if test -z "$target"
                            set target "$arg"
                        end
                end
            end

            set -l desired (__sbx_desired_mcps)

            # 1. Remove any registered MCPs not enabled in servers.json
            for existing in (sbx mcp ls </dev/null 2>/dev/null | awk 'NR > 1 && $1 != "" && $1 !~ /^(NAME|MCP|No)$/ {print $1}')
                if not contains -- "$existing" $desired
                    echo "Removing MCP: $existing"
                    if test -n "$target"
                        sbx mcp unload "$existing" --sandbox "$target" </dev/null >/dev/null 2>&1
                    end
                    sbx mcp rm "$existing" </dev/null >/dev/null 2>&1
                end
            end

            # 2. Register and load each enabled MCP
            for name in $desired
                set -l type (jq -r --arg k "$name" '.[$k].type' "$cfg")
                echo "Syncing MCP: $name ($type)..."

                if test "$type" = remote
                    set -l url (jq -r --arg k "$name" '.[$k].url' "$cfg")
                    set -l already_added (sbx mcp ls </dev/null 2>/dev/null | awk -v n="$name" '$1 == n {print $1}')
                    if test -z "$already_added"; or test $force -eq 1
                        if test -n "$target"
                            sbx mcp unload "$name" --sandbox "$target" </dev/null >/dev/null 2>&1
                        end
                        sbx mcp rm "$name" </dev/null >/dev/null 2>&1
                        sbx mcp add "$name" --url "$url"
                    end

                else if contains -- "$type" npm docker
                    set -l docker_args run -i --rm

                    if test "$type" = npm
                        set -a docker_args -v "sbx-npm-cache:/root/.npm"
                    end

                    # Expand env vars (e.g. $AZURE_DEVOPS_EXT_PAT) from current Fish shell
                    for kv in (jq -r --arg k "$name" '.[$k].env // {} | to_entries[] | "\(.key)=\(.value)"' "$cfg")
                        set -l parts (string split -m 1 '=' -- "$kv")
                        set -l val $parts[2]
                        if string match -q '$*' -- "$val"
                            set -l varname (string sub -s 2 -- "$val")
                            set val $$varname
                        end
                        set -a docker_args -e "$parts[1]=$val"
                    end

                    if test "$type" = npm
                        set -l pkg (jq -r --arg k "$name" '.[$k].package' "$cfg")
                        set -a docker_args "node:22-alpine" npx -y "$pkg"
                    else
                        set -l image (jq -r --arg k "$name" '.[$k].image' "$cfg")
                        set -a docker_args "$image"
                    end

                    for a in (jq -r --arg k "$name" '.[$k].args // [] | .[]' "$cfg")
                        set -a docker_args "$a"
                    end

                    set -l joined_args (string join ',' -- $docker_args)
                    if test -n "$target"
                        sbx mcp unload "$name" --sandbox "$target" </dev/null >/dev/null 2>&1
                    end
                    sbx mcp rm "$name" </dev/null >/dev/null 2>&1
                    sbx mcp add "$name" --command docker --args "$joined_args" </dev/null
                end

                if test -n "$target"
                    sbx mcp load "$name" --sandbox "$target" </dev/null
                end
            end

        case shell
            __check_sbx; or return 1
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
            __sbx_sync_cli_config "$target"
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

        case docs doc
            set -l readme (__sbx_mcp_dir)"/README.md"
            if test -f "$readme"
                if type -q glow
                    glow "$readme"
                else if type -q bat
                    bat "$readme"
                else
                    cat "$readme"
                end
            else
                echo "No README.md found at $readme" >&2
                return 1
            end

        case '*'
            __check_sbx; or return 1
            __run_smart $argv
    end
end
