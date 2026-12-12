#!/bin/bash -e

. ../../include/path.sh

build=_build$ndk_suffix

if [ "$1" == "build" ]; then
	true
elif [ "$1" == "clean" ]; then
	rm -rf $build
	exit 0
else
	exit 255
fi

unset CC CXX
cat >"$prefix_dir/lib/pkgconfig/vulkan.pc" <<'VULKAN_PC'
prefix=/usr/local
includedir=${prefix}/include

Name: Vulkan
Description: Android Vulkan loader and NDK headers
Version: 1.4.335
Libs: -lvulkan
Cflags: -I${includedir}
VULKAN_PC

meson setup $build --cross-file "$prefix_dir"/crossfile.txt \
	-Dopengl=enabled -Dgl-proc-addr=enabled \
	-Dvulkan=enabled -Dvk-proc-addr=enabled \
	-Dvulkan-registry="$PWD/3rdparty/Vulkan-Headers/registry/vk.xml" \
	-Dshaderc=enabled -Ddemos=false

ninja -C $build -j$cores
DESTDIR="$prefix_dir" ninja -C $build install

# add missing library for static linking
# this isn't "-lstdc++" due to a meson bug: https://github.com/mesonbuild/meson/issues/11300
${SED:-sed} '/^Libs:/ s|$| -lc++|' "$prefix_dir/lib/pkgconfig/libplacebo.pc" -i
