function pwn --description "Launch or attach to pwn-box container (isolated colima profile)"
    set -l dir (set -q PWN_DIR; and echo $PWN_DIR; or echo "$HOME/pwn-box")

    set -l COLIMA_PROFILE pwn
    set -l DOCKER_CTX colima-$COLIMA_PROFILE

    set -l VM_CPU    (set -q PWN_VM_CPU;    and echo $PWN_VM_CPU;    or echo 4)
    set -l VM_MEM    (set -q PWN_VM_MEM;    and echo $PWN_VM_MEM;    or echo 6)
    set -l VM_DISK   (set -q PWN_VM_DISK;   and echo $PWN_VM_DISK;   or echo 40)
    set -l VM_ARCH   (set -q PWN_VM_ARCH;   and echo $PWN_VM_ARCH;   or echo x86_64)
    set -l VM_TYPE   (set -q PWN_VM_TYPE;   and echo $PWN_VM_TYPE;   or echo qemu)

    if not test -f "$dir/docker-compose.yml"
        echo "pwn-box not found at $dir"
        echo "Clone the repo and set PWN_DIR:"
        echo "  git clone https://github.com/YOUR_USER/pwn-box ~/pwn-box"
        echo "  set -Ux PWN_DIR ~/pwn-box"
        return 1
    end


    function __pwn_docker --inherit-variable DOCKER_CTX
        docker --context $DOCKER_CTX $argv
    end

    function __pwn_compose --inherit-variable DOCKER_CTX --inherit-variable dir
        docker --context $DOCKER_CTX compose -f "$dir/docker-compose.yml" $argv
    end

    function __pwn_vm_running --inherit-variable COLIMA_PROFILE
        colima status --profile $COLIMA_PROFILE 2>&1 | grep -q "Running"
    end

    function __pwn_vm_exists --inherit-variable COLIMA_PROFILE
        colima list 2>/dev/null | awk 'NR>1 {print $1}' | grep -qx $COLIMA_PROFILE
    end

    function __pwn_is_running --inherit-variable DOCKER_CTX
        docker --context $DOCKER_CTX ps --format '{{.Names}}' 2>/dev/null | grep -q '^pwn-box$'
    end

    function __pwn_require_running
        if not __pwn_is_running
            echo "pwn-box is not running. Start it with: pwn"
            return 1
        end
    end

    function __pwn_ensure_vm --inherit-variable COLIMA_PROFILE --inherit-variable VM_ARCH --inherit-variable VM_TYPE --inherit-variable VM_CPU --inherit-variable VM_MEM --inherit-variable VM_DISK
        if not type -q colima
            echo "colima is not installed. brew install colima"
            return 1
        end
        if __pwn_vm_running
            return 0
        end
        echo "Starting colima VM (profile=$COLIMA_PROFILE arch=$VM_ARCH type=$VM_TYPE)..."
        colima start --profile $COLIMA_PROFILE \
            --arch $VM_ARCH --vm-type=$VM_TYPE \
            --cpu $VM_CPU --memory $VM_MEM --disk $VM_DISK
    end


    switch "$argv[1]"
        case build
            __pwn_ensure_vm; or return 1
            echo "Building pwn-box..."
            __pwn_compose build

        case stop
            echo "Stopping pwn-box..."
            __pwn_docker stop pwn-box 2>/dev/null
            __pwn_docker rm pwn-box 2>/dev/null
            echo "Done."

        case restart
            pwn stop
            pwn start

        case status
            echo "── colima VM (profile: $COLIMA_PROFILE) ──"
            if type -q colima
                colima status --profile $COLIMA_PROFILE 2>&1 | sed 's/^/  /'
            else
                echo "  colima not installed"
            end
            echo ""
            echo "── pwn-box container ──"
            if __pwn_is_running
                __pwn_docker ps --filter name=pwn-box \
                    --format "  status:  {{.Status}}\n  image:   {{.Image}}\n  context: $DOCKER_CTX"
            else
                echo "  not running"
            end
            echo ""
            echo "── docker context ──"
            echo "  using: $DOCKER_CTX"

        case shell
            __pwn_require_running; and __pwn_docker exec -it pwn-box bash

        case attach
            __pwn_require_running; and __pwn_docker exec -it pwn-box tmux attach -t pwn

        case window
            if __pwn_require_running
                __pwn_docker exec -it pwn-box tmux new-window -t pwn
                __pwn_docker exec -it pwn-box tmux attach -t pwn
            end

        case logs
            __pwn_require_running; and __pwn_docker logs -f pwn-box

        case vm
            if not type -q colima
                echo "colima is not installed. brew install colima"
                return 1
            end
            switch "$argv[2]"
                case start ''
                    __pwn_ensure_vm
                case stop
                    colima stop --profile $COLIMA_PROFILE
                case status
                    colima status --profile $COLIMA_PROFILE
                case restart
                    colima stop --profile $COLIMA_PROFILE
                    __pwn_ensure_vm
                case delete
                    echo "This will delete the '$COLIMA_PROFILE' colima VM and all its data."
                    read -P "Continue? [y/N] " confirm
                    if test "$confirm" = y -o "$confirm" = Y
                        colima delete --profile $COLIMA_PROFILE --force
                    end
                case ssh
                    colima ssh --profile $COLIMA_PROFILE
                case '*'
                    echo "Usage: pwn vm [start|stop|restart|status|delete|ssh]"
            end

        case config
            echo "── pwn config ──"
            echo "  PWN_DIR        = $dir"
            echo "  profile        = $COLIMA_PROFILE (colima)"
            echo "  docker context = $DOCKER_CTX"
            echo ""
            echo "  VM arch        = $VM_ARCH     (PWN_VM_ARCH)"
            echo "  VM type        = $VM_TYPE     (PWN_VM_TYPE)"
            echo "  VM cpu         = $VM_CPU      (PWN_VM_CPU)"
            echo "  VM memory      = $VM_MEM GB   (PWN_VM_MEM)"
            echo "  VM disk        = $VM_DISK GB  (PWN_VM_DISK)"
            echo ""
            echo "Override any value with: set -Ux PWN_VM_MEM 8  (etc.)"

        case help
            echo "Usage: pwn [command]"
            echo ""
            echo "Container:"
            echo "  (none)        Start pwn-box (boots VM if needed) or attach"
            echo "  build         Rebuild the image"
            echo "  stop          Stop and remove the container"
            echo "  restart       Restart the container"
            echo "  status        Show VM + container status"
            echo "  shell         Standalone bash shell in the box"
            echo "  attach        Attach to tmux session (shared view)"
            echo "  window        New tmux window in same session"
            echo "  logs          Follow container logs"
            echo ""
            echo "VM (colima profile '$COLIMA_PROFILE'):"
            echo "  vm start      Start the VM"
            echo "  vm stop       Stop the VM"
            echo "  vm restart    Restart the VM"
            echo "  vm status     VM status"
            echo "  vm ssh        SSH into the VM"
            echo "  vm delete     Destroy the VM (with confirmation)"
            echo ""
            echo "Config:"
            echo "  config        Show current configuration"
            echo "  help          This help"
            echo ""
            echo "Multi-terminal:"
            echo "  T1: pwn           T2: pwn attach   (shared tmux)"
            echo "  T1: pwn           T2: pwn window   (independent tmux window)"
            echo "  T1: pwn           T2: pwn shell    (plain bash)"

        case '' start
            __pwn_ensure_vm; or return 1
            if __pwn_is_running
                __pwn_docker exec -it pwn-box tmux attach -t pwn
            else
                __pwn_docker rm pwn-box 2>/dev/null
                echo "Starting pwn-box..."
                __pwn_compose up -d
                sleep 1
                __pwn_docker exec -it pwn-box tmux attach -t pwn
            end

        case '*'
            echo "Unknown command: $argv[1]"
            echo "Run 'pwn help' for usage."
            return 1
    end
end
