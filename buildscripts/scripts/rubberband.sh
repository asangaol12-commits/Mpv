#!/bin/bash -e

. ../../include/path.sh

build=_build$ndk_suffix

if [ "$1" == "build" ]; then
	true
elif [ "$1" == "clean" ]; then
	rm -rf "$build"
	exit 0
else
	exit 255
fi

unset CC CXX
meson setup "$build" --cross-file "$prefix_dir/crossfile.txt" \
	-Ddefault_library=static \
	-Dtests=disabled \
	-Dcmdline=disabled \
	-Dladspa=disabled \
	-Dlv2=disabled \
	-Dvamp=disabled \
	-Djni=disabled
ninja -C "$build" -j$cores
DESTDIR="$prefix_dir" ninja -C "$build" install
${SED:-sed} '/^Libs:/ s|$| -lm -lc++|' "$prefix_dir/lib/pkgconfig/rubberband.pc" -i
