function opencode --description "Run sbx devex-opencode sandbox if available, otherwise local opencode"
    if test -n "$SBX_OPENCODE_KIT"
        set sbx_kit "$SBX_OPENCODE_KIT"
    end

    switch "$argv[1]"
        case --local -l
            command opencode $argv[2..-1]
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
