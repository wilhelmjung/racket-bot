# Racket 聊天客户端 - Racket-ChatBot

基于 Racket 实现的 AI 聊天客户端，支持图形界面（GUI）和命令行（CLI）两种使用方式，通过 `.env` 文件配置 API。

## 快速开始

### 1. 配置 `.env`

在项目根目录创建 `.env` 文件（参考 `example.env`）：

```dotenv
BASE_URL=https://api.example.com
ENGINE_TYPE=OpenAI
API_KEY=sk-your-api-key
MODEL_NAME=gpt-4
```

| 变量 | 说明 |
|------|------|
| `BASE_URL` | API 服务地址，支持 `http://` 和 `https://` |
| `API_KEY` | API 密钥，自动添加到 `Authorization: Bearer` 头 |
| `MODEL_NAME` | 默认模型名称 |
| `ENGINE_TYPE` | 引擎类型（目前仅用于标注，不影响请求） |

### 2. 安装依赖

需要安装 [Racket](https://racket-lang.org/download/)（GUI 版本需要完整安装，而非 minimal-racket）：

```bash
# macOS
brew install --cask racket
```

---

## 使用方式

### 图形界面（GUI）

```bash
./start.sh
```

或直接：

```bash
racket chat-gui.rkt
```

功能：
- 聊天消息框支持 Markdown 渲染（粗体、斜体、代码块、标题）
- 下拉菜单切换模型，默认为 `.env` 中的 `MODEL_NAME`
- 输入历史记录（↑/↓ 键浏览），自动保存到 `chat-history.jsonl`，去重
- 流式接收 AI 回复，自动滚动到底部
- 显示响应时间和 token 统计
- 支持取消请求、重试上一条消息

### 命令行（CLI）

```bash
./cli.sh
```

或直接：

```bash
racket chat-client.rkt
```

功能：
- 交互式对话，终端直接输入消息
- 流式输出 AI 回复
- 输入 `quit` 退出

---

## 依赖

程序使用以下 Racket 标准库，无需额外安装：

- `net/http-client` — HTTP 请求
- `json` — JSON 处理
- `net/url` — URL 解析
- `racket/string`、`racket/file`、`racket/date` 等

GUI 版本额外需要 `racket/gui`（完整版 Racket 自带）。
