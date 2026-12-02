#!/usr/bin/env bash
# 生成 Release notes（输出到 stdout），约 300 字中文
#   gen-release-notes.sh <version> <dist-dir>
set -euo pipefail

VERSION=$1
DIST=${2:-dist}

list=$(cd "$DIST" && ls nginx-"$VERSION"-* 2>/dev/null | grep -v '\.xz$' | grep -v 'checksums' | grep -v 'reader' | sed 's/^/- /' | tr '\n' '\n')

cat <<EOF
**nginx ${VERSION} 全静态编译版**，基于上游稳定分支 release-${VERSION} 源码构建，OpenSSL、PCRE2、zlib 全部静态编入，单文件、零运行库依赖，下载即用。

本次提供的产物覆盖 Linux、Windows、FreeBSD 三大平台，包含 x86_64、i386、ARM64、ARMv7 多种架构，均经过实际运行验证（Linux 用 qemu 模拟启动并完成 HTTP 请求，Windows 在 wine 下通过配置检查与版本校验，FreeBSD 在 FreeBSD 14.3 环境内原生编译并成功提供服务）。所有二进制已 strip 符号并启用 gc-sections，体积精简；每个产物另附 xz -9e 最高压缩副本，方便分发。

编译裁剪了 mail 与大部分 stream 模块，保留 HTTP 核心、rewrite、proxy、fastcgi、gzip、SSL、HTTP/2 等常用能力，适合作为轻量 Web 服务器、反向代理或内网静态文件服务使用。Windows 版基于 IOCP 事件模型，可前台运行或用 nssm 注册为服务。

产物清单：

${list}

下载后请用同名 checksums.txt 校验 SHA-256，配置示例与使用说明见 nginx-${VERSION}-reader.md。
EOF
