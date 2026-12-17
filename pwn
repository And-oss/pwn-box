#!/usr/bin/env bash

set -Eeuo pipefail

IMAGE=${PWN_IMAGE:-pwn-box:latest}
BASE_IMAGE=amd64/archlinux:base
CONTAINER=${PWN_CONTAINER:-pwn-box}
PROFILE=${PWN_VM_PROFILE:-pwn}
CONFIG_DIR=${PWN_CONFIG_DIR:-"$HOME/.config/pwn-box"}
TOOLS_FILE=${PWN_TOOLS_FILE:-"$CONFIG_DIR/tools.conf"}

if [[ -n ${PWN_BOX_HOME:-} ]]; then
    ASSET_DIR=$PWN_BOX_HOME
else
    script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
    if [[ -f $script_dir/Dockerfile ]]; then
        ASSET_DIR=$script_dir
    else
        ASSET_DIR=$script_dir/../share/pwn-box
    fi
fi

die() { printf 'pwn: %s\n' "$*" >&2; exit 1; }
info() {
    if [[ -t 2 && -z ${NO_COLOR+x} && ${TERM:-dumb} != dumb ]]; then
        printf '\033[1;32m==>\033[0m %s\n' "$*" >&2
    else
        printf '==> %s\n' "$*" >&2
    fi
}

usage() {
    cat <<'EOF'
Usage: pwn [--path DIR] [command]

Commands:
  start        Start the box and attach to tmux (default)
  shell        Open bash; use shell -- COMMAND [ARGS...] for scripts
  gdb          Run GDB/pwndbg: pwn gdb [GDB arguments]
  checksec     Check ELF protections: pwn checksec FILE [FILE...]
  python       Run Python 3: pwn python [Python arguments]
  attach       Attach to the running tmux session
  window       Create and attach to a new tmux window
  build        Build/rebuild the Arch Linux image
  update       Pull current Arch packages and rebuild without cache
  stop         Stop and remove the container
  restart      Recreate the container for the selected directory
  status       Show VM, image, container, and mounted directory
  config       Print paths and effective configuration
  vm COMMAND   start, stop, restart, status, ssh, or delete
  help         Show this help

Options:
  -p, --path DIR   Mount DIR at /pwn instead of the current directory
  -h, --help       Show this help

Tools are configured in ~/.config/pwn-box/tools.conf. Run `pwn build`
after editing it. Environment variables PWN_VM_CPU, PWN_VM_MEM,
PWN_VM_DISK, and PWN_VM_ARCH override VM defaults.
EOF
}

workdir=$PWD
command=start
command_set=false
declare -a command_args=()

while (($#)); do
    # Tool options belong to the tool, including -h, -p, and --path.
    # Launcher options must precede these subcommands.
    case $command in
        gdb|checksec|python)
            [[ $1 == -- ]] && shift
            command_args+=("$@")
            break
            ;;
    esac
    case $1 in
        -p|--path)
            (($# >= 2)) || die "$1 requires a directory"
            workdir=$2
            shift 2
            ;;
        --path=*) workdir=${1#*=}; shift ;;
        -h|--help) usage; exit 0 ;;
        --) shift; command_args+=("$@"); break ;;
        -*) die "unknown option: $1" ;;
        *)
            if [[ $command_set == false ]]; then
                command=$1
                command_set=true
            else
                command_args+=("$1")
            fi
            shift
            ;;
    esac
done

case $command in
    help) usage; exit 0 ;;
    start|shell|gdb|checksec|python|attach|window|build|update|stop|restart|status|config|vm) ;;
    *) die "unknown command: $command (try: pwn help)" ;;
esac
if [[ $command != shell && $command != vm && $command != gdb && $command != checksec && $command != python ]] && ((${#command_args[@]})); then
    die "unexpected arguments for $command"
fi
[[ -d $workdir ]] || die "directory does not exist: $workdir"
workdir=$(cd -- "$workdir" && pwd -P)

vm_cpu=${PWN_VM_CPU:-4}
vm_mem=${PWN_VM_MEM:-6}
vm_disk=${PWN_VM_DISK:-40}
vm_arch=${PWN_VM_ARCH:-x86_64}
vm_type=${PWN_VM_TYPE:-qemu}

host_os=$(uname -s)
declare -a DOCKER=(docker)
if [[ $host_os == Darwin ]]; then
    DOCKER=(docker --context "colima-$PROFILE")
fi

ensure_vm() {
    if [[ $host_os != Darwin ]]; then return; fi
    command -v colima >/dev/null 2>&1 || die "Colima is required on macOS: brew install colima qemu"
    if colima status --profile "$PROFILE" 2>&1 | grep -i 'is running' >/dev/null; then return; fi
    info "Starting x86_64 Colima VM ($PROFILE)"
    colima start --profile "$PROFILE" --arch "$vm_arch" --vm-type "$vm_type" \
        --cpu "$vm_cpu" --memory "$vm_mem" --disk "$vm_disk"
}

ensure_docker() {
    command -v docker >/dev/null 2>&1 || die "Docker CLI is not installed"
    if "${DOCKER[@]}" info >/dev/null 2>&1; then return; fi
    ensure_vm
    "${DOCKER[@]}" info >/dev/null 2>&1 || die "Docker daemon is unavailable"
}

# Read all container fields in one daemon request. Newlines preserve spaces in paths.
inspect_container() {
    local state
    container_present=false
    container_state= container_image_id= container_workspace=
    if state=$("${DOCKER[@]}" container inspect -f '{{.State.Status}}{{println}}{{.Image}}{{println}}{{index .Config.Labels "dev.pwn-box.workdir"}}' "$CONTAINER" 2>/dev/null); then
        container_present=true
        { IFS= read -r container_state; IFS= read -r container_image_id; IFS= read -r container_workspace; } <<< "$state"
    fi
}
image_exists() { "${DOCKER[@]}" image inspect "$IMAGE" >/dev/null 2>&1; }
current_image() { "${DOCKER[@]}" image inspect -f '{{.Id}}' "$IMAGE" 2>/dev/null; }

read_tools() {
    local section= line
    pacman_packages=()
    pip_packages=()
    gem_packages=()
    [[ -f $TOOLS_FILE ]] || return 0
    while IFS= read -r line || [[ -n $line ]]; do
        line=${line%%#*}
        line=${line//$'\r'/}
        line=${line#"${line%%[![:space:]]*}"}
        line=${line%"${line##*[![:space:]]}"}
        [[ -z $line ]] && continue
        case $line in
            '[pacman]'|'[pip]'|'[gem]') section=${line:1:${#line}-2}; continue ;;
        esac
        [[ $line =~ ^[A-Za-z0-9][A-Za-z0-9@._+-]*$ ]] || die "invalid package name in $TOOLS_FILE: $line"
        case $section in
            pacman) pacman_packages+=("$line") ;;
            pip) pip_packages+=("$line") ;;
            gem) gem_packages+=("$line") ;;
            *) die "package outside a [pacman], [pip], or [gem] section: $line" ;;
        esac
    done < "$TOOLS_FILE"
}

build_image() {
    local no_cache=${1:-false}
    local pacman_list= pip_list= gem_list=
    [[ -f $ASSET_DIR/Dockerfile ]] || die "Dockerfile not found in $ASSET_DIR; reinstall pwn-box"
    read_tools
    ensure_docker
    ((${#pacman_packages[@]})) && pacman_list=${pacman_packages[*]}
    ((${#pip_packages[@]})) && pip_list=${pip_packages[*]}
    ((${#gem_packages[@]})) && gem_list=${gem_packages[*]}
    declare -a args=(build --platform linux/amd64 -t "$IMAGE"
        --build-arg "PACMAN_PACKAGES=$pacman_list"
        --build-arg "PIP_PACKAGES=$pip_list"
        --build-arg "GEM_PACKAGES=$gem_list")
    [[ $no_cache == true ]] && args+=(--no-cache)
    args+=("$ASSET_DIR")
    # Arch publishes an amd64-only image. Pull it explicitly because some
    # arm64-hosted Docker builders cannot resolve its single-arch manifest
    # during `FROM`, despite being able to run it correctly.
    "${DOCKER[@]}" pull --platform linux/amd64 "$BASE_IMAGE"
    info "Building $IMAGE from Arch Linux"
    "${DOCKER[@]}" "${args[@]}"
}

remove_container() {
    inspect_container
    if [[ $container_present == true ]]; then
        "${DOCKER[@]}" rm -f "$CONTAINER" >/dev/null
    fi
}

ensure_container() {
    local image_id candidate old_name mount_source
    inspect_container
    if [[ $container_present != true ]]; then ensure_docker; fi
    if ! image_id=$(current_image); then
        info "Local image $IMAGE is missing; building it"
        build_image false
        image_id=$(current_image) || die "built image is unavailable: $IMAGE"
    fi
    if [[ $container_present == true && $container_workspace == "$workdir" && $container_image_id == "$image_id" && $command != restart ]]; then
        case $container_state in
            running) return ;;
            exited|created) "${DOCKER[@]}" start "$CONTAINER" >/dev/null; return ;;
            *) die "container is $container_state; inspect it with docker or use pwn restart" ;;
        esac
    fi
    # Validate and start the replacement before touching a working container.
    candidate="$CONTAINER-next-$$"
    old_name="$CONTAINER-previous-$$"
    mount_source=${workdir//\"/\"\"}
    info "Starting $CONTAINER · $workdir → /pwn"
    if ! "${DOCKER[@]}" run -d --pull=never \
        --name "$candidate" --hostname pwn-box \
        --platform linux/amd64 --privileged --security-opt seccomp=unconfined \
        --label "dev.pwn-box.workdir=$workdir" \
        --mount "type=bind,\"source=$mount_source\",target=/pwn" \
        --workdir /pwn "$image_id" sleep infinity >/dev/null; then
        "${DOCKER[@]}" rm -f "$candidate" >/dev/null 2>&1 || true
        die "could not start replacement; existing container was kept (check VM file sharing)"
    fi
    if [[ $container_present == true ]]; then
        if ! "${DOCKER[@]}" rename "$CONTAINER" "$old_name"; then
            "${DOCKER[@]}" rm -f "$candidate" >/dev/null
            die "container changed during startup; try again"
        fi
    fi
    if ! "${DOCKER[@]}" rename "$candidate" "$CONTAINER"; then
        if [[ $container_present == true ]]; then
            "${DOCKER[@]}" rename "$old_name" "$CONTAINER" || true
        fi
        "${DOCKER[@]}" rm -f "$candidate" >/dev/null
        die "could not activate replacement; previous container was kept"
    fi
    if [[ $container_present == true ]]; then
        "${DOCKER[@]}" rm -f "$old_name" >/dev/null
    fi
}

require_terminal() {
    [[ -t 0 && -t 1 ]] || die "tmux requires a terminal; for scripts use: pwn shell -- COMMAND [ARGS...]"
}

# Sent through exec's environment: works with images built before this CLI.
# No packages, image rebuild, or extra Docker calls are needed for the theme.
read -r -d '' SHELL_RC <<'RC' || true
[[ -f ~/.bashrc ]] && source ~/.bashrc
[[ $- == *i* ]] || return
shopt -s checkwinsize histappend
HISTCONTROL=ignoreboth
HISTSIZE=10000
HISTFILESIZE=20000
if [[ ${TERM:-dumb} != dumb && -z ${NO_COLOR+x} ]]; then
    PS1='\[\e[1;36m\]pwn\[\e[0m\] \[\e[1;34m\]\w\[\e[0m\]\n\[\e[1;32m\]\$\[\e[0m\] '
    alias ls='ls --color=auto'
    alias grep='grep --color=auto'
else
    PS1='pwn \w\n\$ '
fi
alias ll='ls -lah'
alias la='ls -A'
RC

terminal_flags() {
    terminal_env=()
    # Use a widely available terminfo entry, including in older images.
    local term=${TERM:-xterm-256color}
    case $term in
        ''|dumb) term=xterm-256color ;;
        xterm*|screen*|tmux*|linux|vt100) ;;
        *) term=xterm-256color ;;
    esac
    terminal_env+=(-e "TERM=$term" -e "COLORTERM=${COLORTERM:-truecolor}")
    if [[ -n ${NO_COLOR+x} ]]; then terminal_env+=(-e "NO_COLOR=$NO_COLOR"); fi
}

interactive_exec() {
    terminal_flags
    "${DOCKER[@]}" exec -it "${terminal_env[@]}" -e "PWN_SHELL_RC=$SHELL_RC" "$CONTAINER" bash -c '
        set -e
        mkdir -p /root/.config/pwn-box
        rc=$(mktemp /root/.config/pwn-box/bashrc.XXXXXX)
        printf "%s\n" "$PWN_SHELL_RC" > "$rc"
        mv "$rc" /root/.config/pwn-box/bashrc
        unset PWN_SHELL_RC
        if [[ $1 == shell ]]; then
            exec bash --rcfile /root/.config/pwn-box/bashrc -i
        fi
        tmux has-session -t pwn 2>/dev/null ||
            tmux new-session -d -s pwn -c /pwn "bash --rcfile /root/.config/pwn-box/bashrc -i" 2>/dev/null ||
            tmux has-session -t pwn
        tmux set-option -g default-terminal screen-256color \; \
            set-option -g default-shell /bin/bash \; \
            set-option -g default-command "bash --rcfile /root/.config/pwn-box/bashrc -i" \; \
            set-option -g mouse on \; \
            set-option -g status-style "bg=colour234,fg=colour250" \; \
            set-option -g status-left "#[bold,fg=colour81] pwn #[default]" \; \
            set-option -g status-right "#[fg=colour117]#{pane_current_path} #[fg=colour244]%H:%M " \; \
            set-option -g status-right-length 60 \; \
            set-window-option -g window-status-current-style "fg=colour16,bg=colour81,bold"
        if [[ $1 == window ]]; then tmux new-window -t pwn -c /pwn; fi
        exec tmux attach-session -t pwn
    ' pwn "$1"
}

attach_tmux() { interactive_exec tmux; }

shell_exec() {
    local -a flags=(-i)
    if [[ -t 0 && -t 1 ]]; then
        if ((${#command_args[@]} == 0)); then interactive_exec shell; return; fi
        terminal_flags
        flags+=(-t "${terminal_env[@]}")
    fi
    if ((${#command_args[@]})); then
        "${DOCKER[@]}" exec "${flags[@]}" "$CONTAINER" "${command_args[@]}"
    else
        "${DOCKER[@]}" exec "${flags[@]}" "$CONTAINER" bash
    fi
}

case $command in
    start|'') require_terminal; ensure_container; attach_tmux ;;
    shell) ensure_container; shell_exec ;;
    gdb|python|checksec)
        case $command in
            gdb) command_args=(gdb "${command_args[@]+"${command_args[@]}"}") ;;
            python) command_args=(python3 "${command_args[@]+"${command_args[@]}"}") ;;
            checksec) command_args=(pwn checksec "${command_args[@]+"${command_args[@]}"}") ;;
        esac
        ensure_container
        shell_exec
        ;;
    attach)
        require_terminal
        inspect_container
        [[ $container_state == running ]] || die "container is not running; use: pwn"
        [[ $container_workspace == "$workdir" ]] || die "container uses $container_workspace, not $workdir"
        attach_tmux
        ;;
    window)
        require_terminal
        ensure_container
        interactive_exec window
        ;;
    build) build_image false ;;
    update) build_image true ;;
    stop)
        command -v docker >/dev/null 2>&1 || die "Docker CLI is not installed"
        "${DOCKER[@]}" info >/dev/null 2>&1 || die "Docker daemon is unavailable; nothing was started"
        remove_container
        info "Stopped $CONTAINER"
        ;;
    restart) require_terminal; ensure_container; attach_tmux ;;
    status)
        command -v docker >/dev/null 2>&1 || die "Docker CLI is not installed"
        printf 'image:      %s\n' "$IMAGE"
        if ! "${DOCKER[@]}" info >/dev/null 2>&1; then
            printf 'daemon:     unavailable (not started)\n'
            exit 0
        fi
        if image_exists; then printf 'image state: built (local)\n'; else printf 'image state: missing\n'; fi
        inspect_container
        printf 'container:  %s\nworkspace:  %s\n' "${container_state:-absent}" "${container_workspace:-$workdir (selected)}"
        ;;
    config)
        read_tools
        pacman_list=$(IFS=' '; echo "${pacman_packages[*]-}")
        pip_list=$(IFS=' '; echo "${pip_packages[*]-}")
        gem_list=$(IFS=' '; echo "${gem_packages[*]-}")
        printf 'assets:     %s\nconfig:     %s\nworkspace:  %s\nimage:      %s\n' "$ASSET_DIR" "$TOOLS_FILE" "$workdir" "$IMAGE"
        printf 'VM:         profile=%s arch=%s type=%s cpu=%s memory=%sG disk=%sG\n' "$PROFILE" "$vm_arch" "$vm_type" "$vm_cpu" "$vm_mem" "$vm_disk"
        printf 'pacman:     %s\npip:        %s\ngem:        %s\n' "${pacman_list:-(none)}" "${pip_list:-(none)}" "${gem_list:-(none)}"
        ;;
    vm)
        [[ $host_os == Darwin ]] || die "VM commands are only used on macOS"
        subcommand=${command_args[0]:-start}
        case $subcommand in
            start) ensure_vm ;;
            stop) colima stop --profile "$PROFILE" ;;
            restart) colima stop --profile "$PROFILE" || true; ensure_vm ;;
            status) colima status --profile "$PROFILE" ;;
            ssh) colima ssh --profile "$PROFILE" ;;
            delete) colima delete --profile "$PROFILE" ;;
            *) die "unknown VM command: $subcommand" ;;
        esac
        ;;
    help) usage ;;
    *) die "unknown command: $command (try: pwn help)" ;;
esac
