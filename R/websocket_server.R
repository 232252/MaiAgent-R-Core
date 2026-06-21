#' WebSocketServer - 实时通信服务器
#' @import R6
#' @import nanonext
#' @export
WebSocketServer <- R6::R6Class(
  "WebSocketServer",
  
  public = list(
    #' @field port 端口
    port = NULL,
    
    #' @field url 服务地址
    url = NULL,
    
    #' @field agent Agent 实例
    agent = NULL,
    
    #' @field is_running 是否运行中
    is_running = FALSE,
    
    #' 初始化
    initialize = function(port = 8080, agent = NULL) {
      self$port <- port
      self$agent <- agent
      self$url <- sprintf("ws://127.0.0.1:%d", port)
      message(sprintf("[WebSocket] 配置完成: %s", self$url))
    },
    
    #' 启动服务器
    start = function() {
      self$is_running <- TRUE
      message(sprintf("[WebSocket] 服务启动于 %s", self$url))
      self$run_loop()
    },
    
    #' 运行循环
    run_loop = function() {
      # 简化实现：使用 HTTP 轮询模拟 WebSocket
      # 实际生产环境建议使用 httpuv 或其他 WebSocket 库
      
      while (self$is_running) {
        tryCatch({
          # 这里可以实现消息队列处理
          Sys.sleep(0.1)
        }, error = function(e) {
          message(sprintf("[WebSocket] 错误: %s", e$message))
        })
      }
    },
    
    #' 处理消息
    handle_message = function(msg) {
      tryCatch({
        data <- jsonlite::fromJSON(msg)
        
        response <- switch(data$type,
          "run" = self$handle_run(data$task),
          "stop" = self$handle_stop(),
          "status" = self$handle_status(),
          "screenshot" = self$handle_screenshot(),
          list(error = "未知消息类型")
        )
        
        jsonlite::toJSON(response, auto_unbox = TRUE)
      }, error = function(e) {
        jsonlite::toJSON(list(error = e$message), auto_unbox = TRUE)
      })
    },
    
    #' 处理运行请求
    handle_run = function(task) {
      if (is.null(self$agent)) {
        return(list(error = "Agent 未初始化"))
      }
      
      if (self$agent$state$is_running) {
        return(list(error = "Agent 正在运行中"))
      }
      
      # 异步执行
      future::future({
        self$agent$run(task)
      })
      
      list(status = "started", task = task)
    },
    
    #' 处理停止请求
    handle_stop = function() {
      if (!is.null(self$agent)) {
        self$agent$stop_agent()
      }
      list(status = "stopped")
    },
    
    #' 处理状态请求
    handle_status = function() {
      if (is.null(self$agent)) {
        return(list(status = "not_initialized"))
      }
      
      list(
        status = if (self$agent$state$is_running) "running" else "idle",
        is_running = self$agent$state$is_running,
        step_count = self$agent$state$step_count,
        current_task = self$agent$state$current_task
      )
    },
    
    #' 处理截图请求
    handle_screenshot = function() {
      if (is.null(self$agent)) {
        return(list(error = "Agent 未初始化"))
      }
      
      path <- self$agent$device$capture_screenshot()
      if (is.null(path)) {
        return(list(error = "截图失败"))
      }
      
      img_data <- base64enc::base64encode(path)
      
      list(
        status = "success",
        image = img_data
      )
    },
    
    #' 设置 Agent
    set_agent = function(agent) {
      self$agent <- agent
      invisible(self)
    },
    
    #' 关闭服务器
    close = function() {
      self$is_running <- FALSE
      message("[WebSocket] 服务器已关闭")
    }
  )
)
