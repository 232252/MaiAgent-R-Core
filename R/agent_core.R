#' AgentCore - 混合智能体核心执行引擎
#' @import R6
#' @import ellmer
#' @export
AgentCore <- R6::R6Class(
  "AgentCore",
  
  public = list(
    #' @field device 设备控制器
    device = NULL,
    
    #' @field vision 视觉模块
    vision = NULL,
    
    #' @field llm_client LLM 客户端
    llm_client = NULL,
    
    #' @field config 配置
    config = NULL,
    
    #' @field state 运行状态
    state = list(
      is_running = FALSE,
      current_task = NULL,
      step_count = 0,
      max_steps = 50,
      history = list()
    ),
    
    #' 初始化
    initialize = function(config_path = NULL) {
      self$config <- self$load_config(config_path)
      self$device <- DeviceController$new()
      self$vision <- VisionModule$new(self$config$vision)
      self$llm_client <- LLMClient$new(self$config$llm)
      message("[AgentCore] 初始化完成")
    },
    
    #' 加载配置
    load_config = function(config_path) {
      if (is.null(config_path)) {
        config_path <- system.file("config/config.yml", package = "MaiAgent")
      }
      if (!file.exists(config_path)) {
        # 返回默认配置
        return(self$get_default_config())
      }
      yaml::read_yaml(config_path)
    },
    
    #' 默认配置
    get_default_config = function() {
      list(
        llm = list(
          provider = "openai",
          model = "gpt-4o",
          api_key = Sys.getenv("OPENAI_API_KEY", ""),
          max_tokens = 1024,
          temperature = 0.7
        ),
        vision = list(
          model_path = "models/ui_detector.onnx",
          confidence_threshold = 0.5,
          use_gpu = FALSE
        ),
        device = list(
          adb_path = "adb",
          screenshot_format = "png"
        ),
        agent = list(
          max_steps = 50,
          step_delay = 0.5,
          save_screenshots = TRUE
        )
      )
    },
    
    #' 启动执行循环
    run = function(task_description) {
      self$state$is_running <- TRUE
      self$state$current_task <- task_description
      self$state$step_count <- 0
      self$state$history <- list()
      
      message(sprintf("[AgentCore] 开始执行任务: %s", task_description))
      
      while (self$state$is_running && self$state$step_count < self$state$max_steps) {
        self$state$step_count <- self$state$step_count + 1
        step_result <- self$execute_step()
        
        if (step_result$should_stop) {
          message("[AgentCore] 任务完成")
          break
        }
        
        # 步骤间延迟
        if (!is.null(self$config$agent$step_delay)) {
          Sys.sleep(self$config$agent$step_delay)
        }
      }
      
      self$state$is_running <- FALSE
      return(self$state$history)
    },
    
    #' 执行单步（感知 → 分析 → 决策 → 执行）
    execute_step = function() {
      step_start_time <- Sys.time()
      
      # 1. 感知：截取屏幕
      screenshot_path <- self$device$capture_screenshot()
      if (is.null(screenshot_path)) {
        stop("截图失败")
      }
      
      # 2. 分析：混合分析（本地视觉 + 远程决策）
      analysis <- self$analyze_screen(screenshot_path)
      
      # 3. 决策：生成操作指令
      action <- self$decide_action(analysis)
      
      # 4. 执行：执行操作
      execution_result <- self$execute_action(action)
      
      # 5. 记录历史
      step_record <- list(
        step = self$state$step_count,
        timestamp = step_start_time,
        screenshot = screenshot_path,
        analysis = analysis,
        action = action,
        result = execution_result,
        duration = as.numeric(difftime(Sys.time(), step_start_time, units = "secs"))
      )
      
      self$state$history <- c(self$state$history, list(step_record))
      
      # 检查是否应该停止
      should_stop <- execution_result$task_completed || !is.null(execution_result$error)
      
      return(list(
        should_stop = should_stop,
        record = step_record
      ))
    },
    
    #' 混合分析：本地视觉检测 + 远程决策
    analyze_screen = function(screenshot_path) {
      # 2.1 本地视觉检测（ONNX Runtime）
      local_detection <- tryCatch({
        self$vision$detect_ui_elements(screenshot_path)
      }, error = function(e) {
        message(sprintf("[Vision] 本地检测失败: %s", e$message))
        list(elements = list(), confidence = 0, count = 0)
      })
      
      # 2.2 构建分析上下文
      context <- list(
        task = self$state$current_task,
        step = self$state$step_count,
        local_detection = local_detection,
        history_summary = self$get_history_summary()
      )
      
      # 2.3 远程大模型分析
      remote_analysis <- tryCatch({
        self$llm_client$analyze(screenshot_path, context)
      }, error = function(e) {
        message(sprintf("[LLM] 远程分析失败: %s", e$message))
        list(
          action_type = "wait",
          target_id = NULL,
          params = list(duration = 1),
          confidence = 0.5,
          reasoning = sprintf("远程分析失败: %s", e$message)
        )
      })
      
      return(list(
        local = local_detection,
        remote = remote_analysis,
        combined = self$combine_analysis(local_detection, remote_analysis)
      ))
    },
    
    #' 决策：生成操作指令
    decide_action = function(analysis) {
      # 根据分析结果生成具体操作
      action <- list(
        type = analysis$combined$action_type,
        target = analysis$combined$target_element,
        params = analysis$combined$action_params %||% list(),
        confidence = analysis$combined$confidence
      )
      
      # 安全检查
      if (!self$validate_action(action)) {
        action <- list(type = "wait", params = list(duration = 1), confidence = 0.5)
      }
      
      return(action)
    },
    
    #' 执行操作
    execute_action = function(action) {
      result <- switch(action$type,
        "tap" = {
          if (!is.null(action$target)) {
            self$device$tap(action$target$x, action$target$y)
          } else {
            list(success = FALSE, error = "缺少目标坐标")
          }
        },
        "swipe" = {
          if (!is.null(action$params$start) && !is.null(action$params$end)) {
            self$device$swipe(
              action$params$start$x, action$params$start$y,
              action$params$end$x, action$params$end$y
            )
          } else {
            list(success = FALSE, error = "缺少滑动参数")
          }
        },
        "type" = {
          if (!is.null(action$params$text)) {
            self$device$input_text(action$params$text)
          } else {
            list(success = FALSE, error = "缺少输入文本")
          }
        },
        "key" = {
          if (!is.null(action$params$key)) {
            self$device$press_key(action$params$key)
          } else {
            list(success = FALSE, error = "缺少按键参数")
          }
        },
        "wait" = {
          duration <- action$params$duration %||% 1
          Sys.sleep(duration)
          list(success = TRUE)
        },
        {
          list(success = FALSE, error = sprintf("未知操作类型: %s", action$type))
        }
      )
      
      return(result)
    },
    
    #' 验证操作合法性
    validate_action = function(action) {
      if (!action$type %in% c("tap", "swipe", "type", "key", "wait")) {
        return(FALSE)
      }
      
      if (action$type == "tap" && is.null(action$target)) {
        return(FALSE)
      }
      
      return(TRUE)
    },
    
    #' 合并本地和远程分析结果
    combine_analysis = function(local, remote) {
      target_element <- NULL
      
      # 优先使用本地检测结果进行精确定位
      if (!is.null(remote$target_id) && remote$target_id > 0) {
        target_element <- local$elements[[remote$target_id]]
      }
      
      # 如果本地没有找到，使用远程提供的坐标
      if (is.null(target_element) && !is.null(remote$target_coords)) {
        target_element <- list(
          x = remote$target_coords$x,
          y = remote$target_coords$y
        )
      }
      
      list(
        action_type = remote$action_type,
        target_element = target_element,
        action_params = remote$params,
        confidence = (local$confidence + remote$confidence) / 2
      )
    },
    
    #' 获取历史摘要
    get_history_summary = function() {
      if (length(self$state$history) == 0) return(list())
      
      lapply(tail(self$state$history, 5), function(step) {
        list(
          step = step$step,
          action = step$action$type,
          result = step$result$success
        )
      })
    },
    
    #' 停止执行
    stop_agent = function() {
      self$state$is_running <- FALSE
      message("[AgentCore] 已停止执行")
    }
  )
)

#' 空值合并运算符
`%||%` <- function(x, y) if (is.null(x)) y else x
