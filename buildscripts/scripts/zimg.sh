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

if [ ! -f configure ]; then
	./autogen.sh
fi
CFLAGS="${CFLAGS:-} -flto=full" CXXFLAGS="${CXXFLAGS:-} -flto=full" LDFLAGS="${LDFLAGS:-} -flto=full -fuse-ld=lld" ./configure --host=${ndk_triple} --prefix=/usr/local \
	CC="$CC" CXX="$CXX" AR="$AR" RANLIB="$RANLIB" \
	--enable-static --disable-shared
make -j$cores
make DESTDIR="$prefix_dir" install
${SED:-sed} '/^Libs:/ s|$| -lm -lc++|' "$prefix_dir/lib/pkgconfig/zimg.pc" -i
