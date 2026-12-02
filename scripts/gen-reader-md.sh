#!/usr/bin/env bash
# 生成 reader.md（输出到 stdout）
#   gen-reader-md.sh <version> <dist-dir>
set -euo pipefail

VERSION=$1
DIST=${2:-dist}
PROJ=nginx

size_of() { [ -f "$1" ] && du -h "$1" | awk '{print $1}' || echo "-"; }

cat <<EOF
# ${PROJ} ${VERSION} 静态编译产物说明

本仓库自动从 [nginx/nginx](https://github.com/nginx/nginx) 最新**稳定版**（release-${VERSION}）源码编译，
产物为**全静态链接**的单文件可执行程序：OpenSSL、PCRE2、zlib 全部静态编入，不依赖系统动态库，拷走即用。

## 版本信息

| 项目 | 内容 |
| --- | --- |
| 上游项目 | nginx（https://github.com/nginx/nginx） |
| 版本 | ${VERSION}（稳定分支，偶数次版本号） |
| 源码 | https://nginx.org/download/nginx-${VERSION}.tar.gz |
| 编译类型 | 静态链接（static）、符号已 strip、-O2 |
| 依赖库 | OpenSSL 3.0.x（静态）、PCRE2 10.45（静态）、zlib 1.3.1（静态） |
| 许可证 | BSD-2-Clause |

## 产物清单

| 文件 | 平台 | 架构 | 大小 |
| --- | --- | --- | --- |
EOF

add_row() {
  local f="$DIST/${PROJ}-${VERSION}-$1"
  [ -f "$f" ] || return 0
  echo "| \`$(basename "$f")\` | $2 | $3 | $(size_of "$f") |"
}
add_row "linux-amd64"  "Linux"   "x86_64 (amd64)"
add_row "linux-386"    "Linux"   "x86 (i386)"
add_row "linux-arm64"  "Linux"   "ARM64 (aarch64)"
add_row "linux-arm"    "Linux"   "ARM (armv7 hard-float)"
add_row "windows-amd64.exe" "Windows" "x86_64 (amd64)"
add_row "windows-386.exe"   "Windows" "x86 (i386)"
add_row "freebsd-amd64" "FreeBSD" "x86_64 (amd64)"

cat <<EOF

每个产物同时提供 \`.xz\` 最高压缩副本（\`xz -9e\`），体积更小，下载后可 \`xz -d\` 解压还原。

## 编译配置

- 精简模块：仅保留 HTTP 核心、rewrite、access、proxy、fastcgi、uwsgi、gzip、SSL、HTTP/2 等常用模块，去掉 mail 与大部分 stream 模块，减小体积
- 静态链接：\`-ffunction-sections -fdata-sections -Wl,--gc-sections\`，无用代码不进入二进制
- 可移植前缀：\`--prefix=/usr/local/nginx\`，运行时用 \`-p\` 指定实际目录即可

## 使用方法

### Linux / FreeBSD

\`\`\`bash
chmod +x ${PROJ}-${VERSION}-linux-amd64
mkdir -p mynginx/{conf,logs,html}
# 写入 mynginx/conf/nginx.conf 后：
./${PROJ}-${VERSION}-linux-amd64 -p mynginx -c conf/nginx.conf -t   # 检查配置
./${PROJ}-${VERSION}-linux-amd64 -p mynginx -c conf/nginx.conf       # 启动
./${PROJ}-${VERSION}-linux-amd64 -p mynginx -c conf/nginx.conf -s quit  # 退出
\`\`\`

ARM / 386 版本同理，直接在对应架构机器上运行；静态链接无需安装任何运行库（Linux 版本基于 glibc 静态链接）。

### Windows

\`\`\`powershell
.\\${PROJ}-${VERSION}-windows-amd64.exe -p mynginx -c conf\\nginx.conf -t
.\\${PROJ}-${VERSION}-windows-amd64.exe -p mynginx -c conf\\nginx.conf
.\\${PROJ}-${VERSION}-windows-amd64.exe -p mynginx -c conf\\nginx.conf -s quit
\`\`\`

Windows 版本使用 Windows 原生事件模型（IOCP），可在 CMD / PowerShell 中直接前台运行，也可用 \`nssm\` 等工具注册为服务。

## 完整性校验

同名 \`${PROJ}-${VERSION}-checksums.txt\` 内含全部产物的 SHA-256：

\`\`\`bash
sha256sum -c ${PROJ}-${VERSION}-checksums.txt
\`\`\`

## 说明与限制

- 上游 nginx 官方不支持用 mingw 以外的工具链交叉编译 Windows 版本，本仓库使用 mingw-w64 静态编译，已在 wine 下通过 \`-V\` 与 \`-t\` 验证
- FreeBSD 产物在 FreeBSD 14.3 虚拟机内原生编译并原生运行验证通过
- Windows ARM64、FreeBSD 32 位 / ARM 版本在当前 GitHub 托管运行器上缺少可用交叉工具链，暂未提供
- 产物为静态编译，无法加载动态模块（\`load_module\`），如需第三方动态模块请自行编译
- 首次运行需自备 \`conf/nginx.conf\`、\`logs/\`、\`html/\` 目录结构，或使用上游发布的配置示例
EOF
