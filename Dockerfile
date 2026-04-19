FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive
ENV LANG=C.UTF-8
ENV LC_ALL=C.UTF-8

RUN apt-get update && apt-get install -y \
    python3 python3-pip python3-dev \
    git curl wget netcat-openbsd socat \
    build-essential gcc g++ nasm \
    gdb gdbserver \
    ruby ruby-dev \
    file binutils elfutils ltrace strace \
    procps psmisc less \
    tmux vim nano \
    libssl-dev libffi-dev \
    checksec \
    && rm -rf /var/lib/apt/lists/*

RUN pip3 install --no-cache-dir pwntools ROPgadget capstone unicorn

RUN gem install one_gadget seccomp-tools

RUN git clone https://github.com/pwndbg/pwndbg /opt/pwndbg && \
    cd /opt/pwndbg && \
    ./setup.sh

RUN echo 'set -g mouse on\nset -g history-limit 50000\nset -g default-terminal "screen-256color"\nbind | split-window -h -c "#{pane_current_path}"\nbind - split-window -v -c "#{pane_current_path}"' > /root/.tmux.conf

WORKDIR /pwn

CMD ["tmux", "new-session", "-s", "pwn"]
