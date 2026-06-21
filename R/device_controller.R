#' DeviceController - Android 设备控制器
#' @import R6
#' @export
DeviceController <- R6::R6Class(
  "DeviceController",
  
  public = list(
    #' @field device_id 设备 ID
    device_id = NULL,
    
    #' @field screenshot_dir 截图保存目录
    screenshot_dir = NULL,
    
    #' @field screen_size 屏幕尺寸
    screen_size = NULL,
    
    #' 初始化
    initialize = function(device_id = NULL, adb_path = "adb") {
      self$adb_path <- adb_path
      self$device_id <- device_id %||% self$detect_device()
      self$screenshot_dir <- tempfile("screenshots_")
      dir.create(self$screenshot_dir, recursive = TRUE, showWarnings = FALSE)
      
      # 验证 ADB 可用
      self$check_adb()
      
      # 获取屏幕尺寸
      self$screen_size <- self$get_screen_size()
      
      message(sprintf("[DeviceController] 已连接设备: %s (%dx%d)", 
                      self$device_id, 
                      self$screen_size$width, 
                      self$screen_size$height))
    },
    
    #' 检测设备
    detect_device = function() {
      result <- self$adb_command("devices")
      lines <- strsplit(paste(result, collapse = "\n"), "\n")[[1]]
      devices <- lines[grepl("\tdevice$", lines)]
      
      if (length(devices) == 0) {
        stop("未检测到 Android 设备，请确保设备已连接并开启 USB 调试")
      }
      
      # 返回第一个设备
      gsub("\tdevice$", "", devices[1])
    },
    
    #' 检查 ADB
    check_adb = function() {
      result <- tryCatch({
        system2(self$adb_path, "--version", stdout = TRUE, stderr = TRUE)
        TRUE
      }, error = function(e) {
        stop("ADB 不可用，请安装 Android SDK Platform Tools")
      })
      return(result)
    },
    
    #' 执行 ADB 命令
    adb_command = function(cmd, ...) {
      args <- c("-s", self$device_id, strsplit(cmd, " ")[[1]], ...)
      result <- system2(self$adb_path, args, stdout = TRUE, stderr = TRUE)
      return(result)
    },
    
    #' 截取屏幕
    capture_screenshot = function() {
      timestamp <- format(Sys.time(), "%Y%m%d_%H%M%S")
      filename <- sprintf("screenshot_%s.png", timestamp)
      remote_path <- "/sdcard/screenshot_temp.png"
      local_path <- file.path(self$screenshot_dir, filename)
      
      # 在设备上截图
      self$adb_command("shell screencap -p", remote_path)
      
      # 拉取到本地
      pull_result <- self$adb_command(paste("pull", remote_path, local_path))
      
      # 清理远程文件
      self$adb_command("shell rm", remote_path)
      
      if (file.exists(local_path)) {
        return(local_path)
      } else {
        return(NULL)
      }
    },
    
    #' 点击坐标
    tap = function(x, y) {
      result <- self$adb_command(sprintf("shell input tap %d %d", as.integer(x), as.integer(y)))
      Sys.sleep(0.3)  # 等待响应
      return(list(success = TRUE, x = x, y = y))
    },
    
    #' 滑动
    swipe = function(x1, y1, x2, y2, duration = 300) {
      result <- self$adb_command(sprintf(
        "shell input swipe %d %d %d %d %d",
        as.integer(x1), as.integer(y1),
        as.integer(x2), as.integer(y2),
        as.integer(duration)
      ))
      Sys.sleep(0.5)
      return(list(success = TRUE))
    },
    
    #' 输入文本
    input_text = function(text) {
      # 处理特殊字符
      text <- gsub(" ", "%s", text)
      text <- gsub("&", "\\&", text)
      result <- self$adb_command(sprintf("shell input text %s", shQuote(text)))
      return(list(success = TRUE))
    },
    
    #' 按键
    press_key = function(key) {
      key_map <- list(
        "home" = "KEYCODE_HOME",
        "back" = "KEYCODE_BACK",
        "enter" = "KEYCODE_ENTER",
        "power" = "KEYCODE_POWER",
        "menu" = "KEYCODE_MENU",
        "volume_up" = "KEYCODE_VOLUME_UP",
        "volume_down" = "KEYCODE_VOLUME_DOWN"
      )
      
      key_code <- key_map[[key]] %||% key
      result <- self$adb_command(sprintf("shell input keyevent %s", key_code))
      return(list(success = TRUE))
    },
    
    #' 获取屏幕尺寸
    get_screen_size = function() {
      result <- self$adb_command("shell wm size")
      size_str <- paste(result, collapse = "\n")
      
      # 解析 "Physical size: 1080x2400" 或 "Override size: 1080x2400"
      matches <- regmatches(size_str, regexpr("\\d+x\\d+", size_str))
      
      if (length(matches) > 0) {
        parts <- as.integer(strsplit(matches[1], "x")[[1]])
        return(list(width = parts[1], height = parts[2]))
      }
      
      # 默认值
      return(list(width = 1080, height = 2400))
    },
    
    #' 启动应用
    launch_app = function(package_name) {
      result <- self$adb_command(sprintf("shell monkey -p %s 1", package_name))
      Sys.sleep(1)
      return(list(success = TRUE))
    },
    
    #' 获取当前 Activity
    get_current_activity = function() {
      result <- self$adb_command("shell dumpsys window windows")
      activity_lines <- result[grepl("mCurrentFocus", result)]
      if (length(activity_lines) > 0) {
        return(activity_lines[1])
      }
      return(NULL)
    },
    
    #' 获取 UI 层级 (Accessibility)
    get_ui_hierarchy = function() {
      remote_path <- "/sdcard/window_dump.xml"
      local_path <- file.path(self$screenshot_dir, "ui_hierarchy.xml")
      
      self$adb_command(sprintf("shell uiautomator dump %s", remote_path))
      self$adb_command(sprintf("pull %s %s", remote_path, local_path))
      self$adb_command(sprintf("shell rm %s", remote_path))
      
      if (file.exists(local_path)) {
        return(local_path)
      }
      return(NULL)
    }
  ),
  
  private = list(
    adb_path = "adb"
  )
)

#' 空值合并运算符
`%||%` <- function(x, y) if (is.null(x)) y else x
