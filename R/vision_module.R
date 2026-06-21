#' VisionModule - 本地视觉推理模块
#' @import R6
#' @import reticulate
#' @export
VisionModule <- R6::R6Class(
  "VisionModule",
  
  public = list(
    #' @field config 配置
    config = NULL,
    
    #' @field py_vision Python 视觉模块
    py_vision = NULL,
    
    #' @field is_loaded 模型是否已加载
    is_loaded = FALSE,
    
    #' 初始化
    initialize = function(config = list()) {
      self$config <- config
      
      # 检查是否启用本地视觉
      if (!is.null(config$enabled) && !config$enabled) {
        message("[VisionModule] 本地视觉已禁用")
        return(invisible(self))
      }
      
      self$setup_python()
      self$load_model()
      message("[VisionModule] 视觉模块初始化完成")
    },
    
    #' 设置 Python 环境
    setup_python = function() {
      # 检查 Python 可用性
      if (!reticulate::py_available(initialize = TRUE)) {
        message("[VisionModule] Python 不可用，尝试配置...")
        tryCatch({
          reticulate::install_python()
        }, error = function(e) {
          message(sprintf("[VisionModule] Python 配置失败: %s", e$message))
        })
      }
      
      # 安装依赖
      deps <- c("onnxruntime", "numpy", "Pillow")
      for (dep in deps) {
        tryCatch({
          reticulate::py_run_string(sprintf("import %s", gsub("-", "_", dep)))
        }, error = function(e) {
          message(sprintf("[VisionModule] 安装 %s...", dep))
          tryCatch({
            reticulate::py_install(dep, pip = TRUE)
          }, error = function(e2) {
            message(sprintf("[VisionModule] %s 安装失败: %s", dep, e2$message))
          })
        })
      }
    },
    
    #' 加载模型
    load_model = function() {
      model_path <- self$config$model_path %||% "models/ui_detector.onnx"
      
      # 检查模型文件是否存在
      if (!file.exists(model_path)) {
        message(sprintf("[VisionModule] 模型文件不存在: %s，将跳过本地检测", model_path))
        self$is_loaded <- FALSE
        return(invisible(self))
      }
      
      tryCatch({
        # 加载 ONNX 模型
        onnx <- reticulate::import("onnxruntime")
        self$py_vision <- list(
          ort_session = onnx$InferenceSession(model_path)
        )
        self$is_loaded <- TRUE
        message(sprintf("[VisionModule] 模型加载成功: %s", model_path))
      }, error = function(e) {
        message(sprintf("[VisionModule] 模型加载失败: %s", e$message))
        self$is_loaded <- FALSE
      })
    },
    
    #' 检测 UI 元素
    detect_ui_elements = function(image_path) {
      if (!self$is_loaded) {
        return(list(
          elements = list(),
          confidence = 0,
          count = 0,
          error = "模型未加载"
        ))
      }
      
      tryCatch({
        # 读取图片
        PIL <- reticulate::import("PIL")
        np <- reticulate::import("numpy")
        
        img <- PIL$Image$open(image_path)
        img_array <- np$array(img)
        
        # 预处理
        input_tensor <- self$preprocess_image(img_array)
        
        # 推理
        input_name <- self$py_vision$ort_session$get_inputs()[[1]]$name
        outputs <- self$py_vision$ort_session$run(
          reticulate::dict(input_name = input_tensor),
          reticulate::dict()
        )
        
        # 后处理
        detections <- self$postprocess(outputs, img$width, img$height)
        
        return(detections)
        
      }, error = function(e) {
        message(sprintf("[VisionModule] 检测失败: %s", e$message))
        return(list(
          elements = list(),
          confidence = 0,
          count = 0,
          error = e$message
        ))
      })
    },
    
    #' 预处理图像
    preprocess_image = function(img_array) {
      np <- reticulate::import("numpy")
      
      # 调整大小 (假设模型输入 640x640)
      target_size <- 640
      
      # 归一化到 [0, 1]
      img_normalized <- img_array$astype("float32") / 255.0
      
      # 调整大小
      PIL <- reticulate::import("PIL")
      img_resized <- PIL$Image$fromarray(img_array)$resize(
        reticulate::tuple(target_size, target_size)
      )
      img_resized <- np$array(img_resized)
      
      # 转换为 NCHW 格式
      img_transposed <- np$transpose(img_resized, reticulate::tuple(2, 0, 1))
      
      # 添加 batch 维度
      img_batch <- np$expand_dims(img_transposed, 0L)
      
      return(img_batch)
    },
    
    #' 后处理输出
    postprocess = function(outputs, original_width, original_height) {
      np <- reticulate::import("numpy")
      
      # 假设输出格式: boxes, scores, classes
      boxes <- outputs[[1]]
      scores <- outputs[[2]]
      classes <- if (length(outputs) > 2) outputs[[3]] else NULL
      
      confidence_threshold <- self$config$confidence_threshold %||% 0.5
      
      # 过滤低置信度
      mask <- scores > confidence_threshold
      valid_indices <- np$where(mask)[[1]]
      
      elements <- list()
      for (i in seq_along(valid_indices)) {
        idx <- valid_indices[i]
        box <- boxes[idx]
        
        # 缩放到原始尺寸
        scale_x <- original_width / 640
        scale_y <- original_height / 640
        
        x1 <- box[1] * scale_x
        y1 <- box[0] * scale_y
        x2 <- box[3] * scale_x
        y2 <- box[2] * scale_y
        
        elements[[i]] <- list(
          id = i,
          class = if (!is.null(classes)) classes[idx] else "ui_element",
          bbox = list(x1 = x1, y1 = y1, x2 = x2, y2 = y2),
          center = list(
            x = (x1 + x2) / 2,
            y = (y1 + y2) / 2
          ),
          width = x2 - x1,
          height = y2 - y1,
          confidence = as.numeric(scores[idx])
        )
      }
      
      return(list(
        elements = elements,
        confidence = if (length(elements) > 0) mean(sapply(elements, function(e) e$confidence)) else 0,
        count = length(elements)
      ))
    },
    
    #' OCR 文本识别 (简化版)
    ocr_extract = function(image_path) {
      # 可以集成 Tesseract 或其他 OCR
      # 这里返回空结果
      return(list(
        texts = list(),
        confidence = 0
      ))
    }
  )
)

#' 空值合并运算符
`%||%` <- function(x, y) if (is.null(x)) y else x
