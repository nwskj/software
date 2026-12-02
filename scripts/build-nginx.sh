#!/usr/bin/env bash
# 多平台静态 nginx 构建
#   build-nginx.sh <target> <version> <outdir>
#
# target: linux-amd64 linux-386 linux-arm64 linux-arm
#         windows-amd64 windows-386
#         freebsd-amd64 freebsd-arm64   (必须在 FreeBSD 上执行)
#
# 产物: <outdir>/nginx-<version>-<target>[.exe]
# OpenSSL / PCRE2 / zlib 全部静态编入，strip 符号，-O2 + gc-sections
#
# 环境变量:
#   JOBS           并行度（默认 CPU 核数）
#   MAKE           使用的 make（FreeBSD 需要 gmake）
#   NGX_BINFMT=1   宿主机已注册 qemu binfmt（交叉编译时不套用探测补丁）
#   BUILDROOT      构建目录（默认 ./.build）
set -euo pipefail

TARGET=${1:?}
VERSION=${2:?}
OUTDIR=${3:-dist}
mkdir -p "$OUTDIR"
OUTDIR=$(cd "$OUTDIR" && pwd)

MAKE=${MAKE:-make}
JOBS=${JOBS:-$( (nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 2) )}
BUILDROOT=${BUILDROOT:-$PWD/.build}
SRC=$BUILDROOT/src
mkdir -p "$SRC"

PCRE_VER=10.45
ZLIB_VER=1.3.1
SSL_VER=3.0.16

fail() { echo "---- 失败 ----"; tail -40 "$1" 2>/dev/null; exit 1; }

# ---------------- 平台参数 ----------------
CC=""; AR=""; RANLIB=""; HOST=""; SSL_T=""; EXE=""; OS="linux"
CROSS=0; WIN=0; PTR=""
case "$TARGET" in
  linux-amd64)   CC=gcc;                     SSL_T=linux-x86_64 ;;
  linux-386)     CC="gcc -m32";              SSL_T=linux-generic32; PTR=4 ;;
  linux-arm64)   CC=aarch64-linux-gnu-gcc;   SSL_T=linux-aarch64; HOST=aarch64-linux-gnu; CROSS=1 ;;
  linux-arm)     CC=arm-linux-gnueabihf-gcc; SSL_T=linux-armv4;   HOST=arm-linux-gnueabihf; CROSS=1; PTR=4 ;;
  windows-amd64) CC=x86_64-w64-mingw32-gcc;  SSL_T=mingw64; HOST=x86_64-w64-mingw32; CROSS=1; WIN=1; EXE=.exe ;;
  windows-386)   CC=i686-w64-mingw32-gcc;    SSL_T=mingw;   HOST=i686-w64-mingw32;   CROSS=1; WIN=1; EXE=.exe; PTR=4 ;;
  freebsd-amd64|freebsd-arm64) CC=cc; OS=freebsd ;;
  *) echo "unknown target: $TARGET"; exit 2 ;;
esac
AR=${AR:-ar}
RANLIB=${RANLIB:-ranlib}

# ---------------- 源码下载 ----------------
fetch() { [ -s "$SRC/$2" ] || curl -sSL --retry 3 --retry-delay 2 -o "$SRC/$2" "$1"; }
fetch "https://nginx.org/download/nginx-$VERSION.tar.gz" "nginx-$VERSION.tar.gz"
fetch "https://github.com/PCRE2Project/pcre2/releases/download/pcre2-$PCRE_VER/pcre2-$PCRE_VER.tar.gz" "pcre2-$PCRE_VER.tar.gz"
fetch "https://github.com/madler/zlib/releases/download/v$ZLIB_VER/zlib-$ZLIB_VER.tar.gz" "zlib-$ZLIB_VER.tar.gz"
fetch "https://www.openssl.org/source/openssl-$SSL_VER.tar.gz" "openssl-$SSL_VER.tar.gz"

cd "$SRC"
for t in "nginx-$VERSION" "pcre2-$PCRE_VER" "zlib-$ZLIB_VER" "openssl-$SSL_VER"; do
  [ -d "$t" ] || tar xzf "$t.tar.gz"
done

WORK=$BUILDROOT/$TARGET
PREFIX=$WORK/prefix
rm -rf "$WORK"; mkdir -p "$PREFIX"

# ---------------- configure 探测补丁（无 binfmt 的交叉编译） ----------------
patch_cross() {
  local ng=$1
  python3 - "$ng" "$PTR" "$WIN" <<'PY'
import os, sys
ng, ptr, win = sys.argv[1], sys.argv[2], sys.argv[3]

f = os.path.join(ng, 'auto/feature')
s = open(f).read()
if 'NGX_CROSS_BUILD' not in s:
    s = s.replace("ngx_found=no\n",
                  "ngx_found=no\n\nif [ -n \"$NGX_CROSS_BUILD\" ]; then\n"
                  "    case \"$ngx_feature_run\" in\n        yes|value) ngx_feature_run= ;;\n    esac\nfi\n", 1)
    open(f, 'w').write(s)

g = os.path.join(ng, 'auto/types/sizeof')
s = open(g).read()
old = 'if [ -x $NGX_AUTOTEST ]; then\n    ngx_size=`$NGX_AUTOTEST`\n    echo " $ngx_size bytes"\nfi'
new = ('if [ -x $NGX_AUTOTEST ] && [ -n "$NGX_CROSS_BUILD" ]; then\n'
       '    case "$ngx_type" in\n'
       '        int|sig_atomic_t) ngx_size=4 ;;\n'
       '        *)                ngx_size=${NGX_PTR_SIZE:-8} ;;\n'
       '    esac\n'
       '    echo " $ngx_size bytes (cross)"\n'
       'elif [ -x $NGX_AUTOTEST ]; then\n'
       '    ngx_size=`$NGX_AUTOTEST`\n'
       '    echo " $ngx_size bytes"\n'
       'fi')
if old in s:
    open(g, 'w').write(s.replace(old, new, 1))

if win == "1":
    o = os.path.join(ng, 'auto/options')
    s = open(o).read()
    if 'NGX_AUTOTEST="$NGX_AUTOTEST.exe"' not in s:
        s = s.replace('if [ ".$NGX_PLATFORM" = ".win32" ]; then\n    NGX_WINE=$WINE\nfi',
                      'if [ ".$NGX_PLATFORM" = ".win32" ]; then\n    NGX_WINE=$WINE\n    NGX_AUTOTEST="$NGX_AUTOTEST.exe"\nfi', 1)
        open(o, 'w').write(s)
PY
}

# ---------------- 依赖库（静态） ----------------
echo "== $TARGET: zlib $ZLIB_VER"
cp -r "$SRC/zlib-$ZLIB_VER" "$WORK/zlib"
( cd "$WORK/zlib" \
  && CC="$CC" AR="$AR" CFLAGS="-O2 -fPIC" ./configure --static --prefix="$PREFIX" \
  && $MAKE -j"$JOBS" libz.a \
  && $MAKE install ) > "$WORK/zlib.log" 2>&1 || fail "$WORK/zlib.log"

echo "== $TARGET: pcre2 $PCRE_VER"
cp -r "$SRC/pcre2-$PCRE_VER" "$WORK/pcre"
HOSTARG=""; [ -n "$HOST" ] && HOSTARG="--host=$HOST"
( cd "$WORK/pcre" \
  && ./configure $HOSTARG --enable-pcre2-8 --disable-pcre2-16 --disable-pcre2-32 \
       --disable-shared --enable-static --disable-jit --prefix="$PREFIX" \
       CC="$CC" AR="$AR" CFLAGS="-O2 -fPIC" \
  && $MAKE -j"$JOBS" \
  && $MAKE install ) > "$WORK/pcre.log" 2>&1 || fail "$WORK/pcre.log"
mkdir -p "$WORK/pcre/.libs"
cp "$PREFIX/lib/libpcre2-8.a" "$WORK/pcre/.libs/" 2>/dev/null || true

echo "== $TARGET: openssl $SSL_VER"
cp -r "$SRC/openssl-$SSL_VER" "$WORK/ssl"
( cd "$WORK/ssl" \
  && CC="$CC" AR="$AR" RANLIB="$RANLIB" ./Configure "$SSL_T" \
       no-shared no-tests no-async no-legacy -fPIC \
       --prefix="$PREFIX" --openssldir="$PREFIX/ssl" \
  && $MAKE -j"$JOBS" build_libs ) > "$WORK/ssl.log" 2>&1 || fail "$WORK/ssl.log"
mkdir -p "$PREFIX/lib"
cp "$WORK/ssl/libssl.a" "$WORK/ssl/libcrypto.a" "$PREFIX/lib/"
mkdir -p "$WORK/ssl/.openssl/lib" "$WORK/ssl/.openssl/include"
cp -r "$WORK/ssl/include/." "$WORK/ssl/.openssl/include/"
cp "$WORK/ssl/libssl.a" "$WORK/ssl/libcrypto.a" "$WORK/ssl/.openssl/lib/"

# ---------------- nginx ----------------
echo "== $TARGET: nginx $VERSION"
cp -r "$SRC/nginx-$VERSION" "$WORK/nginx"
if [ "$CROSS" = 1 ] && [ -z "${NGX_BINFMT:-}" ]; then
  patch_cross "$WORK/nginx"
fi
cd "$WORK/nginx"
[ -n "$PTR" ] && export NGX_PTR_SIZE=$PTR

WANT_STATIC=1
[ "$OS" = freebsd ] && WANT_STATIC=0   # FreeBSD/clang 下 -static 与 libthr 冲突

if [ "$WIN" = 1 ]; then
  COPT="-O2 -s -ffunction-sections -fdata-sections -I$PREFIX/include"
  LOPT="-Wl,--gc-sections -s -L$PREFIX/lib -static -lcrypt32 -lws2_32"
elif [ "$WANT_STATIC" = 1 ]; then
  COPT="-O2 -s -ffunction-sections -fdata-sections -I$PREFIX/include"
  LOPT="-Wl,--gc-sections -s -L$PREFIX/lib -static"
else
  COPT="-O2 -s -ffunction-sections -fdata-sections -I$PREFIX/include -D_GNU_SOURCE"
  LOPT="-Wl,--gc-sections -s -L$PREFIX/lib"
fi

NGX_ARGS=(
  --prefix=/usr/local/nginx --sbin-path=sbin/nginx$EXE
  --conf-path=conf/nginx.conf --pid-path=logs/nginx.pid
  --error-log-path=logs/error.log --http-log-path=logs/access.log
  --lock-path=logs/nginx.lock
  --with-http_ssl_module --with-http_v2_module
  --with-http_realip_module --with-http_stub_status_module
  --with-http_gzip_static_module --with-http_slice_module
  --without-http_ssi_module --without-http_userid_module
  --without-http_empty_gif_module --without-http_browser_module
  --without-http_autoindex_module --without-http_grpc_module
  --without-http_upstream_keepalive_module
  --without-mail_pop3_module --without-mail_imap_module --without-mail_smtp_module
  --without-stream_geo_module --without-stream_map_module
  --without-stream_split_clients_module --without-stream_return_module
  --without-stream_upstream_hash_module --without-stream_upstream_least_conn_module
  --without-stream_upstream_zone_module --without-stream_upstream_random_module
  --without-stream_limit_conn_module --without-stream_access_module
  --with-pcre="$WORK/pcre" --with-openssl="$WORK/ssl" --with-zlib="$WORK/zlib"
)
[ "$WIN" != 1 ] && NGX_ARGS+=( --with-threads )
[ "$WIN" = 1 ] && NGX_ARGS+=( --crossbuild=win32 )
if [ "$CROSS" = 1 ] && [ -z "${NGX_BINFMT:-}" ]; then
  export NGX_CROSS_BUILD=1
fi
NGX_ARGS+=( --with-cc-opt="$COPT" --with-ld-opt="$LOPT" )

( cd "$WORK/nginx" && CC="$CC" ./configure "${NGX_ARGS[@]}" ) > "$WORK/configure.log" 2>&1 \
  || { echo "---- configure 失败 ----"; tail -40 "$WORK/configure.log"; exit 1; }

# 让 nginx 跳过内置 openssl / pcre / zlib 的二次构建
find "$WORK/ssl/.openssl" -type f -exec touch {} +
touch "$WORK/pcre/Makefile" "$WORK/pcre/.libs/libpcre2-8.a" "$WORK/zlib/libz.a" 2>/dev/null || true

rm -f "objs/nginx$EXE"
( cd "$WORK/nginx" && $MAKE -j"$JOBS" ) > "$WORK/make.log" 2>&1 || { echo "---- make 失败 ----"; tail -50 "$WORK/make.log"; exit 1; }

BIN="objs/nginx$EXE"
case "$TARGET" in
  windows-amd64) x86_64-w64-mingw32-strip --strip-all "$BIN" 2>/dev/null || true ;;
  windows-386)   i686-w64-mingw32-strip --strip-all "$BIN" 2>/dev/null || true ;;
  *)             strip --strip-all "$BIN" 2>/dev/null || strip -x "$BIN" 2>/dev/null || true ;;
esac

OUT="$OUTDIR/nginx-$VERSION-$TARGET$EXE"
cp "$BIN" "$OUT"
echo "OK: $OUT"
ls -lh "$OUT"
file "$OUT" || true
