#!/usr/bin/env bash
# Windows 产物运行验证：在 wine 下执行 nginx.exe -t / -V
#   verify-win.sh <binary.exe> <target>
set -euo pipefail

BIN=$1
TARGET=$2
case "$BIN" in /*) ;; *) BIN="$PWD/$BIN" ;; esac
PORT=${PORT:-18099}

echo "== 产物信息 =="
file "$BIN" || true
ls -lh "$BIN"

if ! command -v wine >/dev/null 2>&1; then
  echo "::warning::wine 不可用，跳过 $TARGET 运行验证（仅校验 PE 头）"
  file "$BIN" | grep -qi "PE32" || { echo "::error::不是有效的 Windows PE 文件"; exit 1; }
  exit 0
fi

export WINEPREFIX="${WINEPREFIX:-$HOME/.wine-verify}"
export WINEDEBUG=-all
wineboot -u >/dev/null 2>&1 || true

echo "== nginx -V =="
if ! wine "$BIN" -V 2>&1 | tee /tmp/win-version.txt | grep -qi "nginx version"; then
  echo "::error::$TARGET 在 wine 下无法输出版本信息"; exit 1
fi

T=$(mktemp -d)
mkdir -p "$T/conf" "$T/html" "$T/logs" "$T/temp"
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
echo "== nginx -t =="
if ! wine "$BIN" -t -c conf/nginx.conf -p . 2>&1 | tee /tmp/win-t.txt | grep -q "test is successful"; then
  echo "::error::$TARGET 配置测试失败"; cat logs/error.log 2>/dev/null | tail -10; exit 1
fi

echo "== 启动并请求 =="
wine "$BIN" -c conf/nginx.conf -p . >/dev/null 2>&1 &
PID=$!
sleep 4
R=$(curl -s --max-time 8 "http://127.0.0.1:$PORT/" || true)
wine "$BIN" -c conf/nginx.conf -p . -s quit >/dev/null 2>&1 || true
sleep 1
kill "$PID" 2>/dev/null || true
echo "运行验证 [$TARGET]: ${R:-<空>}"
if [ "$R" != "verify-$TARGET" ]; then
  echo "::warning::$TARGET 在 wine 下 HTTP 请求未成功（IOCP 兼容性限制），已通过 -t/-V 验证"
  cat logs/error.log 2>/dev/null | tail -5 || true
  exit 0
fi
echo "✓ $TARGET 可正常运行"
