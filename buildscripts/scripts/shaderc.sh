#!/bin/bash -e

. ../../include/path.sh
. ../../include/depinfo.sh

build=_build$ndk_suffix

if [ "$1" == "build" ]; then
	true
elif [ "$1" == "clean" ]; then
	rm -rf "$build"
	exit 0
else
	exit 255
fi

cmake -DCMAKE_C_FLAGS="-flto=full" -DCMAKE_CXX_FLAGS="-flto=full" -DCMAKE_SHARED_LINKER_FLAGS="-flto=full -fuse-ld=lld" -DCMAKE_EXE_LINKER_FLAGS="-flto=full -fuse-ld=lld" -S . -B "$build" \
	-DCMAKE_TOOLCHAIN_FILE="$ANDROID_NDK_ROOT/build/cmake/android.toolchain.cmake" \
	-DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-24 \
	-DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$prefix_dir" \
	-DSHADERC_SKIP_TESTS=ON -DSHADERC_SKIP_EXAMPLES=ON \
	-DSHADERC_SKIP_EXECUTABLES=ON -DSHADERC_SKIP_COPYRIGHT_CHECK=ON \
	-DSHADERC_ENABLE_INSTALL=ON -DSHADERC_ENABLE_WGSL_OUTPUT=OFF \
	-DSPIRV_SKIP_TESTS=ON -DSPIRV_SKIP_EXECUTABLES=ON \
	-DENABLE_GLSLANG_BINARIES=OFF

cmake --build "$build" --parallel "$cores"
cmake --install "$build"
