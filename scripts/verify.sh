#!/usr/bin/env bash
# 产物运行验证：起服务 → 请求 → 退出
#   verify.sh <binary> <target>
set -euo pipefail
BIN=$1
TARGET=$2
case "$BIN" in /*) ;; *) BIN="$PWD/$BIN" ;; esac
PORT=${PORT:-18099}

case "$TARGET" in
  linux-arm64) RUN="qemu-aarch64-static" ;;
  linux-arm)   RUN="qemu-arm-static" ;;
  linux-386)   RUN="" ;;   # x86_64 内核可直接执行 i386 二进制
  linux-*)     RUN="" ;;
  *)           RUN="" ;;
esac

if [ -n "$RUN" ] && ! command -v "$RUN" >/dev/null 2>&1; then
  echo "::warning::$RUN 不可用，跳过运行验证（$TARGET）"; exit 0
fi

T=$(mktemp -d)
mkdir -p "$T/conf" "$T/html" "$T/logs"
echo "verify-$TARGET" > "$T/html/index.html"
cat > "$T/conf/nginx.conf" <<EOF
worker_processes 1;
error_log logs/error.log;
pid logs/nginx.pid;
events { worker_connections 128; }
http {
    access_log logs/access.log;
    server {
        listen $PORT;
        location / { root html; index index.html; }
    }
}
EOF

cd "$T"
$RUN "$BIN" -t -c conf/nginx.conf -p . >/dev/null
$RUN "$BIN" -c conf/nginx.conf -p .
sleep 2
R=$(curl -s --max-time 8 "http://127.0.0.1:$PORT/" || true)
$RUN "$BIN" -c conf/nginx.conf -p . -s quit >/dev/null 2>&1 || true
echo "运行验证 [$TARGET]: ${R:-<空>}"
if [ "$R" != "verify-$TARGET" ]; then
  echo "::error::$TARGET 运行验证失败"; cat logs/error.log 2>/dev/null | tail -5; exit 1
fi
echo "✓ $TARGET 可正常运行"
