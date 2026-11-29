function opencode --description "Run sbx devex-opencode sandbox if available, otherwise local opencode"
    if test -n "$SBX_OPENCODE_KIT"
        set sbx_kit "$SBX_OPENCODE_KIT"
    end

    switch "$argv[1]"
        case --local -l
            command opencode $argv[2..-1]

        case --resume -r
            if not type -q sbx
                echo "Error: sbx is not installed or not in PATH." >&2
                return 1
            end

            if test -n "$argv[2]"
                sbx run --name $argv[2] $argv[3..-1]
                return $status
            end

            set -l sandboxes (sbx ls | awk '$1 != "" && $1 != "SANDBOX" {print $1}')
            if test (count $sandboxes) -eq 0
                echo "No existing sbx sandboxes found." >&2
                return 1
            end

            echo "Select sandbox to resume:"
            for i in (seq (count $sandboxes))
                echo "  $i) $sandboxes[$i]"
            end
            read -l -P "Choice [1-"(count $sandboxes)", default 1]: " choice
            if test $status -ne 0
                return 130
            end

            if test -z "$choice"
                set choice 1
            end

            if string match -qr '^[0-9]+$' -- "$choice"; and test "$choice" -ge 1 -a "$choice" -le (count $sandboxes)
                sbx run --name $sandboxes[$choice]
            else
                echo "Invalid selection." >&2
                return 1
            end

        case --sbx -s
            if type -q sbx
                sbx run $sbx_kit $argv[2..-1]
            else
                echo "Error: sbx is not installed or not in PATH." >&2
                return 1
            end

        case '*'
            if type -q sbx
                sbx run $sbx_kit $argv
            else
                command opencode $argv
            end
    end
end

