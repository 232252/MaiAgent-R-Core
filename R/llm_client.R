#' LLMClient - 远程大模型客户端
#' @import R6
#' @import ellmer
#' @export
LLMClient <- R6::R6Class(
  "LLMClient",
  
  public = list(
    #' @field config 配置
    config = NULL,
    
    #' @field chat 聊天对象
    chat = NULL,
    
    #' 初始化
    initialize = function(config = list()) {
      self$config <- config
      
      # 检查 API Key
      if (is.null(config$api_key) || config$api_key == "") {
        message("[LLMClient] 警告: API Key 未配置，请设置环境变量或配置文件")
      }
      
      self$setup_provider()
      message(sprintf("[LLMClient] 已配置 %s 提供者", self$config$provider %||% "openai"))
    },
    
    #' 设置提供者
    setup_provider = function() {
      provider <- self$config$provider %||% "openai"
      api_key <- self$config$api_key %||% Sys.getenv("OPENAI_API_KEY")
      model <- self$config$model %||% "gpt-4o"
      
      self$chat <- tryCatch({
        switch(provider,
          "openai" = {
            ellmer::chat_openai(
              model = model,
              api_key = api_key
            )
          },
          "anthropic" = {
            ellmer::chat_claude(
              model = model %||% "claude-3-5-sonnet-20241022",
              api_key = api_key
            )
          },
          "google" = {
            ellmer::chat_gemini(
              model = model %||% "gemini-pro-vision",
              api_key = api_key
            )
          },
          "qwen" = {
            # Qwen 使用 OpenAI 兼容接口
            ellmer::chat_openai(
              model = model %||% "qwen-vl-max",
              api_key = api_key,
              base_url = "https://dashscope.aliyuncs.com/compatible-mode/v1"
            )
          },
          {
            message(sprintf("[LLMClient] 不支持的提供者: %s，使用默认 OpenAI", provider))
            ellmer::chat_openai(model = "gpt-4o", api_key = api_key)
          }
        )
      }, error = function(e) {
        message(sprintf("[LLMClient] 提供者初始化失败: %s", e$message))
        NULL
      })
    },
    
    #' 分析屏幕
    analyze = function(screenshot_path, context) {
      if (is.null(self$chat)) {
        return(list(
          action_type = "wait",
          params = list(duration = 1),
          confidence = 0.5,
          reasoning = "LLM 客户端未初始化"
        ))
      }
      
      # 构建提示词
      prompt <- self$build_prompt(context)
      
      # 读取图片并编码
      img_data <- tryCatch({
        self$encode_image(screenshot_path)
      }, error = function(e) {
        message(sprintf("[LLMClient] 图片编码失败: %s", e$message))
        NULL
      })
      
      # 调用 LLM
      response <- tryCatch({
        if (!is.null(img_data)) {
          # 多模态调用
          self$chat$chat(
            prompt,
            images = list(img_data)
          )
        } else {
          # 纯文本调用
          self$chat$chat(prompt)
        }
      }, error = function(e) {
        message(sprintf("[LLMClient] LLM 调用失败: %s", e$message))
        return(NULL)
      })
      
      if (is.null(response)) {
        return(list(
          action_type = "wait",
          params = list(duration = 1),
          confidence = 0.5,
          reasoning = "LLM 调用失败"
        ))
      }
      
      # 解析响应
      parsed <- self$parse_response(response)
      return(parsed)
    },
    
    #' 构建提示词
    build_prompt = function(context) {
      prompt_template <- "
你是一个 Android UI 自动化助手。

## 当前任务
%s

## 执行状态
- 当前步骤: 第 %d 步
- 目标: 完成任务后返回 action_type='complete'

## 本地视觉检测结果
%s

## 历史操作记录
%s

## 输出要求
请返回 JSON 格式的操作指令：
```json
{
  \"action_type\": \"tap|swipe|type|key|wait|complete\",
  \"target_id\": 元素ID（仅 tap 时需要）,
  \"target_coords\": {\"x\": 100, \"y\": 200}（可选，提供精确坐标）,
  \"params\": {
    \"text\": \"输入文本\"（type 时需要）,
    \"key\": \"back|home|enter\"（key 时需要）,
    \"duration\": 1（wait 时需要）,
    \"start\": {\"x\": 100, \"y\": 500},
    \"end\": {\"x\": 100, \"y\": 100}
  },
  \"confidence\": 0.0-1.0,
  \"reasoning\": \"决策理由\"
}
```

注意：
1. 如果任务已完成，返回 action_type='complete'
2. 如果不确定下一步，返回 action_type='wait'
3. 优先使用 target_id 指定目标元素
"
      
      # 格式化本地检测结果
      elements_str <- "无检测结果"
      if (length(context$local_detection$elements) > 0) {
        elements_str <- paste(
          sapply(context$local_detection$elements, function(elem) {
            sprintf("  - ID %d: %s (置信度: %.2f, 位置: [%.0f, %.0f])",
                    elem$id, elem$class, elem$confidence, elem$center$x, elem$center$y)
          }),
          collapse = "\n"
        )
      }
      
      # 格式化历史记录
      history_str <- "无历史记录"
      if (length(context$history_summary) > 0) {
        history_str <- paste(
          sapply(context$history_summary, function(h) {
            sprintf("  - 步骤 %d: %s -> %s",
                    h$step, h$action, ifelse(h$result, "成功", "失败"))
          }),
          collapse = "\n"
        )
      }
      
      sprintf(prompt_template,
              context$task,
              context$step,
              elements_str,
              history_str)
    },
    
    #' 图片编码
    encode_image = function(image_path) {
      # 读取图片文件
      img_raw <- readBin(image_path, "raw", file.info(image_path)$size)
      
      # 编码为 base64
      img_base64 <- base64enc::base64encode(img_raw)
      
      # 添加 MIME 类型前缀
      paste0("data:image/png;base64,", img_base64)
    },
    
    #' 解析响应
    parse_response = function(response) {
      # 提取响应文本
      response_text <- ""
      if (is.list(response) && !is.null(response$content)) {
        response_text <- response$content
      } else if (is.character(response)) {
        response_text <- response
      }
      
      # 尝试提取 JSON
      json_pattern <- "\\{[^{}]*\\}"
      matches <- gregexpr(json_pattern, response_text, perl = TRUE)
      json_str <- regmatches(response_text, matches)[[1]]
      
      if (length(json_str) > 0) {
        # 取最长的 JSON 匹配
        json_str <- json_str[which.max(nchar(json_str))]
        
        parsed <- tryCatch({
          jsonlite::fromJSON(json_str)
        }, error = function(e) {
          message(sprintf("[LLMClient] JSON 解析失败: %s", e$message))
          NULL
        })
        
        if (!is.null(parsed)) {
          return(parsed)
        }
      }
      
      # 降级处理
      list(
        action_type = "wait",
        params = list(duration = 1),
        confidence = 0.5,
        reasoning = substr(response_text, 1, 200)
      )
    }
  )
)

#' 空值合并运算符
`%||%` <- function(x, y) if (is.null(x)) y else x
