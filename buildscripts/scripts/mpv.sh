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

unset CC CXX # meson wants these unset

meson setup $build --cross-file "$prefix_dir"/crossfile.txt \
	--default-library shared \
	-Diconv=disabled -Dlua=enabled -Dlibcurl=enabled \
	-Dlibmpv=true -Dcplayer=false \
	-Dbuild-date=true -Dcplugins=enabled -Dlibavdevice=enabled \
	-Daaudio=enabled -Daudiotrack=enabled -Dopensles=enabled \
	-Degl-android=enabled -Dandroid-media-ndk=enabled \
	-Dgl=enabled -Dvector=enabled -Dzlib=enabled \
	-Drubberband=enabled -Dzimg=enabled -Dvulkan=enabled \
	-Dmanpage-build=disabled

ninja -C $build -j$cores
if [ -f $build/libmpv.a ]; then
	echo >&2 "Meson fucked up, forcing rebuild."
	$0 clean
	exec $0 build
fi
DESTDIR="$prefix_dir" ninja -C $build install
