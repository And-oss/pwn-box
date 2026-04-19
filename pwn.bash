# Usage: source this file from ~/.bashrc or ~/.zshrc
#        export PWN_DIR=/path/to/pwn-box

pwn() {
    local dir="${PWN_DIR:-$HOME/pwn-box}"
    local profile="pwn"
    local ctx="colima-${profile}"
    local cpu="${PWN_VM_CPU:-4}"
    local mem="${PWN_VM_MEM:-6}"
    local disk="${PWN_VM_DISK:-40}"
    local arch="${PWN_VM_ARCH:-x86_64}"
    local vmtype="${PWN_VM_TYPE:-qemu}"

    if [[ ! -f "$dir/docker-compose.yml" ]]; then
        echo "pwn-box not found at $dir"
        echo "Set PWN_DIR, e.g.: export PWN_DIR=~/pwn-box"
        return 1
    fi

    local d="docker --context $ctx"
    if ! command -v colima >/dev/null; then
        d="docker"
        ctx="default"
    fi

    _pwn_vm_running() {
        colima status --profile "$profile" 2>&1 | grep -q "Running"
    }

    _pwn_ensure_vm() {
        command -v colima >/dev/null || return 0
        _pwn_vm_running && return 0
        echo "Starting colima VM (profile=$profile arch=$arch)..."
        colima start --profile "$profile" --arch "$arch" --vm-type="$vmtype" \
            --cpu "$cpu" --memory "$mem" --disk "$disk"
    }

    _pwn_is_running() {
        $d ps --format '{{.Names}}' 2>/dev/null | grep -q '^pwn-box$'
    }

    local cmd="${1:-start}"
    case "$cmd" in
        build)
            _pwn_ensure_vm || return 1
            $d compose -f "$dir/docker-compose.yml" build
            ;;
        stop)
            $d stop pwn-box 2>/dev/null
            $d rm pwn-box 2>/dev/null
            echo "Done."
            ;;
        restart)
            pwn stop && pwn start
            ;;
        status)
            echo "── colima VM (profile: $profile) ──"
            if command -v colima >/dev/null; then
                colima status --profile "$profile" 2>&1 | sed 's/^/  /'
            else
                echo "  colima not installed (Linux-native docker)"
            fi
            echo
            echo "── pwn-box container ──"
            if _pwn_is_running; then
                $d ps --filter name=pwn-box --format "  {{.Status}} | {{.Image}}"
            else
                echo "  not running"
            fi
            ;;
        shell)   _pwn_is_running && $d exec -it pwn-box bash || echo "not running";;
        attach)  _pwn_is_running && $d exec -it pwn-box tmux attach -t pwn || echo "not running";;
        window)
            if _pwn_is_running; then
                $d exec -it pwn-box tmux new-window -t pwn
                $d exec -it pwn-box tmux attach -t pwn
            else echo "not running"; fi ;;
        logs)    _pwn_is_running && $d logs -f pwn-box;;
        vm)
            case "${2:-start}" in
                start)   _pwn_ensure_vm ;;
                stop)    colima stop    --profile "$profile" ;;
                restart) colima stop    --profile "$profile"; _pwn_ensure_vm ;;
                status)  colima status  --profile "$profile" ;;
                ssh)     colima ssh     --profile "$profile" ;;
                delete)
                    read -rp "Delete colima '$profile' VM? [y/N] " c
                    [[ $c == y || $c == Y ]] && colima delete --profile "$profile" --force ;;
                *)       echo "Usage: pwn vm [start|stop|restart|status|ssh|delete]" ;;
            esac ;;
        config)
            echo "PWN_DIR        = $dir"
            echo "profile        = $profile"
            echo "docker context = $ctx"
            echo "VM: arch=$arch type=$vmtype cpu=$cpu mem=${mem}G disk=${disk}G"
            ;;
        help|-h|--help)
            cat <<EOF
Usage: pwn [command]

Container:  (no args)  build  stop  restart  status  shell  attach  window  logs
VM:         vm [start|stop|restart|status|ssh|delete]
Config:     config  help

Multi-terminal:
  T1: pwn           T2: pwn attach   (shared tmux)
  T1: pwn           T2: pwn window   (independent tmux window)
  T1: pwn           T2: pwn shell    (plain bash)
EOF
            ;;
        start|"")
            _pwn_ensure_vm || return 1
            if _pwn_is_running; then
                $d exec -it pwn-box tmux attach -t pwn
            else
                $d rm pwn-box 2>/dev/null
                echo "Starting pwn-box..."
                $d compose -f "$dir/docker-compose.yml" up -d
                sleep 1
                $d exec -it pwn-box tmux attach -t pwn
            fi ;;
        *)
            echo "Unknown command: $cmd"
            echo "Run 'pwn help'"
            return 1 ;;
    esac
}
