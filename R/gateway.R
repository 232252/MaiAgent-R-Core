#' Gateway - REST API 网关
#' @import plumber

#* @apiTitle MaiAgent R Core API
#* @apiDescription Android AI Agent 混合智能体 API 网关

# 全局 agent 实例
.agent_instance <- NULL

#* 初始化 Agent
#* @post /agent/init
#* @param config:character 配置文件路径
#* @serializer unboxedJSON
function(config = NULL) {
  tryCatch({
    .agent_instance <<- AgentCore$new(config)
    list(
      status = "success",
      message = "Agent 初始化完成",
      device_id = .agent_instance$device$device_id
    )
  }, error = function(e) {
    list(
      status = "error",
      message = e$message
    )
  })
}

#* 启动任务
#* @post /agent/run
#* @param task:character 任务描述
#* @param max_steps:integer 最大步骤数
#* @serializer unboxedJSON
function(task, max_steps = 50) {
  if (is.null(.agent_instance)) {
    return(list(status = "error", message = "请先调用 /agent/init 初始化"))
  }
  
  if (.agent_instance$state$is_running) {
    return(list(status = "error", message = "Agent 正在运行中"))
  }
  
  .agent_instance$state$max_steps <- max_steps
  
  # 异步执行
  future::future({
    .agent_instance$run(task)
  })
  
  list(
    status = "started",
    task = task,
    max_steps = max_steps
  )
}

#* 停止任务
#* @post /agent/stop
#* @serializer unboxedJSON
function() {
  if (!is.null(.agent_instance)) {
    .agent_instance$stop_agent()
  }
  list(status = "success", message = "任务已停止")
}

#* 获取状态
#* @get /agent/status
#* @serializer unboxedJSON
function() {
  if (is.null(.agent_instance)) {
    return(list(
      status = "not_initialized",
      message = "请先调用 /agent/init 初始化"
    ))
  }
  
  list(
    status = if (.agent_instance$state$is_running) "running" else "idle",
    is_running = .agent_instance$state$is_running,
    current_task = .agent_instance$state$current_task,
    step_count = .agent_instance$state$step_count,
    max_steps = .agent_instance$state$max_steps,
    device = list(
      id = .agent_instance$device$device_id,
      screen = .agent_instance$device$screen_size
    )
  )
}

#* 获取历史
#* @get /agent/history
#* @serializer unboxedJSON
function() {
  if (is.null(.agent_instance)) {
    return(list(status = "error", message = "Agent 未初始化"))
  }
  
  list(
    status = "success",
    steps = length(.agent_instance$state$history),
    history = lapply(.agent_instance$state$history, function(step) {
      list(
        step = step$step,
        timestamp = as.character(step$timestamp),
        action = step$action$type,
        duration = step$duration,
        success = step$result$success
      )
    })
  )
}

#* 截图
#* @get /device/screenshot
#* @serializer png
function() {
  if (is.null(.agent_instance)) {
    return(NULL)
  }
  
  screenshot_path <- .agent_instance$device$capture_screenshot()
  if (is.null(screenshot_path) || !file.exists(screenshot_path)) {
    return(NULL)
  }
  
  readBin(screenshot_path, "raw", file.info(screenshot_path)$size)
}

#* 设备点击
#* @post /device/tap
#* @param x:integer X 坐标
#* @param y:integer Y 坐标
#* @serializer unboxedJSON
function(x, y) {
  if (is.null(.agent_instance)) {
    return(list(status = "error", message = "Agent 未初始化"))
  }
  
  result <- .agent_instance$device$tap(as.numeric(x), as.numeric(y))
  list(status = "success", result = result)
}

#* 设备滑动
#* @post /device/swipe
#* @param x1:integer 起始 X
#* @param y1:integer 起始 Y
#* @param x2:integer 结束 X
#* @param y2:integer 结束 Y
#* @param duration:integer 持续时间(ms)
#* @serializer unboxedJSON
function(x1, y1, x2, y2, duration = 300) {
  if (is.null(.agent_instance)) {
    return(list(status = "error", message = "Agent 未初始化"))
  }
  
  result <- .agent_instance$device$swipe(
    as.numeric(x1), as.numeric(y1),
    as.numeric(x2), as.numeric(y2),
    as.numeric(duration)
  )
  list(status = "success", result = result)
}

#* 设备输入
#* @post /device/input
#* @param text:character 输入文本
#* @serializer unboxedJSON
function(text) {
  if (is.null(.agent_instance)) {
    return(list(status = "error", message = "Agent 未初始化"))
  }
  
  result <- .agent_instance$device$input_text(text)
  list(status = "success", result = result)
}

#* 设备按键
#* @post /device/key
#* @param key:character 按键名称
#* @serializer unboxedJSON
function(key) {
  if (is.null(.agent_instance)) {
    return(list(status = "error", message = "Agent 未初始化"))
  }
  
  result <- .agent_instance$device$press_key(key)
  list(status = "success", result = result)
}

#* 获取 UI 层级
#* @get /device/ui
#* @serializer unboxedJSON
function() {
  if (is.null(.agent_instance)) {
    return(list(status = "error", message = "Agent 未初始化"))
  }
  
  xml_path <- .agent_instance$device$get_ui_hierarchy()
  if (is.null(xml_path)) {
    return(list(status = "error", message = "获取 UI 层级失败"))
  }
  
  xml_content <- readLines(xml_path, warn = FALSE)
  list(
    status = "success",
    path = xml_path,
    content = paste(xml_content, collapse = "\n")
  )
}

#* 单步分析
#* @post /vision/analyze
#* @serializer unboxedJSON
function() {
  if (is.null(.agent_instance)) {
    return(list(status = "error", message = "Agent 未初始化"))
  }
  
  screenshot_path <- .agent_instance$device$capture_screenshot()
  if (is.null(screenshot_path)) {
    return(list(status = "error", message = "截图失败"))
  }
  
  local_result <- .agent_instance$vision$detect_ui_elements(screenshot_path)
  
  list(
    status = "success",
    screenshot = screenshot_path,
    elements = local_result$elements,
    count = local_result$count
  )
}
