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
# Phone render resolutions only (20:9, like the screen); the in-game menu lists just these.
# GOW3_ALLOWED_RESOLUTIONS in env.txt overrides it.
export GOW3_ALLOWED_RESOLUTIONS="${GOW3_ALLOWED_RESOLUTIONS:-1600x720;1280x576;1120x504}"
# FSR 1 scales a render resolution smaller than the window up (nothing happens at 1600x720, where
# the picture is as large as the window). GOW3_FSR1=0 in env.txt turns it off.
export GOW3_FSR1="${GOW3_FSR1:-1}"
# Game language: 2 is French for this European copy (CUSA05670); 18 is English. GOW3_LANGUAGE in
# env.txt overrides it.
export GOW3_LANGUAGE="${GOW3_LANGUAGE:-2}"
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
# Settings to try without a new build: KEY=VALUE lines (FEX_, GOW3_, MESA_ or TU_, the Turnip
# driver's debug options such as TU_DEBUG=noubwc) in this file.
EXTRA="${GOW3_EXTRA_ENV:-/storage/emulated/0/Download/wipeout/env.txt}"
if [ -f "$EXTRA" ]; then
    while IFS= read -r line || [ -n "$line" ]; do
        line=$(printf '%s' "$line" | tr -d '\r')
        case "$line" in
            FEX_*=*|GOW3_*=*|MESA_*=*|TU_*=*) export "$line"; echo "env.txt: $line" ;;
        esac
    done < "$EXTRA"
fi
sample_cpu() {
    py cpu_sample.py &
    SAMPLER=$!
}
# The game can fault in the start-up of its libc.prx (libc+0x6d760), at random and before the first
# picture; the next start usually gets further. That fault alone starts the game again, so the screen
# only stays black longer. GOW3_START_RETRIES in env.txt changes the limit (0: never).
START_FAULT='Guest fault (signal 11) at guest offset 0x128d760,'
play() {
    retries="${GOW3_START_RETRIES:-15}"
    attempt=0
    while :; do
        first=$(($(wc -l < "$LOG") + 1))
        status=0
        py run.py || status=$?
        [ "$status" -eq 139 ] && [ "$attempt" -lt "$retries" ] &&
            tail -n "+$first" "$LOG" | grep -qF "$START_FAULT" || return "$status"
        attempt=$((attempt + 1))
        echo "Start-up fault: starting the game again ($attempt/$retries)"
        export GOW3_START_RETRY="$attempt"
    done
}
case "${1:-game}" in
    game)   sample_cpu; play ;;
    game-direct) sample_cpu; play ;;
    check)  py run.py --check-imports ;;
    vulkan) "$GOW3_PROBE" --vulkan-only ;;
    *)      echo "usage: entry.sh game|game-direct|check|vulkan"; exit 2 ;;
esac
