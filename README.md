# pwn-box

Полноценная CLI-утилита для запуска изолированного **x86_64 Arch Linux**
окружения для pwn/CTF на macOS. Текущая директория автоматически доступна
в контейнере как `/pwn`:

```bash
cd ~/ctf/challenge
pwn
```

Для другой директории используйте `--path`:

```bash
pwn --path ~/ctf/heap-task
pwn --path ~/ctf/heap-task shell
```

На Apple Silicon используется отдельная x86_64 VM Colima/QEMU. Поэтому внутри
работает x86_64 Linux kernel, а `ptrace`, GDB и обычные x86_64 ELF не зависят от
user-mode эмуляции ARM-хоста.

## Установка на macOS

```bash
brew install docker colima qemu
git clone <repository-url> ~/pwn-box
cd ~/pwn-box
./install.sh
```

Установщик размещает:

- CLI: `~/.local/bin/pwn`
- файлы образа: `~/.local/share/pwn-box`
- конфиг инструментов: `~/.config/pwn-box/tools.conf`

Если `~/.local/bin` ещё не входит в `PATH`, добавьте в `~/.zshrc`:

```bash
export PATH="$HOME/.local/bin:$PATH"
```

Первый `pwn` запустит Colima, соберёт образ и откроет tmux. Последующие запуски
используют готовый образ. При переходе в другой каталог контейнер автоматически
пересоздаётся с новым bind mount; образ при этом не пересобирается.

Если образ уже собран, обычный запуск `pwn` и `pwn shell` работает без
интернета: CLI использует локальный образ, в том числе старый образ без меток,
и не запускает обновление или пересборку. Пересоздание контейнера для другого
каталога также использует локальный образ. Профиль Colima должен быть уже
создан; его первичная настройка и сборка отсутствующего образа требуют сети.
Обновление существующего образа выполняется явно: `pwn build` или `pwn update`.

## Команды

```text
pwn [--path DIR]             запустить контейнер и подключиться к tmux
pwn [--path DIR] shell       открыть обычный bash
pwn [--path DIR] attach      подключиться к существующей tmux-сессии
pwn [--path DIR] window      создать новое окно tmux
pwn build                    собрать образ
pwn update                   обновить Arch/glibc и полностью пересобрать образ
pwn stop                     удалить контейнер (рабочие файлы сохраняются)
pwn restart [--path DIR]     пересоздать контейнер
pwn status                   показать состояние и смонтированный каталог
pwn config                   показать эффективный конфиг
pwn vm <command>             start/stop/restart/status/ssh/delete
pwn help                     справка
```

`--path` можно ставить до или после команды:

```bash
pwn --path "$HOME/ctf/task" shell
pwn shell --path "$HOME/ctf/task"
```

Пути с пробелами поддерживаются.

Для запуска команды без интерактивного терминала:

```bash
pwn shell -- python3 exploit.py
printf 'hello\n' | pwn shell -- cat
pwn shell -- bash -lc 'python3 -V && gdb --version'
```

Аргументы после `--` передаются без изменений; код завершения команды
возвращается вызывающему процессу. Сообщения CLI идут в stderr, а stdout
остаётся для результата команды. Цвет включается только в терминале;
`NO_COLOR=1` отключает его.

Повторный вход использует работающий Docker без проверки Colima. `pwn status`
показывает доступное состояние, не запуская VM. При смене каталога или образа
новый контейнер запускается до удаления старого: ошибка bind mount сохраняет
прежний контейнер. Успешная замена завершает процессы старого контейнера.

## Конфиг инструментов

Отредактируйте `~/.config/pwn-box/tools.conf`:

```ini
[pacman]
radare2
rizin

[pip]
angr

[gem]
# rake
```

Поддерживаются пакеты из официальных репозиториев Arch, PyPI и RubyGems.
После изменения выполните:

```bash
pwn build
```

Имена пакетов проверяются CLI. Конфиг не исполняется как shell-скрипт.

Базовый образ уже содержит GDB + pwndbg, LLDB, pwntools, ROPgadget,
one_gadget, seccomp-tools, Ruby getoptlong, checksec, gcc/g++, make, CMake, patchelf, nasm,
binutils, elfutils, strace/ltrace, socat, netcat, tmux, Vim и Nano.

## Arch Linux и libc

Образ основан на `archlinux:latest`; во время сборки выполняется полный
`pacman -Syu`. Для принудительного получения свежего base image, пакетов и
glibc используйте:

```bash
pwn update
```

`pwn update` собирает без Docker-кэша. Обычный `pwn build` использует кэш и
работает быстрее.

## Настройка VM

Значения по умолчанию: 4 CPU, 6 ГБ RAM, диск 40 ГБ, x86_64/QEMU. Параметры
можно переопределить переменными окружения:

```bash
export PWN_VM_CPU=6
export PWN_VM_MEM=8
export PWN_VM_DISK=60
pwn vm restart
```

Используется отдельный профиль Colima `pwn` и Docker context `colima-pwn`.
Другие Docker/Colima окружения не затрагиваются.

## Linux

На Linux CLI использует текущий Docker daemon без Colima. Установите Docker,
запустите `./install.sh`, затем `pwn`.

## Удаление

```bash
pwn stop
pwn vm delete
rm -f ~/.local/bin/pwn
rm -rf ~/.local/share/pwn-box ~/.config/pwn-box
```

## License

MIT

### Терминал и оформление

`pwn shell` открывает настоящий TTY с двухстрочным prompt: метка `pwn`,
текущий каталог и приглашение ввода. Включены цветные `ls`/`grep`,
`ll` (`ls -lah`) и `la` (`ls -A`). Пользовательский `~/.bashrc` загружается
перед оформлением. `NO_COLOR` отключает цвет prompt и автоматические цветные
алиасы. Для терминалов с неизвестным terminfo используется `xterm-256color`.

В `pwn` (tmux) строка состояния показывает активное окно, каталог и часы;
мышь включена. Отсоединиться: `Ctrl+B`, затем `D`. Новые окна получают
оформленную оболочку; уже открытые shell продолжают работать без перезапуска.
Настройки применяются при входе, пересборка образа не требуется.

### Команды отладки без входа в shell

```bash
pwn gdb ./chall
pwn gdb -q --args ./chall argument
pwn checksec ./chall
pwn python exploit.py
pwn python -c 'from pwn import *; print(context.arch)'
pwn --path ~/ctf/task gdb ./chall
```

`gdb` запускает установленный GDB с pwndbg, `python` — Python 3,
`checksec` — команду `pwn checksec` из pwntools (поддерживает несколько файлов).
Контейнер запускается автоматически; файлы выбранного каталога доступны в `/pwn`.
Пути аргументов относятся к файловой системе контейнера: для файлов проекта
используйте `./chall`, `exploit.py` и другие относительные пути.

Параметры самого launcher, включая `--path`, ставьте **до** команды инструмента.
Все последующие аргументы, включая `--help`, передаются инструменту; необязательный
разделитель `--` сразу после имени команды удаляется. В терминале включается TTY,
в пайпах сохраняются stdin/stdout и код завершения программы.
