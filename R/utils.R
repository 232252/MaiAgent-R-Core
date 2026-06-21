#' MaiAgent R Core - 工具函数

#' 空值合并运算符
#' @param x 第一个值
#' @param y 第二个值（默认值）
#' @return 如果 x 为 NULL，返回 y；否则返回 x
#' @export
`%||%` <- function(x, y) {
  if (is.null(x)) y else x
}

#' 安全执行函数
#' @param expr 要执行的表达式
#' @param default 发生错误时的默认返回值
#' @return 执行结果或默认值
#' @export
try_default <- function(expr, default = NULL) {
  tryCatch(expr, error = function(e) default)
}

#' 延迟执行
#' @param seconds 延迟秒数
#' @export
delay <- function(seconds) {
  Sys.sleep(seconds)
}

#' 格式化时间戳
#' @param time POSIXt 时间对象
#' @return 格式化的时间字符串
#' @export
format_timestamp <- function(time = Sys.time()) {
  format(time, "%Y-%m-%d %H:%M:%S")
}

#' 日志输出
#' @param level 日志级别
#' @param message 日志消息
#' @param ... 其他参数
#' @export
log_msg <- function(level = "INFO", message, ...) {
  timestamp <- format_timestamp()
  formatted <- sprintf("[%s] [%s] %s", timestamp, level, message)
  message(formatted)
}

#' 日志快捷函数
#' @param message 日志消息
#' @export
log_info <- function(message) log_msg("INFO", message)
log_warn <- function(message) log_msg("WARN", message)
log_error <- function(message) log_msg("ERROR", message)

#' 压缩图片
#' @param input_path 输入图片路径
#' @param output_path 输出图片路径
#' @param quality 压缩质量 (1-100)
#' @return 输出图片路径
#' @export
compress_image <- function(input_path, output_path = NULL, quality = 80) {
  if (is.null(output_path)) {
    output_path <- sub("\\.(png|jpg|jpeg)$", "_compressed.\\1", input_path, ignore.case = TRUE)
  }
  
  # 使用 magick 或 PIL 进行压缩
  tryCatch({
    if (requireNamespace("magick", quietly = TRUE)) {
      img <- magick::image_read(input_path)
      img <- magick::image_write(img, output_path, quality = quality)
    } else {
      # 直接复制
      file.copy(input_path, output_path, overwrite = TRUE)
    }
  }, error = function(e) {
    file.copy(input_path, output_path, overwrite = TRUE)
  })
  
  return(output_path)
}

#' 计算两点距离
#' @param x1 第一个点的 X 坐标
#' @param y1 第一个点的 Y 坐标
#' @param x2 第二个点的 X 坐标
#' @param y2 第二个点的 Y 坐标
#' @return 两点之间的欧氏距离
#' @export
distance <- function(x1, y1, x2, y2) {
  sqrt((x2 - x1)^2 + (y2 - y1)^2)
}

#' 计算矩形面积
#' @param width 宽度
#' @param height 高度
#' @return 面积
#' @export
rect_area <- function(width, height) {
  width * height
}

#' 判断点是否在矩形内
#' @param x 点的 X 坐标
#' @param y 点的 Y 坐标
#' @param rect_x 矩形左上角 X
#' @param rect_y 矩形左上角 Y
#' @param rect_w 矩形宽度
#' @param rect_h 矩形高度
#' @return TRUE/FALSE
#' @export
point_in_rect <- function(x, y, rect_x, rect_y, rect_w, rect_h) {
  x >= rect_x && x <= (rect_x + rect_w) &&
  y >= rect_y && y <= (rect_y + rect_h)
}

#' 等待条件满足
#' @param check_fn 检查函数，返回 TRUE/FALSE
#' @param timeout 超时时间（秒）
#' @param interval 检查间隔（秒）
#' @return TRUE 表示条件满足，FALSE 表示超时
#' @export
wait_for <- function(check_fn, timeout = 30, interval = 0.5) {
  start_time <- Sys.time()
  
  while (as.numeric(difftime(Sys.time(), start_time, units = "secs")) < timeout) {
    if (isTRUE(check_fn())) {
      return(TRUE)
    }
    Sys.sleep(interval)
  }
  
  return(FALSE)
}

#' 解析 XML UI 层级
#' @param xml_path XML 文件路径
#' @return 解析后的 UI 节点列表
#' @export
parse_ui_xml <- function(xml_path) {
  if (!file.exists(xml_path)) {
    return(list())
  }
  
  xml_content <- readLines(xml_path, warn = FALSE)
  xml_text <- paste(xml_content, collapse = "\n")
  
  # 简单解析：提取节点
  # 实际应用中可以使用 xml2 包
  nodes <- list()
  
  # 提取 bounds 属性
  bounds_pattern <- 'bounds="\\[([0-9,]+)\\]\\[([0-9,]+)\\]"'
  matches <- gregexpr(bounds_pattern, xml_text)
  
  if (matches[[1]][1] != -1) {
    bounds <- regmatches(xml_text, matches)[[1]]
    nodes$bounds <- bounds
  }
  
  # 提取 text 属性
  text_pattern <- 'text="([^"]*)"'
  text_matches <- gregexpr(text_pattern, xml_text)
  if (text_matches[[1]][1] != -1) {
    nodes$texts <- regmatches(xml_text, text_matches)[[1]]
  }
  
  return(nodes)
}
