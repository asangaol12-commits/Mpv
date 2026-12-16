#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
JNIDIR="$REPO_DIR/app/src/main/jniLibs/arm64-v8a"
WORK_DIR="${WORK_DIR:-$REPO_DIR/.python_build_work}"
PY_SYSROOT="${PY_SYSROOT:-$WORK_DIR/sysroot}"

PY_VER="3.14.0"
OSSL_VER="3.4.0"
API_LEVEL="26"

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
    CC="$ANDROID_CC" CXX="$ANDROID_CXX" AR="$ANDROID_AR" RANLIB="$ANDROID_RANLIB" ANDROID_NDK_ROOT="$NDK_DIR" ./Configure android-arm64 -D__ANDROID_API__=$API_LEVEL shared no-tests -flto=full -fuse-ld=lld --prefix="$PY_SYSROOT" --libdir=lib
    make -j"$(nproc)"
    make install_sw
fi

# 2. Build Python 3.14 untuk Android arm64 jika belum tersedia
if [ ! -f "$PY_SYSROOT/bin/python3.14" ] || [ ! -x "$WORK_DIR/host_prefix/bin/python3.14" ]; then
    echo "==> Mengunduh & mengompilasi Python $PY_VER..."
    cd "$WORK_DIR"
    [ -f "Python-${PY_VER}.tgz" ] || curl -fL -o "Python-${PY_VER}.tgz" "https://www.python.org/ftp/python/${PY_VER}/Python-${PY_VER}.tgz"
    rm -rf "Python-${PY_VER}" && tar -xzf "Python-${PY_VER}.tgz"

    if [ ! -x "$WORK_DIR/host_prefix/bin/python3.14" ]; then
        rm -rf "$WORK_DIR/host_build" "$WORK_DIR/host_prefix"
        mkdir -p "$WORK_DIR/host_build" && cd "$WORK_DIR/host_build"
        py_cv_module__ssl=n/a py_cv_module__hashlib=n/a \
            "$WORK_DIR/Python-${PY_VER}/configure" --prefix="$WORK_DIR/host_prefix"
        make -j"$(nproc)" && make install
    fi

    if [ ! -f "$PY_SYSROOT/bin/python3.14" ]; then
        rm -rf "$WORK_DIR/target_build"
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
            --with-lto=full \
            --prefix="$PY_SYSROOT" \
            CPPFLAGS="-I$PY_SYSROOT/include" \
            LDFLAGS="-L$PY_SYSROOT/lib -fuse-ld=lld -Wl,-rpath,'\$\$ORIGIN'"
        make -j"$(nproc)"
        make install
    fi
fi

HOST_PY="$WORK_DIR/host_prefix/bin/python3.14"

# 3. Salin biner Python, OpenSSL, dan hanya ekstensi C yang dibutuhkan yt-dlp
echo "==> Menyalin pustaka native ke $JNIDIR..."
cp -f "$PY_SYSROOT/bin/python3.14" "$JNIDIR/libpython_bin.so"
cp -f "$PY_SYSROOT/lib/libpython3.14.so" "$JNIDIR/"
cp -f "$PY_SYSROOT/lib/libcrypto.so" "$JNIDIR/"
cp -f "$PY_SYSROOT/lib/libssl.so" "$JNIDIR/"

rm -f "$JNIDIR"/libpyext_*.so
KEEP_EXTS=(
    _socket select _ssl _hashlib _hmac _blake2 _md5 _sha1 _sha2 _sha3
    zlib binascii _struct array math unicodedata
    pyexpat _elementtree _posixsubprocess fcntl
    _datetime _zoneinfo _json _random _bisect _heapq
    _pickle _csv _opcode _contextvars _queue _asyncio
)
for mod in "${KEEP_EXTS[@]}"; do
    for ext in "$PY_SYSROOT/lib/python3.14/lib-dynload/${mod}".*.so; do
        [ -f "$ext" ] && cp -f "$ext" "$JNIDIR/libpyext_$(basename "$ext")"
    done
done

# 4. Prekompilasi bytecode & kemas stdlib Python tanpa kompresi (ZIP_STORED)
echo "==> Mengemas libpython_stdlib.so..."
"$HOST_PY" -m compileall -q -b -j 0 --invalidation-mode unchecked-hash \
    -x '/(test|tests|tkinter|turtledemo|idlelib|ensurepip|pydoc_data|lib2to3|distutils)/' \
    "$PY_SYSROOT/lib/python3.14" >/dev/null 2>&1 || true
"$HOST_PY" - "$PY_SYSROOT/lib/python3.14" "$JNIDIR/libpython_stdlib.so" << 'PYEOF'
import os, sys, zipfile
src, dst = sys.argv[1], sys.argv[2]
skip = {"test", "tests", "tkinter", "turtledemo", "idlelib", "ensurepip", "pydoc_data", "lib2to3", "distutils", "__pycache__"}
with zipfile.ZipFile(dst, "w", zipfile.ZIP_STORED) as zf:
    for root, dirs, files in os.walk(src):
        dirs[:] = [d for d in dirs if d not in skip]
        for f in sorted(files):
            if not f.endswith((".pyo", ".a", ".whl")):
                full = os.path.join(root, f)
                zf.write(full, os.path.relpath(full, src))
PYEOF

# 5. Unduh yt-dlp terbaru & prekompilasi bytecode (ZIP_DEFLATED)
echo "==> Mengunduh yt-dlp terbaru..."
curl -fL --retry 5 --retry-delay 2 -o "$JNIDIR/libytdlp.so" "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp"
echo "==> Prekompilasi bytecode yt-dlp..."
"$HOST_PY" - "$JNIDIR/libytdlp.so" << 'PYEOF2'
import sys, os, zipfile, tempfile, shutil, compileall, py_compile
path = sys.argv[1]
data = open(path, "rb").read()
shebang = data[:data.index(b"\n") + 1] if data.startswith(b"#!") else b""
tmp = tempfile.mkdtemp()
try:
    with zipfile.ZipFile(path) as z:
        z.extractall(tmp)
    compileall.compile_dir(tmp, quiet=1, legacy=True, workers=1,
                           invalidation_mode=py_compile.PycInvalidationMode.UNCHECKED_HASH)
    out = path + ".new"
    with open(out, "wb") as f:
        f.write(shebang)
        with zipfile.ZipFile(f, "w", zipfile.ZIP_DEFLATED) as z:
            for root, _, files in os.walk(tmp):
                for n in sorted(files):
                    full = os.path.join(root, n)
                    z.write(full, os.path.relpath(full, tmp))
    shutil.copymode(path, out)
    os.replace(out, path)
finally:
    shutil.rmtree(tmp)
PYEOF2

# 6. Buat wrapper & bootstrap
cat << 'WRAP' > "$JNIDIR/libytdlp_exec.so"
#!/system/bin/sh
DIR="$(dirname "$0")"
export LD_LIBRARY_PATH="$DIR"
export PYTHONHOME="$DIR"
export PYTHONPATH="$DIR/libpython_stdlib.so"
export PYTHONDONTWRITEBYTECODE=1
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
_EXT_MAP = {}
if lib_dir and os.path.isdir(lib_dir):
    _prefix = "libpyext_"
    _suffix = ".cpython-314-aarch64-linux-android.so"
    for _fn in os.listdir(lib_dir):
        if _fn.startswith(_prefix) and _fn.endswith(_suffix):
            _EXT_MAP[_fn[len(_prefix):-len(_suffix)]] = os.path.join(lib_dir, _fn)

class SoFinder:
    @classmethod
    def find_spec(cls, fullname, path=None, target=None):
        so_path = _EXT_MAP.get(fullname)
        if so_path:
            loader = importlib.machinery.ExtensionFileLoader(fullname, so_path)
            return importlib.util.spec_from_file_location(fullname, so_path, loader=loader)
        return None

sys.meta_path.insert(0, SoFinder)

def _ensure_precompiled(zip_path):
    if not zip_path or not os.path.isfile(zip_path) or os.path.dirname(zip_path) == lib_dir:
        return
    import zipfile, tempfile, shutil, compileall, py_compile
    tag = sys.implementation.cache_tag
    try:
        with zipfile.ZipFile(zip_path, "r") as z:
            names = z.namelist()
            if any(n.endswith(f".{tag}.pyc") or n.endswith(".pyc") for n in names):
                return
            data = open(zip_path, "rb").read()
            shebang = data[:data.index(b"\n") + 1] if data.startswith(b"#!") else b""
            tmp = tempfile.mkdtemp(dir=os.path.dirname(zip_path))
            try:
                z.extractall(tmp)
                compileall.compile_dir(
                    tmp, quiet=1, legacy=True, workers=1,
                    invalidation_mode=py_compile.PycInvalidationMode.UNCHECKED_HASH
                )
                out = zip_path + ".tmp"
                with open(out, "wb") as f:
                    f.write(shebang)
                    with zipfile.ZipFile(f, "w", zipfile.ZIP_DEFLATED) as zout:
                        for root, _, files in os.walk(tmp):
                            for n in sorted(files):
                                full = os.path.join(root, n)
                                zout.write(full, os.path.relpath(full, tmp))
                shutil.copymode(zip_path, out)
                os.replace(out, zip_path)
            finally:
                shutil.rmtree(tmp, ignore_errors=True)
    except Exception:
        pass

if len(sys.argv) > 1:
    sys.argv.pop(0)
    target_script = sys.argv[0]
    _ensure_precompiled(target_script)
    if len(sys.argv) > 1 and sys.argv[1] == "--precompile-only":
        sys.exit(0)
    sys.path.insert(0, target_script)
    runpy.run_path(target_script, run_name="__main__")
BOOT

# 7. Strip simbol debug ELF
for f in "$JNIDIR"/*.so; do
    file "$f" | grep -q "ELF" && "$ANDROID_STRIP" --strip-unneeded "$f"
done

echo "Selesai! Ukuran jniLibs: $(du -sh "$JNIDIR" | cut -f1)"
