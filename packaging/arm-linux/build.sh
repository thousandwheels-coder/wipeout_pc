#!/usr/bin/env bash
# Cross-builds the ARM64 port and packs it for nixport: packaging/arm-linux/dist/wipeout-port.zip
# (port.json, one AppImage, virtualkeys.json). Run ci-deps.sh first. Adapted from the
# packaging/arm-linux of github.com/zFitness/gow3_android (GPL-2.0).
set -euo pipefail
cd -- "$(dirname -- "$0")/../.."
root=$PWD
out=$root/out/arm64-linux
headers=$root/.local-deps/root/usr
sysroot=${GOW3_ARM64_SYSROOT:-$root/.local-deps/arm64-sysroot}
tc=$root/packaging/arm-linux/cross-toolchain.cmake
# The loader of nixport's rootfs: Android has no /lib.
rootfs=${GOW3_ROOTFS_PREFIX:-/data/user/0/ro.cobrabm.fexdroid/files/rootfs}

[[ -d $sysroot/usr/lib/aarch64-linux-gnu ]] ||
    python3 packaging/arm-linux/fetch-sysroot.py --out "$sysroot" --vulkan-headers "$root/.local-deps/Vulkan-Headers"
export GOW3_ARM64_SYSROOT=$sysroot GOW3_ARM64_HEADER_PREFIX=$headers
boost_dir=$(find /usr/lib -maxdepth 4 -type d -name 'Boost-*' -path '*/cmake/*' | sort | tail -n 1)
for patch in gpu/patches/fsr-vulkan/*.patch; do
    git -C gpu/third_party/fsr-vulkan apply --reverse --check "$root/$patch" 2>/dev/null ||
        git -C gpu/third_party/fsr-vulkan apply "$root/$patch"
done

echo "==> 1/4 FEXCore + libgportcpu.so"
cmake -S third_party/FEX -B "$out/fex" -G Ninja -DCMAKE_TOOLCHAIN_FILE="$tc" \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_PROJECT_FEX_INCLUDE="$root/cpu/fex_project.cmake" \
    -DBUILD_TESTING=OFF -DBUILD_THUNKS=OFF -DBUILD_FEXCONFIG=OFF -DBUILD_STEAM_SUPPORT=OFF \
    -DBUILD_FEX_LINUX_TESTS=OFF -DENABLE_ZYDIS=OFF -DTUNE_ARCH=armv8.2-a -DTUNE_CPU=generic
ninja -C "$out/fex" gportcpu

echo "==> 2/4 libgow3gpu.so"
cmake -S gpu -B "$out/gpu" -G Ninja -DCMAKE_TOOLCHAIN_FILE="$tc" \
    -DCMAKE_BUILD_TYPE=RelWithDebInfo -DGOW3_PGO=off -DGOW3_LTO=OFF \
    -Dtsl-robin-map_DIR="$headers/share/cmake/tsl-robin-map" \
    -DVulkanMemoryAllocator_DIR="$headers/share/cmake/VulkanMemoryAllocator" \
    -DBoost_DIR="$boost_dir" -DZydis_DIR="$sysroot/usr/lib/aarch64-linux-gnu/cmake/zydis"
ninja -C "$out/gpu" -k 0 gow3gpu

echo "==> 3/4 gow3-probe"
cc=(clang --target=aarch64-linux-gnu --sysroot="$sysroot" -fuse-ld=lld)
export PKG_CONFIG_SYSROOT_DIR=$sysroot PKG_CONFIG_DONT_DEFINE_PREFIX=1
export PKG_CONFIG_LIBDIR=$sysroot/usr/lib/aarch64-linux-gnu/pkgconfig:$sysroot/usr/share/pkgconfig
packages=(vulkan sdl3 libavformat libavcodec libavutil libswscale libswresample)
read -r -a includes <<< "$(pkg-config --cflags "${packages[@]}")"
read -r -a libraries <<< "$(pkg-config --libs "${packages[@]}")"
mkdir -p "$out/atrac9" "$out/bin"
for source in third_party/LibAtrac9/C/src/*.c; do
    "${cc[@]}" -std=c99 -O2 -w -c "$source" -o "$out/atrac9/$(basename "${source%.c}").o"
done
llvm-ar rcs "$out/libatrac9.a" "$out"/atrac9/*.o
# cpu_check.c is x86 only (probe.c skips the check: the guest CPU provides the instruction sets).
"${cc[@]}" -std=c11 -O2 -g -Wall -Wextra -pthread -no-pie "${includes[@]}" -I. -Isrc \
    src/probe.c src/runtime*.c src/vulkan_smoke.c src/isa_emulate.c src/isa_rewrite.c "$out/libatrac9.a" -lm \
    -L"$out/gpu" -lgow3gpu -L"$out/fex" -lgportcpu -Wl,-rpath,'$ORIGIN/gpu' -rdynamic \
    -Wl,--dynamic-linker="$rootfs/usr/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1" \
    "${libraries[@]}" -o "$out/bin/gow3-probe"

echo "==> 4/4 package"
appdir=$out/pkg/AppDir
rm -rf "$out/pkg"
mkdir -p "$appdir/bin/gpu" "$appdir/lib"
install -m755 "$out/bin/gow3-probe" "$appdir/bin/"
install -m755 "$out/gpu/libgow3gpu.so" "$out/fex/libgportcpu.so" "$appdir/bin/gpu/"
install -m755 packaging/arm-linux/entry.sh packaging/arm-linux/AppRun "$appdir/"
install -m644 packaging/arm-linux/cpu_sample.py "$appdir/"
install -m644 run.py "$appdir/"
cp -R scripts patches launcher "$appdir/"
find "$appdir" -name __pycache__ -prune -exec rm -r {} +
# Libraries the rootfs does not provide, taken from the sysroot.
excluded='^(ld-linux.*|libc|libm|libdl|librt|libpthread|libresolv|libutil|libvulkan|libGL|libGLX|libGLdispatch|libEGL|libgbm|libdrm.*|libX11|libX11-xcb|libxcb.*|libXau|libXdmcp|libXext|libXfixes|libXrender|libXi|libXcursor|libXrandr|libwayland-.*|libasound|libudev|libpulse.*|libfontconfig|libfreetype|libz|libXss|libxkbcommon.*|libgow3gpu|libgportcpu)\.so'
bundle() {
    local name hit
    for name in $(llvm-readelf -d "$1" | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p'); do
        [[ $name =~ $excluded || -e $appdir/lib/$name ]] && continue
        hit=$(find "$sysroot/usr/lib/aarch64-linux-gnu" -maxdepth 2 -name "$name" -print -quit)
        [[ -n $hit ]] || { echo "  not in the sysroot, expected in the rootfs: $name"; continue; }
        install -m755 "$(readlink -f "$hit")" "$appdir/lib/$name"
        bundle "$appdir/lib/$name"
    done
}
bundle "$appdir/bin/gow3-probe"
bundle "$appdir/bin/gpu/libgow3gpu.so"
bundle "$appdir/bin/gpu/libgportcpu.so"
llvm-strip --strip-unneeded "$appdir"/lib/*.so*
# AppImage type 2: the static runtime followed by the squashfs image.
cp launcher/gow3.png "$appdir/.DirIcon"
cp launcher/gow3.png "$appdir/wipeout.png"
printf '[Desktop Entry]\nType=Application\nName=WipEout\nExec=AppRun\nIcon=wipeout\nCategories=Game;\n' > "$appdir/wipeout.desktop"
curl -fsSL --retry 3 -o "$out/pkg/runtime" \
    https://github.com/AppImage/type2-runtime/releases/download/continuous/runtime-aarch64
mksquashfs "$appdir" "$out/pkg/image.squashfs" -root-owned -noappend -comp zstd >/dev/null
cat "$out/pkg/runtime" "$out/pkg/image.squashfs" > "$out/pkg/WipEout-arm64.AppImage"
chmod 755 "$out/pkg/WipEout-arm64.AppImage"
mkdir -p packaging/arm-linux/dist
rm -f packaging/arm-linux/dist/wipeout-port.zip
python3 - packaging/arm-linux/dist/wipeout-port.zip packaging/arm-linux/port.json \
    "$out/pkg/WipEout-arm64.AppImage" packaging/arm-linux/virtualkeys.json <<'PY'
import os
import sys
import zipfile

with zipfile.ZipFile(sys.argv[1], 'w', zipfile.ZIP_DEFLATED, compresslevel=1) as archive:
    for path in sys.argv[2:]:
        archive.write(path, os.path.basename(path))
PY
ls -lh packaging/arm-linux/dist/wipeout-port.zip
