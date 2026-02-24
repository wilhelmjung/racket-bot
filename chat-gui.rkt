#lang racket/gui

(require net/http-client
         json
         net/url
         racket/string
         racket/async-channel
         racket/match
         racket/list
         racket/date
         racket/file
         racket/path)

;; 加载 .env 文件
(define (load-dotenv [path ".env"])
  "Parse a .env file and return a hash table of key-value pairs"
  (define result (make-hash))
  (when (file-exists? path)
    (for ([line (file->lines path)])
      (define trimmed (string-trim line))
      (unless (or (string=? trimmed "")
                  (string-prefix? trimmed "#"))
        (define m (regexp-match #rx"^([^=]+)=(.*)$" trimmed))
        (when m
          (define key (string-trim (cadr m)))
          (define val (string-trim (caddr m)))
          (hash-set! result key val)))))
  result)

(define env (load-dotenv))

(define (env-get key [default ""])
  (hash-ref env key default))

;; 从 .env 读取配置
(define config-base-url (env-get "BASE_URL" "http://localhost"))
(define config-api-key  (env-get "API_KEY" ""))
(define config-model    (env-get "MODEL_NAME" "gpt-3.5-turbo"))

;; Markdown 样式定义
(define bold-style
  (let ([s (new style-delta%)])
    (send s set-weight-on 'bold)
    (send s set-face "PingFang SC")   ; 使用PingFang SC字体
    s))

(define italic-style
  (let ([s (new style-delta%)])
    (send s set-style-on 'italic)
    (send s set-face "PingFang SC")   ; 使用PingFang SC字体
    s))

(define code-style
  (let ([s (new style-delta%)])
    (send s set-family 'modern)
    (send s set-delta-foreground "blue")
    s))

(define code-block-style
  (let ([s (new style-delta%)])
    (send s set-family 'modern)
    (send s set-delta-foreground "navy")
    (send s set-delta-background "lightgray")
    s))

(define heading-style
  (let ([s (new style-delta%)])
    (send s set-weight-on 'bold)
    (send s set-face "PingFang SC")   ; 使用PingFang SC字体
    (send s set-size-mult 1.5)        ; 增大字体到1.5倍
    s))

(define timestamp-style
  (let ([s (new style-delta%)])
    (send s set-delta-foreground (make-object color% "gray"))
    (send s set-style-off 'italic)    ; 确保时间戳不是斜体
    (send s set-weight-off 'bold)     ; 确保时间戳不是粗体
    (send s set-face "PingFang SC")   ; 使用PingFang SC字体
    s))

(define stats-style
  (let ([s (new style-delta%)])
    (send s set-delta-foreground (make-object color% "darkgreen"))
    (send s set-style-on 'italic)
    (send s set-face "PingFang SC")   ; 使用PingFang SC字体
    s))

;; 时间工具函数
(define (current-timestamp)
  "Get current timestamp as string"
  (define now (seconds->date (current-seconds)))
  (format "~a-~a-~a ~a:~a:~a"
          (date-year now)
          (~a (date-month now) #:min-width 2 #:pad-string "0")
          (~a (date-day now) #:min-width 2 #:pad-string "0")
          (~a (date-hour now) #:min-width 2 #:pad-string "0")
          (~a (date-minute now) #:min-width 2 #:pad-string "0")
          (~a (date-second now) #:min-width 2 #:pad-string "0")))

(define (short-timestamp)
  "Get short timestamp (HH:MM:SS)"
  (define now (seconds->date (current-seconds)))
  (format "~a:~a:~a"
          (~a (date-hour now) #:min-width 2 #:pad-string "0")
          (~a (date-minute now) #:min-width 2 #:pad-string "0")
          (~a (date-second now) #:min-width 2 #:pad-string "0")))

(define (format-duration milliseconds)
  "Format duration in milliseconds to readable format"
  (define seconds (/ milliseconds 1000.0))
  (cond
    [(< seconds 1) (format "~ams" (inexact->exact (round milliseconds)))]
    [(< seconds 60) (format "~as" (real->decimal-string seconds 2))]
    [else (format "~am~as" (quotient (inexact->exact (round seconds)) 60)
                          (remainder (inexact->exact (round seconds)) 60))]))

;; 统计变量
(define request-start-time 0)
(define first-response-time 0)
(define total-tokens 0)
(define prompt-tokens 0)
(define completion-tokens 0)

;; 请求状态管理
(define current-request-thread #f)
(define request-cancelled #f)
(define response-timeout 30000)  ; 30秒超时

;; 重试功能变量
(define last-user-message "")
(define last-selected-model "")

;; 输入历史记录变量
(define input-history '())
(define history-index -1)
(define current-input "")

;; 历史记录文件路径
(define history-file-path "chat-history.jsonl")

;; 历史记录文件操作函数
(define (save-history-entry text)
  "Save a single history entry to JSONL file"
  (define entry (hash 'timestamp (current-timestamp)
                      'text text))
  (define json-line (string-append (jsexpr->string entry) "\n"))
  (with-handlers ([exn:fail? (lambda (e) (void))])  ; 忽略文件写入错误
    (call-with-output-file history-file-path
      #:mode 'text
      #:exists 'append
      (lambda (out) (write-string json-line out)))))

(define (load-history-from-file)
  "Load chat history from JSONL file"
  (when (file-exists? history-file-path)
    (with-handlers ([exn:fail? (lambda (e) (void))])  ; 忽略文件读取错误
      (call-with-input-file history-file-path
        #:mode 'text
        (lambda (in)
          (let loop ([entries '()])
            (define line (read-line in 'any))
            (if (eof-object? line)
                ;; 文件读取完毕，去重后设置历史记录（按时间倒序，保留最新一条）
                (let* ([all-texts (map (lambda (entry) (hash-ref entry 'text))
                                      (reverse entries))]
                       [seen (make-hash)]
                       [deduped (filter (lambda (t)
                                          (if (hash-ref seen t #f)
                                              #f
                                              (begin (hash-set! seen t #t) #t)))
                                        (reverse all-texts))])
                  (set! input-history deduped))
                ;; 解析JSON行并继续
                (let ([entry (with-handlers ([exn:fail? (lambda (e) #f)])
                              (string->jsexpr (string-trim line)))])
                  (if entry
                      (loop (cons entry entries))
                      (loop entries))))))))))

;; 将内存中的历史记录重写到文件（用于去重后同步）
(define (rewrite-history-file)
  (with-handlers ([exn:fail? (lambda (e) (void))])
    (call-with-output-file history-file-path
      #:mode 'text
      #:exists 'truncate
      (lambda (out)
        (for ([text (reverse input-history)])  ; 按时间正序写入
          (define entry (hash 'timestamp (current-timestamp) 'text text))
          (write-string (string-append (jsexpr->string entry) "\n") out))))))

;; 输入历史记录管理函数
(define (add-to-history text)
  "Add text to input history with move-to-front deduplication"
  (define trimmed-text (string-trim text))
  (when (not (string=? trimmed-text ""))
    (define already-exists? (member trimmed-text input-history))
    ;; 移除旧条目（如有），再插入到最前
    (set! input-history (cons trimmed-text
                              (filter (lambda (t) (not (string=? t trimmed-text)))
                                      input-history)))
    ;; 限制历史记录数量到100条
    (when (> (length input-history) 100)
      (set! input-history (take input-history 100)))
    (if already-exists?
        ;; 已存在：重写文件以消除重复
        (rewrite-history-file)
        ;; 新条目：追加到文件
        (save-history-entry trimmed-text)))
  (reset-history-navigation))

(define (reset-history-navigation)
  "Reset history navigation to initial state"
  (set! history-index -1)
  (set! current-input ""))

(define (navigate-history direction)
  "Navigate through input history. Direction: 'up or 'down"
  (when (not (empty? input-history))
    (define history-length (length input-history))
    (cond
      [(eq? direction 'up)
       ;; 如果是第一次按上键，保存当前输入
       (when (= history-index -1)
         (set! current-input (send input-editor get-text)))
       ;; 向上导航（到更早的历史）
       (when (< history-index (- history-length 1))
         (set! history-index (+ history-index 1))
         (send input-editor erase)
         (send input-editor insert (list-ref input-history history-index)))]
      [(eq? direction 'down)
       ;; 向下导航（到更新的历史或当前输入）
       (when (>= history-index 0)
         (set! history-index (- history-index 1))
         (send input-editor erase)
         (if (= history-index -1)
             ;; 回到当前输入
             (send input-editor insert current-input)
             ;; 显示历史记录
             (send input-editor insert (list-ref input-history history-index))))])))

;; 显示响应统计信息
(define (display-response-stats)
  (define current-time (current-inexact-milliseconds))
  (define total-time (- current-time request-start-time))
  (define first-response-delay (if (> first-response-time 0)
                                  (- first-response-time request-start-time)
                                  0))
  
  (define stats-text
    (format "\n📊 响应统计: 首次响应 ~a | 总耗时 ~a~a\n\n"
            (if (> first-response-delay 0)
                (format-duration first-response-delay)
                "N/A")
            (format-duration total-time)
            (cond
              [(> total-tokens 0)
               (format " | Tokens: ~a输入+~a输出=~a总计"
                       prompt-tokens completion-tokens total-tokens)]
              [else ""])))
  
  (append-stats-message stats-text))

;; 简化的 Markdown 渲染函数
(define (render-markdown text editor)
  "Render markdown text with basic formatting using regex"
  (send editor lock #f)
  
  ;; 按行处理
  (define lines (string-split text "\n"))
  (for ([line lines]
        [i (in-naturals)])
    (when (> i 0) 
      (send editor insert "\n" (send editor last-position)))
    (render-line-simple line editor))
  
  (send editor lock #t))

(define (render-line-simple line editor)
  "Render a single line with simplified markdown formatting"
  (cond
    ;; 标题 (# 开头)
    [(regexp-match #rx"^#+\\s+(.*)" line)
     => (lambda (matches)
          (define heading-text (second matches))
          (define start-pos (send editor last-position))
          (send editor insert heading-text (send editor last-position))
          (define end-pos (send editor last-position))
          (send editor change-style heading-style start-pos end-pos))]
    
    ;; 普通行，使用正则表达式处理格式
    [else (render-with-regex line editor)]))

(define (render-with-regex text editor)
  "Use regex to render markdown formatting"
  (define current-pos 0)
  (define text-len (string-length text))
  
  ;; 处理粗体 **text**
  (let loop ([remaining-text text]
             [pos 0])
    (define bold-match (regexp-match-positions #rx"\\*\\*([^*]+?)\\*\\*" remaining-text))
    (if bold-match
        (let* ([match-start (caar bold-match)]
               [match-end (cdar bold-match)]
               [content-start (cadr bold-match)]
               [content-end (cddr bold-match)]
               [before-text (substring remaining-text 0 match-start)]
               [bold-text (substring remaining-text (car content-start) (cdr content-start))]
               [after-text (substring remaining-text match-end)])
          ;; 插入之前的文本（使用默认样式）
          (when (not (string=? before-text ""))
            (render-with-italic-and-code before-text editor))
          ;; 插入粗体文本
          (define bold-start (send editor last-position))
          (send editor insert bold-text (send editor last-position))
          (define bold-end (send editor last-position))
          (send editor change-style bold-style bold-start bold-end)
          ;; 重置粗体样式，但保持字体
          (define reset-style (new style-delta%))
          (send reset-style set-weight-off 'bold)
          (send editor change-style reset-style bold-end bold-end)
          ;; 递归处理剩余文本
          (loop after-text (+ pos match-end)))
        ;; 没有更多粗体，处理斜体和代码
        (render-with-italic-and-code remaining-text editor))))

(define (render-with-italic-and-code text editor)
  "Process italic and code formatting"
  ;; 处理斜体 *text* (但不是 **text**)
  (let loop ([remaining-text text])
    (define italic-match (regexp-match-positions #rx"\\*([^*]+?)\\*" remaining-text))
    (if italic-match
        (let* ([match-start (caar italic-match)]
               [match-end (cdar italic-match)]
               [content-start (cadr italic-match)]
               [content-end (cddr italic-match)]
               [before-text (substring remaining-text 0 match-start)]
               [italic-text (substring remaining-text (car content-start) (cdr content-start))]
               [after-text (substring remaining-text match-end)])
          ;; 插入之前的文本
          (when (not (string=? before-text ""))
            (render-with-code before-text editor))
          ;; 插入斜体文本
          (define italic-start (send editor last-position))
          (send editor insert italic-text (send editor last-position))
          (define italic-end (send editor last-position))
          (send editor change-style italic-style italic-start italic-end)
          ;; 重置斜体样式，但保持字体
          (define reset-italic-style (new style-delta%))
          (send reset-italic-style set-style-off 'italic)
          (send editor change-style reset-italic-style italic-end italic-end)
          ;; 递归处理剩余文本
          (loop after-text))
        ;; 没有更多斜体，处理代码
        (render-with-code remaining-text editor))))

(define (render-with-code text editor)
  "Process code formatting"
  ;; 处理行内代码 `code`
  (let loop ([remaining-text text])
    (define code-match (regexp-match-positions #rx"`([^`]+?)`" remaining-text))
    (if code-match
        (let* ([match-start (caar code-match)]
               [match-end (cdar code-match)]
               [content-start (cadr code-match)]
               [content-end (cddr code-match)]
               [before-text (substring remaining-text 0 match-start)]
               [code-text (substring remaining-text (car content-start) (cdr content-start))]
               [after-text (substring remaining-text match-end)])
          ;; 插入之前的文本
          (when (not (string=? before-text ""))
            (send editor insert before-text (send editor last-position)))
          ;; 插入代码文本
          (define code-start (send editor last-position))
          (send editor insert code-text (send editor last-position))
          (define code-end (send editor last-position))
          (send editor change-style code-style code-start code-end)
          ;; 代码样式不需要重置，因为它不会泄漏到下一个字符
          ;; 递归处理剩余文本
          (loop after-text))
        ;; 没有更多代码，插入普通文本
        (when (not (string=? remaining-text ""))
          (send editor insert remaining-text (send editor last-position))))))

;; 辅助函数：查找字符串中的子串位置
(define (string-contains haystack needle start)
  "Find the position of needle in haystack starting from start position"
  (define pos (string-index haystack needle start))
  pos)

;; 修正：简单的字符串查找函数
(define (string-index haystack needle start)
  "Find the position of needle string in haystack starting from start position"
  (define haystack-len (string-length haystack))
  (define needle-len (string-length needle))
  (let loop ([i start])
    (cond
      [(> (+ i needle-len) haystack-len) #f]
      [(string=? (substring haystack i (+ i needle-len)) needle) i]
      [else (loop (+ i 1))])))

;; HTTP 请求功能（简化版本）
(define (send-chat-request-async model-name message callback)
  "Send a POST request to the chat completion API with async callback"
  (define url (string-append config-base-url "/v1/chat/completions"))
  (define parsed-url (string->url url))
  
  (define request-data
    (hash 'model model-name
          'messages (list (hash 'role "user"
                               'content message))
          'stream #t))
  
  (define json-data (jsexpr->string request-data))
  (define json-bytes (string->bytes/utf-8 json-data))
  
  ;; 重置取消标志
  (set! request-cancelled #f)
  
  (define request-thread
    (thread
      (lambda ()
        (with-handlers ([exn:fail:network? 
                         (lambda (e) 
                           (unless request-cancelled
                             (callback (format "网络错误: ~a" (exn-message e)) #f)))]
                        [exn:fail? 
                         (lambda (e) 
                           (unless request-cancelled
                             (callback (format "错误: ~a" (exn-message e)) #f)))])
          
          (define path-string 
            (string-join (map path/param-path (url-path parsed-url)) "/"))
          (define full-path 
            (if (string-prefix? path-string "/") 
                path-string 
                (string-append "/" path-string)))
          
          (define use-ssl? (string-prefix? config-base-url "https"))
          (define default-port (if use-ssl? 443 80))
          
          (define-values (status-line response-headers response-port)
            (http-sendrecv (url-host parsed-url)
                           full-path
                           #:port (or (url-port parsed-url) default-port)
                           #:ssl? use-ssl?
                           #:method "POST"
                           #:headers (list "Content-Type: application/json"
                                         (format "Content-Length: ~a" (bytes-length json-bytes))
                                         (format "Authorization: Bearer ~a" config-api-key))
                           #:data json-bytes))
          
          ;; 只在非200状态时显示状态信息
          (define status-str (if (bytes? status-line) 
                                (bytes->string/utf-8 status-line)
                                status-line))
          (when (not (string-contains? status-str "200 OK"))
            (unless request-cancelled
              (callback (format "状态: ~a" status-str) #f)))
          
          ;; 处理流式响应
          (let loop ()
            (unless request-cancelled
              (define line 
                (with-handlers ([exn:fail? (lambda (e) eof)])
                  (read-line response-port 'any)))
              (unless (eof-object? line)
                (when (not (string=? (string-trim line) ""))
                  ;; 解析 SSE 格式的数据
                  (when (string-prefix? line "data: ")
                    (define data-part (substring line 6))
                    (when (not (string=? data-part "[DONE]"))
                      (with-handlers ([exn:fail? (lambda (e) (void))])
                        (define parsed (string->jsexpr data-part))
                        (define choices (hash-ref parsed 'choices '()))
                        (define usage (hash-ref parsed 'usage #f))
                        ;; 提取token使用信息
                        (when usage
                          (set! total-tokens (hash-ref usage 'total_tokens 0))
                          (set! prompt-tokens (hash-ref usage 'prompt_tokens 0))
                          (set! completion-tokens (hash-ref usage 'completion_tokens 0)))
                        ;; 提取内容
                        (when (not (empty? choices))
                          (define delta (hash-ref (first choices) 'delta #hash()))
                          (define content (hash-ref delta 'content ""))
                          (when (not (string=? content ""))
                            (unless request-cancelled
                              (callback content #t))))))))
                (loop))))
          
          (unless request-cancelled
            (callback "" #f))
          (close-input-port response-port)))))
  
  ;; 保存当前请求线程引用
  (set! current-request-thread request-thread)
  request-thread)

;; GUI 界面
(define frame (new frame%
                   [label "Racket 聊天客户端 GUI"]
                   [width 700]
                   [height 600]))

;; 主面板
(define main-panel (new vertical-panel% [parent frame]))

;; 消息显示区域 - 使用 editor-canvas% 和 text%
(define message-editor (new text%))

;; 设置编辑器的默认字体
(define editor-style-list (send message-editor get-style-list))
(define base-style (send editor-style-list find-named-style "Basic"))
(when base-style
  (define new-delta (new style-delta%))
  (send new-delta set-family 'default)
  (send new-delta set-face "PingFang SC")  ; macOS 推荐中文字体
  (send base-style set-delta new-delta))

(define message-canvas (new editor-canvas%
                            [parent main-panel]
                            [editor message-editor]
                            [min-height 350]))

;; 设置消息显示区域为只读，并启用自动换行
(send message-editor auto-wrap #t)
(send message-editor lock #t)

;; 滚动到底部
(define (scroll-to-bottom)
  (let ([end (send message-editor last-position)])
    (send message-editor scroll-to-position end)))

;; 输入区域面板
(define input-panel (new horizontal-panel% 
                         [parent main-panel]
                         [stretchable-height #f]))

;; 用户输入框 - 改为多行输入框
(define input-editor (new text%))

;; 设置输入框的默认字体
(define input-style-list (send input-editor get-style-list))
(define input-base-style (send input-style-list find-named-style "Basic"))
(when input-base-style
  (define input-new-delta (new style-delta%))
  (send input-new-delta set-family 'default)
  (send input-new-delta set-face "PingFang SC")  ; macOS 推荐中文字体
  (send input-base-style set-delta input-new-delta))

(define input-canvas (new editor-canvas%
                          [parent input-panel]
                          [editor input-editor]
                          [min-width 450]
                          [min-height 60]
                          [stretchable-height #f]))

;; 设置输入框自动换行
(send input-editor auto-wrap #t)

;; 添加回车发送功能和历史记录导航
(define input-keymap (new keymap%))
(send input-keymap add-function "send-message" 
      (lambda (edit event) (send-message)))
(send input-keymap add-function "navigate-up" 
      (lambda (edit event) (navigate-history 'up)))
(send input-keymap add-function "navigate-down" 
      (lambda (edit event) (navigate-history 'down)))
(send input-keymap map-function "c:return" "send-message")  ; Ctrl+Enter 发送
(send input-keymap map-function "up" "navigate-up")          ; 上箭头
(send input-keymap map-function "down" "navigate-down")      ; 下箭头
(send input-editor set-keymap input-keymap)

;; 按钮面板（垂直布局）
(define button-panel (new vertical-panel%
                          [parent input-panel]
                          [stretchable-width #f]
                          [min-width 80]))

;; 发送按钮
(define send-button (new button%
                         [label "发送\n(Ctrl+Enter)"]
                         [parent button-panel]
                         [min-height 30]
                         [callback (lambda (button event) (send-message))]))

;; 取消按钮
(define cancel-button (new button%
                           [label "取消"]
                           [parent button-panel]
                           [min-height 25]
                           [enabled #f]  ; 初始禁用
                           [callback (lambda (button event) (cancel-request))]))

;; 重试按钮
(define retry-button (new button%
                          [label "重试"]
                          [parent button-panel]
                          [min-height 25]
                          [enabled #f]  ; 初始禁用
                          [callback (lambda (button event) (retry-last-request))]))

;; 清空按钮
(define clear-button (new button%
                          [label "清空"]
                          [parent button-panel]
                          [min-height 25]
                          [callback (lambda (button event) (clear-messages))]))

;; 模型选择
(define model-panel (new horizontal-panel%
                         [parent main-panel]
                         [stretchable-height #f]))

(define model-choices (list config-model "gpt-3.5-turbo" "gpt-4" "claude-3"))
(define model-choice (new choice%
                          [label "模型:"]
                          [choices model-choices]
                          [parent model-panel]
                          [selection 0]))

;; 添加消息到显示区域
(define (append-message text [use-markdown #f])
  (if use-markdown
      (render-markdown text message-editor)
      (begin
        (send message-editor lock #f)
        (let ([end-pos (send message-editor last-position)])
          (send message-editor insert text end-pos end-pos))
        (send message-editor lock #t)))
  (scroll-to-bottom))

;; 添加用户消息（普通格式）
(define (append-user-message text)
  (append-message text #f))

;; 添加AI消息（Markdown格式）
(define (append-ai-message text)
  (append-message text #t))

;; 添加带时间戳的消息
(define (append-message-with-timestamp text use-markdown)
  (send message-editor lock #f)
  ;; 添加时间戳
  (define timestamp-start (send message-editor last-position))
  (send message-editor insert (format " [~a]" (short-timestamp)) (send message-editor last-position))
  (send message-editor change-style timestamp-style timestamp-start (send message-editor last-position))
  (send message-editor insert " " (send message-editor last-position))
  (send message-editor lock #t)
  ;; 添加消息内容
  (append-message text use-markdown))

;; 添加统计信息
(define (append-stats-message text)
  (send message-editor lock #f)
  (define stats-start (send message-editor last-position))
  (send message-editor insert text (send message-editor last-position))
  (send message-editor change-style stats-style stats-start (send message-editor last-position))
  (send message-editor lock #t)
  (scroll-to-bottom))

;; 创建默认样式（不覆盖字体，让样式重置正确工作）
(define default-style
  (let ([s (new style-delta%)])
    (send s set-delta-foreground (make-object color% "black"))
    (send s set-style-off 'italic)   ; 显式关闭斜体
    (send s set-weight-off 'bold)    ; 显式关闭粗体
    ; 不设置字体，让其他样式的字体设置能正常工作
    s))

;; 简单添加普通文本消息（确保没有样式污染）
(define (append-plain-message text)
  (send message-editor lock #f)
  (define start-pos (send message-editor last-position))
  (send message-editor insert text (send message-editor last-position))
  (define end-pos (send message-editor last-position))
  ;; 创建明确的普通文本样式
  (define plain-style (new style-delta%))
  (send plain-style set-delta-foreground (make-object color% "black"))
  (send plain-style set-style-off 'italic)
  (send plain-style set-weight-off 'bold)
  (send plain-style set-size-mult 1.0)  ; 明确设置为1.0倍大小
  (send plain-style set-face "PingFang SC")
  (send message-editor change-style plain-style start-pos end-pos)
  (send message-editor lock #t)
  (scroll-to-bottom))

;; 添加带时间戳的普通消息
(define (append-timestamped-plain-message text)
  (send message-editor lock #f)
  ;; 添加时间戳
  (define timestamp-start (send message-editor last-position))
  (send message-editor insert (format " [~a] " (short-timestamp)) (send message-editor last-position))
  (send message-editor change-style timestamp-style timestamp-start (send message-editor last-position))
  ;; 添加普通消息内容（确保使用默认样式）
  (define content-start (send message-editor last-position))
  (send message-editor insert text (send message-editor last-position))
  (define content-end (send message-editor last-position))
  (send message-editor change-style default-style content-start content-end)
  (send message-editor lock #t)
  (scroll-to-bottom))

;; 添加AI回答的Markdown内容（安全的Markdown渲染）
(define (append-ai-markdown-message text)
  (send message-editor lock #f)
  (render-markdown text message-editor)
  (send message-editor lock #t)
  (scroll-to-bottom))

;; 清空消息
(define (clear-messages)
  (send message-editor lock #f)
  (send message-editor erase)
  (send message-editor lock #t))

;; 取消当前请求
(define (cancel-request)
  "Cancel the current request"
  (when current-request-thread
    (set! request-cancelled #t)
    (with-handlers ([exn:fail? (lambda (e) (void))])
      (kill-thread current-request-thread))
    (set! current-request-thread #f)
    ;; 重新启用发送按钮，禁用取消按钮，启用重试按钮
    (send send-button enable #t)
    (send cancel-button enable #f)
    (when (not (string=? last-user-message ""))
      (send retry-button enable #t))
    (append-plain-message "\n[请求已取消]\n\n")))

;; 重试上一个请求
(define (retry-last-request)
  "Retry the last request"
  (when (not (string=? last-user-message ""))
    ;; 设置输入框为上一次的消息
    (send input-editor erase)
    (send input-editor insert last-user-message)
    ;; 禁用重试按钮
    (send retry-button enable #f)
    ;; 直接调用发送消息
    (send-message)))

;; 记录当前AI响应的起始位置和内容
(define ai-response-start-pos 0)
(define current-ai-content "")

;; 清空当前AI响应（保留之前的对话）
(define (clear-ai-response)
  (send message-editor lock #f)
  (define end-pos (send message-editor last-position))
  (when (> end-pos ai-response-start-pos)
    (send message-editor delete ai-response-start-pos end-pos))
  (send message-editor lock #t))

;; 重新渲染AI内容为Markdown
(define (rerender-ai-content-as-markdown)
  (when (not (string=? current-ai-content ""))
    (send message-editor lock #f)
    ;; 删除从AI响应开始位置到现在的所有内容
    (define end-pos (send message-editor last-position))
    (when (> end-pos ai-response-start-pos)
      (send message-editor delete ai-response-start-pos end-pos))
    ;; 重新渲染为Markdown
    (render-markdown current-ai-content message-editor)
    (send message-editor lock #t)
    (scroll-to-bottom)))

;; 发送消息
(define (send-message)
  (define user-message (send input-editor get-text))
  (when (not (string=? (string-trim user-message) ""))
    ;; 添加到历史记录
    (add-to-history user-message)
    
    ;; 保存请求信息用于重试
    (set! last-user-message user-message)
    (set! last-selected-model 
      (list-ref model-choices
                (send model-choice get-selection)))
    
    ;; 记录发送时间
    (set! request-start-time (current-inexact-milliseconds))
    (set! first-response-time 0)
    (set! total-tokens 0)
    (set! prompt-tokens 0)
    (set! completion-tokens 0)
    
    ;; 显示用户消息（带时间戳）
    (append-timestamped-plain-message (format "你: ~a\n\n" user-message))
    
    ;; 清空输入框
    (send input-editor erase)
    
    ;; 禁用发送按钮，启用取消按钮
    (send send-button enable #f)
    (send cancel-button enable #t)
    
    ;; 显示AI标签（带时间戳）并记录AI响应开始位置
    (append-timestamped-plain-message "AI: ")
    (set! ai-response-start-pos (send message-editor last-position))
    (set! current-ai-content "")
    
    ;; 获取选择的模型（已保存在 last-selected-model 中）
    
    ;; 累积AI响应
    (define ai-content "")
    (define response-received #f)
    
    ;; 发送请求
    (send-chat-request-async 
     last-selected-model
     user-message
     (lambda (content is-streaming)
       (queue-callback
        (lambda ()
          (if is-streaming
              ;; 流式内容 - 累积并直接追加
              (begin
                ;; 记录首次响应时间
                (when (and (= first-response-time 0) (not response-received))
                  (set! first-response-time (current-inexact-milliseconds))
                  (set! response-received #t))
                (set! ai-content (string-append ai-content content))
                (set! current-ai-content (string-append current-ai-content content))
                (append-plain-message content))
              ;; 完成消息 - 显示统计信息
              (begin
                ;; 只有非空内容才显示
                (when (not (string=? (string-trim content) ""))
                  (append-plain-message (format "\n\n~a\n" content)))
                ;; 检查是否是完成信号（空字符串表示完成）
                (when (or (string-contains? content "完成") (string=? (string-trim content) ""))
                  ;; 重新渲染AI回答为Markdown
                  (rerender-ai-content-as-markdown)
                  (display-response-stats))))
          
          ;; 如果是完成消息，重新启用发送按钮，禁用取消按钮
          (when (and (not is-streaming) 
                     (or (string-contains? content "完成") 
                         (string-contains? content "超时")
                         (string-contains? content "错误")
                         (string=? (string-trim content) "")))
            (send send-button enable #t)
            (send cancel-button enable #f)
            (set! current-request-thread #f)
            ;; 启用重试按钮（无论成功还是失败）
            (send retry-button enable #t))))))))

;; 启动时的欢迎消息
(define (show-welcome)
  (append-plain-message "=== 欢迎使用 Racket 聊天客户端 GUI ===\n\n")
  (append-plain-message "请在下方输入您的问题，支持以下功能：\n\n")
  (append-plain-message "- Ctrl+Enter 发送消息\n")
  (append-plain-message "- ↑/↓ 箭头键 浏览输入历史记录（自动保存到 chat-history.jsonl）\n")
  (append-plain-message "- 取消按钮 中止当前请求\n")
  (append-plain-message "- 重试按钮 重新发送上一个请求\n")
  (append-plain-message "- 模型选择 支持不同AI模型\n") 
  (append-plain-message "- Markdown渲染 AI回答支持代码、粗体、斜体等格式\n")
  (append-plain-message "- 时间统计 自动显示消息时间戳和响应统计 📊\n")
  (append-plain-message "- 超时保护 30秒总超时，10秒无数据超时\n\n")
  (append-plain-message "现在开始聊天吧！\n\n"))

;; 初始化
(load-history-from-file)  ; 加载历史记录
(show-welcome)

;; 显示窗口
(send frame show #t)

;; 聚焦到输入编辑器
(send input-canvas focus)