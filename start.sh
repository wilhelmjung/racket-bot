#!/usr/bin/env bash
# ============================================================
# Racket 聊天客户端 启动脚本
# 用法：./start.sh [选项]
# ============================================================

set -euo pipefail

# ---- 默认配置（可由环境变量覆盖） ----
API_URL="${CHAT_API_URL:-http://36.141.20.235:9520/v1/chat/completions}"
MODEL="${CHAT_MODEL:-}"
MODE="${CHAT_MODE:-gui}"       # gui | cli | interactive

# ---- 颜色输出 ----
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'   # No Color

info()    { echo -e "${CYAN}[INFO]${NC}  $*"; }
success() { echo -e "${GREEN}[OK]${NC}    $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error()   { echo -e "${RED}[ERROR]${NC} $*" >&2; }

# ---- 帮助信息 ----
usage() {
  cat <<EOF

$(echo -e "${CYAN}Racket 聊天客户端 启动脚本${NC}")

用法:
  ./start.sh [选项]

模式 (--mode):
  gui          启动图形界面版本（默认）
  cli          启动命令行版本（运行预设问题）
  interactive  启动命令行交互式模式

选项:
  -m, --mode <模式>    运行模式: gui | cli | interactive
  -u, --url  <URL>     API 端点 URL
  -M, --model <模型>   使用的模型名称
  -h, --help           显示此帮助信息

环境变量（优先级低于命令行参数）:
  CHAT_API_URL   API 端点，例如: http://host:port/v1/chat/completions
  CHAT_MODEL     模型名称，例如: gpt-4
  CHAT_MODE      默认模式: gui | cli | interactive

示例:
  # 启动 GUI（使用默认配置）
  ./start.sh

  # 启动 GUI，指定 API 地址
  ./start.sh --url http://localhost:8080/v1/chat/completions

  # 启动命令行交互式模式
  ./start.sh --mode interactive

  # 使用环境变量
  CHAT_API_URL=http://localhost:8080/v1/chat/completions CHAT_MODEL=gpt-4 ./start.sh

EOF
}

# ---- 解析命令行参数 ----
while [[ $# -gt 0 ]]; do
  case "$1" in
    -m|--mode)
      MODE="$2"; shift 2 ;;
    -u|--url)
      API_URL="$2"; shift 2 ;;
    -M|--model)
      MODEL="$2"; shift 2 ;;
    -h|--help)
      usage; exit 0 ;;
    *)
      error "未知参数: $1"
      usage; exit 1 ;;
  esac
done

# ---- 检查 Racket 是否安装 ----
check_racket() {
  if ! command -v racket &>/dev/null; then
    error "未找到 racket 命令。请先安装 Racket:"
    echo "  macOS:  brew install --cask racket"
    echo "  Linux:  sudo apt install racket  (Debian/Ubuntu)"
    echo "  或访问: https://racket-lang.org/download/"
    exit 1
  fi
  local version
  version=$(racket --version 2>&1 | head -1)
  success "Racket 已安装: $version"
}

# ---- 切换到脚本所在目录 ----
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# ---- 检查源文件是否存在 ----
check_files() {
  local missing=0
  for f in chat-gui.rkt chat-client.rkt; do
    if [[ ! -f "$f" ]]; then
      error "缺少文件: $f"
      missing=1
    fi
  done
  [[ $missing -eq 0 ]] || exit 1
}

# ---- 构建传递给 Racket 的环境变量 ----
export CHAT_API_URL="$API_URL"
[[ -n "$MODEL" ]] && export CHAT_MODEL="$MODEL"

# ---- 检查 GUI 依赖 ----
check_gui() {
  if ! racket -e '(require racket/gui/base)' &>/dev/null; then
    error "缺少 racket/gui 包（当前安装的是 minimal-racket）"
    echo ""
    echo "  请运行以下命令安装 GUI 支持:"
    echo "    raco pkg install --auto gui-lib"
    echo ""
    echo "  或者安装完整版 Racket:"
    echo "    brew install --cask racket"
    exit 1
  fi
}

# ---- 主逻辑 ----
main() {
  info "工作目录: $SCRIPT_DIR"
  info "API 端点:  $API_URL"
  [[ -n "$MODEL" ]] && info "模型:      $MODEL" || warn "未指定模型，将使用服务端默认模型（或代码中的占位符）"

  check_racket
  check_files

  case "$MODE" in
    gui)
      check_gui
      info "启动 GUI 聊天界面..."
      exec racket chat-gui.rkt
      ;;
    cli)
      info "启动命令行版本（预设问题模式）..."
      exec racket chat-client.rkt
      ;;
    interactive)
      info "启动命令行交互式模式..."
      # 通过临时文件注入 interactive-mode 调用，避免修改源文件
      TMPFILE=$(mktemp /tmp/racket-chat-XXXXXX.rkt)
      trap 'rm -f "$TMPFILE"' EXIT
      cat chat-client.rkt > "$TMPFILE"
      # 在文件末尾替换 (main) 为 (interactive-mode)
      sed -i.bak 's/^(main)$/;; (main) -- replaced by start.sh/' "$TMPFILE"
      echo "(interactive-mode)" >> "$TMPFILE"
      exec racket "$TMPFILE"
      ;;
    *)
      error "未知模式: $MODE（支持: gui | cli | interactive）"
      usage; exit 1 ;;
  esac
}

main
