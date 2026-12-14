#!/usr/bin/env bash
# Build tools of the ARM64 cross build on Ubuntu 24.04 (.github/workflows/arm64-port.yml).
# The target's libraries are not here: fetch-sysroot.py takes them from Debian trixie arm64.
set -euo pipefail
cd -- "$(dirname -- "$0")/../.."
prefix=$PWD/.local-deps/root/usr
sudo apt-get update -qq
sudo apt-get install -y --no-install-recommends \
    clang lld llvm cmake ninja-build pkg-config git curl ca-certificates \
    python3 squashfs-tools glslang-tools libboost-dev robin-map-dev
mkdir -p "$prefix" .local-deps/src
# VulkanMemoryAllocator (header only) with its CMake package.
if [[ ! -f $prefix/include/vk_mem_alloc.h ]]; then
    git clone -q --depth 1 --branch v3.4.0 https://github.com/GPUOpen-LibrariesAndSDKs/VulkanMemoryAllocator.git .local-deps/src/vma
    cmake -S .local-deps/src/vma -B .local-deps/src/vma/build -DCMAKE_INSTALL_PREFIX="$prefix" >/dev/null
    cmake --install .local-deps/src/vma/build >/dev/null
fi
# Ubuntu ships tsl-robin-map's headers without a CMake package.
mkdir -p "$prefix/share/cmake/tsl-robin-map" "$prefix/include"
cp -R /usr/include/tsl "$prefix/include/"
# Boost (header only) is not in the sysroot, and with --sysroot the compiler no longer searches the
# host's /usr/include: the headers go beside the other host-provided ones.
cp -R /usr/include/boost "$prefix/include/"
cat > "$prefix/share/cmake/tsl-robin-map/tsl-robin-mapConfig.cmake" <<'CMAKE'
if(NOT TARGET tsl::robin_map)
    add_library(tsl::robin_map INTERFACE IMPORTED)
    set_target_properties(tsl::robin_map PROPERTIES INTERFACE_INCLUDE_DIRECTORIES "${CMAKE_CURRENT_LIST_DIR}/../../../include")
endif()
CMAKE
# Debian trixie's Vulkan headers are older than the renderer needs.
[[ -d .local-deps/Vulkan-Headers ]] ||
    git clone -q --depth 1 -b vulkan-sdk-1.4.357.0 https://github.com/KhronosGroup/Vulkan-Headers .local-deps/Vulkan-Headers
