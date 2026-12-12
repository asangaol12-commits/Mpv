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

abi=arm64-v8a
[[ "$prefix_name" == "armv7l" ]] && abi=armeabi-v7a
[[ "$prefix_name" == "x86" ]] && abi=x86
[[ "$prefix_name" == "x86_64" ]] && abi=x86_64

cmake -DCMAKE_C_FLAGS="-flto=full" -DCMAKE_CXX_FLAGS="-flto=full" -DCMAKE_SHARED_LINKER_FLAGS="-flto=full -fuse-ld=lld" -DCMAKE_EXE_LINKER_FLAGS="-flto=full -fuse-ld=lld" -S . -B "$build" \
	-DCMAKE_TOOLCHAIN_FILE="$ANDROID_NDK_ROOT/build/cmake/android.toolchain.cmake" \
	-DANDROID_ABI="$abi" \
	-DANDROID_PLATFORM=android-24 \
	-DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_INSTALL_PREFIX="$prefix_dir" \
	-DBUILD_SHARED_LIBS=OFF \
	-DWITH_LSR_BINDINGS=OFF \
	-DWITH_OPENMP=OFF
cmake --build "$build" --parallel "$cores"
cmake --install "$build"
${SED:-sed} '/^Libs:/ s|$| -lm|' "$prefix_dir/lib/pkgconfig/soxr.pc" -i
