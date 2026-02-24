# 重构计划

> 版本: 2026-02-23（已更新）
> 当前状态: 功能可用，部分重构已完成，以下记录剩余工作

---

## 一、已完成的改动

| # | 改动 | 说明 |
|---|------|------|
| ✅ B1 | **`{{model}}` 占位符已替换** | 通过 `.env` 读取 `MODEL_NAME`，作为模型选择下拉框默认项 |
| ✅ Q1 | **API URL 从 `.env` 读取** | `BASE_URL` 变量，不再硬编码 IP |
| ✅ Q3 | **集中配置机制** | `.env` 文件统一管理 `BASE_URL`、`API_KEY`、`MODEL_NAME` |
| ✅ — | **HTTPS 支持** | 自动检测 `https://` 前缀，设置 `#:ssl? #t` 和正确端口 |
| ✅ — | **Authorization 头** | HTTP 请求自动携带 `Bearer <API_KEY>` |
| ✅ — | **滚动条自动到底部** | 所有 `append-*` 函数及 `rerender-ai-content-as-markdown` 结束后统一调用 `scroll-to-bottom` |
| ✅ — | **输入历史去重** | `add-to-history` 采用 move-to-front 策略，`load-history-from-file` 加载时去重，重复条目触发文件重写 |

---

## 二、待处理问题

### 1. 缺陷（影响功能）

| # | 问题 | 位置 | 影响 |
|---|------|------|------|
| B2 | **超时未生效**：`response-timeout 30000` 定义了但从未传入请求逻辑 | `chat-gui.rkt:127` | 欢迎消息中声称有超时保护，实际无效 |
| B3 | **无多轮对话**：`messages` 数组每次只发送当前消息，不含历史 | `chat-gui.rkt` 请求部分 | AI 无法记住上下文 |

### 2. 代码质量问题

| # | 问题 | 位置 |---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------
|---|------|------|
| Q4 | **冗余的 `string-contains` / `string-index` 自定义实现**：仍保留在文件中，但实际使用的是内置 `string-contains?` | `chat-gui.rkt:386-400` |
| Q5 | **未使用的 `require`**：`racket/async-channel`、`racket/match`、`racket/path` 不再使用 | `chat-gui.rkt:7-12` |
| Q6 | **全局可变状态过多**：10+ 个顶层 `define` + `set!` 变量散落全文 | `chat-gui.rkt:120-145` |
| Q7 | **无模块分层**：所有逻辑（配置、HTTP、Markdown、UI）都在单一 800+ 行文件中 | `chat-gui.rkt` |

---

## 三、下一步实施计划

### 优先级 高（无风险，可立即做）

**3.1 删除冗余代码**

- 删除 `chat-gui.rkt:386-400` 的 `string-contains` 和 `string-index` 自定义函数
- 删除未使用的 `require`：`racket/async-channel`、`racket/match`、`racket/path`

**3.2 实现真实超时（修复 B2）**

使用 `sync/timeout` 在请求线程中启用已定义的 `response-timeout`：

```racket
(sync/timeout (/ response-timeout 1000.0) (thread-dead-evt request-thread))
(when (thread-running? request-thread)
  (kill-thread request-thread)
  (callback "请求超时" #f))
```

### 优先级 中（低风险，建议做）

**3.3 多轮对话（修复 B3）**

在内存中维护对话历史，每次请求发送完整 `messages` 列表：

```racket
(define conversation-history '())

(define (add-user-turn text)
  (set! conversation-history
        (append conversation-history (list (hash 'role "user" 'content text)))))

(define (add-assistant-turn text)
  (set! conversation-history
        (append conversation-history (list (hash 'role "assistant" 'content text)))))
```

同时添加"新对话"按钮清空历史，并设置历史条数上限防止 token 超限。

### 优先级 低（中风险，视情况）

**3.4 提取模块（修复 Q7）**

```
racket-demo2/
├── lib/
│   ├── config.rkt        # .env 加载 + 配置变量
│   ├── api-client.rkt    # HTTP 请求逻辑（流式）
│   └── markdown.rkt      # Markdown 渲染引擎
├── chat-gui.rkt          # GUI 入口（依赖 lib/）
├── chat-client.rkt       # 命令行入口
└── ...
```

**3.5 全局状态封装（修复 Q6）**

```racket
(struct chat-state
  (start-time first-response-time
   total-tokens prompt-tokens completion-tokens
   request-thread request-cancelled?
   last-user-message last-model
   ai-response-start-pos current-ai-content)
  #:mutable)
```

---

## 四、不建议重构的部分

- **Markdown 渲染的递归正则设计**：对当前简单 Markdown 子集已足够，改为 parser-combinator 收益不大
- **`racket/gui` 组件布局代码**：布局逻辑本质上是命令式的
- **聊天历史 JSONL 格式**：简单、可读、易于外部工具处理
