#!/usr/bin/env bash
set -euo pipefail

# Deteksi direktori root proyek & Android NDK secara otomatis
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
JNIDIR="$REPO_DIR/app/src/main/jniLibs/arm64-v8a"
WORK_DIR="${WORK_DIR:-$REPO_DIR/.python_build_work}"
PY_SYSROOT="${PY_SYSROOT:-$WORK_DIR/sysroot}"

PY_VER="3.14.0"
OSSL_VER="3.4.0"
API_LEVEL="26"

# Cari Android NDK (mendukung env ANDROID_NDK_HOME / ANDROID_HOME / /opt/android-sdk)
NDK_DIR="${ANDROID_NDK_HOME:-}"
if [ -z "$NDK_DIR" ] && [ -d "$REPO_DIR/buildscripts/sdk/ndk" ]; then
    NDK_DIR="$(find "$REPO_DIR/buildscripts/sdk/ndk" -maxdepth 1 -mindepth 1 | sort -V | tail -n 1)"
fi
if [ -z "$NDK_DIR" ] && [ -n "${ANDROID_HOME:-}" ] && [ -d "$ANDROID_HOME/ndk" ]; then
    NDK_DIR="$(find "$ANDROID_HOME/ndk" -maxdepth 1 -mindepth 1 | sort -V | tail -n 1)"
fi
if [ -z "$NDK_DIR" ] && [ -d "/opt/android-sdk/ndk" ]; then
    NDK_DIR="$(find /opt/android-sdk/ndk -maxdepth 1 -mindepth 1 | sort -V | tail -n 1)"
fi
if [ -z "$NDK_DIR" ] || [ ! -d "$NDK_DIR" ]; then
    echo "ERROR: Android NDK tidak ditemukan. Set ANDROID_NDK_HOME atau ANDROID_HOME."
    exit 1
fi

TOOLCHAIN="$NDK_DIR/toolchains/llvm/prebuilt/linux-x86_64"
export PATH="$TOOLCHAIN/bin:$PATH"
ANDROID_CC="aarch64-linux-android${API_LEVEL}-clang"
ANDROID_CXX="aarch64-linux-android${API_LEVEL}-clang++"
ANDROID_AR="llvm-ar"
ANDROID_RANLIB="llvm-ranlib"
ANDROID_READELF="llvm-readelf"
ANDROID_STRIP="llvm-strip"

REAL_JNIDIR="$(readlink -m "$JNIDIR")"
mkdir -p "$WORK_DIR" "$PY_SYSROOT" "$REAL_JNIDIR"

# 1. Build OpenSSL untuk Android arm64 jika belum tersedia
if [ ! -f "$PY_SYSROOT/lib/libssl.so" ]; then
    echo "==> Mengunduh & mengompilasi OpenSSL $OSSL_VER..."
    cd "$WORK_DIR"
    [ -f "openssl-${OSSL_VER}.tar.gz" ] || curl -fL -o "openssl-${OSSL_VER}.tar.gz" "https://www.openssl.org/source/openssl-${OSSL_VER}.tar.gz"
    rm -rf "openssl-${OSSL_VER}" && tar -xzf "openssl-${OSSL_VER}.tar.gz"
    cd "openssl-${OSSL_VER}"
    CC="$ANDROID_CC" CXX="$ANDROID_CXX" AR="$ANDROID_AR" RANLIB="$ANDROID_RANLIB" ANDROID_NDK_ROOT="$NDK_DIR" ./Configure android-arm64 -D__ANDROID_API__=$API_LEVEL shared no-tests --prefix="$PY_SYSROOT" --libdir=lib
    make -j"$(nproc)"
    make install_sw
fi

# 2. Build Python 3.14 untuk Android arm64 jika belum tersedia
if [ ! -f "$PY_SYSROOT/bin/python3.14" ]; then
    echo "==> Mengunduh & mengompilasi Python $PY_VER..."
    cd "$WORK_DIR"
    [ -f "Python-${PY_VER}.tgz" ] || curl -fL -o "Python-${PY_VER}.tgz" "https://www.python.org/ftp/python/${PY_VER}/Python-${PY_VER}.tgz"
    rm -rf "Python-${PY_VER}" && tar -xzf "Python-${PY_VER}.tgz"

    # Build Python host terlebih dahulu menggunakan GCC host Ubuntu (wajib untuk cross-compile Python 3.14)
    mkdir -p "$WORK_DIR/host_build" && cd "$WORK_DIR/host_build"
    "$WORK_DIR/Python-${PY_VER}/configure" --prefix="$WORK_DIR/host_prefix"
    make -j"$(nproc)" && make install

    # Cross-compile Python untuk Android arm64
    mkdir -p "$WORK_DIR/target_build" && cd "$WORK_DIR/target_build"
    cat << 'SITE' > config.site
ac_cv_file__dev_ptmx=yes
ac_cv_file__dev_ptc=no
ac_cv_lib_zstd_ZSTD_createCDict=no
ac_cv_header_zstd_h=no
py_cv_module__zstd=n/a
SITE
    CC="$ANDROID_CC" CXX="$ANDROID_CXX" AR="$ANDROID_AR" RANLIB="$ANDROID_RANLIB" READELF="$ANDROID_READELF" STRIP="$ANDROID_STRIP" \
        PKG_CONFIG_LIBDIR="" PKG_CONFIG_PATH="" CONFIG_SITE="$PWD/config.site" "$WORK_DIR/Python-${PY_VER}/configure" \
        --host=aarch64-linux-android \
        --build="$(uname -m)-pc-linux-gnu" \
        --with-build-python="$WORK_DIR/host_prefix/bin/python3.14" \
        --with-openssl="$PY_SYSROOT" \
        --enable-shared \
        --without-ensurepip \
        --disable-test-modules \
        --without-zstd \
        --prefix="$PY_SYSROOT" \
        CPPFLAGS="-I$PY_SYSROOT/include" \
        LDFLAGS="-L$PY_SYSROOT/lib -Wl,-rpath,'\$\$ORIGIN'"
    make -j"$(nproc)"
    make install
fi

# 3. Salin biner Python, OpenSSL, dan ekstensi C ke jniLibs
echo "==> Menyalin pustaka native ke $JNIDIR..."
cp -f "$PY_SYSROOT/bin/python3.14" "$JNIDIR/libpython_bin.so"
cp -f "$PY_SYSROOT/lib/libpython3.14.so" "$JNIDIR/"
cp -f "$PY_SYSROOT/lib/libcrypto.so" "$JNIDIR/"
cp -f "$PY_SYSROOT/lib/libssl.so" "$JNIDIR/"
for ext in "$PY_SYSROOT/lib/python3.14/lib-dynload/"*.so; do
    [ -f "$ext" ] && cp -f "$ext" "$JNIDIR/libpyext_$(basename "$ext")"
done

# 4. Kemas stdlib Python tanpa kompresi (ZIP_STORED) & pangkas modul tidak perlu
echo "==> Mengemas libpython_stdlib.so..."
python3 - "$PY_SYSROOT/lib/python3.14" "$JNIDIR/libpython_stdlib.so" << 'PYEOF'
import os, sys, zipfile
src, dst = sys.argv[1], sys.argv[2]
skip = {"test", "tests", "tkinter", "turtledemo", "idlelib", "ensurepip", "pydoc_data", "lib2to3", "distutils", "__pycache__"}
with zipfile.ZipFile(dst, "w", zipfile.ZIP_STORED) as zf:
    for root, dirs, files in os.walk(src):
        dirs[:] = [d for d in dirs if d not in skip]
        for f in files:
            if not f.endswith((".pyc", ".pyo", ".a", ".whl")):
                full = os.path.join(root, f)
                zf.write(full, os.path.relpath(full, src))
PYEOF

# 5. Unduh yt-dlp terbaru
echo "==> Mengunduh yt-dlp terbaru..."
curl -fL -o "$JNIDIR/libytdlp.so" "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp"

# 6. Buat wrapper & bootstrap
cat << 'WRAP' > "$JNIDIR/libytdlp_exec.so"
#!/system/bin/sh
DIR="$(dirname "$0")"
export LD_LIBRARY_PATH="$DIR"
export PYTHONHOME="$DIR"
export PYTHONPATH="$DIR/libpython_stdlib.so"
[ -n "$MPV_CA_FILE" ] && [ -s "$MPV_CA_FILE" ] && export SSL_CERT_FILE="$MPV_CA_FILE"
if [ -n "$MPV_CACHE_DIR" ] && [ -d "$MPV_CACHE_DIR" ]; then
    export TMPDIR="$MPV_CACHE_DIR" TEMP="$MPV_CACHE_DIR" TMP="$MPV_CACHE_DIR" HOME="$MPV_CACHE_DIR"
fi
YTDLP_PATH="$DIR/libytdlp.so"
[ -n "$YTDLP_OVERRIDE" ] && [ -s "$YTDLP_OVERRIDE" ] && YTDLP_PATH="$YTDLP_OVERRIDE"
exec "$DIR/libpython_bin.so" -S "$DIR/libytdlp_boot.so" "$YTDLP_PATH" "$@"
WRAP
chmod +x "$JNIDIR/libytdlp_exec.so"

cat << 'BOOT' > "$JNIDIR/libytdlp_boot.so"
import sys, os, runpy, importlib.machinery, importlib.util
lib_dir = os.environ.get("LD_LIBRARY_PATH", "")
class SoFinder:
    @classmethod
    def find_spec(cls, fullname, path=None, target=None):
        so_path = os.path.join(lib_dir, f"libpyext_{fullname}.cpython-314-aarch64-linux-android.so")
        if os.path.exists(so_path):
            loader = importlib.machinery.ExtensionFileLoader(fullname, so_path)
            return importlib.util.spec_from_file_location(fullname, so_path, loader=loader)
        return None
sys.meta_path.insert(0, SoFinder)
if len(sys.argv) > 1:
    sys.argv.pop(0)
    sys.path.insert(0, sys.argv[0])
    runpy.run_path(sys.argv[0], run_name="__main__")
BOOT

# 7. Strip simbol debug ELF
for f in "$JNIDIR"/*.so; do
    file "$f" | grep -q "ELF" && "$ANDROID_STRIP" --strip-unneeded "$f"
done

echo "Selesai! Ukuran jniLibs: $(du -sh "$JNIDIR" | cut -f1)"
