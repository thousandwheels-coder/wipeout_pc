#!/bin/sh
# Entry point of the nixport package: the session environment, then run.py.
#   game    play     game-direct  play with frames sent straight to the host (test)     check    lists the PS4 imports the runtime lacks     vulkan   driver test
set -eu
TREE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PKG=$(dirname "$TREE")
# Under the package folder, not $HOME (the session's user home): port.json's "logs" and "storage"
# are relative to the package.
DATA="${GOW3_HOME:-$PKG/home/wipeout}"
CONF="$DATA/paths.conf"
HOST="${FXD_ROOT:-/data/user/0/ro.cobrabm.fexdroid/files/rootfs}"
mkdir -p "$DATA/logs" "$DATA/user"

# The saves outlive a reinstall: a copy of <user>/savedata and gow3.ini is kept in the shared
# storage (every 60 s while playing and at the end), and put back when the package starts empty.
# To start from nothing, delete that folder.
SAVE_BACKUP="${GOW3_SAVE_BACKUP:-/storage/emulated/0/Download/wipeout/save-backup}"
if [ ! -d "$DATA/user/savedata" ] && [ -d "$SAVE_BACKUP/user/savedata" ]; then
    cp -R "$SAVE_BACKUP/user/savedata" "$DATA/user/" 2>/dev/null || true
    [ ! -f "$SAVE_BACKUP/gow3.ini" ] || cp "$SAVE_BACKUP/gow3.ini" "$DATA/gow3.ini" 2>/dev/null || true
    echo "Saves restored from $SAVE_BACKUP"
fi
backup_saves() {
    [ -d "$DATA/user/savedata" ] || return 0
    mkdir -p "$SAVE_BACKUP/user" 2>/dev/null || return 0
    cp -R "$DATA/user/savedata" "$SAVE_BACKUP/user/" 2>/dev/null || true
    [ ! -f "$DATA/gow3.ini" ] || cp "$DATA/gow3.ini" "$SAVE_BACKUP/gow3.ini" 2>/dev/null || true
}
keep_saves() {
    while sleep 60; do backup_saves; done
}
# shadPS4 creates $HOME/.local/share/shadPS4 one level only (--cpu-features, --gamepad abort without it).
mkdir -p "${HOME:-$PKG/home}/.local/share"
LOG="$DATA/logs/launch.log"
# When the script ends: the tail of the log goes to the session log (in NixPort's report) and a
# copy to the shared storage, where a file manager can open it.
SHARED_LOG="${GOW3_SHARED_LOG:-/storage/emulated/0/Download/wipeout/wipeout-launch.log}"
exec 3>&1
finish() {
    status=$?
    [ -z "${SAMPLER:-}" ] || kill "$SAMPLER" 2>/dev/null || true
    [ -z "${KEEPER:-}" ] || kill "$KEEPER" 2>/dev/null || true
    backup_saves
    echo "=== exit $status"
    tail -n 150 "$LOG" >&3 2>/dev/null || true
    cp "$LOG" "$SHARED_LOG" 2>/dev/null || true
}
: > "$LOG"
exec >> "$LOG" 2>&1
trap finish EXIT
echo "=== $(date) verb=${1:-}"

# The game folders: edit paths.conf (created at the first start), one key=value per line.
if [ ! -f "$CONF" ]; then
    cat > "$CONF" <<'CONF'
game_dir=/storage/emulated/0/Download/wipeout/CUSA05670
patch_dir=/storage/emulated/0/Download/wipeout/CUSA05670-patch
CONF
fi
conf() { sed -n "s/^$1=//p" "$CONF" | tail -1 | tr -d '\r'; }
GOW3_GAME_DIR="${GOW3_GAME_DIR:-$(conf game_dir)}"
GOW3_PATCH_DIR="${GOW3_PATCH_DIR:-$(conf patch_dir)}"
[ -f "$GOW3_GAME_DIR/eboot.bin" ] || { echo "No eboot.bin in '$GOW3_GAME_DIR': edit $CONF"; exit 2; }
if [ -n "$GOW3_PATCH_DIR" ] && [ -d "$GOW3_PATCH_DIR" ]; then export GOW3_PATCH_DIR; else unset GOW3_PATCH_DIR; fi

# Mobile defaults, written once (and once over the 0.1.1 settings): the in-game menu changes
# them afterwards.
INI="$DATA/gow3.ini"
if [ ! -f "$DATA/defaults-0.1.2" ]; then
    [ -f "$INI" ] || printf 'engine_fps=60\nfps_limit=60\n' > "$INI"
    for setting in render_resolution=1600x720 upscaler=off display_mode=borderless; do
        sed -i "/^${setting%%=*}=/d" "$INI"
        echo "$setting" >> "$INI"
    done
    : > "$DATA/defaults-0.1.2"
fi
# 0.1.2 wrote upscaler=none, a name the game ignores: FSR 3.1 stayed on. Once.
if [ ! -f "$DATA/defaults-0.1.3" ]; then
    [ -f "$INI" ] && sed -i '/^upscaler=/d' "$INI"
    echo upscaler=off >> "$INI"
    : > "$DATA/defaults-0.1.3"
fi
export GOW3_GAME_DIR GOW3_DATA_DIR="$DATA" GOW3_USER_DIR="$DATA/user" GOW3_PROBE="$TREE/bin/gow3-probe"
export GOW3_FILL_SCREEN=1
export GOW3_EXPERIMENTAL_UPSCALER=1 GOW3_DISCORD=0 PYTHONDONTWRITEBYTECODE=1

export SDL_VIDEODRIVER=x11 DISPLAY="${DISPLAY:-:0}" SDL_JOYSTICK_HIDAPI=0
export MESA_VK_WSI_DEBUG=sw MESA_VK_WSI_PRESENT_MODE=relaxed
export FEXDROID_PRESENT="${FEXDROID_PRESENT:-$HOST/tmp/fxpresent.sock}"
export PULSE_SERVER="${PULSE_SERVER:-unix:$HOST/tmp/pulse/native}" PULSE_LATENCY_MSEC=60
export LD_LIBRARY_PATH="$TREE/lib:$HOST/usr/lib/aarch64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
# The virtual gamepad is loaded by the game process itself (src/probe.c).
if [ -f "$HOST/usr/lib/fexdroid/libfexpad.so" ]; then
    export GOW3_PAD_LIB="$HOST/usr/lib/fexdroid/libfexpad.so"
fi

PY="$HOST/usr/bin/python3.13"
LOADER="$HOST/usr/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1"
py() {
    if [ -x "$LOADER" ] && [ -x "$PY" ]; then "$LOADER" "$PY" "$@"; else python3 "$@"; fi
}
cd "$TREE"
# Settings to try without a new build: KEY=VALUE lines (FEX_, GOW3_ or MESA_) in this file.
EXTRA="${GOW3_EXTRA_ENV:-/storage/emulated/0/Download/wipeout/env.txt}"
if [ -f "$EXTRA" ]; then
    while IFS= read -r line || [ -n "$line" ]; do
        line=$(printf '%s' "$line" | tr -d '\r')
        case "$line" in
            FEX_*=*|GOW3_*=*|MESA_*=*) export "$line"; echo "env.txt: $line" ;;
        esac
    done < "$EXTRA"
fi
sample_cpu() {
    py cpu_sample.py &
    SAMPLER=$!
    keep_saves &
    KEEPER=$!
}
case "${1:-game}" in
    game)   sample_cpu; py run.py ;;
    game-direct) sample_cpu; py run.py ;;
    check)  py run.py --check-imports ;;
    vulkan) "$GOW3_PROBE" --vulkan-only ;;
    *)      echo "usage: entry.sh game|game-direct|check|vulkan"; exit 2 ;;
esac
