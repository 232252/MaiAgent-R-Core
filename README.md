# MaiAgent R Core

**MaiAgent R Core** 是 MaiAgent Android 智能体的 R 语言核心重写版本，实现混合智能体框架，通过本地 ONNX 视觉检测 + 远程大模型决策，控制 Android 设备完成自动化任务。

## 核心特性

- 🔄 **执行循环** - 感知 → 分析 → 决策 → 执行
- 👁️ **本地视觉** - ONNX Runtime 本地 UI 元素检测
- 🧠 **远程决策** - 支持 GPT-4o / Claude / Gemini / Qwen 多模态 API
- 📱 **ADB 控制** - 截屏、点击、滑动、输入等操作
- 🌐 **REST API** - Plumber 网关，提供完整的 HTTP API
- 🔌 **WebSocket** - 实时状态推送

## 架构

```
┌─────────────────────────────────────────────────────────────┐
│                     MaiAgent R Core                         │
├─────────────────────────────────────────────────────────────┤
│  API Gateway (Plumber)                                      │
│  ├── /agent/init    - 初始化 Agent                          │
│  ├── /agent/run     - 执行任务                              │
│  ├── /agent/status  - 获取状态                              │
│  └── /device/*      - 设备控制                              │
├─────────────────────────────────────────────────────────────┤
│  AgentCore (R6)                                             │
│  ├── execute_step()   - 单步执行                            │
│  ├── analyze_screen() - 混合分析                            │
│  └── execute_action() - 执行操作                            │
├─────────────────────────────────────────────────────────────┤
│  DeviceController    │  VisionModule  │  LLMClient          │
│  (ADB Wrapper)       │  (ONNX)        │  (ellmer)          │
└─────────────────────────────────────────────────────────────┘
```

## 安装

### 环境要求

- R >= 4.0.0
- Python >= 3.8 (可选，用于 ONNX 视觉)
- ADB (Android Debug Bridge)

### 安装 R 包

```r
# 从 GitHub 安装
devtools::install_github("232252/MaiAgent-R-Core")

# 或本地安装
devtools::install_local("MaiAgent-R-Core")
```

### 安装 Python 依赖

```bash
pip install onnxruntime numpy Pillow
```

## 快速开始

### 1. 连接设备

```bash
# 确保 ADB 可用
adb devices

# 应显示类似：
# 192.168.110.140:5555    device
```

### 2. 初始化并运行

```r
library(MaiAgent)

# 创建 Agent
agent <- AgentCore$new()

# 执行任务
history <- agent$run("打开设置，开启 WiFi")
```

### 3. 启动 API 服务

```r
library(MaiAgent)
library(plumber)

# 启动 API 网关
pr <- plumber::plumb("R/gateway.R")
pr$run(host = "127.0.0.1", port = 8000)
```

### 4. API 调用

```bash
# 初始化
curl -X POST http://127.0.0.1:8000/agent/init

# 执行任务
curl -X POST http://127.0.0.1:8000/agent/run \
  -H "Content-Type: application/json" \
  -d '{"task": "打开微信"}'

# 获取状态
curl http://127.0.0.1:8000/agent/status

# 截图
curl http://127.0.0.1:8000/device/screenshot --output screen.png
```

## 核心模块

### AgentCore

```r
agent <- AgentCore$new(config_path = "config/config.yml")

# 执行任务
agent$run("打开设置，开启蓝牙")

# 停止
agent$stop_agent()

# 获取状态
agent$state$is_running
agent$state$step_count
```

### DeviceController

```r
device <- DeviceController$new()

# 截图
path <- device$capture_screenshot()

# 点击
device$tap(540, 1000)

# 滑动
device$swipe(540, 1500, 540, 500)

# 输入文本
device$input_text("Hello")

# 按键
device$press_key("back")
```

### LLMClient

```r
llm <- LLMClient$new(list(
  provider = "openai",
  model = "gpt-4o",
  api_key = Sys.getenv("OPENAI_API_KEY")
))

# 分析屏幕
result <- llm$analyze(screenshot_path, context)
```

## 配置

编辑 `config/config.yml`：

```yaml
llm:
  provider: "openai"
  model: "gpt-4o"
  api_key: ""  # 建议使用环境变量

vision:
  enabled: true
  model_path: "models/ui_detector.onnx"
  confidence_threshold: 0.5

agent:
  max_steps: 50
  step_delay: 0.5
```

## 支持的 LLM 提供者

| 提供者 | 模型 | 配置 |
|--------|------|------|
| OpenAI | GPT-4o | `provider: "openai"` |
| Anthropic | Claude 3.5 | `provider: "anthropic"` |
| Google | Gemini Pro Vision | `provider: "google"` |
| Alibaba | Qwen-VL | `provider: "qwen"` |

## 项目结构

```
MaiAgent-R-Core/
├── R/
│   ├── agent_core.R        # 核心执行引擎
│   ├── device_controller.R # 设备控制
│   ├── vision_module.R     # 视觉推理
│   ├── llm_client.R        # LLM 客户端
│   ├── gateway.R           # API 网关
│   ├── websocket_server.R  # WebSocket 服务
│   └── utils.R             # 工具函数
├── inst/python/
│   └── onnx_vision.py      # Python ONNX 推理
├── config/
│   └── config.yml          # 配置文件
├── models/                  # ONNX 模型目录
├── DESCRIPTION
├── NAMESPACE
└── README.md
```

## 与 Kotlin 版本对比

| 特性 | Kotlin 版本 | R 版本 |
|------|-------------|--------|
| 运行环境 | Android 设备 | PC/服务器 |
| 视觉推理 | 本地 ONNX (NNAPI) | Python ONNX |
| 控制方式 | AccessibilityService | ADB |
| API 服务 | 无 | Plumber REST |
| 远程模型 | OkHttp | ellmer |

## 相关项目

- [MaiAgent (Kotlin)](https://github.com/232252/MaiAgent) - Android 原生版本
- [PhantomAPI](https://github.com/232252/PhantomAPI) - Android 系统级控制服务

## License

MIT
