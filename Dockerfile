# Explicit per-architecture official image also resolves correctly through
# Docker daemons hosted on an arm64 macOS machine.
FROM amd64/archlinux:base

LABEL dev.pwn-box.base="archlinux" \
      dev.pwn-box.cli-schema="1"

ARG PACMAN_PACKAGES=""
ARG PIP_PACKAGES=""
ARG GEM_PACKAGES=""

ENV LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    GEM_HOME=/opt/gems \
    GEM_PATH=/opt/gems \
    PATH=/opt/pwn-venv/bin:/opt/gems/bin:${PATH} \
    PIP_DISABLE_PIP_VERSION_CHECK=1

# Keep the image on Arch's current glibc and install the always-present toolset.
# pacman's download sandbox uses seccomp calls that are unavailable while an
# amd64 image is being bootstrapped by an arm64-hosted Docker builder.
RUN sed -i 's/^#DisableSandboxSyscalls/DisableSandboxSyscalls/' /etc/pacman.conf \
    && pacman -Syu --noconfirm --needed \
        base-devel python python-pip python-virtualenv uv \
        git curl wget openbsd-netcat socat \
        gcc gdb lldb nasm ruby \
        file binutils elfutils ltrace strace \
        procps-ng psmisc less tmux vim nano \
        openssl libffi checksec patchelf cmake which sudo \
    && pacman -Scc --noconfirm

RUN python -m venv /opt/pwn-venv \
    && pip install --no-cache-dir --upgrade pip \
    && pip install --no-cache-dir pwntools ROPgadget capstone unicorn

RUN gem install --no-document --install-dir /opt/gems --bindir /opt/gems/bin \
        one_gadget seccomp-tools getoptlong

# Optional packages are supplied by ~/.config/pwn-box/tools.conf at build time.
RUN if [ -n "${PACMAN_PACKAGES}" ]; then \
        pacman -Syu --noconfirm --needed ${PACMAN_PACKAGES} \
        && pacman -Scc --noconfirm; \
    fi
RUN if [ -n "${PIP_PACKAGES}" ]; then pip install --no-cache-dir ${PIP_PACKAGES}; fi
RUN if [ -n "${GEM_PACKAGES}" ]; then \
        gem install --no-document --install-dir /opt/gems --bindir /opt/gems/bin ${GEM_PACKAGES}; \
    fi

RUN git clone --depth 1 https://github.com/pwndbg/pwndbg /opt/pwndbg \
    && cd /opt/pwndbg \
    && printf 'n\n' | ./setup.sh

RUN printf '%s\n' \
    'set -g mouse on' \
    'set -g history-limit 50000' \
    'set -g default-terminal "screen-256color"' \
    'bind | split-window -h -c "#{pane_current_path}"' \
    'bind - split-window -v -c "#{pane_current_path}"' \
    > /root/.tmux.conf

ENV TERM=xterm-256color \
    PWNDBG_NO_AUTOUPDATE=1

WORKDIR /pwn

CMD ["sleep", "infinity"]
