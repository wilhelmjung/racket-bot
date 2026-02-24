#lang racket

(require net/http-client
         json
         net/url
         racket/string
         racket/file)

;; 加载 .env 文件
(define (load-dotenv [path ".env"])
  (define result (make-hash))
  (when (file-exists? path)
    (for ([line (file->lines path)])
      (define trimmed (string-trim line))
      (unless (or (string=? trimmed "") (string-prefix? trimmed "#"))
        (define m (regexp-match #rx"^([^=]+)=(.*)$" trimmed))
        (when m
          (hash-set! result (string-trim (cadr m)) (string-trim (caddr m)))))))
  result)

(define env (load-dotenv))
(define (env-get key [default ""]) (hash-ref env key default))

;; 从 .env 读取配置
(define config-base-url (env-get "BASE_URL" "http://localhost"))
(define config-api-key  (env-get "API_KEY" ""))
(define config-model    (env-get "MODEL_NAME" "gpt-3.5-turbo"))

(define (send-chat-request model-name message #:stream [stream? #t])
  "Send a POST request to the chat completion API"
  (define url (string-append config-base-url "/v1/chat/completions"))
  (define parsed-url (string->url url))
  (define use-ssl? (string-prefix? config-base-url "https"))
  (define default-port (if use-ssl? 443 80))

  (define request-data
    (hash 'model model-name
          'messages (list (hash 'role "user" 'content message))
          'stream stream?))

  (define json-data (jsexpr->string request-data))
  (define json-bytes (string->bytes/utf-8 json-data))

  (with-handlers ([exn:fail:network?
                   (lambda (e) (printf "网络错误: ~a\n" (exn-message e)))]
                  [exn:fail?
                   (lambda (e) (printf "错误: ~a\n" (exn-message e)))])

    (define path-string
      (string-join (map path/param-path (url-path parsed-url)) "/"))
    (define full-path
      (if (string-prefix? path-string "/") path-string (string-append "/" path-string)))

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

    (define status-str (if (bytes? status-line)
                           (bytes->string/utf-8 status-line)
                           status-line))
    (when (not (string-contains? status-str "200"))
      (printf "状态: ~a\n" status-str))

    (cond
      [stream?
       (let loop ()
         (define line (read-line response-port 'any))
         (unless (eof-object? line)
           (when (string-prefix? (string-trim line) "data: ")
             (define data-part (substring (string-trim line) 6))
             (when (not (string=? data-part "[DONE]"))
               (with-handlers ([exn:fail? (lambda (e) (void))])
                 (define parsed (string->jsexpr data-part))
                 (define choices (hash-ref parsed 'choices '()))
                 (when (not (empty? choices))
                   (define delta (hash-ref (first choices) 'delta #hash()))
                   (define content (hash-ref delta 'content ""))
                   (when (not (string=? content ""))
                     (display content)
                     (flush-output))))))
           (loop)))
       (printf "\n")]
      [else
       (printf "~a\n" (port->string response-port))])

    (close-input-port response-port)))

(define (ask-question question [model config-model])
  (send-chat-request model question #:stream #t))

(define (ask-question-sync question [model config-model])
  (send-chat-request model question #:stream #f))

;; 交互式模式
(define (interactive-mode)
  (printf "=== 交互式聊天模式 (模型: ~a) ===\n" config-model)
  (printf "输入 'quit' 退出\n\n")
  (let loop ()
    (printf "你: ")
    (flush-output)
    (define input (read-line))
    (unless (or (eof-object? input) (string=? (string-trim input) "quit"))
      (printf "\nAI: ")
      (ask-question input)
      (printf "\n")
      (loop))))

;; 运行程序
(interactive-mode)
