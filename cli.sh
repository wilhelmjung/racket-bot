#!/usr/bin/env bash
# 启动命令行聊天客户端
# 用法：./cli.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# 检查 Racket
if ! command -v racket &>/dev/null; then
  echo "错误：未找到 racket 命令。请先安装 Racket: https://racket-lang.org/download/" >&2
  exit 1
fi

# 检查源文件
if [[ ! -f "chat-client.rkt" ]]; then
  echo "错误：找不到 chat-client.rkt" >&2
  exit 1
fi

# 检查 .env
if [[ ! -f ".env" ]]; then
  echo "警告：未找到 .env 文件，将使用代码默认值" >&2
fi

exec racket chat-client.rkt
