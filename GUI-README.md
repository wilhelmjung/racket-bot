# Racket 聊天客户端 GUI 版本

这是基于命令行版本的图形界面聊天客户端，提供更友好的用户体验。

## 代码架构详解

### 程序概述
这是一个基于 Racket GUI 框架的全功能聊天客户端，具有完整的 Markdown 渲染、实时流式响应、时间统计等功能。程序采用模块化设计，分为六个核心部分。

### 核心模块和依赖
```racket
#lang racket/gui
(require net/http-client    ; HTTP 客户端功能
         json              ; JSON 解析和生成
         net/url           ; URL 处理
         racket/string     ; 字符串操作
         racket/async-channel ; 异步通道
         racket/match      ; 模式匹配
         racket/list       ; 列表操作
         racket/date)      ; 日期时间处理
```

### 架构组成

#### 1. Markdown 样式系统 (第12-44行)
定义了完整的文本格式化样式：
- `bold-style`: 粗体样式，使用 PingFang SC 字体
- `italic-style`: 斜体样式  
- `code-style`: 代码样式，蓝色等宽字体
- `heading-style`: 标题样式，1.5倍大小的粗体
- `timestamp-style`: 时间戳样式，灰色
- `stats-style`: 统计信息样式，深绿色斜体

#### 2. Markdown 渲染引擎 (第104-229行)
核心渲染函数采用递归解析设计：

**主要函数**：
- `render-markdown`: 主渲染函数，按行处理文本
- `render-line-simple`: 处理单行，识别标题格式 `### 标题`
- `render-with-regex`: 递归处理粗体 `**text**`
- `render-with-italic-and-code`: 处理斜体 `*text*`
- `render-with-code`: 处理行内代码 `` `code` ``

**渲染流程**：
```
文本输入 → 按行分割 → 检查标题 → 递归处理格式 → 应用样式 → 防止样式泄漏
```

**样式隔离机制**：
每个格式应用后立即重置特定样式属性，防止格式混乱：
```racket
(define reset-style (new style-delta%))
(send reset-style set-weight-off 'bold)
(send editor change-style reset-style end-pos end-pos)
```

#### 3. 网络通信系统 (第242-317行)
`send-chat-request-async` 函数实现完整的异步通信：

**功能特性**：
- 异步 HTTP POST 请求到聊天 API
- 流式响应处理 (Server-Sent Events)
- Token 统计和时间测量
- 完善的错误处理和状态管理
- 只在非200状态时显示错误信息

**流式响应解析**：
```racket
;; 解析 SSE 格式数据
(when (string-prefix? line "data: ")
  (define data-part (substring line 6))
  (when (not (string=? data-part "[DONE]"))
    ;; 提取内容和统计信息
    (define parsed (string->jsexpr data-part))))
```

#### 4. GUI 界面系统 (第319-400行)
**主窗口结构**：
```
Frame (700x600)
├── Main Panel (垂直布局)
    ├── Message Display Area (消息显示区域)
    │   └── Text Editor + Canvas (支持富文本和滚动)
    ├── Input Panel (水平布局)
    │   ├── Input Editor (多行输入框，60px高)
    │   └── Button Panel (垂直布局)
    │       ├── Send Button (发送按钮，支持Ctrl+Enter)
    │       └── Clear Button (清空按钮)
    └── Model Panel (模型选择)
        └── Choice Control (下拉菜单)
```

**关键组件设计**：
- `message-editor`: 主显示区域，支持富文本和 Markdown
- `input-editor`: 用户输入区域，支持自动换行
- 字体优化：全程使用 PingFang SC 中文字体

#### 5. 智能 Markdown 重渲染系统 (第522-535行)
**创新的两阶段渲染**：

流式响应期间显示原始文本 → 响应完成后重新渲染为Markdown

**核心函数 `rerender-ai-content-as-markdown`**：
```racket
(define (rerender-ai-content-as-markdown)
  ;; 删除原始文本
  (send message-editor delete ai-response-start-pos end-pos)
  ;; 重新渲染为Markdown
  (render-markdown current-ai-content message-editor)
  ;; 重置样式状态
  (send message-editor set-position current-pos current-pos))
```

**优势**：
- 用户立即看到响应内容（流式体验）
- 最终获得完美的格式化显示
- 避免流式期间的格式混乱

#### 6. 完整的消息处理流程 (第537-598行)
**`send-message` 函数实现完整的对话循环**：

1. **准备阶段**: 记录时间、清空输入、禁用按钮
2. **显示用户消息**: 带时间戳的格式化显示
3. **发送 API 请求**: 异步调用，选择的模型
4. **处理流式响应**: 
   - 实时显示 AI 回答（原始文本）
   - 记录首次响应时间
   - 累积完整响应内容
5. **Markdown 重渲染**: 完成后重新格式化
6. **显示统计信息**: 响应时间和 Token 使用情况
7. **恢复状态**: 重新启用发送按钮

### 核心创新特性

#### 1. 智能样式管理
- **精确的样式重置**：只重置特定属性，保持字体设置
- **样式隔离**：防止不同格式之间的样式泄漏
- **明确的文本样式**：每种文本类型都有专用的样式函数

#### 2. 高性能渲染
- **递归正则表达式解析**：支持嵌套和复杂格式
- **增量式样式应用**：只处理需要格式化的部分
- **两阶段渲染**：平衡实时性和最终效果

#### 3. 完整的时间统计系统
```racket
;; 性能监控变量
(define request-start-time 0)      ; 请求开始时间
(define first-response-time 0)     ; 首次响应时间  
(define total-tokens 0)            ; 总token数
(define prompt-tokens 0)           ; 输入token数
(define completion-tokens 0)       ; 输出token数
```

**统计显示格式**：
```
📊 响应统计: 首次响应 1.2s | 总耗时 3.4s | Tokens: 50输入+120输出=170总计
```

## 功能特性

### 图形界面
- **消息显示区域**: 显示聊天历史，支持实时流式响应和Markdown渲染
- **多行输入框**: 60像素高的用户输入区域，支持自动换行
- **发送按钮**: 点击发送消息，支持Ctrl+Enter快捷键
- **清空按钮**: 清空聊天历史
- **模型选择**: 下拉菜单选择不同的AI模型

### Markdown 支持 ✅
- **粗体文本**: `**粗体**` → **粗体**
- **斜体文本**: `*斜体*` → *斜体*
- **行内代码**: `` `代码` `` → `代码`
- **代码块**: ```` ```代码块``` ````
- **标题**: `# 标题` → 大号粗体标题
- **用户标签**: "**你**:" 和 "**AI**:" 自动加粗显示

### 时间统计功能 🆕
- **消息时间戳**: 每条消息显示发送/接收时间 `[HH:MM:SS]`
- **首次响应时间**: 从发送到收到第一个回答内容的延迟
- **总响应时间**: 从发送到完成回答的总耗时
- **Token 统计**: 显示 API 使用的 token 数量（如果可用）
- **统计显示**: 绿色斜体格式，包含 📊 图标

### 交互功能
- **实时流式响应**: AI回答会逐字显示，模拟打字效果
- **异步处理**: 在等待AI响应时界面保持响应
- **自动滚动**: 新消息自动滚动到视图底部
- **回车发送**: 在输入框中按回车键即可发送消息

## 使用方法

### 启动程序（推荐使用启动脚本）

```bash
# 启动图形界面（默认）
./start.sh

# 指定 API 地址或模型
./start.sh --url http://localhost:8080/v1/chat/completions --model gpt-4

# 通过环境变量
CHAT_API_URL=http://host:port/v1/chat/completions ./start.sh
```

### 直接运行

```bash
racket chat-gui.rkt
```

### 界面操作
1. **发送消息**: 在"消息"输入框中输入问题，点击"发送"按钮或按回车键
2. **选择模型**: 使用"模型"下拉菜单选择不同的AI模型
3. **清空聊天**: 点击"清空"按钮清除所有聊天记录
4. **关闭程序**: 点击窗口关闭按钮

### 界面布局
```
┌─ Racket 聊天客户端 GUI ──────────────────────┐
│                                              │
│  ┌─ 消息显示区域 ─────────────────────────┐  │
│  │ # 欢迎使用 Racket 聊天客户端 GUI       │  │
│  │ - Markdown渲染 AI回答支持格式化        │  │
│  │ - 时间统计 自动显示时间戳和响应统计 📊 │  │
│  │                                        │  │
│  │ [14:32:15] **你**: 8.11 和 8.8 哪个大？│ │
│  │ [14:32:16] **AI**: **8.11** 比 8.8 大 │  │
│  │ 📊 响应统计: 首次响应 1.2s | 总耗时 3.4s│  │
│  └────────────────────────────────────────┘  │
│                                              │
│  ┌─多行输入框─────────┐ ┌─发送 (Ctrl+Enter)─┐│
│  │                    │ │                   ││
│  │                    │ └─清空─────────────┘│
│  └────────────────────┘                     │
│                                              │
│  模型: [{{model}}        ▼]                │
│                                              │
└──────────────────────────────────────────────┘
```

## 技术特性

### 异步网络请求
- 使用 Racket 的 `thread` 进行异步HTTP请求
- 通过 `queue-callback` 更新GUI界面
- 避免界面冻结，提升用户体验

### 流式响应处理
- 实时解析服务器端事件 (Server-Sent Events)
- 逐字显示AI回答内容
- 支持完整的流式聊天体验

### GUI 组件
- 使用 `racket/gui` 框架
- `text%` 和 `editor-canvas%` 实现富文本显示
- `text-field%` 实现用户输入
- `button%` 和 `choice%` 提供交互控件

## 与命令行版本的区别

| 特性 | 命令行版本 | GUI版本 |
|------|-----------|---------|
| 界面 | 终端文本 | 图形窗口 |
| 交互方式 | 运行后自动发送预设问题 | 用户手动输入和发送 |
| 消息显示 | 控制台输出 | 富文本编辑器 |
| 多轮对话 | 需要修改代码 | 直接支持 |
| 模型选择 | 硬编码 | 下拉菜单选择 |
| 历史记录 | 无 | 支持查看和清空 |

## 自定义和扩展

### 修改API端点
修改 `send-chat-request-async` 函数中的URL:
```racket
(define url "http://your-api-endpoint:port/v1/chat/completions")
```

### 添加新模型
修改 `model-choice` 的选项列表:
```racket
(define model-choice (new choice%
                          [choices '("model1" "model2" "model3")]
                          ...))
```

### 自定义界面样式
- 调整窗口大小: 修改 `frame` 的 `width` 和 `height`
- 调整组件大小: 修改各组件的 `min-width` 和 `min-height`
- 修改颜色: 可以使用 `style` 参数自定义外观

## 依赖要求

- Racket 8.0+ 
- `racket/gui` (Racket标准库)
- `net/http-client` (网络请求)
- `json` (JSON处理)

所有依赖都是Racket标准库，无需额外安装。

## 程序设计亮点

### 1. 模块化架构
程序采用清晰的六层架构设计：样式系统 → 渲染引擎 → 网络通信 → GUI界面 → 重渲染系统 → 消息处理，每层职责明确，易于维护和扩展。

### 2. 创新的两阶段Markdown渲染
- **第一阶段**：流式响应期间显示原始文本，保证实时体验
- **第二阶段**：响应完成后重新渲染为格式化Markdown，确保最终效果
- 这种设计完美平衡了用户体验和显示效果

### 3. 精密的样式隔离机制
通过精确的样式重置避免格式混乱，每个Markdown元素应用后立即重置特定样式属性，确保不影响后续文本。

### 4. 全面的性能监控
集成完整的时间和资源统计系统，实时显示首次响应时间、总耗时和Token使用情况，便于性能分析。

### 5. 优雅的中文字体支持
全程使用 PingFang SC 字体，针对中文显示进行优化，提供更佳的阅读体验。

这个聊天客户端展现了 Racket 在 GUI 开发、网络编程、文本处理等方面的强大能力，是一个完整的现代聊天应用参考实现。