# Racket 聊天客户端

这个 Racket 程序实现了与 curl 脚本相同的功能，用于向聊天完成 API 发送 POST 请求。

## 功能特性

- 发送 HTTP POST 请求到指定的聊天 API
- 支持流式和非流式响应
- JSON 数据处理
- 错误处理和网络异常处理
- 交互式聊天模式

## 原始 curl 命令对比

原始 curl 命令：
```bash
curl --location --request POST 'http://36.141.20.235:9530/v1/chat/completions' \
--header 'Content-Type: application/json' \
--data-raw '{
  "model": "{{model}}",
  "messages": [
    {
      "role": "user",
      "content": "8.11 和 8.8 哪个大？"
    }
  ],
  "stream": true
}'
```

## 使用方法

### 使用启动脚本（推荐）

```bash
# 启动图形界面（默认）
./start.sh

# 启动命令行交互模式
./start.sh --mode interactive

# 指定 API 地址和模型
./start.sh --url http://localhost:8080/v1/chat/completions --model gpt-4

# 通过环境变量配置
CHAT_API_URL=http://localhost:8080/v1/chat/completions CHAT_MODEL=gpt-4 ./start.sh

# 查看帮助
./start.sh --help
```

### 直接运行

```bash
racket chat-client.rkt
```

这将发送预定义的问题 "8.11 和 8.8 哪个大？" 到 API。

### 代码中的主要函数

1. `send-chat-request` - 发送聊天请求的核心函数
2. `ask-question` - 发送流式请求的便捷函数
3. `ask-question-sync` - 发送非流式请求的便捷函数
4. `interactive-mode` - 交互式聊天模式（需要取消注释）

### 启用交互式模式

编辑 `chat-client.rkt` 文件，取消注释最后一行：

```racket
;; 取消注释下面的行来启用交互式模式
(interactive-mode)
```

然后运行：
```bash
racket chat-client.rkt
```

## 依赖

程序使用了以下 Racket 库：
- `net/http-client` - HTTP 客户端功能
- `json` - JSON 数据处理
- `net/url` - URL 解析
- `racket/string` - 字符串处理

这些都是 Racket 的标准库，无需额外安装。

## 自定义

你可以修改以下参数：

1. **API 端点**: 修改 `url` 变量
2. **模型名称**: 修改 `ask-question` 函数调用中的模型参数
3. **默认问题**: 修改 `main` 函数中的问题
4. **流式/非流式**: 使用 `ask-question` (流式) 或 `ask-question-sync` (非流式)

## 示例输出

程序运行时会显示：
- 发送的请求 URL 和数据
- 服务器响应状态
- 流式响应内容（如果启用）