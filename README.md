# pwn-box

A Docker-based environment for binary exploitation and CTF challenges. Type `pwn` anywhere in your terminal and you're dropped into a fully equipped Linux box with `gdb`, `pwntools`, and `tmux` — your challenge files are already mounted inside.

Works on **Linux** natively and on **macOS (Intel or Apple Silicon)** via a dedicated [colima](https://github.com/abiosoft/colima) x86_64 VM — meaning `ptrace`, `gdb attach`, and real x86_64 ELFs just work, even on M-series chips.

### Why this exists (ARM / Apple Silicon)

Doing binary exploitation on an M1/M2/M3 Mac is normally painful: Docker Desktop and default colima run x86_64 binaries via **user-mode emulation** (Rosetta / qemu-user) on top of an aarch64 kernel. That breaks `ptrace`, `gdb attach`, and produces weird libc / syscall behavior — exactly the things pwn challenges depend on.

`pwn-box` sidesteps this by booting a **full x86_64 Linux VM** (system-mode qemu via colima) and running the container inside it. The kernel is real x86_64, so `gdb`, `pwndbg`, ASLR toggles, and ptrace-based tooling behave the same as on a native Linux box. If you're on Apple Silicon and want to run standard x86_64 CTF binaries without fighting the toolchain — this is what this repo is for.

---

## Comparison with [superkojiman/pwnbox](https://github.com/superkojiman/pwnbox)

`superkojiman/pwnbox` is a well-known general-purpose CTF Docker image. This project is smaller and more focused — here's how they differ:

|                          | this `pwn-box`                                           | superkojiman/pwnbox                        |
|--------------------------|----------------------------------------------------------|--------------------------------------------|
| Focus                    | Binary exploitation / pwn only                           | General CTF (pwn, web, recon, crypto, forensics) |
| Base image               | Ubuntu 22.04, slim (~20 curated tools)                   | Debian-based, "kitchen sink" (hundreds of tools) |
| Image size               | Small, fast to rebuild                                   | Large                                      |
| Apple Silicon / ARM      | **First-class** — dedicated x86_64 colima VM, real `ptrace` / `gdb attach` | Not addressed — runs under user-mode emulation with the usual caveats |
| Launcher                 | `pwn` fish/bash wrapper with `vm`, `attach`, `window`, `shell`, `status`, … | `docker run …` manually                   |
| Multi-terminal workflow  | Built-in: shared tmux view (`pwn attach`) or independent window (`pwn window`) | Up to you                                  |
| VM lifecycle             | Managed (`pwn vm start/stop/restart/delete`, dedicated colima profile, doesn't touch your other Docker contexts) | N/A                                        |
| Challenge mounting       | Working dir auto-mounted at `/pwn` via `docker-compose`  | Manual `-v`                                |
| Debugger stack           | `gdb` + `pwndbg` + `gdbserver` preinstalled              | `gdb` + `peda`/`gef`/`pwndbg` variants     |

**TL;DR:** pick `superkojiman/pwnbox` if you want one giant image for every CTF category. Pick this `pwn-box` if you're doing pwn specifically, especially on Apple Silicon, and want a clean container + a managed x86_64 VM behind a single `pwn` command.

---

## What's inside

| Category   | Tools                                                                     |
|------------|---------------------------------------------------------------------------|
| Debugger   | `gdb` + [pwndbg](https://github.com/pwndbg/pwndbg), `gdbserver`           |
| Python     | pwntools, ROPgadget, capstone, unicorn                                    |
| Ruby       | one_gadget, seccomp-tools                                                 |
| Build      | `gcc`, `g++`, `nasm`, `binutils`                                          |
| Analysis   | `checksec`, `file`, `elfutils`, `strace`, `ltrace`                        |
| Network    | `socat`, `netcat`                                                         |
| Terminal   | `tmux` (mouse on, 50k history), `vim`, `nano`                             |

The container runs `privileged` with `seccomp:unconfined` — no restrictions on ptrace, ASLR control, or anything you need for reversing and exploitation.

---

## Setup

### 1. Install dependencies

**macOS:**
```bash
brew install docker docker-compose colima qemu
```

**Linux:**
```bash
# Just install Docker and docker compose plugin for your distro.
# colima is not needed on Linux.
```

### 2. Clone this repo

```bash
git clone https://github.com/YOUR_USER/pwn-box ~/pwn-box
cd ~/pwn-box
```

### 3. Install the `pwn` command

```bash
./install.sh
```

This copies `pwn.fish` into `~/.config/fish/functions/` and sets the fish universal variable `PWN_DIR` so `pwn` knows where the compose file lives.

For bash/zsh users, see [`pwn.bash`](pwn.bash).

### 4. First run

```bash
pwn
```

That's it. On first launch on macOS, `pwn`:
1. Starts a dedicated colima VM (profile `pwn`, x86_64, qemu) — ~2 min
2. Builds the Docker image — ~3 min (with pwndbg compilation)
3. Launches the container
4. Drops you into a tmux session at `/pwn`

On subsequent runs it just attaches.

---

## Multi-terminal workflow

The whole point of pwn-box is that you open several terminals and they all connect to the same container:

```
  Terminal 1              Terminal 2              Terminal 3
  ─────────              ─────────              ─────────
  $ pwn                  $ pwn attach           $ pwn shell
  ┌─────────────┐        ┌─────────────┐        ┌─────────────┐
  │ python3     │        │ (same view) │        │ bash-only   │
  │ exploit.py  │        │             │        │ no tmux     │
  └─────────────┘        └─────────────┘        └─────────────┘
```

| Command       | What it does                                                |
|---------------|-------------------------------------------------------------|
| `pwn`         | Start and attach to the tmux session                        |
| `pwn attach`  | **Shared view** — both terminals see the same tmux panes    |
| `pwn window`  | **Independent window** — same session, own workspace        |
| `pwn shell`   | Plain bash shell, bypasses tmux entirely                    |

### tmux shortcuts inside the box

| Keys                | Action                         |
|---------------------|--------------------------------|
| `Ctrl+B` `\|`       | Split pane vertically          |
| `Ctrl+B` `-`        | Split pane horizontally        |
| `Ctrl+B` arrows     | Move between panes             |
| `Ctrl+B` `c`        | New window                     |
| `Ctrl+B` `n` / `p`  | Next / previous window         |
| `Ctrl+B` `d`        | Detach (leave without killing) |
| Mouse scroll        | Scroll output                  |

---

## All commands

```
Container:
  pwn                   Start pwn-box (boots VM if needed) or attach
  pwn build             Rebuild the Docker image
  pwn stop              Stop and remove the container
  pwn restart           Restart the container
  pwn status            Show VM + container + context status
  pwn shell             Standalone bash shell in the box
  pwn attach            Attach to the tmux session (shared view)
  pwn window            New tmux window in the same session
  pwn logs              Follow container logs

VM (colima profile 'pwn'):
  pwn vm start          Start the VM
  pwn vm stop           Stop the VM
  pwn vm restart        Restart the VM
  pwn vm status         VM status
  pwn vm ssh            SSH into the VM itself (not the container)
  pwn vm delete         Destroy the VM (with confirmation)

Config:
  pwn config            Show current configuration
  pwn help              Print help
```

---

## Configuration

All knobs are fish universal variables — set once and they persist across shells:

| Variable       | Default      | Description                |
|----------------|--------------|----------------------------|
| `PWN_DIR`      | `~/pwn-box`  | Path to this repo          |
| `PWN_VM_ARCH`  | `x86_64`     | VM architecture            |
| `PWN_VM_TYPE`  | `qemu`       | colima VM type             |
| `PWN_VM_CPU`   | `4`          | vCPU count                 |
| `PWN_VM_MEM`   | `6`          | RAM in GB                  |
| `PWN_VM_DISK`  | `40`         | Disk in GB                 |

Change any value:
```fish
set -Ux PWN_VM_MEM 8
set -Ux PWN_VM_CPU 6
pwn vm restart
```

Inspect current values:
```
pwn config
```

---

## Why colima + qemu? (macOS)

Docker on Apple Silicon normally runs **user-mode x86_64 emulation** (Rosetta / qemu-user) inside a native aarch64 kernel. This breaks:

- `ptrace` across ISA boundaries
- `gdb -p PID` (attach)
- Some libc internals / syscalls

Using `colima --arch x86_64 --vm-type=qemu` spins up a **full Linux VM with system-level qemu emulation** — the kernel itself is x86_64. Everything inside that VM behaves like a real x86_64 Linux box. It's slower, but correct.

`pwn` uses its own dedicated colima profile (`pwn`) and docker context (`colima-pwn`), so it won't touch your existing OrbStack or default colima setup.

---

## Your files inside the container

The working directory where `docker-compose.yml` lives is bind-mounted at `/pwn`. Put your challenges next to the compose file and they appear immediately inside the box:

```
pwn-box/
├── Dockerfile
├── docker-compose.yml
├── pwn.fish
├── README.md
└── heap1/              ← appears as /pwn/heap1 inside the container
    ├── heap1
    ├── libc.so.6
    └── exp.py
```

---

## Customization

**Add more tools:**
Edit `Dockerfile`, then `pwn build`.

**Use on Linux (no VM needed):**
The fish function auto-detects colima. If colima isn't installed, `pwn` just uses your local Docker directly.

**Different project path:**
```fish
set -Ux PWN_DIR /somewhere/else
```

---

## bash / zsh

The main `pwn` command is a fish function. For bash/zsh, use [`pwn.bash`](pwn.bash):

```bash
echo 'source ~/pwn-box/pwn.bash' >> ~/.bashrc   # or ~/.zshrc
export PWN_DIR=~/pwn-box
```

---

## Uninstall

```bash
pwn stop
pwn vm delete
rm ~/.config/fish/functions/pwn.fish
set -Ue PWN_DIR
rm -rf ~/pwn-box
```

---

## License

MIT
